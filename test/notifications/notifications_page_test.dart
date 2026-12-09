import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/core/network/api_envelope.dart';
import 'package:omni_app/design/components/components.dart';
import 'package:omni_app/design/theme/omni_theme.dart';
import 'package:omni_app/modules/notifications/data/notifications_api.dart';
import 'package:omni_app/modules/notifications/domain/app_notification.dart';
import 'package:omni_app/modules/notifications/presentation/notifications_page.dart';
import 'package:omni_app/security/session/session.dart';
import 'package:omni_app/security/session/session_controller.dart';

class _FakeApi implements NotificationsApi {
  _FakeApi({
    required this.unread,
    this.emptyWhenUnreadOnly = false,
    this.countPending = false,
  });

  final int unread;
  final bool emptyWhenUnreadOnly;

  /// Số chưa đọc chưa về (đang tải).
  final bool countPending;

  final marked = <String>[];

  @override
  Future<Paged<AppNotification>> list({
    int page = 1,
    int perPage = 20,
    bool unreadOnly = false,
  }) async {
    final now = DateTime.now();
    final items = unreadOnly && emptyWhenUnreadOnly
        ? <AppNotification>[]
        : [
            AppNotification(
              id: 'n1',
              kind: NotificationKind.taskAssigned,
              title: 'tn1',
              body: 'bn1',
              createdAt: now,
              entityType: 'task',
              entityId: 't1',
            ),
            AppNotification(
              id: 'n2',
              kind: NotificationKind.taskCompleted,
              title: 'tn2',
              body: 'bn2',
              createdAt: now.subtract(const Duration(days: 1)),
              entityType: 'task',
              entityId: 't2',
            ),
            AppNotification(
              id: 'n-msg',
              kind: NotificationKind.inboxMessage,
              title: 'Tin nhan bi an khoi chuong',
              body: 'Khong hien tren chuong',
              createdAt: now,
              entityType: 'conversation',
              entityId: 'c1',
            ),
            AppNotification(
              id: 'n3',
              kind: NotificationKind.other,
              title: 'tn3',
              body: 'bn3',
              createdAt: now.subtract(const Duration(days: 1)),
              readAt: now,
            ),
          ];
    return Paged(
      items: items,
      pagination: ApiPagination(
        currentPage: 1,
        perPage: perPage,
        total: items.length,
        lastPage: 1,
      ),
    );
  }

  @override
  Future<void> markRead(String id) async => marked.add(id);

  @override
  Future<void> markAllRead() async {}

  @override
  Future<int> unreadCount() async {
    if (countPending) return Completer<int>().future;
    return unread;
  }
}

