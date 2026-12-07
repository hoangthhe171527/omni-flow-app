import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../design/components/components.dart';
import '../../domain/plan.dart';

/// Một mục của ⋯ dự án (artifact viec-du-an-menu).
///
/// VIEC-1 dời khỏi ⋯ bảng các mục Chuyển chủ, Đóng / Mở lại, Chuyển team,
/// Nhãn màu, Sao chép liên kết, Báo cáo kế hoạch — chúng sống ở đây.
enum ProjectMenuAction {
  favorite,
  edit,
  duplicate,
  saveTemplate,
  transferOwner,
  close,
  reopen,
  archive,
  moveTeam,
  labels,
  copyLink,
  report,
  delete,
  useTemplate,
}

/// Những gì người đang đăng nhập được làm với dự án đang mở menu. Mỗi mục
/// chỉ hiện khi API cho làm (xem `PlanPermissions`).
class ProjectMenuRights {
  const ProjectMenuRights({
    required this.canManage,
    required this.canDelete,
    required this.canTransfer,
    required this.canWrite,
    this.favorite,
    this.canViewLabels = false,
  });

  /// Chủ / quản lý dự án hoặc `manage.all` (+ `tasks.write`).
  final bool canManage;

  /// Chủ, dự án chưa có chủ, hoặc `manage.all` (API `DeleteProject`).
  final bool canDelete;

  /// Chủ hiện tại hoặc `manage.all`, có khả năng `projects.transfer_owner`
  /// và còn ứng viên (thành viên khác chủ).
  final bool canTransfer;

  /// `tasks.write` (Dùng mẫu này).
  final bool canWrite;

  /// Sao yêu thích hiện tại; null = API chưa có `projects.favorite` (ẩn mục).
  final bool? favorite;

  /// Đọc được danh mục nhãn (`system_options.read`).
  final bool canViewLabels;
}

/// Các nhóm mục theo quyền, đúng thứ tự artifact; nhóm rỗng bị bỏ.
List<List<ProjectMenuAction>> projectMenuGroups(
  Plan plan,
  ProjectMenuRights r,
) {
  if (plan.isTemplate) {
    return [
      for (final g in [
        [if (r.canWrite) ProjectMenuAction.useTemplate],
        [
          if (r.canManage) ProjectMenuAction.edit,
          if (r.canManage) ProjectMenuAction.duplicate,
        ],
        [if (r.canDelete) ProjectMenuAction.delete],
      ])
        if (g.isNotEmpty) g,
    ];
  }
  final status = plan.planStatus;
  return [
    for (final g in [
      [
        if (r.favorite != null) ProjectMenuAction.favorite,
        if (r.canManage) ProjectMenuAction.edit,
        if (r.canManage) ProjectMenuAction.duplicate,
        if (r.canManage) ProjectMenuAction.saveTemplate,
        if (r.canTransfer) ProjectMenuAction.transferOwner,
        if (r.canManage)
          status == PlanStatus.active
              ? ProjectMenuAction.close
              : ProjectMenuAction.reopen,
        if (r.canManage && status != PlanStatus.archived)
          ProjectMenuAction.archive,
      ],
      [
        if (r.canManage) ProjectMenuAction.moveTeam,
        if (r.canViewLabels) ProjectMenuAction.labels,
        ProjectMenuAction.copyLink,
        ProjectMenuAction.report,
      ],
      [if (r.canDelete) ProjectMenuAction.delete],
    ])
      if (g.isNotEmpty) g,
  ];
}

/// Số người trong dự án: chủ, `member_ids` và mọi khoá `member_roles`.
int projectMemberCount(Plan plan) => {
  if (plan.ownerId case final owner? when owner.isNotEmpty) owner,
  ...plan.memberIds,
  ...plan.memberRoles.keys,
}.length;

