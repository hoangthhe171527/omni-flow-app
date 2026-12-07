import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/module/module_registry.dart';
import '../../core/module/module_route.dart';
import '../../core/nav/tab_order.dart';
import '../../design/platform/omni_platform.dart';
import '../../modules/auth/auth_module.dart';
import '../../modules/settings/presentation/forced_password_page.dart';
import '../../security/session/session.dart';
import '../../security/session/session_controller.dart';
import '../apps/app_manifest.dart';
import '../apps/app_shell_layout.dart';
import '../apps/apps_page.dart';
import '../shell/app_shell.dart';
import '../shell/directory_page.dart';
import '../shell/splash_page.dart';
import 'access_boundary.dart';
import 'session_refresh.dart';
import 'shell_routes.dart';
import 'swipe_back.dart';

final routerProvider = Provider<GoRouter>((ref) {
  final rootKey = GlobalKey<NavigatorState>(debugLabel: 'root');
  // Sống cùng router: một router mới (đổi quyền, đổi tenant) bắt đầu lại từ
  // trống, đúng như mong đợi.
  final pending = _PendingDestination();
  // Mọi mục lên được tab (isTabEligible) thành branch, dựng từ danh sách KHÔNG
  // lọc quyền — người dùng tự chọn mục nào nằm trên thanh. Branch dựng lười.
  final branchEntries = ref.watch(branchNavEntriesProvider);
  final moduleRoutes = ref.watch(moduleRoutesProvider);

  final tabRouteNames = branchEntries.map((e) => e.routeName).toSet();
  final tabRoutes = <String, ModuleRoute>{
    for (final route in moduleRoutes)
      if (tabRouteNames.contains(route.name)) route.name: route,
  };
  final overlayRoutes = moduleRoutes.where(
    (route) => !tabRouteNames.contains(route.name),
  );
  // Khung ứng dụng: màn con (Nhà cung cấp, Đang giữ…) cần làm gốc thanh dưới
  // thì có branch riêng bằng bản sao route — đứng SAU branch "Tất cả" để chỉ
  // số các branch cũ không đổi.
  final cloneNames = ref.watch(appTabCloneRoutesProvider);
  final clones = [
    for (final name in cloneNames)
      for (final route in moduleRoutes)
        if (route.name == name) route,
  ];

  return GoRouter(
    navigatorKey: rootKey,
    initialLocation: ShellRoutes.splashPath,
    refreshListenable: ref.watch(sessionRefreshProvider),
    redirect: (context, state) => _redirect(ref, state, pending),
    routes: [
      GoRoute(
        path: ShellRoutes.splashPath,
        name: ShellRoutes.splash,
        pageBuilder: (_, state) => CustomTransitionPage<void>(
          key: state.pageKey,
          transitionDuration: const Duration(milliseconds: 220),
          reverseTransitionDuration: const Duration(milliseconds: 220),
          transitionsBuilder: (_, animation, _, child) =>
              FadeTransition(opacity: animation, child: child),
          child: const SplashPage(),
        ),
      ),
      StatefulShellRoute.indexedStack(
        pageBuilder: (context, state, navigationShell) =>
            _appLaunchPage(state, AppShell(navigationShell: navigationShell)),
        branches: [
          for (final entry in branchEntries)
            StatefulShellBranch(
              routes: [
                if (tabRoutes[entry.routeName] case final route?)
                  _toGoRoute(route, rootKey, tabRoot: true),
              ],
            ),
          // The "Thêm" tab belongs to the shell, not to a module: it is where
          // every module's non-tab entries surface.
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: ShellRoutes.morePath,
                name: ShellRoutes.more,
                builder: (_, _) => const DirectoryPage(),
              ),
            ],
          ),
          for (final route in clones)
            StatefulShellBranch(
              routes: [
                GoRoute(
                  path: '$appTabPathPrefix${route.path}',
                  name: appTabCloneName(route.name),
                  pageBuilder: (context, state) => _adaptivePage(
                    context,
                    state,
                    AccessBoundary(
                      requirement: route.access,
                      child: route.builder(context, state),
                    ),
                  ),
                  // Màn con của bản sao (Chi tiết lô dưới Lô hàng Nhập khẩu,
                  // NK-3) ở lại trong branch này: mở theo đường dẫn tương đối
                  // thì thanh tab giữ đúng mục. Tên đổi theo bản sao để không
                  // trùng route gốc.
                  routes: [
                    for (final child in route.children)
                      _toGoRoute(child, rootKey, rename: appTabCloneName),
                  ],
                ),
              ],
            ),
        ],
      ),
      // Mật khẩu tạm do quản trị tổng cấp: chặn mọi màn tới khi đổi xong.
      GoRoute(
        path: ForcedPasswordPage.path,
        pageBuilder: (_, state) =>
            _appLaunchPage(state, const ForcedPasswordPage()),
      ),
      GoRoute(
        path: ShellRoutes.appsPath,
        name: ShellRoutes.apps,
        pageBuilder: (_, state) => _appLaunchPage(
          state,
          AppsPage(resume: state.uri.queryParameters['resume'] == '1'),
        ),
      ),
      for (final route in overlayRoutes) _toGoRoute(route, rootKey),
    ],
  );
});

