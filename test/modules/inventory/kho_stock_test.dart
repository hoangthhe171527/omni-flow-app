import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:omni_app/core/device/barcode_camera.dart';
import 'package:omni_app/core/files/file_io.dart';
import 'package:omni_app/core/net/idempotency.dart';
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/modules/inventory/application/kho_providers.dart';
import 'package:omni_app/modules/inventory/domain/kho_lot_models.dart';
import 'package:omni_app/modules/inventory/domain/kho_models.dart';
import 'package:omni_app/modules/inventory/presentation/kho_lot_page.dart';
import 'package:omni_app/modules/inventory/presentation/kho_new_goods_page.dart';
import 'package:omni_app/modules/inventory/presentation/kho_stock_page.dart';
import 'package:omni_app/modules/inventory/presentation/kho_stock_scan_page.dart';
import 'package:omni_app/security/permissions/access_policy.dart';
import 'package:omni_app/security/session/session.dart';
import 'package:omni_app/security/session/session_controller.dart';

import '../../support/fake_barcode_camera.dart';

/// KHO-1 — Tồn kho theo artifact `kho.src.html` (kho-stock, kho-stock-filter,
/// kho-stock-values, kho-stock-select, kho-stock-more, kho-stock-view,
/// kho-stock-group, kho-transfer, kho-scan, kho-states) + hai lệch NK-3 ở
/// khay Chốt giá vốn (Idempotency-Key, `yen_without_vnd`).
void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));

  group('KhoStockQuery (tham số như web / API)', () {
    test('đủ lọc + sắp xếp → tham số GET /kho/units', () {
      // Không `const`: KhoValueField so bằng theo khoá (Đợt 3c).
      final q = KhoStockQuery(
        tab: KhoStockTab.retail,
        q: '  U1H ',
        kindId: 'k-up',
        warehouseId: 'w2',
        lotId: 'l1',
        source: KhoUnitSource.buyback,
        supplierId: khoNoSupplier,
        work: KhoWork.done,
        channel: KhoStockChannel.retail,
        values: {
          KhoValueField.color: ['Đen', 'Nâu, gỗ', khoValueNone],
        },
        sort: KhoStockSort.days,
        desc: true,
      );
      expect(q.listParams(), {
        'tab': 'retail',
        'q': 'U1H',
        'kind_id': 'k-up',
        'warehouse_id': 'w2',
        'lot_id': 'l1',
        'source': 'buyback',
        'supplier_id': '__none',
        'work': 'done',
        'channel': 'retail',
        // Dấu phẩy trong giá trị thành khoảng trắng (web `joinValues`).
        'color': 'Đen,Nâu  gỗ,__none',
        'sort': 'days',
        'dir': 'desc',
      });
      expect(q.filterCount, 8);
      // Ô số không theo phân đoạn / sắp xếp.
      expect(q.summaryKey, q.copyWith(tab: KhoStockTab.all, sort: null));
      expect(q.summaryKey.listParams().containsKey('sort'), isFalse);
    });

    test('bằng nhau theo tham số; bỏ lọc giữ phân đoạn + ô tìm', () {
      const a = KhoStockQuery(q: 'x', kindId: 'k');
      expect(a, const KhoStockQuery(q: 'x', kindId: 'k'));
      expect(a.hashCode, const KhoStockQuery(q: 'x', kindId: 'k').hashCode);
      expect(a.clearFilters().filterCount, 0);
      expect(a.clearFilters().q, 'x');
      expect(
        a
            .withValues(KhoValueField.size, ['121'])
            .withValues(KhoValueField.size, const []),
        a,
      );
      // Sắp xếp tăng dần không gửi `dir`.
      expect(
        const KhoStockQuery(sort: KhoStockSort.rt).listParams()['dir'],
        isNull,
      );
    });

    test('nhãn chiều sắp không dùng mũi tên (font app không có)', () {
      expect(KhoStockSort.model.dirLabel(desc: false), 'A đến Z');
      expect(KhoStockSort.days.dirLabel(desc: true), 'Lớn đến nhỏ');
      expect(KhoStockSort.received.dirLabel(desc: true), 'Mới đến cũ');
      expect(KhoStockSort.values.where((s) => s.needsCost).map((s) => s.wire), [
        'yen',
        'invYen',
        'cost',
      ]);
      expect(KhoStockTab.values.map((t) => t.label), [
        'Còn bán',
        'Đã giữ cho đơn',
        'Dành bán lẻ',
        'Tồn lâu',
        'Tất cả',
      ]);
    });
  });

  group('Cột hiển thị', () {
    test('mặc định, bật / tắt, ↑↓, lưu và đọc lại', () {
      final std = KhoStockView.standard;
      expect(std.visible(cost: true, multi: true), [
        KhoStockCol.serial,
        KhoStockCol.lot,
        KhoStockCol.days,
        KhoStockCol.warehouse,
      ]);
      // Một kho: không có cột Kho; thiếu kho.cost: không có cột tiền.
      expect(
        std.available(cost: false, multi: false),
        isNot(contains(KhoStockCol.cost)),
      );
      final among = std.available(cost: true, multi: true);
      final v = std.toggle(KhoStockCol.cost).move(KhoStockCol.days, -1, among);
      expect(v.visible(cost: true, multi: true), [
        KhoStockCol.serial,
        KhoStockCol.days,
        KhoStockCol.lot,
        KhoStockCol.warehouse,
        KhoStockCol.cost,
      ]);
      expect(v.isStandard, isFalse);
      expect(KhoStockView.decode(v.encode()), v);
      expect(KhoStockView.decode('hỏng'), std);
      // Bản lưu cũ thiếu cột mới: cột mới nối cuối, tắt.
      final old = KhoStockView.decode('days,serial|serial');
      expect(old.order.take(2), [KhoStockCol.days, KhoStockCol.serial]);
      expect(old.order.toSet(), KhoStockCol.values.toSet());
      expect(old.shown, {KhoStockCol.serial});
    });
  });

  group('Gom theo mã, Excel, chuyển kho, khoá sổ', () {
    final units = [for (final j in _units) KhoUnit.fromJson(j)];

    test('gom theo hãng + model (bỏ hoa thường, khoảng trắng)', () {
      final g = khoGroupUnits([
        ...units,
        KhoUnit.fromJson({..._units.first, 'id': 'x', 'model': 'u 1h'}),
      ]);
      final u1h = g.firstWhere((x) => x.model == 'U1H');
      expect(u1h.units, 2);
      expect(u1h.available, 2);
      expect(u1h.ready, 2);
      expect(u1h.avgCost, 17493000);
      expect(u1h.oldest, 193);
      final k300 = g.firstWhere((x) => x.model == 'K-300');
      expect(k300.reserved, 1);
      expect(k300.ready, 0, reason: 'chưa có việc tân trang');
      expect(g.map((x) => x.kindId).toSet(), {'k-up', 'k-ep'});
    });

    test('Excel: cột theo thiết kế, Kho khi nhiều kho, tiền khi kho.cost', () {
      final rows = khoStockExcelRows(
        units,
        kindName: (id) => id == 'k-up' ? 'Piano Upright cũ' : null,
        warehouseName: (id) => id == 'w2' ? 'Kho Q7' : 'Kho chính',
        cost: true,
      );
      expect(rows.first.keys, [
        'Loại hàng',
        'Hãng',
        'Model',
        'Serial',
        'Màu sắc',
        'Size',
        'Số pedal',
        'Lô',
        'Kho',
        'Ngày nhập kho',
        'Ngày tồn',
        'Giá Yên',
        'Giá vốn',
        'Giá sỉ',
        'Giá lẻ',
        'Tân trang',
        'Bán',
        'Dành bán lẻ',
        'Ghi chú',
      ]);
      expect(rows.first['Ngày nhập kho'], '28/05/2026');
      expect(rows[2]['Bán'], 'Đã giữ');
      expect(rows.last['Lô'], 'Thu mua của khách');
      final thin = khoStockExcelRows(units, kindName: (_) => null, cost: false);
      expect(thin.first.keys, isNot(contains('Giá vốn')));
      expect(thin.first.keys, isNot(contains('Kho')));
      expect(khoStockExcelFile('2026-12-07'), 'ton-kho-2026-12-07.xlsx');
    });

    test('chuyển kho bỏ cây đã ở kho đích; câu Dành bán lẻ', () {
      expect(khoTransferMoving(units, 'w2').map((u) => u.id), [
        'u1',
        'u2',
        'u4',
      ]);
      expect(khoHeldCount(units), 1);
      expect(khoRetailDoneText(2, 0), 'Đã đổi 2 cây');
      expect(
        khoRetailDoneText(2, 1),
        'Đã đổi 2 cây · bỏ qua 1 cây đang giữ cho đơn',
      );
    });

    test('khoá sổ theo tháng (API `period_locked`)', () {
      expect(khoMonthLocked('2026-11-30', '2026-11'), isTrue);
      expect(khoMonthLocked('2026-12-01', '2026-11'), isFalse);
      expect(khoMonthLocked('2026-12-01', null), isFalse);
      expect(
        khoPeriodLockedText('2026-11'),
        'Sổ đã khóa đến hết tháng 11/2026. Nhờ admin mở khóa ở Tài chính '
        '› Khóa sổ nếu cần sửa.',
      );
    });
  });

  group('API trên dây', () {
    test('units / values / retail / transfer / close', () async {
      final server = _Kho(_routes());
      final api = _api(server);
      await api.stockUnits(
        const KhoStockQuery(lotId: 'l1', sort: KhoStockSort.cost, desc: true),
        page: 2,
      );
      expect(server.gets.last.$2, {
        'tab': 'available',
        'lot_id': 'l1',
        'sort': 'cost',
        'dir': 'desc',
        'page': 2,
        'per_page': 100,
      });
      final values = await api.unitValues(
        KhoValueField.pedal,
        const KhoStockQuery(kindId: 'k-up'),
      );
      expect(server.gets.last.$1, '/kho/units/values');
      expect(server.gets.last.$2, {
        'field': 'pedal',
        'tab': 'available',
        'kind_id': 'k-up',
      });
      expect(values.first, (value: 'Đen', count: 2));
      expect(values.last.value, isNull);

      expect(await api.setRetail(['u1', 'u3'], true), 1);
      expect(server.writes.last.body, {
        'ids': ['u1', 'u3'],
        'retail_only': true,
      });

      expect(await api.transferUnits(['u1'], 'w2', note: ' gấp '), 'CK-0013');
      final t = server.writes.last;
      expect(t.key, 'POST /kho/transfers');
      expect(t.body, {
        'to_warehouse_id': 'w2',
        'unit_ids': ['u1'],
        'items': <Object>[],
        'note': 'gấp',
      });
      expect(t.headers[idempotencyHeader], isNotEmpty);

      await api.closeLot('l1', rate: 190, overrideReason: ' ok ');
      final c = server.writes.last;
      expect(c.key, 'POST /kho/lots/l1/close');
      expect(c.body, {'rate': 190, 'override_reason': 'ok'});
      expect(c.headers[idempotencyHeader], isNotEmpty);
    });

    test('chuyển kho mất mạng: bấm lại dùng chung Idempotency-Key', () async {
      var fail = true;
      final server = _Kho({
        ..._routes(),
        'POST /kho/transfers': (_) {
          if (fail) {
            fail = false;
            return const _Drop();
          }
          return {
            'doc': {'code': 'CK-0013'},
          };
        },
      });
      final api = _api(server);
      await expectLater(api.transferUnits(['u1'], 'w2'), throwsA(anything));
      await api.transferUnits(['u1'], 'w2');
      final keys = [
        for (final w in server.writes) w.headers[idempotencyHeader],
      ];
      expect(keys, hasLength(2));
      expect(keys.first, keys.last);
    });
  });

  group('Màn Tồn kho', () {
    testWidgets('phân đoạn web, khối tổng, nhóm theo loại, nhãn Giữ DH', (
      t,
    ) async {
      final server = await _pump(t);
      for (final l in ['Còn bán', 'Đã giữ cho đơn', 'Dành bán lẻ', 'Tất cả']) {
        expect(find.text(l), findsWidgets, reason: l);
      }
      expect(find.byKey(const ValueKey('kho-tab-aged')), findsOneWidget);
      expect(find.text('133.900.000đ'), findsOneWidget);
      expect(find.text('3 cây'), findsOneWidget);
      expect(find.text('1.000.000.000đ'), findsOneWidget);
      expect(find.text('PIANO UPRIGHT CŨ · 3'), findsOneWidget);
      expect(find.text('Giữ DH-2026-0143'), findsOneWidget);
      // Dòng phụ mặc định: serial · lô / nguồn · ngày · kho.
      expect(
        find.textContaining(
          '4410023 · EP 58 · 193 ngày · Kho chính',
          findRichText: true,
        ),
        findsOneWidget,
      );
      expect(
        find.textContaining('Thu mua của khách', findRichText: true),
        findsOneWidget,
      );
      final units = server.gets.where((g) => g.$1 == '/kho/units').last;
      expect(units.$2['tab'], 'available');

      // Ô "Đã giữ cho đơn" của khối tổng chuyển phân đoạn.
      await t.tap(find.byKey(const ValueKey('kho-stock-stat-reserved')));
      await t.pumpAndSettle();
      expect(
        server.gets.where((g) => g.$1 == '/kho/units').last.$2['tab'],
        'reserved',
      );
    });

    testWidgets('chạm giữ → chọn nhiều → Dành bán lẻ (bỏ qua cây giữ)', (
      t,
    ) async {
      final server = await _pump(t);
      await t.longPress(find.byKey(const ValueKey('kho-unit-u1')));
      await t.pumpAndSettle();
      expect(find.text('1 đã chọn'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('kho-unit-u3')));
      await t.pumpAndSettle();
      expect(find.text('2 đã chọn'), findsOneWidget);
      expect(
        find.text('1 cây đang giữ cho đơn sẽ được bỏ qua.'),
        findsOneWidget,
      );
      await t.tap(find.byKey(const ValueKey('kho-stock-actions')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('kho-menu-transfer')), findsOneWidget);
      expect(find.byKey(const ValueKey('kho-menu-sell')), findsOneWidget);
      // Sửa nhanh chỉ khi chọn đúng một cây.
      expect(find.byKey(const ValueKey('kho-menu-edit')), findsNothing);
      await t.tap(find.byKey(const ValueKey('kho-menu-retailOn')));
      await t.pumpAndSettle();
      expect(server.writes.single.body, {
        'ids': ['u1', 'u3'],
        'retail_only': true,
      });
      expect(
        find.text('Đã đổi 1 cây · bỏ qua 1 cây đang giữ cho đơn'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('kho-stock-dock')), findsNothing);
    });

    testWidgets('không kho.write / không bán: chỉ còn Xuất Excel', (t) async {
      await _pump(t, perms: const {'kho.read'});
      await t.tap(find.byKey(const ValueKey('kho-stock-multi')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('kho-unit-u1')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('kho-stock-actions')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('kho-menu-retailOn')), findsNothing);
      expect(find.byKey(const ValueKey('kho-menu-transfer')), findsNothing);
      expect(find.byKey(const ValueKey('kho-menu-sell')), findsNothing);
      expect(find.byKey(const ValueKey('kho-menu-edit')), findsNothing);
      expect(find.byKey(const ValueKey('kho-menu-export')), findsOneWidget);
    });

    testWidgets('Chuyển kho: cây đã ở kho đích không gửi, có Idempotency-Key', (
      t,
    ) async {
      final server = await _pump(t);
      await t.longPress(find.byKey(const ValueKey('kho-unit-u1')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('kho-unit-u3')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('kho-stock-actions')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('kho-menu-transfer')));
      await t.pumpAndSettle();
      expect(find.text('Chuyển 2 cây'), findsOneWidget);
      expect(
        find.text('Đang giữ cho đơn: KAWAI K-300. Vẫn chuyển, đơn giữ nguyên.'),
        findsOneWidget,
      );
      await t.tap(find.byKey(const ValueKey('kho-transfer-wh-w2')));
      await t.pumpAndSettle();
      expect(find.text('Phú Mỹ Hưng · 1 cây đã ở kho này'), findsOneWidget);
      expect(find.text('Chuyển 1 món'), findsOneWidget);
      await t.enterText(
        find.byKey(const ValueKey('kho-transfer-note')),
        'Giao Q7',
      );
      await t.tap(find.byKey(const ValueKey('kho-transfer-save')));
      await t.pumpAndSettle();
      final w = server.writes.single;
      expect(w.key, 'POST /kho/transfers');
      expect((w.body! as Map)['unit_ids'], ['u1']);
      expect((w.body! as Map)['note'], 'Giao Q7');
      expect(w.headers[idempotencyHeader], isNotEmpty);
      expect(find.text('Đã chuyển kho · CK-0013'), findsOneWidget);
    });

    testWidgets('Chuyển kho 422: lỗi dưới kho đích, khay ở lại', (t) async {
      await _pump(
        t,
        extra: {
          'POST /kho/transfers': (_) => const _Reply(422, {
            'message': 'Dữ liệu chưa hợp lệ.',
            'errors': {
              'to_warehouse_id': ['Kho này đã ngừng dùng.'],
            },
          }),
        },
      );
      await t.longPress(find.byKey(const ValueKey('kho-unit-u1')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('kho-stock-actions')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('kho-menu-transfer')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('kho-transfer-wh-w2')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('kho-transfer-save')));
      await t.pumpAndSettle();
      expect(find.text('Kho này đã ngừng dùng.'), findsOneWidget);
      expect(find.byKey(const ValueKey('kho-transfer-save')), findsOneWidget);
    });

    testWidgets('Lọc: lô + lọc cột Màu + sắp xếp → tham số, viên có ✕', (
      t,
    ) async {
      final server = await _pump(t);
      await t.tap(find.byKey(const ValueKey('kho-stock-filter')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('kho-filter-lot')));
      await t.pumpAndSettle();
      await t.tap(find.text('EP 58'));
      await t.pumpAndSettle();
      // Lọc cột Màu sắc (`/kho/units/values`).
      await t.tap(find.byKey(const ValueKey('kho-filter-values')));
      await t.pumpAndSettle();
      expect(find.text('Lọc cột Màu sắc'), findsOneWidget);
      expect(find.text('(Trống)'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('kho-value-Đen')));
      await t.pumpAndSettle();
      expect(find.text('Áp dụng · 2 cây'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('kho-values-apply')));
      await t.pumpAndSettle();
      // Sắp xếp: Ngày tồn, giảm dần.
      await t.tap(find.byKey(const ValueKey('kho-filter-sort')));
      await t.pumpAndSettle();
      await t.tap(find.text('Giảm dần'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('kho-sort-days')));
      await t.pumpAndSettle();
      expect(find.text('Xem 3 cây'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('kho-filter-apply')));
      await t.pumpAndSettle();
      final q = server.gets.where((g) => g.$1 == '/kho/units').last.$2;
      expect(q['lot_id'], 'l58');
      expect(q['color'], 'Đen');
      expect(q['sort'], 'days');
      expect(q['dir'], 'desc');
      expect(find.text('Lô: EP 58'), findsOneWidget);
      expect(find.text('Màu sắc: Đen'), findsOneWidget);
      expect(find.text('Ngày tồn · Lớn đến nhỏ'), findsOneWidget);
      // Lọc gọn (09/12/2026): nút Lọc là icon có chấm, số đọc qua nhãn.
      expect(find.bySemanticsLabel('Lọc, đang lọc 2'), findsOneWidget);
      expect(find.byKey(const Key('omni-filter-dot')), findsOneWidget);
      // Bỏ viên lô.
      await t.tap(find.byKey(const ValueKey('kho-active-lot')));
      await t.pumpAndSettle();
      expect(
        server.gets.where((g) => g.$1 == '/kho/units').last.$2['lot_id'],
        isNull,
      );
    });

    testWidgets('⋯: Gom theo mã → dòng mã; chạm mã → tìm theo model', (
      t,
    ) async {
      final server = await _pump(t);
      await t.tap(find.byKey(const ValueKey('kho-stock-more')));
      await t.pumpAndSettle();
      expect(find.text('Cột hiển thị'), findsOneWidget);
      // Danh mục hàng, Hàng mới đã ở ngăn menu (duyệt 09/12/2026).
      expect(find.text('Hàng mới'), findsNothing);
      expect(find.text('Danh mục hàng'), findsNothing);
      expect(find.text('4 cây'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('kho-menu-group')));
      await t.pumpAndSettle();
      expect(find.text('Gom theo mã'), findsOneWidget);
      expect(find.text('PIANO UPRIGHT CŨ · 3 MÃ'), findsOneWidget);
      expect(
        server.gets.where((g) => g.$1 == '/kho/units').last.$2['sort'],
        'name',
      );
      await t.tap(find.byKey(const ValueKey('kho-code-yamaha|u3h')));
      await t.pumpAndSettle();
      expect(
        server.gets.where((g) => g.$1 == '/kho/units').last.$2['q'],
        'U3H',
      );
      expect(find.byKey(const ValueKey('kho-stock-hero')), findsOneWidget);
    });

    testWidgets('Cột hiển thị: bật Giá vốn → dòng phụ có vốn', (t) async {
      await _pump(t);
      await t.tap(find.byKey(const ValueKey('kho-stock-more')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('kho-menu-cols')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('kho-col-on-cost')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('kho-cols-done')));
      await t.pumpAndSettle();
      expect(
        find.textContaining('vốn 17.493.000đ', findRichText: true),
        findsOneWidget,
      );
    });

    testWidgets('Xuất Excel: mọi cây khớp lọc → tệp ton-kho-<ngày>', (t) async {
      final saved = <String>[];
      await _pump(
        t,
        saver: ({required fileName, required bytes}) async {
          expect(bytes, isNotEmpty);
          saved.add(fileName);
          return true;
        },
      );
      await t.tap(find.byKey(const ValueKey('kho-stock-more')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('kho-menu-export')));
      await t.pumpAndSettle();
      expect(saved, ['ton-kho-2026-12-07.xlsx']);
      expect(
        find.text('Đã lưu ton-kho-2026-12-07.xlsx · 4 cây'),
        findsOneWidget,
      );
    });

    testWidgets('Sửa nhanh (kho.adjust): chỉ gửi ô đổi; 422 dưới ô', (t) async {
      final server = await _pump(
        t,
        extra: {
          'PUT /kho/units/u1': (o) => (o.data as Map)['rt'] == 1
              ? const _Reply(422, {
                  'message': 'Dữ liệu chưa hợp lệ.',
                  'errors': {
                    'rt': ['Giá lẻ không thấp hơn giá sàn.'],
                  },
                })
              : _units.first,
        },
      );
      await t.longPress(find.byKey(const ValueKey('kho-unit-u1')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('kho-stock-actions')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('kho-menu-edit')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const ValueKey('kho-quick-rt')), '1');
      await t.tap(find.byKey(const ValueKey('kho-quick-save')));
      await t.pumpAndSettle();
      expect(find.text('Giá lẻ không thấp hơn giá sàn.'), findsOneWidget);
      await t.enterText(find.byKey(const ValueKey('kho-quick-rt')), '30000000');
      await t.enterText(find.byKey(const ValueKey('kho-quick-size')), '125');
      await t.tap(find.byKey(const ValueKey('kho-quick-save')));
      await t.pumpAndSettle();
      expect(server.writes.last.body, {
        'attrs': {'size': '125'},
        'rt': 30000000,
      });
      expect(find.text('Đã lưu'), findsOneWidget);
    });

    testWidgets('thiếu kho.adjust: không có Sửa nhanh', (t) async {
      await _pump(t, perms: _perms.difference({'kho.adjust'}));
      await t.longPress(find.byKey(const ValueKey('kho-unit-u1')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('kho-stock-actions')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('kho-menu-edit')), findsNothing);
    });

    testWidgets('mở với lô: tab Tất cả + lot_id, viên Lô', (t) async {
      final server = await _pump(t, home: const KhoStockPage(lotId: 'l58'));
      final q = server.gets.where((g) => g.$1 == '/kho/units').last.$2;
      expect(q['tab'], 'all');
      expect(q['lot_id'], 'l58');
      expect(find.text('Lô: EP 58'), findsOneWidget);
    });
  });

  group('Trạng thái chung (kho-states)', () {
    testWidgets('không quyền xem Kho', (t) async {
      await _pump(t, perms: const {'tasks.read'});
      expect(find.text('Chưa có quyền xem Kho'), findsOneWidget);
    });

    testWidgets('lỗi tải → Thử lại → có dữ liệu', (t) async {
      var fail = true;
      await _pump(
        t,
        extra: {
          'GET /kho/units': (_) {
            if (fail) {
              fail = false;
              return const _Reply(500, {'message': 'Máy chủ đang gặp sự cố.'});
            }
            return _Meta(_units, {'total': 4, 'page': 1, 'per_page': 100});
          },
        },
      );
      expect(find.byKey(const ValueKey('kho-stock-error')), findsOneWidget);
      await t.tap(find.text('Thử lại'));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('kho-unit-u1')), findsOneWidget);
    });

    testWidgets('kho trống → câu web + Xem lô hàng; lọc trống → Bỏ lọc', (
      t,
    ) async {
      await _pump(
        t,
        extra: {
          'GET /kho/units': (_) => const _Meta([], {'total': 0}),
          'GET /kho/units/summary': (_) => {
            'tabs': {'all': 0},
          },
        },
      );
      expect(find.text('Tồn kho đang trống'), findsOneWidget);
      expect(find.text('Xem lô hàng'), findsOneWidget);
      await t.enterText(find.byKey(const ValueKey('kho-stock-search')), 'zzz');
      await t.pump(const Duration(milliseconds: 400));
      await t.pumpAndSettle();
      expect(find.text('Không có cây nào khớp bộ lọc.'), findsOneWidget);
    });
  });

  group('Quét serial (kho-scan)', () {
    testWidgets('Enter → cây khớp serial, Mở cây', (t) async {
      final server = await _pump(t, home: const KhoStockScanPage());
      await t.enterText(
        find.byKey(const ValueKey('kho-scan-field')),
        '4410023',
      );
      await t.testTextInput.receiveAction(TextInputAction.search);
      await t.pumpAndSettle();
      final q = server.gets.where((g) => g.$1 == '/kho/units').last.$2;
      expect(q['tab'], 'all');
      expect(q['q'], '4410023');
      expect(find.byKey(const ValueKey('kho-scan-unit-u1')), findsOneWidget);
      expect(find.byKey(const ValueKey('kho-scan-open')), findsOneWidget);
    });

    testWidgets('camera đọc được serial → tra như máy quét cầm tay', (t) async {
      final cam = FakeBarcodeCamera();
      final server = await _pump(
        t,
        home: const KhoStockScanPage(),
        overrides: [barcodeCameraProvider.overrideWithValue(cam)],
      );
      await t.tap(find.byKey(const ValueKey('kho-scan-camera')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('omni-scan-camera')), findsOneWidget);
      expect(find.text('Quét serial'), findsWidgets);

      cam.session!.read('4410023');
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('omni-scan')), findsNothing);
      final q = server.gets.where((g) => g.$1 == '/kho/units').last.$2;
      expect(q['tab'], 'all');
      expect(q['q'], '4410023');
      expect(
        t
            .widget<TextField>(find.byKey(const ValueKey('kho-scan-field')))
            .controller!
            .text,
        '4410023',
      );
      expect(find.byKey(const ValueKey('kho-scan-unit-u1')), findsOneWidget);
      expect(find.byKey(const ValueKey('kho-scan-open')), findsOneWidget);
    });

    testWidgets('camera bị từ chối → Nhập tay vẫn tra được serial', (t) async {
      final cam = FakeBarcodeCamera(initial: BarcodeCameraAccess.denied);
      final server = await _pump(
        t,
        home: const KhoStockScanPage(),
        overrides: [barcodeCameraProvider.overrideWithValue(cam)],
      );
      await t.tap(find.byKey(const ValueKey('kho-scan-camera')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('omni-scan-denied')), findsOneWidget);
      expect(find.byKey(const ValueKey('omni-scan-settings')), findsOneWidget);
      expect(cam.opened, 0);

      await t.tap(find.byKey(const ValueKey('omni-scan-manual')));
      await t.pumpAndSettle();
      expect(find.text('Nhập serial'), findsOneWidget);
      await t.enterText(
        find.byKey(const ValueKey('omni-scan-manual-field')),
        '4410023',
      );
      await t.pump();
      await t.tap(find.text('Xong'));
      await t.pumpAndSettle();
      final q = server.gets.where((g) => g.$1 == '/kho/units').last.$2;
      expect(q['q'], '4410023');
      expect(find.byKey(const ValueKey('kho-scan-unit-u1')), findsOneWidget);
    });
  });

  group('Hàng mới (tách khỏi Tồn kho)', () {
    testWidgets('tồn · giữ · về, "Còn bán n" hoặc "Hết"', (t) async {
      await _pump(t, home: const KhoNewGoodsPage());
      expect(find.text('Giá trị tồn'), findsOneWidget);
      // KHO-3: tên đủ như web (hãng model · màu), dòng phụ mã · tồn · giữ.
      expect(find.text('YAMAHA Ghế piano BC-1 · Đen'), findsOneWidget);
      expect(find.text('N-0001 · tồn 10 · giữ 2'), findsOneWidget);
      expect(find.text('Còn bán 8'), findsOneWidget);
      // "Hết" của dòng (viên phân đoạn "Hết" cũng có chữ này).
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('kho-item-i-led')),
          matching: find.text('Hết'),
        ),
        findsOneWidget,
      );
    });
  });

  group('Chốt giá vốn lô (lệch NK-3)', () {
    Future<_Kho> pumpClose(
      WidgetTester t,
      Map<String, dynamic> totals, {
      String? locked,
    }) => _pump(
      t,
      locked: locked,
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => openKhoCloseSheet(
              context,
              KhoLot.fromJson({..._lotJson, 'totals': totals}),
            ),
            child: const Text('Mở'),
          ),
        ),
      ),
    );

    testWidgets('khoản ¥ đã trả chưa ghi ₫ chặn chốt như web; gửi kèm khoá', (
      t,
    ) async {
      final server = await pumpClose(t, {
        'received': 2,
        'yen_without_vnd': 1,
        'cost_basis_vnd': 40000000,
        'suggested_rate': 190,
      });
      await t.tap(find.text('Mở'));
      await t.pumpAndSettle();
      expect(
        find.textContaining('1 khoản đã trả có ¥ nhưng chưa ghi số ₫'),
        findsOneWidget,
      );
      FilledButton save() =>
          t.widget<FilledButton>(find.byKey(const ValueKey('kho-close-save')));
      expect(save().onPressed, isNull);
      await t.tap(find.byKey(const ValueKey('kho-close-override')));
      await t.pumpAndSettle();
      await t.enterText(
        find.byKey(const ValueKey('kho-close-reason')),
        'NCC xác nhận',
      );
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('kho-close-save')));
      await t.pumpAndSettle();
      final w = server.writes.single;
      expect(w.key, 'POST /kho/lots/l58/close');
      expect((w.body! as Map)['override_reason'], 'NCC xác nhận');
      expect(w.headers[idempotencyHeader], isNotEmpty);
    });

    testWidgets('hôm nay thuộc tháng đã khoá sổ: câu của API, khoá nút', (
      t,
    ) async {
      await pumpClose(t, {
        'received': 2,
        'cost_basis_vnd': 40000000,
        'suggested_rate': 190,
      }, locked: '2026-12');
      await t.tap(find.text('Mở'));
      await t.pumpAndSettle();
      expect(find.text(khoPeriodLockedText('2026-12')), findsOneWidget);
      expect(
        t
            .widget<FilledButton>(find.byKey(const ValueKey('kho-close-save')))
            .onPressed,
        isNull,
      );
    });
  });

  group('Bán hàng › Tồn kho (readOnlySales: true — Nhóm 2)', () {
    testWidgets('hiện 6 tab bán hàng, ẩn giá vốn và lọc khoảng giá 1 chạm', (
      t,
    ) async {
      await _pump(t, home: const KhoStockPage(readOnlySales: true));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('sales-stock-tabs')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('sales-stock-tab-available')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('sales-stock-tab-ready')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('sales-stock-tab-reserved')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('sales-stock-tab-retail')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('sales-stock-tab-items')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('sales-stock-tab-all')), findsOneWidget);
      // Không hiện khối tổng Kho có giá vốn.
      expect(find.byKey(const ValueKey('kho-stock-hero')), findsNothing);
      // Mở sheet lọc khoảng giá 1 chạm (WCAG 2.5.7).
      await t.tap(find.byKey(const ValueKey('sales-stock-price-btn')));
      await t.pumpAndSettle();
      await t.tap(
        find.byKey(const ValueKey('sales-price-preset-Dưới 10.000.000 đ')),
      );
      await t.tap(find.byKey(const ValueKey('sales-price-apply')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('kho-active-price')), findsOneWidget);
    });
  });
}

