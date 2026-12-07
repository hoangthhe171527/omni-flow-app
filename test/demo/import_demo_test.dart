import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/core/error/app_exception.dart';
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/demo/demo_app.dart';
import 'package:omni_app/demo/demo_backend.dart';
import 'package:omni_app/modules/import/data/nk_api.dart';
import 'package:omni_app/modules/import/domain/nk_lot_ops.dart';
import 'package:omni_app/modules/inventory/data/kho_moi_api.dart';
import 'package:omni_app/modules/inventory/domain/kho_lot_models.dart';

/// Máy chủ demo phần Nhập khẩu NK-3: Nhập kho, chốt / mở chốt, tệp, đặt
/// trước — đi qua đúng lớp API của app (màn mở được trên bản web demo).
void main() {
  late NkApi nk;
  late KhoMoiApi kho;

  setUp(() {
    final dio = Dio(BaseOptions(baseUrl: 'http://demo.local'))
      ..httpClientAdapter = DemoApiAdapter(
        buildDemoRoutes(),
        latency: Duration.zero,
      );
    final client = ApiClient(dio);
    nk = NkApi(client);
    kho = KhoMoiApi(client);
  });

  test('Nhập kho lô ở cảng: cây bỏ tích thành báo thiếu, lô về kho', () async {
    final lot = await kho.lot('nk-63b');
    expect(nkReceiveOpen(lot), hasLength(4));
    final picked = nkReceiveDefaults(lot)
      ..['i63b-4'] = const NkReceivePick(on: false, model: 'U1H', serial: '');
    final today = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final date = '${today.year}-${two(today.month)}-${two(today.day)}';
    final res = await nk.receive(
      lot.id,
      nkReceiveBody(lot: lot, picked: picked, date: date),
    );
    expect(res.docCode, isNotNull);
    expect(res.lot.arrived, isTrue);
    expect(res.lot.totals.missing, 1);
    // Nhận bổ sung cây còn thiếu.
    final again = await nk.receive(
      lot.id,
      nkReceiveBody(
        lot: res.lot,
        picked: nkReceiveDefaults(res.lot),
        date: date,
      ),
    );
    expect(again.lot.totals.missing, 0);
  });

  test('ngày nhận trong tháng khoá sổ → 422 date', () async {
    final lot = await kho.lot('nk-65');
    await expectLater(
      nk.receive(lot.id, {'date': '2026-10-15', 'items': const []}),
      throwsA(
        isA<ValidationException>().having(
          (e) => e.errors.keys,
          'errors',
          contains('date'),
        ),
      ),
    );
  });

  test('chốt giá vốn lô còn nợ cần ghi đè, mở chốt lại', () async {
    final lot = await kho.lot('nk-63');
    // Còn một khoản chưa trả: thiếu lý do ghi đè → 422 `override_reason`.
    expect(nkCloseBlocked(lot), isTrue);
    await expectLater(
      nk.close(lot.id, rate: 212.5),
      throwsA(isA<ValidationException>()),
    );
    final closed = await nk.close(
      lot.id,
      rate: 212.5,
      overrideReason: 'Phí lưu bãi đã chốt số',
    );
    expect(closed.closed, isTrue);
    final open = await nk.reopen(lot.id, 'Sửa tờ khai');
    expect(open.closed, isFalse);
    expect(open.reclose, isTrue);
  });

  test('NK-5: khoản chia nhiều lô — đọc, chặn phí DV HQ, tạo, xoá', () async {
    final groups = await nk.costSplits();
    final bh = groups.firstWhere((g) => g.id == 'sp-bh');
    expect(bh.lots.map((x) => x.amount), [2860000, 4950000]);
    expect(bh.paid, isTrue);
    // EP 64 có bảng kê Sao Mai → khoản "dịch vụ hải quan" bị chặn.
    await expectLater(
      nk.saveCostSplit(null, {
        'name': 'Dịch vụ hải quan',
        'amount': 1000000,
        'date': '2026-12-01',
        'status': 'planned',
        'by': 'yen',
        'lots': [
          {'lot_id': 'nk-64'},
        ],
      }),
      throwsA(
        isA<ValidationException>().having(
          (e) => e.errors.keys,
          'errors',
          contains('lots'),
        ),
      ),
    );
    final made = await nk.saveCostSplit(null, {
      'name': 'Phí LCC',
      'amount': 1000000,
      'date': '2026-12-01',
      'status': 'planned',
      'by': 'units',
      'lots': [
        {'lot_id': 'nk-61'},
        {'lot_id': 'nk-65'},
      ],
    });
    // Theo số món 8 : 18.
    expect(made.lots.map((x) => x.amount), [307692, 692308]);
    await nk.deleteCostSplit(made.id);
    expect((await nk.costSplits()).any((g) => g.id == made.id), isFalse);
    // Thẻ Chi phí nhập hàng: EP 61 về kho, trả đủ → chốt được ngay.
    final l61 = (await kho.lots()).firstWhere((l) => l.id == 'nk-61');
    expect(l61.totals.readyToClose, isTrue);
    expect(l61.totals.paidVnd, 338240000);
  });

  test('tệp của lô + đặt trước (sửa giá, bỏ)', () async {
    final lot = await kho.lot('nk-63b');
    expect(lot.files, hasLength(2));
    final saved = await nk.saveFiles(lot.id, lot.files.take(1).toList());
    expect(saved.files, hasLength(1));

    final l66 = await kho.lot('nk-66');
    final item = l66.items.firstWhere((i) => i.hasPre);
    final order = await nk.preOrder(item.preOrderId!);
    final line = order.lineOf(l66.id, item.iid);
    expect(order.code, 'DH-2026-0148');
    expect(line, isNotNull);
    await nk.repricePre(order.id, line!.lineId, price: 30000000);
    expect(
      (await kho.lot(
        'nk-66',
      )).items.firstWhere((i) => i.iid == item.iid).prePrice,
      30000000,
    );
    await nk.removePreLine(order.id, line.lineId);
    final after = await kho.lot('nk-66');
    expect(after.items.where((i) => i.hasPre), isEmpty);
    expect(after.items.first.status, KhoLotItemStatus.pending);
  });
}
