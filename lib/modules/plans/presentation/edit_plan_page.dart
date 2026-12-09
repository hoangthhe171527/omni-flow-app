import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/error/app_exception.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../../security/session/session_controller.dart';
import '../application/plans_providers.dart';
import '../data/plan_cover_upload.dart';
import '../data/plans_api.dart';
import '../domain/plan.dart';
import '../domain/team.dart';
import 'plan_fields_page.dart';
import 'plan_members_page.dart';
import 'plan_statuses_page.dart';
import 'widgets/cover_picker.dart';

/// Khả năng API của KPI điểm (`tasks.points`): thiếu thì không có ô điểm và
/// KHÔNG gửi `default_points` (web `project-form-dialog.tsx`).
const _pointsCapability = 'tasks.points';

/// Điểm KPI mặc định hợp lệ: số nguyên 0–100.000 (`UpdateProjectRequest`
/// `default_points` integer min:0 max:100000). Sai thì null.
int? parseDefaultPoints(String raw) {
  final v = int.tryParse(raw.trim().replaceAll('.', ''));
  if (v == null || v < 0 || v > 100000) return null;
  return v;
}

/// Nút "Lưu" của các màn sửa kế hoạch: nút đặc full ngang trong khay đáy
/// (header sạch, duyệt 09/12/2026 — vùng ngón cái, không trên thanh trên).
class PlanSaveAction extends StatelessWidget {
  const PlanSaveAction({
    super.key,
    required this.saving,
    required this.onPressed,
  });

  final bool saving;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => FilledButton(
    key: const ValueKey('plan-save'),
    onPressed: saving ? null : onPressed,
    child: saving
        ? const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator.adaptive(strokeWidth: 2),
          )
        : const Text('Lưu', maxLines: 1),
  );
}

/// Khay đáy chỉ có nút Lưu ([PlanSaveAction]).
OmniBottomDock planSaveDock({
  required bool saving,
  required VoidCallback? onPressed,
  List<Widget> extra = const [],
}) => OmniBottomDock(
  key: const ValueKey('plan-save-dock'),
  extra: extra,
  action: PlanSaveAction(saving: saving, onPressed: onPressed),
);

/// Gửi một [PlanPatch], làm mới kế hoạch và tab Việc, rồi đóng màn. Lỗi thì
/// hiện câu của server và ở lại.
Future<bool> savePlanPatch(
  BuildContext context,
  String planId,
  PlanPatch patch,
) async {
  final container = ProviderScope.containerOf(context);
  final messenger = ScaffoldMessenger.of(context);
  final navigator = Navigator.of(context);
  try {
    await container.read(plansApiProvider).updatePlan(planId, patch);
    container.invalidate(planProvider(planId));
    container.invalidate(teamsWithPlansProvider);
    if (navigator.canPop()) navigator.pop(true);
    return true;
  } on AppException catch (error) {
    showOmniToast(null, error.message, messenger: messenger);
    return false;
  }
}

/// Sửa dự án (artifact viec-du-an-form, web `project-form-dialog.tsx`): ảnh
/// nền, tên, mô tả, điểm KPI mặc định, team phụ trách; Thành viên, Trường
/// tuỳ chỉnh, Trạng thái công việc là màn con. Chỉ gửi khoá đã đổi.
class EditPlanPage extends ConsumerStatefulWidget {
  const EditPlanPage({super.key, required this.planId});

  final String planId;

  @override
  ConsumerState<EditPlanPage> createState() => _EditPlanPageState();
}

class _EditPlanPageState extends ConsumerState<EditPlanPage> {
  final _name = TextEditingController();
  final _description = TextEditingController();
  final _points = TextEditingController();
  Plan? _plan;

  /// Team đã chọn: null = chưa đổi; '' = "Chưa xếp team".
  String? _teamId;
  String? _teamName;