/// Hiệu ứng mở/thoát ứng dụng kiểu iOS: hiện mượt + phóng nhẹ thay vì trượt
/// ngang từ phải sang.
Page<void> _appLaunchPage(GoRouterState state, Widget child) {
  return CustomTransitionPage<void>(
    key: state.pageKey,
    transitionDuration: const Duration(milliseconds: 300),
    reverseTransitionDuration: const Duration(milliseconds: 260),
    transitionsBuilder: (_, animation, _, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: const Cubic(0.22, 1, 0.36, 1),
        reverseCurve: Curves.easeInCubic,
      );
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.95, end: 1.0).animate(curved),
          child: child,
        ),
      );
    },
    child: child,
  );
}

Page<void> _adaptivePage(
  BuildContext context,
  GoRouterState state,
  Widget child,
) {
  // Vuốt ngang giữa màn để quay lại (duyệt 05/12/2026): iOS theo ngón tay,
  // Android kéo qua ngưỡng — xem [SwipeBack].
  if (isApple(context)) {
    return OmniCupertinoPage<void>(key: state.pageKey, child: child);
  }
  return MaterialPage<void>(
    key: state.pageKey,
    child: SwipeBack(child: child),
  );
}

/// [tabRoot]: gốc của một branch nằm TRONG shell, nên bỏ qua
/// `rootNavigator` (Sổ chi phí, Thông báo… khai báo mở toàn màn khi còn là
/// mục phụ; go_router không cho gốc branch đặt navigator cha khác).
///
/// [rename]: đổi tên route (cả cây con) — cây con của bản sao tab.
GoRoute _toGoRoute(
  ModuleRoute route,
  GlobalKey<NavigatorState> rootKey, {
  bool tabRoot = false,
  String Function(String name)? rename,
}) {
  final name = rename == null ? route.name : rename(route.name);
  if (route.redirectTo case final to?) {
    return GoRoute(path: route.path, name: name, redirect: (_, _) => to);
  }
  return GoRoute(
    path: route.path,
    name: name,
    parentNavigatorKey: route.rootNavigator && !tabRoot ? rootKey : null,
    pageBuilder: (context, state) => _adaptivePage(
      context,
      state,
      AccessBoundary(
        requirement: route.access,
        child: route.builder(context, state),
      ),
    ),
    routes: [
      for (final child in route.children)
        _toGoRoute(child, rootKey, rename: rename),
    ],
  );
}

/// Nơi người dùng ĐỊNH tới, giữ lại trong lúc phiên còn đang khôi phục.
///
/// Không có nó thì mọi liên kết sâu đều mất: app khởi động ở trạng thái
/// `restoring`, redirect đẩy về splash và VỨT đích đến, rồi khi khôi phục xong
/// thì đưa về tab mặc định. Mở một công việc từ thông báo đẩy, tải lại trang
/// khi đang xem chi tiết, hay dán một đường dẫn — cả ba đều rơi về màn chủ.
///
/// Một ô nhớ THUẦN, không phải provider. Bản đầu dùng `StateProvider` và ghi
/// vào nó ngay trong `redirect`; Riverpod cấm sửa state giữa lúc build nên nó
/// ném "At least listener of the StateNotifier … threw an exception", và màn
/// hình đứng mãi ở khung xương. Redirect không cần thứ gì phản ứng — nó chỉ
/// cần một chỗ đặt tạm giữa hai lần gọi.
class _PendingDestination {
  /// URL đầy đủ chứ không chỉ đường dẫn khớp: bộ lọc và tham số truy vấn cũng
  /// là một phần của "chỗ tôi định tới".
  String? value;
}

