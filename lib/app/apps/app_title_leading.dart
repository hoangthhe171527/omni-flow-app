import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../design/components/components.dart';
import '../../design/tokens/tokens.dart';
import 'app_visuals.dart';

/// Đầu thanh trên của màn gốc trong một ứng dụng (Option A đã duyệt):
/// viên nút `[26px AppSolidIcon + PanelLeft]` (+ chấm đỏ ở góc khi có mục cần
/// xử lý) tách bạch khỏi tiêu đề màn hình 20/700 (không còn mũi tên ⌄).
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

  /// Số "cần xử lý" của các mục trong ngăn: có mục > 0 thì viên nút mang chấm
  /// đỏ. Trống khi thanh tab dưới đang bật — chấm đã ở từng tab.
  final List<ProviderListenable<int>> alerts;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final onOpen = this.onOpen;
    final alert = alerts.any((a) => ref.watch(a) > 0);
    final t = title;
    final name = t != null && t.isNotEmpty ? t : appName;

    final pill = Stack(
      clipBehavior: Clip.none,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(OmniRadius.md),
            border: Border.all(
              color: scheme.outlineVariant.withValues(alpha: 0.7),
              width: 0.5,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(3, 3, 7, 3),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppSolidIcon(appKey: appKey, size: 26),
                const SizedBox(width: 5),
                Icon(
                  LucideIcons.panelLeft,
                  size: OmniIconSize.sm,
                  color: scheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
        if (alert)
          const Positioned(
            top: -2,
            right: -2,
            child: OmniUnreadDot(
              key: ValueKey('shell-menu-dot'),
              excludeSemantics: true,
            ),
          ),
      ],
    );

    final content = Row(
      children: [
        if (onOpen != null) ...[
          pill,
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
