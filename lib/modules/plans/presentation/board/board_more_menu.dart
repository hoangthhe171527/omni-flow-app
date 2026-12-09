import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../domain/board_views.dart';

/// Việc chọn trong menu ⋮ của bảng.
enum BoardMoreAction { filter, search, columns, sort, layout, project }

/// Kết quả của [showBoardMoreMenu]: đổi kiểu xem, hoặc một việc.
sealed class BoardMoreChoice {
  const BoardMoreChoice();
}

final class BoardMoreView extends BoardMoreChoice {
  const BoardMoreView(this.view);
  final BoardView view;
}

final class BoardMorePick extends BoardMoreChoice {
  const BoardMorePick(this.action);
  final BoardMoreAction action;
}

IconData boardViewIcon(BoardView v) => switch (v) {
  BoardView.board => LucideIcons.squareKanban,
  BoardView.calendar => LucideIcons.calendarDays,
  BoardView.overview => LucideIcons.chartColumn,
};

/// Menu ⋮ của bảng (duyệt 09/12/2026, artifact "Bảng Đàn cơ"): đầu menu ba ô
/// kiểu xem Bảng · Lịch · Tổng quan; rồi Lọc việc (số điều kiện), Tìm việc,
/// Xem tất cả nhóm (Kanban), Sắp xếp (Bảng biểu), Xếp thẻ theo; cuối cùng
/// Tuỳ chọn dự án… (sheet dự án có sẵn).
Future<BoardMoreChoice?> showBoardMoreMenu(
  BuildContext context, {
  required Rect anchor,
  required BoardView view,
  required BoardLayout layout,
  required int filterCount,
  required bool showColumns,
  required bool showSort,
}) => showOmniAnchoredMenu<BoardMoreChoice>(
  context: context,
  anchor: anchor,
  width: 268,
  menuKey: const Key('board-more-menu'),
  semanticsLabel: 'Tuỳ chọn bảng',
  builder: (menu) {
    void pick(BoardMoreChoice c) => Navigator.of(menu).pop(c);
    final scheme = Theme.of(menu).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.all(OmniSpacing.sm + 2),
          child: Row(
            children: [
              for (final v in BoardView.values) ...[
                if (v.index > 0) const SizedBox(width: OmniSpacing.xs + 2),
                Expanded(
                  child: _ViewTile(
                    key: Key('board-view-${v.name}'),
                    view: v,
                    selected: v == view,
                    onTap: () => pick(BoardMoreView(v)),
                  ),
                ),
              ],
            ],
          ),
        ),
        OmniAnchoredMenuItem(
          key: const Key('board-more-filter'),
          icon: LucideIcons.slidersHorizontal,
          label: 'Lọc việc',
          divider: true,
          trailing: filterCount == 0
              ? null
              : Text(
                  '$filterCount',
                  style: OmniType.bodyStrong.copyWith(
                    color: scheme.onSurface,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
          onTap: () => pick(const BoardMorePick(BoardMoreAction.filter)),
        ),
        OmniAnchoredMenuItem(
          key: const Key('board-more-search'),
          icon: LucideIcons.search,
          label: 'Tìm việc',
          divider: true,
          onTap: () => pick(const BoardMorePick(BoardMoreAction.search)),
        ),
        if (showColumns)
          OmniAnchoredMenuItem(
            key: const Key('board-more-columns'),
            icon: LucideIcons.layoutGrid,
            label: 'Xem tất cả nhóm',
            divider: true,
            onTap: () => pick(const BoardMorePick(BoardMoreAction.columns)),
          ),
        if (showSort)
          OmniAnchoredMenuItem(
            key: const Key('board-more-sort'),
            icon: LucideIcons.arrowUpDown,
            label: 'Sắp xếp',
            divider: true,
            onTap: () => pick(const BoardMorePick(BoardMoreAction.sort)),
          ),
        if (view == BoardView.board)
          OmniAnchoredMenuItem(
            key: const Key('board-more-layout'),
            icon: LucideIcons.layers,
            label: 'Xếp thẻ theo',
            divider: true,
            trailing: Text(
              layout.label,
              style: OmniType.body.copyWith(color: scheme.onSurfaceVariant),
            ),
            onTap: () => pick(const BoardMorePick(BoardMoreAction.layout)),
          ),
        Container(
          height: OmniSpacing.sm,
          color: scheme.onSurface.withValues(alpha: .05),
        ),
        OmniAnchoredMenuItem(
          key: const Key('board-more-project'),
          icon: LucideIcons.settings,
          label: 'Tuỳ chọn dự án…',
          onTap: () => pick(const BoardMorePick(BoardMoreAction.project)),
        ),
      ],
    );
  },
);

/// Ô kiểu xem trong menu ⋮: icon trên, nhãn dưới; ô đang chọn đặc mực (D12).
class _ViewTile extends StatelessWidget {
  const _ViewTile({
    super.key,
    required this.view,
    required this.selected,
    required this.onTap,
  });

  final BoardView view;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fg = selected ? scheme.surface : scheme.onSurface;
    return Semantics(
      button: true,
      selected: selected,
      label: 'Kiểu xem ${view.label}',
      excludeSemantics: true,
      child: Material(
        color: selected
            ? scheme.onSurface
            : scheme.onSurface.withValues(alpha: .06),
        borderRadius: OmniRadius.lgAll,
        child: InkWell(
          borderRadius: OmniRadius.lgAll,
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(boardViewIcon(view), size: OmniIconSize.lg, color: fg),
                const SizedBox(height: OmniSpacing.xs),
                Text(
                  view.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: OmniType.caption.copyWith(
                    color: fg,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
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