/// Auth-state routing only. Permission routing is the [AccessBoundary]'s job —
/// splitting them keeps this function from growing into a second permission
/// system that has to be kept in sync with the first.
String? _redirect(Ref ref, GoRouterState state, _PendingDestination pending) {
  final session = ref.read(sessionProvider);
  final location = state.matchedLocation;

  final isSplash = location == ShellRoutes.splashPath;
  final isLogin = location == AuthModule.loginPath;
  final isWorkspace = location == AuthModule.workspacePath;
  // Các màn này là TRẠM DỪNG của chính luồng đăng nhập. Nhớ chúng làm đích đến
  // sẽ tạo ra một vòng: đăng nhập xong lại quay về màn đăng nhập.
  // Đăng ký và quên mật khẩu là trạm của người CHƯA có tài khoản: mở được khi
  // chưa đăng nhập, và cũng không được nhớ làm đích đến.
  final isOnboarding =
      location == AuthModule.registerPath || location == AuthModule.forgotPath;
  final isForcedPassword = location == ForcedPasswordPage.path;
  final isWayStation =
      isSplash || isLogin || isWorkspace || isOnboarding || isForcedPassword;

  if (!isWayStation &&
      (session.status != SessionStatus.authenticated ||
          session.mustChangePassword)) {
    pending.value = state.uri.toString();
  }

  // Mật khẩu tạm (quản trị tổng cấp): mọi đường về màn đổi mật khẩu; đổi xong
  // (cờ tắt) thì màn đó là trạm dừng → về đích đã nhớ.
  if (session.status == SessionStatus.authenticated &&
      session.mustChangePassword) {
    return isForcedPassword ? null : ForcedPasswordPage.path;
  }

  return switch (session.status) {
    SessionStatus.restoring => isSplash ? null : ShellRoutes.splashPath,
    SessionStatus.unauthenticated || SessionStatus.expired =>
      (isLogin || isOnboarding) ? null : AuthModule.loginPath,
    SessionStatus.tenantPending =>
      isWorkspace ? null : AuthModule.workspacePath,
    SessionStatus.authenticated =>
      isWayStation ? _afterSignIn(ref, pending) : null,
  };
}

/// Chỗ đưa người dùng tới sau khi phiên sẵn sàng.
///
/// Đích đã ghi nhớ nếu có, và ghi nhớ đó dùng ĐÚNG MỘT LẦN — không xoá thì lần
/// đăng nhập sau lại nhảy tới một công việc từ phiên trước, giữa lúc người
/// dùng không hề bấm gì liên quan.
String _afterSignIn(Ref ref, _PendingDestination pending) {
  final destination = pending.value;
  if (destination == null) return landingPath(ref);

  pending.value = null;

  return destination;
}

/// Landing screen after sign-in (mở app, chọn công ty, đổi công ty).
///
/// Công ty bật khung ứng dụng: màn Chọn ứng dụng ở chế độ `resume` — màn đó
/// vào thẳng ứng dụng dùng lần trước (27/11/2026), tự vào khi chỉ có một ô, và
/// tự trả về [legacyLandingPath] nếu bản khai báo nói tắt. Liên kết sâu không
/// qua đây (`_afterSignIn` dùng đích đã nhớ).
@visibleForTesting
String landingPath(Ref ref) {
  if (sessionWantsAppShell(ref.read(sessionProvider))) {
    return '${ShellRoutes.appsPath}?resume=1';
  }
  return legacyLandingPath(ref.read);
}

/// Landing khi không có khung ứng dụng: the first TAB (user's pick, see
/// tab_order.dart) this user can actually see. A rep with only inbox rights
/// lands in the inbox. With no tab at all, the first permitted primary entry
/// (e.g. opportunities) is used; only a user with nothing to show lands on
/// "More".
String legacyLandingPath(T Function<T>(ProviderListenable<T>) read) {
  final tabs = read(tabEntriesProvider);
  final candidates = tabs.isNotEmpty
      ? tabs
      : read(primaryNavEntriesProvider).take(1).toList();
  if (candidates.isEmpty) return ShellRoutes.morePath;

  final routes = read(moduleRoutesProvider);
  for (final entry in candidates) {
    for (final route in routes) {
      if (route.name == entry.routeName) return route.path;
    }
  }
  return ShellRoutes.morePath;
}
