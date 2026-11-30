import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../platform/omni_motion_scope.dart';
import '../tokens/tokens.dart';

/// Một ô thao tác lộ ra khi vuốt dòng sang trái (Ghim, Tắt TB…).
class OmniSwipeAction {
  const OmniSwipeAction({
    required this.label,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  final String label;
  final IconData icon;

  /// Nền đặc của ô; chữ và icon trắng.
  final Color color;
  final VoidCallback onTap;
}

/// Vuốt dòng sang trái để lộ các ô thao tác bên phải (kiểu iOS Mail / Zalo).
///
/// Cử chỉ không bao giờ là lối duy nhất: cùng việc phải có trong menu nhấn giữ
/// của dòng và trong `customSemanticsActions` (Chuẩn Mobile UI, trợ năng).
/// Chạm một ô → chạy việc rồi đóng; chạm dòng khi đang mở → đóng.
class OmniSwipeActions extends StatefulWidget {
  const OmniSwipeActions({
    super.key,
    required this.child,
    required this.actions,
    this.actionWidth = 76,
  });

  final Widget child;
  final List<OmniSwipeAction> actions;
  final double actionWidth;

  @override
  State<OmniSwipeActions> createState() => _OmniSwipeActionsState();
}

class _OmniSwipeActionsState extends State<OmniSwipeActions>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 200),
  );

  double get _max => widget.actionWidth * widget.actions.length;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _drag(DragUpdateDetails d) {
    _c.value = (_c.value - d.primaryDelta! / _max).clamp(0.0, 1.0);
  }

  void _end(DragEndDetails d) {
    final v = d.primaryVelocity ?? 0;
    final open = v < -300 || (v <= 300 && _c.value > .4);
    _settle(open);
    if (open) HapticFeedback.selectionClick();
  }

  void _settle(bool open) {
    if (OmniMotion.enabled(context)) {
      _c.animateTo(open ? 1 : 0, curve: OmniCurves.standard);
    } else {
      _c.value = open ? 1 : 0;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.actions.isEmpty) return widget.child;
    return GestureDetector(
      // Vuốt được ở MỌI chỗ trên dòng, kể cả khoảng trống giữa chữ: dòng không
      // có nút chạm (OmniMoneyRow không onTap) thì mặc định deferToChild bỏ qua
      // cú vuốt bắt đầu ở chỗ trống (gặp ở dòng cây của Chi tiết đơn, 30/11).
      behavior: HitTestBehavior.opaque,
      onHorizontalDragUpdate: _drag,
      onHorizontalDragEnd: _end,
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, child) {
          final shift = _c.value * _max;
          return Stack(
            children: [
              if (shift > 0)
                Positioned(
                  top: 0,
                  bottom: 0,
                  right: 0,
                  width: shift,
                  child: ExcludeSemantics(
                    child: Row(
                      children: [
                        for (final a in widget.actions)
                          Expanded(
                            child: _ActionCell(
                              action: a,
                              onDone: () => _settle(false),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              Transform.translate(
                offset: Offset(-shift, 0),
                child: _c.value > 0
                    ? GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => _settle(false),
                        child: AbsorbPointer(child: child),
                      )
                    : child,
              ),
            ],
          );
        },
        child: widget.child,
      ),
    );
  }
}

class _ActionCell extends StatelessWidget {
  const _ActionCell({required this.action, required this.onDone});

  final OmniSwipeAction action;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: action.color,
      child: InkWell(
        onTap: () {
          HapticFeedback.selectionClick();
          onDone();
          action.onTap();
        },
        child: ClipRect(
          child: OverflowBox(
            maxWidth: double.infinity,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(action.icon, size: 20, color: Colors.white),
                const SizedBox(height: 4),
                Text(
                  action.label,
                  maxLines: 1,
                  style: OmniType.micro.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
