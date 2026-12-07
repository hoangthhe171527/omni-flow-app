import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/error/app_exception.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../../tasks/tasks.dart';
import '../../../team/team.dart';
import '../../application/board_actions.dart';
import '../../domain/plan.dart';
import 'calendar_view.dart' show boardDayTitle;

/// "Thêm việc mới" (artifact viec-tao-viec; web `project-board-dialogs.tsx`
/// hộp Thêm việc + Tạo việc của Việc của tôi): Tiêu đề, Dự án · nhóm việc,
/// Người phụ trách, Hạn chót (+ Hôm nay · Ngày mai · Tuần sau). `POST /tasks`;
/// 422 hiện dưới đúng ô. Trả true khi đã tạo.
Future<bool> showQuickTaskSheet(
  BuildContext context, {
  required Plan plan,
  String? sectionId,
  String title = '',
  double? order,
}) async =>
    await showOmniSheet<bool>(
      context: context,
      guardInput: true,
      builder: (_) => _QuickTaskSheet(
        plan: plan,
        sectionId: sectionId,
        title: title,
        order: order,
      ),
    ) ??
    false;

class _QuickTaskSheet extends ConsumerStatefulWidget {
  const _QuickTaskSheet({
    required this.plan,
    required this.sectionId,
    required this.title,
    required this.order,
  });

  final Plan plan;
  final String? sectionId;
  final String title;
  final double? order;

  @override
  ConsumerState<_QuickTaskSheet> createState() => _QuickTaskSheetState();
}

class _QuickTaskSheetState extends ConsumerState<_QuickTaskSheet> {
  late final _title = TextEditingController(text: widget.title);
  late String? _section = widget.sectionId;
  List<String> _assignees = const [];
  DateTime? _due;
  bool _saving = false;
  Map<String, List<String>> _errors = const {};

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  String? _err(String field) => _errors[field]?.firstOrNull;

  DateTime get _today {
    final t = VnTime.today();
    return DateTime(t.year, t.month, t.day);
  }

  Future<void> _pickSection() async {
    final picked = await showOmniSheet<String>(
      context: context,
      builder: (sheet) => OmniSheetBody(
        header: const OmniSheetHeader(title: 'Nhóm việc'),
        children: [
          OmniGroupSection(
            dividerIndent: 16,
            children: [
              for (final s in widget.plan.sections)
                OmniGroupRow(
                  key: ValueKey('quick-task-section-${s.id}'),
                  title: s.name,
                  selected: s.id == _section,
                  onTap: () => Navigator.of(sheet).pop(s.id),
                ),
            ],
          ),
        ],
      ),
    );
    if (picked != null && mounted) setState(() => _section = picked);
  }

  Future<void> _pickPeople() async {
    final picked = await showAssignTaskSheet(
      context: context,
      currentIds: _assignees,
      title: 'Người phụ trách',
    );
    if (picked != null && mounted) setState(() => _assignees = picked);
  }

  Future<void> _pickDue() async {
    final today = _today;
    final picked = await pickOmniDate(
      context: context,
      initialDate: _due ?? today,
      firstDate: DateTime(today.year - 1),
      lastDate: DateTime(today.year + 5),
      helpText: 'Hạn chót',
    );
    if (picked != null && mounted) setState(() => _due = picked);
  }

  Future<void> _submit() async {
    final title = _title.text.trim();
    if (title.isEmpty) {
      setState(
        () => _errors = {
          'title': const ['Nhập tiêu đề việc.'],
        },
      );
      return;
    }
    setState(() {
      _saving = true;
      _errors = const {};
    });
    final navigator = Navigator.of(context);
    try {
      await ref
          .read(boardActionsProvider)
          .create(
            planId: widget.plan.id,
            title: title,
            sectionId: _section,
            order: _section == widget.sectionId ? widget.order : null,
            assigneeIds: _assignees,
            dueDate: _due,
          );
      if (mounted) navigator.pop(true);
    } on ValidationException catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _errors = e.errors.isEmpty
            ? {
                'title': [e.message],
              }
            : e.errors;
      });
    } on AppException catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      showOmniToast(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final members = {
      for (final m
          in ref.watch(teamMembersProvider).valueOrNull ?? const <TeamMember>[])
        m.userId: m.name,
    };
    final sectionName =
        widget.plan.sections.where((s) => s.id == _section).firstOrNull?.name ??
        'Chưa phân nhóm';
    final today = _today;
    final quick = <(String, DateTime)>[
      ('Hôm nay', today),
      ('Ngày mai', today.add(const Duration(days: 1))),
      ('Tuần sau', today.add(const Duration(days: 7))),
    ];

    return OmniSheetGuard(
      draftKind: 'plans.task.quick',
      draftScope: widget.plan.id,
      length: OmniSheetLength.short,
      listenable: _title,
      isDirty: () =>
          _title.text.trim().isNotEmpty && _title.text.trim() != widget.title,
      toDraft: () => {'title': _title.text},
      onRestore: (d) =>
          setState(() => _title.text = d['title'] as String? ?? ''),
      summary: () => _title.text.trim(),
      discardPrompt: 'Bỏ việc đang nhập?',
      child: OmniSheetBody(
        semanticsLabel: 'Thêm việc mới',
        header: const OmniSheetHeader(title: 'Thêm việc mới'),
        footer: FilledButton(
          key: const Key('quick-task-submit'),
          onPressed: _saving ? null : _submit,
          child: _saving
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator.adaptive(strokeWidth: 2),
                )
              : const Text('Thêm việc'),
        ),
        children: [
          OmniGroupSection(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Tiêu đề',
                      style: OmniType.micro.copyWith(
                        color: scheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    TextField(
                      key: const Key('quick-task-title'),
                      controller: _title,
                      autofocus: widget.title.isEmpty,
                      maxLength: 255,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: InputDecoration(
                        hintText: 'Việc cần làm…',
                        counterText: '',
                        filled: false,
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(vertical: 4),
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        errorText: _err('title'),
                      ),
                      onChanged: (_) {
                        if (_errors.isNotEmpty) {
                          setState(() => _errors = const {});
                        }
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
          OmniGroupSection(
            dividerIndent: 16,
            children: [
              OmniGroupRow(
                key: const Key('quick-task-section'),
                title: 'Dự án · nhóm việc',
                subtitle: '${widget.plan.name} · $sectionName',
                error: _err('section_id') ?? _err('project_id'),
                chevron: true,
                onTap: widget.plan.sections.isEmpty ? null : _pickSection,
              ),
              OmniGroupRow(
                key: const Key('quick-task-people'),
                title: 'Người phụ trách',
                subtitle: _assignees.isEmpty
                    ? 'Chưa giao'
                    : [
                        for (final id in _assignees) members[id] ?? id,
                      ].join(', '),
                error: _err('assignee_ids'),
                chevron: true,
                onTap: _pickPeople,
              ),
              OmniGroupRow(
                key: const Key('quick-task-due'),
                title: 'Hạn chót',
                subtitle: _due == null ? 'Chưa đặt' : boardDayTitle(_due!),
                error: _err('due_date'),
                chevron: true,
                onTap: _pickDue,
              ),
            ],
          ),
          Wrap(
            spacing: 8,
            children: [
              for (final (label, day) in quick)
                OmniChoicePill(
                  key: ValueKey('quick-task-due-$label'),
                  label: label,
                  selected: _due == day,
                  onTap: () => setState(() => _due = day),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
