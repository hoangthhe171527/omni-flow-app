import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../core/domain/industry_vocabulary.dart';
import '../../../../../core/utils/formatters.dart';
import '../../../../../design/components/components.dart';
import '../../../../../design/tokens/tokens.dart';
import '../../../domain/task.dart';
import '../due_chip.dart';
import '../edit_sheets.dart';

/// Thẻ thông tin của chi tiết việc (artifact viec-the): Nhóm công việc,
/// Người phụ trách, Thời gian, Cây trong Kho, Điểm KPI, rồi "Thông tin thêm"
/// (viec-the-them). Đánh giá, Ưu tiên… nằm ở "Thông tin thêm" (dùng
/// [TaskInfoRow] trực tiếp).
///
/// Dòng 48, nhãn trái rộng 104 chữ 14 màu phụ (nhãn như web
/// `detail-fields.tsx`). Mọi hành động là callback; null = chỉ hiển thị.
///
/// Chuỗi "người giao → người làm" (Nhóm 2): avatar 30 của người giao, mũi
/// tên 14 màu mờ, rồi người làm. Chỉ vẽ khi API trang trí tên người giao
/// (`Task.assignerName`: `assigned_by_name`, việc cũ thì `created_by_name`)
/// và việc đã có người làm. API cũ không có tên → không vẽ, không đoán.
class TaskInfoCard extends StatelessWidget {
  const TaskInfoCard({
    super.key,
    required this.task,
    required this.likedByMe,
    this.onAddAssignee,
    this.onTime,
    this.showAssigner = false,
    this.sectionName,
    this.onSection,
    this.unitLabel,
    this.unitSpecs,
    this.onUnit,
    this.pointsLabel,
    this.onPoints,
    this.onMore,
    this.workshop = false,
    this.pointsNote,
    this.pointsDanger = false,
    this.customerLabel,
    this.onCustomer,
    this.priority,
    this.onPriority,
  });

  final Task task;
  final bool likedByMe;

  /// Vòng nét đứt +: người giao việc (giao) hoặc thợ chưa có tên (tự nhận).
  final ValueChanged<Rect>? onAddAssignee;
  final VoidCallback? onTime;

  /// Vẽ chuỗi "người giao → người làm" (khả năng `tasks.assigned_by`).
  final bool showAssigner;

  /// Dòng "Nhóm công việc" (null = không vẽ); [onSection] = chuyển nhóm.
  final String? sectionName;
  final VoidCallback? onSection;

  /// Dòng "Cây trong Kho" (null = không vẽ): "Mở cây" / "Gắn cây".
  final String? unitLabel;

  /// Dưới chữ của dòng cây: "Đen · 121 cm".
  final String? unitSpecs;
  final VoidCallback? onUnit;

  /// Dòng "Điểm KPI" (null = không vẽ): "3 điểm".
  final String? pointsLabel;
  final VoidCallback? onPoints;

  /// Dòng cuối "Thông tin thêm" (null = không vẽ).
  final VoidCallback? onMore;

  /// Việc của bảng Đàn cơ / Đàn điện (artifact Dt3vr79U9HmHjf2wyY7GZf duyệt
  /// 15/12/2026): Điểm KPI · Khách · Giao bởi · Thời gian · Cây trong Kho ·
  /// Ưu tiên — không có Nhóm công việc, Người phụ trách.
  final bool workshop;

  /// Câu nguồn điểm cạnh số ("theo loại Upright"); [pointsDanger] = 0 điểm.
  final String? pointsNote;
  final bool pointsDanger;

  /// Dòng "Khách" (chế độ xưởng; null = không vẽ).
  final String? customerLabel;
  final VoidCallback? onCustomer;

  /// Dòng "Ưu tiên" (chế độ xưởng; null = không vẽ).
  final Widget? priority;
  final VoidCallback? onPriority;

