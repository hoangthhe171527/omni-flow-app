import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';

/// Vuốt ngang Ở GIỮA màn để quay lại (duyệt 05/12/2026) — không chỉ dải 20px
/// mép trái như mặc định của Flutter.
///
/// Đặt TRONG trang (tổ tiên của nội dung): trong cuộc đua cử chỉ, kéo ngang của
/// widget con thắng trước — dải chip cuộn ngang, PageView, dòng vuốt thao tác,
/// bong bóng vuốt-để-trả-lời — nên chỉ vuốt vào khoảng trống mới quay lại.
///
/// Hai chế độ:
/// - Có [controller] (iOS) và trang cho vuốt ([PageRoute.popGestureEnabled]):
///   trang trượt theo ngón tay như iOS, nhả quá nửa hoặc hất nhanh là đóng.
/// - Còn lại (Android, trang có PopScope chặn để hỏi lưu nháp…): kéo quá
///   [_softDistance] hoặc hất nhanh rồi nhả tay = [NavigatorState.maybePop] —
///   PopScope vẫn được hỏi như bấm nút ‹.
///
/// Trang đầu của navigator ([Route.isFirst]) không bắt gì: cử chỉ đi tiếp lên
/// khung ứng dụng, nơi vuốt phải mở ngăn menu.
class SwipeBack extends StatefulWidget {
  const SwipeBack({super.key, required this.child, this.controller});

  final Widget child;

  /// Bộ điều khiển hoạt cảnh của route (chỉ route tự dựng mới với tới được).
  final AnimationController Function()? controller;

  /// Kéo tối thiểu của chế độ ngưỡng.
  static const double _softDistance = 72;

  /// Hất nhanh (px/s) ở chế độ ngưỡng.
  static const double _softVelocity = 500;

  /// Hất nhanh theo bề ngang màn mỗi giây (giống `_kMinFlingVelocity` của
  /// Cupertino).
  static const double _minFling = 1;

  static const Duration _settle = Duration(milliseconds: 350);

  @override
  State<SwipeBack> createState() => _SwipeBackState();
}

class _SwipeBackState extends State<SwipeBack> {
  late final HorizontalDragGestureRecognizer _recognizer =
      HorizontalDragGestureRecognizer(debugOwner: this)
        ..onStart = _start
        ..onUpdate = _update
        ..onEnd = _end
        ..onCancel = _cancel;

  ModalRoute<Object?>? _route;

  /// Đang kéo trang theo ngón tay (iOS).
  AnimationController? _live;

  /// Quãng kéo của chế độ ngưỡng.
  double _soft = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
  }

  @override
  void dispose() {
    _recognizer.dispose();
    if (_live != null) {
      final navigator = _route?.navigator;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (navigator?.mounted ?? false) navigator!.didStopUserGesture();
      });
      _live = null;
    }
    super.dispose();
  }

  bool get _rtl => Directionality.of(context) == TextDirection.rtl;

  double _logical(double v) => _rtl ? -v : v;

  bool get _interactive {
    final route = _route;
    return widget.controller != null &&
        route is PageRoute &&
        !route.fullscreenDialog &&
        route.popGestureEnabled;
  }

  void _down(PointerDownEvent event) {
    final route = _route;
    if (route == null || route.isFirst || !route.isCurrent) return;
    _recognizer.addPointer(event);
  }

  void _start(DragStartDetails _) {
    _soft = 0;
    if (_interactive) {
      _live = widget.controller!();
      _route!.navigator!.didStartUserGesture();
    }
  }

  void _update(DragUpdateDetails d) {
    final width = context.size?.width ?? 1;
    final dx = _logical(d.primaryDelta ?? 0);
    if (_live case final c?) {
      c.value -= dx / width;
      return;
    }
    _soft = math.max(0, _soft + dx);
  }

  void _end(DragEndDetails d) {
    final width = context.size?.width ?? 1;
    final velocity = _logical(d.velocity.pixelsPerSecond.dx);
    if (_live case final c?) {
      _live = null;
      _settleLive(c, velocity / width);
      return;
    }
    if (_soft > SwipeBack._softDistance || velocity > SwipeBack._softVelocity) {
      HapticFeedback.selectionClick();
      unawaited(_route?.navigator?.maybePop());
    }
    _soft = 0;
  }

  void _cancel() {
    if (_live case final c?) {
      _live = null;
      _settleLive(c, 0);
    }
    _soft = 0;
  }

  /// Như `_CupertinoBackGestureController.dragEnd`: hất đủ nhanh theo hướng
  /// nào thì đi hướng đó, không thì quá nửa màn mới đóng.
  void _settleLive(AnimationController c, double velocity) {
    final route = _route!;
    final navigator = route.navigator!;
    const curve = Curves.fastEaseInToSlowEaseOut;
    final bool stay;
    if (!route.isCurrent) {
      stay = route.isActive;
    } else if (velocity.abs() >= SwipeBack._minFling) {
      stay = velocity <= 0;
    } else {
      stay = c.value > 0.5;
    }
    if (stay) {
      c.animateTo(1, duration: SwipeBack._settle, curve: curve);
    } else {
      if (route.isCurrent) navigator.pop();
      if (c.isAnimating) {
        c.animateBack(0, duration: SwipeBack._settle, curve: curve);
      }
    }
    if (c.isAnimating) {
      late AnimationStatusListener done;
      done = (_) {
        navigator.didStopUserGesture();
        c.removeStatusListener(done);
      };
      c.addStatusListener(done);
    } else {
      navigator.didStopUserGesture();
    }
  }

  bool get _canPop {
    final route = _route;
    return route != null && !route.isFirst && route.isCurrent;
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: _down,
    behavior: HitTestBehavior.translucent,
    // Vùng cuộn ngang con đang ở đầu: vuốt tiếp = quay lại (như vuốt vào
    // khoảng trống).
    child: SwipeEdgeExit(
      enabled: _canPop,
      onExit: () => unawaited(_route?.navigator?.maybePop()),
      child: widget.child,
    ),
  );
}

