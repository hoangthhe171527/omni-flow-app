import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/domain/industry_vocabulary.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../design/components/components.dart';
import '../../../../design/platform/omni_motion_scope.dart';
import '../../../../design/tokens/tokens.dart';
import '../../../tasks/tasks.dart';
import '../../application/plans_providers.dart';
import '../../domain/board_views.dart';
import '../widgets/board_task_card.dart';
import 'board_common.dart';

/// Kích thước dải cột (bản cũ `Board.dc.html` `.track`, `.col`).
abstract final class BoardMetrics {
  static const double columnWidth = 300;
  static const double gap = 10;

  /// Đệm trái/phải của dải.
  static const double inset = 16;

  static const double pitch = columnWidth + gap;
}

/// Snap từng cột, căn GIỮA cột vào giữa màn; cột đầu / cuối dừng ở mép dải.
/// Vuốt có vận tốc thì sang cột kế theo chiều vuốt, thả chậm về cột gần nhất.
///
/// [animate] = false (giảm chuyển động): nhảy thẳng tới cột đích.
class BoardSnapPhysics extends ScrollPhysics {
  const BoardSnapPhysics({super.parent, this.animate = true, this.count});

  final bool animate;

  /// Số cột trên dải (kẹp đầu cuối).
  final int? count;

  @override
  BoardSnapPhysics applyTo(ScrollPhysics? ancestor) => BoardSnapPhysics(
    parent: buildParent(ancestor),
    animate: animate,
    count: count,
  );

  /// Vị trí cuộn đặt cột [index] vào giữa (kẹp trong tầm cuộn).
  static double offsetOf(int index, ScrollMetrics metrics) =>
      (BoardMetrics.inset +
              BoardMetrics.columnWidth / 2 +
              index * BoardMetrics.pitch -
              metrics.viewportDimension / 2)
          .clamp(metrics.minScrollExtent, metrics.maxScrollExtent);

  /// Cột đang ở giữa màn tại [metrics].
  static int indexAt(ScrollMetrics metrics, int count) =>
      ((metrics.pixels +
                  metrics.viewportDimension / 2 -
                  BoardMetrics.inset -
                  BoardMetrics.columnWidth / 2) /
              BoardMetrics.pitch)
          .round()
          .clamp(0, math.max(0, count - 1));

  double _target(ScrollMetrics metrics, double velocity, double tolerance) {
    var index =
        (metrics.pixels +
            metrics.viewportDimension / 2 -
            BoardMetrics.inset -
            BoardMetrics.columnWidth / 2) /
        BoardMetrics.pitch;
    if (velocity < -tolerance) {
      index -= 0.5;
    } else if (velocity > tolerance) {
      index += 0.5;
    }
    final content =
        metrics.maxScrollExtent -
        metrics.minScrollExtent +
        metrics.viewportDimension -
        2 * BoardMetrics.inset +
        BoardMetrics.gap;
    final count =
        this.count ?? math.max(1, (content / BoardMetrics.pitch).round());
    return offsetOf(index.round().clamp(0, math.max(0, count - 1)), metrics);
  }

  /// Vị trí dừng khi thả ở [metrics] với vận tốc [velocity] (px/s).
  @visibleForTesting
  double targetFor(ScrollMetrics metrics, double velocity) =>
      _target(metrics, velocity, toleranceFor(metrics).velocity);

  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) {
    if ((velocity <= 0 && position.pixels <= position.minScrollExtent) ||
        (velocity >= 0 && position.pixels >= position.maxScrollExtent)) {
      return super.createBallisticSimulation(position, velocity);
    }
    final tolerance = toleranceFor(position);
    final target = _target(position, velocity, tolerance.velocity);
    if ((target - position.pixels).abs() < tolerance.distance) return null;
    if (!animate) return _JumpSimulation(target);
    return ScrollSpringSimulation(
      spring,
      position.pixels,
      target,
      velocity,
      tolerance: tolerance,
    );
  }

  @override
  bool get allowImplicitScrolling => false;
}

/// Tới đích ngay ở khung đầu tiên.
class _JumpSimulation extends Simulation {
  _JumpSimulation(this._target);

  final double _target;

  @override
  double x(double time) => _target;

  @override
  double dx(double time) => 0;

  @override
  bool isDone(double time) => true;
}

