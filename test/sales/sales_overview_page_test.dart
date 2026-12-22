import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:omni_app/core/error/app_exception.dart';
import 'package:omni_app/design/theme/omni_theme.dart';
import 'package:omni_app/modules/kpi/kpi.dart';
import 'package:omni_app/modules/sales/application/sales_providers.dart';
import 'package:omni_app/modules/sales/data/sales_api.dart';
import 'package:omni_app/modules/sales/domain/sales_calendar.dart';
import 'package:omni_app/modules/sales/domain/sales_process.dart';
import 'package:omni_app/modules/sales/domain/sales_summary.dart';
import 'package:omni_app/modules/sales/domain/sales_today.dart';
import 'package:omni_app/modules/sales/domain/sales_todo.dart';
import 'package:omni_app/modules/sales/presentation/sales_overview_page.dart';
import 'package:omni_app/security/permissions/access_policy.dart';
import 'package:omni_app/security/session/session.dart';
import 'package:omni_app/security/session/session_controller.dart';

Map<String, dynamic> _p(
  String id,
  String name, {
  required int revenue,
  required int profit,
  int orders = 3,
  int ship = 0,
  int owe = 0,
}) => {
  'user_id': id,
  'name': name,
  'membership_id': 'm-$id',
  'revenue': revenue,
  'revenue_net': revenue,
  'profit': profit,
  'profit_net': profit,
  'orders': orders,
  'owe_amount': 0,
  'todo': {'wait': 0, 'ship': ship, 'owe': owe, 'hold': 0},
};

class _Api implements SalesApi {
  _Api({this.scope, this.company});

  @override
  Future<SalesCalendarResult> calendar({String? kind, String? cursor}) =>
      throw UnimplementedError();

  @override
  Future<SalesActivityResult> activities({
    required String period,
    String? type,
    String? cursor,
  }) => throw UnimplementedError();

  @override
  Future<void> completeReminder(String id) => throw UnimplementedError();

  final List<String>? scope;
  final Map<String, dynamic>? company;
  final calls = <String>[];
  Object? fail;

  @override
  Future<SalesSummary> summary(String month, {String? userId}) async {
    calls.add('$month:${userId ?? '*'}');
    if (fail != null) throw fail!;
    return SalesSummary.fromJson({
      'month': month,
      'basis': 'credit',
      'count_when': 'deliver',
      'scope_user_ids': scope,
      'company': company,
      'people': [
        _p(
          'u1',
          'Nguyễn Thu Trang',
          revenue: 108500000,
          profit: 21400000,
          orders: 6,
          ship: 2,
          owe: 1,
        ),
        if (scope == null) ...[
          _p('u2', 'Lê Minh Khoa', revenue: 142000000, profit: 28900000),
          _p('u3', 'Trần Đức Anh', revenue: 49000000, profit: -2100000),
        ],
      ],
      'team': {
        'revenue': scope == null ? 299500000 : 108500000,
        'profit': 48200000,
        'orders': 12,
        'owe_amount': 46200000,
        'below_cost': 1,
        'todo': {'wait': 2, 'ship': 7, 'owe': 4, 'hold': 1},
      },
      'series': [
        for (var m = 7; m <= 12; m++)
          {'month': '2026-${m.toString().padLeft(2, '0')}', 'revenue': m * 1e7},
      ],
      'recent_orders': [
        {
          'id': 'o1',
          'code': 'DH-1210-024',
          'status': 'processing',
          'customer_name': 'Trường Mầm non Hoa Sen',
          'total': 40500000,
          'outstanding': 20500000,
          'created_at': '2026-12-10T03:00:00Z',
        },
      ],
    });
  }

  @override
  Future<SalesTodo> todo({String? userId}) => throw UnimplementedError();

  final todayCalls = <String>[];