  /// Lỗi 422 dưới đúng ô (`errors.<field>`).
  Map<String, String> _fieldErrors = const {};
  String? _coverPath;
  bool _removeCover = false;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    _points.dispose();
    super.dispose();
  }

  PlanPatch? _patch() {
    final plan = _plan;
    if (plan == null) return null;
    final name = _name.text.trim();
    if (name.isEmpty) return null;
    final description = _description.text.trim();
    final points = _hasPoints ? parseDefaultPoints(_points.text) : null;
    if (_hasPoints && points == null) return null;
    final team = _teamId ?? '';
    final teamChanged = _teamId != null && team != (plan.teamId ?? '');
    final patch = PlanPatch(
      name: name == plan.name ? null : name,
      description: description == (plan.description ?? '').trim()
          ? null
          : description,
      teamId: teamChanged && team.isNotEmpty ? team : null,
      clearTeam: teamChanged && team.isEmpty,
      defaultPoints: points == null || points == plan.defaultPoints
          ? null
          : points,
    );

    return patch.isEmpty ? null : patch;
  }

  Future<void> _confirmLeave() async {
    final leave = await showOmniConfirm(
      context: context,
      title: 'Bỏ thay đổi?',
      message: 'Những gì đã sửa sẽ mất.',
      confirmLabel: 'Bỏ',
      cancelLabel: 'Tiếp tục sửa',
      destructive: true,
    );
    if (leave && mounted) Navigator.of(context).pop();
  }

  bool get _hasPoints =>
      ref.read(sessionProvider).apiSupports(_pointsCapability);

  Future<void> _pickTeam() async {
    final groups = await ref.read(teamsWithPlansProvider.future);
    if (!mounted) return;
    final teams = <Team>[
      for (final g in groups)
        if (!g.synthetic && g.team.id.isNotEmpty) g.team,
    ];
    final current = _teamId ?? _plan?.teamId ?? '';
    final picked = await showOmniSheet<Team>(
      context: context,
      builder: (sheet) => OmniSheetBody(
        header: const OmniSheetHeader(title: 'Team phụ trách'),
        children: [
          OmniGroupSection(
            dividerIndent: 16,
            children: [
              for (final t in [
                ...teams,
                const Team(id: '', name: 'Chưa xếp team'),
              ])
                OmniGroupRow(
                  key: ValueKey('edit-plan-team-${t.id}'),
                  title: t.name,
                  selected: t.id == current,
                  chevron: false,
                  onTap: () => Navigator.of(sheet).pop(t),
                ),
            ],
          ),
        ],
      ),
    );
    if (picked != null && mounted) {
      setState(() {
        _teamId = picked.id;
        _teamName = picked.id.isEmpty ? null : picked.name;
        _fieldErrors = {..._fieldErrors}..remove('team_id');
      });
    }
  }

  bool get _coverChanged {
    final plan = _plan;
    if (plan == null) return false;
    return _coverPath != null ||
        (_removeCover && resolveProjectCoverUrl(plan.cover) != null);
  }

  Future<void> _save() async {
    final patch = _patch();
    if (patch == null && !_coverChanged) return;
    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    try {
      if (patch != null) {
        _plan = await ref
            .read(plansApiProvider)
            .updatePlan(widget.planId, patch);
      }
      if (_coverPath case final path?) {
        await ref.read(planCoverApiProvider).upload(widget.planId, path);
      } else if (_removeCover) {
        await ref.read(planCoverApiProvider).remove(widget.planId);
      }
      ref.invalidate(planProvider(widget.planId));
      ref.invalidate(teamsWithPlansProvider);
      if (!mounted) return;
      if (navigator.canPop()) {
        navigator.pop(true);
      } else {
        setState(() => _saving = false);
      }
    } on ValidationException catch (error) {
      // 422: lỗi dưới đúng ô, không chỉ toast.
      if (!mounted) return;
      setState(() {
        _saving = false;
        _fieldErrors = {
          for (final e in error.errors.entries)
            if (e.value.isNotEmpty) e.key: e.value.first,
        };
        _error = _fieldErrors.isEmpty ? error.message : null;
      });
    } on AppException catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = error.message;
      });
      showOmniToast(null, error.message, messenger: messenger);
    } on Object {
      if (!mounted) return;
      const message = 'Chưa lưu được ảnh nền. Vui lòng thử lại.';
      setState(() {
        _saving = false;
        _error = message;
      });
      showOmniToast(null, message, messenger: messenger);
    }
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(planProvider(widget.planId));
    final loaded = async.valueOrNull;
    if (loaded != null && _plan == null) {
      _plan = loaded;
      _name.text = loaded.name;
      _description.text = loaded.description ?? '';
      _points.text = '${loaded.defaultPoints}';
    }
    final scheme = Theme.of(context).colorScheme;
    final patch = _patch();
    final canSave = !_saving && (patch != null || _coverChanged);

    // Rời màn khi đã sửa: hỏi trước (khuôn 4), lưu xong thì pop thẳng.
    final dirty =
        _plan != null &&
        (patch != null || _coverChanged || _name.text.trim().isEmpty);
    return PopScope(
      canPop: !dirty || _saving,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmLeave();
      },
      child: Scaffold(
        appBar: OmniAppBar(
          title: 'Sửa dự án',
          fallbackBack: () => context.go('/plans/${widget.planId}'),
        ),
        body: _plan == null
            ? OmniAsyncView(
                value: async,
                onRetry: () => ref.invalidate(planProvider(widget.planId)),
                data: (_) => const SizedBox.shrink(),
              )
            : OmniDockLayer(
                dock: planSaveDock(
                  saving: _saving,
                  onPressed: canSave ? _save : null,
                ),
                body: ListView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: EdgeInsets.fromLTRB(
                    16,
                    OmniGroupSection.gap,
                    16,
                    OmniDockLayer.listBottom(context),
                  ),
                  children: [
                    // Ảnh nền là khung xem trước, tên kế hoạch đè lên bằng viên
                    // kính — đổi tên là thấy ngay.
                    CoverPicker(
                      localPath: _coverPath,
                      remoteUrl: _removeCover
                          ? null
                          : resolveProjectCoverUrl(_plan?.cover),
                      title: _name.text.trim(),
                      busy: _saving && _coverChanged,
                      onPicked: (path) => setState(() {
                        _coverPath = path;
                        _removeCover = false;
                        _error = null;
                      }),
                      onRemove: _coverPath != null
                          ? () => setState(() => _coverPath = null)
                          : resolveProjectCoverUrl(_plan?.cover) != null &&
                                !_removeCover
                          ? () => setState(() => _removeCover = true)
                          : null,
                      onError: (message) => setState(() => _error = message),
                    ),
                    const SizedBox(height: OmniGroupSection.gap),
                    OmniGroupSection(
                      dividerIndent: 14,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'Tên dự án',
                                style: OmniType.caption.copyWith(
                                  fontWeight: FontWeight.w600,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                              const SizedBox(height: 4),
                              TextField(
                                key: const Key('edit-plan-name'),
                                controller: _name,
                                maxLength: 255,
                                textCapitalization:
                                    TextCapitalization.sentences,
                                decoration: InputDecoration(
                                  hintText: 'VD: Ra mắt sản phẩm Q3',
                                  isDense: true,
                                  filled: false,
                                  contentPadding: const EdgeInsets.symmetric(
                                    vertical: 4,
                                  ),
                                  border: InputBorder.none,
                                  enabledBorder: InputBorder.none,
                                  focusedBorder: InputBorder.none,
                                  counterText: _name.text.length > 204
                                      ? null
                                      : '',
                                ),
                                onChanged: (_) => setState(() {}),
                              ),
                              if (_fieldErrors['name'] case final e?)
                                _FieldError(e),
                            ],
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'Mô tả',
                                style: OmniType.caption.copyWith(
                                  fontWeight: FontWeight.w600,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                              const SizedBox(height: 4),
                              TextField(
                                controller: _description,
                                minLines: 3,
                                maxLines: 6,
                                maxLength: 2000,
                                textCapitalization:
                                    TextCapitalization.sentences,
                                decoration: InputDecoration(
                                  hintText: 'Mục tiêu, phạm vi…',
                                  isDense: true,
                                  filled: false,
                                  contentPadding: const EdgeInsets.symmetric(
                                    vertical: 4,
                                  ),
                                  border: InputBorder.none,
                                  enabledBorder: InputBorder.none,
                                  focusedBorder: InputBorder.none,
                                  counterText: _description.text.length > 1600
                                      ? null
                                      : '',
                                ),
                                onChanged: (_) => setState(() {}),
                              ),
                            ],
                          ),
                        ),
                        if (_hasPoints)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  'Điểm KPI mặc định mỗi việc',
                                  style: OmniType.caption.copyWith(
                                    fontWeight: FontWeight.w600,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                TextField(
                                  key: const Key('edit-plan-points'),
                                  controller: _points,
                                  keyboardType: TextInputType.number,
                                  decoration: const InputDecoration(
                                    isDense: true,
                                    filled: false,
                                    contentPadding: EdgeInsets.symmetric(
                                      vertical: 4,
                                    ),
                                    border: InputBorder.none,
                                    enabledBorder: InputBorder.none,
                                    focusedBorder: InputBorder.none,
                                  ),
                                  onChanged: (_) => setState(() {}),
                                ),
                                if (_fieldErrors['default_points'] ??
                                        (parseDefaultPoints(_points.text) ==
                                                null
                                            ? 'Điểm KPI mặc định phải là số '
                                                  'nguyên từ 0 đến 100.000'
                                            : null)
                                    case final e?)
                                  _FieldError(e)
                                else
                                  Text(
                                    '0 = kế hoạch không dùng điểm',
                                    style: OmniType.caption.copyWith(
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        OmniGroupRow(
                          key: const Key('edit-plan-team'),
                          title: 'Team phụ trách',
                          value: _teamId != null
                              ? (_teamName ?? 'Chưa xếp team')
                              : (_plan!.teamName ??
                                    ((_plan!.teamId ?? '').isEmpty
                                        ? 'Chưa xếp team'
                                        : 'Cần xếp lại team')),
                          error: _fieldErrors['team_id'],
                          chevron: true,
                          onTap: _saving ? null : _pickTeam,
                        ),
                      ],
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: OmniSpacing.sm),
                      Text(
                        _error!,
                        style: OmniType.caption.copyWith(
                          color: OmniColors.dangerTextOf(context),
                        ),
                      ),
                    ],
                    // Màn con (artifact viec-du-an-form): Thành viên, Trường
                    // tuỳ chỉnh — trước nằm ở ⋯ bảng (viec-bang-menu gom lại).
                    const SizedBox(height: OmniGroupSection.gap),
                    OmniGroupSection(
                      dividerIndent: 16,
                      children: [
                        OmniGroupRow(
                          key: const Key('edit-plan-members'),
                          title: 'Thành viên',
                          value:
                              '${{..._plan!.memberIds, ?_plan!.ownerId}.length}',
                          chevron: true,
                          onTap: () => Navigator.of(context).push(
                            omniPageRoute<bool>(
                              context: context,
                              builder: (_) =>
                                  PlanMembersPage(planId: widget.planId),
                            ),
                          ),
                        ),
                        OmniGroupRow(
                          key: const Key('edit-plan-fields'),
                          title: 'Trường tuỳ chỉnh',
                          value: '${_plan!.customFields.length}',
                          chevron: true,
                          onTap: () => Navigator.of(context).push(
                            omniPageRoute<bool>(
                              context: context,
                              builder: (_) =>
                                  PlanFieldsPage(planId: widget.planId),
                            ),
                          ),
                        ),
                        OmniGroupRow(
                          key: const Key('edit-plan-statuses'),
                          title: 'Trạng thái công việc',
                          value: '${_plan!.effectiveStatuses.length}',
                          chevron: true,
                          onTap: () => Navigator.of(context).push(
                            omniPageRoute<bool>(
                              context: context,
                              builder: (_) =>
                                  PlanStatusesPage(planId: widget.planId),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}

/// Lỗi dưới một ô (422 `errors.<field>` hoặc kiểm tại chỗ).
class _FieldError extends StatelessWidget {
  const _FieldError(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 2),
    child: Text(
      text,
      style: OmniType.caption.copyWith(color: OmniColors.dangerTextOf(context)),
    ),
  );
}
