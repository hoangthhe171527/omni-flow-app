import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:omni_app/core/module/customer_opportunities_section.dart';
import 'package:omni_app/design/theme/omni_theme.dart';
import 'package:omni_app/modules/opportunities/presentation/customer_opportunities_section.dart';
import 'package:omni_app/modules/customers/application/customers_providers.dart';
import 'package:omni_app/modules/customers/domain/customer.dart';
import 'package:omni_app/modules/customers/domain/customer_summary.dart';
import 'package:omni_app/modules/customers/presentation/customer_detail_page.dart';
import 'package:omni_app/security/permissions/access_policy.dart';
import 'package:omni_app/security/session/session.dart';
import 'package:omni_app/security/session/session_controller.dart';

/// Thẻ tiền của hồ sơ khách (Bản Chính đợt 4A): số lấy từ `GET
/// /customers/{id}/summary`, không từ `lifetime_booking_value` nhập tay.
void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));

  Widget host(CustomerSummary? summary, {Map<String, dynamic>? extra}) =>
      ProviderScope(
        overrides: [
          customerOpportunitiesSectionProvider.overrideWithValue(
            opportunitiesCustomerSection,
          ),
          customerOpportunitiesSectionProvider.overrideWithValue(
            opportunitiesCustomerSection,
          ),
          customerProvider('c1').overrideWith(
            (ref) async => Customer.fromJson({
              'id': 'c1',
              'display_name': 'Chú Đức',
              ...?extra,
            }),
          ),
          customerSummaryProvider('c1').overrideWith((ref) async => summary),
          sessionProvider.overrideWithValue(
            const Session(
              status: SessionStatus.authenticated,
              policy: AccessPolicy({'crm.customers.read'}),
            ),
          ),
        ],
        child: MaterialApp(
          theme: OmniTheme.light(TargetPlatform.android),
          home: const CustomerDetailPage(customerId: 'c1'),
        ),
      );

  testWidgets('thẻ tiền: nợ, phần hạn mức, doanh số 12 tháng', (t) async {
    await t.pumpWidget(
      host(
        CustomerSummary(
          ordersCount: 7,
          debt: 12400000,
          creditLimit: 50000000,
          sales12m: 186000000,
          lastOrderAt: DateTime(2026, 12, 10),
        ),
        extra: {'lifetime_booking_value': 9000000},
      ),
    );
    await t.pumpAndSettle();

    expect(find.text('Đang nợ'), findsOneWidget);
    expect(find.text('12.400.000đ'), findsOneWidget);
    expect(find.text('25% hạn mức'), findsOneWidget);
    expect(find.text('Còn được nợ 37.600.000đ'), findsOneWidget);
    expect(find.text('186.000.000đ'), findsOneWidget);
    expect(find.text('Mua gần nhất, 7 đơn'), findsOneWidget);
    expect(find.textContaining('9.000.000'), findsNothing);
  });

  testWidgets('vượt hạn mức: ghi số tiền vượt', (t) async {
    await t.pumpWidget(
      host(const CustomerSummary(debt: 60000000, creditLimit: 50000000)),
    );
    await t.pumpAndSettle();
    expect(find.text('120% hạn mức'), findsOneWidget);
    expect(find.text('Vượt 10.000.000đ'), findsOneWidget);
    expect(find.text('Chưa mua'), findsOneWidget);
  });

  testWidgets('khách trả dư: hiện số phải trả lại', (t) async {
    await t.pumpWidget(
      host(const CustomerSummary(refundDue: 2000000, creditLimit: 50000000)),
    );
    await t.pumpAndSettle();
    expect(find.text('Phải trả lại khách'), findsOneWidget);
    expect(find.text('2.000.000đ'), findsOneWidget);
    expect(find.textContaining('hạn mức'), findsNothing);
  });

  testWidgets('summary không có (API cũ / 403) → không thẻ tiền', (t) async {
    await t.pumpWidget(host(null, extra: {'lifetime_booking_value': 9000000}));
    await t.pumpAndSettle();
    expect(find.text('Chú Đức'), findsOneWidget);
    expect(find.byKey(const ValueKey('customer-debt')), findsNothing);
    expect(find.textContaining('9.000.000'), findsNothing);
  });
}
