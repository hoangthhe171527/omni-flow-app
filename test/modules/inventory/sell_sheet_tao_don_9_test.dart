import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/modules/inventory/application/inventory_providers.dart';
import 'package:omni_app/modules/inventory/application/kho_providers.dart';
import 'package:omni_app/modules/inventory/domain/inventory_models.dart';
import 'package:omni_app/modules/inventory/domain/inventory_permissions.dart';
import 'package:omni_app/modules/inventory/domain/kho_models.dart';
import 'package:omni_app/modules/inventory/presentation/widgets/sell_sheet.dart';
import 'package:omni_app/security/permissions/access_policy.dart';
import 'package:omni_app/security/session/session_controller.dart';

import 'fake_inventory_api.dart';

/// Tạo đơn 9 bổ sung trên app (artifact UtmaPq5rFSWZqMFMMxcipk đã duyệt
/// 11/12/2026): vốn · lãi, cảnh báo dưới sàn + hỏi lại, vượt hạn mức nợ,
/// Dòng khác, Nguyên kiện, "Đã gồm VAT", "Lưu thành báo giá", thêm cây bằng
/// serial.
void main() {
  const unit = InventoryUnit(
    id: 'u-1',
    lotId: 'l61',
    maker: 'KAWAI',
    model: 'KS-2F',
    serial: 'KS2F-7231',
    listPrice: 35500000,
    place: UnitPlace.inStock,
    cost: 22000000,
    floor: 30000000,
  );
  const dung = InventoryCustomer(
    id: 'c1',
    name: 'Anh Dũng Hoàng',
    phone: '0903 112 233',
  );
  const perms = InventoryPerms(read: true, reserve: true, sell: true);

  Future<FakeInventoryApi> pump(
    WidgetTester t, {
    KhoPerms kho = const KhoPerms(read: true, write: true, cost: true),
    bool quote = true,
    ({int debt, int? limit})? credit,
    KhoApi? khoApi,
  }) async {
    t.view.physicalSize = const Size(390, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final api = FakeInventoryApi(customers: const [dung])..credit = credit;
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          inventoryApiProvider.overrideWithValue(api),
          inventoryPermsProvider.overrideWithValue(perms),
          accessProvider.overrideWithValue(
            const AccessPolicy({'orders.approve'}),
          ),
          khoPermsProvider.overrideWithValue(kho),
          sellQuoteAllowedProvider.overrideWithValue(quote),
          khoMetaProvider.overrideWith((ref) async => const KhoMeta()),
          if (khoApi != null) khoApiProvider.overrideWithValue(khoApi),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: FilledButton(
                  onPressed: () => openSellSheet(context, units: [unit]),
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
    await t.tap(find.byKey(const ValueKey('inv-cust-c1')));
    await t.pumpAndSettle();
    return api;
  }

  Future<void> tapKey(WidgetTester t, String key) async {
    final f = find.byKey(ValueKey(key));
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    await t.tap(f);
    await t.pumpAndSettle();
  }

  /// Gõ số trên bàn phím tiền (xoá số cũ trước).
  Future<void> typeKeypad(WidgetTester t, String digits) async {
    for (var i = 0; i < 12; i++) {
      await t.tap(find.byKey(const ValueKey('inv-key-del')));
    }
    for (final d in digits.split('')) {
      await t.tap(find.byKey(ValueKey('inv-key-$d')));
    }
    await t.pump();
    await t.tap(find.byKey(const ValueKey('inv-keypad-done')));
    await t.pumpAndSettle();
  }

  testWidgets('vốn · lãi trên dòng cây, lợi nhuận dự kiến ở nhóm Tổng', (
    t,
  ) async {
    await pump(t);
    expect(
      find.text('KS2F-7231 · vốn 22.000.000đ · lãi +13.500.000đ'),
      findsOneWidget,
    );
    expect(find.text('lãi +13.500.000đ'), findsOneWidget);
    expect(find.byKey(const ValueKey('inv-sell-profit')), findsOneWidget);
    expect(find.text('+13.500.000đ'), findsOneWidget);
  });

  testWidgets('không có kho.cost: không vốn, không lãi, không nhóm Tổng', (
    t,
  ) async {
    await pump(t, kho: const KhoPerms(read: true));
    expect(find.textContaining('vốn'), findsNothing);
    expect(find.byKey(const ValueKey('inv-sell-total')), findsNothing);
  });

  testWidgets(
    'Đã gồm VAT: gửi giá chưa VAT + vat_mode custom, tổng giữ nguyên',
    (t) async {
      final api = await pump(t);
      await tapKey(t, 'inv-sell-vat');
      await t.tap(find.text('Đã gồm VAT'));
      await t.pumpAndSettle();
      expect(find.text('Tạo đơn · 35.500.000đ'), findsOneWidget);
      expect(find.byKey(const ValueKey('inv-sell-vat-goods')), findsOneWidget);
      expect(find.text('32.870.370đ'), findsOneWidget);
      expect(find.text('2.629.630đ'), findsOneWidget);
      await tapKey(t, 'inv-sell-save');
      final sent = api.sells.single;
      expect(sentUnits(sent), {'u-1': 32870370});
      expect(sent['vat_mode'], 'custom');
      expect(sent['vat_amount'], 2629630);
    },
  );

  testWidgets('Dòng khác + Nguyên kiện đi kèm lệnh tạo đơn', (t) async {
    final api = await pump(t);
    await tapKey(t, 'inv-sell-add-extra');
    await t.enterText(
      find.byKey(const ValueKey('extra-line-name-input')),
      'Phí vận chuyển',
    );
    await tapKey(t, 'extra-line-price');
    await typeKeypad(t, '500000');
    await tapKey(t, 'extra-line-save');
    expect(find.text('Phí vận chuyển'), findsOneWidget);
    expect(find.text('DÒNG KHÁC · 1'), findsOneWidget);

    await tapKey(t, 'inv-sell-price-u-1');
    expect(find.text('Giá sàn'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('sell-unit-intact')));
    await t.pumpAndSettle();
    await tapKey(t, 'sell-unit-done');
    expect(find.textContaining('Nguyên kiện'), findsOneWidget);

    expect(find.text('Tạo đơn · 36.000.000đ'), findsOneWidget);
    await tapKey(t, 'inv-sell-save');
    final sent = api.sells.single;
    expect(sent['lines'], [
      {'unit_id': 'u-1', 'intact': true, 'unit_price': 35500000},
      {'name': 'Phí vận chuyển', 'qty': 1, 'unit_price': 500000},
    ]);
    expect(sent['price_mode'], 'retail');
  });

  testWidgets('thiếu kho.write: không có công tắc Nguyên kiện', (t) async {
    await pump(t, kho: const KhoPerms(read: true, cost: true));
    await tapKey(t, 'inv-sell-price-u-1');
    expect(find.byKey(const ValueKey('sell-unit-intact')), findsNothing);
  });

  testWidgets('dưới giá sàn: báo dưới dòng; Tạo đơn hỏi lại, Quay lại sửa '
      'không gửi', (t) async {
    final api = await pump(t);
    await tapKey(t, 'inv-sell-price-u-1');
    await tapKey(t, 'sell-unit-price');
    await typeKeypad(t, '28000000');
    expect(find.text('Dưới giá sàn. Tạo đơn sẽ hỏi lại.'), findsOneWidget);
    await tapKey(t, 'sell-unit-done');
    expect(find.text('Dưới giá sàn 30.000.000đ'), findsOneWidget);

    await tapKey(t, 'inv-sell-save');
    expect(
      find.text('Tạo đơn 28.000.000đ cho Anh Dũng Hoàng?'),
      findsOneWidget,
    );
    await t.tap(find.text('Quay lại sửa'));
    await t.pumpAndSettle();
    expect(api.sells, isEmpty);

    await tapKey(t, 'inv-sell-save');
    await t.tap(find.text('Vẫn tạo đơn'));
    await t.pumpAndSettle();
    expect(sentUnits(api.sells.single), {'u-1': 28000000});
  });

  testWidgets('vượt hạn mức nợ: hỏi lại; trong hạn mức gửi luôn', (t) async {
    final api = await pump(t, credit: (debt: 20000000, limit: 40000000));
    await tapKey(t, 'inv-sell-save');
    expect(
      find.textContaining(
        'Công nợ sau đơn 55.500.000đ, vượt hạn mức 40.000.000đ',
      ),
      findsOneWidget,
    );
    await t.tap(find.text('Vẫn tạo đơn'));
    await t.pumpAndSettle();
    expect(api.sells, hasLength(1));
  });

  testWidgets('trong hạn mức: không hỏi', (t) async {
    final api = await pump(t, credit: (debt: 0, limit: 40000000));
    await tapKey(t, 'inv-sell-save');
    expect(find.text('Quay lại sửa'), findsNothing);
    expect(api.sells, hasLength(1));
  });

  testWidgets('Lưu thành báo giá: cùng dòng và giá, không tạo đơn', (t) async {
    final api = await pump(t);
    await tapKey(t, 'inv-sell-quote');
    expect(api.sells, isEmpty);
    final q = api.quotes.single;
    expect(q['customer_id'], 'c1');
    // Tổng tiền và số báo giá do máy chủ tính, app không gửi.
    expect(q.containsKey('total_amount'), isFalse);
    expect(q['line_items'], [
      {
        'item_ref': {'kind': 'unit', 'id': 'u-1'},
        'name': 'KAWAI KS-2F',
        'qty': 1,
        'unit_price': 35500000,
        'serial': 'KS2F-7231',
      },
    ]);
    expect(find.text('Đã lưu báo giá BG-0001.'), findsOneWidget);
  });

  testWidgets('không quyền báo giá: không có nút Lưu thành báo giá', (t) async {
    await pump(t, quote: false);
    expect(find.byKey(const ValueKey('inv-sell-quote')), findsNothing);
  });

  testWidgets(
    'Thêm nhiều cây bằng serial: thêm cây còn bán, báo serial bỏ qua',
    (t) async {
      final kho = _SerialKhoApi([
        const KhoUnit(
          id: 'u-2',
          serial: 'U3-4410282',
          brand: 'YAMAHA',
          model: 'U3H',
          rt: 41000000,
        ),
        const KhoUnit(
          id: 'u-3',
          serial: 'B7-1',
          brand: 'YAMAHA',
          model: 'B1',
          sale: KhoSale.reserved,
        ),
      ]);
      final api = await pump(t, khoApi: kho);
      await tapKey(t, 'inv-sell-paste');
      await t.enterText(
        find.byKey(const ValueKey('sell-paste-input')),
        'U3-4410282, B7-1\nZZ-9',
      );
      await t.pumpAndSettle();
      await tapKey(t, 'sell-paste-check');
      expect(kho.asked, ['U3-4410282', 'B7-1', 'ZZ-9']);
      expect(find.text('THÊM ĐƯỢC · 1'), findsOneWidget);
      expect(find.textContaining('B7-1 đã giữ cho đơn khác'), findsOneWidget);
      expect(find.textContaining('ZZ-9 không có trong kho'), findsOneWidget);
      await tapKey(t, 'sell-paste-add');
      expect(find.text('YAMAHA U3H'), findsOneWidget);
      expect(find.text('Tạo đơn · 76.500.000đ'), findsOneWidget);
      await tapKey(t, 'inv-sell-save');
      expect(sentUnits(api.sells.single).keys, ['u-1', 'u-2']);
    },
  );
}

class _SerialKhoApi extends KhoApi {
  _SerialKhoApi(this.found) : super(ApiClient(Dio()));
  final List<KhoUnit> found;
  final asked = <String>[];

  @override
  Future<List<KhoUnit>> unitsBySerials(List<String> serials) async {
    asked.addAll(serials);
    return found;
  }
}
