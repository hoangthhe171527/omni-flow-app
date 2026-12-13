import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:omni_app/core/error/app_exception.dart';
import 'package:omni_app/design/theme/omni_theme.dart';
import 'package:omni_app/modules/sales/data/sales_api.dart';
import 'package:omni_app/modules/sales/domain/sales_process.dart';
import 'package:omni_app/modules/sales/domain/sales_summary.dart';
import 'package:omni_app/modules/sales/domain/sales_todo.dart';
import 'package:omni_app/modules/sales/presentation/sales_todo_page.dart';
import 'package:omni_app/security/permissions/access_policy.dart';
import 'package:omni_app/security/session/session.dart';
import 'package:omni_app/security/session/session_controller.dart';

Map<String, dynamic> _o(String id, String rep, String name, {int paid = 0}) => {
  'id': id,
  'code': 'DH-$id',
  'status': 'new',
  'rep': rep,
  'rep_name': name,
  'customer_name': 'Khách $id',
  'product': 'YAMAHA U3H',
  'total': 58000000,
  'paid': paid,
  'outstanding': 58000000 - paid,
  'hold_until': '2026-12-01',
};

class _Api implements SalesApi {
  final approved = <String>[];
  Object? failApprove;
  var wait = [_o('031', 'u2', 'Minh')];

  @override
  Future<SalesTodo> todo({String? userId}) async => SalesTodo.fromJson({
    'scope_user_ids': null,
    'counts': {
      'wait': wait.length,
      'hold': 1,
      'ship': 0,
      'owe': 1,
      'owe_amount': 18000000,
    },
    'groups': {
      'wait': wait,
      'hold': [_o('014', 'u3', 'Lan')],
      'ship': <Object>[],
      'owe': [_o('018', 'u3', 'Lan', paid: 40000000)],
    },
  });

  @override
  Future<SalesProcess> process() async => const SalesProcess();

  @override
  Future<SalesSummary> summary(String month, {String? userId}) =>
      throw UnimplementedError();

  @override
  Future<void> approve(String orderId) async {
    if (failApprove != null) throw failApprove!;
    approved.add(orderId);
    wait = [];
  }
}

void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));

  Future<_Api> pump(WidgetTester t, {Set<String> perms = const {}}) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async => null,
    );
    final api = _Api();
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          salesApiProvider.overrideWithValue(api),
          sessionProvider.overrideWithValue(
            Session(
              status: SessionStatus.authenticated,
              user: const SessionUser(
                id: 'u1',
                fullName: 'Quản lý',
                email: 'q@t.vn',
              ),
              policy: AccessPolicy({'analytics.sales_action.read', ...perms}),
            ),
          ),
        ],
        child: MaterialApp(
          theme: OmniTheme.light(TargetPlatform.android),
          home: const SalesTodoPage(),
        ),
      ),
    );
    await t.pumpAndSettle();
    return api;
  }

  testWidgets('cả đội: bốn nhóm có hàng (giữ hàng quá hạn hiện), tiền đủ số', (
    t,
  ) async {
    await pump(t);
    expect(find.text('CHỜ DUYỆT · 1'), findsOneWidget);
    expect(find.text('GIỮ HÀNG QUÁ HẠN CHƯA CỌC · 1'), findsOneWidget);
    expect(find.text('THU TIỀN · 1'), findsOneWidget);
    expect(find.textContaining('Xem của Cả đội'), findsOneWidget);
    expect(find.textContaining('18.000.000'), findsWidgets);
    expect(
      find.textContaining('Tổng 58.000.000đ · đã thu 40.000.000đ'),
      findsOneWidget,
    );
    // Không có orders.write → không có nút Duyệt.
    expect(find.text('Duyệt'), findsNothing);
  });

  testWidgets('chọn một sale → ẩn nhóm giữ hàng quá hạn', (t) async {
    await pump(t);
    await t.tap(find.byKey(const ValueKey('sales-todo-who')));
    await t.pumpAndSettle();
    await t.tap(find.text('Minh'));
    await t.pumpAndSettle();
    expect(find.textContaining('Xem của Minh'), findsOneWidget);
    expect(find.text('GIỮ HÀNG QUÁ HẠN CHƯA CỌC · 1'), findsNothing);
  });

  testWidgets('Duyệt: hỏi lại kèm mã, khách, số tiền → gọi API, đơn rời nhóm', (
    t,
  ) async {
    final api = await pump(t, perms: {'orders.write'});
    await t.tap(find.byKey(const ValueKey('sales-todo-approve-031')));
    await t.pumpAndSettle();
    expect(find.text('Duyệt đơn DH-031?'), findsOneWidget);
    expect(
      find.text('Khách 031 · 58.000.000đ. Đơn chuyển sang Đã chốt.'),
      findsOneWidget,
    );
    await t.tap(find.text('Duyệt').last);
    await t.pumpAndSettle();
    expect(api.approved, ['031']);
    expect(find.text('Đã duyệt đơn DH-031'), findsOneWidget);
    expect(find.textContaining('CHỜ DUYỆT'), findsNothing);
  });

  testWidgets('Duyệt lỗi (422) → báo câu của máy chủ, đơn còn đó', (t) async {
    final api = await pump(t, perms: {'orders.write'});
    api.failApprove = const ValidationException('Cây chưa về kho.');
    await t.tap(find.byKey(const ValueKey('sales-todo-approve-031')));
    await t.pumpAndSettle();
    await t.tap(find.text('Duyệt').last);
    await t.pumpAndSettle();
    expect(api.approved, isEmpty);
    expect(find.text('Cây chưa về kho.'), findsOneWidget);
    expect(find.text('CHỜ DUYỆT · 1'), findsOneWidget);
  });
}
