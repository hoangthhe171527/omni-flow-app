import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/core/error/app_exception.dart';
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/demo/demo_app.dart';
import 'package:omni_app/demo/demo_backend.dart';
import 'package:omni_app/modules/inventory/data/kho_moi_api.dart';
import 'package:omni_app/modules/inventory/domain/kho_moi_models.dart';
import 'package:omni_app/modules/inventory/domain/kho_stock.dart';

/// Máy chủ demo phần Tồn kho (KHO-1): màn `/kho/stock` mở được trên bản web
/// demo (`?shell=1`) — đi qua đúng lớp API của app.
void main() {
  late KhoMoiApi kho;

  setUp(() {
    final dio = Dio(BaseOptions(baseUrl: 'http://demo.local'))
      ..httpClientAdapter = DemoApiAdapter(
        buildDemoRoutes(),
        latency: Duration.zero,
      );
    kho = KhoMoiApi(ApiClient(dio));
  });

  test('meta hai kho; phân đoạn, lọc, sắp xếp, ô số khớp danh sách', () async {
    final meta = await kho.meta();
    expect(meta.multiWarehouse, isTrue);
    expect(meta.warehouses.map((w) => w.name), ['Kho chính', 'Kho Q7']);

    final all = await kho.stockUnits(const KhoStockQuery(tab: KhoStockTab.all));
    final sum = await kho.stockSummary(const KhoStockQuery());
    expect(sum.tabs['all'], all.total);
    for (final t in KhoStockTab.values) {
      final page = await kho.stockUnits(KhoStockQuery(tab: t));
      expect(page.total, sum.tabs[t.wire], reason: t.wire);
    }
    expect(sum.tabs['reserved'], greaterThan(0));
    expect(sum.tabs['aged'], greaterThan(0));

    final lot = await kho.stockUnits(
      const KhoStockQuery(
        tab: KhoStockTab.all,
        lotId: 'nk-63',
        sort: KhoStockSort.rt,
        desc: true,
      ),
    );
    expect(lot.items, isNotEmpty);
    expect(lot.items.every((u) => u.lotId == 'nk-63'), isTrue);
    final rts = [for (final u in lot.items) u.rt!];
    expect(rts, [...rts]..sort((a, b) => b.compareTo(a)));

    final colors = await kho.unitValues(
      KhoValueField.color,
      const KhoStockQuery(tab: KhoStockTab.all),
    );
    expect(colors.map((v) => v.value), contains('Đen'));
    final black = await kho.stockUnits(
      const KhoStockQuery(
        tab: KhoStockTab.all,
        values: {
          KhoValueField.color: ['Đen'],
        },
      ),
    );
    expect(black.total, colors.firstWhere((v) => v.value == 'Đen').count);
  });

  test('Dành bán lẻ bỏ qua cây giữ; chuyển kho; sửa nhanh', () async {
    expect(await kho.setRetail(['ku-1', 'ku-2'], true), 1);
    final retail = await kho.stockUnits(
      const KhoStockQuery(tab: KhoStockTab.retail),
    );
    expect(retail.items.map((u) => u.id), contains('ku-2'));
    expect(retail.items.map((u) => u.id), isNot(contains('ku-1')));

    final code = await kho.transferUnits(['ku-2'], 'w-q7', note: 'thử');
    expect(code, startsWith('CK-'));
    final moved = await kho.unit('ku-2');
    expect(moved.unit.warehouseId, 'w-q7');
    await expectLater(
      kho.transferUnits(['ku-2'], 'w-q7'),
      throwsA(isA<ValidationException>()),
    );

    final u = await kho.updateUnit('ku-2', {'size': '132', 'rt': 36000000});
    expect(u.size, '132');
    expect(u.rt, 36000000);
    expect(u.sale, KhoSale.available);
  });

  test(
    'KHO-2: trang cây có giá vốn đủ, ảnh, lô; tân trang; gỡ khỏi đơn',
    () async {
      final d = await kho.unit('ku-1');
      expect(d.unit.costFull?.full, 21870000);
      expect(d.unit.photos.length, 4);
      expect(d.lot?.closed, isTrue);
      expect(d.supplierName, isNotNull);
      expect(d.unit.orderId, 'dh-148');

      // Ảnh lưu bằng PUT photos; đọc lại thấy danh sách mới.
      final kept = d.unit.photos.take(3).toList();
      final saved = await kho.updateUnit('ku-1', {
        'photos': [for (final p in kept) p.toJson()],
      });
      expect(saved.photos.length, 3);

      // CASIO AP-470 (đàn điện, chưa có việc): đưa vào tân trang một lần.
      final first = await kho.refurbFromUnit('ku-8', 'dung');
      expect(first.created, 1);
      final again = await kho.refurbFromUnit('ku-8', 'dung');
      expect(again.created, 0);

      final card = await kho.unitCard('ku-1', from: '2000-01-01');
      expect(card.rows, isNotEmpty);
    },
  );
}