/// Bảng › Kanban trên điện thoại (duyệt 09/12/2026, artifact "Bảng Đàn cơ",
/// trả về kiểu bản cũ): dải cột 300 lướt ngang trên ảnh bìa, snap từng cột,
/// hé cột kế; đầu cột "Tên  n" (+ "n quá hạn", ổ khoá ở cột có Cổng chất
/// lượng và cột "Đã giao"); thẻ cuộn dọc TRONG cột.
///
/// Giữ thẻ ~0,4 giây để nhấc: kéo sang cột khác để chuyển (tới mép màn dải tự
/// lướt sang cột kế); giữ rồi thả tại chỗ = menu nhanh. Lối không cử chỉ:
/// hành động trợ năng "Chuyển sang `cột`" trên thẻ, và chạm thẻ → chi tiết.
class BoardKanbanTrack extends StatefulWidget {
  const BoardKanbanTrack({
    super.key,
    required this.board,
    required this.onOpen,
    required this.canComplete,
    this.initialIndex = 0,
    this.onColumnChanged,
    this.onDrop,
    this.dropBlockReason,
    this.onBlocked,
    this.onQuickMenu,
    this.busy = const {},
    this.bottomPadding = 0,
    this.clock,
  });

  final BoardBuckets board;
  final ValueChanged<Task> onOpen;
  final bool canComplete;

  /// Cột hiện ra đầu tiên.
  final int initialIndex;

  /// Cột ở giữa màn đổi (sau khi dải dừng).
  final ValueChanged<int>? onColumnChanged;

  /// Thả [task] vào cột thứ [column]. null = không chuyển được (chỉ xem).
  final void Function(Task task, int column)? onDrop;

  /// Lý do cột [column] không nhận [task] (Cổng chất lượng…); null = nhận.
  final String? Function(Task task, int column)? dropBlockReason;

  /// Thả vào cột không nhận (Cổng chất lượng…): báo [reason].
  final ValueChanged<String>? onBlocked;

  /// Giữ thẻ rồi thả tại chỗ: menu nhanh neo vào thẻ.
  final void Function(Task task, Rect anchor)? onQuickMenu;

  /// Việc đang gửi lên server — không nhấc được.
  final Set<String> busy;

  /// Chỗ chừa dưới cột (nút +, vùng an toàn).
  final double bottomPadding;
  final DateTime? clock;

  @override
  State<BoardKanbanTrack> createState() => BoardKanbanTrackState();
}

class BoardKanbanTrackState extends State<BoardKanbanTrack> {
  late final ScrollController _track = ScrollController(
    initialScrollOffset: _offsetGuess(widget.initialIndex),
  );

  /// Đang kéo: hướng tự lướt ở mép (−1 trái, 1 phải, 0 đứng).
  int _edge = 0;
  Timer? _edgeTimer;

  /// Góc trên-trái của thẻ lúc nhấc: thả gần đó (< 12) = giữ tại chỗ.
  Offset? _dragOrigin;
  int _current = 0;

  static const double _edgeZone = 40;

  @override
  void initState() {
    super.initState();
    _current = widget.initialIndex;
  }

  /// Ước lượng trước khi biết bề rộng màn: đặt mép trái cột ở lề.
  static double _offsetGuess(int index) =>
      math.max(0, index * BoardMetrics.pitch - BoardMetrics.gap * 2);

  @override
  void dispose() {
    _edgeTimer?.cancel();
    _track.dispose();
    super.dispose();
  }

  /// Lướt tới cột [index] (từ "Xem tất cả nhóm").
  void showColumn(int index) {
    if (!_track.hasClients) return;
    final target = BoardSnapPhysics.offsetOf(index, _track.position);
    if (OmniMotion.enabled(context)) {
      _track.animateTo(
        target,
        duration: const Duration(milliseconds: 380),
        curve: OmniCurves.standard,
      );
    } else {
      _track.jumpTo(target);
    }
    _setCurrent(index);
  }

  void _setCurrent(int index) {
    if (index == _current) return;
    _current = index;
    widget.onColumnChanged?.call(index);
  }

  bool _onScroll(ScrollNotification n) {
    if (n.depth == 0 &&
        n.metrics.axis == Axis.horizontal &&
        n is ScrollEndNotification) {
      _setCurrent(
        BoardSnapPhysics.indexAt(n.metrics, widget.board.columns.length),
      );
    }
    // Cuộn trong bảng không đổi thanh trên (nền ảnh, thanh luôn trong suốt).
    return true;
  }

  // ── Tự lướt ở mép khi đang kéo ───────────────────────────────────────────

  void _onDragMove(Offset global) {
    final w = MediaQuery.sizeOf(context).width;
    final side = global.dx < _edgeZone
        ? -1
        : global.dx > w - _edgeZone
        ? 1
        : 0;
    if (side == _edge) return;
    _edge = side;
    _edgeTimer?.cancel();
    if (side == 0) return;
    _stepEdge();
    _edgeTimer = Timer.periodic(
      const Duration(milliseconds: 700),
      (_) => _stepEdge(),
    );
  }