({IconData icon, String label, String? note}) _meta(
  ProjectMenuAction a,
  Plan plan,
  ProjectMenuRights r,
) => switch (a) {
  // Nhãn theo web `locales/vi/tasks.json` (`projects.*`, `board.*`).
  ProjectMenuAction.favorite => (
    icon: LucideIcons.star,
    label: r.favorite == true ? 'Bỏ yêu thích' : 'Thêm vào yêu thích',
    note: null,
  ),
  ProjectMenuAction.edit => (
    icon: LucideIcons.pencil,
    label: 'Sửa dự án',
    note: null,
  ),
  ProjectMenuAction.duplicate => (
    icon: LucideIcons.copy,
    label: 'Nhân bản',
    note: null,
  ),
  ProjectMenuAction.saveTemplate => (
    icon: LucideIcons.layoutTemplate,
    label: 'Lưu thành mẫu',
    note: null,
  ),
  ProjectMenuAction.transferOwner => (
    icon: LucideIcons.userCheck,
    label: 'Chuyển chủ…',
    note: null,
  ),
  ProjectMenuAction.close => (
    icon: LucideIcons.lock,
    label: 'Đóng dự án',
    note: 'sang Đã xong',
  ),
  ProjectMenuAction.reopen => (
    icon: LucideIcons.rotateCcw,
    label: 'Mở lại dự án',
    note: 'về Đang chạy',
  ),
  ProjectMenuAction.archive => (
    icon: LucideIcons.archive,
    label: 'Lưu trữ dự án',
    note: 'sang Lưu trữ',
  ),
  ProjectMenuAction.moveTeam => (
    icon: LucideIcons.users,
    label: 'Chuyển team',
    note: plan.teamName ?? 'Chưa xếp team',
  ),
  ProjectMenuAction.labels => (
    icon: LucideIcons.tag,
    label: 'Nhãn màu',
    note: null,
  ),
  ProjectMenuAction.copyLink => (
    icon: LucideIcons.link,
    label: 'Sao chép liên kết',
    note: null,
  ),
  ProjectMenuAction.report => (
    icon: LucideIcons.chartColumn,
    label: 'Báo cáo kế hoạch',
    note: null,
  ),
  ProjectMenuAction.delete => (
    icon: LucideIcons.trash2,
    label: 'Xoá dự án',
    note: 'vào thùng rác',
  ),
  ProjectMenuAction.useTemplate => (
    icon: LucideIcons.layoutTemplate,
    label: 'Dùng mẫu này',
    note: 'tạo dự án mới',
  ),
};

/// Mở ⋯ dự án; trả mục đã chọn hoặc null khi đóng.
Future<ProjectMenuAction?> showProjectMenuSheet(
  BuildContext context, {
  required Plan plan,
  required ProjectMenuRights rights,
}) => showOmniSheet<ProjectMenuAction>(
  context: context,
  builder: (sheet) {
    final groups = projectMenuGroups(plan, rights);
    return OmniSheetBody(
      semanticsLabel: 'Tuỳ chọn dự án',
      header: OmniSheetHeader(
        title: plan.name,
        subtitle: plan.isTemplate
            ? 'Mẫu · ${plan.sections.length} nhóm việc'
            : '${projectMemberCount(plan)} thành viên · '
                  '${plan.sections.length} nhóm việc · ${plan.taskCount} việc',
      ),
      children: [
        for (final group in groups)
          OmniGroupSection(
            children: [
              for (final a in group)
                Builder(
                  builder: (_) {
                    final m = _meta(a, plan, rights);
                    return OmniGroupRow(
                      key: ValueKey('project-menu-${a.name}'),
                      icon: m.icon,
                      title: m.label,
                      value: m.note,
                      destructive: a == ProjectMenuAction.delete,
                      accent: a == ProjectMenuAction.useTemplate,
                      chevron:
                          a == ProjectMenuAction.edit ||
                          a == ProjectMenuAction.moveTeam ||
                          a == ProjectMenuAction.report,
                      onTap: () => Navigator.of(sheet).pop(a),
                    );
                  },
                ),
            ],
          ),
      ],
    );
  },
);
