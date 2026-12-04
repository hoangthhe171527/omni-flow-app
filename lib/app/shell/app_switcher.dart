import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../design/components/components.dart';
import '../../design/platform/omni_motion_scope.dart';
import '../../design/tokens/tokens.dart';
import '../apps/app_shell_layout.dart';
import '../apps/app_visuals.dart';
import '../apps/recent_screens.dart';

/// Chuyển nhanh ứng dụng / chức năng (duyệt 01/12/2026, artifact
/// `chuyen-nhanh.html` tab App): ngăn chức năng mở từ nút ứng dụng ở thanh
/// trên (hoặc vuốt từ mép trái trên iOS), và sheet "Chọn ứng dụng" khi nhấn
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

/// Nội dung ngăn chức năng.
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

  /// Lối tắt Bàn làm việc + Nhắn tin đầu ngăn (thanh tab ẩn, duyệt
  /// 04/12/2026) — trước đây là tab của Bàn làm việc.
  final bool shortcuts;

  /// Route của Bàn làm việc đưa lên lối tắt.
  static const shortcutRoutes = ['dashboard.home', 'chat.list'];

  /// Bề ngang ngăn so với màn (artifact: ~75%), tối đa [maxWidth].
  static const double widthFactor = .75;
  static const double maxWidth = 360;

  @override
  ConsumerState<AppDrawerPanel> createState() => _AppDrawerPanelState();
}

class _AppDrawerPanelState extends ConsumerState<AppDrawerPanel> {
  /// Ứng dụng ngăn đang liệt kê chức năng — đổi khi chọn ô trong lưới.
  late String _shown = widget.currentApp;
  bool _grid = false;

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
    final scheme = Theme.of(context).colorScheme;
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
    final isCurrent = app.key == widget.currentApp;
    final route = widget.currentRoute;
    String? watching;
    if (isCurrent) {
      for (final i in app.all) {
        if (i.entry.routeName == route) watching = i.entry.label;
      }
    }
    final recents = visibleRecents(
      layout: layout,
      recents: ref.watch(recentScreensProvider),
      currentRoute: route,
      limit: _grid ? 2 : recentShown,
    );

