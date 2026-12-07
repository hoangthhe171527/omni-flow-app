import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'menu_sheet.dart';

/// Mục của menu ⋯ việc (artifact viec-the-menu; web chân `task-detail-sheet.tsx`).
///
/// Nhắc việc, Nhãn, Theo dõi nằm ở "Thông tin thêm"; Đổi tên = chạm tên việc;
/// Chuyển nhóm = dòng "Nhóm công việc" / nút "Chuyển sang" — không lặp ở đây.
enum TaskMenuAction {
  resolveIssue,
  copy,
  pin,
  unpin,
  copyLink,
  lock,
  unlock,
  archive,
  unarchive,
  delete,
}

/// Nhóm của menu ⋯ việc (≤ 7 mục, phá huỷ cuối, đỏ); nhóm rỗng bị bỏ.
///
/// - (Có cờ vấn đề) "Đã xử lý" ([canResolveIssue]).
/// - Nhân bản · Ghim lên đầu cột / Bỏ ghim ([canPin]) · Sao chép liên kết.
/// - Khoá việc / Mở khoá ([canLock]) · Lưu trữ / Bỏ lưu trữ.
/// - Xoá.
///
/// [canManage]: quản lý được việc (chủ / quản lý kế hoạch, `manage.all`;
/// việc cá nhân thì người tạo) + `tasks.write`. Không quản lý thì chỉ còn
/// "Sao chép liên kết" (web chỉ hiện chân sheet khi `canWrite &&
/// isTaskManager`; API chặn ghim, sao chép, xoá — `SetTaskPinned`,
/// `CopyTask`, `DeleteTask`).
///
/// Việc đã khoá ([locked]): server trả 423 cho ghim, lưu trữ, xoá; Nhân bản
/// vẫn được (`CopyTask`), Mở khoá theo [canLock].
List<List<TaskMenuAction>> taskMenuGroups({
  required bool canManage,
  required bool archived,
  bool canPin = false,
  bool pinned = false,
  bool canLock = false,
  bool locked = false,
  bool canResolveIssue = false,
}) {
  final edit = canManage && !locked;

  return [
    // Tắt cờ vấn đề: chỉ quản lý kế hoạch; việc khoá vẫn được (như bình luận).
    if (canResolveIssue) [TaskMenuAction.resolveIssue],
    [
      if (canManage) TaskMenuAction.copy,
      if (canPin && edit) pinned ? TaskMenuAction.unpin : TaskMenuAction.pin,
      TaskMenuAction.copyLink,
    ],
    [
      if (canLock) locked ? TaskMenuAction.unlock : TaskMenuAction.lock,
      if (edit) archived ? TaskMenuAction.unarchive : TaskMenuAction.archive,
    ],
    [if (edit) TaskMenuAction.delete],
  ].where((g) => g.isNotEmpty).toList();
}

/// Mở menu ⋯ việc dạng sheet (artifact viec-the-menu): tiêu đề là tên việc,
/// dòng phụ [subtitle] ("Tạo lúc … · Hạn …"). [copySheet]: Nhân bản mở
/// sheet chọn kế hoạch / nhóm (có `tasks.copy`); không thì nhân bản nhanh.
/// Trả mục đã chọn hoặc null.
Future<TaskMenuAction?> showTaskMenuSheet(
  BuildContext context, {
  required String title,
  String? subtitle,
  required List<List<TaskMenuAction>> groups,
  bool copySheet = true,
}) => showDetailMenuSheet<TaskMenuAction>(
  context,
  semanticsLabel: 'Tuỳ chọn công việc',
  title: title,
  subtitle: subtitle,
  groups: [
    for (final g in groups) [for (final a in g) _item(a, copySheet)],
  ],
);

DetailMenuItem<TaskMenuAction> _item(TaskMenuAction a, bool copySheet) =>
    switch (a) {
      TaskMenuAction.resolveIssue => DetailMenuItem(
        value: a,
        icon: LucideIcons.circleCheck,
        label: 'Đã xử lý vấn đề',
      ),
      TaskMenuAction.copy => DetailMenuItem(
        value: a,
        icon: LucideIcons.copy,
        label: 'Nhân bản',
        trailing: copySheet ? 'chọn kế hoạch, nhóm' : null,
      ),
      TaskMenuAction.pin => DetailMenuItem(
        value: a,
        icon: LucideIcons.pin,
        label: 'Ghim lên đầu cột',
      ),
      TaskMenuAction.unpin => DetailMenuItem(
        value: a,
        icon: LucideIcons.pinOff,
        label: 'Bỏ ghim',
      ),
      TaskMenuAction.copyLink => DetailMenuItem(
        value: a,
        icon: LucideIcons.link,
        label: 'Sao chép liên kết',
      ),
      TaskMenuAction.lock => DetailMenuItem(
        value: a,
        icon: LucideIcons.lock,
        label: 'Khoá việc',
        subtitle: 'Vẫn bình luận, thích và theo dõi được',
      ),
      TaskMenuAction.unlock => DetailMenuItem(
        value: a,
        icon: LucideIcons.lockOpen,
        label: 'Mở khoá',
      ),
      TaskMenuAction.archive => DetailMenuItem(
        value: a,
        icon: LucideIcons.archive,
        label: 'Lưu trữ',
      ),
      TaskMenuAction.unarchive => DetailMenuItem(
        value: a,
        icon: LucideIcons.archiveRestore,
        label: 'Bỏ lưu trữ',
      ),
      TaskMenuAction.delete => DetailMenuItem(
        value: a,
        icon: LucideIcons.trash2,
        label: 'Xoá',
        trailing: 'cùng việc con, trao đổi',
        danger: true,
      ),
    };
