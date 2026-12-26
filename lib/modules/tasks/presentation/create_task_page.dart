import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/error/app_exception.dart';
import '../../../core/utils/formatters.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../../security/session/session_controller.dart';
import '../../team/team.dart';
import '../application/tasks_providers.dart';
import '../data/tasks_api.dart';
import '../domain/checklist_template.dart';
import '../domain/task.dart';
import 'widgets/assign_task_sheet.dart';
import 'widgets/task_detail/checklist_template_sheet.dart';
import 'widgets/task_detail/repeat_sheet.dart';

/// Bối cảnh đi kèm khi mở màn tạo việc từ một cái bảng.
///
/// Truyền qua `extra` của go_router chứ không qua query string: `sections` là
/// một danh sách vật thể, và nhét nó vào URL nghĩa là tuần tự hoá rồi giải mã
/// lại một thứ đã nằm sẵn trong bộ nhớ.
class CreateTaskArgs {
  const CreateTaskArgs({
    this.planId,
    this.sectionId,
    this.order,
    this.sections = const [],
    this.initialTitle,
    this.personal = false,
  });

  final String? planId;
  final String? sectionId;
  final double? order;
  final List<TaskSection> sections;

  /// Tên việc điền sẵn (vd "Liên hệ {khách}" từ hộp thư).
  final String? initialTitle;

  /// "Thêm việc cần làm" (Bán hàng Đợt 3, nhóm Việc của tôi): việc cá nhân
  /// giao cho chính mình, không kế hoạch, có Lặp lại — như web
  /// `personal-todo-form.tsx`.
  final bool personal;
}

/// Tạo một công việc, từ điện thoại.
///
/// Trước đây không tạo được việc ở đâu trong app: `TasksApi` có tick, đổi
/// trạng thái, chuyển nhóm việc, bình luận, đính ảnh — không có tạo. Nên bước
/// đầu tiên của mọi quy trình đều bắt buộc mở máy tính, kể cả khi người tạo
/// đang đứng ngay cạnh thứ cần ghi lại.
///
/// Chỉ TÊN là bắt buộc. Người tạo việc thường đang giữa ca làm và chỉ kịp gõ
/// cái tên; điền nốt là chuyện của màn chi tiết sau đó. Bắt điền đủ năm ô mới
/// cho lưu là cách nhanh nhất để họ quay lại dùng giấy.
class CreateTaskPage extends ConsumerStatefulWidget {
  const CreateTaskPage({
    super.key,
    this.planId,
    this.sectionId,
    this.order,
    this.sections = const [],
    this.initialTitle,
    this.personal = false,
  });

  /// Tên việc điền sẵn.
  final String? initialTitle;

  /// Việc cá nhân ([CreateTaskArgs.personal]): người phụ trách là chính mình
  /// (ẩn dòng chọn người), có dòng Lặp lại.
  final bool personal;

  /// Dự án việc này thuộc về. Null = việc rời, không nằm trên bảng nào.
  final String? planId;

  /// Nhóm việc điền sẵn — cột người dùng đang đứng lúc bấm tạo.
  final String? sectionId;
  final double? order;

  /// Các nhóm việc của dự án, để đổi cột mà không phải gọi mạng lần nữa.
  final List<TaskSection> sections;

  @override
  ConsumerState<CreateTaskPage> createState() => _CreateTaskPageState();
}

