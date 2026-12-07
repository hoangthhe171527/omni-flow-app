import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/error/app_exception.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../application/plans_providers.dart';
import '../data/plan_cover_upload.dart';
import '../data/plans_api.dart';
import '../domain/plan.dart';
import 'plan_fields_page.dart';
import 'plan_members_page.dart';
import 'widgets/cover_picker.dart';

/// Nút "Lưu" trên thanh trên của các màn sửa kế hoạch (cùng kiểu
/// `EditSectionsPage`).
class PlanSaveAction extends StatelessWidget {
  const PlanSaveAction({
    super.key,
    required this.saving,
    required this.onPressed,
  });

  final bool saving;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => TextButton(
    // Chữ màu chủ đạo trong viên kính của thanh trên — không nút tô đặc.
    onPressed: saving ? null : onPressed,
    style: TextButton.styleFrom(
      minimumSize: const Size(44, 44),
      padding: const EdgeInsets.symmetric(horizontal: 16),
      shape: const StadiumBorder(),
      textStyle: OmniType.body.copyWith(fontWeight: FontWeight.w600),
    ),
    child: saving
        ? const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator.adaptive(strokeWidth: 2),
          )
        : const Text('Lưu'),
  );
}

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

/// Sửa tên, mô tả, nền của kế hoạch. Chỉ gửi khoá đã đổi.
class EditPlanPage extends ConsumerStatefulWidget {
  const EditPlanPage({super.key, required this.planId});

  final String planId;

  @override
  ConsumerState<EditPlanPage> createState() => _EditPlanPageState();
}

class _EditPlanPageState extends ConsumerState<EditPlanPage> {
  final _name = TextEditingController();
  final _description = TextEditingController();
  Plan? _plan;
  String? _coverPath;
  bool _removeCover = false;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    super.dispose();
  }

  PlanPatch? _patch() {
    final plan = _plan;
    if (plan == null) return null;
    final name = _name.text.trim();
    if (name.isEmpty) return null;
    final description = _description.text.trim();
    final patch = PlanPatch(
      name: name == plan.name ? null : name,
      description: description == (plan.description ?? '').trim()
          ? null
          : description,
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
          title: 'Sửa kế hoạch',
          fallbackBack: () => context.go('/plans/${widget.planId}'),
          actions: [
            PlanSaveAction(saving: _saving, onPressed: canSave ? _save : null),
          ],
        ),
        body: _plan == null
            ? OmniAsyncView(
                value: async,
                onRetry: () => ref.invalidate(planProvider(widget.planId)),
                data: (_) => const SizedBox.shrink(),
              )
            : ListView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(
                  16,
                  OmniGroupSection.gap,
                  16,
                  OmniSpacing.bottomSafe,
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
                              'Tên kế hoạch',
                              style: OmniType.caption.copyWith(
                                fontWeight: FontWeight.w600,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 4),
                            TextField(
                              controller: _name,
                              maxLength: 255,
                              textCapitalization: TextCapitalization.sentences,
                              decoration: InputDecoration(
                                hintText: 'Nhập tên kế hoạch…',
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
                              textCapitalization: TextCapitalization.sentences,
                              decoration: InputDecoration(
                                hintText: 'Kế hoạch này dùng để làm gì',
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
                    ],
                  ),
                ],
              ),
      ),
    );
  }
}
