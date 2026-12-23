import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/error/app_exception.dart';
import '../../../../core/nav/shell_tab_routes.dart';
import '../../../../design/components/components.dart';

/// Mở bảng xưởng của đội khác (thông báo, liên kết cũ): báo rõ và chỉ về bảng
/// của mình (duyệt 23/12/2026) thay vì lỗi "Không có quyền".
class OtherTeamPage extends StatelessWidget {
  const OtherTeamPage({
    super.key,
    required this.title,
    required this.ownRoute,
    required this.ownName,
    required this.hasOwn,
  });

  /// Tiêu đề màn (tên bảng vừa mở).
  final String title;

  /// Bảng còn lại của xưởng.
  final String ownRoute;
  final String ownName;

  /// Máy chủ có cho mở bảng còn lại không; null = đang hỏi. Hỏi máy chủ chứ
  /// không đọc menu: liên kết mở màn này ở ngoài khung, không biết menu.
  final bool? hasOwn;

  @override
  Widget build(BuildContext context) {
    final own = hasOwn ?? false;
    return Scaffold(
      appBar: OmniAppBar(title: title, showAccount: true),
      body: OmniEmptyState(
        key: const ValueKey('other-team-board'),
        icon: LucideIcons.lock,
        tone: OmniEmptyTone.neutral,
        title: 'Bảng của đội khác',
        message: switch (hasOwn) {
          null => null,
          true => 'Bạn đang ở đội $ownName.',
          false => 'Bạn chưa được xếp vào đội này.',
        },
        actionLabel: own ? 'Mở $ownName' : null,
        // Bản trong khung: về bảng của mình là có thanh tab ngay.
        onAction: own ? () => context.goNamed(appTabCloneName(ownRoute)) : null,
      ),
    );
  }
}

/// 403 vì bảng thuộc đội khác: API không kèm quyền còn thiếu. 403 có
/// `required_permissions` là thiếu quyền thật, giữ màn lỗi chung.
bool isOtherTeamError(Object? error) =>
    error is ForbiddenException && error.requiredPermissions.isEmpty;
