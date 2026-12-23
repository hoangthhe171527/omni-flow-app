import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/error/app_exception.dart';
import '../../../../design/components/omni_avatar.dart';
import '../../../../design/components/omni_dashed_circle.dart';
import '../../../../design/components/omni_feedback.dart';
import '../../../../design/components/omni_motion_widgets.dart';
import '../../../../design/components/omni_status_chip.dart';
import '../../../../design/components/omni_tabs.dart';
import '../../../../design/components/omni_task_chip.dart';
import '../../../../design/platform/omni_motion_scope.dart';
import '../../../../design/tokens/tokens.dart';
import '../../../tasks/tasks.dart';
import '../../application/plans_providers.dart';

/// Thẻ việc trên bảng kế hoạch (`Board.dc.html` `.card`).
///
/// Từ trên xuống: dải nhãn (vạch 32×6), hàng ô tích + tiêu đề + ghim, hàng
/// meta lùi 28 (chip hạn, việc con, tệp, bình luận, người làm ở mép phải).
///
/// Việc con kế tiếp, thanh tiến độ và điểm kiểm tra đã rời thẻ: xem ở chi
/// tiết. `TaskCard` vẫn là thẻ của "Việc của tôi", Workload và tìm kiếm.
///
/// Việc gắn với cây trong Kho (`task.unit`, Kho nối Xưởng) vẽ khác: tên cây
/// (hãng + model) với serial mờ thay cho tiêu đề gõ tay, dòng "khách · lô"
/// (đậm khi cây đã bán mà việc chưa xong), vạch tiến độ công đoạn + `8/10`.
class BoardTaskCard extends ConsumerStatefulWidget {
  const BoardTaskCard({
    super.key,
    required this.task,
    required this.onTap,
    this.delay = Duration.zero,
    this.rise = true,
    this.canComplete = false,
    this.action,
    this.onLongPress,
  });

  final Task task;
  final VoidCallback onTap;

  /// Nút cuối thẻ (artifact viec-daco "Chuyển sang ›", viec-theo-nguoi "Giao
  /// cho ›"). Có nút thì người làm về đầu hàng meta, nút đứng mép phải.
  final Widget? action;

  /// Chạm giữ thẻ: menu nhanh (viec-the-nhanh).
  final VoidCallback? onLongPress;

  /// Độ trễ của hiệu ứng `rise`, để các thẻ trong một cột hiện lần lượt.
  final Duration delay;

  /// false = hiện ngay. Bảng chỉ cho thẻ "rise" ở lần ĐẦU nó hiện: danh sách
  /// lười dựng lại thẻ khi cuộn về, và phát lại hiệu ứng lúc đó đọc như giật.
  final bool rise;

  /// `taskAccess.canComplete`. false = không có ô tích.
  final bool canComplete;

  @override
  ConsumerState<BoardTaskCard> createState() => _BoardTaskCardState();
}

