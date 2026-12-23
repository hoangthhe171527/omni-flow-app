import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:go_router/go_router.dart';

import '../core/config/app_config.dart';
import '../core/domain/industry_vocabulary.dart';
import '../core/nav/account_extras_slot.dart';
import '../core/lifecycle/background_policy.dart';
import '../core/network/feature_disabled.dart';
import '../core/realtime/realtime_client.dart';
import '../core/search/recent_search_store.dart';
import '../core/storage/preferences_store.dart';
import '../core/theme/theme_mode_controller.dart';
import '../design/components/components.dart';
import '../design/theme/omni_theme.dart';
import '../modules/chat/chat.dart';
import '../modules/claude/claude.dart';
import '../modules/customers/application/customers_providers.dart';
import '../modules/feedback/routes.dart';
import '../modules/hr/routes.dart';
import '../modules/inbox/inbox_routes.dart';
import '../modules/kpi/routes.dart';
import '../modules/notifications/application/notifications_providers.dart';
import '../modules/notifications/application/push_notifications.dart';
import '../modules/notifications/presentation/notification_drop.dart';
import '../modules/notifications/routes.dart';
import '../modules/orders/orders.dart';
import '../modules/warranty/routes.dart';
import '../modules/opportunities/application/opportunities_providers.dart';
import '../modules/plans/application/plans_providers.dart';
import '../modules/settings/presentation/widgets/account_menu_button.dart';
import '../modules/tasks/application/tasks_providers.dart';
import '../modules/tasks/tasks_module.dart';
import '../modules/team/application/team_providers.dart';
import '../security/session/session_controller.dart';
import '../security/session/session.dart';
import 'apps/app_manifest.dart';
import 'perf/performance_scope_host.dart';
import 'router/app_router.dart';
import 'shell/directory_page.dart' show AppSettingsSections;
import 'shell/launch_splash.dart';
import 'update/app_update_gate.dart';

Widget _accountExtras(BuildContext context) => const AppSettingsSections();

/// Nghe sự kiện `entity.changed` (`authz` / `membership` / `org_unit`) từ Reverb:
/// khi admin đổi phân quyền, vai trò hoặc đội trên Web, app tự tải lại `/auth/context`
/// và `/apps` để cập nhật màn hình ngay mà không cần tắt app mở lại.
final _authzRealtimeSyncProvider = Provider<void>((ref) {
  final tenantId = ref.watch(
    sessionProvider.select((s) => s.isAuthenticated ? s.tenant?.id : null),
  );
  if (tenantId == null || tenantId.isEmpty) return;
  final unsubscribe = ref
      .watch(realtimeClientProvider)
      .subscribePrivate('tenant.$tenantId.entities', (event) {
        if (event.event != 'entity.changed') return;
        if (!const {'authz', 'org_unit'}.contains(event.data['type'])) return;
        unawaited(ref.read(featureFlagRefresherProvider).request());
      });
  ref.onDispose(unsubscribe);
});

/// Kho "Tìm gần đây" của người đang đăng nhập ở công ty đang chọn: khoá gắn
/// `<công ty>.<người>` nên đổi công ty / người là danh sách khác.
final _recentSearchStoreProvider = Provider<RecentSearchStore>((ref) {
  final scope = ref.watch(
    sessionProvider.select(
      (s) => '${s.tenant?.id ?? '-'}.${s.user?.id ?? '-'}',
    ),
  );
  PreferencesStore? prefs;
  try {
    prefs = ref.watch(preferencesStoreProvider);
  } on Object {
    prefs = null; // Bài kiểm không cắm SharedPreferences: giữ trong bộ nhớ.
  }
  return RecentSearchStore(prefs: prefs, scope: scope);
});

class OmniApp extends ConsumerStatefulWidget {
  const OmniApp({super.key});

  @override
  ConsumerState<OmniApp> createState() => _OmniAppState();
}

class _OmniAppState extends ConsumerState<OmniApp> with WidgetsBindingObserver {
  late final ProviderSubscription<Session> _sessionListener;
  late final ProviderSubscription<IndustryVocabulary> _vocabularyListener;
  late final void Function() _unregisterPreLogout;
  late final BackgroundPolicy _background;

