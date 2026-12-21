import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/utils/text_search.dart';
import '../../design/components/components.dart';
import '../../design/platform/omni_motion_scope.dart';
import '../../design/tokens/tokens.dart';
import '../../security/session/session_controller.dart';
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

/// Mở ngăn chức năng nổi **iOS Floating Orbit Sheet** (đã duyệt "Option A"):
/// thẻ bo 28 nằm gọn trong vùng an toàn (không tràn tai thỏ / thanh Home),
/// cột trái 64px chuyển nhanh giữa các ứng dụng bằng một chạm có vạch báo
/// trượt lò xo, cột phải là nhóm chức năng gọn không gợi ý, không thanh cuộn.
/// Đóng: vuốt sang trái, chạm lớp tối, ✕ hoặc nút Quay lại của hệ thống.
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
          curve: OmniCurves.sheet,
          reverseCurve: Curves.easeInCubic,
        );
        return FadeTransition(
          opacity: curved,
          child: SlideTransition(
            position: Tween(
              begin: const Offset(-0.92, 0),
              end: Offset.zero,
            ).animate(curved),
            child: child,
          ),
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
  Colors.black.withValues(alpha: .58),
);

/// Nội dung ngăn chức năng nổi **iOS Floating Orbit Sheet**.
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

  /// Chiều rộng tối đa của thẻ nổi.
  static const double maxWidth = 420;

  /// Bề rộng cột icon ứng dụng bên trái.
  static const double railWidth = 64;

  /// Chiều cao mỗi khe ứng dụng trên cột trái (dùng tính vị trí vạch báo).
  static const double railSlotHeight = 48;

  @override
  ConsumerState<AppDrawerPanel> createState() => _AppDrawerPanelState();
}

/// Một thẻ nhóm của ngăn.
typedef _Section = ({String? title, String? groupId, List<ShellItem> items});

class _AppDrawerPanelState extends ConsumerState<AppDrawerPanel> {
  /// Ứng dụng ngăn đang liệt kê — đổi ngay khi chạm icon ở cột trái.
  late String _shown = widget.currentApp;
  bool _searchOpen = false;
  String _query = '';

  final _currentRow = GlobalKey();

  /// Đang vuốt sang trái để đóng (≤ 0).
  double _drag = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final row = _currentRow.currentContext;
      if (row == null || !mounted) return;
      Scrollable.ensureVisible(
        row,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      );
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

  void _toggleSearch() {
    HapticFeedback.selectionClick();
    setState(() {
      _searchOpen = !_searchOpen;
      if (!_searchOpen) _query = '';
    });
  }

  @override
  Widget build(BuildContext context) {
    final layout = ref.watch(appShellLayoutProvider);
    final screen = MediaQuery.sizeOf(context).width;
    final width = math.min(screen - 32, AppDrawerPanel.maxWidth);
    final app = layout == null
        ? null
        : layout.byKey(_shown) ?? layout.byKey(widget.currentApp);
    if (layout == null || app == null) return const SizedBox.shrink();

    final entries = layout.entries;
    final multi = entries.length > 1;
    final activeIndex = math.max(
      0,
      entries.indexWhere((a) => a.key == app.key),
    );
    final route = app.key == widget.currentApp ? widget.currentRoute : null;
    final sections = _sectionsOf(railEntriesOf(app));
    final count = sections.fold(0, (n, s) => n + s.items.length);
    final compact = count > 5;
    final query = _searchOpen ? _query.trim() : '';
    final pinned = _pinned(layout, app);
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accentColor = OmniFeatureTones.solid(appHueOf(app.key)).$1;
    final tenantName = ref.watch(sessionProvider.select((s) => s.tenant?.name));

    final header = Padding(
      padding: EdgeInsets.fromLTRB(
        multi ? OmniSpacing.md : OmniSpacing.sm,
        OmniSpacing.md,
        OmniSpacing.sm,
        OmniSpacing.xs,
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
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _searchOpen ? 'Tìm chức năng' : app.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: OmniType.title.copyWith(
                      fontWeight: FontWeight.w700,
                      color: scheme.onSurface,
                    ),
                  ),
                  Text(
                    _searchOpen
                        ? 'Trong ${entries.length} ứng dụng'
                        : '$count chức năng',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: OmniType.micro.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(width: OmniSpacing.xs),
          OmniSheetCloseButton(
            key: const ValueKey('app-drawer-close'),
            onPressed: _close,
          ),
        ],
      ),
    );