    final children = <Widget>[
      // ✕ đầu ngăn, bên trái (như sheet, D18).
      Align(
        alignment: Alignment.centerLeft,
        child: OmniSheetCloseButton(
          key: const ValueKey('app-drawer-close'),
          onPressed: _close,
        ),
      ),
      OmniGroupSection(
        children: [
          _AppCardRow(
            app: app,
            watching: watching,
            onTap: () => _then(() => widget.actions.openApp(app)),
          ),
          if (multi)
            Semantics(
              expanded: _grid,
              child: OmniGroupRow(
                key: const ValueKey('app-drawer-switch'),
                title: _grid ? 'Ẩn ứng dụng' : 'Đổi ứng dụng',
                icon: LucideIcons.layoutGrid,
                accent: true,
                trailing: Icon(
                  _grid ? LucideIcons.chevronUp : LucideIcons.chevronDown,
                  size: OmniIconSize.md,
                  color: scheme.primary,
                ),
                onTap: () => setState(() => _grid = !_grid),
              ),
            ),
        ],
      ),
      if (_shortcuts(layout, app) case final rows? when !_grid)
        OmniGroupSection(
          key: const ValueKey('app-drawer-shortcuts'),
          children: rows,
        ),
      if (_grid) ...[
        const OmniGroupHeader(title: 'Ứng dụng'),
        _AppGrid(
          apps: layout.entries,
          current: widget.currentApp,
          columns: 3,
          onPick: (picked) => setState(() {
            _shown = picked.key;
            _grid = false;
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
      ] else ...[
        OmniGroupSection(
          title: 'Chức năng',
          children: [
            for (final item in app.items) _featureRow(app, item, route),
          ],
        ),
        if (app.reports.isNotEmpty)
          OmniGroupSection(
            title: 'Báo cáo',
            children: [
              for (final item in app.reports) _featureRow(app, item, route),
            ],
          ),
      ],
      if (recents.isNotEmpty)
        _RecentGroup(
          recents: recents,
          onPick: (a, item) => _then(() => widget.actions.openItem(a, item)),
        ),
    ];

    final panel = Material(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: SizedBox(
        width: width,
        height: double.infinity,
        child: SafeArea(
          right: false,
          child: ListView.separated(
            padding: const EdgeInsets.fromLTRB(
              OmniSpacing.sm,
              OmniSpacing.xs,
              OmniSpacing.md,
              OmniSpacing.xxl,
            ),
            itemCount: children.length,
            separatorBuilder: (_, i) => SizedBox(
              // Đầu nhóm "Ứng dụng" dính lưới; nhóm khác cách nhau như trang.
              height: _grid && i == 2 ? 0 : OmniGroupSection.gap,
            ),
            itemBuilder: (_, i) => children[i],
          ),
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

  /// Dòng lối tắt của Bàn làm việc; null khi không bật hoặc đang ở chính Bàn
  /// làm việc (mục đã có trong "Chức năng").
  List<Widget>? _shortcuts(AppShellLayout layout, ShellApp shown) {
    if (!widget.shortcuts || shown.key == homeAppKey) return null;
    final home = layout.byKey(homeAppKey);
    if (home == null) return null;
    final rows = [
      for (final route in AppDrawerPanel.shortcutRoutes)
        for (final item in home.all)
          if (item.entry.routeName == route)
            _featureRow(home, item, widget.currentRoute),
    ];
    return rows.isEmpty ? null : rows;
  }

  /// Chấm đỏ cuối dòng khi mục có huy hiệu (thay chấm trên thanh tab).
  Widget? _dot(ShellItem item) {
    final badge = item.entry.badge;
    if (badge == null || ref.watch(badge) <= 0) return null;
    return const OmniUnreadDot(ring: false, excludeSemantics: true);
  }

  Widget _featureRow(ShellApp app, ShellItem item, String? route) {
    final entry = item.entry;
    if (item.isWeb) {
      return OmniGroupRow(
        key: ValueKey('app-drawer-item-${item.key}'),
        title: entry.label,
        subtitle: 'Mở trên web',
        icon: entry.icon,
        semanticsLabel: '${entry.label}, mở trên web',
        trailing: Icon(
          LucideIcons.externalLink,
          size: OmniIconSize.md,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
        chevron: false,
        onTap: () => _then(() => widget.actions.openItem(app, item)),
      );
    }
    final selected = entry.routeName == route;
    return OmniGroupRow(
      key: ValueKey('app-drawer-item-${item.key}'),
      title: entry.label,
      icon: entry.icon,
      selected: selected,
      trailing: _dot(item),
      chevron: false,
      onTap: selected
          ? _close
          : () => _then(() => widget.actions.openItem(app, item)),
    );
  }
}

/// Dòng đầu thẻ ứng dụng: ô màu 46, "Kho ›", "Đang xem: Tồn kho". Chạm về
/// trang đầu của ứng dụng.
class _AppCardRow extends StatelessWidget {
  const _AppCardRow({required this.app, required this.watching, this.onTap});

  final ShellApp app;
  final String? watching;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final watching = this.watching;
    return Semantics(
      button: true,
      label: watching == null
          ? '${app.name}, trang đầu'
          : '${app.name}, đang xem $watching',
      excludeSemantics: true,
      child: InkWell(
        key: const ValueKey('app-drawer-home'),
        onTap: onTap == null
            ? null
            : () {
                HapticFeedback.selectionClick();
                onTap!();
              },
        child: Padding(
          padding: const EdgeInsets.all(OmniSpacing.md + 2),
          child: Row(
            children: [
              AppSolidIcon(appKey: app.key, size: AppSolidIcon.card),
              const SizedBox(width: OmniSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            app.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: OmniType.navTitle.copyWith(
                              color: scheme.onSurface,
                            ),
                          ),
                        ),
                        const SizedBox(width: OmniSpacing.xxs),
                        Icon(
                          LucideIcons.chevronRight,
                          size: OmniIconSize.md,
                          color: scheme.onSurfaceVariant,
                        ),
                      ],
                    ),
                    if (watching != null)
                      Text(
                        'Đang xem: $watching',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: OmniType.caption.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
            ],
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
