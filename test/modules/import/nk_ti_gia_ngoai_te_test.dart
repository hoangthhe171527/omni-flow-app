import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/modules/import/application/nk_providers.dart';
import 'package:omni_app/modules/import/domain/nk_reports.dart';

import 'nk_fakes.dart';

/// Báo cáo Tỉ giá chọn ngoại tệ (artifact da-nganh-ui C, duyệt 08/12/2026):
/// hàng viên chỉ hiện khi công ty có từ hai mã (`currencies` của API, không
/// có thì suy từ dòng đã đọc); chọn mã đọc lại `?currency=`, không bao giờ
/// cộng lẫn hai mã. Một mã (piano ¥) giữ màn y như trước.
void main() {
  const perms = NkPerms(
    read: true,
    write: true,
    cost: true,
    lotsRead: true,
    fx: true,
    payGrid: true,
  );

  const usdMonths = [
    NkFxMonth(
      month: '2026-12',
      count: 2,
      jpy: 2460000,
      vnd: 625146000,
      rate: 25412.5,
      change: 0.3,
      currency: 'USD',
    ),
    NkFxMonth(
      month: '2026-11',
      count: 3,
      jpy: 3690000,
      vnd: 934893000,
      rate: 25336,
      currency: 'USD',
    ),
  ];
  const usdPays = NkFxPayments(
    count: 5,
    average: 25380.2,
    currency: 'USD',
    last: NkFxPayment(
      date: '2026-12-02',
      lotId: 'l70',
      lotCode: 'NK2612-03',
      jpy: 1230000,
      vnd: 312573750,
      rate: 25412.5,
      currency: 'USD',
    ),
  );

  test('mã cho hàng viên: API thắng; không có thì suy, JPY trước', () {
    expect(nkFxCodes(['usd', 'JPY', 'USD', 'VND', 'x', 3]), ['USD', 'JPY']);
    expect(nkFxCodes(null), isNull);
    expect(nkFxCurrencyChoices(['USD', 'JPY'], const ['CNY']), ['USD', 'JPY']);
    expect(nkFxCurrencyChoices(null, const ['USD', 'JPY', 'USD', 'CNY']), [
      'JPY',
      'CNY',
      'USD',
    ]);
    expect(nkFxCurrencyChoices(null, const ['JPY']), ['JPY']);
  });

  testWidgets('gói piano, một mã (JPY): màn y như trước, không hàng viên', (
    t,
  ) async {
    final api = await pumpNk(t, perms: perms, initialLocation: '/import/fx');
    expect(find.text('Tỉ giá yên'), findsOneWidget);
    expect(find.byKey(const ValueKey('nk-fx-currency')), findsNothing);
    expect(find.text('167,42 đ/¥'), findsOneWidget);
    expect(api.fxReads, [null]);
  });

  testWidgets('API trả một mã: không hàng viên', (t) async {
    await pumpNk(
      t,
      perms: perms,
      initialLocation: '/import/fx',
      setup: (a) => a.fxCurrenciesData = const ['JPY'],
    );
    expect(find.byKey(const ValueKey('nk-fx-currency')), findsNothing);
    expect(find.text('Tỉ giá yên'), findsOneWidget);
  });

  testWidgets('hai mã: hàng viên, tiêu đề "Tỉ giá"; chọn USD đọc ?currency', (
    t,
  ) async {
    final api = await pumpNk(
      t,
      perms: perms,
      initialLocation: '/import/fx',
      setup: (a) {
        a.fxCurrenciesData = const ['JPY', 'USD'];
        a.fxByCurrency['USD'] = (usdMonths, usdPays);
      },
    );
    expect(find.byKey(const ValueKey('nk-fx-currency')), findsOneWidget);
    expect(find.text('Tỉ giá'), findsOneWidget);
    expect(find.text('Tỉ giá yên'), findsNothing);
    expect(find.text('167,42 đ/¥'), findsOneWidget);

    await tapKey(t, 'nk-fx-currency-USD');
    expect(api.fxReads, [null, 'USD']);
    expect(find.text('25.380,20 đ/USD'), findsOneWidget);
    expect(find.text('Lần trả gần nhất · 02/12 · lô NK2612-03'), findsOne);
    expect(find.text('2 lần · 24.600,00 USD · 625.146.000đ'), findsOneWidget);
    // Không còn số ¥ trên màn USD.
    expect(find.textContaining('¥'), findsNothing);
    // Vẫn chọn lại được JPY.
    expect(find.byKey(const ValueKey('nk-fx-currency-JPY')), findsOneWidget);
  });

  testWidgets('mã đang chọn chưa có lần trả: vẫn còn hàng viên để đổi', (
    t,
  ) async {
    final api = await pumpNk(
      t,
      perms: perms,
      initialLocation: '/import/fx',
      setup: (a) {
        a.fxCurrenciesData = const ['JPY', 'CNY'];
        a.fxByCurrency['CNY'] = (
          const <NkFxMonth>[],
          const NkFxPayments(currency: 'CNY'),
        );
      },
    );
    await tapKey(t, 'nk-fx-currency-CNY');
    expect(find.text('Chưa có lần trả tiền CNY nào'), findsOneWidget);
    await tapKey(t, 'nk-fx-currency-JPY');
    expect(api.fxReads.last, 'JPY');
    expect(find.text('167,42 đ/¥'), findsOneWidget);
  });
}
