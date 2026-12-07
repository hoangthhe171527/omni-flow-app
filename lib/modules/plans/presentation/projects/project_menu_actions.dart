import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/config/web_links.dart';
import '../../../../core/error/app_exception.dart';
import '../../../../core/utils/copy_link.dart';
import '../../../../design/components/components.dart';
import '../../../../security/session/api_capabilities.dart';
import '../../../tasks/application/tasks_providers.dart';
import '../../../tasks/tasks.dart' show showLabelsSheet;
import '../../../team/team.dart';
import '../../application/plans_providers.dart';
import '../../application/project_actions.dart';
import '../../domain/plan.dart';
import '../../domain/team.dart';
import '../../routes.dart';
import '../edit_plan_page.dart';
import '../widgets/transfer_owner_sheet.dart';
import 'project_menu_sheet.dart';

/// Quyền của ⋯ dự án cho [plan] — một chỗ cho trang Dự án và mọi lối khác.
ProjectMenuRights projectMenuRightsOf(
  WidgetRef ref,
  Plan plan, {
  bool? favorite,
}) {
  final rights = ref.read(planPermissionsProvider);
  final favSupported = ref.read(
    apiSupportsProvider(ApiCapability.projectFavorite),
  );
  final transferSupported = ref.read(
    apiSupportsProvider(ApiCapability.projectTransferOwner),
  );
  // "Chuyển chủ…" chỉ khi còn ứng viên tra được tên (web quyết định 3).
  final candidates = transferOwnerCandidates(
    plan,
    ref.read(teamMemberByIdProvider),
  );
  return ProjectMenuRights(
    canManage: rights.canManage(plan),
    canDelete: rights.canDelete(plan),
    canTransfer:
        transferSupported &&
        !plan.isTemplate &&
        rights.canTransferOwner(plan) &&
        candidates.isNotEmpty,
    canWrite: rights.canWrite,
    favorite: favSupported ? (favorite ?? plan.isFavorite ?? false) : null,
    canViewLabels: ref.read(taskAccessProvider).canReadLabels,
  );
}

/// Mở ⋯ dự án (artifact viec-du-an-menu) rồi làm mục đã chọn. Ghi đi qua
/// [ProjectActions]; mọi lỗi API hiện nguyên lời của server.
Future<void> openProjectMenu(
  BuildContext context,
  WidgetRef ref,
  Plan plan, {
  bool? favorite,
}) async {
  final rights = projectMenuRightsOf(ref, plan, favorite: favorite);
  final action = await showProjectMenuSheet(
    context,
    plan: plan,
    rights: rights,
  );
  if (action == null || !context.mounted) return;
  await runProjectMenuAction(context, ref, plan, action, rights: rights);
}

