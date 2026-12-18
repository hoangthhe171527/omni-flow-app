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
import 'package:omni_app/modules/sales/presentation/sales_activity_page.dart';
import 'package:omni_app/modules/sales/presentation/sales_calendar_page.dart';
import 'package:omni_app/security/permissions/access_policy.dart';
import 'package:omni_app/security/session/session.dart';
import 'package:omni_app/security/session/session_controller.dart';

Map<String, dynamic> _row(
  String kind,
  String id,
  String on, [
  Map<String, dynamic> x = const {},
]) => {
  'key': '$kind-$id',
  'kind': kind,
  'id': id,
  'on': on,
  'customer_id': 'c1',
  'customer_name': 'Chị Lan',
  ...x,
};

final _page1 = {
  'date': '2026-12-18',
  'to': '2027-01-17',
  'counts': {
    'all': 5,
    'thu': 1,
    'giao': 1,
    'giu': 1,
    'bh': 0,
    'tay': 2,
    'late': 1,
    'today': 2,
    'soon': 2,
  },
  'rows': [
    _row('giu', 'o1', '2026-12-17', {'order_id': 'o1', 'order_code': 'DH-020'}),
    _row('tay', 'r1', '2026-12-18', {'title': 'Gọi lại', 'rep': 'u1'}),
    _row('tay', 'r2', '2026-12-18', {'title': 'Hẹn xem đàn', 'rep': 'u2'}),
    _row('thu', 'o2', '2026-12-30', {
      'order_id': 'o2',
      'order_code': 'DH-031',
      'plan_name': 'Còn lại',
      'amount': 7000000,
    }),
  ],
  'next_cursor': 'c2',
};

final _page2 = {
  ..._page1,
  'rows': [
    _row('giao', 'o3', '2027-01-02', {
      'order_id': 'o3',
      'order_code': 'DH-040',
      'batch': {'no': 2, 'of': 3},
    }),
  ],
  'next_cursor': null,
};

String _iso(DateTime d) => d.toUtc().toIso8601String();

Map<String, dynamic> _act(String key, DateTime at, String content) => {
  'key': key,
  'source': 'log',
  'id': key,
  'at': _iso(at),
  'timed': true,
  'type': 'call',
  'content': content,
  'customer_id': 'c1',
  'customer_name': 'Chị Lan',
};

class _Api implements SalesApi {
  _Api({this.fail});

  final Object? fail;
  final calls = <String>[];
  final completed = <String>[];

  @override
  Future<SalesCalendarResult> calendar({String? kind, String? cursor}) async {
    calls.add('calendar:${kind ?? '*'}:${cursor ?? '-'}');
    if (fail != null) throw fail!;
    return SalesCalendarResult.fromJson(cursor == 'c2' ? _page2 : _page1);
  }

  @override
  Future<SalesActivityResult> activities({
    required String period,
    String? type,
    String? cursor,
  }) async {
    calls.add('activities:$period:${cursor ?? '-'}');
    if (fail != null) throw fail!;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day, 9);
    return SalesActivityResult.fromJson(
      cursor == 'n2'
          ? {
              'rows': [
                _act(
                  'l3',
                  today.subtract(const Duration(minutes: 30)),
                  'Gọi sớm',
                ),
                _act('l4', today.subtract(const Duration(days: 1)), 'Hôm qua'),
              ],
              'next_cursor': null,
            }
          : {
              'rows': [
                _act('l1', today.add(const Duration(hours: 2)), 'Hẹn xem đàn'),
                _act('l2', today.add(const Duration(hours: 1)), 'Báo giá'),
              ],
              'next_cursor': 'n2',
            },
    );
  }

  @override
  Future<void> completeReminder(String id) async => completed.add(id);

  @override
  Future<SalesToday> today({String? userId}) => throw UnimplementedError();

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
    Widget screen, {
    Object? fail,
    Set<String> perms = const {'orders.write', 'crm.reminders.write'},
  }) async {
    t.view.physicalSize = const Size(390, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async => null,
    );
    final api = _Api(fail: fail);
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
          theme: OmniTheme.light(TargetPlatform.android),
          home: screen,
        ),
      ),
    );
    await t.pumpAndSettle();
    return api;
  }

  group('Lịch nhắc', () {
    testWidgets('tổng nhóm theo API; "Cần thu" chỉ khi nhóm đã tải đủ', (
      t,
    ) async {
      final api = await pump(t, const SalesCalendarScreen());
      expect(find.text('QUÁ HẠN · 1'), findsOneWidget);
      expect(find.text('HÔM NAY · 2'), findsOneWidget);
      // Trang đầu chỉ có 1 dòng Sắp tới, API báo 2.
      expect(find.text('SẮP TỚI · 2'), findsOneWidget);
      expect(find.textContaining('Cần thu'), findsNothing);

      await t.tap(find.byKey(const ValueKey('sales-calendar-more')));
      await t.pumpAndSettle();
      expect(api.calls, contains('calendar:*:c2'));
      expect(find.text('Giao đợt 2/3'), findsOneWidget);
      expect(find.text('Cần thu 7.000.000đ'), findsOneWidget);
      expect(find.byKey(const ValueKey('sales-calendar-more')), findsNothing);
      expect(t.takeException(), isNull);
    });

    testWidgets('Xong chỉ ở nhắc tay của mình, gọi API hoàn thành', (t) async {
      final api = await pump(t, const SalesCalendarScreen());
      expect(
        find.byKey(const ValueKey('sales-calendar-done-tay-r2')),
        findsNothing,
      );
      await t.tap(find.byKey(const ValueKey('sales-calendar-done-tay-r1')));
      await t.pumpAndSettle();
      expect(api.completed, ['r1']);
    });

    testWidgets('không quyền bán: giữ hàng không có Gia hạn', (t) async {
      await pump(t, const SalesCalendarScreen(), perms: const {});
      expect(
        find.byKey(const ValueKey('sales-calendar-extend-giu-o1')),
        findsNothing,
      );
      expect(find.text('Hết hạn giữ hàng'), findsOneWidget);
    });

    testWidgets('lỗi tải hiện khối lỗi, không giả rỗng', (t) async {
      await pump(
        t,
        const SalesCalendarScreen(),
        fail: const NetworkException('Mất mạng'),
      );
      expect(
        find.byKey(const ValueKey('sales-calendar-error')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('sales-calendar-empty')), findsNothing);
    });
  });

  group('Hoạt động', () {
    testWidgets('mặc định 7 ngày; ngày cuối còn trang sau thì chưa ghi số', (
      t,
    ) async {
      final api = await pump(t, const SalesActivityScreen());
      expect(api.calls.first, 'activities:7:-');
      expect(find.text('HÔM NAY'), findsOneWidget);

      await t.tap(find.byKey(const ValueKey('sales-activity-more')));
      await t.pumpAndSettle();
      expect(find.text('HÔM NAY · 3'), findsOneWidget);
      expect(find.text('HÔM QUA · 1'), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('đổi kỳ gửi period mới', (t) async {
      final api = await pump(t, const SalesActivityScreen());
      await t.tap(find.text('30 ngày'));
      await t.pumpAndSettle();
      expect(api.calls, contains('activities:30:-'));
    });

    testWidgets('lỗi tải hiện khối lỗi', (t) async {
      await pump(
        t,
        const SalesActivityScreen(),
        fail: const NetworkException('Mất mạng'),
      );
      expect(
        find.byKey(const ValueKey('sales-activity-error')),
        findsOneWidget,
      );
    });
  });
}
