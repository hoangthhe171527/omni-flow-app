import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons_500.dart';

import '../platform/omni_performance.dart';
import '../tokens/tokens.dart';

/// Nút + tròn nổi ở góc dưới phải, phía trên thanh tab.
///
/// Kính, dấu + màu nhấn (phương án C, duyệt 14/12/2026 thay Cobalt 3D): tròn
/// 52, bóng XÁM mềm. Mọi màn dùng chung. Bấm thì nhún nhẹ; [open] xoay dấu +
/// thành ✕. Tương phản cao: nền đặc viền màu chính. Giảm chuyển động: không
/// nhún, không xoay động.
class OmniLiquidFab extends StatefulWidget {
  const OmniLiquidFab({
    super.key,
    required this.onPressed,
    required this.tooltip,
    this.open = false,
    this.icon = LucideIcons500.plus,
  });

  /// Nhận khung của nút (toạ độ màn) để neo menu bật ra từ chính nút.
  final ValueChanged<Rect> onPressed;
  final String tooltip;
  final bool open;
  final IconData icon;

  static const double size = 52;

  @override
  State<OmniLiquidFab> createState() => _OmniLiquidFabState();
}

class _OmniLiquidFabState extends State<OmniLiquidFab>
    with SingleTickerProviderStateMixin {
  late final AnimationController _squish = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 500),
  );

  // Nhún: bẹt ngang → cao lên → lắng về tròn.
  static final _sx = TweenSequence<double>([
    TweenSequenceItem(tween: Tween(begin: 1, end: 1.14), weight: 25),
    TweenSequenceItem(tween: Tween(begin: 1.14, end: 0.94), weight: 25),
    TweenSequenceItem(tween: Tween(begin: 0.94, end: 1.03), weight: 25),
    TweenSequenceItem(tween: Tween(begin: 1.03, end: 1), weight: 25),
  ]);
  static final _sy = TweenSequence<double>([
    TweenSequenceItem(tween: Tween(begin: 1, end: 0.88), weight: 25),
    TweenSequenceItem(tween: Tween(begin: 0.88, end: 1.06), weight: 25),
    TweenSequenceItem(tween: Tween(begin: 1.06, end: 0.98), weight: 25),
    TweenSequenceItem(tween: Tween(begin: 0.98, end: 1), weight: 25),
  ]);

  @override
  void dispose() {
    _squish.dispose();
    super.dispose();
  }

  void _tap() {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    if (!MediaQuery.disableAnimationsOf(context)) _squish.forward(from: 0);
    widget.onPressed(box.localToGlobal(Offset.zero) & box.size);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final solid = MediaQuery.highContrastOf(context);
    final reduce = MediaQuery.disableAnimationsOf(context);
    final noBlur = OmniPerformance.solidGlass(context);
    const size = OmniLiquidFab.size;

    // Kính (phương án C, duyệt 14/12/2026 — như nút nổi iOS 26): nền trắng
    // mờ .72 + nhoè, viền sáng mảnh bên trong, dấu + màu nhấn, bóng xám mềm.
    // Cùng một mặt ở nền sáng lẫn nền đen (bản đã chọn trên nền đen). Tương
    // phản cao: nền đặc viền màu chính. Máy yếu: bỏ nhoè, nền đặc hơn.
    final icon = Center(
      child: AnimatedRotation(
        key: const Key('liquid-fab-icon'),
        turns: widget.open ? 0.375 : 0,
        duration: reduce ? Duration.zero : const Duration(milliseconds: 420),
        curve: Curves.easeOutBack,
        child: Icon(
          widget.icon,
          size: 26,
          color: solid ? scheme.primary : OmniColors.primary,
        ),
      ),
    );

    final Widget face;
    if (solid) {
      face = DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: scheme.surface,
          border: Border.all(color: scheme.primary, width: 1.5),
        ),
        child: icon,
      );
    } else {
      final fill = DecoratedBox(
        key: const Key('liquid-fab-glass'),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Colors.white.withValues(alpha: noBlur ? 0.94 : 0.72),
          border: Border.all(color: Colors.white.withValues(alpha: 0.6)),
        ),
        child: icon,
      );
      final sigma = OmniPerformance.glassSigma(context);
      face = noBlur
          ? fill
          : ClipOval(
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
                child: fill,
              ),
            );
    }

    final body = SizedBox.square(
      dimension: size,
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.18),
              blurRadius: 14,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: RepaintBoundary(child: face),
      ),
    );

    return Semantics(
      button: true,
      expanded: widget.open,
      label: widget.tooltip,
      excludeSemantics: true,
      child: Tooltip(
        message: widget.tooltip,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _tap,
          child: AnimatedBuilder(
            animation: _squish,
            builder: (context, child) => Transform.scale(
              scaleX: _sx.transform(_squish.value),
              scaleY: _sy.transform(_squish.value),
              child: child,
            ),
            child: SizedBox.square(dimension: 56, child: Center(child: body)),
          ),
        ),
      ),
    );
  }
}
