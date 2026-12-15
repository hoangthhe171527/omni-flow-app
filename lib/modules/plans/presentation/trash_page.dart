import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/error/app_exception.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../tasks/tasks.dart';
import '../application/board_actions.dart';
import '../application/plans_providers.dart';
import '../domain/trashed_item.dart';

/// Thùng rác công việc của bảng [planId] (`GET /tasks/trashed?project_id`).
/// "Khôi phục" một chạm: việc về đúng nhóm việc cũ. API không có xoá hẳn —
/// thùng rác chỉ khôi phục (như web). Thùng rác dự án đã bỏ cùng mục Dự án
/// (15/12/2026).
class PlanTrashPage extends ConsumerStatefulWidget {
  const PlanTrashPage({super.key, required this.planId});

  final String planId;

  @override
  ConsumerState<PlanTrashPage> createState() => _PlanTrashPageState();
}

class _PlanTrashPageState extends ConsumerState<PlanTrashPage> {
  /// Dòng đang khôi phục (khoá nút, chống bấm hai lần).
  final _busy = <String>{};

  Future<void> _restore(TrashedItem item) async {
    if (!_busy.add(item.id)) return;
    setState(() {});
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(boardActionsProvider).restoreTask(widget.planId, item.id);
      showOmniToast(null, 'Đã khôi phục công việc', messenger: messenger);
    } on AppException catch (e) {
      showOmniToast(null, e.message, messenger: messenger);
    } finally {
      _busy.remove(item.id);
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final planId = widget.planId;
    final tasks = ref.watch(trashedTasksProvider(planId));
    final canWrite = ref.watch(taskAccessProvider).canUpdate;

    return Scaffold(
      appBar: const OmniAppBar(title: 'Thùng rác', showAccount: false),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          OmniSpacing.lg,
          OmniGroupSection.gap,
          OmniSpacing.lg,
          OmniSpacing.bottomSafe,
        ),
        children: [
          OmniAsyncView(
            value: tasks,
            loading: const OmniSkeletonBox(height: 160),
            onRetry: () => ref.invalidate(trashedTasksProvider(planId)),
            isEmpty: (list) => list.isEmpty,
            empty: const OmniEmptyState(
              icon: LucideIcons.trash2,
              title: 'Thùng rác trống.',
              compact: true,
              tone: OmniEmptyTone.neutral,
            ),
            data: (list) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                OmniGroupSection(
                  children: [
                    for (final item in list)
                      OmniGroupRow(
                        key: ValueKey('trash-row-${item.id}'),
                        icon: LucideIcons.trash2,
                        title: item.title,
                        subtitle: item.subtitle.isEmpty ? null : item.subtitle,
                        chevron: false,
                        trailing: canWrite
                            ? TextButton(
                                key: ValueKey('trash-restore-${item.id}'),
                                style: TextButton.styleFrom(
                                  minimumSize: const Size(44, 44),
                                ),
                                onPressed: _busy.contains(item.id)
                                    ? null
                                    : () => _restore(item),
                                child: const Text('Khôi phục'),
                              )
                            : null,
                      ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
                  child: Text(
                    'Khôi phục đưa việc về đúng nhóm việc cũ',
                    style: OmniType.caption.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
