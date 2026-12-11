part of 'order_units_page.dart';

/// Dòng trạng thái đầu thân (artifact): bước đơn · chip thu · hẹn / ngày giao;
/// đơn huỷ có giữ cọc ghi số tiền giữ lại.
class _StatusLine extends StatelessWidget {
  const _StatusLine({required this.data});
  final OrderUnits data;

  @override
  Widget build(BuildContext context) {
    final d = data;
    final scheme = Theme.of(context).colorScheme;
    final String? note = d.cancelled
        ? (d.kept > 0 ? 'giữ cọc ${OrderUi.vnd(d.kept)}' : null)
        : d.status.shipped
        ? (d.deliveredOn == null ? null : 'giao ${OrderUi.dmy(d.deliveredOn!)}')
        : (d.deliverOn == null ? null : 'hẹn ${OrderUi.dmy(d.deliverOn!)}');
    return Wrap(
      key: const ValueKey('order-status-line'),
      spacing: 6,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        OrderUi.stageLabel(d.stage, key: const ValueKey('order-stage')),
        if (!d.cancelled && d.value > 0)
          OrderUi.payLabel(d.payStatus, key: const ValueKey('order-pay')),
        if (note != null)
          Text(
            note,
            style: OmniType.caption.copyWith(
              color: scheme.onSurfaceVariant,
              fontFeatures: OmniType.tabular,
            ),
          ),
        // Câu 38: dòng chưa có cây chặn bước Đã giao (nút đáy ẩn).
        if (d.status.open && d.pending.isNotEmpty)
          Text(
            'còn ${d.pending.length} dòng chờ hàng',
            key: const ValueKey('order-pending-note'),
            style: OmniType.caption.copyWith(
              color: scheme.onSurfaceVariant,
              fontFeatures: OmniType.tabular,
            ),
          ),
      ],
    );
  }
}

class _Sum extends StatelessWidget {
  const _Sum(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: OmniType.overline.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
      fontFeatures: OmniType.tabular,
    ),
  );
}

/// Khối đầu (spec phong cách iOS §3.4 Chi tiết đơn): Còn phải thu là số chính,
/// "x/y cây sẵn sàng" cùng hàng nhãn, vạch gộp (đã giao, sẵn sàng, có vấn đề,
/// ở xưởng, chưa vào — theo số cây), Tổng đơn · Đã thu ngay dưới. Chạm khối
/// mở Ghi thu (tiền chạm để sửa).
class _ProgressBlock extends StatelessWidget {
  const _ProgressBlock({required this.data, this.onPay});
  final OrderUnits data;

  /// null = không ghi thu được (thiếu quyền, đơn huỷ, đã thu đủ).
  final VoidCallback? onPay;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final parts = <(int, Color)>[
      (data.count(OrderUnitBucket.delivered), scheme.onSurfaceVariant),
      (data.count(OrderUnitBucket.ready), OmniColors.successMarkOf(context)),
      (data.count(OrderUnitBucket.issue), OmniColors.dangerTextOf(context)),
      // "Ở xưởng" = tông thông tin, không phải màu nhấn (vạch không bấm được).
      (
        data.count(OrderUnitBucket.inShop),
        OmniTone.info
            .resolve(
              scheme,
              dark: Theme.of(context).brightness == Brightness.dark,
            )
            .$1,
      ),
      (data.count(OrderUnitBucket.notInShop), scheme.outlineVariant),
    ];
    final barLabel = [
      for (final b in OrderUnitBucket.values)
        if (data.count(b) > 0) '${data.count(b)} ${b.label}',
    ].join(', ');
    final progress = data.total == 0
        ? 'Chưa có ${Vocab.unit} nào'
        : data.status.shipped
        ? '${data.total} ${Vocab.unit} đã giao'
        : '${data.done}/${data.total} ${Vocab.unit} sẵn sàng';
    final hasMoney = data.value > 0;
    final due = data.remaining > 0 && !data.cancelled;
    final label = !hasMoney
        ? 'Tiến độ'
        : due
        ? 'Còn phải thu'
        : data.cancelled
        ? 'Tổng đơn'
        : 'Đã thu đủ';
    final amount = !hasMoney
        ? progress
        : OrderUi.vnd(due ? data.remaining : data.value);

