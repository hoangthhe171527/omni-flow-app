import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/core/error/app_exception.dart';
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/demo/demo_app.dart';
import 'package:omni_app/demo/demo_backend.dart';
import 'package:omni_app/modules/inventory/data/kho_api.dart';
import 'package:omni_app/modules/inventory/domain/kho_adjust_models.dart';
import 'package:omni_app/modules/inventory/domain/kho_models.dart';
import 'package:omni_app/modules/inventory/domain/kho_out.dart';
import 'package:omni_app/modules/inventory/domain/kho_reports.dart';
import 'package:omni_app/modules/inventory/domain/kho_stock.dart';

/// Máy chủ demo phần Tồn kho (KHO-1 … KHO-5): màn `/kho/stock`, `/kho/moves`,
/// `/kho/counts`, `/kho/adjustments` mở được trên bản web demo (`?shell=1`) —
/// đi qua đúng lớp API của app.
void main() {
  late KhoApi kho;

  setUp(() {
    final dio = Dio(BaseOptions(baseUrl: 'http://demo.local'))
      ..httpClientAdapter = DemoApiAdapter(
        buildDemoRoutes(),
        latency: Duration.zero,
      );
    kho = KhoApi(ApiClient(dio));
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
      KhoStockQuery(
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

  test('KHO-5: chuyển kho (cây + hàng mới), kiểm kê, điều chỉnh', () async {
    final before = await kho.moves();
    expect(before.items.map((d) => d.code), contains('CK-0012'));
    final r = await kho.transfer({
      'to_warehouse_id': 'w-q7',
      'unit_ids': ['ku-5'],
      'items': [
        {'item_id': 'it-p145', 'from_warehouse_id': 'w-main', 'qty': 1},
      ],
      'note': null,
    });
    expect(r.code, startsWith('CK-'));
    final after = await kho.moves();
    final ck = after.items.firstWhere((d) => d.code == r.code);
    expect(ck.units, 1);
    expect(ck.qty, 1);
    expect(ck.fromWarehouseIds, ['w-main']);

    // Kiểm kê: KK-0007 đang mở ở Kho chính → mở thêm bị chặn; Kho Q7 được.
    final counts = await kho.counts();
    expect(counts.where((c) => c.counting).map((c) => c.code), ['KK-0007']);
    await expectLater(
      kho.openCount(warehouseId: 'w-main'),
      throwsA(isA<ValidationException>()),
    );
    final kk = await kho.openCount(warehouseId: 'w-q7');
    expect(kk.counting, isTrue);
    expect(kk.lines, isNotEmpty);
    final first = kk.lines.first;
    final fixed = await kho.fixCountSerial(kk.id, first.unitId, 'SER-THUC-1');
    final wrong = fixed.lines.firstWhere((l) => l.unitId == first.unitId);
    expect(wrong.mark, KhoCountMark.wrong);
    expect(wrong.serialFound, 'SER-THUC-1');
    expect(wrong.serial, first.serial, reason: 'sổ chỉ đổi lúc hoàn tất');
    final done = await kho.completeCount(kk.id, fixSerials: true);
    expect(done.done, isTrue);
    expect(
      done.lines.firstWhere((l) => l.unitId == first.unitId).serialWas,
      first.serial,
    );

    // Điều chỉnh: khối tổng theo lý do, lọc lý do ở máy chủ.
    final pending = await kho.adjustments(status: 'pending');
    expect(
      pending.items.map((d) => d.code),
      containsAll(['DC-0031', 'DC-0030']),
    );
    final lost = await kho.adjustments(reason: 'lost');
    expect(lost.items.every((d) => d.reason == 'lost'), isTrue);
    expect(lost.items.single.cancelPending, isTrue);
    final sum = await kho.adjustSummary();
    expect(sum.piecesOf('internal'), 1);
    final dc = await kho.createAdjustment({
      'reason': 'damaged',
      'unit_ids': ['ku-6'],
      'items': [],
      'note': null,
    });
    expect(dc.status, KhoAdjustStatus.posted);
    expect((await kho.unit('ku-6')).unit.sale, KhoSale.writtenOff);
    expect(await kho.voidDoc(dc.id, 'Ghi nhầm'), isFalse);
    expect((await kho.unit('ku-6')).unit.sale, KhoSale.available);
    await kho.approveVoid('dc-27');
    expect((await kho.adjustment('dc-27')).status, KhoAdjustStatus.cancelled);
    await expectLater(
      kho.createAdjustment({
        'reason': 'damaged',
        'unit_ids': ['ku-6'],
        'items': [],
        'date': '2026-10-15',
      }),
      throwsA(isA<ValidationException>()),
    );
  });

  // KHO-6: chạy sau cùng — ghi phiếu trả đổi dữ liệu demo dùng chung.
  test('KHO-6: Hàng đã giao, Khách trả (trần hoàn), Hóa đơn VAT', () async {
    const q = KhoOutQuery(days: 365);
    final out = await kho.outDocs(q, today: '2026-12-07');
    expect(out.rows.map((r) => r.docCode).toSet(), {
      'XK-0204',
      'XK-0203',
      'XK-0198',
      'XK-0180',
    });
    final sum = await kho.outSummary(q, today: '2026-12-07');
    expect(sum.orders, 4);
    expect(sum.receivable, 20000000);
    expect(sum.receivableOrders, 1);
    expect(sum.units, 3, reason: 'cây khách đã trả không tính');
    final returns = await kho.returns();
    expect(
      returns.items.map((d) => d.code),
      containsAll(['TH-0009', 'TH-0007']),
    );
    expect((await kho.returnsSummary()).refund, 32350000);
    final cap = await kho.returnPreview({
      'order_id': 'dh-139',
      'unit_ids': ['ku-s1'],
      'items': [
        {'item_id': 'it-ghe', 'qty': 1},
      ],
    });
    expect(cap.refundMax, 23200000);
    await expectLater(
      kho.createReturn({
        'order_id': 'dh-139',
        'date': '2026-12-07',
        'unit_ids': ['ku-s1'],
        'items': [],
        'refund': 30000000,
        'account_id': 'ma-vcb',
      }),
      throwsA(isA<ValidationException>()),
    );
    final th = await kho.createReturn({
      'order_id': 'dh-139',
      'date': '2026-12-07',
      'unit_ids': ['ku-s1'],
      'items': [
        {'item_id': 'it-ghe', 'qty': 1},
      ],
      'refund': 23200000,
      'account_id': 'ma-vcb',
      'refurb_unit_ids': ['ku-s1'],
    });
    expect(th.code, 'TH-0010');
    expect(th.refurbNote, 'Đã mở 1 việc tân trang.');
    expect(await kho.voidDoc(th.id, 'Nhận nhầm'), isFalse);
    final vat = await kho.invoices(const KhoInvoiceFilter(status: null));
    expect(vat.counts['created'], 2);
    expect(vat.rows.map((r) => r.id), contains('ku-s2'));
    final mark = await kho.markInvoices(['ku-s2', 'ku-s3'], issued: true);
    expect(mark, (updated: 1, locked: 1));
    expect(
      await kho.fillInvoiceRate(
        const KhoInvoiceFilter(status: null, scope: KhoInvoiceScope.out),
        rate: 172.5,
        onlyEmpty: true,
      ),
      greaterThan(0),
    );
    // Hóa đơn tháng đã khoá sổ: không sửa được.
    await expectLater(
      kho.updateInvoice('ku-s3', {'note': 'x'}),
      throwsA(isA<ValidationException>()),
    );
    final row = await kho.updateInvoice('ku-s2', {'no': '0001300'});
    expect(row.invoice.status, 'issued');
    expect(row.invoice.no, '0001300');
  });

  test(
    'KHO-7: báo cáo kho mở được; NXT khớp phiếu của ô; Danh sách kho',
    () async {
      const f = KhoReportFilter(period: KhoPeriod('2026-11-01', '2026-12-31'));
      final nxt = await kho.nxt(f);
      expect(nxt.rows, isNotEmpty);
      final row = nxt.rows.firstWhere((r) => r.inbound.qty > 0);
      final docs = await kho.nxtDocs(
        KhoNxtDocsQuery(
          filter: f,
          byItem: false,
          row: row.key,
          col: KhoNxtCol.inbound,
        ),
      );
      expect(docs.sumQty, row.inbound.qty);
      expect(docs.items, isNotEmpty);
      expect((await kho.nxt(f, byItem: true)).rows, isNotEmpty);

      final flow = await kho.flow(f);
      expect(flow.units.sumIn, greaterThan(0));
      expect(flow.lots, isNotEmpty);
      expect((await kho.workSummary()).doing, greaterThanOrEqualTo(0));

      final aged = await kho.aged();
      expect(aged.buckets.length, 5);
      expect(aged.items, isNotEmpty);
      expect((await kho.aged(warehouseId: 'w-q7')).qty, lessThan(aged.qty));

      final card = await kho.card(
        itemId: 'it-ghe',
        period: const KhoPeriod('2026-12-01', '2026-12-31'),
      );
      expect(card.rows, isNotEmpty);

      // Danh sách kho: thêm, tên trùng 422, kho còn hàng không ngừng / xoá.
      expect((await kho.warehouses()).length, 2);
      await expectLater(
        kho.createWarehouse(name: 'Kho chính'),
        throwsA(isA<ValidationException>()),
      );
      final w = await kho.createWarehouse(
        name: 'Kho Thủ Đức',
        addr: 'Võ Văn Ngân',
      );
      expect(
        (await kho.meta()).warehouses.map((x) => x.name),
        contains('Kho Thủ Đức'),
      );
      await expectLater(
        kho.updateWarehouse('w-q7', {'off': true}),
        throwsA(isA<ValidationException>()),
      );
      await expectLater(
        kho.deleteWarehouse('w-main'),
        throwsA(isA<ValidationException>()),
      );
      expect((await kho.updateWarehouse(w.id, {'off': true})).off, isTrue);
      await kho.deleteWarehouse(w.id);
      expect((await kho.warehouses()).length, 2);
      await kho.saveSellerWarehouses({
        'm-lan': ['w-main'],
      });
      expect(await kho.sellerWarehouses(), {
        'm-lan': ['w-main'],
      });
    },
  );
}