  @override
  void initState() {
    super.initState();
    _background = BackgroundPolicy(
      onSettled: _onLongBackground,
      onResumed: _onResumed,
    );
    WidgetsBinding.instance.addObserver(this);
    // Gọi thoại Đợt 3: nghe màn gọi hệ thống (CallKit / Android) NGAY lúc
    // mở app — iOS đánh thức app ở nền bằng push VoIP, người dùng bấm Nhận
    // trên màn khoá trước khi đăng nhập kịp khôi phục.
    ref.read(chatSystemCallProvider);
    // Từ vựng ngành (Gói ngành): chữ cây, tân trang… theo công ty đang chọn.
    _vocabularyListener = listenIndustryVocabulary(ref);
    final push = ref.read(pushNotificationsProvider);
    _unregisterPreLogout = ref
        .read(sessionPreLogoutProvider)
        .register(push.stop);
    _sessionListener = ref.listenManual<Session>(sessionProvider, (
      previous,
      session,
    ) {
      unawaited(push.onSessionChanged(previous, session));
      if (session.isAuthenticated) {
        _openPushIntent(ref.read(pushIntentProvider));
      } else {
        // The realtime socket was authorized with the ending session's token,
        // and its channels belong to that tenant. Leaving it open would carry
        // one workspace's message stream into the next sign-in — including a
        // tenant switch, which is a session change like any other.
        unawaited(ref.read(realtimeClientProvider).disconnect());
      }
    }, fireImmediately: true);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _background.dispose();
    _unregisterPreLogout();
    _sessionListener.close();
    _vocabularyListener.close();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) =>
      _background.onState(state);

  @override
  void didHaveMemoryPressure() {
    // Hệ điều hành sắp giết app: xả cache ảnh đã giải mã (tải lại được từ đĩa).
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
  }

  /// Ở nền quá 60 giây: tạm ngắt socket (giữ kênh/listener). Tin lúc nền đã có
  /// push; giữ socket sống chỉ tốn pin và dữ liệu.
  void _onLongBackground() {
    if (!ref.read(sessionProvider).isAuthenticated) return;
    // Đang gọi thoại (khoá màn khi đang nói): socket còn chở báo hiệu
    // WebRTC + trạng thái cuộc gọi — không tạm ngắt.
    if (ref.read(chatCallInProgressProvider)) return;
    unawaited(ref.read(realtimeClientProvider).pause());
  }

