import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/utils/text_search.dart';
import '../../design/components/components.dart';
import '../../design/platform/omni_motion_scope.dart';
import '../../design/tokens/tokens.dart';
import '../apps/app_rail.dart';
import '../apps/app_shell_layout.dart';
import '../apps/app_visuals.dart';
import '../apps/recent_screens.dart';

/// Trạng thái ngăn nổi đang mở — `AppShell` nghe để thu nhỏ nhẹ màn nền
/// kiểu iOS Depth-Scale (`scale: 0.945` + bo góc).
final appDrawerOpenProvider = StateProvider<bool>((ref) => false);

/// Việc khung ứng dụng làm khi người dùng chọn — ngăn và sheet chỉ vẽ.
class AppSwitchActions {
  const AppSwitchActions({required this.openItem, required this.openAllApps});

  /// Mở một chức năng của [app] (đổi ứng dụng nếu khác); mục web mở trình
  /// duyệt.
  final void Function(ShellApp app, ShellItem item) openItem;

  /// Màn Chọn ứng dụng đầy đủ.
  final VoidCallback openAllApps;

  /// Trang đầu của ứng dụng.
  void openApp(ShellApp app) {
    if (app.first case final item?) openItem(app, item);
  }
}

/// Navigator đang có ngăn mở — chặn mở chồng (vuốt mép + chạm cùng lúc).
NavigatorState? _drawerOn;

/// Mở ngăn chức năng **Khoang Đáy Bento (Hướng A — đã duyệt)**:
/// sheet nổi bo 28 trượt mượt từ đáy vào vùng ngón cái (không tràn tai thỏ /
/// thanh Home), lưới chức năng 2 cột (0 scroll, tự tách chip nhóm khi ứng dụng
/// có nhiều mục như Kho), thanh chọn 8 ứng dụng có tên ghim sát đáy.
/// Đóng: vuốt xuống, chạm lớp tối, ✕ hoặc nút Quay lại của hệ thống.
Future<void> showAppDrawer(
  BuildContext context, {
  required String currentApp,
  required String? currentRoute,
  required AppSwitchActions actions,
  bool shortcuts = false,
}) async {
  final navigator = Navigator.of(context, rootNavigator: true);
  if (identical(_drawerOn, navigator) && navigator.mounted) return;
  _drawerOn = navigator;
  ProviderContainer? container;
  try {
    container = ProviderScope.containerOf(context, listen: false);
    container.read(appDrawerOpenProvider.notifier).state = true;
  } on StateError {
    container = null;
  }
  try {
    await showGeneralDialog<void>(
      context: context,
      useRootNavigator: true,
      barrierDismissible: true,
      barrierLabel: 'Đóng ngăn',
      barrierColor: _scrimOf(context),
      transitionDuration: OmniMotion.of(context).slow,
      pageBuilder: (_, _, _) => AppDrawerPanel(
        currentApp: currentApp,
        currentRoute: currentRoute,
        actions: actions,
        shortcuts: shortcuts,
      ),
      transitionBuilder: (_, animation, _, child) {
        final curved = CurvedAnimation(
          parent: animation,
          // Đường cong mượt chuẩn iOS (ra nhanh, giảm tốc êm).
          curve: Curves.easeOutQuart,
          reverseCurve: Curves.easeInCubic,
        );
        return SlideTransition(
          position: Tween(
            begin: const Offset(-1, 0),
            end: Offset.zero,
          ).animate(curved),
          child: child,
        );
      },
    );
  } finally {
    container?.read(appDrawerOpenProvider.notifier).state = false;
    if (identical(_drawerOn, navigator)) _drawerOn = null;
  }
}

/// Sheet "Chọn ứng dụng" (nhấn giữ ô cuối thanh tab): lưới ứng dụng + Gần đây.
Future<void> showAppPicker(
  BuildContext context, {
  required String currentApp,
  required String? currentRoute,
  required AppSwitchActions actions,
}) {
  return showOmniSheet<void>(
    context: context,
    builder: (sheet) => Consumer(
      builder: (sheet, ref, _) {
        final layout = ref.watch(appShellLayoutProvider);
        if (layout == null) return const SizedBox.shrink();
        final recents = visibleRecents(
          layout: layout,
          recents: ref.watch(recentScreensProvider),
          currentRoute: currentRoute,
        );
        void then(VoidCallback action) {
          Navigator.of(sheet).pop();
          action();
        }

        return OmniSheetBody(
          semanticsLabel: 'Chọn ứng dụng',
          header: const OmniSheetHeader(title: 'Chọn ứng dụng'),
          children: [
            _AppGrid(
              apps: layout.entries,
              current: currentApp,
              columns: 4,
              onPick: (app) => then(() => actions.openApp(app)),
            ),
            if (recents.isNotEmpty)
              _RecentGroup(
                recents: recents,
                onPick: (app, item) => then(() => actions.openItem(app, item)),
              ),
          ],
        );
      },
    ),
  );
}

