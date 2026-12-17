import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/core/error/app_exception.dart';
import 'package:omni_app/design/components/components.dart';
import 'package:omni_app/modules/inventory/application/inventory_providers.dart';
import 'package:omni_app/modules/inventory/domain/inventory_models.dart';
import 'package:omni_app/modules/inventory/domain/inventory_permissions.dart';
import 'package:omni_app/modules/inventory/domain/sell_lines.dart';
import 'package:omni_app/modules/inventory/presentation/widgets/sell_sheet.dart';
import 'package:omni_app/security/permissions/access_policy.dart';
import 'package:omni_app/security/session/session_controller.dart';

import 'fake_inventory_api.dart';

/// Sheet "Bán / Đặt trước" dùng chung (Kho mới — Kho cũ gỡ 03/12/2026): chọn
/// khách, thêm vào đơn đang mở, hàng chưa về không tạo đơn, tạo nhanh khách.
/// Giữ đến + cọc + giá theo loại khách: `orders/don_dat_truoc_test.dart`.
void main() {
  const inStock = InventoryUnit(
    id: 's1',
    lotId: 'l61',
    maker: 'YAMAHA',
    model: 'U3H',
    serial: '2076942',
    listPrice: 35500000,
    place: UnitPlace.inStock,
  );
  const incoming = InventoryUnit(
    id: 'e7',
    lotId: 'l64',
    lineNo: 11,
    maker: 'YAMAHA',
    model: 'ELS01',
    listPrice: 13500000,
  );
  const long = InventoryCustomer(
    id: 'c1',
    name: 'Nhạc cụ Hoàng Long',
    phone: '0903 112 233',
  );

  const all = InventoryPerms(read: true, reserve: true, sell: true);

  Future<FakeInventoryApi> pump(
    WidgetTester t, {
    required List<InventoryUnit> units,
    InventoryPerms perms = all,
    bool approve = true,
    List<OpenOrder> open = const [],
    List<InventoryCustomer> customers = const [long],
  }) async {
    t.view.physicalSize = const Size(390, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final api = FakeInventoryApi(customers: [...customers], openOrders: open);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          inventoryApiProvider.overrideWithValue(api),
          inventoryPermsProvider.overrideWithValue(perms),
          accessProvider.overrideWithValue(
            AccessPolicy({if (approve) 'orders.approve'}),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: FilledButton(
                  onPressed: () => openSellSheet(context, units: units),
                  child: const Text('mở'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('mở'));
    await t.pumpAndSettle();
    return api;
  }

  Future<void> pickLong(WidgetTester t) async {
    await t.tap(find.byKey(const ValueKey('inv-cust-c1')));
    await t.pumpAndSettle();
  }

  FilledButton saveButton(WidgetTester t) =>
      t.widget<FilledButton>(find.byKey(const ValueKey('inv-sell-save')));

  testWidgets('chưa chọn khách thì không lưu được; không còn Đặt trước rời', (
    t,
  ) async {
    await pump(t, units: [inStock]);

    expect(find.text('35.500.000đ'), findsWidgets);
    expect(saveButton(t).onPressed, isNull);

    await pickLong(t);
    expect(find.text('Nhạc cụ Hoàng Long'), findsOneWidget);
    expect(find.text('Đổi'), findsOneWidget);
    expect(saveButton(t).onPressed, isNotNull);
    // Giữ hàng luôn gắn một đơn: không có kiểu "Đặt trước" rời, không "Bỏ giữ".
    expect(find.text('Đặt trước'), findsNothing);
    expect(find.byKey(const ValueKey('inv-sell-release')), findsNothing);
    expect(find.byKey(const ValueKey('inv-sell-retail')), findsNothing);
  });

  group('KH-11: khách đại lý không mua cây Dành bán lẻ', () {
    const retail = InventoryUnit(
      id: 's2',
      lotId: 'l61',
      maker: 'KAWAI',
      model: 'K300',
      serial: '9911',
      listPrice: 52000000,
      wholesalePrice: 47000000,
      place: UnitPlace.inStock,
      retailOnly: true,
    );
    const dealer = InventoryCustomer(
      id: 'c2',
      name: 'Đại lý Minh Châu',
      phone: '0911 000 111',
      priceTier: 'dealer',
    );

    testWidgets('chọn khách đại lý: cây Dành bán lẻ bị khoá, không lưu được', (
      t,
    ) async {
      final api = await pump(
        t,
        units: [inStock, retail],
        customers: const [long, dealer],
      );
      // Chưa chọn khách: chỉ ghi chú, chưa khoá.
      expect(find.text('9911 · Dành bán lẻ'), findsOneWidget);

      await t.tap(find.byKey(const ValueKey('inv-cust-c2')));
      await t.pumpAndSettle();
      expect(
        find.text('9911 · Dành bán lẻ, khách đại lý không mua được'),
        findsOneWidget,
      );
      expect(saveButton(t).onPressed, isNull);
      final row = t.widget<OmniGroupRow>(
        find.byKey(const ValueKey('inv-sell-price-s2')),
      );
      expect(row.destructive, isTrue);
      expect(api.sells, isEmpty);

      // Đổi sang khách lẻ: mở khoá.
      await t.tap(find.text('Đổi'));
      await t.pumpAndSettle();
      await pickLong(t);
      expect(find.text('9911 · Dành bán lẻ'), findsOneWidget);
      expect(saveButton(t).onPressed, isNotNull);
    });

    testWidgets('khách đại lý: chạm cây bị khoá → Sửa cây → Gỡ khỏi đơn, '
        'lưu được (Tạo đơn 9)', (t) async {
      final api = await pump(
        t,
        units: [inStock, retail],
        customers: const [long, dealer],
      );
      await t.tap(find.byKey(const ValueKey('inv-cust-c2')));
      await t.pumpAndSettle();
      expect(saveButton(t).onPressed, isNull);
      await t.tap(find.byKey(const ValueKey('inv-sell-price-s2')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('sell-unit-remove')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('inv-sell-price-s2')), findsNothing);
      expect(saveButton(t).onPressed, isNotNull);
      await t.tap(find.byKey(const ValueKey('inv-sell-save')));
      await t.pumpAndSettle();
      expect(sentUnits(api.sells.single).keys, ['s1']);
    });

    testWidgets('khách đại lý, không có cây Dành bán lẻ: lưu được', (t) async {
      await pump(t, units: [inStock], customers: const [dealer]);
      await t.tap(find.byKey(const ValueKey('inv-cust-c2')));
      await t.pumpAndSettle();
      expect(saveButton(t).onPressed, isNotNull);
    });
  });

  testWidgets('khách có đơn đang mở: Thêm vào đơn gửi order_id', (t) async {
    final api = await pump(
      t,
      units: [inStock],
      open: const [OpenOrder(id: 'o9', code: 'DH-1042')],
    );
    await pickLong(t);

    await t.tap(find.text('Thêm vào DH-1042'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('inv-sell-save')));
    await t.pumpAndSettle();

    expect(api.sells, isEmpty);
    expect(api.appends.single['order_id'], 'o9');
    expect(api.appends.single['prices'], {'s1': 35500000});
    expect(find.text('Đã thêm hàng vào đơn DH-1042.'), findsOneWidget);
  });

  testWidgets('hàng chưa về: không tạo đơn được', (t) async {
    final api = await pump(t, units: [incoming]);
    await pickLong(t);

    expect(find.text('#11'), findsOneWidget);
    expect(saveButton(t).onPressed, isNull);
    expect(api.sells, isEmpty);
  });

  testWidgets('không có quyền tạo đơn: không lưu được', (t) async {
    await pump(t, units: [inStock], perms: const InventoryPerms(read: true));
    await pickLong(t);

    expect(saveButton(t).onPressed, isNull);
  });

  testWidgets('tạo nhanh khách từ chữ đã gõ', (t) async {
    final api = await pump(t, units: [inStock]);

    await t.enterText(
      find.descendant(
        of: find.byKey(const ValueKey('inv-sell-customer-search')),
        matching: find.byType(EditableText),
      ),
      'Anh Bình',
    );
    await t.pump(const Duration(milliseconds: 400));
    await t.pumpAndSettle();
    await t.tap(find.text('Tạo khách: Anh Bình'));
    await t.pumpAndSettle();

    final name = t.widget<TextField>(
      find.byKey(const ValueKey('inv-new-name')),
    );
    expect(name.controller!.text, 'Anh Bình');
    await t.enterText(
      find.byKey(const ValueKey('inv-new-phone')),
      '0909778345',
    );
    await t.tap(find.byKey(const ValueKey('inv-new-save')));
    await t.pumpAndSettle();

    expect(api.created.single, ('Anh Bình', '0909778345'));
    expect(find.text('Anh Bình'), findsOneWidget);
    expect(saveButton(t).onPressed, isNotNull);
  });

  // ---------------- KHO-2: đúng form web `sell-units-dialog` ----------------

  const both = InventoryUnit(
    id: 's3',
    lotId: 'l61',
    maker: 'YAMAHA',
    model: 'U3H',
    serial: '2076942',
    listPrice: 35500000,
    wholesalePrice: 32000000,
    place: UnitPlace.inStock,
  );

  testWidgets('Giá theo: một chạm đổi giá lẻ ↔ giá sỉ', (t) async {
    await pump(t, units: [both]);
    await pickLong(t);
    expect(find.text('35.500.000đ'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('inv-sell-tier-wholesale')));
    await t.pumpAndSettle();
    expect(find.text('32.000.000đ'), findsOneWidget);
    expect(find.text('Tạo đơn · 32.000.000đ'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('inv-sell-tier-retail')));
    await t.pumpAndSettle();
    expect(find.text('Tạo đơn · 35.500.000đ'), findsOneWidget);
  });

  Future<void> pickVat(WidgetTester t, String label) async {
    final row = find.byKey(const ValueKey('inv-sell-vat'));
    await t.ensureVisible(row);
    await t.pumpAndSettle();
    await t.tap(row);
    await t.pumpAndSettle();
    await t.tap(find.text(label));
    await t.pumpAndSettle();
  }

  Future<void> saveWithHold(WidgetTester t) async {
    // Chưa cọc: "Giữ đến" đã điền sẵn hôm nay + 7, gửi luôn.
    await t.tap(find.byKey(const ValueKey('inv-sell-save')));
    await t.pumpAndSettle();
  }

  testWidgets('Xuất hóa đơn VAT 8%: nút mang tổng gồm VAT, gửi vat_mode', (
    t,
  ) async {
    final api = await pump(t, units: [both]);
    await pickLong(t);
    await pickVat(t, 'Mặc định 8%');
    // 35.500.000 × 1,08 (làm tròn đồng như `OrderMoney::vatFor`).
    expect(find.text('Tạo đơn · 38.340.000đ'), findsOneWidget);
    expect(find.text('Mặc định 8% · 2.840.000đ'), findsOneWidget);
    await saveWithHold(t);
    expect(api.sells.single['vat_mode'], '8');
    expect(api.sells.single.containsKey('vat_amount'), isFalse);
  });

  testWidgets('Thêm vào đơn có sẵn: không VAT, cọc ghi ở trang đơn', (t) async {
    await pump(
      t,
      units: [both],
      open: const [OpenOrder(id: 'o9', code: 'DH-1042')],
    );
    await pickLong(t);
    expect(find.byKey(const ValueKey('inv-sell-vat')), findsOneWidget);
    await t.tap(find.text('Thêm vào DH-1042'));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('inv-sell-vat')), findsNothing);
    expect(
      find.text('Thêm vào đơn có sẵn: ghi cọc ở trang đơn.'),
      findsOneWidget,
    );
  });

  testWidgets('422 vat_amount: câu dưới dòng VAT, sheet ở lại', (t) async {
    final api = await pump(t, units: [both]);
    api.sellError = const ValidationException(
      'Số tiền VAT vượt tiền hàng.',
      errors: {
        'vat_amount': ['Số tiền VAT vượt tiền hàng.'],
      },
    );
    await pickLong(t);
    await pickVat(t, 'Tự nhập số tiền');
    for (final d in '99'.split('')) {
      await t.tap(find.byKey(ValueKey('inv-key-$d')));
    }
    await t.pump();
    await t.tap(find.byKey(const ValueKey('inv-keypad-done')));
    await t.pumpAndSettle();
    await saveWithHold(t);
    expect(api.sells.single['vat_mode'], 'custom');
    expect(api.sells.single['vat_amount'], 99);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('inv-sell-vat')),
        matching: find.text('Số tiền VAT vượt tiền hàng.'),
      ),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('inv-sell-save')), findsOneWidget);
  });

  testWidgets('409 cây vừa bị giữ: báo rõ, đóng sheet', (t) async {
    final api = await pump(t, units: [both]);
    api.sellError = const RequestRejectedException('Conflict', code: '409');
    await pickLong(t);
    await saveWithHold(t);
    expect(find.byKey(const ValueKey('inv-sell-save')), findsNothing);
    expect(
      find.text(
        'Có cây vừa được giữ cho đơn khác. Danh sách đã tải lại, chọn lại '
        'cây còn bán.',
      ),
      findsOneWidget,
    );
  });

  test('lỗi 422 gắn về đúng dòng của sheet', () {
    const lines = <SellLine>[
      SellUnitLine(key: 'unit.s1', name: 'U3H', unitPrice: 1, unitId: 's1'),
      SellItemLine(
        key: 'item.1',
        name: 'Ghế',
        unitPrice: 1,
        qty: 3,
        itemId: 'p1',
      ),
      SellFreeLine(key: 'free.0', name: 'Phí', unitPrice: 1, qty: 1),
    ];
    const errors = ValidationException(
      'x',
      errors: {
        'lines': ['Đơn cần ít nhất một dòng.'],
        'lines.0.unit_id': ['Cây dành bán lẻ.'],
        'lines.1.qty': ['Chỉ còn 2 chiếc còn bán.'],
        'lines.9.qty': ['Dòng lạ.'],
        'vat_mode': ['VAT không hợp lệ.'],
        'account_id': ['Chọn tài khoản.'],
        'hold_until': ['Ngày giữ không hợp lệ.'],
        'deliver_on': ['Ngày giao không hợp lệ.'],
        'customer_id': ['Khách không tồn tại.'],
      },
    );
    expect(sellFieldErrors(errors, const {'lines': lines}), {
      'units': 'Đơn cần ít nhất một dòng.\nDòng lạ.',
      'unit.s1': 'Cây dành bán lẻ.',
      'item.1': 'Chỉ còn 2 chiếc còn bán.',
      'vat': 'VAT không hợp lệ.',
      'deposit': 'Chọn tài khoản.',
      'hold': 'Ngày giữ không hợp lệ.',
      'deliver': 'Ngày giao không hợp lệ.',
    });
  });

  test('lỗi của lượt thêm vào đơn gắn theo từng mảng gửi đi', () {
    const draft = AppendOrderDraft(
      customerId: 'c1',
      orderId: 'o9',
      lines: [
        SellFreeLine(key: 'free.0', name: 'Phí', unitPrice: 1, qty: 1),
        SellUnitLine(key: 'unit.s1', name: 'U3H', unitPrice: 1, unitId: 's1'),
        SellLotItemLine(
          key: 'lot.0',
          name: 'Ghế',
          unitPrice: 1,
          qty: 2,
          lotId: 'l1',
          nid: 'n1',
        ),
      ],
    );
    const errors = ValidationException(
      'x',
      errors: {
        'unit_ids.0': ['Cây vừa được giữ.'],
        'lot_lines.0.qty': ['Vượt số còn mở bán.'],
        'free_lines.0.name': ['Thiếu tên.'],
      },
    );
    expect(sellFieldErrors(errors, draft.groups), {
      'unit.s1': 'Cây vừa được giữ.',
      'lot.0': 'Vượt số còn mở bán.',
      'free.0': 'Thiếu tên.',
    });
  });

  testWidgets('người không duyệt được: nút Gửi duyệt, báo đã gửi duyệt', (
    t,
  ) async {
    final api = await pump(t, units: [both], approve: false);
    api.sellWaiting = true;
    await pickLong(t);
    expect(find.text('Gửi duyệt · 35.500.000đ'), findsOneWidget);
    expect(
      find.textContaining('Đơn chờ quản lý duyệt. Hàng được giữ ngay.'),
      findsOneWidget,
    );
    await saveWithHold(t);
    expect(api.sells, hasLength(1));
    expect(find.text('Đã gửi duyệt đơn DH-1043.'), findsOneWidget);
  });
}
