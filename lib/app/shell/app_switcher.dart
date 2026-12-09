import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../design/components/components.dart';
import '../../design/platform/omni_motion_scope.dart';
import '../../core/utils/text_search.dart';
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

/// Mở ngăn chức năng (86% bề ngang, nền đặc, lớp tối). Đóng: vuốt sang trái,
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

/// Nội dung ngăn chức năng: MỘT CỘT (duyệt 09/12/2026, artifact "Menu một
/// cột" — thay ngăn hai cột 05/12 vì chạm nhóm mới thấy trang, dễ loạn).
///
/// - Đầu ngăn: ô màu + tên ứng dụng ⇅ (chạm mở menu đổi ứng dụng neo dưới nó;
///   chỉ một ứng dụng thì chạm là về trang đầu), ✕ bên phải.
/// - Ô "Tìm trong <ứng dụng>" khi ứng dụng có trên [searchFrom] − 1 mục: lọc
///   theo tên trang, bỏ dấu; kết quả kèm tên nhóm bên phải.
/// - Mọi trang hiện sẵn, nhóm của [railEntriesOf] thành tiêu đề, luôn mở;
///   chạm là mở. Mở ngăn cuộn tới trang đang xem (nền xám + chữ đậm).
/// - Nhắn tin ghim đáy. Không còn "Gần đây" trong ngăn.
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

  /// Nhắn tin ghim đáy (thanh tab ẩn, duyệt 04/12/2026) — trước đây là tab
  /// của Bàn làm việc.
  final bool shortcuts;

  /// Route của Bàn làm việc ghim đáy ngăn.
  static const shortcutRoutes = ['chat.list'];

  /// Bề ngang ngăn so với màn (artifact: 86%), tối đa [maxWidth].
  static const double widthFactor = .86;
  static const double maxWidth = 420;

  /// Ứng dụng có từ bấy nhiêu trang trở lên thì có ô tìm (câu chốt 2:
  /// "trên 12 mục").
  static const int searchFrom = 13;

  @override
  ConsumerState<AppDrawerPanel> createState() => _AppDrawerPanelState();
}

/// Một thẻ của ngăn: tiêu đề nhóm (null = thẻ không tiêu đề) + các trang.
typedef _Section = ({String? title, String? groupId, List<ShellItem> items});

class _AppDrawerPanelState extends ConsumerState<AppDrawerPanel> {
  /// Ứng dụng ngăn đang liệt kê — đổi khi chọn trong menu đổi ứng dụng.
  late String _shown = widget.currentApp;
  String _query = '';

  /// Dòng trang đang xem — cuộn tới nó khi mở ngăn.
  final _currentRow = GlobalKey();
  final _switchKey = GlobalKey();

  /// Đang vuốt sang trái để đóng (≤ 0).
  double _drag = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final row = _currentRow.currentContext;
      if (row == null || !mounted) return;
      // Chỉ cuộn khi trang đang xem bị khuất dưới đáy: còn trong màn thì giữ
      // đầu danh sách (tiêu đề nhóm đầu không bị che).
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
    final sections = _sectionsOf(railEntriesOf(app));
    final count = sections.fold(0, (n, s) => n + s.items.length);
    final searchable = count >= AppDrawerPanel.searchFrom;
    final query = searchable ? _query.trim() : '';
    final pinned = _pinned(layout, app);
    final scheme = Theme.of(context).colorScheme;

