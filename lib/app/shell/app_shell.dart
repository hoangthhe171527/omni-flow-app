import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/module/module_registry.dart';
import '../../security/session/session_controller.dart';
import '../apps/app_shell_layout.dart';
import '../apps/app_title_leading.dart';
import '../apps/recent_screens.dart';
import '../router/shell_routes.dart';
import '../router/swipe_back.dart';
import '../../core/nav/search_mode.dart';
import '../../core/nav/shell_bar_inset.dart';
import '../../core/nav/shell_tab_routes.dart';
import '../../core/module/nav_destination.dart';
import '../../design/components/components.dart';
import '../../design/platform/omni_motion_scope.dart';
import '../../design/tokens/tokens.dart';
import 'app_switcher.dart';
import 'tab_icons.dart';

/// The tab shell.
///
/// It knows three things: which destinations the registry says are visible, how
/// many fit, and how to switch branches. It contains no role checks, no module
/// names and no per-tab special cases — the previous app's shell branched on a
/// role enum and hard-coded tab indexes (`safeIndex == 4`), which is why adding
/// a screen there meant editing the shell.
class AppShell extends ConsumerWidget {
  const AppShell({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  /// Tabs beyond this many are reached through "Thêm" — five targets is the
  /// most a thumb can hit reliably.
  static const int maxTabs = 4;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Branch dựng từ danh sách KHÔNG lọc quyền, y như router — hai bên phải
    // đánh chỉ số giống hệt nhau, lệch một là bấm tab này ra màn kia.
    final branchEntries = ref.watch(branchNavEntriesProvider);
    final moreBranchIndex = branchEntries.length;
    final searching = ref.watch(searchModeProvider);
    final currentBranch = navigationShell.currentIndex;

    // Khung ứng dụng (cờ `app_shell`): thanh dưới là mục của ứng dụng đang mở.
    // Ít mục (≤ [compactMenuMaxItems]) thì menu gọn: 4 tab + "Tất cả" như khi
    // không có khung, chỉ khác là mục lấy từ bản khai báo (duyệt 23/12/2026).
    final fullLayout = ref.watch(appShellLayoutProvider);
    final compact = fullLayout != null && fullLayout.compact;
    final layout = compact ? null : fullLayout;
    final clones = ref.watch(appTabCloneRoutesProvider);
    int branchOf(String routeName) {
      final i = branchEntries.indexWhere((e) => e.routeName == routeName);
      if (i >= 0) return i;
      final c = clones.indexOf(routeName);
      return c < 0 ? -1 : moreBranchIndex + 1 + c;
    }

    final branchRoute = currentBranch < moreBranchIndex
        ? branchEntries[currentBranch].routeName
        : currentBranch > moreBranchIndex
        ? clones[currentBranch - moreBranchIndex - 1]
        : null;
    final app = layout?.resolve(
      currentKey: ref.watch(currentAppKeyProvider),
      routeName: branchRoute,
    );
    // Màn thẻ (Bản Chính đợt 6D) quy về mục chủ: thanh dưới, ngăn chức năng,
    // "Gần đây" tô / ghi mục menu của nó.
    final currentRoute = app?.hostRouteOf(branchRoute) ?? branchRoute;

    void goBranch(int branch) {
      if (branch < 0) return;
      navigationShell.goBranch(
        branch,
        // Tapping the active tab pops that tab back to its root — the
        // behaviour every messaging app has trained users to expect.
        initialLocation: branch == navigationShell.currentIndex,
      );
    }

    final List<ModuleNavEntry> tabs;
    final _MoreSlot? more;
    final int selectedIndex;
    final ValueChanged<int> select;
    if (layout != null && app != null) {
      tabs = [for (final item in app.tabs) item.entry];
      more = app.hasMore
          ? _MoreSlot.app.withBadges([
              for (final item in [...app.more, ...app.reports])
                if (item.entry.badge case final badge?
                    when item.entry.badgeTone == NavBadgeTone.alert)
                  badge,
            ])
          : null;
      final selected = tabs.indexWhere((t) => t.routeName == currentRoute);
      selectedIndex = selected >= 0
          ? selected
          : (more != null ? tabs.length : 0);
      select = (index) {
        HapticFeedback.selectionClick();
        if (index < tabs.length) {
          goBranch(branchOf(tabs[index].routeName));
          return;
        }
        _showAppMore(
          context,
          app: app,
          currentRoute: currentRoute,
          onPick: (item) => goBranch(branchOf(item.entry.routeName)),
        );
      };
    } else {
      tabs = ref.watch(shellTabEntriesProvider).take(maxTabs).toList();
      more = _MoreSlot.directory.withBadges([
        if (compact)
          for (final item in fullLayout.allItems)
            if (item.entry.badge case final badge?
                when item.entry.badgeTone == NavBadgeTone.alert &&
                    !tabs.contains(item.entry))
              badge,
      ]);
      // Branch index the shell is currently showing, expressed in tab terms.
      final selected = currentBranch == moreBranchIndex
          ? tabs.length
          : tabs.indexWhere((tab) => branchOf(tab.routeName) == currentBranch);
      selectedIndex = selected < 0 ? tabs.length : selected;
      select = (index) {
        HapticFeedback.selectionClick();
        goBranch(
          index >= tabs.length
              ? moreBranchIndex
              : branchOf(tabs[index].routeName),
        );
      };
    }
    final appMode = layout != null && app != null;
    final multiApp = appMode && layout.entries.length > 1;
    // Thanh tab dưới (cờ `app_tab_bar`, duyệt 04/12/2026): mặc định TẮT —
    // chỉ dùng ngăn menu ☰. Khoá thiếu (API cũ) cũng là tắt. Chỉ áp trong
    // khung ứng dụng: không có khung thì không có ngăn, thanh tab giữ nguyên.
    final tabBarOn = ref.watch(
      sessionProvider.select((s) => s.features[tabBarFeature] == true),
    );
    final hideTabs = appMode && !tabBarOn;

    // Chuyển nhanh (duyệt 01/12/2026): ngăn chức năng + sheet Chọn ứng dụng.
    final actions = AppSwitchActions(
      openItem: (target, item) {
        if (item.webUrl case final url?) {
          unawaited(_openWeb(context, Uri.parse(url)));
          return;
        }
        ref.read(currentAppKeyProvider.notifier).state = target.key;
        unawaited(ref.read(lastAppStoreProvider).write(target.key));
        goBranch(branchOf(item.entry.routeName));
      },
      openAllApps: () => context.go(ShellRoutes.appsPath),
    );
    void openDrawer() {
      if (!appMode) return;
      unawaited(
        showAppDrawer(
          context,
          currentApp: app.key,
          currentRoute: currentRoute,
          actions: actions,
          shortcuts: hideTabs,
        ),
      );
    }

    void openPicker() {
      if (!multiApp) return;
      HapticFeedback.lightImpact();
      unawaited(
        showAppPicker(
          context,
          currentApp: app.key,
          currentRoute: currentRoute,
          actions: actions,
        ),
      );
    }

    // "Gần đây": ghi màn của ứng dụng đang xem (lưu tại máy).
    if (appMode && currentRoute != null && app.contains(currentRoute)) {
      final appKey = app.key;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted) return;
        unawaited(
          ref.read(recentScreensProvider.notifier).record(appKey, currentRoute),
        );
      });
    }

    // Vuốt phải Ở GIỮA màn mở ngăn (duyệt 05/12/2026), cả iOS lẫn Android
    // (mép màn Android vẫn là cử chỉ Quay lại của hệ thống). CHỈ ở màn gốc
    // tab: màn đẩy vào dùng vuốt để quay lại ([SwipeBack]).
    final swipeOpen = appMode && _atTabRoot(context);

    // Đầu thanh trên của màn gốc: nút ứng dụng (ô màu + tên + ⌄) mở ngăn chức
    // năng. Chỉ một ô thì vẫn mở ngăn (danh sách chức năng), không có lưới.
    final Widget body = !appMode
        ? (compact
              ? _shellRoutes(
                  apps: fullLayout.entries,
                  onOpen: (routeName) => goBranch(branchOf(routeName)),
                  child: navigationShell,
                )
              : navigationShell)
        : _shellRoutes(
            apps: [app],
            onOpen: (routeName) => goBranch(branchOf(routeName)),
            child: OmniTopBarLeading(
              builder: (context, title) => AppTitleLeading(
                appKey: app.key,
                appName: multiApp
                    ? app.name
                    : (ref.read(sessionProvider).tenant?.name ?? app.name),
                title: title,
                onOpen: openDrawer,
                // Thanh tab ẩn: chấm "cần xử lý" của ngăn nằm trên ô màu.
                alerts: hideTabs
                    ? [
                        for (final item in [
                          ...app.all,
                          ...?layout.byKey(homeAppKey)?.all,
                        ])
                          ?item.entry.badge,
                      ]
                    : const [],
              ),
              // Bọc LÀM TỔ TIÊN, không phủ lớp lên trên: kéo ngang của widget
              // con (chip cuộn, PageView, dòng vuốt) thắng trước, chỉ vuốt vào
              // khoảng trống mới mở ngăn. Luôn dựng (chỉ bật / tắt) để đổi màn
              // gốc ↔ màn đẩy vào không dựng lại các branch.
              child: _SwipeOpener(
                enabled: swipeOpen,
                onOpen: openDrawer,
                child: navigationShell,
              ),
            ),
          );

    return LayoutBuilder(
      builder: (context, constraints) {
        final useRail = constraints.maxWidth >= 600;
        if (useRail) {
          return Scaffold(
            body: Row(
              children: [
                _ShellNavigationRail(
                  tabs: tabs,
                  more: more,
                  selectedIndex: selectedIndex,
                  onSelected: select,
                ),
                VerticalDivider(
                  width: 1,
                  thickness: 1,
                  color: Theme.of(context).colorScheme.outline,
                ),
                Expanded(child: body),
              ],
            ),
          );
        }

        final drawerOpen = appMode && ref.watch(appDrawerOpenProvider);
        final motionOn = OmniMotion.enabled(context);
        final scale = (drawerOpen && motionOn) ? 0.945 : 1.0;
        final radius = (drawerOpen && motionOn) ? 24.0 : 0.0;
        Widget depthWrap(Widget child) => ColoredBox(
          color: Theme.of(context).colorScheme.surfaceContainerLowest,
          child: AnimatedScale(
            scale: scale,
            duration: OmniMotion.of(context).slow,
            curve: OmniCurves.sheet,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(radius),
              child: child,
            ),
          ),
        );

        // Thanh tab ẩn: không phủ gì lên đáy — nút + và khay đáy tự hạ xuống
        // sát vùng an toàn (`ShellBarInset.of` = 0).
        if (hideTabs) return depthWrap(Scaffold(body: body));

        final bottomSafe = MediaQuery.viewPaddingOf(context).bottom;
        return ShellBarInset(
          height:
              ShellBarInset.pillHeight + (bottomSafe > 12 ? bottomSafe : 12),
          child: depthWrap(
            Scaffold(
              // Body vẽ dưới thanh kính mờ; màn danh sách tự chừa chỗ ở đáy.
              extendBody: true,
              body: body,
              // Đang tìm (ô tìm của thanh trên có focus): thanh tab trượt xuống
              // ẩn, chỉ còn ô tìm và kết quả — như Thư viện ứng dụng iOS.
              bottomNavigationBar: IgnorePointer(
                ignoring: searching,
                // Chỉ trượt, không mờ dần: AnimatedOpacity bọc viên kính làm
                // mờ = thêm một lớp vẽ (saveLayer) chứa BackdropFilter suốt lúc
                // ẩn/hiện; thanh trượt hẳn khỏi màn nên mờ dần là thừa.
                // RepaintBoundary: thấu kính trượt khi đổi tab chỉ vẽ lại thanh.
                child: AnimatedSlide(
                  offset: searching ? const Offset(0, 1.4) : Offset.zero,
                  duration: OmniMotion.of(context).base,
                  curve: OmniCurves.standard,
                  child: RepaintBoundary(
                    child: _ShellNavBar(
                      tabs: tabs,
                      more: more,
                      selectedIndex: selectedIndex,
                      onSelected: select,
                      // Nhấn giữ ô cuối ("Thêm" / "Tất cả") → Chọn ứng dụng.
                      // "Sửa menu" là nút trong màn "Tất cả".
                      onLongPressLast: multiApp ? openPicker : null,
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
}

/// Lối vào mà khung đang mở sẵn ([apps]: ứng dụng đang mở, hoặc cả menu gọn):
/// màn của module hỏi qua đây để không lặp lối vào trên header, và để vẽ thẻ.
Widget _shellRoutes({
  required List<ShellApp> apps,
  required void Function(String routeName) onOpen,
  required Widget child,
}) {
  final groups = [for (final app in apps) ...app.tabGroups];
  return ShellTabRoutes(
    routes: {
      for (final item in [
        for (final app in apps) ...app.all,
        ...groups.expand((g) => g),
      ])
        item.entry.routeName,
    },
    pageTabs: {
      for (final group in groups)
        for (final item in group)
          item.entry.routeName: [
            for (final t in group)
              ShellPageTab(
                t.entry.routeName,
                appItemSpecs[t.key]?.tabLabel ?? t.entry.label,
              ),
          ],
    },
    openTab: onOpen,
    child: child,
  );
}

/// Màn đang xem là gốc của một tab (không có màn đẩy vào phía trên): lá của
/// cấu hình router chỉ có một route.
bool _atTabRoot(BuildContext context) {
  final router = GoRouter.maybeOf(context);
  if (router == null) return false;
  var leaves = 0;
  void walk(List<RouteMatchBase> matches) {
    for (final m in matches) {
      if (m is ShellRouteMatch) {
        walk(m.matches);
      } else {
        leaves++;
      }
    }
  }

  walk(router.routerDelegate.currentConfiguration.matches);
  return leaves == 1;
}

/// Vuốt phải ở màn gốc tab: kéo quá [_threshold] — hoặc hất nhanh — là mở
/// ngăn chức năng. Chạm thường và kéo dọc đi xuyên xuống màn.
class _SwipeOpener extends StatefulWidget {
  const _SwipeOpener({
    required this.enabled,
    required this.onOpen,
    required this.child,
  });

  final bool enabled;
  final VoidCallback onOpen;
  final Widget child;

  static const double _threshold = 56;
  static const double _fling = 500;

  @override
  State<_SwipeOpener> createState() => _SwipeOpenerState();
}

class _SwipeOpenerState extends State<_SwipeOpener> {
  double _dx = 0;
  bool _fired = false;

  void _fire() {
    if (_fired) return;
    _fired = true;
    HapticFeedback.selectionClick();
    widget.onOpen();
  }

  @override
  Widget build(BuildContext context) => SwipeEdgeExit(
    enabled: widget.enabled,
    onExit: widget.onOpen,
    child: _gesture(context),
  );

  Widget _gesture(BuildContext context) => GestureDetector(
    key: const ValueKey('app-drawer-swipe'),
    behavior: HitTestBehavior.translucent,
    excludeFromSemantics: true,
    onHorizontalDragStart: !widget.enabled
        ? null
        : (_) {
            _dx = 0;
            _fired = false;
          },
    onHorizontalDragUpdate: !widget.enabled
        ? null
        : (d) {
            _dx += d.delta.dx;
            if (_dx > _SwipeOpener._threshold) _fire();
          },
    onHorizontalDragEnd: !widget.enabled
        ? null
        : (d) {
            if ((d.primaryVelocity ?? 0) > _SwipeOpener._fling) _fire();
          },
    child: widget.child,
  );
}

/// Khoá cờ công ty bật thanh tab dưới (API `app_tab_bar`, mặc định tắt).
const tabBarFeature = 'app_tab_bar';

/// Huy hiệu số trên một mục điều hướng, đúng giọng của mục đó.
///
/// Chung cho thanh dưới và thanh bên để hai nơi không bao giờ tô cùng một số
/// bằng hai màu khác nhau.
class _NavBadge extends StatelessWidget {
  const _NavBadge({
    required this.count,
    required this.tone,
    required this.display,
  });

  final int count;
  final NavBadgeTone tone;
  final NavBadgeDisplay display;

  /// Mọi huy hiệu trên thanh tab là CHẤM ĐỎ, không ghi số (duyệt 26/11/2026).
  /// Số vẫn có trong nhãn trình đọc màn hình của mục.
  @override
  Widget build(BuildContext context) =>
      const OmniUnreadDot(excludeSemantics: true);
}

class _ShellNavigationRail extends ConsumerWidget {
  const _ShellNavigationRail({
    required this.tabs,
    required this.more,
    required this.selectedIndex,
    required this.onSelected,
  });

  final List<ModuleNavEntry> tabs;

  /// Ô cuối ("Tất cả" / "Thêm"); null = không có ô cuối.
  final _MoreSlot? more;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;

    Widget iconFor(ModuleNavEntry destination, {required bool selected}) {
      final badgeProvider = destination.badge;
      final count = badgeProvider == null ? 0 : ref.watch(badgeProvider);
      final label = count <= 0
          ? destination.label
          : destination.badgeDisplay == NavBadgeDisplay.dot
          ? '${destination.label}, có tin chưa đọc'
          : '${destination.label}, $count';
      return Semantics(
        label: label,
        excludeSemantics: true,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Icon(
              selected ? tabIconOf(destination) : tabIconLineOf(destination),
            ),
            if (count > 0)
              Positioned(
                right: -12,
                top: -9,
                child: _NavBadge(
                  count: count,
                  tone: destination.badgeTone,
                  display: destination.badgeDisplay,
                ),
              ),
          ],
        ),
      );
    }

    return NavigationRail(
      selectedIndex: selectedIndex,
      onDestinationSelected: onSelected,
      labelType: NavigationRailLabelType.all,
      groupAlignment: -0.75,
      backgroundColor: scheme.surface,
      // Hướng "iOS chuẩn" (26/11/2026), như thanh dưới: không ô nền; mục đang
      // chọn icon đặc + chữ mực navy, mục chưa chọn icon nét + chữ xám.
      useIndicator: false,
      selectedIconTheme: IconThemeData(
        color: scheme.onSurface,
        size: OmniIconSize.xl,
      ),
      unselectedIconTheme: IconThemeData(
        color: _tabInactiveIcon(context),
        size: OmniIconSize.xl,
      ),
      selectedLabelTextStyle: OmniType.micro.copyWith(
        color: scheme.onSurface,
        fontWeight: FontWeight.w600,
      ),
      unselectedLabelTextStyle: OmniType.micro.copyWith(
        color: _tabInactiveLabel(context),
        fontWeight: FontWeight.w500,
      ),
      // Logo chỉ ở đăng nhập và màn khởi động (spec iOS Q4) → rail không còn
      // logo ở đầu, chỉ chừa khoảng trống trên.
      leading: const SizedBox(height: OmniSpacing.lg),
      destinations: [
        for (final destination in tabs)
          NavigationRailDestination(
            icon: iconFor(destination, selected: false),
            selectedIcon: iconFor(destination, selected: true),
            label: Text(destination.label),
          ),
        if (more case final more?)
          NavigationRailDestination(
            icon: Icon(more.lineIcon),
            selectedIcon: Icon(more.icon),
            label: Text(more.label),
          ),
      ],
    );
  }
}

/// Thanh tab: viên kính nổi (một trong số ít chỗ còn giữ kính, spec phong
/// cách iOS 25/11/2026 §3.3). Hướng "iOS chuẩn" (duyệt 26/11/2026): icon +
/// nhãn ngắn; mục chưa chọn icon NÉT xám, mục đang chọn icon ĐẶC màu chính —
/// không viên nền (viên chọn màu nhạt từng làm thanh nặng và sát chữ).
class _ShellNavBar extends StatelessWidget {
  const _ShellNavBar({
    required this.tabs,
    required this.more,
    required this.selectedIndex,
    required this.onSelected,
    this.onLongPressLast,
  });

  /// Nhấn giữ ô CUỐI của thanh (ô "Thêm" / "Tất cả", hoặc tab cuối khi
  /// không có ô đó); `null` = không có.
  final VoidCallback? onLongPressLast;

  final List<ModuleNavEntry> tabs;

  /// Ô cuối ("Tất cả" / "Thêm"); null = không có ô cuối.
  final _MoreSlot? more;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    // Viên kính nổi cách mép 16 (`liquid-glass-uiux.html`): nội dung cuộn
    // chạy bên dưới (Scaffold.extendBody). Đáy: vùng an toàn, tối thiểu 12.
    final bottom = MediaQuery.viewPaddingOf(context).bottom;

    // Dải mờ dần sau viên kính, lan 12 lên trên: nội dung chạy tới đáy nhoè
    // và nhạt dần (kể cả ở khe hai bên viên kính) như iOS.
    return Stack(
      clipBehavior: Clip.none,
      children: [
        const Positioned(
          left: 0,
          right: 0,
          top: -12,
          bottom: 0,
          child: OmniScrollEdge(atTop: false),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(16, 0, 16, bottom > 12 ? bottom : 12),
          child: OmniGlass(
            radius: ShellBarInset.pillHeight / 2,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: SizedBox(
              height: ShellBarInset.pillHeight,
              child: Row(
                children: [
                  for (var i = 0; i < tabs.length; i++)
                    Expanded(
                      child: _ShellNavItem(
                        destination: tabs[i],
                        selected: selectedIndex == i,
                        onTap: () => onSelected(i),
                        onLongPress: more == null && i == tabs.length - 1
                            ? onLongPressLast
                            : null,
                      ),
                    ),
                  if (more case final more?)
                    Expanded(
                      child: _ShellNavItem.more(
                        slot: more,
                        selected: selectedIndex == tabs.length,
                        onTap: () => onSelected(tabs.length),
                        onLongPress: onLongPressLast,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ShellNavItem extends ConsumerWidget {
  const _ShellNavItem({
    required this.destination,
    required this.selected,
    required this.onTap,
    this.onLongPress,
  }) : label = null,
       icon = null,
       lineIcon = null,
       moreBadges = const [];

  _ShellNavItem.more({
    required _MoreSlot slot,
    required this.selected,
    required this.onTap,
    this.onLongPress,
  }) : destination = null,
       label = slot.label,
       icon = slot.icon,
       lineIcon = slot.lineIcon,
       moreBadges = slot.badges;

  final ModuleNavEntry? destination;
  final String? label;
  final IconData? icon;
  final IconData? lineIcon;

  /// Ô "Thêm": huy hiệu "cần xử lý" của mục bên trong → một chấm đỏ.
  final List<ProviderListenable<int>> moreBadges;
  final bool selected;
  final VoidCallback onTap;

  /// Ô cuối: nhấn giữ mở sheet "Chọn ứng dụng".
  final VoidCallback? onLongPress;

  static const double _iconBoxHeight = 30;
  static const double _labelGap = 4;
  static const double _labelHeight = 14;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    // iOS: mục đang chọn icon ĐẶC + nhãn màu MỰC NAVY (người dùng chọn
    // 26/11/2026 thay xanh: xanh để dành cho hành động); mục chưa chọn icon
    // NÉT xám, nhãn xám đậm hơn icon một bậc để chữ 11 vẫn đọc được. Đổi ngay,
    // không chuyển màu dần — như thanh tab iOS. Tối: mực sáng (onSurface).
    final iconColor = selected ? scheme.onSurface : _tabInactiveIcon(context);
    final labelColor = selected ? scheme.onSurface : _tabInactiveLabel(context);
    final destination = this.destination;
    final glyph = destination == null
        ? (selected ? icon! : lineIcon!)
        : (selected ? tabIconOf(destination) : tabIconLineOf(destination));
    final badgeProvider = destination?.badge;
    final count = badgeProvider != null
        ? ref.watch(badgeProvider)
        : moreBadges.fold<int>(0, (sum, b) => sum + ref.watch(b));
    final text = destination == null ? label! : tabLabelOf(destination);
    // Đọc màn hình đọc tên đầy đủ ("Nhà cung cấp"), không phải nhãn ngắn.
    final fullName = destination?.label ?? text;

    final semanticsLabel = count <= 0
        ? fullName
        : destination == null
        ? '$fullName, có mục cần xử lý'
        : destination.badgeDisplay == NavBadgeDisplay.dot
        ? '$fullName, có tin chưa đọc'
        : '$fullName, $count';

    return Semantics(
      selected: selected,
      button: true,
      label: semanticsLabel,
      excludeSemantics: true,
      onLongPressHint: onLongPress == null ? null : 'Chọn ứng dụng',
      onLongPress: onLongPress,
      // Không gợn, không tô khi rê chuột: iOS không có, và lớp tô hover của
      // Material trên web làm một mục trông "đậm" hơn các mục khác.
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        onLongPress: onLongPress,
        // Icon + nhãn ngắn (≤ 9 ký tự, `tabLabels`) — không thu nhỏ, không "…".
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SizedBox(
              width: 44,
              height: _iconBoxHeight,
              child: Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.center,
                children: [
                  Icon(glyph, size: 26, color: iconColor),
                  if (count > 0)
                    Positioned(
                      right: -2,
                      top: -3,
                      child: _NavBadge(
                        count: count,
                        tone: destination?.badgeTone ?? NavBadgeTone.alert,
                        display:
                            destination?.badgeDisplay ?? NavBadgeDisplay.dot,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: _labelGap),
            SizedBox(
              height: _labelHeight,
              child: Text(
                text,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.visible,
                textScaler: TextScaler.noScaling,
                style: OmniType.tabLabel.copyWith(
                  color: labelColor,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  height: 1.2,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Color _tabInactiveIcon(BuildContext context) => OmniColors.byBrightness(
  context,
  OmniColors.tabInactiveIcon,
  OmniColors.darkTabInactiveIcon,
);

Color _tabInactiveLabel(BuildContext context) => OmniColors.byBrightness(
  context,
  OmniColors.tabInactiveLabel,
  OmniColors.darkTabInactiveLabel,
);

/// Ô cuối của thanh dưới: "Tất cả" (danh bạ, khi không có khung ứng dụng)
/// hoặc "Thêm" (sheet mục còn lại của ứng dụng đang mở).
class _MoreSlot {
  const _MoreSlot(
    this.label,
    this.icon,
    this.lineIcon, [
    this.badges = const [],
  ]);

  /// Ô "Thêm" mang chấm đỏ khi một mục bên trong cần xử lý (huy hiệu tông
  /// `alert`, vd phiếu điều chỉnh chờ duyệt — artifact `artifact-app-3ab`).
  _MoreSlot withBadges(List<ProviderListenable<int>> badges) =>
      _MoreSlot(label, icon, lineIcon, badges);

  /// Huy hiệu "cần xử lý" của các mục nằm trong "Thêm".
  final List<ProviderListenable<int>> badges;

  static const directory = _MoreSlot('Tất cả', tabIconAll, tabIconAllLine);

  static const app = _MoreSlot('Thêm', tabIconMore, tabIconMoreLine);

  final String label;

  /// Đặc khi đang chọn, nét khi chưa chọn.
  final IconData icon;
  final IconData lineIcon;
}

/// "Thêm" của một ứng dụng: mục chính ngoài 4 mục trên thanh dưới, rồi báo
/// cáo dưới nhãn nhỏ — một sheet nhóm lồng, chạm một lần là tới màn.
Future<void> _showAppMore(
  BuildContext context, {
  required ShellApp app,
  required String? currentRoute,
  required ValueChanged<ShellItem> onPick,
}) async {
  Widget row(BuildContext sheet, ShellItem item) => _AppMoreRow(
    item: item,
    selected: item.entry.routeName == currentRoute,
    onTap: () => Navigator.of(sheet).pop(item),
  );

  final picked = await showOmniSheet<ShellItem>(
    context: context,
    builder: (sheet) => OmniSheetBody(
      semanticsLabel: app.name,
      header: OmniSheetHeader(title: app.name),
      children: [
        if (app.more.isNotEmpty)
          OmniGroupSection(
            children: [for (final item in app.more) row(sheet, item)],
          ),
        if (app.reports.isNotEmpty)
          OmniGroupSection(
            title: 'Báo cáo',
            children: [for (final item in app.reports) row(sheet, item)],
          ),
      ],
    ),
  );
  if (picked == null) return;
  if (picked.webUrl case final url?) {
    if (!context.mounted) return;
    await _openWeb(context, Uri.parse(url));
    return;
  }
  onPick(picked);
}

/// Mở màn chỉ có trên web (mục "mở trên web" trong "Thêm"); không mở được thì báo.
Future<void> _openWeb(BuildContext context, Uri url) async {
  final messenger = ScaffoldMessenger.of(context);
  var opened = false;
  try {
    opened = await launchUrl(url, mode: LaunchMode.externalApplication);
  } on Object {
    opened = false;
  }
  if (opened) return;
  showOmniToast(
    null,
    'Không mở được trình duyệt. Vui lòng thử lại.',
    messenger: messenger,
  );
}

class _AppMoreRow extends ConsumerWidget {
  const _AppMoreRow({
    required this.item,
    required this.selected,
    required this.onTap,
  });

  final ShellItem item;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entry = item.entry;
    if (item.isWeb) {
      return OmniGroupRow(
        key: ValueKey('app-more-${item.key}'),
        title: entry.label,
        subtitle: 'Mở trên web',
        icon: entry.icon,
        semanticsLabel: '${entry.label}, mở trên web',
        trailing: Icon(
          LucideIcons.externalLink,
          size: 18,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
        chevron: false,
        onTap: onTap,
      );
    }
    final badge = entry.badge;
    final count = badge == null ? 0 : ref.watch(badge);
    return OmniGroupRow(
      key: ValueKey('app-more-${item.key}'),
      title: entry.label,
      icon: entry.icon,
      selected: selected,
      trailing: count > 0 && !selected
          ? _NavBadge(
              count: count,
              tone: entry.badgeTone,
              display: entry.badgeDisplay,
            )
          : null,
      onTap: onTap,
    );
  }
}
