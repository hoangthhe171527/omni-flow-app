import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:omni_app/core/files/file_io.dart';
import 'package:omni_app/core/net/idempotency.dart';
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/modules/inventory/application/inventory_providers.dart';
import 'package:omni_app/modules/inventory/application/kho_catalog_providers.dart';
import 'package:omni_app/modules/inventory/application/kho_providers.dart';
import 'package:omni_app/modules/inventory/domain/kho_models.dart';
import 'package:omni_app/modules/inventory/presentation/kho_catalog_forms.dart';
import 'package:omni_app/modules/inventory/presentation/kho_catalog_page.dart';
import 'package:omni_app/modules/inventory/presentation/kho_new_goods_forms.dart';
import 'package:omni_app/modules/inventory/presentation/kho_new_goods_item_page.dart';
import 'package:omni_app/modules/inventory/presentation/kho_new_goods_page.dart';
import 'package:omni_app/security/permissions/access_policy.dart';
import 'package:omni_app/security/session/session.dart';
import 'package:omni_app/security/session/session_controller.dart';

/// KHO-3 — Hàng mới + Danh mục hàng (artifact `kho/kho.src.html` khối
/// kho-new-goods, kho-ng-*, kho-catalog*, kho-card-ledger, kho-confirm-misc).
void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));

  group('Danh mục ↔ Excel (web catalog-excel.ts)', () {
    const kinds = [
      KhoKind(id: 'k-up', name: 'Piano Upright cũ'),
      KhoKind(id: 'k-pk', name: 'Phụ kiện', byQty: true),
    ];
    const existing = [
      KhoCatalogEntry(id: 'c-u3', brand: 'YAMAHA', model: 'U3H'),
    ];

    test('tìm tiêu đề, thêm / cập nhật / bỏ qua đúng lý do', () {
      final r = khoParseCatalogSheet(
        [
          ['Danh mục hàng xuất 07/12'],
          ['Loại hàng', 'Hãng', 'Mã hàng', 'Giá lẻ', 'Quy trình tân trang'],
          ['Piano Upright cũ', 'Yamaha', 'U3H', '41.000.000', 'Piano cơ'],
          ['piano upright cu', 'KAWAI', 'K-300', 52000000, ''],
          ['Piano Upright cũ', 'Yamaha', null, null, null],
          ['Grand cũ', 'YAMAHA', 'C3', null, null],
          [null, null, null, null, null],
          ['Piano Upright cũ', 'kawai', ' K-300 ', null, null],
        ],
        kinds: kinds,
        existing: existing,
      );
      expect(r.headerFound, isTrue);
      final rows = r.rows;
      expect(rows.map((x) => x.line), [3, 4, 5, 6, 8]);
      // Trùng Hãng + Mã (không phân biệt hoa thường, bỏ khoảng trắng).
      expect(rows[0].isUpdate, isTrue);
      expect(rows[0].id, 'c-u3');
      expect(rows[0].body, {
        'kind_id': 'k-up',
        'brand': 'Yamaha',
        'model': 'U3H',
        'rt': 41000000,
        'refurb_tpl': null,
      });
      expect(rows[1].isCreate, isTrue);
      expect(rows[1].body!['rt'], 52000000);
      expect(rows[2].skipLabel, 'Thiếu Mã hàng');
      expect(rows[3].skipLabel, 'Loại không có');
      expect(rows[3].kindText, 'Grand cũ');
      expect(rows[4].skip, KhoCatalogSkip.duplicate);
      expect(rows[4].skipLabel, 'Trùng mã dòng 4');
    });

    test('không có cột Mã hàng: báo không thấy tiêu đề', () {
      final r = khoParseCatalogSheet(
        [
          ['Tên', 'Giá'],
          ['A', 1],
        ],
        kinds: kinds,
        existing: existing,
      );
      expect(r.headerFound, isFalse);
      expect(r.rows, isEmpty);
    });

    test('xuất và tệp mẫu cùng bộ cột', () {
      final head = khoCatalogTemplateTable().first;
      expect(head.first, 'Loại hàng');
      expect(head, contains('Quy trình tân trang'));
      final rows = khoCatalogExcelRows([
        const KhoCatalogEntry(
          id: 'c',
          kindId: 'k-up',
          brand: 'YAMAHA',
          model: 'U1H',
          rt: 28900000,
          refurbTpl: 'electric',
        ),
      ], (id) => id == 'k-up' ? 'Piano Upright cũ' : null);
      expect(rows.single.keys.toList(), head);
      expect(rows.single['Giá lẻ'], 28900000);
      expect(rows.single['Quy trình tân trang'], 'Piano điện · 3 khâu');
    });
  });

  group('phép tính Hàng mới / Loại hàng', () {
    test('khoá hãng|model như API: bỏ dấu, hoa thường, khoảng trắng', () {
      expect(khoModelKey('Yamaha ', 'U 1H'), khoModelKey('YAMAHA', 'U1H'));
      expect(khoModelKey('Đông', 'A'), 'dong|a');
    });

    test('ngưỡng tồn lâu: riêng → loại cha → 90', () {
      const kinds = [
        KhoKind(id: 'p', name: 'Piano cơ', agedDays: 120),
        KhoKind(id: 'c', name: 'Upright', parentId: 'p'),
        KhoKind(id: 'g', name: 'Grand', parentId: 'p', agedDays: 200),
        KhoKind(id: 'e', name: 'Điện'),
      ];
      expect(khoAgedDaysOf(kinds, 'c'), 120);
      expect(khoAgedDaysOf(kinds, 'g'), 200);
      expect(khoAgedDaysOf(kinds, 'e'), 90);
      expect(khoKindTree(kinds).map((n) => (n.kind.id, n.depth)), [
        ('p', 0),
        ('c', 1),
        ('g', 1),
        ('e', 0),
      ]);
      expect(khoKindBranch(kinds, 'p'), {'p', 'c', 'g'});
    });

    test('lịch sử: mới nhất trước, hai vế chuyển kho thành một dòng', () {
      final rows = [for (final j in _ledgerJson) KhoItemLedgerRow.fromJson(j)];
      final h = khoItemHistory(rows);
      expect(h.map((x) => x.docCode), ['CK-0012', 'XK-0204', 'NK-0052']);
      expect(h.first.transfer, isTrue);
      expect(h.first.qty, 4);
      expect(h.first.fromWarehouseId, 'w1');
      expect(h.first.toWarehouseId, 'w2');
      expect(h[1].qty, -2);
      expect(h[2].value, 6500000);
      expect(khoItemHistory(rows, limit: 1), hasLength(1));
      expect(khoSignedQty(10), '+10');
      expect(khoSignedQty(-2), '−2');
    });

    test('tổng + phân đoạn của Hàng mới', () {
      final items = _itemsJson.map(KhoItem.fromJson).toList();
      final t = khoItemTotals(items);
      expect(t.models, 3);
      expect(t.qty, 16);
      expect(t.held, 2);
      expect(t.available, 14);
      expect(t.incoming, 2);
      expect(items.where(KhoItemTab.soldOut.matches).map((i) => i.id), [
        'it-led',
      ]);
      expect(items.where(KhoItemTab.incoming.matches).map((i) => i.id), [
        'it-p145',
      ]);
      expect(items.first.fullName, 'YAMAHA Ghế piano BC-1 · Đen');
      expect(items.first.stock.map((s) => s.qty), [10, 4]);
    });
  });

  group('Hàng mới (kho-new-goods)', () {
    testWidgets('khối tổng, phân đoạn, dòng mã, nhãn Bán lẻ, lịch sử', (
      t,
    ) async {
      final s = await _pump(t, home: const KhoNewGoodsPage());
      expect(find.text('Giá trị tồn'), findsOneWidget);
      expect(find.text('16.200.000đ'), findsOneWidget);
      expect(find.text('YAMAHA Ghế piano BC-1 · Đen'), findsOneWidget);
      // Đơn đang giữ ghi mã đơn (GET /orders/{id}).
      expect(find.text('N-0001 · tồn 14 · giữ DH-2026-0148'), findsOneWidget);
      Finder inRow(String id, String text) => find.descendant(
        of: find.byKey(ValueKey('kho-item-$id')),
        matching: find.text(text),
      );
      expect(inRow('it-ghe', 'Còn bán 12'), findsOneWidget);
      expect(inRow('it-ghe', 'Bán lẻ 4'), findsOneWidget);
      expect(inRow('it-led', 'Hết'), findsOneWidget);
      expect(inRow('it-p145', 'Sắp về'), findsOneWidget);
      expect(find.byKey(const ValueKey('kho-ng-history')), findsOneWidget);
      // Phân đoạn Hết chỉ còn mã hết hàng.
      await t.ensureVisible(find.byKey(const ValueKey('kho-ng-tab-soldOut')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('kho-ng-tab-soldOut')));
      await t.pumpAndSettle();
      expect(find.text('YAMAHA Ghế piano BC-1 · Đen'), findsNothing);
      expect(find.text('Đèn piano LED'), findsOneWidget);
      expect(find.byKey(const ValueKey('kho-ng-add')), findsOneWidget);
      expect(s.gets.any((g) => g.$1 == '/kho/items-ledger'), isTrue);
    });

    testWidgets('không kho.write: không có Nhập hàng mới', (t) async {
      await _pump(t, home: const KhoNewGoodsPage(), perms: const {'kho.read'});
      expect(find.byKey(const ValueKey('kho-ng-add')), findsNothing);
      // Không `kho.cost`: số lớn là Còn bán.
      expect(find.text('Giá trị tồn'), findsNothing);
    });
  });

  group('Nhập hàng mới (kho-ng-new)', () {
    testWidgets('mã có sẵn: nút sáng khi có đơn giá, gửi kèm khoá', (t) async {
      final s = await _pump(
        t,
        home: _open(
          KhoNewGoodsFormPage(item: KhoItem.fromJson(_itemsJson.first)),
        ),
      );
      await t.tap(find.text('Mở'));
      await t.pumpAndSettle();
      expect(find.text('Cần nhập đơn giá nhập (từ 1đ)'), findsOneWidget);
      FilledButton save() =>
          t.widget(find.byKey(const ValueKey('kho-ngf-save')));
      expect(save().onPressed, isNull);
      await t.enterText(find.byKey(const ValueKey('kho-ngf-price')), '650000');
      await t.pump();
      expect(find.text('650.000'), findsOneWidget);
      expect(find.text('Nhập kho · 1 chiếc'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('kho-ngf-save')));
      await t.pumpAndSettle();
      final w = s.writes.single;
      expect(w.key, 'POST /kho/new-goods');
      expect(w.body, {
        'date': '2026-12-07',
        'supplier_name': null,
        'lines': [
          {'item_id': 'it-ghe', 'qty': 1, 'price': 650000},
        ],
      });
      expect(w.headers[idempotencyHeader], isNotNull);
      // Nhập xong đóng màn.
      expect(find.byKey(const ValueKey('kho-ngf-save')), findsNothing);
    });

    testWidgets('không kho.cost: không ô đơn giá, gửi không giá (5B-3)', (
      t,
    ) async {
      final s = await _pump(
        t,
        home: _open(
          KhoNewGoodsFormPage(item: KhoItem.fromJson(_itemsJson.first)),
        ),
        perms: const {'kho.read', 'kho.write'},
      );
      await t.tap(find.text('Mở'));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('kho-ngf-price')), findsNothing);
      expect(
        find.text(
          'Không nhập giá: kế toán điền giá sau, khi đó hàng mới cộng vào tồn.',
        ),
        findsOneWidget,
      );
      await t.tap(find.byKey(const ValueKey('kho-ngf-save')));
      await t.pumpAndSettle();
      expect(s.writes.single.body, {
        'date': '2026-12-07',
        'supplier_name': null,
        'lines': [
          {'item_id': 'it-ghe', 'qty': 1},
        ],
      });
    });

    testWidgets('mã mới: thân item; 422 hiện dưới ô đơn giá và model', (
      t,
    ) async {
      final s = await _pump(
        t,
        home: const KhoNewGoodsFormPage(),
        extra: {
          'POST /kho/new-goods': (_) => const _Reply(422, {
            'message': 'Dữ liệu không hợp lệ.',
            'errors': {
              'lines.0.price': ['Đơn giá nhập phải từ 1đ.'],
              'model': ['Model này đã có trong Hàng mới.'],
            },
          }),
        },
      );
      await t.tap(find.text('Mã mới'));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const ValueKey('kho-ngf-brand')), 'Roland');
      await t.enterText(find.byKey(const ValueKey('kho-ngf-model')), 'FP-30X');
      await t.enterText(find.byKey(const ValueKey('kho-ngf-price')), '9000000');
      await t.pump();
      await t.tap(find.byKey(const ValueKey('kho-ngf-save')));
      await t.pumpAndSettle();
      final body = s.writes.single.body as Map;
      final line = (body['lines'] as List).single as Map;
      expect(line['item'], {
        'kind_id': 'k-pk',
        'brand': 'Roland',
        'model': 'FP-30X',
        'color': null,
        'ws': null,
        'rt': null,
      });
      expect(find.text('Đơn giá nhập phải từ 1đ.'), findsOneWidget);
      expect(find.text('Model này đã có trong Hàng mới.'), findsOneWidget);
      // Ở lại màn để sửa.
      expect(find.byKey(const ValueKey('kho-ngf-save')), findsOneWidget);
    });
  });

  group('Một model (kho-ng-item) + Dành bán lẻ + Sửa model', () {
    testWidgets('tồn theo kho, đơn giữ, lịch sử gộp chuyển kho', (t) async {
      await _pump(t, home: const KhoNewGoodsItemPage(itemId: 'it-ghe'));
      expect(find.text('12 chiếc'), findsOneWidget);
      expect(find.text('vốn BQ 650.000đ'), findsOneWidget);
      expect(find.text('1.500.000đ · 1.200.000đ'), findsOneWidget);
      expect(find.text('Kho chính'), findsOneWidget);
      expect(find.text('10 chiếc · giữ 2'), findsOneWidget);
      expect(find.text('Giữ cho DH-2026-0148'), findsOneWidget);
      expect(find.text('CK-0012 · Chuyển kho'), findsOneWidget);
      expect(
        find.text('06/12/2026 · từ Kho chính · sang Kho Q7'),
        findsOneWidget,
      );
      expect(find.text('XK-0204 · Xuất bán'), findsOneWidget);
      expect(find.text('−2'), findsOneWidget);
      expect(find.byKey(const ValueKey('kho-item-edit')), findsOneWidget);
      expect(find.byKey(const ValueKey('kho-item-receive')), findsOneWidget);
    });

    testWidgets('Dành bán lẻ: Dành hết → PUT retail-qty; 422 trong khay', (
      t,
    ) async {
      final s = await _pump(
        t,
        home: const KhoNewGoodsItemPage(itemId: 'it-ghe'),
        extra: {
          'PUT /kho/items/it-ghe/retail-qty': (o) {
            final n = (o.data as Map)['retail_qty'];
            return n == 14
                ? const _Reply(422, {
                    'message': 'x',
                    'errors': {
                      'retail_qty': ['Tối đa 13 chiếc (số đang tồn).'],
                    },
                  })
                : _itemsJson.first;
          },
        },
      );
      await t.tap(find.byKey(const ValueKey('kho-item-retail')));
      await t.pumpAndSettle();
      expect(find.text('0 = bán mọi kênh · tối đa 14'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('kho-retail-all')));
      await t.pump();
      await t.tap(find.byKey(const ValueKey('kho-retail-save')));
      await t.pumpAndSettle();
      expect(s.writes.last.body, {'retail_qty': 14});
      expect(find.text('Tối đa 13 chiếc (số đang tồn).'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('kho-retail-none')));
      await t.pump();
      await t.tap(find.byKey(const ValueKey('kho-retail-save')));
      await t.pumpAndSettle();
      expect(s.writes.last.body, {'retail_qty': 0});
      expect(find.byKey(const ValueKey('kho-retail-save')), findsNothing);
    });

    testWidgets('Sửa model: còn tồn thì Xoá model mờ; Lưu gửi đủ ô', (t) async {
      final s = await _pump(
        t,
        home: _open(KhoItemEditPage(item: KhoItem.fromJson(_itemsJson.first))),
      );
      await t.tap(find.text('Mở'));
      await t.pumpAndSettle();
      expect(
        find.text('Còn tồn hoặc đang giữ cho đơn, không xoá được'),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('kho-ie-delete')),
          matching: find.byType(InkWell),
        ),
        findsNothing,
      );
      await t.enterText(find.byKey(const ValueKey('kho-ie-rt')), '1600000');
      await t.pump();
      await t.tap(find.byKey(const ValueKey('kho-ie-save')));
      await t.pumpAndSettle();
      expect(s.writes.single.key, 'PUT /kho/items/it-ghe');
      expect(s.writes.single.body, {
        'kind_id': 'k-pk',
        'brand': 'YAMAHA',
        'model': 'Ghế piano BC-1',
        'color': 'Đen',
        'ws': 1200000,
        'rt': 1600000,
        'min_qty': 0,
        'photo': null,
      });
    });
  });

  testWidgets('Một model hết tồn: ⋯ Xoá model hỏi lại rồi DELETE, đóng màn', (
    t,
  ) async {
    final s = await _pump(
      t,
      home: _open(const KhoNewGoodsItemPage(itemId: 'it-led')),
      extra: {
        'GET /kho/items/it-led': (_) => {
          ..._itemsJson.last,
          'ledger': const <Object>[],
        },
        'DELETE /kho/items/it-led': (_) => {'deleted': true},
      },
    );
    await t.tap(find.text('Mở'));
    await t.pumpAndSettle();
    expect(find.text('Chưa có lần nhập xuất nào.'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('kho-item-more')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('kho-menu-delete')));
    await t.pumpAndSettle();
    expect(find.text('Xoá model Đèn piano LED?'), findsOneWidget);
    expect(find.text('Không khôi phục được.'), findsOneWidget);
    await t.tap(find.text('Xoá model').last);
    await t.pumpAndSettle();
    expect(s.writes.single.key, 'DELETE /kho/items/it-led');
    expect(find.byKey(const ValueKey('kho-item-more')), findsNothing);
  });

  group('Danh mục hàng (kho-catalog)', () {
    testWidgets('dòng mã: giá lẻ đủ số, sỉ · sàn, tân trang, Tồn N', (t) async {
      await _pump(t, home: const KhoCatalogPage());
      expect(find.text('YAMAHA U1H'), findsOneWidget);
      expect(find.text('28.900.000đ'), findsOneWidget);
      expect(find.text('sỉ 26.500.000đ · sàn 25.000.000đ'), findsOneWidget);
      expect(find.text('sỉ 33.000.000đ · 2 đang tân trang'), findsOneWidget);
      expect(find.text('Tồn 6'), findsOneWidget);
      expect(find.byKey(const ValueKey('kho-catalog-add')), findsOneWidget);
      await t.ensureVisible(
        find.byKey(const ValueKey('kho-catalog-kind-k-up')),
      );
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('kho-catalog-kind-k-up')));
      await t.pumpAndSettle();
      expect(find.text('TỒN LÂU SAU 180 NGÀY'), findsOneWidget);
      expect(find.byKey(const ValueKey('kho-catalog-edit-kind')), findsOne);
      expect(find.text('Ghế piano Yamaha'), findsNothing);
    });

    testWidgets('thiếu kho.settings: chỉ xem, không có Thêm mã hàng', (
      t,
    ) async {
      await _pump(t, home: const KhoCatalogPage(), perms: const {'kho.read'});
      expect(find.byKey(const ValueKey('kho-catalog-add')), findsNothing);
      await t.tap(find.byKey(const ValueKey('kho-catalog-more')));
      await t.pumpAndSettle();
      expect(find.text('Xuất Excel'), findsOneWidget);
      expect(find.text('Nhập Excel'), findsNothing);
      expect(find.text('Lấy mã từ tồn kho'), findsNothing);
    });

    testWidgets('Mã hàng mới: Lưu gửi POST; 422 dưới ô Mã hàng', (t) async {
      final s = await _pump(
        t,
        home: const KhoCatalogCodePage(defaultKind: 'k-up'),
        extra: {
          'POST /kho/catalog': (_) => const _Reply(422, {
            'message': 'x',
            'errors': {
              'model': ['Mã YAMAHA U1H đã có trong danh mục.'],
            },
          }),
        },
      );
      expect(find.text('Piano Upright cũ'), findsOneWidget);
      await t.enterText(find.byKey(const ValueKey('kho-code-brand')), 'YAMAHA');
      await t.enterText(find.byKey(const ValueKey('kho-code-model')), 'U1H');
      await t.enterText(find.byKey(const ValueKey('kho-code-rt')), '28900000');
      await t.pump();
      await t.tap(find.byKey(const ValueKey('kho-code-save')));
      await t.pumpAndSettle();
      final w = s.writes.single;
      expect(w.key, 'POST /kho/catalog');
      expect((w.body as Map)['kind_id'], 'k-up');
      expect((w.body as Map)['rt'], 28900000);
      expect(find.text('Mã YAMAHA U1H đã có trong danh mục.'), findsOneWidget);
    });

    testWidgets('Loại hàng đang dùng: nêu số, Xoá mờ; Lưu gửi PUT', (t) async {
      final s = await _pump(
        t,
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showKhoKindSheet(
              context,
              kind: KhoKind.fromJson(_kindsJson[1]),
            ),
            child: const Text('Mở'),
          ),
        ),
      );
      await t.tap(find.text('Mở'));
      await t.pumpAndSettle();
      expect(find.text('Sửa loại hàng'), findsOneWidget);
      expect(
        find.textContaining('Đang dùng ở 3 mã hàng, 8 cây đàn'),
        findsOneWidget,
      );
      expect(find.textContaining('không xoá được'), findsOneWidget);
      await t.enterText(find.byKey(const ValueKey('kho-kind-aged')), '200');
      await t.tap(find.byKey(const ValueKey('kho-kind-save')));
      await t.pumpAndSettle();
      expect(s.writes.single.key, 'PUT /kho/kinds/k-up');
      expect(s.writes.single.body, {
        'name': 'Piano Upright cũ',
        'parent_id': 'k-pc',
        'tracking': 'unit',
        'refurb_tpl': 'acoustic',
        'warranty_months': 12,
        'aged_days': 200,
      });
    });

    testWidgets('Lấy mã từ tồn kho: bỏ một model → POST chỉ khoá đã chọn', (
      t,
    ) async {
      final s = await _pump(
        t,
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showKhoCatalogPullSheet(context),
            child: const Text('Mở'),
          ),
        ),
      );
      await t.tap(find.text('Mở'));
      await t.pumpAndSettle();
      expect(find.text('đã chọn 2 / 2 model'), findsOneWidget);
      expect(find.text('Thêm 2 model vào danh mục'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('kho-pull-kawai|ca48a')));
      await t.pump();
      expect(find.text('Thêm 1 model vào danh mục'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('kho-pull-submit')));
      await t.pumpAndSettle();
      expect(s.writes.single.body, {
        'keys': ['yamaha|u2h'],
      });
    });

    testWidgets('Nhập danh mục: Sẽ nhập N mã, bỏ qua có lý do, gửi từng mã', (
      t,
    ) async {
      final parsed = khoParseCatalogSheet(
        [
          ['Loại hàng', 'Hãng', 'Mã hàng', 'Giá lẻ'],
          ['Piano Upright cũ', 'YAMAHA', 'U1H', '29000000'],
          ['Piano Upright cũ', 'KAWAI', 'K-500', '60000000'],
          ['Grand cũ', 'YAMAHA', 'C3', ''],
        ],
        kinds: [for (final k in _kindsJson) KhoKind.fromJson(k)],
        existing: [for (final c in _catalogJson) KhoCatalogEntry.fromJson(c)],
      );
      final s = await _pump(
        t,
        home: _open(
          KhoCatalogImportPage(source: 'danh-muc.xlsx', parsed: parsed),
        ),
      );
      await t.tap(find.text('Mở'));
      await t.pumpAndSettle();
      expect(find.text('2 mã'), findsOneWidget);
      expect(find.text('Loại không có'), findsOneWidget);
      // Nhãn ô số + nhãn dòng.
      expect(find.text('Cập nhật'), findsNWidgets(2));
      expect(find.text('Thêm mới'), findsNWidgets(2));
      await t.tap(find.byKey(const ValueKey('kho-cimp-run')));
      await t.pumpAndSettle();
      expect(s.writes.map((w) => w.key), [
        'PUT /kho/catalog/c-u1',
        'POST /kho/catalog',
      ]);
      expect(find.byKey(const ValueKey('kho-cimp-run')), findsNothing);
    });
  });
}

