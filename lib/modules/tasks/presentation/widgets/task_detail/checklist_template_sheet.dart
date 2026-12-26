import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../core/error/app_exception.dart';
import '../../../../../design/components/components.dart';
import '../../../../../design/tokens/tokens.dart';
import '../../../../team/team.dart';
import '../../../data/tasks_api.dart';
import '../../../domain/checklist_template.dart';

/// Kết quả trả về khi chọn mẫu việc con trong sheet.
class ChecklistTemplateSelection {
  const ChecklistTemplateSelection({
    required this.template,
    this.mode = 'append',
    this.force = false,
  });

  /// `null` nghĩa là người dùng chọn rõ "Không dùng mẫu" (chỉ có khi [allowNone]).
  final ChecklistTemplate? template;
  final String mode;
  final bool force;
}

/// Bottom sheet chọn Mẫu việc con chuẩn Viomni Mobile.
///
/// Dùng chung cho cả hai nơi:
/// - **Chi tiết việc ([SubtasksCard])**: [allowNone] = false, hỗ trợ chọn chế độ
///   `Thêm vào cuối` hoặc `Thay thế` khi việc đã có sẵn việc con.
/// - **Tạo việc mới ([CreateTaskPage])**: [allowNone] = true, chọn mẫu hoặc bỏ chọn.
Future<ChecklistTemplateSelection?> showChecklistTemplateSheet(
  BuildContext context, {
  String? projectId,
  String? selectedId,
  bool hasExisting = false,
  bool hasCompleted = false,
  bool allowNone = false,
}) {
  return showOmniSheet<ChecklistTemplateSelection>(
    context: context,
    builder: (context) => _ChecklistTemplateSheetBody(
      projectId: projectId,
      selectedId: selectedId,
      hasExisting: hasExisting,
      hasCompleted: hasCompleted,
      allowNone: allowNone,
    ),
  );
}

class _ChecklistTemplateSheetBody extends ConsumerStatefulWidget {
  const _ChecklistTemplateSheetBody({
    this.projectId,
    this.selectedId,
    required this.hasExisting,
    required this.hasCompleted,
    required this.allowNone,
  });

  final String? projectId;
  final String? selectedId;
  final bool hasExisting;
  final bool hasCompleted;
  final bool allowNone;

  @override
  ConsumerState<_ChecklistTemplateSheetBody> createState() =>
      _ChecklistTemplateSheetBodyState();
}