    return OmniTotalCard(
      key: ValueKey(onPay == null ? 'order-progress' : 'order-due'),
      label: label,
      trailingLabel: hasMoney ? progress : null,
      amount: amount,
      onTap: onPay,
      semanticsLabel: onPay == null ? null : '$label $amount, ghi thu',
      stats: [
        if (hasMoney) ...[
          OmniTotalStat(value: OrderUi.vnd(data.value), label: 'Tổng đơn'),
          OmniTotalStat(value: OrderUi.vnd(data.paid), label: 'Đã thu'),
        ],
      ],
      child: data.total == 0
          ? null
          : Semantics(
              label: barLabel,
              excludeSemantics: true,
              child: _bar(parts),
            ),
    );
  }

  /// Vạch 6 chia đoạn, mỗi đoạn bo 2, khe 3 (bản đề xuất).
  Widget _bar(List<(int, Color)> parts) => SizedBox(
    height: 6,
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, (n, c)) in [
          for (final p in parts)
            if (p.$1 > 0) p,
        ].indexed) ...[
          if (i > 0) const SizedBox(width: 3),
          Expanded(
            flex: n,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: c,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
        ],
      ],
    ),
  );
}

class _UnitRow extends StatelessWidget {
  const _UnitRow({required this.unit, this.onTap, this.onRemove});
  final OrderUnit unit;
  final VoidCallback? onTap;

  /// Gỡ khỏi đơn: vuốt dòng sang trái → ô "Gỡ", cùng việc trong thao tác
  /// trợ năng; lối hiện thứ hai ở sheet Chi tiết cây. null = không gỡ được.
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final u = unit;
    final w = u.work;
    final String? line2 = switch (u.bucket) {
      // Cờ Đàn điện đã xác nhận (DD-23): "Lỗi: ghi chú" / "Không thấy".
      OrderUnitBucket.issue when u.issue == null && u.epFault != null =>
        u.epFault!.text,
      OrderUnitBucket.issue => [
        u.issue?.note,
        ?u.issue?.byName,
      ].whereType<String>().join(' — '),
      OrderUnitBucket.inShop => [
        ?w?.sectionName,
        if (w != null && w.assigneeNames.isNotEmpty) w.assigneeNames.join(', '),
        if (w?.dueDate case final due?) 'hạn ${Formatters.dayMonth(due)}',
      ].join(' · '),
      OrderUnitBucket.ready => u.location,
      OrderUnitBucket.notInShop => [
        ?UnitCondition.parse(u.condition)?.label,
        ?u.lotCode,
      ].join(' · '),
      // Ngày giao lên nhãn xám bên phải.
      OrderUnitBucket.delivered => null,
    };
    final Widget? status = u.bucket == OrderUnitBucket.delivered
        ? (u.deliveredAt == null
              ? null
              : OmniStatusLabel(label: Formatters.dayMonth(u.deliveredAt!)))
        : w != null && w.total > 0
        ? _ProgressLabel(done: w.done, total: w.total)
        // Nguyên kiện (Tạo đơn 9): nhãn trên dòng; bật / tắt ở Chi tiết cây.
        : u.intact
        ? const OmniStatusLabel(
            key: ValueKey('order-unit-intact'),
            label: 'Nguyên kiện',
          )
        : null;
    final sub = [?u.serial, if (line2 != null && line2.isNotEmpty) line2];

    final danger = OmniColors.dangerTextOf(context);
    final row = OmniMoneyRow(
      key: ValueKey('order-unit-${u.id}'),
      title: u.label.isEmpty ? '—' : u.label,
      amount: u.price == null ? null : OrderUi.vnd(u.price),
      subtitle: sub.isEmpty ? null : Text(sub.join(' · ')),
      status: status,
      // Cây có vấn đề: dấu ! đỏ đầu dòng, lời báo ở dòng phụ.
      leading: u.bucket == OrderUnitBucket.issue
          ? Icon(LucideIcons.circleAlert, size: 20, color: danger)
          : null,
      onTap: onTap,
    );
    final remove = onRemove;
    if (remove == null) return row;
    return Semantics(
      customSemanticsActions: {
        const CustomSemanticsAction(label: 'Gỡ khỏi đơn'): remove,
      },
      child: OmniSwipeActions(
        key: ValueKey('order-unit-swipe-${u.id}'),
        actions: [
          OmniSwipeAction(
            label: 'Gỡ',
            icon: LucideIcons.x,
            // Nền đặc đỏ cả Sáng / Tối: chữ trắng trên đó đủ tương phản.
            color: OmniColors.dangerSurface,
            onTap: remove,
          ),
        ],
        child: row,
      ),
    );
  }
}