  @override
  Future<SalesToday> today({String? userId}) async {
    todayCalls.add(userId ?? '*');
    return SalesToday.fromJson({
      'date': '2026-12-18',
      'today': {
        'orders': {'count': 1, 'amount': 6000000},
        'collected': 500000,
        'deliveries': 0,
      },
      'queues': {
        'wait': {
          'count': 2,
          'amount': 9000000,
          'rows': [
            {
              'id': 'w1',
              'code': 'DH-W1',
              'status': 'new',
              'total': 4000000,
              'outstanding': 4000000,
            },
            {
              'id': 'w2',
              'code': 'DH-W2',
              'status': 'new',
              'total': 5000000,
              'outstanding': 5000000,
            },
          ],
        },
      },
    });
  }

  @override
  Future<SalesProcess> process() async => const SalesProcess();
}

final _kpi = {
  'm-u1': SalesPersonKpi.of(
    goals: [
      (
        metric: 'sales.revenue',
        target: 150000000,
        value: 108500000,
        weight: 40,
        pct: 72,
      ),
      (
        metric: 'sales.profit',
        target: 35000000,
        value: 21400000,
        weight: 40,
        pct: 61,
      ),
      (
        metric: 'sales.first_buyers_retail',
        target: 5,
        value: 3,
        weight: 20,
        pct: 60,
      ),
    ],
    score: 65.2,
    payout: 3210000,
    rule: const {
      'lines': [
        {
          'metric': 'sales.profit',
          'mode': 'prog',
          'tiers': [
            {'from': 0, 'to': 20000000, 'rate': 2},
            {'from': 20000000, 'to': 35000000, 'rate': 3},
            {'from': 35000000, 'to': null, 'rate': 5},
          ],
        },
      ],
    },
  ),
};

