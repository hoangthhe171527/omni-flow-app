import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../domain/board_views.dart';
import '../../domain/plan.dart';

/// Mục của ⋯ bảng (artifact viec-bang-menu): 7 mục như web
/// `project-board-page.tsx` (menu dự án), xếp lại cho điện thoại.
enum BoardMenuAction {
  sections,
  export,
  edit,
  duplicate,
  saveTemplate,
  trash,
  delete,
}

/// Lựa chọn của ⋯ bảng: đổi "Xếp thẻ theo" hoặc một thao tác.
sealed class BoardMenuChoice {
  const BoardMenuChoice();
}

class BoardMenuLayout extends BoardMenuChoice {
  const BoardMenuLayout(this.layout);
  final BoardLayout layout;
}

class BoardMenuPick extends BoardMenuChoice {
  const BoardMenuPick(this.action);
  final BoardMenuAction action;
}

/// ⋯ của bảng. Mỗi mục chỉ hiện khi API cho làm (quyền như web/API):
/// - [canManage]: chủ / quản lý kế hoạch hoặc `manage.all` (+ `tasks.write`).
/// - [canDelete]: chủ kế hoạch hoặc `manage.all` (API `DeleteProject`).
/// - [pointsNote]: "3 điểm · 2 nhóm" khi có khả năng `tasks.points`.
Future<BoardMenuChoice?> showBoardMenuSheet(
  BuildContext context, {
  required Plan plan,
  required int taskCount,
  required BoardLayout layout,
  required bool canManage,
  required bool canDelete,
  required int? trashCount,
  String? pointsNote,
}) => showOmniSheet<BoardMenuChoice>(
  context: context,
  builder: (sheet) {
    void pick(BoardMenuAction a) => Navigator.of(sheet).pop(BoardMenuPick(a));
    final groups = plan.sections.length;
    return OmniSheetBody(
      semanticsLabel: 'Tuỳ chọn bảng',
      header: OmniSheetHeader(
        title: plan.name,
        subtitle: '$taskCount việc · $groups nhóm việc',
      ),
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4),
          child: Text(
            'Xếp thẻ theo',
            style: OmniType.bodyStrong.copyWith(
              color: Theme.of(sheet).colorScheme.onSurface,
            ),
          ),
        ),
        OmniSegmented(
          key: const Key('board-menu-layout'),
          labels: [for (final l in BoardLayout.values) l.label],
          index: layout.index,
          onChanged: (i) =>
              Navigator.of(sheet).pop(BoardMenuLayout(BoardLayout.values[i])),
        ),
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
                key: const Key('board-menu-edit'),
                icon: LucideIcons.pencil,
                title: 'Sửa dự án',
                value: 'thành viên, trường',
                chevron: true,
                onTap: () => pick(BoardMenuAction.edit),
              ),
              OmniGroupRow(
                key: const Key('board-menu-duplicate'),
                icon: LucideIcons.copy,
                title: 'Nhân bản dự án',
                chevron: false,
                onTap: () => pick(BoardMenuAction.duplicate),
              ),
              OmniGroupRow(
                key: const Key('board-menu-template'),
                icon: LucideIcons.layoutTemplate,
                title: 'Lưu thành mẫu',
                chevron: false,
                onTap: () => pick(BoardMenuAction.saveTemplate),
              ),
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
        if (canDelete)
          OmniGroupSection(
            children: [
              OmniGroupRow(
                key: const Key('board-menu-delete'),
                icon: LucideIcons.trash2,
                title: 'Xoá dự án',
                value: 'chỉ chủ dự án',
                destructive: true,
                onTap: () => pick(BoardMenuAction.delete),
              ),
            ],
          ),
      ],
    );
  },
);