  void _stepEdge() {
    if (!_track.hasClients || _edge == 0) return;
    final pos = _track.position;
    final here = BoardSnapPhysics.indexAt(pos, widget.board.columns.length);
    final next = (here + _edge).clamp(0, widget.board.columns.length - 1);
    if (next == here) return;
    showColumn(next);
  }

  void _endDrag() {
    _edge = 0;
    _edgeTimer?.cancel();
    _edgeTimer = null;
  }

  @override
  Widget build(BuildContext context) {
    final columns = widget.board.columns;
    return NotificationListener<ScrollNotification>(
      onNotification: _onScroll,
      child: LayoutBuilder(
        builder: (context, box) => ListView.separated(
          key: const Key('board-track'),
          controller: _track,
          scrollDirection: Axis.horizontal,
          physics: BoardSnapPhysics(
            animate: OmniMotion.enabled(context),
            count: columns.length,
          ),
          padding: const EdgeInsets.symmetric(horizontal: BoardMetrics.inset),
          itemCount: columns.length,
          separatorBuilder: (_, _) => const SizedBox(width: BoardMetrics.gap),
          itemBuilder: (context, i) => Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: math.max(
                  120,
                  box.maxHeight - widget.bottomPadding - OmniSpacing.sm,
                ),
              ),
              child: _column(context, i),
            ),
          ),
        ),
      ),
    );
  }

  Widget _column(BuildContext context, int i) {
    final section = widget.board.columns[i];
    final tasks = widget.board.buckets[i];
    final today = VnTime.today(widget.clock);
    final overdue = tasks.where((t) => isBoardOverdue(t, today)).length;
    final scheme = Theme.of(context).colorScheme;
    final locked = section.isDelivered || section.requiresChecklist;
    final acceptsDrop = widget.onDrop != null && !section.isDelivered;

    Widget body = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 44,
          child: Row(
            children: [
              const SizedBox(width: OmniSpacing.xs),
              Flexible(
                child: Text(
                  section.name,
                  key: ValueKey('board-column-name-${section.id}'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: OmniType.bodyStrong.copyWith(color: scheme.onSurface),
                ),
              ),
              const SizedBox(width: OmniSpacing.sm),
              Text(
                '${tasks.length}',
                key: ValueKey('board-column-count-${section.id}'),
                style: OmniType.bodyStrong.copyWith(
                  color: scheme.onSurfaceVariant,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const Spacer(),
              if (overdue > 0)
                OmniStatusLabel(
                  key: ValueKey('board-column-overdue-${section.id}'),
                  label: '$overdue quá hạn',
                  tone: OmniTone.danger,
                ),
              if (locked) ...[
                const SizedBox(width: OmniSpacing.sm),
                Icon(
                  LucideIcons.lock,
                  size: OmniIconSize.sm,
                  color: scheme.onSurfaceVariant,
                  semanticLabel: section.isDelivered
                      ? 'Tự chuyển khi giao'
                      : 'Có Cổng chất lượng',
                ),
              ],
              const SizedBox(width: OmniSpacing.xs),
            ],
          ),
        ),
        if (section.isDelivered)
          BoardHint(
            icon: LucideIcons.lock,
            text:
                'Theo Kho: việc tự vào đây khi ${Vocab.unit} được giao cho khách.',
          ),
        if (tasks.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: OmniSpacing.xl),
            child: Text(
              'Chưa có việc.',
              textAlign: TextAlign.center,
              style: OmniType.body.copyWith(color: scheme.onSurfaceVariant),
            ),
          )
        else
          Flexible(
            child: ListView.separated(
              key: ValueKey('board-column-list-${section.id}'),
              shrinkWrap: true,
              padding: EdgeInsets.zero,
              itemCount: tasks.length,
              separatorBuilder: (_, _) =>
                  const SizedBox(height: OmniSpacing.sm),
              itemBuilder: (context, k) =>
                  _card(context, tasks[k], i, section.isDelivered),
            ),
          ),
      ],
    );

    body = Container(
      key: ValueKey('board-column-${section.id}'),
      width: BoardMetrics.columnWidth,
      padding: const EdgeInsets.fromLTRB(
        OmniSpacing.sm + 2,
        OmniSpacing.xs,
        OmniSpacing.sm + 2,
        OmniSpacing.sm + 2,
      ),
      decoration: BoxDecoration(
        color: Theme.of(context).scaffoldBackgroundColor,
        borderRadius: OmniRadius.xlAll,
        boxShadow: OmniShadows.raised,
      ),
      child: body,
    );

    if (!acceptsDrop) return body;
    return DragTarget<Task>(
      onWillAcceptWithDetails: (d) => d.data.sectionId != section.id,
      onAcceptWithDetails: (d) {
        _endDrag();
        final reason = widget.dropBlockReason?.call(d.data, i);
        if (reason != null) {
          widget.onBlocked?.call(reason);
          return;
        }
        unawaited(HapticFeedback.selectionClick());
        widget.onDrop!(d.data, i);
      },
      builder: (context, candidates, _) {
        final hovered = candidates.whereType<Task>().firstOrNull;
        final blocked =
            hovered != null && widget.dropBlockReason?.call(hovered, i) != null;
        return Container(
          foregroundDecoration: hovered == null
              ? null
              : BoxDecoration(
                  borderRadius: OmniRadius.xlAll,
                  border: Border.all(
                    color: blocked ? scheme.error : scheme.primary,
                    width: 2,
                  ),
                ),
          child: body,
        );
      },
    );
  }

  Widget _card(BuildContext context, Task t, int column, bool delivered) {
    final movable =
        widget.onDrop != null &&
        !delivered &&
        !t.isLocked &&
        !widget.busy.contains(t.id);
    final columns = widget.board.columns;

    final card = BoardTaskCard(
      key: ValueKey('board-card-${t.id}'),
      task: t,
      rise: false,
      canComplete: widget.canComplete,
      onTap: () => widget.onOpen(t),
      // Không kéo được (chỉ xem / đã giao): giữ thẻ vẫn là menu nhanh.
      onLongPress: movable || widget.onQuickMenu == null || delivered
          ? null
          : () {
              final anchor = boardAnchorOf(context);
              if (anchor != null) widget.onQuickMenu!(t, anchor);
            },
    );
    if (!movable) return card;

    // Lối thay cho kéo-thả (WCAG 2.5.7): mỗi cột nhận được là một hành động
    // trợ năng trên thẻ.
    final semanticsActions = <CustomSemanticsAction, VoidCallback>{
      for (var j = 0; j < columns.length; j++)
        if (j != column &&
            !columns[j].isDelivered &&
            columns[j].id.isNotEmpty &&
            widget.dropBlockReason?.call(t, j) == null)
          CustomSemanticsAction(label: 'Chuyển sang ${columns[j].name}'): () =>
              widget.onDrop!(t, j),
    };

    return Builder(
      builder: (cardContext) {
        return Semantics(
          customSemanticsActions: semanticsActions,
          child: LongPressDraggable<Task>(
            data: t,
            delay: const Duration(milliseconds: 400),
            hapticFeedbackOnStart: true,
            onDragStarted: () {
              final box = cardContext.findRenderObject() as RenderBox?;
              _dragOrigin = box?.localToGlobal(Offset.zero);
            },
            onDragUpdate: (d) => _onDragMove(d.globalPosition),
            onDraggableCanceled: (_, offset) {
              _endDrag();
              // Giữ rồi thả tại chỗ: menu nhanh.
              final start = _dragOrigin;
              _dragOrigin = null;
              if (start != null &&
                  (offset - start).distance < 12 &&
                  widget.onQuickMenu != null) {
                final anchor = boardAnchorOf(cardContext);
                if (anchor != null) widget.onQuickMenu!(t, anchor);
              }
            },
            onDragEnd: (_) => _endDrag(),
            feedback: _DragFeedback(child: card),
            childWhenDragging: Opacity(opacity: .35, child: card),
            child: card,
          ),
        );
      },
    );
  }
}

/// Bản nổi của thẻ đang kéo: cùng bề rộng, nghiêng nhẹ, bóng sâu.
class _DragFeedback extends StatelessWidget {
  const _DragFeedback({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final motion = OmniMotion.enabled(context);
    return Transform.rotate(
      angle: motion ? 0.035 : 0,
      child: Material(
        type: MaterialType.transparency,
        child: Container(
          width: BoardMetrics.columnWidth - 2 * (OmniSpacing.sm + 2),
          decoration: BoxDecoration(
            borderRadius: OmniRadius.xlAll,
            boxShadow: OmniShadows.dragging,
          ),
          child: child,
        ),
      ),
    );
  }
}

/// Lý do cột thứ [column] của [board] không nhận [task]; null = nhận.
String? boardDropBlockReason(BoardBuckets board, Task task, int column) {
  final s = board.columns[column];
  if (s.isDelivered) return 'Tự chuyển khi giao đơn';
  if (s.id.isEmpty) return 'Kế hoạch chưa có nhóm việc';
  return qualityGateReason(s, task);
}