const _perms = {
  'kho.read',
  'kho.write',
  'kho.cost',
  'kho.adjust',
  'kho.close',
  'inventory.reserve',
  'orders.write',
};

Future<_Kho> _pump(
  WidgetTester t, {
  Widget home = const KhoStockPage(),
  Set<String> perms = _perms,
  Map<String, Object? Function(RequestOptions o)> extra = const {},
  BytesFileSaver? saver,
  String? locked,
  List<Override> overrides = const [],
}) async {
  t.view.physicalSize = const Size(390, 1800);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final server = _Kho({..._routes(locked: locked), ...extra});
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        khoApiProvider.overrideWithValue(_api(server)),
        khoTodayProvider.overrideWithValue('2026-12-07'),
        bytesFileSaverProvider.overrideWithValue(
          saver ?? ({required fileName, required bytes}) async => true,
        ),
        sessionProvider.overrideWithValue(
          Session(
            status: SessionStatus.authenticated,
            policy: AccessPolicy(perms),
            apiCapabilities: const {'kho', 'kho.dot4'},
          ),
        ),
        ...overrides,
      ],
      child: MaterialApp(home: home),
    ),
  );
  await t.pumpAndSettle();
  return server;
}

KhoApi _api(_Kho server) {
  final dio = Dio(BaseOptions(baseUrl: 'http://api.test'))
    ..httpClientAdapter = server;
  return KhoApi(ApiClient(dio), IdempotencyKeys());
}

