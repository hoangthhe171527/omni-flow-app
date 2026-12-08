import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/domain/industry_vocabulary.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../../tasks/domain/task.dart';
import '../../application/plans_providers.dart';
import '../../domain/board_views.dart';
import '../widgets/board_task_card.dart';
import 'board_common.dart';

/// Phân đoạn Bảng › Kanban trên điện thoại (artifact viec-daco): MỘT nhóm việc
/// mỗi lúc — dải nhóm việc (số việc, khoá ở nhóm có Cổng chất lượng và cột
/// "Đã giao"), đầu cột "Tháo máy · 4 cây" + "n quá hạn", thẻ có nút "Chuyển
/// sang ›" 44 thay kéo-thả; chạm giữ thẻ mở menu nhanh (viec-the-nhanh).
class BoardKanbanView {
  const BoardKanbanView({
    required this.board,
    required this.selectedIndex,
    required this.onSelect,
    required this.onOpen,
    required this.canComplete,
    this.onMove,
    this.onQuickMenu,
    this.clock,
  });

  final BoardBuckets board;
  final int selectedIndex;
  final ValueChanged<int> onSelect;
  final ValueChanged<Task> onOpen;
  final bool canComplete;

  /// null = không chuyển được (chỉ xem / thiếu quyền).
  final ValueChanged<Task>? onMove;
  final void Function(Task task, Rect anchor)? onQuickMenu;
  final DateTime? clock;

  /// Dải nhóm việc (đặt dưới phân đoạn, ngoài vùng cuộn của cột).
  Widget strip() => OmniPillFilter(
    key: const Key('board-stage-strip'),
    semanticsLabel: 'Nhóm việc',
    padding: EdgeInsets.zero,
    index: selectedIndex,
    onChanged: onSelect,
    items: [
      for (var i = 0; i < board.columns.length; i++)
        OmniPillFilterItem(
          board.columns[i].name,
          key: ValueKey('board-stage-${board.columns[i].id}'),
          tally: board.countOf(i),
          leading:
              board.columns[i].isDelivered || board.columns[i].requiresChecklist
              ? const Icon(LucideIcons.lock)
              : null,
        ),
    ],
  );

  List<Widget> slivers(BuildContext context) {
    final i = selectedIndex.clamp(0, board.columns.length - 1);
    final section = board.columns[i];
    final tasks = board.buckets[i];
    final today = VnTime.today(clock);
    final overdue = tasks.where((t) => isBoardOverdue(t, today)).length;
    final units = tasks.isNotEmpty && tasks.every((t) => t.unit != null);
    final scheme = Theme.of(context).colorScheme;

    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 12, 4, 8),
          child: Row(
            children: [
              Expanded(
                child: Text.rich(
                  key: const Key('board-column-head'),
                  TextSpan(
                    children: [
                      TextSpan(
                        text: section.name,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      TextSpan(
                        text:
                            ' · ${tasks.length} ${units ? Vocab.unit : 'việc'}',
                      ),
                    ],
                  ),
                  style: OmniType.body.copyWith(color: scheme.onSurface),
                ),
              ),
              if (overdue > 0)
                OmniStatusLabel(
                  key: const Key('board-column-overdue'),
                  label: '$overdue quá hạn',
                  tone: OmniTone.danger,
                ),
            ],
          ),
        ),
      ),
      if (section.isDelivered)
        SliverToBoxAdapter(
          child: BoardHint(
            icon: LucideIcons.lock,
            text:
                'Theo Kho: việc tự vào đây khi ${Vocab.unit} được giao cho khách.',
          ),
        ),
      if (tasks.isEmpty)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text(
              'Chưa có việc trong nhóm này.',
              textAlign: TextAlign.center,
              style: OmniType.body.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
        )
      else
        SliverList.separated(
          itemCount: tasks.length,
          separatorBuilder: (_, _) => const SizedBox(height: 10),
          itemBuilder: (context, k) {
            final t = tasks[k];
            // Việc ở cột ảo "Đã giao" không chuyển được: nhóm đã lưu của nó
            // không đổi theo chỗ đang vẽ (như kéo-thả trên web).
            final movable =
                onMove != null && !section.isDelivered && !t.isLocked;
            return Builder(
              builder: (cardContext) => BoardTaskCard(
                key: ValueKey('board-card-${t.id}'),
                task: t,
                rise: false,
                canComplete: canComplete,
                onTap: () => onOpen(t),
                onLongPress: onQuickMenu == null || section.isDelivered
                    ? null
                    : () {
                        final anchor = boardAnchorOf(cardContext);
                        if (anchor != null) onQuickMenu!(t, anchor);
                      },
                action: movable
                    ? BoardCardButton(
                        key: ValueKey('board-move-${t.id}'),
                        label: 'Chuyển sang',
                        semanticsLabel: 'Chuyển ${boardTitle(t)} sang cột khác',
                        onPressed: () => onMove!(t),
                      )
                    : null,
              ),
            );
          },
        ),
    ];
  }
}
