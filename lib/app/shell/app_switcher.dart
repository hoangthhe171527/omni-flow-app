import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../design/components/components.dart';
import '../../design/platform/omni_motion_scope.dart';
import '../../design/tokens/tokens.dart';
import '../apps/app_rail.dart';
import '../apps/app_shell_layout.dart';
import '../apps/app_visuals.dart';
import '../apps/recent_screens.dart';

/// Chuyển nhanh ứng dụng / chức năng (duyệt 01/12/2026, artifact
/// `chuyen-nhanh.html` tab App): ngăn chức năng mở từ nút ứng dụng ở thanh
/// trên (hoặc vuốt phải giữa màn gốc), và sheet "Chọn ứng dụng" khi nhấn
/// giữ ô cuối thanh tab. Chỉ ứng dụng / chức năng trong khung của phiên
/// ([appShellLayoutProvider] — cùng luật quyền với màn Chọn ứng dụng).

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
/// Gắn theo navigator chứ không cờ chung: navigator đã huỷ thì không chặn.
NavigatorState? _drawerOn;

/// Mở ngăn chức năng (75% bề ngang, nền đặc, lớp tối). Đóng: vuốt sang trái,
/// chạm lớp tối, ✕ hoặc nút Quay lại của hệ thống (ngăn là một route).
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
  try {
    await showGeneralDialog<void>(
      context: context,
      useRootNavigator: true,
      barrierDismissible: true,
      barrierLabel: 'Đóng ngăn',
      barrierColor: _scrimOf(context),
      transitionDuration: OmniMotion.of(context).base,
      pageBuilder: (_, _, _) => AppDrawerPanel(
        currentApp: currentApp,
        currentRoute: currentRoute,
        actions: actions,
        shortcuts: shortcuts,
      ),
      transitionBuilder: (_, animation, _, child) => SlideTransition(
        position: Tween(begin: const Offset(-1, 0), end: Offset.zero).animate(
          CurvedAnimation(
            parent: animation,
            curve: OmniCurves.standard,
            reverseCurve: Curves.easeInCubic,
          ),
        ),
        child: child,
      ),
    );
  } finally {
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
  OmniColors.ink.withValues(alpha: .28),
  Colors.black.withValues(alpha: .55),
);

/// Nội dung ngăn chức năng: HAI CỘT như cột tính năng của web (duyệt
/// 05/12/2026, artifact "Menu app theo web").
///
/// - Cột nhóm (84): ô ứng dụng ⌄ ở đầu (chạm mở lưới đổi ứng dụng), rồi các ô
///   của [railEntriesOf] — ô lẻ chạm là mở, ô nhóm chạm là hiện trang của nhóm
///   ở cột phải. Nhắn tin ghim đáy (thanh tab ẩn).
/// - Cột trang: ✕, tiêu đề, trang của nhóm đang chọn; đứng ở ô lẻ thì là
///   "Gần đây"; chế độ đổi ứng dụng là lưới ứng dụng + Gần đây.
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

  /// Nhắn tin ghim đáy cột nhóm (thanh tab ẩn, duyệt 04/12/2026) — trước đây
  /// là tab của Bàn làm việc.
  final bool shortcuts;

  /// Route của Bàn làm việc ghim đáy cột nhóm.
  static const shortcutRoutes = ['chat.list'];

  /// Bề ngang ngăn so với màn (artifact: 86%), tối đa [maxWidth].
  static const double widthFactor = .86;
  static const double maxWidth = 420;

  /// Bề ngang cột nhóm.
  static const double railWidth = 84;

  @override
  ConsumerState<AppDrawerPanel> createState() => _AppDrawerPanelState();
}

class _AppDrawerPanelState extends ConsumerState<AppDrawerPanel> {
  /// Ứng dụng ngăn đang liệt kê — đổi khi chọn ô trong lưới.
  late String _shown = widget.currentApp;
  bool _grid = false;

  /// Nhóm đang hiện ở cột trang; null = "Gần đây".
  String? _group;
  bool _groupPicked = false;

  /// Đang vuốt sang trái để đóng (≤ 0).
  double _drag = 0;

  void _close() => Navigator.of(context).maybePop();

  void _then(VoidCallback action) {
    Navigator.of(context).pop();
    action();
  }