Map<String, Object? Function(RequestOptions o)> _routes({String? locked}) => {
  'GET /kho/meta': (_) => {
    'kinds': [
      {'id': 'k-up', 'name': 'Piano Upright cũ', 'tracking': 'unit'},
      {'id': 'k-ep', 'name': 'Piano điện cũ', 'tracking': 'unit'},
      {'id': 'k-pk', 'name': 'Phụ kiện', 'tracking': 'qty'},
    ],
    'warehouses': [
      {
        'id': 'w1',
        'name': 'Kho chính',
        'addr': '12 Nguyễn Văn Linh',
        'is_default': true,
        'off': false,
      },
      {
        'id': 'w2',
        'name': 'Kho Q7',
        'addr': 'Phú Mỹ Hưng',
        'is_default': false,
        'off': false,
      },
    ],
    'multi_warehouse': true,
    'can': {'read': true, 'cost': true, 'write': true, 'adjust': true},
    'locked_through': locked,
  },
  'GET /kho/units': (_) =>
      _Meta(_units, {'total': 4, 'page': 1, 'per_page': 100}),
  'GET /kho/units/summary': (_) => {
    'tabs': {'all': 4, 'available': 3, 'reserved': 1, 'retail': 0, 'aged': 1},
    'cost': {'all': 1300000000, 'available': 1000000000, 'reserved': 300000000},
    'reserved_orders': 1,
    'no_supplier': 1,
    'items': {
      'models': 2,
      'qty': 12,
      'held': 2,
      'available': 10,
      'value': 9000000,
    },
  },
  'GET /kho/units/values': (_) => [
    {'value': 'Đen', 'count': 2},
    {'value': 'Nâu gỗ', 'count': 1},
    {'value': null, 'count': 1},
  ],
  'GET /kho/lots': (_) => [
    {'id': 'l58', 'code': 'EP 58', 'status': 'received'},
    {'id': 'l63', 'code': 'EP 63', 'status': 'received'},
  ],
  'GET /kho/suppliers': (_) => <Object>[],
  'GET /kho/items': (_) => [
    {
      'id': 'i-ghe',
      'code': 'N-0001',
      'kind_id': 'k-pk',
      'brand': 'YAMAHA',
      'model': 'Ghế piano BC-1',
      'color': 'Đen',
      'rt': 1500000,
      'qty': 10,
      'held': 2,
      'available': 8,
      'incoming': 0,
      'value': 9000000,
    },
    {
      'id': 'i-led',
      'code': 'N-0002',
      'kind_id': 'k-pk',
      'model': 'Đèn LED',
      'qty': 2,
      'held': 2,
      'available': 0,
      'incoming': 0,
    },
  ],
  'GET /orders/o1': (_) => {'id': 'o1', 'code': 'DH-2026-0143'},
  'POST /kho/units-retail': (_) => {'changed': 1},
  'POST /kho/transfers': (_) => {
    'doc': {'id': 'ck13', 'code': 'CK-0013'},
    'warnings': <Object>[],
  },
  'POST /kho/lots/l1/close': (_) => {'lot': _lotJson},
  'POST /kho/lots/l58/close': (_) => {'lot': _lotJson},
};