  void _onResumed(bool afterLongBackground) {
    if (!ref.read(sessionProvider).isAuthenticated) return;

    // Nối lại là no-op khi socket còn sống; cũng là cách đưa socket đã tạm ngắt
    // về trạng thái cũ.
    unawaited(ref.read(realtimeClientProvider).connect());
    // Đồng bộ phân quyền + bản khai báo ứng dụng (có cooldown 30s) để thay đổi
    // quyền/đội từ Web luôn phản ánh ngay khi mở lại app.
    unawaited(ref.read(featureFlagRefresherProvider).request());
    // Quay lại sau vài giây (kéo thanh thông báo, hộp thoại quyền...) thì không
    // có gì để làm mới.
    if (!afterLongBackground) return;

    unawaited(ref.read(pushNotificationsProvider).ensureRegistered());

    // Socket có thể đã chết LẶNG trong lúc app ở nền: proxy hết hạn chờ, nhà
    // mạng cắt kết nối dài, máy ngủ. Màn hình lúc ấy hiện dữ liệu cũ mà trông y
    // hệt dữ liệu mới — trên dòng việc, "đứng yên" đọc giống hệt "chưa ai làm
    // gì". Nên nối lại VÀ buộc một lượt tải lại, không tin vào socket.
    ref.read(taskRealtimeSignalProvider.notifier).bump();
    ref.read(planRealtimeSignalProvider.notifier).bump();
    ref.read(customerRealtimeSignalProvider.notifier).bump();
    ref.read(opportunityRealtimeSignalProvider.notifier).bump();
    ref.read(teamRealtimeSignalProvider.notifier).bump();
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(_authzRealtimeSyncProvider);
    ref.listen<PushIntent?>(pushIntentProvider, (_, intent) {
      _openPushIntent(intent);
    });

    return MaterialApp.router(
      title: AppConfig.appName,
      theme: OmniTheme.light(),
      darkTheme: OmniTheme.dark(),
      // Hệ điều hành bật "Tăng tương phản": giao diện `hc` của Chuẩn Mobile UI.
      highContrastTheme: OmniTheme.highContrast(),
      // Was pinned to light, so a phone in dark mode got one glaring white app
      // — worst of all on the messaging screens, which sit next to Zalo.
      themeMode: ref.watch(themeModeProvider),
      routerConfig: ref.watch(routerProvider),
      debugShowCheckedModeBanner: false,
      locale: const Locale('vi'),
      supportedLocales: const [Locale('vi'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      builder: (context, child) {
        // Pin text scaling to a sane band: the inbox row packs a name, a source
        // pill, a preview and a time into one line, and it breaks apart past
        // ~1.3x. Clamping keeps large-font accessibility usable rather than
        // ignoring it.
        final scale = MediaQuery.textScalerOf(
          context,
        ).clamp(minScaleFactor: 0.9, maxScaleFactor: 1.3);
        return MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: scale),
          // Cắm nút tài khoản MỘT lần, ở trên mọi route. Từ đây, màn nào dựng
          // `OmniAppBar` cũng có nút ở góc phải mà không phải nhớ gì — xem
          // docblock của `OmniAccountSlot` về lý do là chỗ cắm chứ không phải
          // một import thẳng từ design lên module.
          child: AccountExtrasSlot(
            // Khung ứng dụng: Cài đặt ứng dụng + Trợ giúp ở cuối Tài khoản.
            builder: _accountExtras,
            child: OmniAccountSlot(
              builder: (_) => const AccountMenuButton(),
              tileBuilder: (_) => const AccountMenuButton(tile: true),
              // Chuông của OmniTopBar: số chưa đọc và đích đến đều thuộc về
              // module thông báo, nên cắm ở đây thay vì import ngược từ design.
              child: OmniTopBarSlot(
                unreadOf: (ref) =>
                    ref.watch(unreadNotificationCountProvider).valueOrNull ?? 0,
                // Chuông KHÔNG chuyển trang (người dùng 12/11, thay quyết định
                // 08/11): bảng kính "giọt nước" nở từ chính nút chuông; trang
                // đầy đủ qua "Xem tất cả".
                onBell: (context, anchor) {
                  final router = GoRouter.of(context);
                  showNotificationDrop(
                    context,
                    anchor: anchor,
                    onOpenTask: (id) => router.pushNamed(
                      TasksModule.detail,
                      pathParameters: {'id': id},
                    ),
                    onOpenConversation: (id) => router.pushNamed(
                      InboxRoutes.thread,
                      pathParameters: {'id': id},
                    ),
                    onSeeAll: () => router.pushNamed(NotificationRoutes.centre),
                  );
                },
                // Bậc hiệu năng (làm mờ đầy đủ / giảm / tối giản) cho cả app,
                // tự hạ khi đo thấy giật — rà soát hiệu năng 08/11/2026.
                child: PerformanceScopeHost(
                  // Hiệu ứng mở app phủ lên router, không nằm trong nó — xem
                  // docblock của LaunchSplash về lý do không làm chậm điều hướng.
                  // "Tìm gần đây" của thanh tìm chung: một kho theo phiên.
                  child: RecentSearchScope(
                    store: ref.watch(_recentSearchStoreProvider),
                    child: LaunchSplash(
                      // Gọi thoại: màn gọi + thanh xanh "Chạm để quay lại"
                      // nằm trên router — đổi màn không ngắt cuộc gọi.
                      // Bản quá cũ (426 APP_TOO_OLD): phủ màn "Cần cập nhật".
                      child: AppUpdateGate(
                        child: ChatCallHost(
                          child: child ?? const SizedBox.shrink(),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  void _openPushIntent(PushIntent? intent) {
    if (intent == null || !ref.read(sessionProvider).isAuthenticated) return;
    ref.read(pushIntentProvider.notifier).state = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final router = ref.read(routerProvider);
      if (intent.target.isHr) {
        _openHrIntent(router, intent);
        return;
      }
      if (intent.target.isMcp) {
        _openMcpIntent(router, intent);
        return;
      }
      if (intent.target.isOrder) {
        _openOrderIntent(router, intent);
        return;
      }
      if (intent.target == PushTarget.warranty) {
        router.pushNamed(
          WarrantyRoutes.claim,
          pathParameters: {'claimId': intent.id},
        );
        return;
      }
      if (intent.target == PushTarget.chatRoom) {
        router.pushNamed(
          ChatRoutes.room,
          pathParameters: {'id': intent.id},
          queryParameters: {
            'm': ?intent.messageId,
            if (intent.seq != null) 's': '${intent.seq}',
          },
        );
        // "Gọi lại" trên push "Cuộc gọi nhỡ": mở phòng rồi gọi luôn.
        if (intent.callBack) ref.read(chatCallBackProvider)(intent.id);
        return;
      }
      final route = switch (intent.target) {
        PushTarget.conversation => InboxRoutes.thread,
        PushTarget.feedback => FeedbackRoutes.detail,
        _ => TasksModule.detail,
      };
      router.pushNamed(route, pathParameters: {'id': intent.id});
    });
  }

  /// Đơn hàng: mở chi tiết đơn. Yêu cầu gộp: tấm xử lý đặt lên màn đang mở;
  /// chưa có màn (khởi động lạnh) thì mở danh sách đơn, yêu cầu nằm ở ⋮.
  void _openOrderIntent(GoRouter router, PushIntent intent) {
    if (intent.target == PushTarget.order) {
      router.pushNamed(
        OrdersRoutes.detail,
        pathParameters: {'orderId': intent.id},
      );
      return;
    }
    final nav = router.routerDelegate.navigatorKey.currentContext;
    if (nav != null && nav.mounted) {
      unawaited(openMergeRequestSheet(nav, intent.id));
      return;
    }
    router.goNamed(OrdersRoutes.list);
  }

  /// Kết nối Claude: đề xuất → sheet duyệt đặt lên màn đang mở (artifact
  /// § 7: khay duyệt trên Thông báo); chưa có màn (khởi động lạnh) → màn Kết
  /// nối Claude mở sẵn sheet. Khoá sắp hết hạn → màn Kết nối Claude.
  void _openMcpIntent(GoRouter router, PushIntent intent) {
    if (intent.target == PushTarget.mcpProposal) {
      final nav = router.routerDelegate.navigatorKey.currentContext;
      if (nav != null && nav.mounted) {
        showMcpProposalSheet(nav, intent.id);
        return;
      }
      router.pushNamed(
        ClaudeRoutes.connection,
        queryParameters: {ClaudeRoutes.proposalQuery: intent.id},
      );
      return;
    }
    router.pushNamed(ClaudeRoutes.connection);
  }

  /// Thông báo Nhân sự mở đúng màn (nhan-su-kpi/00 §9). Màn là branch của
  /// shell nên dùng `goNamed`; id thiếu thì mở danh sách.
  void _openHrIntent(GoRouter router, PushIntent intent) {
    final approver = ref.read(sessionProvider).policy.canAny(const [
      'hr.requests.approve',
      'hr.attendance.manage',
    ]);
    final (name, query) = hrIntentRoute(intent, approver: approver);
    router.goNamed(name, queryParameters: query);
  }
}

/// Tên route + query cho một thông báo Nhân sự / KPI ([PushTarget.isHr]).
@visibleForTesting
(String, Map<String, String>) hrIntentRoute(
  PushIntent intent, {
  required bool approver,
}) {
  final id = intent.id;
  return switch (intent.target) {
    PushTarget.hrDay => (
      HrRoutes.timesheet,
      id.isEmpty ? const <String, String>{} : {'date': id},
    ),
    // Người duyệt nhận "có đơn mới"; người gửi nhận "đơn đã duyệt". Cùng
    // `data.type`, nên người có quyền duyệt mở màn Duyệt đơn.
    PushTarget.hrRequest when approver => (
      HrRoutes.approvals,
      id.isEmpty ? const <String, String>{} : {'id': id},
    ),
    PushTarget.hrRequest ||
    PushTarget.hrMyRequest => (HrRoutes.requests, const <String, String>{}),
    PushTarget.hrWorkshopToday => (HrRoutes.workshop, const <String, String>{}),
    PushTarget.hrPayslip => (
      HrRoutes.payslip,
      id.isEmpty ? const <String, String>{} : {'period': id},
    ),
    // Tin chốt kỳ KPI đội cũ: màn "Thưởng đội" đã gỡ → KPI của tôi.
    PushTarget.hrKpi => (KpiRoutes.my, const <String, String>{}),
    // Thưởng / phạt KPI: "KPI của tôi" đúng kỳ (chỉ tiêu cá nhân hay đội
    // đều hiện ở đó); thiếu kỳ → tháng này.
    PushTarget.kpiPlan => (
      KpiRoutes.my,
      id.isEmpty ? const <String, String>{} : {'period': id},
    ),
    _ => (HrRoutes.clock, const <String, String>{}),
  };
}