/// Làm một mục của ⋯ dự án.
Future<void> runProjectMenuAction(
  BuildContext context,
  WidgetRef ref,
  Plan plan,
  ProjectMenuAction action, {
  required ProjectMenuRights rights,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final navigator = Navigator.of(context);
  final router = GoRouter.maybeOf(context);
  final actions = ref.read(projectActionsProvider);

  Future<void> run(Future<void> Function() body) async {
    try {
      await body();
    } on AppException catch (e) {
      showOmniToast(null, e.message, messenger: messenger);
    }
  }

  switch (action) {
    case ProjectMenuAction.favorite:
      final next = !(rights.favorite ?? false);
      await run(() async {
        await actions.setFavorite(plan.id, next);
        showOmniToast(
          null,
          next ? 'Đã thêm vào yêu thích' : 'Đã bỏ yêu thích',
          messenger: messenger,
        );
      });
    case ProjectMenuAction.edit:
      // Đẩy trong navigator của tab: thanh tab giữ mục Dự án.
      await navigator.push(
        omniPageRoute<bool>(
          context: context,
          builder: (_) => EditPlanPage(planId: plan.id),
        ),
      );
    case ProjectMenuAction.duplicate:
      await run(() async {
        await actions.copy(plan.id, asTemplate: false);
        showOmniToast(null, 'Đã nhân bản dự án', messenger: messenger);
      });
    case ProjectMenuAction.saveTemplate:
      await run(() async {
        await actions.copy(plan.id, asTemplate: true);
        showOmniToast(null, 'Đã lưu thành mẫu', messenger: messenger);
      });
    case ProjectMenuAction.useTemplate:
      await run(() async {
        final created = await actions.useTemplate(plan.id);
        showOmniToast(
          null,
          'Đã tạo dự án từ mẫu',
          messenger: messenger,
          actionLabel: router == null ? null : 'Mở bảng',
          onAction: router == null
              ? null
              : () => router.pushNamed(
                  PlanRoutes.board,
                  pathParameters: {'id': created.id},
                ),
        );
      });
    case ProjectMenuAction.transferOwner:
      final candidates = transferOwnerCandidates(
        plan,
        ref.read(teamMemberByIdProvider),
      );
      final me = ref.read(planPermissionsProvider).userId;
      await showTransferOwnerSheet(
        context,
        plan: plan,
        candidates: candidates,
        isOwner: me != null && plan.ownerId == me,
      );
    case ProjectMenuAction.close:
      await run(() async {
        await actions.setStatus(plan.id, PlanStatus.done);
        showOmniToast(
          null,
          'Đã đóng dự án ${plan.name} — xem ở Đã xong',
          messenger: messenger,
        );
      });
    case ProjectMenuAction.reopen:
      await run(() async {
        await actions.setStatus(plan.id, PlanStatus.active);
        showOmniToast(
          null,
          'Đã mở lại dự án ${plan.name}',
          messenger: messenger,
        );
      });
    case ProjectMenuAction.archive:
      await run(() async {
        await actions.setStatus(plan.id, PlanStatus.archived);
        showOmniToast(
          null,
          'Đã lưu trữ dự án ${plan.name} — xem ở Lưu trữ',
          messenger: messenger,
        );
      });
    case ProjectMenuAction.moveTeam:
      await _moveTeam(context, ref, plan);
    case ProjectMenuAction.labels:
      await showLabelsSheet(context);
    case ProjectMenuAction.copyLink:
      await copyLinkToClipboard(messenger, WebLinks.plan(plan.id));
    case ProjectMenuAction.report:
      // Báo cáo kế hoạch = phân đoạn Tổng quan của bảng (VIEC-1 gộp màn
      // Báo cáo kế hoạch cũ vào đó). Báo cáo Công việc chung là VIEC-8.
      await router?.pushNamed(
        PlanRoutes.board,
        pathParameters: {'id': plan.id},
        queryParameters: const {'view': 'overview'},
      );
    case ProjectMenuAction.delete:
      final ok = await showOmniConfirm(
        context: context,
        title: 'Xoá dự án “${plan.name}”?',
        message: plan.taskCount == 0
            ? 'Khôi phục được ở Thùng rác.'
            : '${plan.taskCount} công việc cũng bị xoá. Khôi phục được ở '
                  'Thùng rác.',
        confirmLabel: 'Xoá dự án',
        destructive: true,
      );
      if (!ok) return;
      await run(() async {
        await actions.delete(plan.id);
        showOmniToast(null, 'Đã xoá dự án', messenger: messenger);
      });
  }
}

/// Chuyển team (artifact viec-du-an-menu › Chuyển team): danh sách team của
/// `GET /teams` + "Chưa xếp team"; chọn đúng team đang ở thì không gửi.
Future<void> _moveTeam(BuildContext context, WidgetRef ref, Plan plan) async {
  final messenger = ScaffoldMessenger.of(context);
  final List<TeamWithPlans> groups;
  try {
    groups = await ref.read(teamsWithPlansProvider.future);
  } on AppException catch (e) {
    showOmniToast(null, e.message, messenger: messenger);
    return;
  }
  if (!context.mounted) return;
  final teams = <Team>[
    for (final g in groups)
      if (!g.synthetic && g.team.id.isNotEmpty) g.team,
    const Team(id: '', name: 'Chưa xếp team'),
  ];
  final current = plan.teamId ?? '';
  final picked = await showOmniSheet<Team>(
    context: context,
    builder: (sheet) => OmniSheetBody(
      header: OmniSheetHeader(title: 'Chuyển team', subtitle: plan.name),
      children: [
        OmniGroupSection(
          dividerIndent: 16,
          children: [
            for (final t in teams)
              OmniGroupRow(
                key: ValueKey('move-team-${t.id}'),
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
  if (picked == null || picked.id == current) return;
  try {
    await ref.read(projectActionsProvider).moveTeam(plan.id, picked.id);
    showOmniToast(
      null,
      picked.id.isEmpty
          ? 'Đã đưa “${plan.name}” ra khỏi team.'
          : 'Đã chuyển “${plan.name}” sang ${picked.name}.',
      messenger: messenger,
    );
  } on AppException catch (e) {
    showOmniToast(null, e.message, messenger: messenger);
  }
}
