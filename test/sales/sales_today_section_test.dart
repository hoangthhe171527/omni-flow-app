import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:omni_app/core/error/app_exception.dart';
import 'package:omni_app/design/theme/omni_theme.dart';
import 'package:omni_app/modules/sales/data/sales_api.dart';
import 'package:omni_app/modules/sales/domain/sales_calendar.dart';
import 'package:omni_app/modules/sales/domain/sales_process.dart';
import 'package:omni_app/modules/sales/domain/sales_summary.dart';
import 'package:omni_app/modules/sales/domain/sales_today.dart';
import 'package:omni_app/modules/sales/domain/sales_todo.dart';
import 'package:omni_app/modules/sales/presentation/sales_today_section.dart';
import 'package:omni_app/security/permissions/access_policy.dart';
import 'package:omni_app/security/session/session.dart';
import 'package:omni_app/security/session/session_controller.dart';

Map<String, dynamic> _o(
  String id,
  String code, [
  Map<String, dynamic> x = const {},
]) => {
  'id': id,
  'code': code,
  'status': 'processing',
  'customer_name': 'Chị Hoa',
  'product': 'Yamaha U3H',
  'total': 47520000,
  'outstanding': 47520000,
  ...x,
};

final _full = {
  'date': '2026-12-18',
  'today': {
    'orders': {'count': 2, 'amount': 52000000},
    'collected': 12500000,
    'deliveries': 1,
    'aged': {'count': 3, 'oldest_days': 140, 'cost': 310000000},
    'late_lots': {
      'count': 1,
      'rows': [
        {
          'id': 'l1',
          'code': 'NK-07',
          'eta': '2026-12-06',
          'days_late': 12,
          'stage': 'at_port',
        },
      ],
    },
  },
  'queues': {
    'hold': {
      'count': 1,
      'amount': 47520000,
      'rows': [
        _o('h1', 'DH-020', {'hold_until': '2026-12-15'}),
      ],
    },
    'plan_late': {
      'count': 1,
      'amount': 3000000,
      'rows': [
        _o('p1', 'DH-030', {
          'plan_late': {'name': 'Cọc', 'due_on': '2026-12-10', 'due': 3000000},
        }),
      ],
    },
    'owe30': {
      'count': 1,
      'amount': 2500000,
      'rows': [
        _o('o30', 'DH-040', {
          'delivered_on': '2026-11-01',
          'outstanding': 2500000,
        }),
      ],
    },
    'ship_soon': {
      'count': 1,
      'rows': [
        _o('s1', 'DH-050', {'next_delivery_on': '2026-12-19'}),
      ],
    },
    'warranty': {'new': 2, 'late': 1},
  },
};

class _Api implements SalesApi {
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

  _Api(this.data, {this.fail});

  final Map<String, dynamic> data;
  final Object? fail;
  int calls = 0;

  @override
  Future<SalesToday> today({String? userId}) async {
    calls++;
    if (fail != null) throw fail!;
    return SalesToday.fromJson(data);
  }

  @override
  Future<SalesSummary> summary(String month, {String? userId}) =>
      throw UnimplementedError();

  @override
  Future<SalesTodo> todo({String? userId}) => throw UnimplementedError();

  @override
  Future<SalesProcess> process() async => const SalesProcess();
}

void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));

  Future<_Api> pump(
    WidgetTester t,
    Map<String, dynamic> data, {
    Set<String> perms = const {'orders.write'},
    Object? fail,
    bool dark = false,
  }) async {
    t.view.physicalSize = const Size(390, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async => null,
    );
    final api = _Api(data, fail: fail);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          salesApiProvider.overrideWithValue(api),
          sessionProvider.overrideWithValue(
            Session(
              status: SessionStatus.authenticated,
              user: const SessionUser(
                id: 'u1',
                fullName: 'Lan',
                email: 'l@t.vn',
              ),
              policy: AccessPolicy(perms),
            ),
          ),
        ],
        child: MaterialApp(
          theme: dark
              ? OmniTheme.dark(TargetPlatform.android)
              : OmniTheme.light(TargetPlatform.android),
          home: const Scaffold(
            body: SingleChildScrollView(child: SalesTodaySection(userId: null)),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    return api;
  }

  testWidgets(
    'hàng đợi có tổng, tiền đủ, quá hạn theo ngày của API; Hôm nay đủ dòng',
    (t) async {
      await pump(t, _full);
      expect(find.text('GIỮ HÀNG QUÁ HẠN, CHƯA CỌC · 1'), findsOneWidget);
      expect(find.textContaining('giữ đến 15/12, quá 3 ngày'), findsOneWidget);
      expect(find.textContaining('Cọc hạn 10/12, quá 8 ngày'), findsOneWidget);
      expect(find.textContaining('Giao 01/11, 47 ngày'), findsOneWidget);
      expect(find.textContaining('Hẹn 19/12, ngày mai'), findsOneWidget);
      expect(find.text('2 yêu cầu mới, 1 quá hạn'), findsOneWidget);
      expect(find.text('HÔM NAY · 18/12/2026'), findsOneWidget);
      expect(find.text('12.500.000đ'), findsOneWidget);
      expect(find.text('Lâu nhất 140 ngày, vốn 310.000.000đ'), findsOneWidget);
      expect(find.text('Lô NK-07'), findsOneWidget);
      expect(find.text('trễ 12 ngày'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'giữ hàng: có quyền ghi → Gia hạn / Nhả hàng; không quyền → không nút',
    (t) async {
      await pump(t, _full);
      expect(
        find.byKey(const ValueKey('sales-queue-extend-h1')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('sales-queue-release-h1')),
        findsOneWidget,
      );

      await pump(t, _full, perms: const {});
      expect(find.byKey(const ValueKey('sales-queue-extend-h1')), findsNothing);
    },
  );

  testWidgets('không có việc → một dòng trống; Kho null → không dòng tồn lâu', (
    t,
  ) async {
    await pump(t, {'date': '2026-12-18'});
    expect(find.text('Không có việc cần xử lý'), findsOneWidget);
    expect(find.byKey(const ValueKey('sales-today-aged')), findsNothing);
  });

  testWidgets('lỗi tải: báo lỗi có Thử lại, không hiện thành trống', (t) async {
    final api = await pump(t, _full, fail: const NetworkException('Mất mạng'));
    expect(find.text('Không tải được việc hôm nay.'), findsOneWidget);
    expect(find.text('Không có việc cần xử lý'), findsNothing);
    await t.tap(find.text('Thử lại'));
    await t.pumpAndSettle();
    expect(api.calls, greaterThan(1));
  });

  testWidgets('tối: dựng không lỗi', (t) async {
    await pump(t, _full, dark: true);
    expect(find.text('Lô NK-07'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