// ------------------------------------------------------------------ dữ liệu

const _perms = {
  'kho.read',
  'kho.write',
  'kho.adjust',
  'kho.cost',
  'kho.settings',
  'orders.read',
};

final _ledgerJson = <Map<String, dynamic>>[
  {
    'id': 'l1',
    'date': '2026-12-04',
    'doc_id': 'd1',
    'doc_type': 'NK',
    'doc_code': 'NK-0052',
    'kind': 'in',
    'item_id': 'it-ghe',
    'warehouse_id': 'w1',
    'qty_in': 10,
    'qty_out': 0,
    'value_in': 6500000,
    'value_out': 0,
  },
  {
    'id': 'l2',
    'date': '2026-12-05',
    'doc_id': 'd2',
    'doc_type': 'XK',
    'doc_code': 'XK-0204',
    'kind': 'out',
    'item_id': 'it-ghe',
    'warehouse_id': 'w1',
    'qty_in': 0,
    'qty_out': 2,
    'value_in': 0,
    'value_out': 1300000,
  },
  {
    'id': 'l3',
    'date': '2026-12-06',
    'doc_id': 'd3',
    'doc_type': 'CK',
    'doc_code': 'CK-0012',
    'kind': 'transfer_out',
    'item_id': 'it-ghe',
    'warehouse_id': 'w1',
    'qty_in': 0,
    'qty_out': 4,
  },
  {
    'id': 'l4',
    'date': '2026-12-06',
    'doc_id': 'd3',
    'doc_type': 'CK',
    'doc_code': 'CK-0012',
    'kind': 'transfer_in',
    'item_id': 'it-ghe',
    'warehouse_id': 'w2',
    'qty_in': 4,
    'qty_out': 0,
  },
];

