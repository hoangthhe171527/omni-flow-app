import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../design/components/components.dart';
import '../../../../design/platform/omni_motion_scope.dart';
import '../../../../design/tokens/tokens.dart';

/// Ba chấm "đang soạn" cuối luồng (`.x-typ`): bong bóng xám như tin nhận,
/// ba chấm 7 nhún lệch nhau 0,15 s (chu kỳ 1,2 s); giảm chuyển động → đứng
/// yên. Nhóm: avatar người soạn (hai người trở lên: hai avatar 20 chồng nhau
/// trong ô 28).
class ChatTypingRow extends StatefulWidget {
  const ChatTypingRow({
    super.key,
    required this.names,
    required this.label,
    this.group = false,
  });

  /// Tên đầy đủ của người đang soạn (thứ tự whisper tới).
  final List<String> names;

  /// Câu cho trình đọc màn hình ("Lan và 2 người đang soạn").
  final String label;
  final bool group;

  @override
  State<ChatTypingRow> createState() => _ChatTypingRowState();
}

class _ChatTypingRowState extends State<ChatTypingRow>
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

  Widget _avatars() {
    final n = widget.names;
    if (n.length == 1) {
      return OmniAvatar(name: n.first, size: 28, borderRadius: 999);
    }
    final ring = Theme.of(context).colorScheme.surface;
    return SizedBox.square(
      dimension: 28,
      child: Stack(
        children: [
          Positioned(
            left: 0,
            top: 0,
            child: OmniAvatar(name: n[0], size: 20, borderRadius: 999),
          ),
          Positioned(
            right: 0,
            bottom: 0,
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: ring, width: 2),
              ),
              child: OmniAvatar(name: n[1], size: 20, borderRadius: 999),
            ),
          ),
        ],
      ),
    );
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
        // Nhún lên 3 px trong 40% đầu của nhịp, lệch 0,15 s mỗi chấm.
        final t = (_c.value - i * .125) % 1.0;
        final lift = t < .4 ? math.sin(t / .4 * math.pi) : 0.0;
        return Transform.translate(
          offset: Offset(0, -3 * lift),
          child: Opacity(opacity: .55 + .45 * lift, child: child),
        );
      },
      child: Container(
        width: 7,
        height: 7,
        decoration: BoxDecoration(
          color: scheme.onSurfaceVariant,
          shape: BoxShape.circle,
        ),
      ),
    );

    return Semantics(
      key: const Key('chat-typing'),
      liveRegion: true,
      label: widget.label,
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            if (widget.group && widget.names.isNotEmpty) ...[
              _avatars(),
              const SizedBox(width: 6),
            ],
            DecoratedBox(
              decoration: BoxDecoration(
                color: fill,
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(19),
                  topRight: Radius.circular(19),
                  bottomRight: Radius.circular(19),
                  bottomLeft: Radius.circular(5),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    dot(0),
                    const SizedBox(width: 4),
                    dot(1),
                    const SizedBox(width: 4),
                    dot(2),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