Color _scrimOf(BuildContext context) => OmniColors.byBrightness(
  context,
  OmniColors.ink.withValues(alpha: .32),
  Colors.black.withValues(alpha: .60),
);

/// Nội dung ngăn chức năng nổi **Khoang Đáy Bento (Hướng A)**.
class AppDrawerPanel extends ConsumerStatefulWidget {
  const AppDrawerPanel({
    super.key,
    required this.currentApp,
    required this.currentRoute,
    required this.actions,
    this.shortcuts = false,
  });

  final String currentApp;
  final String? currentRoute;
  final AppSwitchActions actions;

  /// Nhắn tin ghim đáy (thanh tab ẩn, duyệt 04/12/2026).
  final bool shortcuts;

  /// Route của Bàn làm việc ghim đáy ngăn.
  static const shortcutRoutes = ['chat.list'];

  /// Chiều rộng tối đa của khoang đáy (máy tính bảng căn giữa).
  static const double maxWidth = 440;

  @override
  ConsumerState<AppDrawerPanel> createState() => _AppDrawerPanelState();
}

/// Một nhóm chức năng trong lưới Bento.
typedef _Section = ({String? title, String? groupId, List<ShellItem> items});

class _AppDrawerPanelState extends ConsumerState<AppDrawerPanel> {
  /// Ứng dụng khoang đang hiển thị — đổi ngay khi chạm thanh dock đáy.
  late String _shown = widget.currentApp;

  bool _searchOpen = false;
  String _query = '';

  /// Đang vuốt trái để đóng (≤ 0).
  double _dragX = 0;