    final header = Padding(
      padding: const EdgeInsets.fromLTRB(
        OmniSpacing.md,
        OmniSpacing.sm,
        OmniSpacing.md,
        OmniSpacing.sm,
      ),
      child: Row(
        children: [
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: _AppButton(
                key: _switchKey,
                app: app,
                multi: multi,
                onTap: multi
                    ? () => _openSwitch(layout, app)
                    : () => _then(() => widget.actions.openApp(app)),
              ),
            ),
          ),
          const SizedBox(width: OmniSpacing.sm),
          OmniSheetCloseButton(
            key: const ValueKey('app-drawer-close'),
            onPressed: _close,
          ),
        ],
      ),
    );

    final list = ListView(
      key: const ValueKey('app-drawer-list'),
      padding: const EdgeInsets.fromLTRB(
        OmniSpacing.md,
        0,
        OmniSpacing.md,
        OmniSpacing.lg,
      ),
      children: query.isEmpty
          ? [
              for (final s in sections)
                Padding(
                  key: s.groupId == null
                      ? null
                      : ValueKey('app-drawer-group-${s.groupId}'),
                  padding: EdgeInsets.only(
                    top: s.title == null ? OmniSpacing.lg : OmniSpacing.xs,
                  ),
                  child: OmniGroupSection(
                    title: s.title,
                    dividerIndent: _DrawerRow.dividerIndent,
                    children: [
                      for (final item in s.items) _row(app, item, route),
                    ],
                  ),
                ),
            ]
          : _results(app, sections, route, query),
    );

    final panel = Material(
      color: Theme.of(context).scaffoldBackgroundColor,
      // Bóng mép phải (artifact: 8px 0 30px): ngăn tách khỏi màn dưới lớp tối.
      elevation: 16,
      shadowColor: Colors.black,
      child: SizedBox(
        width: width,
        height: double.infinity,
        child: SafeArea(
          right: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              header,
              if (searchable)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    OmniSpacing.md,
                    0,
                    OmniSpacing.md,
                    OmniSpacing.xs,
                  ),
                  child: OmniSearchField(
                    // Đổi ứng dụng: ô tìm mới, chữ cũ không theo sang.
                    key: ValueKey('app-drawer-search-${app.key}'),
                    fieldKey: const ValueKey('app-drawer-search'),
                    hint: 'Tìm trong ${app.name}',
                    debounce: Duration.zero,
                    onChanged: (v) => setState(() => _query = v),
                  ),
                ),
              Expanded(child: list),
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
                      OmniSpacing.sm,
                    ),
                    child: OmniGroupSection(children: [pinned]),
                  ),
                ),
            ],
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

  /// Gom ô của [railEntriesOf] thành thẻ: nhóm (và ô lẻ có tên nhóm) mỗi cái
  /// một thẻ có tiêu đề; ô lẻ không nhóm liền nhau chung một thẻ không tiêu
  /// đề; ô có vạch kẻ (Báo cáo, Cài đặt công việc) mở thẻ mới.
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

  List<Widget> _results(
    ShellApp app,
    List<_Section> sections,
    String? route,
    String query,
  ) {
    final rows = [
      for (final s in sections)
        for (final item in s.items)
          if (matchesQuery(
            label: item.entry.label,
            subtitle: null,
            query: query,
          ))
            _row(app, item, route, group: s.title),
    ];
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
      const SizedBox(height: OmniSpacing.md),
      OmniGroupSection(dividerIndent: _DrawerRow.dividerIndent, children: rows),
    ];
  }

  Widget _row(ShellApp app, ShellItem item, String? route, {String? group}) {
    final current = !item.isWeb && item.entry.routeName == route;
    return KeyedSubtree(
      key: current ? _currentRow : null,
      child: _DrawerRow(
        key: ValueKey('app-drawer-item-${item.key}'),
        title: item.entry.label,
        icon: item.entry.icon,
        group: group,
        selected: current,
        web: item.isWeb,
        dot: _hasDot([item]),
        onTap: () => _open(app, item, route),
      ),
    );
  }

  /// Menu đổi ứng dụng neo dưới nút ứng dụng: mọi ứng dụng (✓ ứng dụng ngăn
  /// đang liệt kê) + "Tất cả ứng dụng". Chọn một ứng dụng: ngăn đổi sang
  /// trang của nó, chưa rời màn đang xem.
  Future<void> _openSwitch(AppShellLayout layout, ShellApp shown) async {
    final box = _switchKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) return;
    final anchor = box.localToGlobal(Offset.zero) & box.size;
    final scheme = Theme.of(context).colorScheme;
    final picked = await showOmniAnchoredMenu<Object>(
      context: context,
      anchor: anchor,
      width: 260,
      menuKey: const ValueKey('app-switch-menu'),
      semanticsLabel: 'Đổi ứng dụng',
      builder: (menu) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final a in layout.entries)
            Semantics(
              selected: a.key == shown.key,
              child: OmniAnchoredMenuItem(
                key: ValueKey('app-switch-tile-${a.key}'),
                leading: AppSolidIcon(appKey: a.key, size: AppSolidIcon.mini),
                label: a.name,
                trailing: a.key == shown.key
                    ? Icon(
                        LucideIcons.check,
                        size: OmniIconSize.md,
                        color: scheme.onSurface,
                      )
                    : null,
                onTap: () => Navigator.of(menu).pop(a),
              ),
            ),
          OmniAnchoredMenuItem(
            key: const ValueKey('app-drawer-all-apps'),
            icon: LucideIcons.layoutGrid,
            label: 'Tất cả ứng dụng',
            divider: true,
            trailing: Icon(
              LucideIcons.chevronRight,
              size: OmniIconSize.sm,
              color: scheme.onSurfaceVariant,
            ),
            onTap: () => Navigator.of(menu).pop(_allApps),
          ),
        ],
      ),
    );
    if (!mounted || picked == null) return;
    if (identical(picked, _allApps)) {
      _then(widget.actions.openAllApps);
      return;
    }
    if (picked is ShellApp && picked.key != _shown) {
      setState(() {
        _shown = picked.key;
        _query = '';
      });
    }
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

  /// Dòng ghim đáy ngăn (Nhắn tin); null khi không bật hoặc đang ở chính Bàn
  /// làm việc (mục đã có trong danh sách).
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
          dot: _hasDot([item]),
          onTap: () => _open(home, item, widget.currentRoute),
        );
      }
    }
    return null;
  }
}