/// Một dòng chờ: tên, loại (+ số lượng), thành tiền khi có quyền giá; vuốt
/// trái → "Gỡ" (cùng việc trong thao tác trợ năng), như [_UnitRow].
class _PendingRow extends StatelessWidget {
  const _PendingRow({required this.line, this.onRemove});
  final OrderPendingLine line;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final l = line;
    final row = OmniMoneyRow(
      key: ValueKey('order-pending-${l.lineId}'),
      title: l.name.isEmpty ? '—' : l.name,
      amount: l.amount == null ? null : OrderUi.vnd(l.amount),
      subtitle: Text(
        [
          l.kind.label,
          if (l.kind == OrderPendingKind.lotItem) '×${l.qty}',
        ].join(' · '),
      ),
    );
    final remove = onRemove;
    if (remove == null) return row;
    return Semantics(
      customSemanticsActions: {
        const CustomSemanticsAction(label: 'Gỡ khỏi đơn'): remove,
      },
      child: OmniSwipeActions(
        key: ValueKey('order-pending-swipe-${l.lineId}'),
        actions: [
          OmniSwipeAction(
            label: 'Gỡ',
            icon: LucideIcons.x,
            color: OmniColors.dangerSurface,
            onTap: remove,
          ),
        ],
        child: row,
      ),
    );
  }
}

/// Một "Dòng khác" (Tạo đơn 9): tên, "SL × đơn giá", thành tiền khi có quyền
/// giá; vuốt trái → "Gỡ" (cùng việc trong thao tác trợ năng), như [_UnitRow].
class _ExtraRow extends StatelessWidget {
  const _ExtraRow({required this.line, this.onRemove});
  final OrderLine line;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final l = line;
    final price = l.unitPrice;
    final row = OmniMoneyRow(
      key: ValueKey('order-extra-${l.id}'),
      title: l.name.isEmpty ? '—' : l.name,
      amount: l.amount == null ? null : OrderUi.vnd(l.amount),
      subtitle: Text(
        price == null
            ? '${l.wholeQty} × —'
            : '${l.wholeQty} × ${OrderUi.vnd(price)}',
      ),
    );
    final remove = onRemove;
    if (remove == null) return row;
    return Semantics(
      customSemanticsActions: {
        const CustomSemanticsAction(label: 'Gỡ khỏi đơn'): remove,
      },
      child: OmniSwipeActions(
        key: ValueKey('order-extra-swipe-${l.id}'),
        actions: [
          OmniSwipeAction(
            label: 'Gỡ',
            icon: LucideIcons.x,
            color: OmniColors.dangerSurface,
            onTap: remove,
          ),
        ],
        child: row,
      ),
    );
  }
}

/// Ô `x/y` công đoạn thành nhãn bốn mức, cùng ngưỡng với thẻ bảng việc: dưới
/// 60% đỏ, tới 90% vàng, gần xong xanh, xong xanh + ✓ (không chỉ khác màu).
class _ProgressLabel extends StatelessWidget {
  const _ProgressLabel({required this.done, required this.total});
  final int done;
  final int total;

  @override
  Widget build(BuildContext context) {
    final level = progressLevelOf(done, total);
    return OmniStatusLabel(
      label: '$done/$total',
      icon: level == ProgressLevel.done ? LucideIcons.check : null,
      tone: switch (level) {
        ProgressLevel.low => OmniTone.danger,
        ProgressLevel.mid => OmniTone.warning,
        ProgressLevel.near || ProgressLevel.done => OmniTone.info,
        null => OmniTone.neutral,
      },
    );
  }
}