final _itemsJson = <Map<String, dynamic>>[
  {
    'id': 'it-ghe',
    'code': 'N-0001',
    'kind_id': 'k-pk',
    'brand': 'YAMAHA',
    'model': 'Ghế piano BC-1',
    'color': 'Đen',
    'ws': 1200000,
    'rt': 1500000,
    'avg_cost': 650000,
    'stock': [
      {'warehouse_id': 'w1', 'qty': 10, 'held': 2, 'retail_qty': 4},
      {'warehouse_id': 'w2', 'qty': 4, 'held': 0, 'retail_qty': 0},
    ],
    'qty': 14,
    'held': 2,
    'available': 12,
    'retail_qty': 4,
    'value': 9100000,
    'incoming': 0,
    'held_orders': ['dh-148'],
  },
  {
    'id': 'it-p145',
    'code': 'N-0002',
    'kind_id': 'k-pk',
    'brand': 'YAMAHA',
    'model': 'P-145',
    'color': '',
    'rt': 11900000,
    'avg_cost': 3550000,
    'stock': [
      {'warehouse_id': 'w1', 'qty': 2, 'held': 0, 'retail_qty': 0},
    ],
    'qty': 2,
    'held': 0,
    'available': 2,
    'value': 7100000,
    'incoming': 2,
    'incoming_lots': ['NK43827'],
  },
  {
    'id': 'it-led',
    'code': 'N-0003',
    'kind_id': 'k-pk',
    'brand': '',
    'model': 'Đèn piano LED',
    'color': '',
    'qty': 0,
    'held': 0,
    'available': 0,
    'value': 0,
    'incoming': 0,
  },
];