    final Widget bodyContent;
    if (_searchOpen) {
      bodyContent = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              OmniSpacing.md,
              OmniSpacing.xs,
              OmniSpacing.md,
              OmniSpacing.xs,
            ),
            child: OmniSearchField(
              key: const ValueKey('app-drawer-search-box'),
              fieldKey: const ValueKey('app-drawer-search'),
              hint: multi
                  ? 'Tìm chức năng trong mọi ứng dụng…'
                  : 'Tìm trong ${app.name}',
              debounce: Duration.zero,
              autofocus: true,
              onChanged: (v) => setState(() => _query = v),
            ),
          ),
          Expanded(
            child: ScrollConfiguration(
              behavior: ScrollConfiguration.of(
                context,
              ).copyWith(scrollbars: false),
              child: ListView(
                key: const ValueKey('app-drawer-list'),
                padding: const EdgeInsets.fromLTRB(
                  OmniSpacing.md,
                  OmniSpacing.xs,
                  OmniSpacing.md,
                  OmniSpacing.md,
                ),
                children: query.isEmpty
                    ? [
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: OmniSpacing.xl,
                          ),
                          child: Text(
                            'Gõ tên màn hình cần mở…',
                            textAlign: TextAlign.center,
                            style: OmniType.bodySm.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ]
                    : _crossAppResults(layout, multi, query),
              ),
            ),
          ),
        ],
      );
    } else {
      bodyContent = ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
        child: ListView(
          key: const ValueKey('app-drawer-list'),
          padding: EdgeInsets.fromLTRB(
            OmniSpacing.md,
            0,
            OmniSpacing.md,
            compact ? OmniSpacing.sm : OmniSpacing.md,
          ),
          children: [
            for (final s in sections)
              Padding(
                key: s.groupId == null
                    ? null
                    : ValueKey('app-drawer-group-${s.groupId}'),
                padding: EdgeInsets.only(
                  top: s.title == null
                      ? (compact ? OmniSpacing.xs : OmniSpacing.sm)
                      : OmniSpacing.xs,
                ),
                child: OmniGroupSection(
                  title: s.title,
                  dividerIndent: compact
                      ? _DrawerRow.compactDividerIndent
                      : _DrawerRow.dividerIndent,
                  children: [
                    for (final item in s.items)
                      _row(app, item, route, compact: compact),
                  ],
                ),
              ),
          ],
        ),
      );
    }

    final rightPane = Expanded(
      child: Stack(
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: ExcludeSemantics(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: const Alignment(0.95, -0.9),
                      radius: 0.9,
                      colors: [
                        accentColor.withValues(alpha: isDark ? 0.14 : 0.08),
                        accentColor.withValues(alpha: 0),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              header,
              Expanded(child: bodyContent),
              if (pinned != null)
                DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border(
                      top: BorderSide(color: scheme.outlineVariant, width: .5),
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(
                      OmniSpacing.md,
                      OmniSpacing.sm,
                      OmniSpacing.md,
                      OmniSpacing.xs,
                    ),
                    child: OmniGroupSection(children: [pinned]),
                  ),
                ),
              if (multi)
                _AllAppsFooter(onTap: () => _then(widget.actions.openAllApps)),
            ],
          ),
        ],
      ),
    );

    final card = Material(
      color: Theme.of(context).scaffoldBackgroundColor,
      elevation: 18,
      shadowColor: Colors.black.withValues(alpha: 0.35),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(OmniRadius.xxl - 4),
        side: BorderSide(
          color: scheme.outlineVariant.withValues(alpha: 0.7),
          width: 0.5,
        ),
      ),
      child: SizedBox(
        width: width,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (multi)
              _OrbitRail(
                entries: entries,
                activeIndex: activeIndex,
                accentColor: accentColor,
                tenantName: tenantName ?? 'Viomni',
                searchOpen: _searchOpen,
                hasAlert: (a) => _hasDot(a.all),
                onPickApp: _selectApp,
                onToggleSearch: _toggleSearch,
              ),
            rightPane,
          ],
        ),
      ),
    );

    return Align(
      alignment: Alignment.centerLeft,
      child: SafeArea(
        minimum: const EdgeInsets.fromLTRB(8, 8, 24, 10),
        child: Semantics(
          scopesRoute: true,
          namesRoute: true,
          explicitChildNodes: true,
          label: 'Ngăn ứng dụng ${app.name}',
          child: GestureDetector(
            key: const ValueKey('app-drawer'),
            onHorizontalDragUpdate: (d) =>
                setState(() => _drag = math.min(0, _drag + d.delta.dx)),
            onHorizontalDragEnd: (d) {
              final fling = (d.primaryVelocity ?? 0) < -350;
              if (fling || _drag < -width * .3) {
                _close();
              } else {
                setState(() => _drag = 0);
              }
            },
            child: Transform.translate(offset: Offset(_drag, 0), child: card),
          ),
        ),
      ),
    );
  }

  /// Gom ô của [railEntriesOf] thành thẻ.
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

  List<Widget> _crossAppResults(
    AppShellLayout layout,
    bool multi,
    String query,
  ) {
    final rows = <Widget>[];
    for (final targetApp in layout.entries) {
      final appRoute = targetApp.key == widget.currentApp
          ? widget.currentRoute
          : null;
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
            rows.add(
              _row(
                targetApp,
                item,
                appRoute,
                group: groupSubtitle,
                compact: true,
              ),
            );
          }
        }
      }
    }
    if (rows.isEmpty) {
      return [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: OmniSpacing.section),
          child: Text(
            'Không thấy chức năng',
            key: const ValueKey('app-drawer-no-result'),
            textAlign: TextAlign.center,
            style: OmniType.body.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ];
    }
    return [
      OmniGroupSection(
        dividerIndent: _DrawerRow.compactDividerIndent,
        children: rows,
      ),
    ];
  }

  Widget _row(
    ShellApp app,
    ShellItem item,
    String? route, {
    String? group,
    bool compact = false,
  }) {
    final current = !item.isWeb && item.entry.routeName == route;
    final subtitle = (!compact && group == null)
        ? _subtitleOf(item.key, item.entry.subtitle)
        : null;
    return KeyedSubtree(
      key: current ? _currentRow : null,
      child: _DrawerRow(
        key: ValueKey('app-drawer-item-${item.key}'),
        title: item.entry.label,
        subtitle: subtitle,
        icon: item.entry.icon,
        group: group,
        selected: current,
        compact: compact,
        web: item.isWeb,
        dot: _hasDot([item]),
        onTap: () => _open(app, item, route),
      ),
    );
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
  Widget? _pinned(AppShellLayout layout, ShellApp shown) {
    if (!widget.shortcuts || shown.key == homeAppKey) return null;
    final home = layout.byKey(homeAppKey);
    if (home == null) return null;
    for (final route in AppDrawerPanel.shortcutRoutes) {
      for (final item in home.all) {
        if (item.entry.routeName != route) continue;
        return _DrawerRow(
          key: ValueKey('app-drawer-item-${item.key}'),
          title: item.entry.label,
          icon: item.entry.icon,
          selected: widget.currentRoute == route,
          compact: true,
          dot: _hasDot([item]),
          onTap: () => _open(home, item, widget.currentRoute),
        );
      }
    }
    return null;
  }
}