class _BoardTaskCardState extends ConsumerState<BoardTaskCard>
    with SingleTickerProviderStateMixin {
  /// Trạng thái xong đã tích nhưng server chưa trả về thẻ mới. null = theo
  /// [Task.isDone].
  bool? _doneOverride;
  bool _saving = false;

  late final AnimationController _tick = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 350),
  );

  /// `@keyframes tick`: 1 → 1.25 ở 40% → 1, cubic(.2,.8,.2,1).
  late final Animation<double> _bounce = TweenSequence<double>([
    TweenSequenceItem(
      tween: Tween<double>(
        begin: 1,
        end: 1.25,
      ).chain(CurveTween(curve: OmniCurves.standard)),
      weight: 40,
    ),
    TweenSequenceItem(
      tween: Tween<double>(
        begin: 1.25,
        end: 1,
      ).chain(CurveTween(curve: OmniCurves.standard)),
      weight: 60,
    ),
  ]).animate(_tick);

  bool get _done => _doneOverride ?? widget.task.isDone;

  @override
  void didUpdateWidget(BoardTaskCard old) {
    super.didUpdateWidget(old);
    // Bản server mới về: nó là sự thật, bỏ phần lạc quan.
    if (old.task.status != widget.task.status && !_saving) {
      _doneOverride = null;
    }
  }

  @override
  void dispose() {
    _tick.dispose();
    super.dispose();
  }

  Future<void> _toggle() async {
    if (_saving) return;
    final next = !_done;
    // Lấy trước khi await: thẻ có thể rời cây (cuộn, đổi lọc) trước khi
    // server trả lời.
    final container = ProviderScope.containerOf(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final api = ref.read(tasksApiProvider);
    final planId = widget.task.projectId;

    unawaited(HapticFeedback.lightImpact());
    setState(() {
      _doneOverride = next;
      _saving = true;
    });
    if (OmniMotion.enabled(context)) unawaited(_tick.forward(from: 0));

    try {
      // Mở lại gửi `todo` như web (`kReopenStatus`), cùng đường với nút
      // Hoàn thành ở chi tiết (vòng tick ở dòng tên — TitleRow).
      await api.setStatus(widget.task.id, next ? 'done' : kReopenStatus);
      if (planId != null) container.invalidate(planTasksProvider(planId));
      // Việc xưởng xong / mở lại: server đổi tình trạng cây, Kho tải lại.
      if (widget.task.subject != null) {
        container.read(unitWorkRevisionProvider.notifier).state++;
      }
      if (mounted) setState(() => _saving = false);
    } on AppException catch (error) {
      // Lời của server (422 còn việc con chưa xong, 403 chỉ xem…): người
      // dùng cần biết VÌ SAO, không phải thử lại mãi.
      _fail(
        messenger,
        failureText(error, 'Chưa lưu được. Kiểm tra mạng rồi thử lại.'),
      );
    } on Object {
      _fail(messenger, 'Chưa lưu được. Vui lòng thử lại.');
    }
  }

  void _fail(ScaffoldMessengerState? messenger, String message) {
    if (mounted) {
      setState(() {
        _doneOverride = null;
        _saving = false;
      });
    }
    showOmniToast(null, message, messenger: messenger);
  }

  @override
  Widget build(BuildContext context) {
    final task = widget.task;
    final scheme = Theme.of(context).colorScheme;
    final done = _done;
    // `canComplete` chỉ bật cho quản lý (bảng tính từ quyền quản lý kế
    // hoạch): quản lý tích nhanh được kể cả khi việc con còn mở.
    final canCompleteThis = widget.canComplete && !task.isLocked;
    final catalog = ref.watch(taskLabelsProvider).valueOrNull ?? const [];
    final byCode = {for (final l in catalog) l.code: l};
    final labels = [for (final code in task.labels) ?byCode[code]];
    final unit = task.unit;
    // Theo trạng thái lạc quan: vừa tích xong thì thôi tô ưu tiên ngay.
    final soldPriority = isSoldPriority(unit, done: done);

    final meta = <Widget>[
      // Cờ vấn đề (TNP_DON_HANG_THEO_CAY §4.3): đỏ, đứng đầu hàng.
      if (task.issue != null)
        const OmniTaskChip.late(
          'Vấn đề',
          key: ValueKey('card-issue'),
          icon: LucideIcons.octagonAlert,
        ),
      // Theo trạng thái lạc quan: vừa tích xong thì thôi báo quá hạn ngay,
      // không đợi server.
      if (task.dueDate != null)
        DueChip(
          task: done == task.isDone
              ? task
              : task.copyWith(status: done ? 'done' : kReopenStatus),
          icon: LucideIcons.calendar,
        ),
      if (task.priority == 'high') const OmniTaskChip.high('Ưu tiên cao'),
      // Việc có cây: tiến độ là vạch + `8/10` ngay dưới tên, không lặp ở đây.
      // Tiến độ x/y là nhãn trạng thái (spec phong cách iOS §3.4).
      if (task.hasSubtasks && unit == null)
        Semantics(
          key: const ValueKey('card-checklist'),
          container: true,
          label: '${task.doneCount} trên ${task.totalCount} việc con xong',
          excludeSemantics: true,
          child: OmniStatusLabel(
            label: '${task.doneCount}/${task.totalCount}',
            icon: _isAllDone(task)
                ? LucideIcons.circleCheck
                : LucideIcons.listChecks,
            tone: progressTone(task),
          ),
        ),
      if (task.attachmentCount > 0)
        _Meta(
          icon: LucideIcons.paperclip,
          text: '${task.attachmentCount}',
          semantics: '${task.attachmentCount} tệp đính kèm',
        ),
      if (task.commentCount > 0)
        _Meta(
          icon: LucideIcons.messageCircle,
          text: '${task.commentCount}',
          semantics: '${task.commentCount} bình luận',
        ),
    ];

    // Hàng tiêu đề bắt đầu dưới dải nhãn (6 + lề 8).
    final rowTop = labels.isEmpty ? 0.0 : 14.0;

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (labels.isNotEmpty)
          Semantics(
            container: true,
            label: 'Nhãn: ${labels.map((l) => l.label).join(', ')}',
            excludeSemantics: true,
            child: Padding(
              padding: const EdgeInsets.only(left: 2, bottom: 8),
              child: Row(
                children: [
                  for (var i = 0; i < labels.length; i++) ...[
                    if (i > 0) const SizedBox(width: 4),
                    Container(
                      key: ValueKey('label-bar-${labels[i].code}'),
                      width: 32,
                      height: 6,
                      decoration: BoxDecoration(
                        color: OmniLabelColors.parseHex(labels[i].color),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // `.ck` 44 lề âm −10/−8: chiếm 26 × 22 trong dòng, cách 6.
            if (canCompleteThis) const SizedBox(width: 32, height: 22),
            Expanded(
              child: Text.rich(
                TextSpan(
                  // Cây thiếu cả hãng lẫn model thì vẫn phải có tên để đọc.
                  text: unit == null || unit.name.isEmpty
                      ? task.title
                      : unit.name,
                  children: [
                    if (unit?.serial case final serial?)
                      TextSpan(
                        text: ' $serial',
                        style: TextStyle(
                          fontWeight: FontWeight.w400,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
                style: OmniType.bodySm.copyWith(
                  fontWeight: FontWeight.w500,
                  height: 1.35,
                  decoration: done ? TextDecoration.lineThrough : null,
                  color: done ? scheme.onSurfaceVariant : scheme.onSurface,
                ),
              ),
            ),
            if (task.isPinned) ...[
              const SizedBox(width: 6),
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Semantics(
                  container: true,
                  label: 'Đã ghim',
                  child: ExcludeSemantics(
                    // Dấu ghim không bấm được: chữ phụ, không màu nhấn.
                    child: Icon(
                      LucideIcons.pin,
                      size: 16,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
        if (unit != null)
          Padding(
            padding: EdgeInsets.only(top: 2, left: canCompleteThis ? 32 : 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (unit.specText case final s?)
                  Text(
                    s,
                    key: const ValueKey('card-unit-specs'),
                    style: OmniType.micro.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                Text(
                  unit.customerLine,
                  key: const ValueKey('card-unit-line'),
                  style: OmniType.micro.copyWith(
                    fontWeight: soldPriority
                        ? FontWeight.w600
                        : FontWeight.w400,
                    color: soldPriority
                        ? scheme.onSurface
                        : scheme.onSurfaceVariant,
                  ),
                ),
                if (task.hasSubtasks)
                  Padding(
                    padding: const EdgeInsets.only(top: 7),
                    child: Semantics(
                      container: true,
                      label:
                          '${task.doneCount} trên ${task.totalCount} công đoạn xong',
                      excludeSemantics: true,
                      child: Row(
                        children: [
                          Expanded(
                            child: OmniProgressBar(
                              key: const ValueKey('card-unit-progress'),
                              value: task.progress,
                            ),
                          ),
                          const SizedBox(width: 8),
                          OmniStatusLabel(
                            key: const ValueKey('card-unit-count'),
                            label: '${task.doneCount}/${task.totalCount}',
                            icon: _isAllDone(task) ? LucideIcons.check : null,
                            tone: progressTone(task),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        Padding(
          padding: EdgeInsets.only(top: 8, left: canCompleteThis ? 28 : 0),
          child: widget.action == null
              ? Row(
                  children: [
                    Expanded(
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: meta,
                      ),
                    ),
                    const SizedBox(width: 6),
                    _Assignees(
                      names: task.assigneeNames,
                      avatars: task.assigneeAvatars,
                    ),
                  ],
                )
              : Row(
                  children: [
                    Expanded(
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          _Assignees(
                            names: task.assigneeNames,
                            avatars: task.assigneeAvatars,
                          ),
                          ...meta,
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    widget.action!,
                  ],
                ),
        ),
      ],
    );

    final card = Semantics(
      button: true,
      label: _semanticLabel(done),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: widget.onTap,
          onLongPress: widget.onLongPress,
          borderRadius: const BorderRadius.all(Radius.circular(10)),
          child: Container(
            key: const ValueKey('card-shell'),
            padding: const EdgeInsets.fromLTRB(8, 10, 10, 10),
            decoration: BoxDecoration(
              color: scheme.surface,
              // Thẻ nền đặc bo 10 lồng trong cột bo 16, không bóng (spec
              // phong cách iOS §3.5: chỉ thứ nổi mới có bóng).
              borderRadius: BorderRadius.circular(10),
            ),
            child: content,
          ),
        ),
      ),
    );

    final body = !canCompleteThis
        ? card
        : Stack(
            clipBehavior: Clip.none,
            children: [
              card,
              // Vùng chạm 44 phủ mép trên-trái thẻ; ô vẽ 20 nằm đúng chỗ của
              // `.ck` (trái 10, trên = hàng tiêu đề + 1).
              Positioned(
                left: 0,
                top: math.max(0, 10 + rowTop - 11),
                child: _TickBox(
                  done: done,
                  bounce: _bounce,
                  boxTop: 10 + rowTop + 1 - math.max(0, 10 + rowTop - 11),
                  onTap: _toggle,
                ),
              ),
            ],
          );

    // Mờ .78 bọc CẢ thẻ lẫn ô tích (`.card` opacity): ô tích nằm ngoài thẻ
    // trong Stack nên đặt Opacity bên trong là bỏ sót nó. Chưa xong thì không
    // bọc Opacity(1.0) để đỡ cấp phát lớp đệm mỗi khung cuộn.
    return OmniRise(
      delay: widget.delay,
      animate: widget.rise,
      child: done
          ? Opacity(
              key: const ValueKey('card-opacity'),
              opacity: 0.78,
              child: body,
            )
          : body,
    );
  }

  String _semanticLabel(bool done) {
    final task = widget.task;
    final unit = task.unit;
    final parts = <String>[
      if (unit == null)
        task.title
      else ...[
        [unit.name, ?unit.serial].join(' '),
        unit.customerLine,
      ],
    ];
    if (done) {
      parts.add('đã xong');
    } else {
      final due = dueToneOf(task);
      if (due.tone == DueTone.late) parts.add(due.label.toLowerCase());
    }

    return parts.join(', ');
  }
}

/// Ô tích `.ck` / `.box`: vùng chạm 44, ô vẽ 20 bo 5.
class _TickBox extends StatelessWidget {
  const _TickBox({
    required this.done,
    required this.bounce,
    required this.boxTop,
    required this.onTap,
  });

  final bool done;
  final Animation<double> bounce;

  /// Đỉnh ô vẽ tính từ đỉnh vùng chạm.
  final double boxTop;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final faint = OmniTaskTones.of(context).faint;

    return Semantics(
      button: true,
      toggled: done,
      label: done ? 'Bỏ đánh dấu xong' : 'Đánh dấu xong',
      excludeSemantics: true,
      child: GestureDetector(
        key: const ValueKey('tick-target'),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox.square(
          dimension: 44,
          child: Padding(
            padding: EdgeInsets.only(left: 10, top: boxTop),
            child: Align(
              alignment: Alignment.topLeft,
              child: ScaleTransition(
                key: const ValueKey('tick-bounce'),
                scale: bounce,
                child: Container(
                  key: const ValueKey('tick-box'),
                  width: 20,
                  height: 20,
                  decoration: BoxDecoration(
                    // Nền đặc theo chế độ (Tối #2F6FE0) + ✓ trắng (G7).
                    color: done
                        ? OmniColors.primaryFillOf(context)
                        : scheme.surface,
                    borderRadius: BorderRadius.circular(6),
                    border: done ? null : Border.all(color: faint, width: 1.5),
                  ),
                  child: done
                      ? Icon(LucideIcons.check, size: 14, color: Colors.white)
                      : null,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

bool _isAllDone(Task task) =>
    progressLevelOf(task.doneCount, task.totalCount) == ProgressLevel.done;

/// Giọng nhãn `x/y` việc con theo bốn mức ([progressLevelOf]), cùng bảng với
/// nhãn tiến độ ở Đơn hàng: đỏ, vàng, xanh; 10/10 là xanh kèm tick (spec phong
/// cách iOS §3.4). App cố ý không có chữ xanh lá (xem `OmniColors.success`).
@visibleForTesting
OmniTone progressTone(Task task) =>
    switch (progressLevelOf(task.doneCount, task.totalCount)) {
      ProgressLevel.low => OmniTone.danger,
      ProgressLevel.mid => OmniTone.warning,
      ProgressLevel.near || ProgressLevel.done => OmniTone.info,
      null => OmniTone.neutral,
    };

/// `.mt`: biểu tượng 14, cách 3, chữ 12 màu phụ.
class _Meta extends StatelessWidget {
  const _Meta({
    required this.icon,
    required this.text,
    required this.semantics,
  });

  final IconData icon;
  final String text;
  final String semantics;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurfaceVariant;

    return Semantics(
      container: true,
      label: semantics,
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 3),
          Text(
            text,
            style: OmniType.micro.copyWith(
              fontWeight: FontWeight.w400,
              color: color,
              fontFeatures: OmniType.tabular,
            ),
          ),
        ],
      ),
    );
  }
}

/// `.av`: avatar 24 (viền 2 màu `surface`), chồng −6, tối đa 3 + "+n".
/// Chưa ai làm thì vòng nét đứt có +.
class _Assignees extends StatelessWidget {
  const _Assignees({required this.names, this.avatars = const []});

  final List<String> names;
  final List<String?> avatars;

  static const _max = 3;
  static const double _size = 24;
  static const double _ring = 2;
  static const double _step = _size - 6;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (names.isEmpty) {
      return Semantics(
        container: true,
        label: 'Chưa giao ai',
        excludeSemantics: true,
        child: OmniDashedCircle(
          size: _size,
          color: OmniTaskTones.of(context).faint,
          fill: scheme.surface,
        ),
      );
    }

    final shown = names.take(_max).toList();
    final extra = names.length - shown.length;

    return Semantics(
      container: true,
      label: names.join(', '),
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: _size + (shown.length - 1) * _step,
            height: _size,
            child: Stack(
              children: [
                for (var i = 0; i < shown.length; i++)
                  Positioned(
                    left: i * _step,
                    child: Container(
                      key: const ValueKey('assignee'),
                      width: _size,
                      height: _size,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: scheme.surface, width: _ring),
                      ),
                      child: _Face(
                        name: shown[i],
                        imageUrl: i < avatars.length ? avatars[i] : null,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (extra > 0) ...[
            const SizedBox(width: OmniSpacing.xs),
            Text(
              '+$extra',
              style: OmniType.micro.copyWith(
                color: scheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Mặt người trong avatar 20: ảnh nếu có, không thì MỘT chữ cái (tên gọi,
/// chữ cuối) 12 w600 — avatar 20 không chứa nổi hai chữ ở cỡ 12.
class _Face extends StatelessWidget {
  const _Face({required this.name, this.imageUrl});

  final String name;
  final String? imageUrl;

  @override
  Widget build(BuildContext context) {
    if (imageUrl != null) {
      return OmniAvatar(name: name, imageUrl: imageUrl, size: 20);
    }
    final dark = Theme.of(context).brightness == Brightness.dark;
    // MỘT chữ (ô 20 không vừa hai chữ cỡ 12): chữ đầu của chữ CUỐI — tên
    // người Việt gọi theo chữ cuối ("Trần Minh" → M, "Hoàng" → H).
    final words = name.trim().split(RegExp(r'\s+'));
    final initial = words.last.isEmpty
        ? '?'
        : words.last.characters.first.toUpperCase();

    return Container(
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: dark ? OmniColors.darkAvatarSurface : OmniColors.avatarSurface,
      ),
      child: Text(
        initial,
        style: OmniType.micro.copyWith(
          height: 1,
          fontWeight: FontWeight.w600,
          color: dark
              ? OmniColors.darkAvatarForeground
              : OmniColors.avatarForeground,
        ),
      ),
    );
  }
}
