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
          curve: OmniCurves.sheet,
          reverseCurve: Curves.easeInCubic,
        );
        return FadeTransition(
          opacity: curved,
          child: SlideTransition(
            position: Tween(
              begin: const Offset(0, 0.92),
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

  /// Nhóm đang chọn khi ứng dụng có nhiều nhóm (> 8 mục & ≥ 3 nhóm).
  String? _selectedGroupId;

  bool _searchOpen = false;
  String _query = '';

  /// Đang vuốt xuống để đóng (≥ 0).
  double _dragY = 0;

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
      _selectedGroupId = null;
      _searchOpen = false;
      _query = '';
    });
  }

  void _selectGroup(String id) {
    HapticFeedback.selectionClick();
    if (_selectedGroupId == id) return;
    setState(() => _selectedGroupId = id);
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
    final screen = MediaQuery.sizeOf(context);
    final width = math.min(screen.width - 16, AppDrawerPanel.maxWidth);
    final app = layout == null
        ? null
        : layout.byKey(_shown) ?? layout.byKey(widget.currentApp);
    if (layout == null || app == null) return const SizedBox.shrink();

    final entries = layout.entries;
    final multi = entries.length > 1;
    final route = app.key == widget.currentApp ? widget.currentRoute : null;
    final sections = _sectionsOf(railEntriesOf(app));
    final count = sections.fold(0, (n, s) => n + s.items.length);
    final useGroupTabs = !_searchOpen && sections.length >= 3 && count > 8;
    final activeGroupId = useGroupTabs
        ? _resolveGroupId(sections, route)
        : null;
    final visibleSections = useGroupTabs && activeGroupId != null
        ? sections.where((s) => _sectionId(s) == activeGroupId).toList()
        : sections;

    final query = _searchOpen ? _query.trim() : '';
    final pinned = _pinnedItem(layout, app);
    final scheme = Theme.of(context).colorScheme;
    final tenantName = ref.watch(sessionProvider.select((s) => s.tenant?.name));

    final header = Padding(
      padding: const EdgeInsets.fromLTRB(
        OmniSpacing.lg,
        OmniSpacing.sm,
        OmniSpacing.md,
        OmniSpacing.sm,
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
              child: Row(
                children: [
                  AppSolidIcon(appKey: app.key, size: 36),
                  const SizedBox(width: OmniSpacing.sm + 2),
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
                              ? 'Khắp ${entries.length} ứng dụng'
                              : '$count chức năng · 1 chạm',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: OmniType.micro.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(width: OmniSpacing.xs),
          _CircleToolButton(
            key: const ValueKey('app-drawer-search-toggle'),
            icon: _searchOpen ? LucideIcons.x : LucideIcons.search,
            selected: _searchOpen,
            label: _searchOpen ? 'Đóng tìm kiếm' : 'Tìm chức năng',
            onTap: _toggleSearch,
          ),
          const SizedBox(width: OmniSpacing.xs + 2),
          OmniSheetCloseButton(
            key: const ValueKey('app-drawer-close'),
            onPressed: _close,
          ),
        ],
      ),
    );

    final Widget bodyContent;
    if (_searchOpen) {
      final hits = query.isEmpty
          ? const <({ShellApp app, ShellItem item, String? group})>[]
          : _crossAppHits(layout, multi, query);
      bodyContent = Padding(
        padding: const EdgeInsets.fromLTRB(
          OmniSpacing.lg,
          0,
          OmniSpacing.lg,
          OmniSpacing.md,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            OmniSearchField(
              key: const ValueKey('app-drawer-search-box'),
              fieldKey: const ValueKey('app-drawer-search'),
              hint: multi
                  ? 'Tìm nhanh trong mọi ứng dụng…'
                  : 'Tìm trong ${app.name}',
              debounce: Duration.zero,
              autofocus: true,
              onChanged: (v) => setState(() => _query = v),
            ),
            const SizedBox(height: OmniSpacing.md),
            if (query.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: OmniSpacing.lg),
                child: Text(
                  'Gõ tên chức năng cần mở…',
                  textAlign: TextAlign.center,
                  style: OmniType.bodySm.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              )
            else if (hits.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: OmniSpacing.lg),
                child: Text(
                  'Không thấy chức năng',
                  key: const ValueKey('app-drawer-no-result'),
                  textAlign: TextAlign.center,
                  style: OmniType.body.copyWith(color: scheme.onSurfaceVariant),
                ),
              )
            else
              _BentoTwoColGrid(
                tiles: [
                  for (final hit in hits.take(8))
                    _tile(
                      hit.app,
                      hit.item,
                      hit.app.key == widget.currentApp
                          ? widget.currentRoute
                          : null,
                      group: hit.group,
                    ),
                ],
              ),
          ],
        ),
      );
    } else {
      bodyContent = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (useGroupTabs)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                OmniSpacing.lg,
                0,
                OmniSpacing.lg,
                OmniSpacing.sm + 2,
              ),
              child: _GroupPillBar(
                sections: sections,
                activeId: activeGroupId!,
                onSelect: _selectGroup,
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              OmniSpacing.lg,
              0,
              OmniSpacing.lg,
              OmniSpacing.md,
            ),
            child: AnimatedSwitcher(
              duration: OmniMotion.of(context).fast,
              switchInCurve: OmniCurves.sheet,
              child: Column(
                key: ValueKey('bento-${app.key}-${activeGroupId ?? 'all'}'),
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < visibleSections.length; i++) ...[
                    if (i > 0) const SizedBox(height: OmniSpacing.sm + 2),
                    _BentoSection(
                      key: visibleSections[i].groupId == null
                          ? null
                          : ValueKey(
                              'app-drawer-group-${visibleSections[i].groupId}',
                            ),
                      title: useGroupTabs ? null : visibleSections[i].title,
                      tiles: [
                        for (final item in visibleSections[i].items)
                          _tile(app, item, route),
                      ],
                    ),
                  ],
                  if (pinned != null) ...[
                    const SizedBox(height: OmniSpacing.sm + 2),
                    _tile(pinned.$1, pinned.$2, widget.currentRoute),
                  ],
                ],
              ),
            ),
          ),
        ],
      );
    }

    final card = Material(
      color: scheme.surface,
      elevation: 18,
      shadowColor: Colors.black.withValues(alpha: 0.36),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(OmniRadius.xxl - 2),
        side: BorderSide(
          color: scheme.outlineVariant.withValues(alpha: 0.7),
          width: 0.5,
        ),
      ),
      child: SizedBox(
        width: width,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Tay nắm kéo xuống chuẩn iOS Bottom Sheet.
            Center(
              child: Container(
                width: 36,
                height: 4.5,
                margin: const EdgeInsets.only(top: OmniSpacing.sm, bottom: 2),
                decoration: BoxDecoration(
                  color: scheme.outlineVariant,
                  borderRadius: BorderRadius.circular(OmniRadius.pill),
                ),
              ),
            ),
            header,
            Flexible(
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
            if (multi)
              _BentoAppDock(
                entries: entries,
                activeKey: _searchOpen ? null : app.key,
                tenantName: tenantName ?? 'Viomni',
                hasAlert: (a) => _hasDot(a.all),
                onPickApp: _selectApp,
                onOpenAllApps: () => _then(widget.actions.openAllApps),
              ),
          ],
        ),
      ),
    );

    return Align(
      alignment: Alignment.bottomCenter,
      child: SafeArea(
        minimum: const EdgeInsets.fromLTRB(8, 12, 8, 10),
        child: Semantics(
          scopesRoute: true,
          namesRoute: true,
          explicitChildNodes: true,
          label: 'Ngăn ứng dụng ${app.name}',
          child: GestureDetector(
            key: const ValueKey('app-drawer'),
            onVerticalDragUpdate: (d) =>
                setState(() => _dragY = math.max(0, _dragY + d.delta.dy)),
            onVerticalDragEnd: (d) {
              final fling = (d.primaryVelocity ?? 0) > 350;
              if (fling || _dragY > 110) {
                _close();
              } else {
                setState(() => _dragY = 0);
              }
            },
            child: Transform.translate(offset: Offset(0, _dragY), child: card),
          ),
        ),
      ),
    );
  }

  String _sectionId(_Section s) => s.groupId ?? s.title ?? '_default';

  String _resolveGroupId(List<_Section> sections, String? currentRoute) {
    if (_selectedGroupId != null &&
        sections.any((s) => _sectionId(s) == _selectedGroupId)) {
      return _selectedGroupId!;
    }
    if (currentRoute != null) {
      for (final s in sections) {
        if (s.items.any((i) => !i.isWeb && i.entry.routeName == currentRoute)) {
          return _sectionId(s);
        }
      }
    }
    return _sectionId(sections.first);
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

  Widget _tile(ShellApp app, ShellItem item, String? route, {String? group}) {
    final current = !item.isWeb && item.entry.routeName == route;
    return _BentoTile(
      key: ValueKey('app-drawer-item-${item.key}'),
      title: item.entry.label,
      icon: item.entry.icon,
      group: group,
      selected: current,
      web: item.isWeb,
      dot: _hasDot([item]),
      onTap: () => _open(app, item, route),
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

/// Nút icon tròn gọn ở đầu khoang (Tìm kiếm).
class _CircleToolButton extends StatelessWidget {
  const _CircleToolButton({
    super.key,
    required this.icon,
    required this.selected,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final bool selected;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: selected
            ? OmniColors.primaryFillOf(context)
            : scheme.surfaceContainerHighest,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 36,
            height: 36,
            child: Icon(
              icon,
              size: OmniIconSize.md,
              color: selected ? Colors.white : scheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}

/// Thanh chip lọc nhóm 1 hàng duy nhất cho ứng dụng nhiều nhóm (vd Kho).
class _GroupPillBar extends StatelessWidget {
  const _GroupPillBar({
    required this.sections,
    required this.activeId,
    required this.onSelect,
  });

  final List<_Section> sections;
  final String activeId;
  final ValueChanged<String> onSelect;

  String _shortGroupLabel(_Section s) {
    final raw = (s.title ?? 'Khác').trim();
    if (raw.startsWith('Dịch vụ')) return 'Dịch vụ';
    if (raw.startsWith('Báo cáo')) return 'Báo cáo';
    return raw;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (var i = 0; i < sections.length; i++) ...[
            if (i > 0) const SizedBox(width: OmniSpacing.xs + 2),
            Builder(
              builder: (context) {
                final s = sections[i];
                final id = s.groupId ?? s.title ?? '_default';
                final active = id == activeId;
                return Semantics(
                  button: true,
                  selected: active,
                  label: s.title ?? 'Nhóm',
                  excludeSemantics: true,
                  child: Material(
                    key: ValueKey('app-drawer-group-pill-$id'),
                    color: active
                        ? scheme.onSurface
                        : scheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(OmniRadius.pill),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(OmniRadius.pill),
                      onTap: () => onSelect(id),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: OmniSpacing.md,
                          vertical: OmniSpacing.xs + 2,
                        ),
                        child: Text(
                          _shortGroupLabel(s),
                          maxLines: 1,
                          style: OmniType.micro.copyWith(
                            fontWeight: FontWeight.w600,
                            color: active
                                ? scheme.surface
                                : scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}

/// Một nhóm trong lưới Bento: tiêu đề HOA mảnh + lưới 2 cột.
class _BentoSection extends StatelessWidget {
  const _BentoSection({super.key, this.title, required this.tiles});

  final String? title;
  final List<Widget> tiles;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title != null)
          Padding(
            padding: const EdgeInsets.only(
              left: OmniSpacing.xxs,
              bottom: OmniSpacing.xs + 2,
            ),
            child: Text(
              title!.toUpperCase(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: OmniType.micro.copyWith(
                fontWeight: FontWeight.w700,
                letterSpacing: 0.4,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        _BentoTwoColGrid(tiles: tiles),
      ],
    );
  }
}

/// Lưới 2 cột không cuộn; mục lẻ cuối cùng tự giãn 2 cột để không trống góc.
class _BentoTwoColGrid extends StatelessWidget {
  const _BentoTwoColGrid({required this.tiles});

  final List<Widget> tiles;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < tiles.length; i += 2) {
      if (i > 0) rows.add(const SizedBox(height: OmniSpacing.sm));
      final hasRight = i + 1 < tiles.length;
      rows.add(
        hasRight
            ? Row(
                children: [
                  Expanded(child: tiles[i]),
                  const SizedBox(width: OmniSpacing.sm),
                  Expanded(child: tiles[i + 1]),
                ],
              )
            : tiles[i],
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: rows,
    );
  }
}

/// Ô chức năng trong lưới Bento 2 cột (cao tối thiểu 46, vùng chạm đạt HIG).
class _BentoTile extends StatelessWidget {
  const _BentoTile({
    super.key,
    required this.title,
    required this.icon,
    required this.onTap,
    this.group,
    this.selected = false,
    this.web = false,
    this.dot = false,
  });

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
    final bg = selected
        ? scheme.primary.withValues(alpha: 0.14)
        : scheme.surfaceContainerLow;
    final borderColor = selected
        ? scheme.primary
        : scheme.outlineVariant.withValues(alpha: 0.7);
    final iconBg = selected
        ? OmniColors.primaryFillOf(context)
        : scheme.surfaceContainerHighest;
    final iconFg = selected ? Colors.white : scheme.onSurface;

    return Semantics(
      button: true,
      selected: selected,
      label: [title, ?group, if (web) 'mở trên web'].join(', '),
      excludeSemantics: true,
      child: Material(
        color: bg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(OmniRadius.lg),
          side: BorderSide(color: borderColor, width: selected ? 1 : 0.5),
        ),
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
                  Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: iconBg,
                      borderRadius: BorderRadius.circular(OmniRadius.sm + 2),
                    ),
                    child: Icon(icon, size: OmniIconSize.sm, color: iconFg),
                  ),
                  const SizedBox(width: OmniSpacing.sm),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: OmniType.bodySm.copyWith(
                            fontWeight: FontWeight.w600,
                            height: 1.2,
                            color: selected ? scheme.primary : scheme.onSurface,
                          ),
                        ),
                        if (group != null)
                          Text(
                            group!,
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
                      size: 7,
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
    );
  }
}

/// Khay chọn ứng dụng ghim sát đáy (vùng ngón cái): đủ tên 8 ứng dụng xếp 4×2.
class _BentoAppDock extends StatelessWidget {
  const _BentoAppDock({
    required this.entries,
    required this.activeKey,
    required this.tenantName,
    required this.hasAlert,
    required this.onPickApp,
    required this.onOpenAllApps,
  });

  final List<ShellApp> entries;
  final String? activeKey;
  final String tenantName;
  final bool Function(ShellApp app) hasAlert;
  final ValueChanged<String> onPickApp;
  final VoidCallback onOpenAllApps;

  static String _shortLabel(ShellApp app) {
    if (app.key == homeAppKey) return 'Bàn việc';
    return app.name;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final scaffoldBg = Theme.of(context).scaffoldBackgroundColor;
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final cols = scale > 1.35 ? 3 : 4;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: scaffoldBg,
        border: Border(
          top: BorderSide(color: scheme.outlineVariant, width: 0.5),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          OmniSpacing.md,
          OmniSpacing.sm + 2,
          OmniSpacing.md,
          OmniSpacing.md,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                OmniSpacing.xs,
                0,
                OmniSpacing.xs,
                OmniSpacing.sm,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      tenantName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: OmniType.micro.copyWith(
                        fontWeight: FontWeight.w700,
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                  InkWell(
                    key: const ValueKey('app-drawer-all-apps'),
                    borderRadius: BorderRadius.circular(OmniRadius.sm),
                    onTap: () {
                      HapticFeedback.selectionClick();
                      onOpenAllApps();
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: OmniSpacing.xs,
                        vertical: OmniSpacing.xxs,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'Tất cả ứng dụng',
                            style: OmniType.micro.copyWith(
                              fontWeight: FontWeight.w600,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(width: 2),
                          Icon(
                            LucideIcons.chevronRight,
                            size: OmniIconSize.xs,
                            color: scheme.onSurfaceVariant,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            LayoutBuilder(
              builder: (context, box) {
                final itemW = (box.maxWidth / cols).floorToDouble();
                return Wrap(
                  runSpacing: OmniSpacing.xs + 2,
                  children: [
                    for (final a in entries)
                      SizedBox(
                        width: itemW,
                        child: _DockAppTile(
                          app: a,
                          label: _shortLabel(a),
                          selected: a.key == activeKey,
                          alert: hasAlert(a),
                          onTap: () => onPickApp(a.key),
                        ),
                      ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _DockAppTile extends StatelessWidget {
  const _DockAppTile({
    required this.app,
    required this.label,
    required this.selected,
    required this.alert,
    required this.onTap,
  });

  final ShellApp app;
  final String label;
  final bool selected;
  final bool alert;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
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
          padding: const EdgeInsets.symmetric(
            horizontal: OmniSpacing.xxs,
            vertical: OmniSpacing.xs,
          ),
          decoration: BoxDecoration(
            color: selected ? scheme.surface : Colors.transparent,
            borderRadius: BorderRadius.circular(OmniRadius.lg),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  AppSolidIcon(appKey: app.key, size: 34, selected: selected),
                  if (alert)
                    const Positioned(
                      top: -1,
                      right: -1,
                      child: OmniUnreadDot(size: 9, excludeSemantics: true),
                    ),
                ],
              ),
              const SizedBox(height: OmniSpacing.xs),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: OmniType.micro.copyWith(
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? scheme.onSurface : scheme.onSurfaceVariant,
                ),
              ),
            ],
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