class _CreateTaskPageState extends ConsumerState<CreateTaskPage> {
  final _title = TextEditingController();
  final _newSubtask = TextEditingController();
  late String? _sectionId = widget.sectionId;
  List<String> _assigneeIds = const [];
  ChecklistTemplate? _template;
  List<({String title, String? assigneeId})> _draftSubtasks = [];
  TaskRecurrence? _recurrence;
  DateTime? _dueDate;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialTitle;
    if (initial != null) _title.text = initial;
    if (widget.personal) {
      final me = ref.read(sessionProvider).user?.id;
      if (me != null) _assigneeIds = [me];
    }
  }

  @override
  void dispose() {
    _title.dispose();
    _newSubtask.dispose();
    super.dispose();
  }

  bool get _canSave => _title.text.trim().isNotEmpty && !_saving;

  /// Đã gõ / chọn gì chưa: có thì rời màn phải hỏi trước (khuôn 4).
  bool get _dirty =>
      _title.text.trim() != (widget.initialTitle ?? '').trim() ||
      (!widget.personal && _assigneeIds.isNotEmpty) ||
      _template != null ||
      _draftSubtasks.isNotEmpty ||
      _recurrence != null ||
      _dueDate != null ||
      _sectionId != widget.sectionId;

  Future<void> _confirmLeave() async {
    final leave = await showOmniConfirm(
      context: context,
      title: 'Bỏ việc đang tạo?',
      message: 'Những gì đã nhập sẽ mất.',
      confirmLabel: 'Bỏ',
      cancelLabel: 'Tiếp tục sửa',
      destructive: true,
    );
    if (leave && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final names = ref.watch(teamMemberByIdProvider);

    // Nền xám, ô tên lớn, một nhóm ba dòng "nhãn — giá trị" và nút "Tạo việc"
    // ghim ở đáy (liquid, đợt 2 duyệt 08/11/2026).
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmLeave();
      },
      child: _scaffold(context, scheme, text, names),
    );
  }

  Widget _scaffold(
    BuildContext context,
    ColorScheme scheme,
    TextTheme text,
    Map<String, TeamMember> names,
  ) {
    return Scaffold(
      appBar: OmniAppBar(
        title: widget.personal ? 'Thêm việc cần làm' : 'Việc mới',
        close: true,
        fallbackBack: () => context.go('/tasks'),
      ),
      body: ListView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.fromLTRB(16, OmniSpacing.md, 16, 24),
        children: [
          OmniGroupSection(
            dividerIndent: 14,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            'Tên việc',
                            style: OmniType.caption.copyWith(
                              color: scheme.onSurfaceVariant,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        Text(
                          ' *',
                          style: OmniType.caption.copyWith(
                            color: OmniColors.dangerTextOf(context),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    TextField(
                      controller: _title,
                      autofocus: true,
                      textCapitalization: TextCapitalization.sentences,
                      style: OmniType.listTitle.copyWith(
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurface,
                      ),
                      decoration: InputDecoration(
                        hintText: 'Việc cần làm là gì?',
                        hintStyle: OmniType.listTitle.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                        isDense: true,
                        contentPadding: EdgeInsets.zero,
                        filled: false,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: OmniGroupSection.gap),
          OmniGroupSection(
            dividerIndent: 14,
            children: [
              if (widget.sections.isNotEmpty)
                OmniGroupRow(
                  title: 'Nhóm công việc',
                  value: _sectionName,
                  onTap: _pickSection,
                ),
              if (!widget.personal)
                OmniGroupRow(
                  title: 'Người phụ trách',
                  value: _assigneeIds.isEmpty
                      ? 'Chưa gán ai'
                      : _assigneeIds
                            .map((id) => names[id]?.name ?? 'Người đã rời')
                            .join(', '),
                  onTap: _pickAssignees,
                ),
              OmniGroupRow(
                title: 'Hạn',
                value: _dueDate == null
                    ? 'Chưa đặt hạn'
                    : Formatters.date(_dueDate!),
                onTap: _pickDueDate,
                // Đặt nhầm hạn rồi không gỡ được là một cái bẫy: hạn trống
                // có nghĩa ("chưa hẹn"), khác hẳn một ngày đại khái nào đó.
                trailing: _dueDate == null
                    ? null
                    : IconButton(
                        onPressed: () => setState(() => _dueDate = null),
                        icon: const Icon(LucideIcons.x),
                        iconSize: OmniIconSize.md,
                        tooltip: 'Xoá Hạn',
                      ),
              ),
              if (!widget.personal)
                OmniGroupRow(
                  key: const Key('create-task-template'),
                  title: 'Mẫu việc con',
                  value: _template == null
                      ? 'Không dùng mẫu'
                      : '${_template!.name} (${_template!.items.length})',
                  onTap: _pickTemplate,
                  trailing: _template == null
                      ? null
                      : IconButton(
                          onPressed: () => setState(() {
                            _template = null;
                            _draftSubtasks = [];
                          }),
                          icon: const Icon(LucideIcons.x),
                          iconSize: OmniIconSize.md,
                          tooltip: 'Bỏ mẫu việc con',
                        ),
                ),
              if (widget.personal)
                OmniGroupRow(
                  key: const Key('create-task-repeat'),
                  title: 'Lặp lại',
                  value: _recurrence?.summary ?? 'Không lặp',
                  onTap: () => showRepeatSheet(
                    context,
                    current: _recurrence,
                    onSave: (r) async => setState(() => _recurrence = r),
                  ),
                ),
            ],
          ),
          if (!widget.personal) ...[
            const SizedBox(height: OmniGroupSection.gap),
            OmniGroupSection(
              dividerIndent: 14,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
                  child: Text(
                    'Việc con (${_draftSubtasks.length})',
                    style: OmniType.caption.copyWith(
                      color: scheme.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                for (var i = 0; i < _draftSubtasks.length; i++)
                  OmniGroupRow(
                    title: '${i + 1}. ${_draftSubtasks[i].title}',
                    subtitle: _draftSubtasks[i].assigneeId != null
                        ? names[_draftSubtasks[i].assigneeId]?.name
                        : null,
                    chevron: false,
                    trailing: IconButton(
                      onPressed: () => setState(() {
                        _draftSubtasks = [
                          for (var j = 0; j < _draftSubtasks.length; j++)
                            if (j != i) _draftSubtasks[j],
                        ];
                      }),
                      icon: const Icon(LucideIcons.x),
                      iconSize: OmniIconSize.md,
                      tooltip: 'Xoá việc con',
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 6, 8, 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _newSubtask,
                          textCapitalization: TextCapitalization.sentences,
                          textInputAction: TextInputAction.done,
                          style: OmniType.body.copyWith(color: scheme.onSurface),
                          decoration: InputDecoration(
                            hintText: 'Thêm việc con rồi nhấn xong…',
                            hintStyle: OmniType.body.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(
                              vertical: 8,
                            ),
                            filled: false,
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                          ),
                          onSubmitted: (_) => _addDraftSubtask(),
                        ),
                      ),
                      IconButton(
                        onPressed: _addDraftSubtask,
                        icon: const Icon(LucideIcons.plus),
                        iconSize: OmniIconSize.md,
                        tooltip: 'Thêm việc con',
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: OmniGroupSection.gap),
            Text(
              _error!,
              style: text.bodyMedium?.copyWith(
                color: OmniColors.dangerTextOf(context),
              ),
            ),
          ],
        ],
      ),
      // Một lối huỷ: ✕ trên thanh (khuôn 4) — không thêm "Huỷ" ở đáy.
      bottomNavigationBar: OmniActionBar(
        children: [
          FilledButton(
            onPressed: _canSave ? _save : null,
            child: _saving
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator.adaptive(strokeWidth: 2),
                  )
                : Text(widget.personal ? 'Thêm việc' : 'Tạo việc'),
          ),
        ],
      ),
    );
  }

  String get _sectionName =>
      widget.sections
          .where((s) => s.id == _sectionId)
          .map((s) => s.name)
          .firstOrNull ??
      'Chưa xếp nhóm việc';

  Future<void> _pickSection() async {
    final chosen = await showOmniSheet<String>(
      context: context,
      builder: (context) => OmniSheetBody(
        semanticsLabel: 'Nhóm công việc',
        header: const OmniSheetHeader(title: 'Nhóm công việc'),
        children: [
          OmniGroupSection(
            dividerIndent: 14,
            children: [
              for (final section in widget.sections)
                OmniGroupRow(
                  title: section.name,
                  selected: section.id == _sectionId,
                  chevron: false,
                  onTap: () => Navigator.of(context).pop(section.id),
                ),
            ],
          ),
        ],
      ),
    );

    if (chosen != null) setState(() => _sectionId = chosen);
  }

  Future<void> _pickAssignees() async {
    final chosen = await showAssignTaskSheet(
      context: context,
      currentIds: _assigneeIds,
    );

    if (chosen != null) setState(() => _assigneeIds = chosen);
  }

  Future<void> _pickTemplate() async {
    final res = await showChecklistTemplateSheet(
      context,
      projectId: widget.planId,
      selectedId: _template?.id,
      allowNone: true,
    );
    if (res != null && mounted) {
      setState(() {
        _template = res.template;
        _draftSubtasks = res.template == null
            ? []
            : [
                for (final item in res.template!.items)
                  (title: item.title, assigneeId: item.assigneeId),
              ];
      });
    }
  }

  void _addDraftSubtask() {
    final text = _newSubtask.text.trim();
    if (text.isEmpty) return;
    setState(() {
      _draftSubtasks = [..._draftSubtasks, (title: text, assigneeId: null)];
      _newSubtask.clear();
    });
  }

  Future<void> _pickDueDate() async {
    final now = DateTime.now();
    final chosen = await pickOmniDate(
      context: context,
      initialDate: _dueDate ?? now,
      // Hạn trong quá khứ vẫn chọn được: người ta hay nhập lại việc đã trễ.
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 3),
    );

    if (chosen != null) setState(() => _dueDate = chosen);
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });

    // Việc cá nhân lặp: luôn bỏ lần lỡ (web `personalTodoRecurrence`), chưa
    // đặt hạn thì hạn là lần đầu tiên khớp lịch lặp.
    final r = _recurrence;
    final recurrence = r == null
        ? null
        : TaskRecurrence(
            freq: r.freq,
            interval: r.interval,
            until: r.until,
            weekdays: r.weekdays,
            monthDay: r.monthDay,
            catchUp: false,
          );
    final due =
        _dueDate ??
        (recurrence == null
            ? null
            : firstOccurrence(recurrence, DateTime.now()));

    try {
      // Không mở từ một bảng: việc vào bảng Việc lẻ (mục Dự án đã bỏ
      // 15/12/2026) — không còn việc "không thuộc bảng nào".
      final planId = widget.planId ?? '';
      final projectId = planId.isNotEmpty
          ? planId
          : await ref.read(loosePlanIdProvider.future);
      final task = await ref
          .read(tasksApiProvider)
          .create(
            title: _title.text.trim(),
            projectId: projectId,
            sectionId: _sectionId,
            // Chỉ giữ vị trí gợi ý khi người dùng không đổi sang nhóm khác.
            order: _sectionId == widget.sectionId ? widget.order : null,
            assigneeIds: _assigneeIds,
            dueDate: due,
            recurrence: recurrence,
            checklist: _draftSubtasks.isEmpty
                ? null
                : [
                    for (final s in _draftSubtasks)
                      {
                        'title': s.title,
                        'done': false,
                        if (s.assigneeId != null && s.assigneeId!.isNotEmpty)
                          'assignee_id': s.assigneeId,
                      },
                  ],
          );

      if (!mounted) return;
      // Trả id lên chỗ gọi: màn bảng dùng nó để làm mới, và nó cũng là bằng
      // chứng đã tạo xong — khác hẳn một pop trống.
      //
      // Navigator.pop chứ không phải context.pop của go_router: cái sau đòi
      // một GoRouter trong cây widget, nên màn này không dựng riêng ra để kiểm
      // được. Với một route đã push thì hai cái làm đúng một việc.
      Navigator.of(context).pop(task.id);
    } on AppException catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = e.message;
      });
    }
  }
}
