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

  test('KHO-3 Hàng mới: chi tiết, sổ, nhập, dành bán lẻ, thẻ kho', () async {
    final items = await kho.items();
    final ghe = items.firstWhere((i) => i.id == 'it-ghe');
    expect(ghe.stock, hasLength(2));
    expect(ghe.available, ghe.qty - ghe.held);
    expect(ghe.heldOrders, ['dh-148']);
    final d = await kho.item('it-ghe');
    expect(d.ledger, isNotEmpty);
    expect(await kho.itemsLedger(), isNotEmpty);

    final code = await kho.receiveNewGoods({
      'date': '2026-12-07',
      'lines': [
        {'item_id': 'it-ghe', 'qty': 3, 'price': 700000},
      ],
    });
    expect(code, startsWith('NK-'));
    expect((await kho.item('it-ghe')).item.qty, ghe.qty + 3);
    await expectLater(
      kho.receiveNewGoods({
        'lines': [
          {'item_id': 'it-ghe', 'qty': 1, 'price': 0},
        ],
      }),
      throwsA(isA<ValidationException>()),
    );
    final made = await kho.receiveNewGoods({
      'date': '2026-12-07',
      'lines': [
        {
          'item': {'kind_id': 'k-new', 'brand': 'Roland', 'model': 'FP-30X'},
          'qty': 8,
          'price': 9000000,
        },
      ],
    });
    expect(made, startsWith('NK-'));
    expect((await kho.items()).map((i) => i.model), contains('FP-30X'));

    await expectLater(
      kho.setItemRetailQty('it-ghe', 999),
      throwsA(isA<ValidationException>()),
    );
    expect((await kho.setItemRetailQty('it-ghe', 5)).retailQty, 5);
    await expectLater(
      kho.deleteItem('it-ghe'),
      throwsA(isA<ValidationException>()),
    );
    final card = await kho.itemCard('it-ghe', from: '2026-12-01');
    expect(card.rows, isNotEmpty);
    expect(card.closingQty, (await kho.item('it-ghe')).item.qty);
  });

  test('KHO-3 Danh mục: loại hàng, mã hàng, trùng mã, lấy mã từ tồn', () async {
    final kinds = await kho.kinds();
    expect(kinds.map((k) => k.id), containsAll(['k-pc', 'k-up', 'k-acc']));
    expect((await kho.kindUsage('k-up')).deletable, isFalse);
    expect((await kho.kindUsage('k-grand')).deletable, isTrue);
    final kind = await kho.createKind({
      'name': 'Đàn organ',
      'tracking': 'unit',
      'aged_days': 120,
    });
    expect(kind.agedDays, 120);
    await kho.deleteKind(kind.id);

    final list = await kho.catalog();
    expect(list, isNotEmpty);
    await expectLater(
      kho.createCatalog({'kind_id': 'k-up', 'brand': 'yamaha', 'model': 'U1H'}),
      throwsA(isA<ValidationException>()),
    );
    final c = await kho.createCatalog({
      'kind_id': 'k-up',
      'brand': 'KAWAI',
      'model': 'K-500',
      'rt': 60000000,
    });
    expect(c.label, 'KAWAI K-500');
    expect(
      (await kho.updateCatalog(c.id, {'floor': 55000000})).floor,
      55000000,
    );
    await kho.deleteCatalog(c.id);

    final stats = await kho.stats();
    expect(stats.models.values.fold<int>(0, (a, b) => a + b), greaterThan(0));
    final pull = await kho.catalogPullPreview();
    expect(pull, isNotEmpty);
    expect(await kho.catalogPull([pull.first.key]), 1);
    expect(
      (await kho.catalogPullPreview()).map((p) => p.key),
      isNot(contains(pull.first.key)),
    );
  });
}
