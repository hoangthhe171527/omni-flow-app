import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../core/utils/formatters.dart';
import '../../../../../design/components/components.dart';
import '../../../../../design/tokens/tokens.dart';
import '../../../../../security/session/api_capabilities.dart';
import '../../../../../security/session/session_controller.dart';
import '../../../../team/team.dart';
import '../../../application/tasks_providers.dart';
import '../../../data/tasks_api.dart';
import '../../../domain/custom_field.dart';
import '../../../domain/task.dart';
import '../../../domain/task_copy_request.dart';
import '../../../domain/task_project.dart';
import '../assign_task_sheet.dart';

part 'copy_task_actions.dart';
part 'copy_task_fields.dart';
part 'copy_task_widgets.dart';

/// Kết quả sheet sao chép: body cho `POST /tasks/{id}/copy` và tên chỗ đặt
/// bản sao (nhóm việc, hoặc kế hoạch khi kế hoạch không có nhóm) cho SnackBar.
/// `placeName` null = bản sao không thuộc kế hoạch nào (việc cá nhân).
typedef TaskCopyResult = ({TaskCopyRequest request, String? placeName});

/// Trần tên việc (`CopyTaskRequest` / `CreateTaskRequest` `title` `max:255`).
const kTaskTitleMax = 255;

/// Tên gợi ý khi sao chép: tên gốc cắt còn ≤244 ký tự rồi thêm " (bản sao)",
/// để cả chuỗi không vượt [kTaskTitleMax] (server sẽ trả 422).
String copyTitleOf(String title) {
  const suffix = ' (bản sao)';
  final runes = title.runes;
  final head = runes.length <= kTaskTitleMax - suffix.length - 1
      ? title
      : String.fromCharCodes(runes.take(kTaskTitleMax - suffix.length - 1));

  return '$head$suffix';
}

/// Cùng ngày lịch; hai null là BẰNG nhau (`DateUtils.isSameDay(null, null)`
/// trả false — dùng thẳng nó thì "không đổi gì" thành "xoá ngày").
bool sameCopyDay(DateTime? a, DateTime? b) {
  if (a == null || b == null) return a == null && b == null;

  return DateUtils.isSameDay(a, b);
}

/// Mở sheet "Sao chép công việc" (`AppCopy.dc.html`). Trả null khi đóng.
Future<TaskCopyResult?> showCopyTaskSheet(
  BuildContext context, {
  required Task task,
}) => showOmniViecSheet<TaskCopyResult>(
  context: context,
  guardInput: true,
  builder: (_) => CopyTaskSheet(task: task),
);

/// Sheet sao chép: Tên, Team → Kế hoạch → Nhóm việc (`GET /projects`), rồi
/// — chỉ khi phiên khai `tasks.copy_options` — ngày, người thực hiện, trường
/// tuỳ chỉnh; cuối cùng là việc con. API cũ: công tắc "Giữ người thực hiện"
/// thay khối người, và body KHÔNG BAO GIỜ có bốn khoá mới (R11).
class CopyTaskSheet extends ConsumerStatefulWidget {
  const CopyTaskSheet({super.key, required this.task});

  final Task task;

  @override
  ConsumerState<CopyTaskSheet> createState() => _CopyTaskSheetState();
}

/// Khoá nhóm "Chưa thuộc team" trong ô Team.
const _noTeam = '';

/// Giá trị "Không thuộc kế hoạch" trong ô Kế hoạch (không trùng id nào).
const _noPlan = '\u0000no-plan';

class _CopyTaskSheetState extends ConsumerState<CopyTaskSheet> {
  late final _title = TextEditingController(
    text: copyTitleOf(widget.task.title),
  );

  List<MovablePlan>? _all;
  bool _loadFailed = false;

  String? _team;
  MovablePlan? _plan;

  /// Việc gốc là việc cá nhân. Chỉ khi đó mới có lựa chọn "Không thuộc kế
  /// hoạch": thiếu `project_id` thì server chép vào kế hoạch GỐC
  /// (`CopyTask`: `project_id ?? sourceProject`), nên với việc trong kế hoạch
  /// lựa chọn ấy sẽ là nói dối.
  bool get _personalSource => (widget.task.projectId ?? '').isEmpty;

  /// Đang chọn "Không thuộc kế hoạch": không gửi project_id / section_id.
  late bool _personal = _personalSource;
  String? _sectionId;

