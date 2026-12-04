import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../design/tokens/tokens.dart';
import 'app_visuals.dart';

/// Đầu thanh trên của màn gốc trong một ứng dụng (khung ứng dụng) — nút ứng
/// dụng (chuyển nhanh, duyệt 01/12/2026): ô màu của ứng dụng 30, tên ứng
/// dụng nhỏ + mũi xuống, tên màn bên dưới. Chạm cả khối mở ngăn chức năng
/// ([onOpen]); thay nút ⊞ kính cũ về màn Chọn ứng dụng.
class AppTitleLeading extends StatelessWidget {
  const AppTitleLeading({
    super.key,
    required this.appKey,
    required this.appName,
    required this.title,
    this.onOpen,
    this.menu,
  });

  final String appKey;
  final String appName;
  final String? title;

  /// `null` = chỉ chữ (không có ngăn để mở).
  final VoidCallback? onOpen;

  /// Nút ☰ đứng trước khối (khi thanh tab dưới ẩn — cờ `app_tab_bar` tắt,
  /// duyệt 04/12/2026): mở cùng ngăn, mang chấm đỏ "cần xử lý".
  final Widget? menu;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final onOpen = this.onOpen;

    final name = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Text(
            appName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: OmniType.micro.copyWith(
              fontWeight: FontWeight.w600,
              height: 1.2,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
        if (onOpen != null) ...[
          const SizedBox(width: 2),
          Icon(
            LucideIcons.chevronDown,
            size: OmniIconSize.xs,
            color: scheme.onSurfaceVariant,
          ),
        ],
      ],
    );

    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        name,
        if (title case final t? when t.isNotEmpty)
          Semantics(
            header: true,
            child: Text(
              t,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: OmniType.navTitle.copyWith(
                height: 1.2,
                color: scheme.onSurface,
              ),
            ),
          ),
      ],
    );

    final content = Row(
      children: [
        if (onOpen != null) ...[
          AppSolidIcon(appKey: appKey, size: AppSolidIcon.lead),
          const SizedBox(width: OmniSpacing.sm + 2),
        ],
        // Hai dòng trong hàng thanh trên cao 48: dòng sát (1.2) và chữ phóng
        // tối đa 1.3× — như tiêu đề thanh điều hướng iOS, chữ to hơn nữa đã
        // có tên màn ở trang.
        Flexible(
          child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.3,
            child: text,
          ),
        ),
      ],
    );
    if (onOpen == null) return content;
    final menu = this.menu;
    if (menu != null) {
      return Row(
        children: [
          menu,
          const SizedBox(width: OmniSpacing.xxs),
          Flexible(child: _button(content, onOpen)),
        ],
      );
    }
    return _button(content, onOpen);
  }

  Widget _button(Widget content, VoidCallback onOpen) {
    void open() {
      HapticFeedback.selectionClick();
      onOpen();
    }

    // Một nút cho cả khối (vùng chạm ≥ 44 theo chiều cao thanh); trình đọc
    // màn hình nghe "Kho, mở ngăn chức năng" rồi tên màn là tiêu đề riêng.
    return Semantics(
      container: true,
      explicitChildNodes: true,
      child: GestureDetector(
        key: const ValueKey('app-drawer-button'),
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTap: open,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Stack(
            alignment: Alignment.centerLeft,
            children: [
              content,
              Positioned.fill(
                child: Semantics(
                  button: true,
                  label: '$appName, mở ngăn chức năng',
                  onTap: open,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
