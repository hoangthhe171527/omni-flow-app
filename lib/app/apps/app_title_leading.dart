import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../design/components/components.dart';
import '../../design/tokens/tokens.dart';
import 'app_visuals.dart';

/// Đầu thanh trên của màn gốc trong một ứng dụng (khung ứng dụng), header
/// gọn duyệt 09/12/2026: MỘT nút = ô màu của ứng dụng + tên chức năng (một
/// dòng) + ⌄. Chạm mở ngăn chức năng ([onOpen]). Không còn nút ☰ riêng và
/// dòng tên ứng dụng — ô màu đã nói ứng dụng nào, tên ứng dụng ở đầu ngăn.
class AppTitleLeading extends ConsumerWidget {
  const AppTitleLeading({
    super.key,
    required this.appKey,
    required this.appName,
    required this.title,
    this.onOpen,
    this.alerts = const [],
  });

  final String appKey;
  final String appName;
  final String? title;

  /// `null` = chỉ chữ (không có ngăn để mở).
  final VoidCallback? onOpen;

  /// Số "cần xử lý" của các mục trong ngăn: có mục > 0 thì ô màu mang chấm
  /// đỏ (thay chấm của nút ☰ cũ). Trống khi thanh tab dưới đang bật — chấm
  /// đã ở từng tab.
  final List<ProviderListenable<int>> alerts;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final onOpen = this.onOpen;
    final alert = alerts.any((a) => ref.watch(a) > 0);
    final t = title;
    final name = t != null && t.isNotEmpty ? t : appName;

    final content = Row(
      children: [
        if (onOpen != null) ...[
          Stack(
            clipBehavior: Clip.none,
            children: [
              AppSolidIcon(appKey: appKey, size: AppSolidIcon.lead),
              if (alert)
                const Positioned(
                  top: -3,
                  right: -3,
                  child: OmniUnreadDot(
                    key: ValueKey('shell-menu-dot'),
                    excludeSemantics: true,
                  ),
                ),
            ],
          ),
          const SizedBox(width: OmniSpacing.sm + 2),
        ],
        // Một dòng, chữ phóng tối đa 1.3× như tiêu đề thanh điều hướng iOS.
        Flexible(
          child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.3,
            child: Semantics(
              header: true,
              child: Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: OmniType.switcherHeading.copyWith(
                  fontWeight: FontWeight.w700,
                  height: 1.2,
                  letterSpacing: -0.3,
                  color: scheme.onSurface,
                ),
              ),
            ),
          ),
        ),
        if (onOpen != null) ...[
          const SizedBox(width: OmniSpacing.xxs),
          Icon(
            LucideIcons.chevronDown,
            size: OmniIconSize.sm,
            color: scheme.onSurfaceVariant,
          ),
        ],
      ],
    );
    if (onOpen == null) return content;
    return _button(content, onOpen, alert);
  }

  Widget _button(Widget content, VoidCallback onOpen, bool alert) {
    void open() {
      HapticFeedback.selectionClick();
      onOpen();
    }

    // Một nút cho cả khối (vùng chạm ≥ 44 theo chiều cao thanh); trình đọc
    // màn hình nghe "Kho, mở menu" rồi tên màn là tiêu đề riêng.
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
                  label: alert
                      ? '$appName, mở menu, có mục cần xử lý'
                      : '$appName, mở menu',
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