  late final DateTime? _origStart = _calendarDay(widget.task.startDate);
  late final DateTime? _origDue = _calendarDay(widget.task.dueDate);
  late DateTime? _start = _origStart;
  late DateTime? _due = _origDue;

  bool _pickOthers = false;
  late final List<String> _people = [...widget.task.assigneeIds];
  bool _copyFields = true;
  bool _keepAssignees = true;
  bool _keepChecklist = true;

  @override
  void initState() {
    super.initState();
    _title.addListener(_onTitle);
    _load();
  }

  @override
  void dispose() {
    _title
      ..removeListener(_onTitle)
      ..dispose();
    super.dispose();
  }

  void _onTitle() => setState(() {});

  Future<void> _load() async {
    setState(() {
      _all = null;
      _loadFailed = false;
    });
    try {
      final me = ref.read(sessionProvider).user?.id;
      // Kế hoạch mình chỉ xem: server trả 403 cho mọi lượt chép vào đó
      // (`assertCanEditTasks`), nên không đưa ra cho chọn — kể cả làm mặc định.
      final plans = [
        for (final p in await ref.read(tasksApiProvider).projectsForMove())
          if (!isPlanViewer(p, me)) p,
      ];
      if (!mounted) return;
      setState(() {
        _all = plans;
        if (_personal) return;
        final source =
            plans.where((p) => p.id == widget.task.projectId).firstOrNull ??
            plans.firstOrNull;
        if (source == null) return;
        _team = _teamOf(source);
        _plan = source;
        final sections = source.sections;
        final from = widget.task.sectionId;
        // Gốc chưa xếp nhóm và vẫn ở kế hoạch gốc: để trống, không tự chọn
        // nhóm đầu — chọn sẵn là gửi section_id người dùng không hề chọn.
        _sectionId = source.id == widget.task.projectId && from == null
            ? null
            : sections.any((s) => s.id == from)
            ? from
            : sections.firstOrNull?.id;
      });
    } on Object {
      if (!mounted) return;
      setState(() => _loadFailed = true);
    }
  }

  static String _teamOf(MovablePlan p) {
    final id = p.teamId;
    return id == null || id.isEmpty ? _noTeam : id;
  }

  /// Ngày lịch VN của một giá trị từ API, ở dạng nửa đêm cục bộ — cùng dạng
  /// với ngày `pickOmniDate` trả, để so và để `ymd` in đúng.
  static DateTime? _calendarDay(DateTime? d) {
    if (d == null) return null;
    final v = VnTime.of(d);
    return DateTime(v.year, v.month, v.day);
  }