class _ChecklistTemplateSheetBodyState
    extends ConsumerState<_ChecklistTemplateSheetBody> {
  List<ChecklistTemplate> _templates = const [];
  bool _loading = true;
  String? _error;
  String? _chosenId;
  String _mode = 'append';

  @override
  void initState() {
    super.initState();
    _chosenId = widget.selectedId;
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await ref
          .read(tasksApiProvider)
          .checklistTemplates(projectId: widget.projectId);
      if (!mounted) return;
      setState(() {
        _templates = list;
        _loading = false;
        if (_chosenId == null && !widget.allowNone && list.isNotEmpty) {
          final def = list.where((t) => t.isDefault).firstOrNull ?? list.first;
          _chosenId = def.id;
        }
      });
    } on AppException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.message;
      });
    }
  }

  ChecklistTemplate? get _chosen =>
      _templates.where((t) => t.id == _chosenId).firstOrNull;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final membersById = ref.watch(teamMemberByIdProvider);
    final chosen = _chosen;

    return OmniSheetBody(
      semanticsLabel: 'Chọn mẫu việc con',
      header: const OmniSheetHeader(title: 'Mẫu việc con'),
      children: [
        if (_loading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 28),
            child: Center(child: CircularProgressIndicator.adaptive()),
          )
        else if (_error != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Column(
              children: [
                Text(
                  _error!,
                  style: OmniType.body.copyWith(
                    color: OmniColors.dangerTextOf(context),
                  ),
                ),
                const SizedBox(height: 10),
                OutlinedButton(onPressed: _load, child: const Text('Thử lại')),
              ],
            ),
          )
        else if (_templates.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 8),
            child: Text(
              'Chưa có mẫu việc con nào. Bạn có thể cấu hình mẫu trong Cài đặt công việc trên web hoặc bấm + để thêm việc con trực tiếp.',
              style: OmniType.body.copyWith(color: scheme.onSurfaceVariant),
              textAlign: TextAlign.center,
            ),
          )
        else ...[
          OmniGroupSection(
            dividerIndent: 14,
            children: [
              if (widget.allowNone)
                OmniGroupRow(
                  title: 'Không dùng mẫu',
                  subtitle: 'Tự thêm việc con sau',
                  selected: _chosenId == null,
                  chevron: false,
                  onTap: () => Navigator.of(
                    context,
                  ).pop(const ChecklistTemplateSelection(template: null)),
                ),
              for (final tpl in _templates)
                OmniGroupRow(
                  title: tpl.name,
                  subtitle:
                      '${tpl.items.length} bước${tpl.isDefault ? ' · Mặc định' : ''}${tpl.isProjectScope ? '' : ' · Dùng chung'}',
                  selected: tpl.id == _chosenId,
                  chevron: false,
                  onTap: () {
                    if (widget.allowNone) {
                      Navigator.of(context).pop(
                        ChecklistTemplateSelection(template: tpl),
                      );
                    } else {
                      setState(() => _chosenId = tpl.id);
                    }
                  },
                ),
            ],
          ),
          if (!widget.allowNone && chosen != null) ...[
            const SizedBox(height: OmniSpacing.sm),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(OmniRadius.md),
                border: Border.all(color: scheme.outlineVariant),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Xem trước (${chosen.items.length} bước)',
                    style: OmniType.caption.copyWith(
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 6),
                  for (var i = 0; i < chosen.items.length && i < 6; i++)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Row(
                        children: [
                          Text(
                            '${i + 1}. ',
                            style: OmniType.caption.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                          Expanded(
                            child: Text(
                              chosen.items[i].title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: OmniType.body,
                            ),
                          ),
                          if (chosen.items[i].assigneeId != null &&
                              membersById[chosen.items[i].assigneeId] != null)
                            Padding(
                              padding: const EdgeInsets.only(left: 8),
                              child: Text(
                                membersById[chosen.items[i].assigneeId]!.name,
                                style: OmniType.caption.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  if (chosen.items.length > 6)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        '+ ${chosen.items.length - 6} bước nữa…',
                        style: OmniType.caption.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            if (widget.hasExisting) ...[
              const SizedBox(height: OmniSpacing.sm),
              OmniGroupSection(
                dividerIndent: 14,
                children: [
                  OmniGroupRow(
                    title: 'Thêm vào cuối danh sách',
                    subtitle: 'Giữ nguyên các việc con và dấu tick hiện có',
                    selected: _mode == 'append',
                    chevron: false,
                    onTap: () => setState(() => _mode = 'append'),
                  ),
                  OmniGroupRow(
                    title: 'Thay thế toàn bộ',
                    subtitle: widget.hasCompleted
                        ? 'Lưu ý: sẽ thay thế cả việc con đã hoàn thành'
                        : 'Xoá danh sách cũ và nạp theo mẫu mới',
                    selected: _mode == 'replace',
                    chevron: false,
                    onTap: () => setState(() => _mode = 'replace'),
                  ),
                ],
              ),
            ],
            const SizedBox(height: OmniSpacing.md),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                icon: const Icon(LucideIcons.fileStack, size: 18),
                label: Text('Áp dụng "${chosen.name}"'),
                onPressed: () => Navigator.of(context).pop(
                  ChecklistTemplateSelection(
                    template: chosen,
                    mode: widget.hasExisting ? _mode : 'append',
                    force: _mode == 'replace' && widget.hasCompleted,
                  ),
                ),
              ),
            ),
          ],
        ],
      ],
    );
  }
}