  @override
  Widget build(BuildContext context) {
    final layout = ref.watch(appShellLayoutProvider);
    final screen = MediaQuery.sizeOf(context).width;
    final width = math.min(
      screen * AppDrawerPanel.widthFactor,
      AppDrawerPanel.maxWidth,
    );
    final app = layout == null
        ? null
        : layout.byKey(_shown) ?? layout.byKey(widget.currentApp);
    if (layout == null || app == null) return const SizedBox.shrink();
    final multi = layout.entries.length > 1;
    final route = app.key == widget.currentApp ? widget.currentRoute : null;
    final entries = railEntriesOf(app);
    final recents = visibleRecents(
      layout: layout,
      recents: ref.watch(recentScreensProvider),
      currentRoute: widget.currentRoute,
      limit: _grid ? 2 : recentShown,
    );
    // Mở ngăn: cột trang là nhóm chứa màn đang xem (nếu là nhóm). Vừa đổi
    // sang ứng dụng khác, hoặc chưa có "Gần đây": nhóm đầu của ứng dụng.
    final group = _groupPicked
        ? _group
        : (entries.where((e) => e.isGroup && e.contains(route)).firstOrNull ??
                  (route == null || recents.isEmpty
                      ? entries.where((e) => e.isGroup).firstOrNull
                      : null))
              ?.key;
    final shown = entries.where((e) => e.key == group).firstOrNull;

    final rail = _Rail(
      app: app,
      multi: multi,
      grid: _grid,
      entries: entries,
      isOn: (e) =>
          !_grid &&
          (e.isGroup
              ? e.key == shown?.key
              : shown == null && e.contains(route)),
      hasDot: _hasDot,
      onApp: multi
          ? () => setState(() => _grid = !_grid)
          : () => _then(() => widget.actions.openApp(app)),
      onEntry: (e) {
        if (e.isGroup) {
          setState(() {
            _grid = false;
            _groupPicked = true;
            _group = e.key;
          });
          return;
        }
        _open(app, e.single, route);
      },
      pinned: _pinned(layout, app),
    );

    final pane = _grid
        ? _gridPane(layout, recents)
        : shown != null
        ? _groupPane(app, shown, route)
        : _recentPane(recents);

    final scheme = Theme.of(context).colorScheme;
    final panel = Material(
      color: Theme.of(context).scaffoldBackgroundColor,
      // Bóng mép phải (artifact: 8px 0 30px): ngăn tách khỏi màn dưới lớp tối.
      elevation: 16,
      shadowColor: Colors.black,
      child: SizedBox(
        width: width,
        height: double.infinity,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(width: AppDrawerPanel.railWidth, child: rail),
            DecoratedBox(
              decoration: BoxDecoration(
                border: Border(
                  left: BorderSide(color: scheme.outlineVariant, width: .5),
                ),
              ),
              child: const SizedBox(width: .5),
            ),
            Expanded(
              child: ColoredBox(
                color: scheme.surface,
                child: SafeArea(
                  left: false,
                  right: false,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(
                      OmniSpacing.md,
                      OmniSpacing.xs,
                      OmniSpacing.md,
                      OmniSpacing.xxl,
                    ),
                    children: [
                      Align(
                        alignment: Alignment.centerLeft,
                        child: OmniSheetCloseButton(
                          key: const ValueKey('app-drawer-close'),
                          onPressed: _close,
                        ),
                      ),
                      const SizedBox(height: OmniSpacing.sm),
                      ...pane,
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );

    return Align(
      alignment: Alignment.centerLeft,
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
          child: Transform.translate(offset: Offset(_drag, 0), child: panel),
        ),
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

  /// Ô ghim đáy cột nhóm (Nhắn tin); null khi không bật hoặc đang ở chính Bàn
  /// làm việc (mục đã có trong cột).
  Widget? _pinned(AppShellLayout layout, ShellApp shown) {
    if (!widget.shortcuts || shown.key == homeAppKey) return null;
    final home = layout.byKey(homeAppKey);
    if (home == null) return null;
    for (final route in AppDrawerPanel.shortcutRoutes) {
      for (final item in home.all) {
        if (item.entry.routeName != route) continue;
        return _RailCell(
          key: ValueKey('app-drawer-item-${item.key}'),
          label: item.entry.label,
          icon: item.entry.icon,
          selected: widget.currentRoute == route,
          dot: _hasDot([item]),
          onTap: () => _open(home, item, widget.currentRoute),
        );
      }
    }
    return null;
  }

  List<Widget> _groupPane(ShellApp app, RailEntry group, String? route) => [
    _PaneTitle(group.label),
    for (final item in group.items)
      _PaneRow(
        key: ValueKey('app-drawer-item-${item.key}'),
        title: item.entry.label,
        selected: !item.isWeb && item.entry.routeName == route,
        web: item.isWeb,
        dot: _hasDot([item]),
        onTap: () => _open(app, item, route),
      ),
  ];

  List<Widget> _recentRows(List<(ShellApp, ShellItem)> recents) => [
    for (final (a, item) in recents)
      _PaneRow(
        key: ValueKey('app-recent-${a.key}-${item.entry.routeName}'),
        title: item.entry.label,
        subtitle: a.name,
        leading: AppSolidIcon(appKey: a.key, size: AppSolidIcon.mini),
        onTap: () => _then(() => widget.actions.openItem(a, item)),
      ),
  ];

  List<Widget> _recentPane(List<(ShellApp, ShellItem)> recents) => [
    const _PaneTitle('Gần đây'),
    if (recents.isEmpty)
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: OmniSpacing.md),
        child: Text(
          'Chưa có',
          style: OmniType.body.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    ..._recentRows(recents),
  ];

  List<Widget> _gridPane(
    AppShellLayout layout,
    List<(ShellApp, ShellItem)> recents,
  ) => [
    const _PaneTitle('Ứng dụng'),
    _AppGrid(
      apps: layout.entries,
      current: widget.currentApp,
      columns: 3,
      onPick: (picked) => setState(() {
        _shown = picked.key;
        _grid = false;
        _groupPicked = false;
        _group = null;
      }),
    ),
    Center(
      child: TextButton(
        key: const ValueKey('app-drawer-all-apps'),
        onPressed: () => _then(widget.actions.openAllApps),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(child: Text('Tất cả ứng dụng')),
            SizedBox(width: OmniSpacing.xxs),
            Icon(LucideIcons.chevronRight, size: OmniIconSize.sm),
          ],
        ),
      ),
    ),
    if (recents.isNotEmpty) ...[
      const OmniGroupHeader(title: 'Gần đây'),
      ..._recentRows(recents),
    ],
  ];
}

/// Cột nhóm: ô ứng dụng ⌄, các ô, ô ghim đáy.
class _Rail extends StatelessWidget {
  const _Rail({
    required this.app,
    required this.multi,
    required this.grid,
    required this.entries,
    required this.isOn,
    required this.hasDot,
    required this.onApp,
    required this.onEntry,
    required this.pinned,
  });

  final ShellApp app;
  final bool multi;
  final bool grid;
  final List<RailEntry> entries;
  final bool Function(RailEntry) isOn;
  final bool Function(Iterable<ShellItem>) hasDot;
  final VoidCallback onApp;
  final ValueChanged<RailEntry> onEntry;
  final Widget? pinned;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final divider = Container(
      width: 44,
      height: 1,
      margin: const EdgeInsets.symmetric(vertical: OmniSpacing.xs),
      color: scheme.outlineVariant,
    );
    return SafeArea(
      right: false,
      child: Column(
        children: [
          const SizedBox(height: OmniSpacing.sm),
          _AppTile(app: app, multi: multi, open: grid, onTap: onApp),
          divider,
          Expanded(
            child: ListView(
              padding: const EdgeInsets.only(bottom: OmniSpacing.md),
              children: [
                for (final e in entries) ...[
                  if (e.divider) Center(child: divider),
                  Center(
                    child: _RailCell(
                      key: ValueKey(
                        e.isGroup
                            ? 'app-drawer-group-${e.key.substring(6)}'
                            : 'app-drawer-item-${e.key}',
                      ),
                      label: e.label,
                      icon: e.icon,
                      selected: isOn(e),
                      group: e.isGroup,
                      web: !e.isGroup && e.single.isWeb,
                      dot: hasDot(e.items),
                      onTap: () => onEntry(e),
                    ),
                  ),
                ],
              ],
            ),
          ),
          ?pinned,
          const SizedBox(height: OmniSpacing.sm),
        ],
      ),
    );
  }
}

/// Ô ứng dụng đầu cột: ô màu + huy hiệu ⌄ (nhiều ứng dụng) + tên.
class _AppTile extends StatelessWidget {
  const _AppTile({
    required this.app,
    required this.multi,
    required this.open,
    required this.onTap,
  });

  final ShellApp app;
  final bool multi;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      expanded: multi ? open : null,
      label: multi ? '${app.name}, đổi ứng dụng' : '${app.name}, trang đầu',
      excludeSemantics: true,
      child: GestureDetector(
        key: ValueKey(multi ? 'app-drawer-switch' : 'app-drawer-home'),
        behavior: HitTestBehavior.opaque,
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: SizedBox(
          width: AppDrawerPanel.railWidth,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: OmniSpacing.xs),
            child: Column(
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    AppSolidIcon(
                      appKey: app.key,
                      size: AppSolidIcon.card,
                      selected: open,
                    ),
                    if (multi)
                      Positioned(
                        right: -6,
                        bottom: -6,
                        child: Container(
                          width: 22,
                          height: 22,
                          decoration: BoxDecoration(
                            color: scheme.surface,
                            shape: BoxShape.circle,
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0x40000000),
                                blurRadius: 4,
                                offset: Offset(0, 1),
                              ),
                            ],
                          ),
                          child: Icon(
                            open
                                ? LucideIcons.chevronUp
                                : LucideIcons.chevronDown,
                            size: OmniIconSize.xs,
                            color: scheme.onSurface,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: OmniSpacing.xs + 2),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: OmniSpacing.xs,
                  ),
                  child: Text(
                    app.name,
                    maxLines: 2,
                    textAlign: TextAlign.center,
                    style: OmniType.micro.copyWith(
                      fontWeight: FontWeight.w600,
                      height: 1.2,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Ô của cột nhóm: 72 × ≥58, icon + nhãn ≤ 2 dòng; đang chọn = nền xám +
/// chữ đậm (đang chọn là mực, không màu nhấn). Ô mở trên web có dấu ↗.
class _RailCell extends StatelessWidget {
  const _RailCell({
    super.key,
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
    this.group = false,
    this.web = false,
    this.dot = false,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final bool group;
  final bool web;
  final bool dot;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      label: [label, if (web) 'mở trên web', if (group) 'nhóm'].join(', '),
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 1),
        child: Material(
          color: selected ? scheme.surfaceContainerHighest : Colors.transparent,
          borderRadius: BorderRadius.circular(OmniRadius.xl),
          child: InkWell(
            borderRadius: BorderRadius.circular(OmniRadius.xl),
            onTap: () {
              HapticFeedback.selectionClick();
              onTap();
            },
            child: SizedBox(
              width: 72,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 58),
                child: Stack(
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: OmniSpacing.xxs,
                        vertical: OmniSpacing.xs + 2,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            icon,
                            size: OmniIconSize.xl - 1,
                            color: selected
                                ? scheme.onSurface
                                : scheme.onSurfaceVariant,
                          ),
                          const SizedBox(height: 3),
                          SizedBox(
                            width: double.infinity,
                            child: Text(
                              label,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: OmniType.micro.copyWith(
                                fontSize: 11.5,
                                height: 1.2,
                                fontWeight: selected
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                                color: scheme.onSurface,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (dot)
                      const Positioned(
                        top: 6,
                        right: 16,
                        child: OmniUnreadDot(excludeSemantics: true),
                      ),
                    if (web)
                      Positioned(
                        top: 5,
                        right: 6,
                        child: Icon(
                          LucideIcons.arrowUpRight,
                          size: OmniIconSize.xs,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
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

/// Tiêu đề cột trang: tên nhóm / "Gần đây" / "Ứng dụng".
class _PaneTitle extends StatelessWidget {
  const _PaneTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      OmniSpacing.xs,
      0,
      OmniSpacing.xs,
      OmniSpacing.sm,
    ),
    child: Semantics(
      header: true,
      child: Text(
        text,
        style: OmniType.title.copyWith(
          fontSize: 22,
          fontWeight: FontWeight.w700,
          color: Theme.of(context).colorScheme.onSurface,
        ),
      ),
    ),
  );
}

/// Dòng cột trang: 48 (hai dòng 56), bo 10; trang đang xem nền xám + chữ đậm.
/// Mục chỉ có trên web: dòng phụ "Mở trên web" + ↗.
class _PaneRow extends StatelessWidget {
  const _PaneRow({
    super.key,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.leading,
    this.selected = false,
    this.web = false,
    this.dot = false,
  });

  final String title;
  final String? subtitle;
  final Widget? leading;
  final bool selected;
  final bool web;
  final bool dot;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final sub = subtitle ?? (web ? 'Mở trên web' : null);
    return Semantics(
      button: true,
      selected: selected,
      label: [title, ?sub].join(', '),
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 1),
        child: Material(
          color: selected ? scheme.surfaceContainerHighest : Colors.transparent,
          borderRadius: BorderRadius.circular(OmniRadius.lg),
          child: InkWell(
            borderRadius: BorderRadius.circular(OmniRadius.lg),
            onTap: () {
              HapticFeedback.selectionClick();
              onTap();
            },
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: sub == null ? 48 : 56),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: OmniSpacing.md,
                  vertical: OmniSpacing.xs + 2,
                ),
                child: Row(
                  children: [
                    if (leading case final leading?) ...[
                      leading,
                      const SizedBox(width: OmniSpacing.sm + 2),
                    ],
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: OmniType.body.copyWith(
                              fontSize: 16,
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
                              style: OmniType.caption.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (dot) ...[
                      const SizedBox(width: OmniSpacing.sm),
                      const OmniUnreadDot(ring: false, excludeSemantics: true),
                    ],
                    if (web) ...[
                      const SizedBox(width: OmniSpacing.sm),
                      Icon(
                        LucideIcons.externalLink,
                        size: OmniIconSize.md,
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

/// Nhóm "Gần đây": ô màu nhỏ của ứng dụng + tên màn, tên ứng dụng xám bên
/// phải.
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