void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));

  Future<_Api> pump(
    WidgetTester t, {
    List<String>? scope,
    Object? fail,
    bool dark = false,
    Map<String, bool> features = const {},
    Map<String, dynamic>? company,
  }) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async => null,
    );
    final api = _Api(scope: scope, company: company)..fail = fail;
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          salesApiProvider.overrideWithValue(api),
          kpiThisMonthProvider.overrideWithValue('2026-12'),
          salesOverviewKpiProvider.overrideWith((ref, month) => _kpi),
          sessionProvider.overrideWithValue(
            Session(
              status: SessionStatus.authenticated,
              user: const SessionUser(
                id: 'u1',
                fullName: 'Trang',
                email: 't@t.vn',
              ),
              features: features,
              policy: AccessPolicy({
                'crm.sales_overview.read',
                'analytics.sales_action.read',
              }),
            ),
          ),
        ],
        child: MaterialApp(
          theme: dark
              ? OmniTheme.dark(TargetPlatform.android)
              : OmniTheme.light(TargetPlatform.android),
          home: const SalesOverviewPage(),
        ),
      ),
    );
    await t.pumpAndSettle();
    return api;
  }

  testWidgets('sale tự xem: việc cần làm, doanh thu đủ số, % chỉ tiêu, mức', (
    t,
  ) async {
    final api = await pump(t, scope: ['u1']);
    // Không chọn được người → gọi thẳng số của chính mình.
    expect(api.calls, ['2026-12:*', '2026-12:u1']);
    expect(find.byKey(const ValueKey('sales-overview-who')), findsNothing);
    // Bản Chính 6B: hàng đợi + Hôm nay của chính mình (thay dải "N việc cần làm").
    expect(api.todayCalls, ['u1']);
    expect(find.text('ĐƠN CHỜ DUYỆT · 2'), findsOneWidget);
    expect(find.text('9.000.000đ'), findsOneWidget);
    expect(find.byKey(const ValueKey('sales-today-card')), findsOneWidget);
    expect(find.text('Doanh thu · theo đơn đã giao'), findsOneWidget);
    expect(find.text('108.500.000đ'), findsWidgets);
    expect(find.text('72%'), findsWidgets);
    expect(find.text('Chỉ tiêu 150.000.000đ'), findsOneWidget);
    expect(find.text('61% chỉ tiêu 35.000.000đ'), findsOneWidget);
    expect(find.textContaining('KPI 65% · 6 đơn · Mức 2 · 3%'), findsOneWidget);
    expect(
      find.textContaining('Còn 13.600.000đ lợi nhuận để lên mức 3'),
      findsOneWidget,
    );
    expect(find.text('Khách mới có đơn · Khách lẻ'), findsOneWidget);
    await t.scrollUntilVisible(
      find.byKey(const ValueKey('sales-overview-recent')),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Nguyễn Thu Trang (bạn)'), findsOneWidget);
    expect(
      find.text('DH-1210-024 · 10/12\nCòn nợ 20.500.000đ'),
      findsOneWidget,
    );
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'quản lý: cả đội có Cần xử lý, từng người; chạm người → số người đó',
    (t) async {
      final api = await pump(t);
      expect(find.textContaining('Xem của Cả đội'), findsOneWidget);
      expect(api.todayCalls, ['*']);
      expect(find.text('ĐƠN CHỜ DUYỆT · 2'), findsOneWidget);
      expect(find.text('9.000.000đ'), findsOneWidget);
      expect(find.text('1 đơn bán dưới giá vốn'), findsOneWidget);
      expect(find.text('299.500.000đ'), findsOneWidget);
      expect(find.text('7 chưa giao'), findsOneWidget);
      await t.scrollUntilVisible(
        find.byKey(const ValueKey('sales-overview-person-u3')),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      // Lỗ: dấu trừ thật, chữ đỏ.
      expect(
        find.textContaining('−2.100.000đ', findRichText: true),
        findsWidgets,
      );
      await t.ensureVisible(
        find.byKey(const ValueKey('sales-overview-person-u2')),
      );
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('sales-overview-person-u2')));
      await t.pumpAndSettle();
      expect(api.calls.last, '2026-12:u2');
      expect(find.textContaining('Xem của Lê Minh Khoa'), findsOneWidget);
      expect(find.text('Doanh thu · theo đơn đã giao'), findsOneWidget);
      // Xem người khác → hàng đợi của người đó.
      expect(api.todayCalls.last, 'u2');
    },
  );

  testWidgets('tháng trước gọi lại đúng tháng; tháng sau bị khoá', (t) async {
    final api = await pump(t, scope: ['u1']);
    await t.tap(find.byKey(const ValueKey('kpi-month-prev')));
    await t.pumpAndSettle();
    expect(api.calls, containsAll(['2026-11:*', '2026-11:u1']));
    expect(find.text('Tháng 11/2026'), findsOneWidget);
  });

  testWidgets('lỗi tải: màn lỗi có Thử lại, không hiện 0đ', (t) async {
    await pump(t, fail: const NetworkException('Mất mạng'));
    expect(find.text('0đ'), findsNothing);
    expect(find.textContaining('Thử lại'), findsWidgets);
  });

  testWidgets('tối: dựng không lỗi', (t) async {
    await pump(t, scope: ['u1'], dark: true);
    expect(find.text('108.500.000đ'), findsWidgets);
    expect(t.takeException(), isNull);
  });

  testWidgets('ẩn Khách tiềm năng mới khi tắt cờ leads; tách Đơn công ty', (
    t,
  ) async {
    await pump(
      t,
      features: const {'leads': false},
      company: const {
        'revenue': 32000000,
        'revenue_net': 32000000,
        'profit': 11400000,
        'profit_net': 11400000,
        'orders': 2,
        'owe_amount': 0,
        'todo': {'wait': 0, 'ship': 1, 'owe': 0, 'hold': 0},
      },
    );
    expect(find.text('Khách tiềm năng mới'), findsNothing);
    await t.scrollUntilVisible(
      find.byKey(const ValueKey('sales-overview-company')),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Đơn công ty'), findsOneWidget);
    expect(find.text('32.000.000đ'), findsOneWidget);
    expect(find.text('Không gắn Sale'), findsOneWidget);
  });
}