  /// Thành viên kế hoạch đích (R13); null = không lọc (chưa tải, lỗi, hoặc
  /// kế hoạch legacy không có danh sách).
  static Set<String>? _allowedOf(TaskProject? project) {
    final ids = project?.memberIdsWithOwner ?? const <String>[];
    return ids.isEmpty ? null : ids.toSet();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final extended = ref.watch(
      apiSupportsProvider(ApiCapability.taskCopyOptions),
    );
    final byId = ref.watch(teamMemberByIdProvider);
    final task = widget.task;
    final plan = _personal ? null : _plan;

    final target = plan == null
        ? null
        : ref.watch(taskProjectProvider(plan.id)).valueOrNull;
    if (plan != null) {
      ref.listen(taskProjectProvider(plan.id), (_, next) {
        final allowed = _allowedOf(next.valueOrNull);
        if (allowed == null || _people.every(allowed.contains)) return;
        setState(() => _people.retainWhere(allowed.contains));
      });
    }
    final allowed = _allowedOf(target);
    final people = [
      for (final id in _people)
        if (allowed == null || allowed.contains(id)) id,
    ];

    final canSubmit =
        _title.text.trim().isNotEmpty &&
        (_personal || plan != null) &&
        !(extended && _datesInvalid);

    // Sheet dài (D16): tên, chỗ đặt, ngày, người, trường, việc con.
    return OmniSheetGuard(
      draftKind: 'tasks.task.copy',
      draftScope: task.id,
      listenable: _title,
      isDirty: _copyDirty,
      toDraft: () => {
        'title': _title.text,
        'personal': _personal,
        'planId': _plan?.id,
        'sectionId': _sectionId,
        'start': _start?.toIso8601String(),
        'due': _due?.toIso8601String(),
        'pickOthers': _pickOthers,
        'people': [..._people],
        'copyFields': _copyFields,
        'keepAssignees': _keepAssignees,
        'keepChecklist': _keepChecklist,
      },
      onRestore: _restoreDraft,
      summary: () => _title.text.trim(),
      child: Semantics(
        scopesRoute: true,
        explicitChildNodes: true,
        label: 'Sao chép công việc',
        child: OmniSheetBody(
          header: const OmniSheetHeader(title: 'Sao chép công việc'),
          footer: FilledButton(
            onPressed: canSubmit
                ? () => _submit(extended: extended, people: people)
                : null,
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(50),
            ),
            child: const Text('Sao chép'),
          ),
          children: [
            OmniGroupSection(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Tên công việc',
                        style: OmniType.micro.copyWith(
                          fontWeight: FontWeight.w600,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 4),
                      TextField(
                        controller: _title,
                        maxLength: kTaskTitleMax,
                        style: OmniType.body.copyWith(color: scheme.onSurface),
                        decoration: InputDecoration(
                          hintText: 'Nhập tên công việc',
                          hintStyle: OmniType.body.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                          counterText: '',
                          isDense: true,
                          filled: false,
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          disabledBorder: InputBorder.none,
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            ..._placeFields(context),
            if (extended) ...[
              ..._dates(context),
              _assignees(context, byId, people, allowed),
              if (task.customFields.isNotEmpty) _customFields(context, target),
              if (task.subtasks.isNotEmpty)
                OmniGroupSection(
                  dividerIndent: 14,
                  children: [
                    _SwitchRow(
                      label: 'Chép cả việc con',
                      note:
                          '${task.subtasks.length} việc con, bỏ đánh dấu đã xong',
                      value: _keepChecklist,
                      onChanged: (v) => setState(() => _keepChecklist = v),
                    ),
                  ],
                ),
            ] else if (task.assigneeIds.isNotEmpty || task.subtasks.isNotEmpty)
              OmniGroupSection(
                dividerIndent: 14,
                children: [
                  if (task.assigneeIds.isNotEmpty)
                    _SwitchRow(
                      label: 'Giữ người thực hiện',
                      note: _keepNote(byId),
                      value: _keepAssignees,
                      onChanged: (v) => setState(() => _keepAssignees = v),
                    ),
                  if (task.subtasks.isNotEmpty)
                    _SwitchRow(
                      label: 'Chép cả việc con',
                      note:
                          '${task.subtasks.length} việc con, bỏ đánh dấu đã xong',
                      value: _keepChecklist,
                      onChanged: (v) => setState(() => _keepChecklist = v),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  /// Có gì khác bản gợi ý ban đầu (D16). Chỗ đặt (team / kế hoạch / nhóm)
  /// vẫn vào nháp nhưng không tự làm sheet "bẩn": nó được điền sẵn sau khi
  /// tải danh sách.
  bool _copyDirty() =>
      _title.text != copyTitleOf(widget.task.title) ||
      !sameCopyDay(_start, _origStart) ||
      !sameCopyDay(_due, _origDue) ||
      _pickOthers ||
      !_copyFields ||
      !_keepAssignees ||
      !_keepChecklist;

  void _restoreDraft(Map<String, Object?> d) => setState(() {
    _title.text = d['title'] as String? ?? _title.text;
    final personal = d['personal'] as bool? ?? false;
    if (personal && _personalSource) {
      _personal = true;
      _plan = null;
      _team = null;
      _sectionId = null;
    } else if (_all?.where((p) => p.id == d['planId']).firstOrNull
        case final plan?) {
      _personal = false;
      _team = _teamOf(plan);
      _plan = plan;
      final section = d['sectionId'] as String?;
      _sectionId = plan.sections.any((s) => s.id == section)
          ? section
          : plan.sections.firstOrNull?.id;
    }
    _start = DateTime.tryParse('${d['start']}');
    _due = DateTime.tryParse('${d['due']}');
    _pickOthers = d['pickOthers'] as bool? ?? false;
    _people
      ..clear()
      ..addAll([for (final id in d['people'] as List? ?? const []) '$id']);
    _copyFields = d['copyFields'] as bool? ?? true;
    _keepAssignees = d['keepAssignees'] as bool? ?? true;
    _keepChecklist = d['keepChecklist'] as bool? ?? true;
  });

  /// Cho extension ở file part gọi setState (thành viên @protected của State).
  void _setState(VoidCallback fn) => setState(fn);
}
