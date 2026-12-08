import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/error/app_exception.dart';
import '../../../core/utils/formatters.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../../security/session/session_controller.dart';
import '../../team/application/team_providers.dart';
import '../../tasks/domain/task.dart' show kLooseKinds;
import '../../tasks/domain/task_unit_option.dart';
import '../application/plans_providers.dart';
import '../application/work_services_providers.dart';
import '../domain/loose_tasks.dart';
import '../domain/work_services.dart' show workWeekday;
import 'widgets/no_workflow_page.dart';
import 'widgets/work_pickers.dart';

/// "Việc lẻ mới" (artifact viec-le-tao; web `LooseTaskDialog`): Việc cần làm
/// (bắt buộc) · Loại việc · Cây đàn (đọc được Kho) · Giao cho · Hạn · Chi phí
/// vật tư, thuê ngoài · Ưu tiên · Điểm KPI (quản lý kế hoạch, API có
/// `tasks.points`) · Trạng thái. Tạo việc (`POST /tasks`) rồi gắn cây và điểm
/// riêng; bước sau lỗi thì việc vẫn còn và báo rõ phần chưa lưu.
class LooseTaskCreatePage extends ConsumerStatefulWidget {
  const LooseTaskCreatePage({super.key});

  @override
  ConsumerState<LooseTaskCreatePage> createState() =>
      _LooseTaskCreatePageState();
}

class _LooseTaskCreatePageState extends ConsumerState<LooseTaskCreatePage> {
  final _title = TextEditingController();
  String _kind = 'repair';
  TaskUnitOption? _unit;
  String? _assignee;
  DateTime? _due;
  int? _cost;
  String _priority = 'med';
  int? _points;
  LooseStatus _status = LooseStatus.todo;
  bool _busy = false;
  Map<String, String> _errors = const {};

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _pickUnit() async {
    final picked = await showWorkUnitPicker(context, linked: _unit != null);
    if (picked == null || !mounted) return;
    setState(() => _unit = picked.unit);
  }

  Future<void> _pickAssignee() async {
    final members = ref.read(teamMembersProvider).valueOrNull ?? const [];
    final picked = await showWorkPicker<String>(
      context,
      title: 'Giao cho',
      options: [for (final m in members) WorkOption(m.userId, m.name)],
      selected: _assignee,
      noneLabel: '— Chưa giao —',
      searchable: members.length > 8,
    );
    if (picked == null || !mounted) return;
    setState(() => _assignee = picked.value);
  }

  Future<void> _pickDue() async {
    final today = VnTime.today();
    final d = await pickOmniDate(
      context: context,
      initialDate: _due ?? today,
      firstDate: today.subtract(const Duration(days: 365)),
      lastDate: today.add(const Duration(days: 730)),
      helpText: 'Hạn',
    );
    if (d != null && mounted) {
      setState(() {
        _due = DateTime(d.year, d.month, d.day);
        _errors = {..._errors}..remove('due_date');
      });
    }
  }

  Future<void> _pickCost() async {
    final v = await showOmniMoneyKeypad(
      context: context,
      title: 'Chi phí vật tư, thuê ngoài',
      initial: _cost,
    );
    if (v != null && mounted) {
      setState(() {
        _cost = v > 0 ? v : null;
        _errors = {..._errors}..remove('cost');
      });
    }
  }

  Future<void> _pickPriority() async {
    final picked = await showWorkPicker<String>(
      context,
      title: 'Ưu tiên',
      options: [
        for (final e in kLoosePriorities.entries) WorkOption(e.key, e.value),
      ],
      selected: _priority,
    );
    final v = picked?.value;
    if (v != null && mounted) setState(() => _priority = v);
  }

  Future<void> _pickPoints(int fallback) async {
    final typed = await showOmniPrompt(
      context: context,
      title: 'Điểm KPI',
      confirmLabel: 'Xong',
      initialValue: '${_points ?? fallback}',
      maxLength: 6,
      fieldKey: const ValueKey('loose-new-points-input'),
    );
    if (typed == null || !mounted) return;
    final n = int.tryParse(typed.replaceAll(RegExp(r'[^0-9]'), ''));
    if (n == null || n > 100000) return;
    setState(() => _points = n);
  }