/// Cột trái 64px của iOS Floating Orbit Sheet: chữ viết tắt công ty + tất cả
/// ứng dụng với vạch chỉ thị trượt lò xo + nút tìm tròn ở đáy.
class _OrbitRail extends StatelessWidget {
  const _OrbitRail({
    required this.entries,
    required this.activeIndex,
    required this.accentColor,
    required this.tenantName,
    required this.searchOpen,
    required this.hasAlert,
    required this.onPickApp,
    required this.onToggleSearch,
  });

  final List<ShellApp> entries;
  final int activeIndex;
  final Color accentColor;
  final String tenantName;
  final bool searchOpen;
  final bool Function(ShellApp app) hasAlert;
  final ValueChanged<String> onPickApp;
  final VoidCallback onToggleSearch;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final motion = OmniMotion.of(context);
    return Container(
      width: AppDrawerPanel.railWidth,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        border: Border(
          right: BorderSide(color: scheme.outlineVariant, width: 0.5),
        ),
      ),
      child: Column(
        children: [
          const SizedBox(height: OmniSpacing.md),
          Container(
            width: 36,
            height: 36,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(OmniRadius.md),
            ),
            child: Text(
              companyInitials(tenantName),
              style: OmniType.micro.copyWith(
                fontWeight: FontWeight.w700,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(height: OmniSpacing.sm),
          SizedBox(
            width: 24,
            child: Divider(
              height: 1,
              thickness: 0.5,
              color: scheme.outlineVariant,
            ),
          ),
          const SizedBox(height: OmniSpacing.xs),
          Expanded(
            child: ScrollConfiguration(
              behavior: ScrollConfiguration.of(
                context,
              ).copyWith(scrollbars: false),
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(vertical: OmniSpacing.xs),
                child: SizedBox(
                  height: entries.length * AppDrawerPanel.railSlotHeight,
                  child: Stack(
                    children: [
                      if (!searchOpen)
                        AnimatedPositioned(
                          duration: motion.slow,
                          curve: OmniCurves.sheet,
                          left: 0,
                          top: activeIndex * AppDrawerPanel.railSlotHeight + 10,
                          width: 3.5,
                          height: 28,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: accentColor,
                              borderRadius: const BorderRadius.horizontal(
                                right: Radius.circular(OmniSpacing.xs),
                              ),
                            ),
                          ),
                        ),
                      Column(
                        children: [
                          for (var i = 0; i < entries.length; i++)
                            _RailAppIcon(
                              app: entries[i],
                              selected: !searchOpen && i == activeIndex,
                              alert: hasAlert(entries[i]),
                              onTap: () => onPickApp(entries[i].key),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(
              top: OmniSpacing.xs,
              bottom: OmniSpacing.md,
            ),
            child: Semantics(
              button: true,
              selected: searchOpen,
              label: searchOpen ? 'Đóng tìm kiếm' : 'Tìm chức năng',
              excludeSemantics: true,
              child: Material(
                key: const ValueKey('app-drawer-search-toggle'),
                color: searchOpen
                    ? scheme.primary
                    : scheme.surfaceContainerHighest,
                shape: const CircleBorder(),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: onToggleSearch,
                  child: SizedBox(
                    width: 40,
                    height: 40,
                    child: Icon(
                      searchOpen ? LucideIcons.x : LucideIcons.search,
                      size: OmniIconSize.md,
                      color: searchOpen
                          ? scheme.onPrimary
                          : scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RailAppIcon extends StatelessWidget {
  const _RailAppIcon({
    required this.app,
    required this.selected,
    required this.alert,
    required this.onTap,
  });

  final ShellApp app;
  final bool selected;
  final bool alert;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: AppDrawerPanel.railSlotHeight,
      child: Center(
        child: Semantics(
          button: true,
          selected: selected,
          label: app.name,
          excludeSemantics: true,
          child: GestureDetector(
            key: ValueKey('app-switch-tile-${app.key}'),
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: AnimatedContainer(
              duration: OmniMotion.of(context).fast,
              width: 48,
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: selected
                    ? scheme.surfaceContainerHighest
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(OmniRadius.md + 3),
              ),
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  AppSolidIcon(appKey: app.key, size: 38),
                  if (alert)
                    const Positioned(
                      top: -2,
                      right: -2,
                      child: OmniUnreadDot(size: 9, excludeSemantics: true),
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

/// Nút chân trang cố định "Tất cả ứng dụng ›" của cột phải.
class _AllAppsFooter extends StatelessWidget {
  const _AllAppsFooter({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: scheme.outlineVariant, width: 0.5),
        ),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: const ValueKey('app-drawer-all-apps'),
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 46),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: OmniSpacing.md,
                vertical: OmniSpacing.sm,
              ),
              child: Row(
                children: [
                  Icon(
                    LucideIcons.layoutGrid,
                    size: OmniIconSize.md,
                    color: scheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: OmniSpacing.sm + 2),
                  Expanded(
                    child: Text(
                      'Tất cả ứng dụng',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: OmniType.bodySm.copyWith(
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                  Icon(
                    LucideIcons.chevronRight,
                    size: OmniIconSize.sm,
                    color: scheme.onSurfaceVariant,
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

/// Mô tả ngắn gọn cho ứng dụng ít mục (≤ 5 chức năng) để cột phải đầy đặn.
String? _subtitleOf(String key, String? declared) {
  if (declared != null && declared.isNotEmpty) return declared;
  return switch (key) {
    'dashboard' => 'Chỉ số và tình hình hôm nay',
    'sales_actions' => 'Việc cần xử lý theo ưu tiên',
    'reminders' => 'Lịch hẹn gọi và chăm sóc',
    'notifications' => 'Cập nhật mới trong hệ thống',
    'chat' => 'Trao đổi nội bộ theo nhóm',
    'nk_lots' => 'Theo dõi lô nhập theo chặng',
    'nk_costs' => 'Khoản chi và cược đang giữ',
    'nk_partners' => 'Nhà cung cấp và đại lý hải quan',
    'nk_reports' => 'Phân tích NCC và tỉ giá',
    'ap_refurb' => 'Bảng việc tân trang đàn cơ',
    'ep_refurb' => 'Danh sách kiểm tra tân trang đàn điện',
    'loose_tasks' => 'Sự vụ xưởng và việc phát sinh',
    'archived_tasks' => 'Công việc đã hoàn tất',
    'settings' => 'Công ty, vai trò và phân quyền',
    'claude' => 'Trạng thái và hàng chờ duyệt',
    'audit_log' => 'Lịch sử thao tác hệ thống',
    'staff' => 'Danh sách và quyền nhân viên',
    'feedback' => 'Gửi phản hồi và báo lỗi',
    _ => null,
  };
}

/// Dòng trang của ngăn (gọn khi `compact` cho ứng dụng nhiều mục; rộng rãi có
/// mô tả phụ khi ít mục).
class _DrawerRow extends StatelessWidget {
  const _DrawerRow({
    super.key,
    required this.title,
    required this.icon,
    required this.onTap,
    this.subtitle,
    this.group,
    this.selected = false,
    this.compact = false,
    this.web = false,
    this.dot = false,
  });

  static const double dividerIndent = 46;
  static const double compactDividerIndent = 42;

  final String title;
  final String? subtitle;
  final IconData icon;
  final String? group;
  final bool selected;
  final bool compact;
  final bool web;
  final bool dot;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final sub = subtitle;
    return Semantics(
      button: true,
      selected: selected,
      label: [title, ?group, if (web) 'mở trên web'].join(', '),
      excludeSemantics: true,
      child: Material(
        color: selected ? scheme.surfaceContainerHighest : Colors.transparent,
        child: InkWell(
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: compact ? 38 : 48),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: compact ? 12 : 14,
                vertical: compact ? 5 : 8,
              ),
              child: Row(
                children: [
                  Icon(
                    icon,
                    size: compact ? OmniIconSize.md : OmniIconSize.lg,
                    color: selected
                        ? scheme.onSurface
                        : scheme.onSurfaceVariant,
                  ),
                  SizedBox(
                    width: compact ? OmniSpacing.sm + 2 : OmniSpacing.md,
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          title,
                          maxLines: compact ? 1 : 2,
                          overflow: TextOverflow.ellipsis,
                          style:
                              (compact
                                      ? OmniType.bodySm
                                      : OmniType.switcherItem)
                                  .copyWith(
                                    fontWeight: selected
                                        ? FontWeight.w600
                                        : FontWeight.w400,
                                    color: scheme.onSurface,
                                  ),
                        ),
                        if (sub != null)
                          Text(
                            sub,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: OmniType.micro.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (group != null) ...[
                    const SizedBox(width: OmniSpacing.sm),
                    Flexible(
                      flex: 0,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 110),
                        child: Text(
                          group!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: OmniType.micro.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                  ],
                  if (dot) ...[
                    const SizedBox(width: OmniSpacing.sm),
                    const OmniUnreadDot(ring: false, excludeSemantics: true),
                  ],
                  if (web) ...[
                    const SizedBox(width: OmniSpacing.sm),
                    Icon(
                      LucideIcons.externalLink,
                      size: OmniIconSize.sm,
                      color: scheme.onSurfaceVariant,
                    ),
                  ],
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
