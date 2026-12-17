import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/core/error/app_exception.dart';
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/demo/demo_app.dart';
import 'package:omni_app/demo/demo_backend.dart';
import 'package:omni_app/modules/import/data/nk_api.dart';
import 'package:omni_app/modules/import/domain/nk_customs.dart';
import 'package:omni_app/modules/import/domain/nk_forwarders.dart';
import 'package:omni_app/modules/import/domain/nk_lot_ops.dart';
import 'package:omni_app/modules/import/domain/nk_models.dart';
import 'package:omni_app/modules/import/domain/nk_process.dart';
import 'package:omni_app/modules/inventory/data/kho_api.dart';
import 'package:omni_app/modules/inventory/domain/kho_lot_models.dart';

/// Máy chủ demo phần Nhập khẩu NK-3: Nhập kho, chốt / mở chốt, tệp, đặt
/// trước — đi qua đúng lớp API của app (màn mở được trên bản web demo).
void main() {
  late NkApi nk;
  late KhoApi kho;

  setUp(() {
    final dio = Dio(BaseOptions(baseUrl: 'http://demo.local'))
      ..httpClientAdapter = DemoApiAdapter(
        buildDemoRoutes(),
        latency: Duration.zero,
      );
    final client = ApiClient(dio);
    nk = NkApi(client);
    kho = KhoApi(client);
  });

  test('Nhập kho: chặn trước Đang thông quan; phải đủ cả lô', () async {
    var lot = await kho.lot('nk-63b');
    final today = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final date = '${today.year}-${two(today.month)}-${two(today.day)}';
    // Lô ở cảng: 422 (Bản Chính, API #326).
    await expectLater(
      nk.receive(
        lot.id,
        nkReceiveBody(lot: lot, picked: nkReceiveDefaults(lot), date: date),
      ),
      throwsA(isA<AppException>()),
    );
    await nk.updateShip(lot.id, {'stage': 'clearing'});
    lot = await kho.lot('nk-63b');
    expect(nkReceiveOpen(lot), hasLength(4));
    // Bản Chính đợt 5: gửi thiếu cây → 422 `items`.
    await expectLater(
      nk.receive(lot.id, {
        'date': date,
        'items': [
          {'iid': lot.items.first.iid},
        ],
      }),
      throwsA(isA<AppException>()),
    );
    // Sửa serial một cây → gửi đủ mọi cây còn mở.
    final picked = nkReceiveDefaults(lot)
      ..['i63b-4'] = const NkReceivePick(
        on: true,
        model: 'U1H',
        serial: 'S-NEW',
      );
    final body = nkReceiveBody(lot: lot, picked: picked, date: date);
    expect(body['items'], hasLength(4));
    final res = await nk.receive(lot.id, body);
    expect(res.docCode, isNotNull);
    expect(res.lot.arrived, isTrue);
    expect(res.lot.totals.missing, 0);
    expect(nkReceiveOpen(res.lot), isEmpty);
  });

  test('NK-9: ba báo cáo mở được, số khớp lô demo', () async {
    final ship = await nk.shipping();
    expect(ship.lots, isNotEmpty);
    expect(ship.forwarders, isNotEmpty);
    // Công ty chưa gán xếp cuối; tổng công ty = tổng các lô của nó.
    expect(ship.forwarders.last.id, isNull);
    for (final f in ship.forwarders) {
      final mine = ship.lots.where((l) => l.forwarder == f.name);
      expect(f.total, mine.fold<int>(0, (s, l) => s + l.total));
      expect(f.lots, mine.length);
    }
    final ep64 = ship.lots.singleWhere((l) => l.code == 'EP 64');
    expect(ep64.byCat['sea'], 18500000);
    expect(ep64.byCat['service'], 5000000);

    final months = (await nk.fxMonths()).months;
    expect(months.first.month, '2026-11');
    expect(months.last.change, isNull);
    final pays = await nk.fxPayments();
    expect(pays.count, pays.payments.length);
    expect(pays.last?.lotCode, 'EP 64');
    expect(pays.last?.rate, 163.1);
    expect(pays.last?.accountId, 'ma-vcb');
    expect(pays.average, isNotNull);
    expect(await nk.lastFxRate(), 163.1);

    final all = await nk.supplierReport(null);
    expect(all.map((s) => s.name), contains('Tokyo Gakki'));
    final tokyo = all.singleWhere((s) => s.name == 'Tokyo Gakki');
    expect(tokyo.topModels, isNotEmpty);
    expect(tokyo.badPct, isNotNull);
    expect(await nk.supplierReport(2020), isEmpty);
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
    // 186 → 212,5 lệch hơn 5%: chưa tích "Đã kiểm lại" → 422 `rate`.
    await expectLater(
      nk.close(lot.id, rate: 212.5, overrideReason: 'Phí lưu bãi đã chốt số'),
      throwsA(
        isA<ValidationException>().having(
          (e) => e.errors.keys,
          'errors',
          contains('rate'),
        ),
      ),
    );
    final closed = await nk.close(
      lot.id,
      rate: 212.5,
      overrideReason: 'Phí lưu bãi đã chốt số',
      confirmRateChange: true,
    );
    expect(closed.closed, isTrue);
    final open = await nk.reopen(lot.id, 'manual', 'Sửa tờ khai');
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

  test('NK-6: đại lý hải quan — bảng kê thay phí ước tính, trả, xoá', () async {
    final page = await nk.forwardersPage();
    final sm = page.rows.firstWhere((f) => f.id == 'fw-saomai');
    expect(sm.name, 'Sao Mai');
    expect(sm.lots, 3);
    expect(sm.feeByLot['nk-64']?.paid, isTrue);
    expect(sm.waitingCodes, containsAll(['EP 63B', 'EP 65']));
    expect(sm.quotes, hasLength(2));
    expect(page.summary.unassignedLots, 1);
    Matcher field(String k) => throwsA(
      isA<ValidationException>().having((e) => e.errors.keys, 'errors', [k]),
    );
    // Lô của đại lý khác → 422 split.
    await expectLater(
      nk.saveBill('fw-saomai', {
        'date': '2026-12-01',
        'amount': 1000,
        'split_by': 'manual',
        'split': [
          {'lot_id': 'nk-63', 'amount': 1000},
        ],
      }),
      field('split'),
    );
    final saved = await nk.saveBill('fw-saomai', {
      'id': null,
      'no': 'BK-1205',
      'date': '2026-12-01',
      'amount': 6000000,
      'split_by': 'equal',
      'split': [
        {'lot_id': 'nk-63b', 'amount': 3000000},
        {'lot_id': 'nk-65', 'amount': 3000000},
      ],
    });
    expect(saved.feeByLot['nk-63b']?.status, 'planned');
    List<int> service(NkLot l) => [
      for (final c in l.costs)
        if (c.name.contains('dịch vụ hải quan')) c.vnd,
    ];
    // Bảng kê THAY khoản "dịch vụ hải quan" ước tính 5.000.000đ.
    expect(service(await nk.lot('nk-63b')), [3000000]);
    final bill = saved.bills.firstWhere((b) => b.no == 'BK-1205');
    await expectLater(
      nk.payBill(
        'fw-saomai',
        bill.id,
        paidAt: '2026-12-01',
        pays: const [NkBillPay(accountId: 'ma-vcb', amount: 1)],
      ),
      field('pays'),
    );
    final paid = await nk.payBill(
      'fw-saomai',
      bill.id,
      paidAt: '2026-12-01',
      pays: const [
        NkBillPay(accountId: 'ma-vcb', amount: 4000000),
        NkBillPay(accountId: 'ma-cash', amount: 2000000),
      ],
    );
    expect(paid.bills.firstWhere((b) => b.id == bill.id).paid, isTrue);
    expect(paid.feeByLot['nk-65']?.paid, isTrue);
    await nk.deleteBill('fw-saomai', bill.id);
    expect(service(await nk.lot('nk-63b')), [5000000]);
    // Còn lô → không xoá được; đại lý mới xoá được.
    await expectLater(nk.deleteForwarder('fw-saomai'), field('id'));
    final made = await nk.saveForwarder(null, {'name': 'Đại lý thử'});
    await nk.deleteForwarder(made.id);
    expect(
      (await nk.forwardersPage()).rows.any((f) => f.id == made.id),
      isFalse,
    );
  });

  test('NK-7: màn Hải quan có tờ khai; lưu + đưa vào chi phí lô', () async {
    final lots = await nk.listLots();
    final cleared = lots.where((l) => nkCustomsStatusOf(l) == 'cleared');
    expect(cleared.map((l) => l.id), containsAll(['nk-63', 'nk-61', 'nk-58']));
    final lot = await nk.lot('nk-63b');
    expect(lot.customs?.no, '105893117402');
    expect(lot.customs?.costAdded, isFalse);
    final saved = await nk.saveCustoms(
      lot.id,
      NkCustomsDraft.of(lot.customs).body(addToCosts: true),
    );
    expect(saved.lot.customs?.costAdded, isTrue);
    final srcs = saved.lot.costs.map((c) => c.src).nonNulls;
    expect(srcs, containsAll(['customs:duty', 'customs:vat', 'customs:fee']));
    // Khoản thuế NK có sẵn cùng số: không thêm lại, API báo một câu.
    expect(
      saved.notes,
      contains('Lô đã có khoản Thuế nhập khẩu, không thêm lại.'),
    );
  });

  test('NK-8: quy trình 8 bước, lô có việc sót; lưu / 422 / về mẫu', () async {
    final s = await nk.settings();
    expect(s.steps, hasLength(8));
    expect(s.steps.first.who, 'Admin');
    expect(s.steps.first.docs, contains('Sale Contract'));
    final running = nkProcRunning(await nk.listLots());
    expect(running.where(nkProcHasMissing), isNotEmpty);
    expect(running.every((l) => l.proc.currentStep != null), isTrue);

    final d = NkProcessDraft.of(s.steps);
    final saved = await nk.saveSettings(d.removed(7).body());
    expect(saved.steps, hasLength(7));
    await expectLater(
      nk.saveSettings(d.replaced(0, d.steps.first.copyWith(name: ' ')).body()),
      throwsA(
        isA<ValidationException>().having(
          (e) => e.errors.keys,
          'errors',
          contains('process.0.name'),
        ),
      ),
    );
    final reset = await nk.saveSettings(
      NkProcessDraft.of(saved.steps).resetBody(),
    );
    expect(reset.steps, hasLength(8));
  });

  test('NK-7: lô đã chốt, tờ khai đã vào chi phí: sửa thuế → 422', () async {
    final lot = await nk.lot('nk-58');
    expect(lot.closed, isTrue);
    final body = NkCustomsDraft.of(lot.customs).body(addToCosts: false)
      ..['duty'] = 13000000;
    await expectLater(
      nk.saveCustoms(lot.id, body),
      throwsA(
        isA<ValidationException>().having(
          (e) => e.errors.keys,
          'errors',
          contains('duty'),
        ),
      ),
    );
  });
}