  final _activeItemKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _activeItemKey.currentContext;
      if (ctx != null && mounted) {
        Scrollable.ensureVisible(ctx, alignment: 0.5, duration: Duration.zero);
      }
    });
  }

  void _close() => Navigator.of(context).maybePop();

  void _then(VoidCallback action) {
    Navigator.of(context).pop();
    action();
  }

  void _selectApp(String key) {
    HapticFeedback.selectionClick();
    if (_shown == key && !_searchOpen) return;
    setState(() {
      _shown = key;
      _searchOpen = false;
      _query = '';
    });
  }

  @override
  Widget build(BuildContext context) {
    final layout = ref.watch(appShellLayoutProvider);
    final screen = MediaQuery.sizeOf(context);
    final padding = MediaQuery.paddingOf(context);
    final drawerWidth = math.min(screen.width - 54, 332.0);
    final topInset = math.max(padding.top + 12, 48.0);
    final bottomInset = math.max(padding.bottom + 12, 22.0);
    final app = layout == null
        ? null
        : layout.byKey(_shown) ?? layout.byKey(widget.currentApp);
    if (layout == null || app == null) return const SizedBox.shrink();

    final entries = layout.entries;
    final multi = entries.length > 1;
    final route = app.key == widget.currentApp ? widget.currentRoute : null;
    final sections = _sectionsOf(railEntriesOf(app));
    final query = _query.trim();
    final isSearching = query.isNotEmpty;
    final pinned = _pinnedItem(layout, app);
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final railBg = Theme.of(context).scaffoldBackgroundColor;
    final (appToneTop, _) = OmniFeatureTones.solid(appHueOf(app.key));

    final header = Padding(
      padding: const EdgeInsets.fromLTRB(
        OmniSpacing.md + 2,
        OmniSpacing.lg,
        OmniSpacing.md,
        OmniSpacing.sm + 2,
      ),
      child: Row(
        children: [
          if (!multi)
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: _SingleAppHeader(
                  app: app,
                  onTap: () => _then(() => widget.actions.openApp(app)),
                ),
              ),
            )
          else
            Expanded(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                layoutBuilder: (currentChild, previousChildren) => Stack(
                  alignment: Alignment.centerLeft,
                  children: [...previousChildren, ?currentChild],
                ),
                transitionBuilder: (child, anim) => FadeTransition(
                  opacity: anim,
                  child: SlideTransition(
                    position: Tween(
                      begin: const Offset(0.04, 0),
                      end: Offset.zero,
                    ).animate(anim),
                    child: child,
                  ),
                ),
                child: Text(
                  isSearching ? 'Tìm chức năng' : app.name,
                  key: ValueKey(isSearching ? '_search' : app.key),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: OmniType.title.copyWith(
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurface,
                  ),
                ),
              ),
            ),
        ],
      ),
    );

    final searchBox = Padding(
      padding: const EdgeInsets.fromLTRB(
        OmniSpacing.md,
        0,
        OmniSpacing.md,
        OmniSpacing.md,
      ),
      child: OmniSearchField(
        key: const ValueKey('app-drawer-search-box'),
        fieldKey: const ValueKey('app-drawer-search'),
        hint: 'Tìm tính năng…',
        dense: true,
        debounce: Duration.zero,
        onChanged: (v) => setState(() {
          _query = v;
          _searchOpen = v.trim().isNotEmpty;
        }),
      ),
    );

    final Widget bodyContent;
    if (isSearching) {
      final hits = _crossAppHits(layout, multi, query);
      bodyContent = Padding(
        padding: const EdgeInsets.fromLTRB(
          OmniSpacing.sm + 2,
          0,
          OmniSpacing.sm + 2,
          OmniSpacing.lg,
        ),
        child: hits.isEmpty
            ? Padding(
                padding: const EdgeInsets.symmetric(vertical: OmniSpacing.xl),
                child: Text(
                  'Không thấy chức năng',
                  key: const ValueKey('app-drawer-no-result'),
                  textAlign: TextAlign.center,
                  style: OmniType.body.copyWith(color: scheme.onSurfaceVariant),
                ),
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final hit in hits.take(12)) ...[
                    _DrawerFeatureRow(
                      key: ValueKey('app-drawer-item-${hit.item.key}'),
                      title: hit.item.entry.label,
                      icon: hit.item.entry.icon,
                      subtitle: hit.group,
                      accentColor: OmniFeatureTones.solid(
                        appHueOf(hit.app.key),
                      ).$1,
                      selected:
                          !hit.item.isWeb &&
                          hit.app.key == widget.currentApp &&
                          hit.item.entry.routeName == widget.currentRoute,
                      web: hit.item.isWeb,
                      dot: _hasDot([hit.item]),
                      onTap: () => _open(
                        hit.app,
                        hit.item,
                        hit.app.key == widget.currentApp
                            ? widget.currentRoute
                            : null,
                      ),
                    ),
                    const SizedBox(height: 2),
                  ],
                ],
              ),
      );
    } else {
      bodyContent = Padding(
        padding: const EdgeInsets.fromLTRB(
          OmniSpacing.sm + 2,
          0,
          OmniSpacing.sm + 2,
          OmniSpacing.lg,
        ),
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 240),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          layoutBuilder: (currentChild, previousChildren) => Stack(
            alignment: Alignment.topCenter,
            children: [...previousChildren, ?currentChild],
          ),
          transitionBuilder: (child, anim) => FadeTransition(
            opacity: anim,
            child: SlideTransition(
              position: Tween(
                begin: const Offset(0.035, 0),
                end: Offset.zero,
              ).animate(anim),
              child: child,
            ),
          ),
          child: Column(
            key: ValueKey('rail-panel-${app.key}'),
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < sections.length; i++) ...[
                if (i > 0) const SizedBox(height: OmniSpacing.sm + 2),
                if (sections[i].title != null)
                  Padding(
                    key: sections[i].groupId == null
                        ? null
                        : ValueKey('app-drawer-group-${sections[i].groupId}'),
                    padding: const EdgeInsets.fromLTRB(
                      OmniSpacing.sm,
                      OmniSpacing.xs,
                      OmniSpacing.sm,
                      OmniSpacing.xs,
                    ),
                    child: Text(
                      sections[i].title!.toUpperCase(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: OmniType.micro.copyWith(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.5,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                for (final item in sections[i].items) ...[
                  Builder(
                    builder: (_) {
                      final isSelected =
                          !item.isWeb && item.entry.routeName == route;
                      final row = _DrawerFeatureRow(
                        key: ValueKey('app-drawer-item-${item.key}'),
                        title: item.entry.label,
                        icon: item.entry.icon,
                        accentColor: appToneTop,
                        selected: isSelected,
                        web: item.isWeb,
                        dot: _hasDot([item]),
                        onTap: () => _open(app, item, route),
                      );
                      return isSelected
                          ? KeyedSubtree(key: _activeItemKey, child: row)
                          : row;
                    },
                  ),
                  const SizedBox(height: 2),
                ],
              ],
              if (pinned != null) ...[
                const SizedBox(height: OmniSpacing.sm),
                Divider(
                  height: 1,
                  thickness: 0.5,
                  color: scheme.outlineVariant.withValues(alpha: 0.6),
                ),
                const SizedBox(height: OmniSpacing.sm),
                _DrawerFeatureRow(
                  key: ValueKey('app-drawer-item-${pinned.$2.key}'),
                  title: pinned.$2.entry.label,
                  icon: pinned.$2.entry.icon,
                  accentColor: OmniFeatureTones.solid(
                    appHueOf(pinned.$1.key),
                  ).$1,
                  selected:
                      !pinned.$2.isWeb &&
                      pinned.$2.entry.routeName == widget.currentRoute,
                  web: pinned.$2.isWeb,
                  dot: _hasDot([pinned.$2]),
                  onTap: () => _open(pinned.$1, pinned.$2, widget.currentRoute),
                ),
              ],
            ],
          ),
        ),
      );
    }

    const drawerRadius = Radius.circular(28);
    final drawerCard = Container(
      width: drawerWidth,
      decoration: BoxDecoration(
        borderRadius: const BorderRadius.all(drawerRadius),
        border: Border.all(
          color: dark
              ? Colors.white.withValues(alpha: 0.16)
              : scheme.outlineVariant.withValues(alpha: 0.7),
          width: 0.75,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? 0.50 : 0.18),
            blurRadius: 42,
            offset: const Offset(0, 18),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: const BorderRadius.all(drawerRadius),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (multi)
              _LeftAppRail(
                entries: entries,
                activeKey: isSearching ? null : app.key,
                bgColor: railBg,
                radius: drawerRadius,
                hasAlert: (a) => _hasDot(a.all),
                onPickApp: _selectApp,
                onOpenAllApps: () => _then(widget.actions.openAllApps),
              ),
            Expanded(
              child: Material(
                color: scheme.surface,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    header,
                    searchBox,
                    Expanded(
                      child: ScrollConfiguration(
                        behavior: ScrollConfiguration.of(
                          context,
                        ).copyWith(scrollbars: false),
                        child: SingleChildScrollView(
                          key: const ValueKey('app-drawer-list'),
                          physics: const ClampingScrollPhysics(),
                          child: bodyContent,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );

    return Align(
      alignment: Alignment.centerLeft,
      child: Padding(
        padding: EdgeInsets.fromLTRB(10, topInset, 0, bottomInset),
        child: Semantics(
          scopesRoute: true,
          namesRoute: true,
          explicitChildNodes: true,
          label: 'Ngăn ứng dụng ${app.name}',
          child: GestureDetector(
            key: const ValueKey('app-drawer'),
            onHorizontalDragUpdate: (d) =>
                setState(() => _dragX = math.min(0, _dragX + d.delta.dx)),
            onHorizontalDragEnd: (d) {
              final fling = (d.primaryVelocity ?? 0) < -350;
              if (fling || _dragX < -90) {
                _close();
              } else {
                setState(() => _dragX = 0);
              }
            },
            child: Transform.translate(
              offset: Offset(_dragX, 0),
              child: drawerCard,
            ),
          ),
        ),
      ),
    );
  }

  /// Gom ô của [railEntriesOf] thành các nhóm gọn.
  List<_Section> _sectionsOf(List<RailEntry> entries) {
    final out = <_Section>[];
    for (final e in entries) {
      final title = e.heading;
      if (title == null &&
          !e.divider &&
          out.isNotEmpty &&
          out.last.title == null) {
        out.last.items.addAll(e.items);
        continue;
      }
      out.add((
        title: title,
        groupId: e.isGroup ? e.key.substring('group:'.length) : null,
        items: [...e.items],
      ));
    }
    return out;
  }

  List<({ShellApp app, ShellItem item, String? group})> _crossAppHits(
    AppShellLayout layout,
    bool multi,
    String query,
  ) {
    final out = <({ShellApp app, ShellItem item, String? group})>[];
    for (final targetApp in layout.entries) {
      for (final s in _sectionsOf(railEntriesOf(targetApp))) {
        for (final item in s.items) {
          final groupSubtitle = multi
              ? (s.title != null
                    ? '${targetApp.name} · ${s.title}'
                    : targetApp.name)
              : s.title;
          if (matchesQuery(
            label: item.entry.label,
            subtitle: multi ? targetApp.name : null,
            query: query,
          )) {
            out.add((app: targetApp, item: item, group: groupSubtitle));
          }
        }
      }
    }
    return out;
  }

  void _open(ShellApp app, ShellItem item, String? route) {
    if (!item.isWeb && item.entry.routeName == route) {
      _close();
      return;
    }
    _then(() => widget.actions.openItem(app, item));
  }

  bool _hasDot(Iterable<ShellItem> items) {
    for (final item in items) {
      final badge = item.entry.badge;
      if (badge != null && ref.watch(badge) > 0) return true;
    }
    return false;
  }

  /// Dòng ghim đáy ngăn (Nhắn tin); null khi không bật hoặc đang ở Bàn làm việc.
  (ShellApp, ShellItem)? _pinnedItem(AppShellLayout layout, ShellApp shown) {
    if (!widget.shortcuts || shown.key == homeAppKey) return null;
    final home = layout.byKey(homeAppKey);
    if (home == null) return null;
    for (final route in AppDrawerPanel.shortcutRoutes) {
      for (final item in home.all) {
        if (item.entry.routeName == route) return (home, item);
      }
    }
    return null;
  }
}

/// Cột trái 74px Liquid Glass chứa icon màu đặc của các ứng dụng (chỉ cột này
/// trong suốt; tự fallback nền đặc khi hệ thống giảm trong suốt).
class _LeftAppRail extends StatelessWidget {
  const _LeftAppRail({
    required this.entries,
    required this.activeKey,
    required this.bgColor,
    required this.radius,
    required this.hasAlert,
    required this.onPickApp,
    required this.onOpenAllApps,
  });

  final List<ShellApp> entries;
  final String? activeKey;
  final Color bgColor;
  final Radius radius;
  final bool Function(ShellApp app) hasAlert;
  final ValueChanged<String> onPickApp;
  final VoidCallback onOpenAllApps;

  static const double _itemExtent = 68;

  static String _shortLabel(ShellApp app) {
    if (app.key == homeAppKey) return 'Bàn việc';
    return app.name;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final reduce = MediaQuery.disableAnimationsOf(context);
    final labelIdle = dark
        ? Colors.white.withValues(alpha: 0.78)
        : scheme.onSurface.withValues(alpha: 0.72);
    final labelActive = dark ? Colors.white : scheme.onSurface;

    final railSurface = DefaultTextStyle(
      style: OmniType.micro.copyWith(
        color: labelIdle,
        decoration: TextDecoration.none,
      ),
      child: Container(
        width: 74,
        decoration: BoxDecoration(
          color: reduce
              ? bgColor
              : (dark
                    ? const Color(0xFF12141A).withValues(alpha: 0.42)
                    : Colors.white.withValues(alpha: 0.46)),
          border: Border(
            right: BorderSide(
              color: dark
                  ? Colors.white.withValues(alpha: 0.14)
                  : scheme.outlineVariant.withValues(alpha: 0.65),
              width: 0.75,
            ),
          ),
        ),
        child: Column(
          children: [
            const SizedBox(height: OmniSpacing.lg),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final a in entries)
                      SizedBox(
                        height: _itemExtent,
                        child: _RailAppButton(
                          app: a,
                          label: _shortLabel(a),
                          selected: a.key == activeKey,
                          alert: hasAlert(a),
                          labelIdle: labelIdle,
                          labelActive: labelActive,
                          onTap: () => onPickApp(a.key),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            Divider(
              height: 1,
              indent: 20,
              endIndent: 20,
              thickness: 0.6,
              color: dark
                  ? Colors.white.withValues(alpha: 0.14)
                  : scheme.outlineVariant.withValues(alpha: 0.7),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 8, 6, 14),
              child: Semantics(
                button: true,
                label: 'Tất cả ứng dụng',
                excludeSemantics: true,
                child: GestureDetector(
                  key: const ValueKey('app-drawer-all-apps'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    onOpenAllApps();
                  },
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          color: dark
                              ? Colors.white.withValues(alpha: 0.16)
                              : Colors.white.withValues(alpha: 0.80),
                          borderRadius: BorderRadius.circular(11),
                          border: Border.all(
                            color: dark
                                ? Colors.white.withValues(alpha: 0.20)
                                : scheme.outlineVariant.withValues(alpha: 0.6),
                            width: 0.6,
                          ),
                        ),
                        child: Icon(
                          LucideIcons.layoutGrid,
                          size: 17,
                          color: labelActive,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Tất cả',
                        maxLines: 1,
                        style: OmniType.micro.copyWith(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: labelIdle,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );

    return ClipRRect(
      borderRadius: BorderRadius.horizontal(left: radius),
      child: reduce
          ? railSurface
          : BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
              child: railSurface,
            ),
    );
  }
}

class _RailAppButton extends StatelessWidget {
  const _RailAppButton({
    required this.app,
    required this.label,
    required this.selected,
    required this.alert,
    required this.labelIdle,
    required this.labelActive,
    required this.onTap,
  });

  final ShellApp app;
  final String label;
  final bool selected;
  final bool alert;
  final Color labelIdle;
  final Color labelActive;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final appTone = OmniFeatureTones.solid(appHueOf(app.key)).$1;
    return Semantics(
      button: true,
      selected: selected,
      label: app.name,
      excludeSemantics: true,
      child: GestureDetector(
        key: ValueKey('app-switch-tile-${app.key}'),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedScale(
                scale: selected ? 1.04 : 0.94,
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                child: AnimatedOpacity(
                  duration: const Duration(milliseconds: 200),
                  opacity: selected ? 1.0 : 0.82,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 240),
                    curve: Curves.easeOutCubic,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(11),
                      boxShadow: selected
                          ? [
                              BoxShadow(
                                color: appTone.withValues(alpha: 0.45),
                                blurRadius: 14,
                                offset: const Offset(0, 4),
                              ),
                            ]
                          : null,
                    ),
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        AppSolidIcon(appKey: app.key, size: 38, selected: null),
                        if (alert)
                          const Positioned(
                            top: -2,
                            right: -2,
                            child: OmniUnreadDot(
                              size: 9,
                              excludeSemantics: true,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: OmniType.micro.copyWith(
                  fontSize: 10,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                  color: selected ? labelActive : labelIdle,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Một dòng chức năng rộng rãi trong cột phải ngăn trượt trái.
class _DrawerFeatureRow extends StatelessWidget {
  const _DrawerFeatureRow({
    super.key,
    required this.title,
    required this.icon,
    required this.onTap,
    this.subtitle,
    this.accentColor,
    this.selected = false,
    this.web = false,
    this.dot = false,
  });

  final String title;
  final IconData icon;
  final String? subtitle;
  final Color? accentColor;
  final bool selected;
  final bool web;
  final bool dot;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tone = accentColor ?? OmniColors.primaryFillOf(context);
    final bg = selected ? tone.withValues(alpha: 0.14) : Colors.transparent;
    final fg = scheme.onSurface;
    final iconBg = selected ? tone : scheme.surfaceContainerHighest;
    final iconFg = selected ? Colors.white : scheme.onSurfaceVariant;

    return Semantics(
      button: true,
      selected: selected,
      label: [title, ?subtitle, if (web) 'mở trên web'].join(', '),
      excludeSemantics: true,
      child: AnimatedContainer(
        duration: OmniMotion.of(context).base,
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(OmniRadius.lg + 2),
          border: selected
              ? Border.all(color: tone.withValues(alpha: 0.34), width: 1)
              : null,
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(OmniRadius.lg + 2),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () {
              HapticFeedback.selectionClick();
              onTap();
            },
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 46),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: OmniSpacing.sm + 2,
                  vertical: OmniSpacing.sm,
                ),
                child: Row(
                  children: [
                    AnimatedContainer(
                      duration: OmniMotion.of(context).base,
                      curve: Curves.easeOutCubic,
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: iconBg,
                        borderRadius: BorderRadius.circular(OmniRadius.sm + 2),
                      ),
                      child: Icon(icon, size: 15, color: iconFg),
                    ),
                    const SizedBox(width: OmniSpacing.sm + 2),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: OmniType.bodySm.copyWith(
                              fontWeight: selected
                                  ? FontWeight.w700
                                  : FontWeight.w600,
                              color: fg,
                            ),
                          ),
                          if (subtitle != null)
                            Text(
                              subtitle!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: OmniType.micro.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (dot) ...[
                      const SizedBox(width: OmniSpacing.xs),
                      const OmniUnreadDot(
                        size: 8,
                        ring: false,
                        excludeSemantics: true,
                      ),
                    ],
                    if (web) ...[
                      const SizedBox(width: OmniSpacing.xs),
                      Icon(
                        LucideIcons.externalLink,
                        size: OmniIconSize.xs,
                        color: scheme.onSurfaceVariant,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Tiêu đề khi chỉ có một ứng dụng (chạm về trang đầu).
class _SingleAppHeader extends StatelessWidget {
  const _SingleAppHeader({required this.app, required this.onTap});

  final ShellApp app;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: '${app.name}, trang đầu',
      excludeSemantics: true,
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(OmniRadius.lg),
        child: InkWell(
          key: const ValueKey('app-drawer-home'),
          borderRadius: BorderRadius.circular(OmniRadius.lg),
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: OmniSpacing.xs),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AppSolidIcon(appKey: app.key, size: 28),
                  const SizedBox(width: OmniSpacing.sm),
                  Flexible(
                    child: Text(
                      app.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: OmniType.title.copyWith(
                        fontWeight: FontWeight.w700,
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Lưới ô ứng dụng (ô màu 52 + tên ≤ 2 dòng); ô đang mở có vòng mực. Chữ
/// phóng to (> 1.35×) bớt một cột để tên không vỡ.
class _AppGrid extends StatelessWidget {
  const _AppGrid({
    required this.apps,
    required this.current,
    required this.columns,
    required this.onPick,
  });

  final List<ShellApp> apps;
  final String current;
  final int columns;
  final ValueChanged<ShellApp> onPick;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, box) {
        final scale = MediaQuery.textScalerOf(context).scale(1);
        final cols = scale > 1.35 ? columns - 1 : columns;
        final width = (box.maxWidth / cols).floorToDouble();
        return Wrap(
          runSpacing: OmniSpacing.md,
          children: [
            for (final app in apps)
              SizedBox(
                width: width,
                child: Semantics(
                  button: true,
                  selected: app.key == current,
                  label: app.name,
                  excludeSemantics: true,
                  child: GestureDetector(
                    key: ValueKey('app-switch-tile-${app.key}'),
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      HapticFeedback.lightImpact();
                      onPick(app);
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: OmniSpacing.xxs,
                        vertical: OmniSpacing.xs,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          AppSolidIcon(
                            appKey: app.key,
                            size: AppSolidIcon.tile,
                            selected: app.key == current,
                          ),
                          const SizedBox(height: OmniSpacing.xs + 2),
                          Text(
                            app.name,
                            maxLines: 2,
                            textAlign: TextAlign.center,
                            style: OmniType.micro.copyWith(
                              height: 1.25,
                              color: scheme.onSurface,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Nhóm "Gần đây": chỉ dùng trong sheet nhấn giữ thanh tab (`showAppPicker`).
class _RecentGroup extends StatelessWidget {
  const _RecentGroup({required this.recents, required this.onPick});

  final List<(ShellApp, ShellItem)> recents;
  final void Function(ShellApp app, ShellItem item) onPick;

  @override
  Widget build(BuildContext context) {
    return OmniGroupSection(
      title: 'Gần đây',
      children: [
        for (final (app, item) in recents)
          OmniGroupRow(
            key: ValueKey('app-recent-${app.key}-${item.entry.routeName}'),
            title: item.entry.label,
            leading: AppSolidIcon(appKey: app.key, size: AppSolidIcon.mini),
            value: app.name,
            semanticsLabel: '${item.entry.label}, ${app.name}',
            chevron: false,
            onTap: () => onPick(app, item),
          ),
      ],
    );
  }
}