final _kindsJson = <Map<String, dynamic>>[
  {
    'id': 'k-pc',
    'name': 'Piano cơ',
    'tracking': 'unit',
    'refurb_tpl': 'acoustic',
    'aged_days': 90,
  },
  {
    'id': 'k-up',
    'name': 'Piano Upright cũ',
    'parent_id': 'k-pc',
    'tracking': 'unit',
    'refurb_tpl': 'acoustic',
    'aged_days': 180,
    'warranty_months': 12,
  },
  {'id': 'k-pk', 'name': 'Phụ kiện', 'tracking': 'qty', 'refurb_tpl': 'none'},
];

final _catalogJson = <Map<String, dynamic>>[
  {
    'id': 'c-u1',
    'kind_id': 'k-up',
    'brand': 'YAMAHA',
    'model': 'U1H',
    'name': 'YAMAHA U1H',
    'ws': 26500000,
    'rt': 28900000,
    'floor': 25000000,
  },
  {
    'id': 'c-u3',
    'kind_id': 'k-up',
    'brand': 'YAMAHA',
    'model': 'U3H',
    'name': 'YAMAHA U3H',
    'ws': 33000000,
    'rt': 35500000,
  },
  {
    'id': 'c-ghe',
    'kind_id': 'k-pk',
    'brand': 'YAMAHA',
    'model': 'Ghế piano BC-1',
    'name': 'Ghế piano Yamaha',
    'rt': 1500000,
  },
];

