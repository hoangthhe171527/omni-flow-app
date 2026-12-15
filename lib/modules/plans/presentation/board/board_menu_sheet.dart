import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../design/components/components.dart';
import '../../domain/plan.dart';

/// Mục của ⋯ bảng (artifact viec-bang-menu). Sửa, nhân bản, lưu mẫu, xoá
/// dự án đã bỏ cùng mục Dự án (15/12/2026): chỉ còn ba bảng hệ thống.
enum BoardMenuAction { sections, export, trash }

/// "Tuỳ chọn dự án…" của menu ⋮ bảng (kiểu xem, lọc, xếp thẻ đã lên menu ⋮).
/// Mỗi mục chỉ hiện khi API cho làm (quyền như web/API):
/// - [canManage]: chủ / quản lý kế hoạch hoặc `manage.all` (+ `tasks.write`).
/// - [pointsNote]: "3 điểm · 2 nhóm" khi có khả năng `tasks.points`.
Future<BoardMenuAction?> showBoardMenuSheet(
  BuildContext context, {
  required Plan plan,
  required int taskCount,
  required bool canManage,
  required int? trashCount,
  String? pointsNote,
}) => showOmniSheet<BoardMenuAction>(
  context: context,
  builder: (sheet) {
    void pick(BoardMenuAction a) => Navigator.of(sheet).pop(a);
    final groups = plan.sections.length;
    return OmniSheetBody(
      semanticsLabel: 'Tuỳ chọn bảng',
      header: OmniSheetHeader(
        title: plan.name,
        subtitle: '$taskCount việc · $groups nhóm việc',
      ),
      children: [
        OmniGroupSection(
          children: [
            if (canManage)
              OmniGroupRow(
                key: const Key('board-menu-sections'),
                icon: LucideIcons.slidersHorizontal,
                title: 'Nhóm việc và điểm',
                value: pointsNote ?? '$groups nhóm',
                chevron: true,
                onTap: () => pick(BoardMenuAction.sections),
              ),
            OmniGroupRow(
              key: const Key('board-menu-export'),
              icon: LucideIcons.share,
              title: 'Xuất Excel/CSV',
              chevron: false,
              onTap: () => pick(BoardMenuAction.export),
            ),
          ],
        ),
        if (canManage)
          OmniGroupSection(
            children: [
              OmniGroupRow(
                key: const Key('board-menu-trash'),
                icon: LucideIcons.trash2,
                title: 'Thùng rác công việc',
                value: trashCount == null || trashCount == 0
                    ? null
                    : '$trashCount',
                chevron: true,
                onTap: () => pick(BoardMenuAction.trash),
              ),
            ],
          ),
      ],
    );
  },
);