  Widget? _pointsRow(BuildContext context) {
    final points = pointsLabel;
    if (points == null) return null;
    final scheme = Theme.of(context).colorScheme;
    final danger = pointsDanger ? scheme.error : null;
    return TaskInfoRow(
      key: const Key('task-info-points'),
      label: 'Điểm KPI',
      icon: LucideIcons.star,
      onTap: onPoints,
      child: pointsNote == null
          ? TaskInfoText(points, link: onPoints != null, color: danger)
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  points,
                  style: OmniType.body.copyWith(
                    fontWeight: FontWeight.w600,
                    color: danger ?? scheme.onSurface,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: TaskInfoText(
                    pointsNote!,
                    link: onPoints != null,
                    color: danger ?? scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
    );
  }

  List<Widget> _workshopRows(BuildContext context) {
    final giver = task.assignerName;
    return [
      ?_pointsRow(context),
      if (customerLabel case final c?)
        TaskInfoRow(
          key: const Key('task-info-customer'),
          label: 'Khách',
          icon: LucideIcons.users,
          onTap: onCustomer,
          child: TaskInfoText(c, link: onCustomer != null),
        ),
      TaskInfoRow(
        key: const Key('task-given-by'),
        label: 'Giao bởi',
        icon: LucideIcons.userCheck,
        child: TaskInfoText(giver ?? 'Chưa rõ'),
      ),
      TaskInfoRow(
        label: 'Thời gian',
        icon: LucideIcons.calendarDays,
        onTap: onTime,
        child: TaskTimeValue(task: task, canEdit: onTime != null),
      ),
      if (unitLabel case final unit?)
        TaskInfoRow(
          key: const Key('task-info-unit'),
          label: '${Vocab.unitCap} trong Kho',
          icon: LucideIcons.piano,
          onTap: onUnit,
          child: _unitValue(context, unit),
        ),
      if (priority case final p?)
        TaskInfoRow(
          key: const Key('task-info-priority'),
          label: 'Ưu tiên',
          icon: LucideIcons.flag,
          onTap: onPriority,
          child: Padding(padding: const EdgeInsets.only(right: 8), child: p),
        ),
      if (onMore != null)
        TaskInfoRow(
          key: const Key('task-info-more'),
          label: 'Thông tin thêm',
          icon: LucideIcons.listPlus,
          onTap: onMore,
          child: const TaskInfoText('', link: true),
        ),
    ];
  }

  Widget _unitValue(BuildContext context, String unit) {
    final value = TaskInfoText(unit, link: onUnit != null);
    final specs = unitSpecs;
    if (specs == null) return value;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        value,
        Padding(
          padding: const EdgeInsets.only(right: 4),
          child: Text(
            specs,
            key: const Key('task-info-unit-specs'),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.right,
            style: OmniType.caption.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final rows = workshop
        ? _workshopRows(context)
        : <Widget>[
            if (sectionName case final name?)
              TaskInfoRow(
                key: const Key('task-info-section'),
                label: 'Nhóm công việc',
                icon: LucideIcons.squareKanban,
                onTap: onSection,
                child: TaskInfoText(name, link: onSection != null),
              ),
            TaskInfoRow(
              label: 'Người phụ trách',
              icon: LucideIcons.users,
              child: _People(
                task: task,
                onAdd: onAddAssignee,
                showAssigner: showAssigner,
              ),
            ),
            TaskInfoRow(
              label: 'Thời gian',
              icon: LucideIcons.calendarDays,
              onTap: onTime,
              child: TaskTimeValue(task: task, canEdit: onTime != null),
            ),
            if (unitLabel case final unit?)
              TaskInfoRow(
                key: const Key('task-info-unit'),
                label: '${Vocab.unitCap} trong Kho',
                icon: LucideIcons.piano,
                onTap: onUnit,
                child: _unitValue(context, unit),
              ),
            ?_pointsRow(context),
            if (onMore != null)
              TaskInfoRow(
                key: const Key('task-info-more'),
                label: 'Thông tin thêm',
                icon: LucideIcons.listPlus,
                onTap: onMore,
                child: const TaskInfoText('', link: true),
              ),
          ];

    // Thẻ nhóm lồng bo 16 (viomni-apple-uiux.html "Chi tiết việc").
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          for (var i = 0; i < rows.length; i++)
            i == 0 ? rows[i] : TaskInfoDivided(child: rows[i]),
        ],
      ),
    );
  }
}

/// Viên ưu tiên: Cao đỏ, Trung bình xanh, Thấp xám (nhãn web `priority.*`).
Widget taskPriorityChip(String priority) {
  final label = priorityLabel(priority);

  return switch (priority) {
    'high' => TaskPillChip.high(label),
    'low' => TaskPillChip.none(label),
    _ => TaskPillChip.upcoming(label),
  };
}

/// Giá trị chữ bên phải một dòng; [link] = có mũi tên › (chạm được).
class TaskInfoText extends StatelessWidget {
  const TaskInfoText(this.text, {super.key, this.link = false, this.color});