Map<String, Object? Function(RequestOptions o)> _routes() => {
  'GET /kho/meta': (_) => {
    'kinds': _kindsJson,
    'warehouses': [
      {'id': 'w1', 'name': 'Kho chính', 'is_default': true, 'off': false},
      {'id': 'w2', 'name': 'Kho Q7', 'is_default': false, 'off': false},
    ],
    'multi_warehouse': true,
    'can': {'read': true, 'cost': true, 'write': true, 'adjust': true},
    'doc_types': [
      {'type': 'NK', 'label': 'Nhập hàng mới'},
      {'type': 'XK', 'label': 'Xuất bán'},
      {'type': 'CK', 'label': 'Chuyển kho'},
    ],
  },
  'GET /kho/items': (_) => _itemsJson,
  'GET /kho/items-ledger': (_) => [
    {..._ledgerJson[1], 'name': 'YAMAHA Ghế piano BC-1 Đen'},
  ],
  'GET /kho/items/it-ghe': (_) => {..._itemsJson.first, 'ledger': _ledgerJson},
  'GET /orders/dh-148': (_) => {
    'id': 'dh-148',
    'code': 'DH-2026-0148',
    'customer_name': 'Phạm Minh Đức',
  },
  'POST /kho/new-goods': (_) => {'id': 'nk-53', 'code': 'NK-0053'},
  'PUT /kho/items/it-ghe': (_) => _itemsJson.first,
  'GET /kho/kinds': (_) => _kindsJson,
  'GET /kho/kinds/k-up/usage': (_) => {
    'catalog': 3,
    'units': 8,
    'items': 0,
    'lots': 2,
    'children': 0,
    'deletable': false,
  },
  'PUT /kho/kinds/k-up': (_) => _kindsJson[1],
  'GET /kho/catalog': (_) => _catalogJson,
  'POST /kho/catalog': (_) => _catalogJson.first,
  'PUT /kho/catalog/c-u1': (_) => _catalogJson.first,
  'GET /kho/stats': (_) => {
    'warehouses': <String, Object>{},
    'kinds': <String, Object>{},
    'models': {'yamaha|u1h': 6, 'yamaha|u3h': 4},
    'refurb': {'yamaha|u3h': 2},
  },
  'GET /kho/catalog-pull': (_) => [
    {
      'key': 'yamaha|u2h',
      'brand': 'YAMAHA',
      'model': 'U2H',
      'kind_id': 'k-up',
      'size': '125',
      'pedal': '3',
      'rt': 31900000,
      'units': 2,
    },
    {
      'key': 'kawai|ca48a',
      'brand': 'KAWAI',
      'model': 'CA48A',
      'kind_id': 'k-up',
      'rt': 17500000,
      'units': 1,
    },
  ],
  'POST /kho/catalog-pull': (_) => {'created': 1},
};