void main() {
  final tasks = <String>[];
  final convs = <String>[];
  late _FakeApi api;

  setUp(() {
    tasks.clear();
    convs.clear();
  });

  Future<void> pump(
    WidgetTester t, {
    int unread = 2,
    bool emptyWhenUnreadOnly = false,
    bool reducedMotion = false,
    bool countPending = false,
  }) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          notificationsApiProvider.overrideWithValue(
            api = _FakeApi(
              unread: unread,
              emptyWhenUnreadOnly: emptyWhenUnreadOnly,
              countPending: countPending,
            ),
          ),
          sessionProvider.overrideWithValue(const Session.unauthenticated()),
        ],
        child: MaterialApp(
          theme: OmniTheme.light(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(disableAnimations: reducedMotion),
            child: child!,
          ),
          home: NotificationsPage(
            onOpenTask: tasks.add,
            onOpenConversation: convs.add,
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  testWidgets('nhóm Hôm nay / Trước đó và thanh chọn có số server', (t) async {
    await pump(t);
    // Đầu nhóm chữ HOA (spec phong cách iOS §3.4).
    expect(find.text('HÔM NAY'), findsOneWidget);
    expect(find.text('TRƯỚC ĐÓ'), findsOneWidget);
    expect(find.bySemanticsLabel('Chưa đọc, 2'), findsOneWidget);
    // Tin nhắn không hiển thị trong phần chuông thông báo.
    expect(find.text('Tin nhan bi an khoi chuong'), findsNothing);
  });

  testWidgets('mỗi nhóm ngày là một thẻ lồng bo 16 (phong cách iOS §3.5)', (
    t,
  ) async {
    await pump(t);

    for (final label in ['Hôm nay', 'Trước đó']) {
      final group = find.byKey(ValueKey('notification-group-$label'));
      expect(t.widget<OmniSliverGroup>(group).title, label);
      final material = t.widget<Material>(
        find.descendant(of: group, matching: find.byType(Material)).first,
      );
      // Bo góc khai qua `shape` (tương phản cao thêm viền vào chính shape đó).
      final shape = material.shape! as RoundedRectangleBorder;
      final radius = shape.borderRadius as BorderRadius;
      expect(radius.topLeft, const Radius.circular(16), reason: label);
      expect(material.clipBehavior, Clip.antiAlias, reason: label);
    }
  });

  testWidgets(
    'bấm thông báo việc mở việc, loại lạ không đi đâu, tin nhắn không hiện trên chuông',
    (t) async {
      await pump(t);
      expect(find.text('Tin nhan bi an khoi chuong'), findsNothing);
      await t.tap(find.text('tn2'));
      await t.tap(find.text('tn1'));
      await t.tap(find.text('tn3'));
      await t.pump();
      expect(convs, isEmpty);
      expect(tasks, ['t2', 't1']);
    },
  );

  // Số chưa về mà hiện "· 0" là nói dối "không có gì chưa đọc".
  testWidgets('đang tải số chưa đọc → "Chưa đọc" không kèm số', (t) async {
    await pump(t, countPending: true);
    expect(find.text('Chưa đọc'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp(r'^Chưa đọc \d')), findsNothing);
  });

  testWidgets('bấm thông báo chưa đọc → gọi markRead, dòng thành đã đọc', (
    t,
  ) async {
    final handle = t.ensureSemantics();
    await pump(t);
    expect(find.bySemanticsLabel('Chưa đọc, tn2, bn2'), findsOneWidget);

    await t.tap(find.text('tn2'));
    await t.pumpAndSettle();

    expect(api.marked, ['n2']);
    expect(find.bySemanticsLabel('Chưa đọc, tn2, bn2'), findsNothing);
    expect(find.bySemanticsLabel('tn2, bn2'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('dòng là nút có nhãn "Chưa đọc, …" và nhận onTap ngữ nghĩa', (
    t,
  ) async {
    final handle = t.ensureSemantics();
    await pump(t);
    final node = t.getSemantics(find.bySemanticsLabel('Chưa đọc, tn2, bn2'));
    expect(node, isSemantics(isButton: true, hasTapAction: true));
    expect(find.bySemanticsLabel('tn3, bn3'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('danh sách ngắn vẫn kéo-để-tải-lại được', (t) async {
    await pump(t);
    final list = t.widget<CustomScrollView>(
      find.byType(CustomScrollView).first,
    );
    expect(list.physics, isA<AlwaysScrollableScrollPhysics>());
  });

  testWidgets('Chưa đọc trống → "Bạn đã đọc hết thông báo"', (t) async {
    await pump(t, emptyWhenUnreadOnly: true);
    // Phông test rộng gấp đôi chữ thật: viên lọt dưới "Đọc hết" cuối hàng —
    // cuộn hàng lọc tới viên trước khi chạm.
    await t.ensureVisible(find.bySemanticsLabel('Chưa đọc, 2'));
    await t.pumpAndSettle();
    await t.tap(find.bySemanticsLabel('Chưa đọc, 2'));
    await t.pumpAndSettle();
    expect(find.text('Bạn đã đọc hết thông báo'), findsOneWidget);
  });

  testWidgets('Đọc hết bị khoá khi N = 0', (t) async {
    await pump(t, unread: 0);
    final b = t.widget<TextButton>(find.widgetWithText(TextButton, 'Đọc hết'));
    expect(b.onPressed, isNull);
  });

  testWidgets('giảm chuyển động: không còn khung hoạt ảnh sau một pump', (
    t,
  ) async {
    await pump(t, reducedMotion: true);
    expect(find.byType(TweenAnimationBuilder<double>), findsNothing);
    expect(t.hasRunningAnimations, isFalse);
  });

  testWidgets('có chuyển động: lượt mở đầu, mỗi thẻ nhóm ngày cùng rise', (
    t,
  ) async {
    await pump(t);
    final rows = find.byType(NotificationRow).evaluate().length;
    expect(rows, greaterThan(0));
    expect(find.byType(TweenAnimationBuilder<double>), findsNWidgets(2));
  });
}