  final String text;
  final bool link;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(right: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (text.isNotEmpty)
            Flexible(
              child: Text(
                text,
                maxLines: 2,
                textAlign: TextAlign.right,
                style: OmniType.bodySm.copyWith(
                  color: color ?? (link ? scheme.primary : scheme.onSurface),
                ),
              ),
            ),
          if (link)
            Icon(
              LucideIcons.chevronRight,
              size: OmniIconSize.md,
              color: scheme.onSurfaceVariant,
            ),
        ],
      ),
    );
  }
}

/// Vạch chia 0,5 thụt lề 14 trên một [TaskInfoRow].
class TaskInfoDivided extends StatelessWidget {
  const TaskInfoDivided({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: SizedBox(
          height: 0.5,
          child: ColoredBox(color: OmniColors.trackOf(context)),
        ),
      ),
      child,
    ],
  );
}

/// `.row`: cao ≥48, đệm 0 6 0 12, cách 10; nhãn trái rộng 104.
class TaskInfoRow extends StatelessWidget {
  const TaskInfoRow({
    super.key,
    required this.label,
    required this.child,
    this.icon,
    this.onTap,
  });

  final String label;

  /// Icon đầu dòng (lớp premium, duyệt 25/11): đọc thuộc tính bằng hình
  /// trước chữ — người, hạn, ưu tiên (Todoist / TickTick).
  final IconData? icon;
  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final content = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 6, 0),
        child: Row(
          children: [
            if (icon case final i?) ...[
              Icon(i, size: OmniIconSize.md, color: scheme.onSurfaceVariant),
              const SizedBox(width: 10),
            ],
            // 132: nhãn theo web ("Nhóm công việc", "Người phụ trách", "Thông tin thêm") một
            // dòng ở 390 — 104 làm gãy đôi.
            SizedBox(
              width: 132,
              child: Text(
                label,
                style: OmniType.bodySm.copyWith(
                  color: OmniColors.byBrightness(
                    context,
                    OmniColors.mutedForeground,
                    scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Align(alignment: Alignment.centerRight, child: child),
            ),
          ],
        ),
      ),
    );

    return onTap == null ? content : InkWell(onTap: onTap, child: content);
  }
}

class _People extends StatelessWidget {
  const _People({
    required this.task,
    required this.onAdd,
    required this.showAssigner,
  });

  final Task task;
  final ValueChanged<Rect>? onAdd;
  final bool showAssigner;