  Future<void> _pickStatus() async {
    final picked = await showWorkPicker<LooseStatus>(
      context,
      title: 'Trạng thái',
      options: [for (final s in LooseStatus.values) WorkOption(s, s.label)],
      selected: _status,
    );
    final v = picked?.value;
    if (v != null && mounted) setState(() => _status = v);
  }

  Future<void> _submit({
    required String planId,
    required int defaultPoints,
    required bool canPoints,
  }) async {
    final title = _title.text.trim();
    if (title.isEmpty) {
      setState(() => _errors = {'title': 'Cần nhập việc cần làm.'});
      return;
    }
    if (_busy) return;
    setState(() {
      _busy = true;
      _errors = const {};
    });
    final messenger = ScaffoldMessenger.maybeOf(context);
    final navigator = Navigator.of(context);
    try {
      final res = await ref
          .read(workServicesActionsProvider)
          .createLooseTask(
            body: looseCreateBody(
              title: title,
              projectId: planId,
              kind: _kind,
              cost: _cost,
              assigneeId: _assignee,
              due: _due,
              priority: _priority,
              status: _status,
            ),
            unitId: _unit?.id,
            points: canPoints && _points != null && _points != defaultPoints
                ? _points
                : null,
          );
      showOmniToast(
        null,
        res.failed.isEmpty
            ? 'Đã tạo việc.'
            : 'Đã tạo việc nhưng chưa lưu được ${res.failed.join(', ')}. '
                  'Mở việc để sửa lại.',
        messenger: messenger,
      );
      navigator.pop();
    } on ValidationException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _errors = {
          for (final f in e.errors.keys) f: e.errors[f]!.firstOrNull ?? '',
        };
      });
      final known = {'title', 'due_date', 'cost', 'loose_kind'};
      if (!e.errors.keys.any(known.contains)) {
        showOmniToast(null, humanError(e), messenger: messenger);
      }
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      showOmniToast(null, humanError(e), messenger: messenger);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!Vocab.catalogs.hasFlow(IndustryFlow.loose) ||
        isNoWorkflowError(ref.watch(loosePlanIdProvider).error)) {
      return const NoWorkflowPage(
        title: 'Việc lẻ',
        stateKey: ValueKey('loose-no-workflow'),
      );
    }
    final planId = ref.watch(loosePlanIdProvider).valueOrNull ?? '';
    final plan = planId.isEmpty
        ? null
        : ref.watch(planProvider(planId)).valueOrNull;
    final perms = ref.watch(planPermissionsProvider);
    final session = ref.watch(sessionProvider);
    final canManage = plan != null && perms.canManage(plan);
    final canPoints = canManage && session.apiSupports('tasks.points');
    // Tìm cây gọi `/kho/units`: cần capability `kho` + `kho.read` (web
    // `canSeeStock`).
    final canSeeStock =
        session.apiSupports('kho') && session.policy.can('kho.read');
    final defaultPoints = plan?.defaultPoints ?? 0;
    final members = ref.watch(teamMembersProvider).valueOrNull ?? const [];
    final who = _assignee == null
        ? null
        : members
                  .where((m) => m.userId == _assignee)
                  .map((m) => m.name)
                  .firstOrNull ??
              _assignee;

    String dueText(DateTime d) =>
        '${workWeekday(d)}, ${d.day.toString().padLeft(2, '0')}/'
        '${d.month.toString().padLeft(2, '0')}';

    final body = ListView(
      key: const ValueKey('loose-new-form'),
      padding: EdgeInsets.fromLTRB(
        OmniSpacing.lg,
        OmniSpacing.md,
        OmniSpacing.lg,
        OmniDockLayer.listBottom(context),
      ),
      children: [
        OmniGroupSection(
          children: [
            OmniGroupField(
              label: 'Việc cần làm',
              required: true,
              error: _errors['title'],
              child: TextField(
                key: const ValueKey('loose-new-title'),
                controller: _title,
                maxLength: 255,
                enabled: !_busy,
                autofocus: true,
                textCapitalization: TextCapitalization.sentences,
                onChanged: (_) {
                  if (_errors.containsKey('title')) {
                    setState(() => _errors = {..._errors}..remove('title'));
                  }
                },
                style: OmniType.body,
                decoration: omniBareDecoration(
                  const InputDecoration(
                    hintText: 'Thay 2 búa mòn ở quãng cao',
                    counterText: '',
                  ),
                ),
              ),
            ),
          ],
        ),
        const WorkHeader('Loại việc'),
        Wrap(
          key: const ValueKey('loose-new-kinds'),
          spacing: OmniSpacing.sm,
          runSpacing: OmniSpacing.sm,
          children: [
            for (final e in kLooseKinds.entries)
              OmniChoicePill(
                key: ValueKey('loose-new-kind-${e.key}'),
                label: e.value,
                selected: _kind == e.key,
                onTap: _busy ? null : () => setState(() => _kind = e.key),
              ),
          ],
        ),
        if (_errors['loose_kind'] != null)
          WorkErrorLine(text: _errors['loose_kind']!),
        const SizedBox(height: OmniSpacing.lg),
        OmniGroupSection(
          dividerIndent: 14,
          children: [
            if (canSeeStock || _unit != null)
              OmniGroupRow(
                key: const ValueKey('loose-new-unit'),
                title: Vocab.unitNounCap,
                value: _unit?.label ?? '— Không gắn với ${Vocab.unit} nào —',
                error: _errors['unit_id'],
                onTap: _busy || !canSeeStock ? null : _pickUnit,
              ),
            OmniGroupRow(
              key: const ValueKey('loose-new-assignee'),
              title: 'Giao cho',
              value: who ?? '— Chưa giao —',
              error: _errors['assignee_ids'],
              onTap: _busy ? null : _pickAssignee,
            ),
            OmniGroupRow(
              key: const ValueKey('loose-new-due'),
              title: 'Hạn',
              value: _due == null ? 'Chưa đặt' : dueText(_due!),
              error: _errors['due_date'],
              onTap: _busy ? null : _pickDue,
            ),
            OmniGroupRow(
              key: const ValueKey('loose-new-cost'),
              title: 'Chi phí vật tư, thuê ngoài',
              subtitle: 'Tự cộng vào chi phí ${Vocab.refurb} của ${Vocab.unit}',
              value: _cost == null ? 'Thêm' : Formatters.vnd(_cost),
              error: _errors['cost'],
              onTap: _busy ? null : _pickCost,
            ),
          ],
        ),
        const SizedBox(height: OmniSpacing.md),
        OmniGroupSection(
          dividerIndent: 14,
          children: [
            OmniGroupRow(
              key: const ValueKey('loose-new-priority'),
              title: 'Ưu tiên',
              value: kLoosePriorities[_priority],
              onTap: _busy ? null : _pickPriority,
            ),
            if (canPoints)
              OmniGroupRow(
                key: const ValueKey('loose-new-points'),
                title: 'Điểm KPI',
                value: '${_points ?? defaultPoints}',
                onTap: _busy ? null : () => _pickPoints(defaultPoints),
              ),
            OmniGroupRow(
              key: const ValueKey('loose-new-status'),
              title: 'Trạng thái',
              value: _status.label,
              onTap: _busy ? null : _pickStatus,
            ),
          ],
        ),
        const WorkNoteLine(
          icon: LucideIcons.info,
          text: 'Việc lẻ ngoài quy trình, vẫn tính điểm KPI',
        ),
      ],
    );

    return Scaffold(
      appBar: const OmniAppBar(
        title: 'Việc lẻ mới',
        showAccount: false,
        close: true,
      ),
      body: OmniDockLayer(
        body: body,
        dock: OmniBottomDock(
          key: const ValueKey('loose-new-dock'),
          action: FilledButton(
            key: const ValueKey('loose-new-submit'),
            onPressed: _busy || planId.isEmpty
                ? null
                : () => _submit(
                    planId: planId,
                    defaultPoints: defaultPoints,
                    canPoints: canPoints,
                  ),
            child: const Text('Tạo việc', maxLines: 1),
          ),
        ),
      ),
    );
  }
}