// ------------------------------------------------------------------ dựng

/// Nút "Mở" đẩy [page] lên (màn form đóng bằng pop).
Widget _open(Widget page) => Builder(
  builder: (context) => TextButton(
    onPressed: () => Navigator.of(
      context,
    ).push<void>(MaterialPageRoute(builder: (_) => page)),
    child: const Text('Mở'),
  ),
);

Future<_Server> _pump(
  WidgetTester t, {
  required Widget home,
  Set<String> perms = _perms,
  Map<String, Object? Function(RequestOptions o)> extra = const {},
}) async {
  t.view.physicalSize = const Size(390, 2000);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final server = _Server({..._routes(), ...extra});
  final dio = Dio(BaseOptions(baseUrl: 'http://api.test'))
    ..httpClientAdapter = server;
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        khoApiProvider.overrideWithValue(
          KhoApi(ApiClient(dio), IdempotencyKeys()),
        ),
        khoTodayProvider.overrideWithValue('2026-12-07'),
        inventoryTodayProvider.overrideWithValue(DateTime(2026, 12, 7, 10)),
        bytesFileSaverProvider.overrideWithValue(
          ({required fileName, required bytes}) async => true,
        ),
        sessionProvider.overrideWithValue(
          Session(
            status: SessionStatus.authenticated,
            policy: AccessPolicy(perms),
            apiCapabilities: const {'kho', 'kho.dot3a', 'kho.dot4'},
          ),
        ),
      ],
      child: MaterialApp(home: Scaffold(body: home)),
    ),
  );
  await t.pumpAndSettle();
  return server;
}

typedef _Write = ({String key, Object? body, Map<String, dynamic> headers});

class _Reply {
  const _Reply(this.code, this.body);
  final int code;
  final Map<String, Object?> body;
}

/// Máy chủ giả theo "METHOD /path": ghi lượt đọc và lượt ghi.
class _Server implements HttpClientAdapter {
  _Server(this.routes);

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
    if (route == null) return _json({'success': false, 'message': key}, 404);
    final out = route(options);
    if (out is _Reply) return _json({'success': false, ...out.body}, out.code);
    return _json({'success': true, 'data': out});
  }

  @override
  void close({bool force = false}) {}
}
