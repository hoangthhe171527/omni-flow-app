import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:omni_app/core/network/api_envelope.dart';
import 'package:omni_app/design/theme/omni_theme.dart';
import 'package:omni_app/modules/notifications/application/notifications_providers.dart';
import 'package:omni_app/modules/notifications/data/notifications_api.dart';
import 'package:omni_app/modules/notifications/domain/app_notification.dart';
import 'package:omni_app/modules/sales/data/sales_api.dart';
import 'package:omni_app/modules/sales/domain/sales_process.dart';
import 'package:omni_app/modules/sales/domain/sales_summary.dart';
import 'package:omni_app/modules/sales/domain/sales_todo.dart';
import 'package:omni_app/modules/tasks/application/tasks_providers.dart';
import 'package:omni_app/modules/tasks/data/tasks_api.dart';
import 'package:omni_app/modules/tasks/domain/task.dart';
import 'package:omni_app/modules/tasks/domain/task_permissions.dart';
import 'package:omni_app/modules/tasks/presentation/my_tasks_page.dart';
import 'package:omni_app/security/permissions/access_policy.dart';
import 'package:omni_app/security/session/session.dart';
import 'package:omni_app/security/session/session_controller.dart';

/// Tab Việc sau Bán hàng Đợt 3 (câu chốt 1 + 3): thẻ "Đơn cần xử lý" chỉ hiện
/// với người có quyền Việc cần làm của Bán hàng; nhóm việc không kế hoạch tên
/// "Việc của tôi" và có dòng "Thêm việc cần làm" khi được ghi việc.
void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));

  Future<_Sales> pump(
    WidgetTester t, {
    required Set<String> perms,
    List<Map<String, dynamic>> tasks = const [
      {'id': 't1', 'title': 'Gọi lại chị Hà'},
      {'id': 't2', 'title': 'YAMAHA U3H', 'project_name': 'Đàn cơ tháng 12'},
    ],
  }) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async => null,
    );
    final sales = _Sales();
    final policy = AccessPolicy(perms);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          tasksApiProvider.overrideWithValue(_Tasks(tasks)),
          salesApiProvider.overrideWithValue(sales),
          notificationsApiProvider.overrideWithValue(_NoNotifications()),
          notificationRealtimeProvider.overrideWithValue(null),
          taskAccessProvider.overrideWithValue(TaskAccess.of(policy)),
          sessionProvider.overrideWithValue(
            Session(
              status: SessionStatus.authenticated,
              user: const SessionUser(
                id: 'u1',
                fullName: 'Lan',
                email: 'l@t.vn',
              ),
              policy: policy,
            ),
          ),
        ],
        child: MaterialApp(
          theme: OmniTheme.light(TargetPlatform.android),
          home: const MyTasksPage(),
        ),
      ),
    );
    await t.pumpAndSettle();
    return sales;
  }

  testWidgets('sale: thẻ Đơn cần xử lý ở đầu, số theo /sales/todo', (t) async {
    final sales = await pump(
      t,
      perms: {'tasks.read', 'tasks.write', 'analytics.sales_action.read'},
    );
    expect(find.text('ĐƠN CẦN XỬ LÝ'), findsOneWidget);
    expect(find.byKey(const ValueKey('sales-todo-card')), findsOneWidget);
    final card = find.byKey(const ValueKey('sales-todo-card'));
    Finder inCard(String s) =>
        find.descendant(of: card, matching: find.text(s));
    expect(inCard('Chờ duyệt'), findsOneWidget);
    expect(inCard('2'), findsOneWidget);
    expect(inCard('3'), findsOneWidget);
    expect(inCard('4'), findsOneWidget);
    expect(inCard('Giữ hàng quá hạn chưa cọc'), findsNothing);
    expect(sales.calls, [null], reason: 'phạm vi người xem, một lần gọi');
  });

  testWidgets(
    'thợ (không quyền bán hàng): không có thẻ, không gọi /sales/todo',
    (t) async {
      final sales = await pump(t, perms: {'tasks.read', 'tasks.write'});
      expect(find.text('ĐƠN CẦN XỬ LÝ'), findsNothing);
      expect(sales.calls, isEmpty);
    },
  );

  testWidgets(
    'nhóm "Việc của tôi" thay "Việc chung", có dòng Thêm việc cần làm',
    (t) async {
      await pump(t, perms: {'tasks.read', 'tasks.write'});
      expect(find.text('VIỆC CỦA TÔI'), findsOneWidget);
      expect(find.text('VIỆC CHUNG'), findsNothing);
      expect(find.text('Thêm việc cần làm'), findsOneWidget);
    },
  );

  testWidgets('chỉ đọc việc: không có dòng thêm', (t) async {
    await pump(t, perms: {'tasks.read'});
    expect(find.text('VIỆC CỦA TÔI'), findsOneWidget);
    expect(find.text('Thêm việc cần làm'), findsNothing);
  });

  testWidgets('sale chưa có việc nào: vẫn thấy thẻ đơn + câu trống', (t) async {
    await pump(
      t,
      perms: {'tasks.read', 'tasks.write', 'analytics.sales_action.read'},
      tasks: const [],
    );
    expect(find.byKey(const ValueKey('sales-todo-card')), findsOneWidget);
    expect(find.text('Hôm nay không có việc nào'), findsOneWidget);
  });
}

class _Sales implements SalesApi {
  final calls = <String?>[];

  @override
  Future<SalesTodo> todo({String? userId}) async {
    calls.add(userId);
    return SalesTodo.fromJson({
      'counts': {'wait': 2, 'hold': 1, 'ship': 3, 'owe': 4, 'owe_amount': 1},
      'groups': const {},
    });
  }

  @override
  Future<SalesProcess> process() async => const SalesProcess();

  @override
  Future<SalesSummary> summary(String month, {String? userId}) =>
      throw UnimplementedError();

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _Tasks implements TasksApi {
  _Tasks(this._tasks);

  final List<Map<String, dynamic>> _tasks;

  @override
  Future<Paged<Task>> mine({
    required TaskBucket bucket,
    int page = 1,
    int perPage = 20,
  }) async => Paged(
    items: _tasks.map(Task.fromJson).toList(),
    pagination: ApiPagination(
      currentPage: 1,
      lastPage: 1,
      perPage: 20,
      total: _tasks.length,
    ),
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NoNotifications implements NotificationsApi {
  @override
  Future<Paged<AppNotification>> list({
    int page = 1,
    int perPage = 20,
    bool unreadOnly = false,
  }) async => const Paged.empty();

  @override
  Future<int> unreadCount() async => 0;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
