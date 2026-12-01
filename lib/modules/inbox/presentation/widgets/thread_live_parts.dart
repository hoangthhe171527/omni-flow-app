import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../design/components/components.dart';
import '../../../../design/platform/omni_motion_scope.dart';
import '../../../../design/tokens/tokens.dart';

/// Bo bong bóng tin (`radius-bubble` 19 của gói Viomni).
const double _bubbleRadius = 19;

/// "Lan đang trả lời" / "Lan và Hùng đang trả lời" / "Lan và 2 người đang trả
/// lời" (đồng nghiệp, whisper); khách khi kênh báo: "{tên} đang soạn".
/// Rỗng khi không ai.
String inboxTypingLabel({required List<String> colleagues, String? customer}) {
  String short(String name) {
    final parts = name.trim().split(RegExp(r'\s+'));
    return parts.isEmpty ? name.trim() : parts.last;
  }

  final names = [
    for (final n in colleagues)
      if (n.trim().isNotEmpty) short(n),
  ];
  if (names.isNotEmpty) {
    return switch (names.length) {
      1 => '${names[0]} đang trả lời',
      2 => '${names[0]} và ${names[1]} đang trả lời',
      _ => '${names[0]} và ${names.length - 1} người đang trả lời',
    };
  }
  final c = customer?.trim() ?? '';
  if (c.isEmpty) return '';
  return '$c đang soạn';
}

/// Dòng "đang soạn" cuối luồng (bản đề xuất mục 5, chú thích 2): bong bóng ba
/// chấm nhỏ + chữ phụ. Giảm chuyển động → chấm đứng yên.
class ThreadTypingRow extends StatefulWidget {
  const ThreadTypingRow({super.key, required this.label});

  final String label;

  @override
  State<ThreadTypingRow> createState() => _ThreadTypingRowState();
}

class _ThreadTypingRowState extends State<ThreadTypingRow>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (OmniMotion.enabled(context)) {
      if (!_c.isAnimating) _c.repeat();
    } else {
      _c
        ..stop()
        ..value = 0;
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fill = OmniColors.byBrightness(
      context,
      OmniColors.muted,
      OmniColors.darkMuted,
    );
    Widget dot(int i) => AnimatedBuilder(
      animation: _c,
      builder: (_, child) {
        final t = (_c.value - i * .125) % 1.0;
        final lift = t < .4 ? math.sin(t / .4 * math.pi) : 0.0;
        return Transform.translate(
          offset: Offset(0, -2 * lift),
          child: Opacity(opacity: .55 + .45 * lift, child: child),
        );
      },
      child: Container(
        width: 5,
        height: 5,
        decoration: BoxDecoration(
          color: scheme.onSurfaceVariant,
          shape: BoxShape.circle,
        ),
      ),
    );

    return Semantics(
      key: const Key('inbox-typing'),
      liveRegion: true,
      label: widget.label,
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(2, 6, 2, 2),
        child: Row(
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: fill,
                borderRadius: BorderRadius.circular(_bubbleRadius),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 9,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    dot(0),
                    const SizedBox(width: 3),
                    dot(1),
                    const SizedBox(width: 3),
                    dot(2),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                widget.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: OmniType.micro.copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Viên "N tin mới" nổi góc dưới phải luồng (chú thích 3): hiện khi đang đọc
/// phía trên mà có tin khách mới về; chạm → xuống đáy.
class ThreadNewMessagesPill extends StatelessWidget {
  const ThreadNewMessagesPill({
    super.key,
    required this.count,
    required this.onTap,
  });

  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final label = count == 1 ? '1 tin mới' : '$count tin mới';
    return Semantics(
      button: true,
      label: '$label, cuộn xuống',
      excludeSemantics: true,
      child: Material(
        key: const Key('thread-new-messages'),
        color: scheme.surface,
        elevation: 3,
        shadowColor: Colors.black.withValues(alpha: .25),
        shape: const StadiumBorder(),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Chấm đỏ không số (gu 26/11: huy hiệu = chấm đỏ).
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: OmniColors.dangerTextOf(context),
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Icon(
                    LucideIcons.arrowDown,
                    size: OmniIconSize.sm,
                    color: scheme.onSurface,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    label,
                    style: OmniType.caption.copyWith(
                      color: scheme.onSurface,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Mở hội thoại lần đầu (chú thích "mở lần đầu"): tin đã biết từ dòng danh
/// sách ([preview], chắc chắn là tin KHÁCH vì còn chưa đọc) hiện ngay, khung
/// xương hình bong bóng cho phần còn lại — không phải hộp xám.
class ThreadSkeleton extends StatelessWidget {
  const ThreadSkeleton({super.key, this.preview});

  final String? preview;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final inbound = OmniColors.byBrightness(
      context,
      OmniColors.muted,
      OmniColors.darkMuted,
    );
    final text = preview?.trim() ?? '';
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth - 24;
        Widget bone(double f, {required bool out}) => Align(
          alignment: out ? Alignment.centerRight : Alignment.centerLeft,
          child: Padding(
            padding: const EdgeInsets.only(top: 2),
            child: OmniSkeletonBox(
              width: w * f,
              height: 36,
              radius: _bubbleRadius,
            ),
          ),
        );
        return Semantics(
          key: const Key('thread-skeleton'),
          label: 'Đang tải tin nhắn',
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.end,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                bone(.62, out: false),
                const SizedBox(height: 8),
                bone(.58, out: true),
                bone(.44, out: true),
                if (text.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: w * .76),
                      child: DecoratedBox(
                        key: const Key('thread-skeleton-preview'),
                        decoration: BoxDecoration(
                          color: inbound,
                          borderRadius: BorderRadius.circular(_bubbleRadius),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 13,
                            vertical: 8,
                          ),
                          child: Text(
                            text,
                            style: OmniChatType.message.copyWith(
                              color: scheme.onSurface,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}
