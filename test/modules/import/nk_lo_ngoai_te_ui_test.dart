import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/design/components/components.dart';
import 'package:omni_app/modules/import/routes.dart';
import 'package:omni_app/modules/inventory/domain/kho_lot_models.dart';
import 'package:omni_app/modules/inventory/domain/kho_moi_models.dart';

import 'nk_fakes.dart';

/// Ngoại tệ của lô trên app (artifact da-nganh-ui B, duyệt 08/12/2026):
/// dòng "Ngoại tệ" chỉ hiện khi công ty có ngoại tệ khác JPY; đổi mã bắt
/// nhập tỉ lệ mới (giữ chữ số giá, một dòng nhắc); lô đã về / đã chốt / đã có
/// khoản trả thì khoá kèm lý do. Mọi lượt ghi kiểm đúng thân gửi đi.
void main() {
  const usdSupplier = KhoSupplier(
    id: 's3',
    name: 'NCC Quảng Châu',
    currency: 'USD',
    rate0: 25350,
    inco0: 'FOB',
    iplace0: 'Quảng Châu',
  );
  const fxSuppliers = [...fakeNkSuppliers, usdSupplier];

  KhoLot usdLot(String id, {bool paid = false}) => KhoLot.fromJson({
    'id': id,
    'code': 'NK2611-07',
    'status': 'ordered',
    'supplier_id': 's3',
    'supplier_name': 'NCC Quảng Châu',
    'fx_currency': 'USD',
    'rate': 25350,
    'invoice_yen': 1845000,
    'invoice_fx': 1845000,
    if (paid)
      'costs': [
        {'cid': 'c1', 'name': 'Tiền hàng', 'jpy': 500000, 'fx': 500000},
      ],
    'totals': {'fx_currency': 'USD', 'fx_exponent': 2},
  });

  Future<void> prompt(WidgetTester t, String key, String text) async {
    await tapKey(t, key);
    await t.enterText(find.byKey(ValueKey('$key-input')), text);
    await t.pump();
    await t.tap(find.text('Xong'));
    await t.pumpAndSettle();
  }

  /// Mở form trên màn Theo dõi (Lưu đóng form về lại màn dưới).
  Future<void> open(WidgetTester t, String path) async {
    lastRouter.push(path);
    await t.pumpAndSettle();
  }

  Future<void> newLot(WidgetTester t, String supplier) async {
    await prompt(t, 'nk-lot-code', 'NK2612-03');
    await tapKey(t, 'nk-lot-supplier');
    await tapKey(t, 'nk-lot-supplier-$supplier');
  }

  testWidgets('gói piano (chỉ ¥): lô mới không có dòng Ngoại tệ', (t) async {
    final api = await pumpNk(t);
    await open(t, ImportRoutes.lotNewPath);
    expect(find.byKey(const ValueKey('nk-lot-fx-currency')), findsNothing);
    await newLot(t, 's1');
    expect(find.byKey(const ValueKey('nk-lot-fx-currency')), findsNothing);
    expect(find.text('210,00 đ/¥'), findsOneWidget);
    await tapKey(t, 'nk-lot-save');
    final body = api.created.single;
    expect(body['fx_currency'], 'JPY');
    expect(body['rate'], 210);
  });

  testWidgets('có NCC ngoại tệ: dòng hiện, theo NCC; lưu gửi mã + tỉ lệ', (
    t,
  ) async {
    final api = await pumpNk(t, suppliers: fxSuppliers);
    await open(t, ImportRoutes.lotNewPath);
    expect(find.byKey(const ValueKey('nk-lot-fx-currency')), findsOneWidget);
    await newLot(t, 's3');
    expect(find.text('USD · theo NCC'), findsOneWidget);
    expect(find.text('25.350,00 đ/USD'), findsOneWidget);
    await tapKey(t, 'nk-lot-save');
    final body = api.created.single;
    expect(body['fx_currency'], 'USD');
    expect(body['rate'], 25350);
  });

  testWidgets('đổi ngoại tệ: bắt nhập tỉ lệ mới, giữ chữ số giá, có nhắc', (
    t,
  ) async {
    final api = await pumpNk(t, suppliers: fxSuppliers);
    await open(t, ImportRoutes.lotNewPath);
    await newLot(t, 's3');
    await tapKey(t, 'nk-lot-invoice-yen');
    await typeMoney(t, '1845000');
    expect(find.text('18.450,00 USD'), findsOneWidget);

    // Huỷ khay tỉ lệ → giữ USD.
    await tapKey(t, 'nk-lot-fx-currency');
    await t.tap(find.text('CNY'));
    await t.pumpAndSettle();
    expect(find.text('Đổi sang CNY'), findsNWidgets(2));
    await t.tap(find.byType(OmniSheetCloseButton).last);
    await t.pumpAndSettle();
    expect(find.text('USD · theo NCC'), findsOneWidget);

    await tapKey(t, 'nk-lot-fx-currency');
    await t.tap(find.text('CNY'));
    await t.pumpAndSettle();
    expect(
      find.text(
        'Giá đã nhập giữ nguyên số: 18.450,00 sẽ là CNY. Kiểm lại giá '
        'từng cây.',
      ),
      findsOneWidget,
    );
    expect(find.text('Tỉ lệ tạm tính mới · đ/CNY'), findsOneWidget);
    // Chưa nhập tỉ lệ: nút khoá.
    expect(filled(t, 'inv-keypad-done').onPressed, isNull);
    await typeMoney(t, '352000');
    expect(find.text('CNY'), findsOneWidget);
    expect(find.text('3.520,00 đ/CNY'), findsOneWidget);
    expect(find.text('18.450,00 CNY'), findsOneWidget);
    await tapKey(t, 'nk-lot-save');
    final body = api.created.single;
    expect(body['fx_currency'], 'CNY');
    expect(body['rate'], 3520);
    expect(body['invoice_yen'], 1845000);
    expect(body['invoice_fx'], 1845000);
  });

  testWidgets('sửa lô chưa có khoản trả: đổi mã gửi fx_currency + rate', (
    t,
  ) async {
    final api = await pumpNk(
      t,
      suppliers: fxSuppliers,
      setup: (api) => api.khoLots['u2'] = usdLot('u2'),
    );
    await open(t, '/import/lots/u2/edit');
    expect(find.byKey(const ValueKey('nk-lot-fx-locked')), findsNothing);
    await tapKey(t, 'nk-lot-fx-currency');
    await t.tap(find.text('EUR'));
    await t.pumpAndSettle();
    expect(find.text('Lô NK2611-07 · chưa có khoản trả'), findsOneWidget);
    await typeMoney(t, '2790000');
    await tapKey(t, 'nk-lot-save');
    final (id, body) = api.lotUpdates.single;
    expect(id, 'u2');
    expect(body['fx_currency'], 'EUR');
    expect(body['rate'], 27900);
  });

  testWidgets('lô đã có khoản trả: khoá ngoại tệ, nêu lý do, không gửi mã', (
    t,
  ) async {
    final api = await pumpNk(
      t,
      suppliers: fxSuppliers,
      setup: (api) => api.khoLots['u1'] = usdLot('u1', paid: true),
    );
    await open(t, '/import/lots/u1/edit');
    expect(find.byKey(const ValueKey('nk-lot-fx-locked')), findsOneWidget);
    expect(
      find.textContaining('Lô đã có khoản trả nên giữ ngoại tệ USD.'),
      findsOneWidget,
    );
    await t.tap(
      find.byKey(const ValueKey('nk-lot-fx-currency')),
      warnIfMissed: false,
    );
    await t.pumpAndSettle();
    expect(find.text('Ngoại tệ của lô'), findsNothing);
    await prompt(t, 'nk-lot-container', 'TGHU1234567');
    await tapKey(t, 'nk-lot-save');
    final (_, body) = api.lotUpdates.single;
    expect(body.containsKey('fx_currency'), isFalse);
    expect(body['container'], 'TGHU1234567');
  });
}