/// Vuốt trái → phải khi vùng cuộn ngang (PageView giai đoạn, hàng chip…) ĐANG
/// ĐỨNG Ở ĐẦU: vùng cuộn không còn gì để lùi nên kéo thành "thoát ra ngoài"
/// (yêu cầu 14/12/2026) — [onExit] mở ngăn chức năng ở màn gốc tab, quay lại
/// ở màn đẩy vào. Đang lướt giữa chừng (lượt kéo bắt đầu khi chưa ở đầu) thì
/// không: kéo về tới đầu rồi kéo tiếp trong CÙNG lượt không thoát.
///
/// Bắt cả hai kiểu đầu mép: Android báo [OverscrollNotification]; iOS (nảy)
/// cho `pixels` xuống dưới `minScrollExtent`.
class SwipeEdgeExit extends StatefulWidget {
  const SwipeEdgeExit({
    super.key,
    required this.enabled,
    required this.onExit,
    required this.child,
  });

  final bool enabled;
  final VoidCallback onExit;
  final Widget child;

  /// Kéo quá đầu bao nhiêu thì thoát (bằng ngưỡng mở ngăn ở khoảng trống).
  static const double threshold = 56;

  @override
  State<SwipeEdgeExit> createState() => _SwipeEdgeExitState();
}

class _SwipeEdgeExitState extends State<SwipeEdgeExit> {
  bool _fromEdge = false;
  bool _fired = false;
  double _over = 0;

  bool _onScroll(ScrollNotification n) {
    if (!widget.enabled || n.metrics.axis != Axis.horizontal) return false;
    if (Directionality.of(context) == TextDirection.rtl) return false;
    final m = n.metrics;
    switch (n) {
      case ScrollStartNotification(dragDetails: _?):
        _fromEdge = m.pixels <= m.minScrollExtent + 0.5;
        _fired = false;
        _over = 0;
      case OverscrollNotification(:final dragDetails?, :final overscroll)
          when overscroll < 0 && _fromEdge:
        _over += -overscroll;
        _check(dragDetails.delta.dx);
      case ScrollUpdateNotification(:final dragDetails?)
          when _fromEdge && m.pixels < m.minScrollExtent:
        _over = m.minScrollExtent - m.pixels;
        _check(dragDetails.delta.dx);
      case ScrollEndNotification():
        _fromEdge = false;
        _over = 0;
      default:
        break;
    }
    return false;
  }

  void _check(double dx) {
    if (_fired || dx < 0 || _over < SwipeEdgeExit.threshold) return;
    _fired = true;
    HapticFeedback.selectionClick();
    widget.onExit();
  }

  @override
  Widget build(BuildContext context) =>
      NotificationListener<ScrollNotification>(
        onNotification: _onScroll,
        child: widget.child,
      );
}

/// Trang kiểu iOS có vuốt quay lại TOÀN MÀN ([SwipeBack]) thay cho
/// [CupertinoPage] (chỉ dải mép 20px).
class OmniCupertinoPage<T> extends Page<T> {
  const OmniCupertinoPage({
    required this.child,
    super.key,
    super.name,
    super.arguments,
    super.restorationId,
  });

  final Widget child;

  @override
  Route<T> createRoute(BuildContext context) => _OmniCupertinoRoute<T>(this);
}

class _OmniCupertinoRoute<T> extends PageRoute<T>
    with CupertinoRouteTransitionMixin<T> {
  _OmniCupertinoRoute(OmniCupertinoPage<T> page) : super(settings: page);

  OmniCupertinoPage<T> get _page => settings as OmniCupertinoPage<T>;

  @override
  DelegatedTransitionBuilder? get delegatedTransition =>
      CupertinoPageTransition.delegatedTransition;

  @override
  Widget buildContent(BuildContext context) =>
      SwipeBack(controller: () => controller!, child: _page.child);

  @override
  String? get title => null;

  @override
  bool get maintainState => true;

  @override
  String get debugLabel => '${super.debugLabel}(${_page.name})';
}