  static const _max = 3;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final names = task.assigneeNames;
    final shown = names.take(_max).toList();
    final more = names.length - shown.length;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (names.isEmpty)
          Flexible(
            child: Padding(
              padding: EdgeInsets.only(right: onAdd == null ? 8 : 4),
              child: Text(
                'Chưa giao ai',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: OmniType.bodySm.copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
          )
        else ...[
          if (showAssigner)
            if (task.assignerName case final assigner?) ...[
              Semantics(
                label: 'Người giao: $assigner',
                excludeSemantics: true,
                child: OmniAvatar(
                  key: const Key('assigner-avatar'),
                  name: assigner,
                  imageUrl: task.assignerAvatar,
                  size: 30,
                ),
              ),
              const SizedBox(width: 6),
              Icon(
                LucideIcons.arrowRight,
                size: 14,
                color: OmniTaskTones.of(context).faint,
              ),
              const SizedBox(width: 6),
            ],
          Semantics(
            label: 'Người làm: ${names.join(', ')}',
            excludeSemantics: true,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < shown.length; i++) ...[
                  if (i > 0) const SizedBox(width: 6),
                  OmniAvatar(
                    name: shown[i],
                    imageUrl: task.assigneeAvatarAt(i),
                    size: 30,
                  ),
                ],
                if (more > 0) ...[
                  const SizedBox(width: 6),
                  Text(
                    '+$more',
                    style: OmniType.micro.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
                if (onAdd == null) const SizedBox(width: 6),
              ],
            ),
          ),
        ],
        if (onAdd != null)
          Builder(
            builder: (buttonContext) => Semantics(
              button: true,
              label: 'Thêm người làm',
              excludeSemantics: true,
              child: InkWell(
                onTap: () {
                  final box = buttonContext.findRenderObject() as RenderBox?;
                  if (box == null || !box.hasSize) return;
                  onAdd!(box.localToGlobal(Offset.zero) & box.size);
                },
                customBorder: const CircleBorder(),
                child: SizedBox.square(
                  dimension: 44,
                  child: Center(
                    child: OmniDashedCircle(size: 30, color: scheme.primary),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class TaskTimeValue extends StatelessWidget {
  const TaskTimeValue({super.key, required this.task, required this.canEdit});

  final Task task;
  final bool canEdit;

  @override
  Widget build(BuildContext context) {
    final start = task.startDate;
    final due = task.dueDate;
    final scheme = Theme.of(context).colorScheme;

    if (start == null && due == null) {
      return Padding(
        padding: const EdgeInsets.only(right: 8),
        child: Text(
          canEdit ? 'Đặt thời gian' : 'Chưa đặt thời gian',
          style: OmniType.bodySm.copyWith(
            color: OmniColors.byBrightness(
              context,
              OmniColors.mutedForeground,
              scheme.onSurfaceVariant,
            ).withValues(alpha: 0.85),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 6, 8, 6),
      child: Wrap(
        spacing: 6,
        runSpacing: 4,
        alignment: WrapAlignment.end,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (start != null) TaskPillChip.upcoming(Formatters.dayMonth(start)),
          if (start != null && due != null)
            Container(
              width: 9,
              height: 2,
              decoration: BoxDecoration(
                color: OmniTaskTones.of(context).faint,
                borderRadius: BorderRadius.circular(1),
              ),
            ),
          if (due != null) DueChip(task: task),
        ],
      ),
    );
  }
}

/// Năm sao 22 (vùng chạm 44×44, liền nhau) + "n/5 · m lượt" là nút thích.
///
/// Vùng chạm 44 là sàn (lõi Vùng ngón cái): 5×44 = 220 gần hết ô giá trị
/// (~224) ở 390, nên nút thích xuống dòng dưới sao khi không vừa (Wrap).
class TaskRatingValue extends StatelessWidget {
  const TaskRatingValue({
    super.key,
    required this.rating,
    required this.likes,
    required this.likedByMe,
    required this.onRate,
    required this.onLike,
    this.showLikes = true,
  });

  final int rating;
  final int likes;
  final bool likedByMe;

  /// Chạm sao thứ n (1–5). null = không chấm được.
  final ValueChanged<int>? onRate;
  final VoidCallback? onLike;

  /// false: chỉ năm sao (Thông tin thêm: thích nằm ở dòng Thích riêng).
  final bool showLikes;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tones = OmniTaskTones.of(context);
    final text = '$rating/5 · $likes lượt';
    final secondary = OmniColors.byBrightness(
      context,
      OmniColors.mutedForeground,
      scheme.onSurfaceVariant,
    );

    // Ô giá trị ở 390 chỉ còn ~224: năm sao 150 cộng chữ vừa khít. Màn hẹp
    // hơn (hoặc chữ phóng to) thì CHỮ xuống dòng, sao giữ nguyên cỡ — thu cả
    // cụm là thu luôn vùng chạm.
    return _row(tones, text, secondary, scheme);
  }

  Widget _row(
    OmniTaskTones tones,
    String text,
    Color secondary,
    ColorScheme scheme,
  ) {
    return Wrap(
      alignment: WrapAlignment.end,
      crossAxisAlignment: WrapCrossAlignment.center,
      // Sao và nút thích là con trực tiếp của Wrap: màn hẹp thì xuống dòng,
      // không tràn.
      children: [
        for (var n = 1; n <= 5; n++)
          Semantics(
            label: '$n sao',
            button: onRate != null,
            selected: n <= rating,
            excludeSemantics: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onRate == null ? null : () => onRate!(n),
              child: SizedBox(
                width: 44,
                height: 44,
                child: Center(
                  child: Icon(
                    Icons.star_rounded,
                    key: const ValueKey('rating-star'),
                    size: 22,
                    color: n <= rating ? tones.star : tones.starIdle,
                  ),
                ),
              ),
            ),
          ),
        if (showLikes)
          Semantics(
            button: onLike != null,
            toggled: likedByMe,
            label: 'Thích việc này, $likes lượt',
            excludeSemantics: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onLike,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44, minWidth: 48),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(4, 0, 6, 0),
                  child: Align(
                    alignment: Alignment.centerRight,
                    widthFactor: 1,
                    child: Text(
                      text,
                      textAlign: TextAlign.right,
                      style: OmniType.micro.copyWith(
                        fontWeight: likedByMe
                            ? FontWeight.w600
                            : FontWeight.w400,
                        color: likedByMe ? scheme.primary : secondary,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Kết quả sheet Thời gian: ngày bắt đầu và hạn sau khi sửa (null = trống).
class TaskTimeChoice {
  const TaskTimeChoice({required this.start, required this.due});

  final DateTime? start;
  final DateTime? due;
}

/// Sheet Thời gian: hai ô ngày (bắt đầu / hạn) cùng chip nhanh Hôm nay /
/// Ngày mai / Tuần sau (đặt HẠN, như sheet tạo việc con của bản mẫu).
/// "Lưu" trả về cả hai; đóng sheet trả null.
Future<TaskTimeChoice?> showTaskTimeSheet(
  BuildContext context, {
  required DateTime? start,
  required DateTime? due,
}) => showOmniViecSheet<TaskTimeChoice>(
  context: context,
  builder: (_) => _TimeSheet(start: start, due: due),
);

class _TimeSheet extends StatefulWidget {
  const _TimeSheet({required this.start, required this.due});

  final DateTime? start;
  final DateTime? due;

  @override
  State<_TimeSheet> createState() => _TimeSheetState();
}

class _TimeSheetState extends State<_TimeSheet> {
  late DateTime? _start = widget.start;
  late DateTime? _due = widget.due;

  static DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

  Future<DateTime?> _pick(DateTime? current) {
    final now = DateTime.now();
    final initial = current ?? now;
    // Khoảng chọn luôn chứa ngày đang có: ngày đặt từ web có thể nằm ngoài
    // ±vài năm, và pickOmniDate ném lỗi khi ngày đầu nằm ngoài khoảng.
    var first = DateTime(now.year - 1);
    var last = DateTime(now.year + 3, 12, 31);
    if (initial.isBefore(first)) first = DateTime(initial.year - 1);
    if (initial.isAfter(last)) last = DateTime(initial.year + 1, 12, 31);

    return pickOmniDate(
      context: context,
      initialDate: initial,
      firstDate: first,
      lastDate: last,
    );
  }

  @override
  Widget build(BuildContext context) {
    final today = _day(DateTime.now());
    final quick = [
      ('Hôm nay', today),
      ('Ngày mai', today.add(const Duration(days: 1))),
      ('Tuần sau', today.add(const Duration(days: 7))),
    ];

    return Semantics(
      scopesRoute: true,
      explicitChildNodes: true,
      label: 'Thời gian',
      child: OmniSheetBody(
        header: OmniSheetHeader(
          title: 'Thời gian',
          closeButton: OmniSheetCloseButton(
            onPressed: () => Navigator.of(context).maybePop(),
          ),
        ),
        footer: FilledButton(
          onPressed: () => Navigator.of(
            context,
          ).pop(TaskTimeChoice(start: _start, due: _due)),
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
          child: const Text('Lưu'),
        ),
        children: [
          Row(
            children: [
              Expanded(
                child: _DateField(
                  key: const ValueKey('time-start'),
                  label: 'Ngày bắt đầu',
                  value: _start,
                  onTap: () async {
                    final d = await _pick(_start);
                    if (d != null && mounted) setState(() => _start = d);
                  },
                  onClear: () => setState(() => _start = null),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _DateField(
                  key: const ValueKey('time-due'),
                  label: 'Hạn',
                  value: _due,
                  onTap: () async {
                    final d = await _pick(_due);
                    if (d != null && mounted) setState(() => _due = d);
                  },
                  onClear: () => setState(() => _due = null),
                ),
              ),
            ],
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (var i = 0; i < quick.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: OmniChoicePill(
                      label: quick[i].$1,
                      selected: _due != null && _day(_due!) == quick[i].$2,
                      onTap: () => setState(() => _due = quick[i].$2),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Ô ngày: nền mờ của ô nhập (theme), bo 14, không viền; có giá trị thì chữ
/// màu chính, hiện đủ "08/11/2026".
class _DateField extends StatelessWidget {
  const _DateField({
    super.key,
    required this.label,
    required this.value,
    required this.onTap,
    required this.onClear,
  });

  final String label;
  final DateTime? value;
  final VoidCallback onTap;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final v = value;

    return Material(
      color: scheme.onSurface.withValues(alpha: dark ? .08 : .05),
      borderRadius: BorderRadius.circular(10),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52),
          child: Row(
            children: [
              const SizedBox(width: 14),
              // Hai tầng: nhãn nhỏ + ngày đủ năm riêng một dòng. Gộp
              // "Hạn 08/11/2026" vào nửa bề ngang sheet bị cắt "Hạn 08/11/20…".
              Expanded(
                child: v == null
                    ? Text(
                        label,
                        style: OmniType.bodySm.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            label,
                            style: OmniType.micro.copyWith(
                              fontWeight: FontWeight.w400,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                          Text(
                            '${Formatters.dayMonth(v)}/${v.year}',
                            style: OmniType.bodySm.copyWith(
                              fontWeight: FontWeight.w600,
                              color: scheme.primary,
                              fontFeatures: OmniType.tabular,
                            ),
                          ),
                        ],
                      ),
              ),
              if (v != null)
                IconButton(
                  tooltip: label == 'Hạn' ? 'Xoá hạn' : 'Xoá ngày bắt đầu',
                  onPressed: onClear,
                  style: IconButton.styleFrom(
                    minimumSize: const Size(44, 44),
                    padding: EdgeInsets.zero,
                  ),
                  icon: Icon(
                    LucideIcons.x,
                    size: OmniIconSize.sm,
                    color: scheme.onSurfaceVariant,
                  ),
                )
              else
                const SizedBox(width: 12),
            ],
          ),
        ),
      ),
    );
  }
}