final _lotJson = <String, dynamic>{
  'id': 'l58',
  'code': 'EP 58',
  'status': 'received',
  'supplier_name': 'Kyushu Musical',
  'rate': 186.0,
  'applied_rate': 186.0,
  'items': <Object>[],
  'news': <Object>[],
  'totals': <String, Object>{'received': 2},
};

final _units = <Map<String, dynamic>>[
  {
    'id': 'u1',
    'serial': '4410023',
    'kind_id': 'k-up',
    'brand': 'YAMAHA',
    'model': 'U1H',
    'color': 'Đen',
    'size': '121',
    'pedal': '3',
    'source': 'import',
    'lot_id': 'l58',
    'lot_text': 'EP 58',
    'received_at': '2026-05-28',
    'warehouse_id': 'w1',
    'sale': 'available',
    'cost': 17493000,
    'ws': 26500000,
    'rt': 28900000,
    'days': 193,
    'aged_days': 180,
    'work': {'task_id': 't1', 'title': 'x', 'state': 'done', 'issue': null},
  },
  {
    'id': 'u2',
    'serial': '2076942',
    'kind_id': 'k-up',
    'brand': 'YAMAHA',
    'model': 'U3H',
    'source': 'import',
    'lot_text': 'EP 61',
    'received_at': '2026-09-11',
    'warehouse_id': 'w1',
    'sale': 'available',
    'cost': 22450000,
    'rt': 35500000,
    'days': 87,
    'aged_days': 180,
    'work': {'task_id': 't2', 'title': 'x', 'state': 'todo', 'issue': null},
  },
  {
    'id': 'u3',
    'serial': 'K3001187',
    'kind_id': 'k-up',
    'brand': 'KAWAI',
    'model': 'K-300',
    'source': 'import',
    'lot_text': 'EP 63',
    'received_at': '2026-11-28',
    'warehouse_id': 'w2',
    'sale': 'reserved',
    'order_id': 'o1',
    'cost': 31600000,
    'rt': 52000000,
    'days': 9,
    'aged_days': 180,
  },
  {
    'id': 'u4',
    'serial': 'K880102',
    'kind_id': 'k-ep',
    'brand': 'KAWAI',
    'model': 'CA48A',
    'source': 'buyback',
    'received_at': '2026-11-14',
    'warehouse_id': 'w1',
    'sale': 'available',
    'rt': 17500000,
    'days': 23,
    'aged_days': 60,
    'work': {
      'task_id': 't4',
      'title': 'x',
      'state': 'doing',
      'issue': 'Phím kẹt',
    },
  },
];

