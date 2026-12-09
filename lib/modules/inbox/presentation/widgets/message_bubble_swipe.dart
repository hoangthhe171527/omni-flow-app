part of 'message_bubble.dart';

/// Bấm đúp lên CHÍNH bong bóng = thả / bỏ ❤️ (review Task 4: trước đây cả
/// hàng rộng hết màn, viên cảm xúc và "Gửi lại" cũng bắt bấm đúp). Tim bay vẫn
/// do [_ReplySwipe] vẽ. Chỉ được dựng khi có `onReact`: nhận dạng bấm đúp làm
/// chạm đơn (mở ảnh, mở link) trễ tới 300ms, nên người chỉ đọc không phải chịu.
class _BubbleDoubleTap extends StatelessWidget {
  const _BubbleDoubleTap({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.translucent,
    onDoubleTap: () {
      HapticFeedback.lightImpact();
      context.findAncestorStateOfType<_ReplySwipeState>()?._onDoubleTap();
    },
    child: child,
  );
}

/// Đánh dấu vùng CHÍNH bong bóng cho [_ReplySwipe]: vuốt ngang chỉ là "trả
/// lời" khi ngón tay đặt lên bong bóng; vuốt ở khoảng trống cạnh tin đi tiếp
/// lên màn = quay lại (duyệt 05/12/2026, giống Nhắn tin).
class _BubbleArea extends StatelessWidget {
  const _BubbleArea({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => KeyedSubtree(
    key: context.findAncestorStateOfType<_ReplySwipeState>()?._bubbleKey,
    child: child,
  );
}

/// Kéo ngang chỉ nhận ngón tay đặt trong [allow] (vùng bong bóng).
class _BubbleDragRecognizer extends HorizontalDragGestureRecognizer {
  _BubbleDragRecognizer({required this.allow});

  final bool Function(Offset globalPosition) allow;

  @override
  bool isPointerAllowed(PointerEvent event) =>
      allow(event.position) && super.isPointerAllowed(event);
}

class _ReplySwipe extends StatefulWidget {
  const _ReplySwipe({
    required this.child,
    required this.outbound,
    required this.enabled,
    this.onReply,
    this.onPin,
    this.onCopy,
    this.pinned = false,
    this.onCreateTask,
    this.onCreateOpportunity,
    this.onReact,
    this.myReaction,
  });

  final Widget child;
  final bool outbound;
  final bool enabled;
  final VoidCallback? onReply;
  final ValueChanged<String>? onReact;

  /// Emoji nội bộ tôi đang thả trên tin này (null = chưa thả).
  final String? myReaction;
  final VoidCallback? onPin;
  final VoidCallback? onCopy;
  final bool pinned;
  final VoidCallback? onCreateTask;
  final VoidCallback? onCreateOpportunity;

  @override
  State<_ReplySwipe> createState() => _ReplySwipeState();
}

class _ReplySwipeState extends State<_ReplySwipe>
    with SingleTickerProviderStateMixin {
  static const _triggerDistance = 64.0;
  static const _maxDistance = 88.0;

  AnimationController? _controller;
  final _bubbleKey = GlobalKey();
  double _distance = 0;
  double _drag = 0;
  double _releaseStart = 0;
  bool _triggered = false;

  @override
  void initState() {
    super.initState();
    _controller =
        AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 180),
        )..addListener(() {
          if (!mounted) return;
          final t = Curves.easeOutCubic.transform(_controller!.value);
          setState(() => _distance = _releaseStart * (1 - t));
        });
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  void _reset() {
    if (_distance == 0 || !OmniMotion.enabled(context)) {
      if (_distance != 0 && mounted) setState(() => _distance = 0);
      return;
    }
    _releaseStart = _distance;
    _controller?.forward(from: 0);
  }

  void _onDragUpdate(DragUpdateDetails details) {
    if (_controller?.isAnimating ?? false) {
      _controller?.stop();
    }
    _drag += details.delta.dx;
    final towardCenter = (widget.outbound ? -_drag : _drag).clamp(
      0.0,
      _maxDistance,
    );
    if (towardCenter >= _triggerDistance && !_triggered) {
      _triggered = true;
      HapticFeedback.selectionClick();
    } else if (towardCenter < _triggerDistance && _triggered) {
      _triggered = false;
    }
    setState(() {
      _distance = towardCenter;
    });
  }

  void _onDragEnd(DragEndDetails details) {
    if (_distance >= _triggerDistance) {
      widget.onReply?.call();
    }
    _drag = 0;
    _triggered = false;
    _reset();
  }

  void _onDragCancel() {
    _drag = 0;
    _triggered = false;
    _reset();
  }

  /// Chạy sau khi hộp thoại đã đóng; cây có thể đã đổi (tin bị thu hồi, trang
  /// đóng) nên không chạm gì nếu state đã gỡ.
  VoidCallback _guarded(VoidCallback? action) => () {
    if (mounted) action?.call();
  };

  /// Tăng mỗi lần thả tim để tim bay mới thay hẳn tim đang bay (key mới).
  int _burst = 0;
  bool _bursting = false;

  /// Bấm đúp = thả / bỏ ❤️ của tôi (server tự đảo). Tim chỉ bay khi THẢ, và
  /// chỉ khi được phép chuyển động.
  void _onDoubleTap() {
    final react = widget.onReact;
    if (react == null) return;
    final adding = widget.myReaction != _heart;
    if (adding && OmniMotion.enabled(context)) {
      setState(() {
        _burst++;
        _bursting = true;
      });
    }
    react(_heart);
  }

  static const _heart = '❤️';

  void _showActions() {
    HapticFeedback.selectionClick();
    showMessageActions(
      context: context,
      bubble: widget.child,
      outbound: widget.outbound,
      myReaction: widget.myReaction,
      onReact: widget.onReact == null
          ? null
          : (emoji) {
              if (mounted) widget.onReact?.call(emoji);
            },
      items: [
        if (widget.onReply != null)
          MessageActionItem(
            label: 'Trả lời',
            icon: LucideIcons.reply,
            onTap: _guarded(widget.onReply),
          ),
        if (widget.onCopy != null)
          MessageActionItem(
            label: 'Sao chép',
            icon: LucideIcons.copy,
            onTap: _guarded(widget.onCopy),
          ),
        if (widget.onPin != null)
          MessageActionItem(
            label: widget.pinned ? 'Bỏ ghim' : 'Ghim tin',
            icon: LucideIcons.pin,
            onTap: _guarded(widget.onPin),
          ),
        if (widget.onCreateTask != null)
          MessageActionItem(
            label: 'Tạo việc từ tin này',
            icon: LucideIcons.circleCheckBig,
            onTap: _guarded(widget.onCreateTask),
          ),
        if (widget.onCreateOpportunity != null)
          MessageActionItem(
            label: 'Tạo cơ hội',
            icon: LucideIcons.trendingUp,
            onTap: _guarded(widget.onCreateOpportunity),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;

    final direction = widget.outbound ? -1.0 : 1.0;
    final progress = (_distance / _triggerDistance).clamp(0.0, 1.0);

    // Thao tác tin chỉ có qua vuốt / nhấn giữ / chạm đúp: mở cho trình đọc
    // màn hình (C3, WCAG 2.5.7).
    return Semantics(
      customSemanticsActions: {
        if (widget.onReply != null)
          const CustomSemanticsAction(label: 'Trả lời'): widget.onReply!,
        if (widget.onReact != null)
          const CustomSemanticsAction(label: 'Thả tim'): _onDoubleTap,
        const CustomSemanticsAction(label: 'Thao tác khác'): _showActions,
      },
      child: _gestures(direction, progress),
    );
  }

  /// Ngón tay nằm trên bong bóng? Chưa dựng được vùng (lần vẽ đầu) thì cho
  /// qua, giữ hành vi cũ.
  bool _onBubble(Offset global) {
    final box = _bubbleKey.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize || !box.attached) return true;
    return (box.localToGlobal(Offset.zero) & box.size).contains(global);
  }

  Widget _gestures(double direction, double progress) {
    return RawGestureDetector(
      behavior: HitTestBehavior.translucent,
      gestures: {
        // 420ms như bản mẫu (mặc định của Flutter là 500). Kéo ngang thắng cuộc
        // đua nếu ngón tay đã đi trước khi đủ giờ, nên vuốt-để-trả-lời và cuộn
        // danh sách không bị bấm giữ nuốt.
        LongPressGestureRecognizer:
            GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
              () => LongPressGestureRecognizer(
                duration: const Duration(milliseconds: 420),
              ),
              (recognizer) => recognizer.onLongPress = _showActions,
            ),
        if (widget.onReply != null)
          _BubbleDragRecognizer:
              GestureRecognizerFactoryWithHandlers<_BubbleDragRecognizer>(
                () => _BubbleDragRecognizer(allow: _onBubble),
                (recognizer) => recognizer
                  ..onUpdate = _onDragUpdate
                  ..onEnd = _onDragEnd
                  ..onCancel = _onDragCancel,
              ),
        // Bấm đúp KHÔNG bắt ở đây (cả hàng rộng hết màn): chỉ bong bóng mới
        // nhận — xem [_BubbleDoubleTap]. Viên cảm xúc và "Gửi lại" giữ chạm
        // đơn tức thì.
      },
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: Align(
              alignment: widget.outbound
                  ? Alignment.centerRight
                  : Alignment.centerLeft,
              child: Padding(
                padding: EdgeInsets.only(
                  left: widget.outbound ? 0 : 14,
                  right: widget.outbound ? 14 : 0,
                ),
                child: Opacity(
                  opacity: progress,
                  child: Icon(
                    LucideIcons.reply,
                    size: OmniIconSize.lg,
                    // Dấu kéo, không bấm được: chữ phụ, không màu nhấn (C4).
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ),
          Transform.translate(
            offset: Offset(direction * _distance, 0),
            child: widget.child,
          ),
          // Tim bay TRÊN tin, giữa chiều dọc, cách mép trong 24
          // (`Thread.dc.html`).
          if (_bursting)
            Positioned(
              top: 0,
              bottom: 0,
              right: widget.outbound ? 24 : null,
              left: widget.outbound ? null : 24,
              child: Center(
                child: HeartBurst(
                  key: ValueKey('heart-burst-$_burst'),
                  onDone: () {
                    if (mounted) setState(() => _bursting = false);
                  },
                ),
              ),
            ),
        ],
      ),
    );
  }
}