/// Giá trị menu đổi ứng dụng cho "Tất cả ứng dụng".
final _allApps = Object();

/// Nút đầu ngăn: ô màu ứng dụng + tên + ⇅ (nhiều ứng dụng).
class _AppButton extends StatelessWidget {
  const _AppButton({
    super.key,
    required this.app,
    required this.multi,
    required this.onTap,
  });

  final ShellApp app;
  final bool multi;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: multi ? '${app.name}, đổi ứng dụng' : '${app.name}, trang đầu',
      excludeSemantics: true,
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(OmniRadius.lg),
        child: InkWell(
          key: ValueKey(multi ? 'app-drawer-switch' : 'app-drawer-home'),
          borderRadius: BorderRadius.circular(OmniRadius.lg),
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                OmniSpacing.xs,
                OmniSpacing.xs,
                OmniSpacing.sm,
                OmniSpacing.xs,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AppSolidIcon(appKey: app.key, size: AppSolidIcon.lead),
                  const SizedBox(width: OmniSpacing.sm + 2),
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
                  if (multi) ...[
                    const SizedBox(width: OmniSpacing.xs),
                    Icon(
                      LucideIcons.chevronsUpDown,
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
    );
  }
}

/// Dòng trang của ngăn: icon 20 + tên (≤ 2 dòng) + chấm / tên nhóm (khi tìm)
/// / ↗ (mục chỉ có trên web). Trang đang xem: nền xám + chữ đậm (đang chọn là
/// mực, không màu nhấn).
class _DrawerRow extends StatelessWidget {
  const _DrawerRow({
    super.key,
    required this.title,
    required this.icon,
    required this.onTap,
    this.group,
    this.selected = false,
    this.web = false,
    this.dot = false,
  });

  /// Vạch ngăn thụt tới chữ: đệm 14 + icon 20 + khe 12.
  static const double dividerIndent = 46;

  final String title;
  final IconData icon;
  final String? group;
  final bool selected;
  final bool web;
  final bool dot;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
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
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Row(
                children: [
                  Icon(
                    icon,
                    size: OmniIconSize.lg,
                    color: selected
                        ? scheme.onSurface
                        : scheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: OmniSpacing.md),
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: OmniType.switcherItem.copyWith(
                        fontWeight: selected
                            ? FontWeight.w600
                            : FontWeight.w400,
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                  if (group != null) ...[
                    const SizedBox(width: OmniSpacing.sm),
                    Text(
                      group!,
                      maxLines: 1,
                      style: OmniType.caption.copyWith(
                        color: scheme.onSurfaceVariant,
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