typedef _Write = ({String key, Object? body, Map<String, dynamic> headers});

class _Reply {
  const _Reply(this.code, this.body);
  final int code;
  final Map<String, Object?> body;
}

class _Meta {
  const _Meta(this.data, this.meta);
  final Object? data;
  final Map<String, Object?> meta;
}

/// Lượt gửi rơi giữa đường (không có câu trả lời của máy chủ).
class _Drop {
  const _Drop();
}

/// Máy chủ giả theo "METHOD /path": ghi lượt đọc (đường + query) và lượt ghi
/// (đường + thân + header).
class _Kho implements HttpClientAdapter {
  _Kho(this.routes);

  final Map<String, Object? Function(RequestOptions o)> routes;
  final gets = <(String, Map<String, dynamic>)>[];
  final writes = <_Write>[];

  ResponseBody _json(Object? body, [int code = 200]) => ResponseBody.fromString(
    jsonEncode(body),
    code,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.path.replaceFirst('/api/v1', '');
    final key = '${options.method} $path';
    if (options.method == 'GET') {
      gets.add((path, {...options.queryParameters}));
    } else {
      writes.add((
        key: key,
        body: options.data is Map
            ? jsonDecode(jsonEncode(options.data))
            : options.data,
        headers: {...options.headers},
      ));
    }
    final route = routes[key];
    if (route == null) throw StateError('Chưa giả lập: $key');
    final out = route(options);
    if (out is _Drop) {
      throw DioException.connectionError(
        requestOptions: options,
        reason: 'mất mạng',
      );
    }
    if (out is _Reply) {
      return _json({'success': false, ...out.body}, out.code);
    }
    if (out is _Meta) {
      return _json({'success': true, 'data': out.data, 'meta': out.meta});
    }
    return _json({'success': true, 'data': out});
  }

  @override
  void close({bool force = false}) {}
}
