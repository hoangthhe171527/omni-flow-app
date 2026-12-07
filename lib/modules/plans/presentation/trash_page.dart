import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/error/app_exception.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../tasks/application/tasks_providers.dart';
import '../application/board_actions.dart';
import '../application/plans_providers.dart';
import '../domain/trashed_item.dart';

/// Thùng rác (artifact viec-thung-rac): Công việc của kế hoạch [planId]
/// (`GET /tasks/trashed?project_id`) | Dự án (`GET /projects/trashed`).
/// "Khôi phục" một chạm: việc về đúng nhóm việc cũ, dự án về kèm công việc.
/// API không có xoá hẳn — thùng rác chỉ khôi phục (như web).
///
/// [planId] null: mở từ ⋯ trang Dự án (viec-du-an-trang) — chỉ thùng rác dự
/// án (web `projects.trashTitle`), không có phân đoạn Công việc.
class PlanTrashPage extends ConsumerStatefulWidget {
  const PlanTrashPage({super.key, required this.planId});

  final String? planId;

  @override
  ConsumerState<PlanTrashPage> createState() => _PlanTrashPageState();
}

class _PlanTrashPageState extends ConsumerState<PlanTrashPage> {
  late int _tab = widget.planId == null ? 1 : 0;

  /// Dòng đang khôi phục (khoá nút, chống bấm hai lần).
  final _busy = <String>{};

  Future<void> _restore(TrashedItem item, {required bool plan}) async {
    if (!_busy.add(item.id)) return;
    setState(() {});
    final messenger = ScaffoldMessenger.of(context);
    try {
      final actions = ref.read(boardActionsProvider);
      if (plan) {
        await actions.restorePlan(item.id);
      } else {
        await actions.restoreTask(widget.planId!, item.id);
      }
      showOmniToast(
        null,
        plan ? 'Đã khôi phục dự án' : 'Đã khôi phục công việc',
        messenger: messenger,
      );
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
    final tasks = planId == null
        ? const AsyncValue<List<TrashedItem>>.data([])
        : ref.watch(trashedTasksProvider(planId));
    final plans = ref.watch(trashedPlansProvider);
    final canWrite = ref.watch(taskAccessProvider).canUpdate;
    final value = _tab == 0 ? tasks : plans;

    return Scaffold(
      appBar: OmniAppBar(
        title: planId == null ? 'Thùng rác dự án' : 'Thùng rác',
        showAccount: false,
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          OmniSpacing.lg,
          OmniGroupSection.gap,
          OmniSpacing.lg,
          OmniSpacing.bottomSafe,
        ),
        children: [
          if (planId != null) ...[
            OmniSegmented(
              key: const Key('trash-tabs'),
              labels: const ['Công việc', 'Dự án'],
              counts: [tasks.valueOrNull?.length, plans.valueOrNull?.length],
              index: _tab,
              onChanged: (i) => setState(() => _tab = i),
            ),
            const SizedBox(height: OmniGroupSection.gap),
          ],
          OmniAsyncView(
            value: value,
            loading: const OmniSkeletonBox(height: 160),
            onRetry: () => _tab == 0 && planId != null
                ? ref.invalidate(trashedTasksProvider(planId))
                : ref.invalidate(trashedPlansProvider),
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
                                    : () => _restore(item, plan: _tab == 1),
                                child: const Text('Khôi phục'),
                              )
                            : null,
                      ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
                  child: Text(
                    _tab == 0
                        ? 'Khôi phục đưa việc về đúng nhóm việc cũ'
                        : 'Khôi phục đưa dự án về kèm công việc của nó',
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
