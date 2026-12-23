part of 'order_units_page.dart';

/// Dòng trạng thái đầu thân (artifact): bước đơn · chip thu · hẹn / ngày giao.
class _StatusLine extends StatelessWidget {
  const _StatusLine({required this.data});
  final OrderUnits data;

  @override
  Widget build(BuildContext context) {
    final d = data;
    final scheme = Theme.of(context).colorScheme;
    final String? note = d.dead
        ? null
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
        if (!d.dead && d.grandTotal > 0)
          OrderUi.payLabel(d.payStatus, key: const ValueKey('order-pay')),
        if (note != null)
          Text(
            note,
            style: OmniType.caption.copyWith(
              color: scheme.onSurfaceVariant,
              fontFeatures: OmniType.tabular,
            ),
          ),
        if (!d.dead && d.batches.isNotEmpty)
          Text(
            'đã giao ${d.batches.where((b) => b.delivered).length}/'
            '${d.batches.length} đợt',
            key: const ValueKey('order-batch-progress'),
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
  const _ProgressBlock({required this.data, this.onPay, this.onRefund});
  final OrderUnits data;

  /// Đơn huỷ còn nợ khách: chạm khối để hoàn.
  final VoidCallback? onRefund;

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
    // Đơn huỷ đã thu tiền: hoàn, giữ và phần còn nợ khách thay cho còn phải thu.
    if (data.settlement case final s?) {
      final owed = s.owed > 0;
      final label = owed ? 'Phải trả lại khách' : 'Đã thu trước khi huỷ';
      final amount = OrderUi.vnd(owed ? s.owed : s.paid);
      return OmniTotalCard(
        key: const ValueKey('order-settled'),
        label: label,
        amount: amount,
        onTap: onRefund,
        semanticsLabel: onRefund == null ? null : '$label $amount, hoàn tiền',
        stats: [
          if (owed)
            OmniTotalStat(value: OrderUi.vnd(s.paid), label: 'Khách đã trả'),
          OmniTotalStat(value: OrderUi.vnd(s.refunded), label: 'Đã hoàn'),
          OmniTotalStat(value: OrderUi.vnd(s.kept), label: 'Giữ lại'),
        ],
      );
    }
    if (data.mergedSnapshot case final s?) {
      return OmniTotalCard(
        key: const ValueKey('order-merged-total'),
        label: 'Giá trị lúc gộp',
        amount: OrderUi.vnd(s.total),
        stats: [
          if (s.paid > 0)
            OmniTotalStat(value: OrderUi.vnd(s.paid), label: 'Đã thu lúc gộp'),
        ],
      );
    }
    final hasMoney = data.grandTotal > 0;
    final due = data.remaining > 0 && !data.dead;
    final label = !hasMoney
        ? 'Tiến độ'
        : due
        ? 'Còn phải thu'
        : data.dead
        ? 'Tổng đơn'
        : 'Đã thu đủ';
    final amount = !hasMoney
        ? progress
        : OrderUi.vnd(due ? data.remaining : data.grandTotal);

    return OmniTotalCard(
      key: ValueKey(onPay == null ? 'order-progress' : 'order-due'),
      label: label,
      // Đơn đã huỷ / đã gộp: cây không còn ở đơn, tổng đã là số chính.
      trailingLabel: hasMoney && !data.dead ? progress : null,
      amount: amount,
      onTap: onPay,
      semanticsLabel: onPay == null ? null : '$label $amount, ghi thu',
      stats: [
        if (hasMoney && !data.dead)
          OmniTotalStat(value: OrderUi.vnd(data.grandTotal), label: 'Tổng đơn'),
        if (hasMoney && (!data.dead || data.paid > 0))
          OmniTotalStat(value: OrderUi.vnd(data.paid), label: 'Đã thu'),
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

/// Một đợt của lịch thu: tên, số tiền, hạn, phần đã thu khi mới thu một phần.
class _PlanRow extends StatelessWidget {
  const _PlanRow({required this.item, this.onPay});
  final PlanItem item;
  final VoidCallback? onPay;

  @override
  Widget build(BuildContext context) {
    final p = item;
    return OmniMoneyRow(
      key: ValueKey('order-plan-${p.id}'),
      title: p.name,
      amount: OrderUi.vnd(p.amount),
      subtitle: Text(
        [
          if (p.dueOn case final d?) 'Hạn ${OrderUi.dmy(d)}',
          if (p.paid > 0 && p.due > 0) 'Còn ${OrderUi.vnd(p.due)}',
        ].join('\n'),
      ),
      subtitleMaxLines: 3,
      status: OmniStatusLabel(
        label: p.state.label,
        tone: switch (p.state) {
          PlanState.paid => OmniTone.success,
          PlanState.overdue => OmniTone.danger,
          PlanState.dueToday => OmniTone.warning,
          PlanState.upcoming => OmniTone.neutral,
        },
      ),
      onTap: p.due > 0 ? onPay : null,
    );
  }
}

/// Yêu cầu gộp đang chờ có đơn này; chạm để xử lý hoặc rút. Không có thì ẩn.
class _PendingMerges extends StatelessWidget {
  const _PendingMerges({required this.requests});
  final List<MergeRequest> requests;

  @override
  Widget build(BuildContext context) => OmniGroupSection(
    key: const ValueKey('order-merge-requests'),
    children: [
      for (final r in requests)
        OmniGroupRow(
          key: ValueKey('order-merge-request-${r.id}'),
          icon: LucideIcons.combine,
          title: 'Yêu cầu gộp ${r.orderCodes.join(', ')}',
          subtitle: r.canWithdraw ? 'Chờ quản trị xử lý' : r.requestedByName,
          onTap: () => openMergeRequestSheet(context, r.id, replace: true),
        ),
    ],
  );
}

class _UnitRow extends StatelessWidget {
  const _UnitRow({
    required this.unit,
    this.specs,
    this.onTap,
    this.onRemove,
    this.inBatch = false,
  });
  final OrderUnit unit;

  /// "Đen · 121 cm" theo khai báo của loại hàng.
  final String? specs;

  /// Nằm trong nhóm đợt giao: trạng thái cây ghi ở dòng phụ (đơn giao một lần
  /// thì trạng thái là tên nhóm), ngày giao đã có ở đầu đợt.
  final bool inBatch;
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
        ? (inBatch || u.deliveredAt == null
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
    final sub = [
      ?u.serial,
      ?specs,
      if (inBatch && u.bucket != OrderUnitBucket.delivered) u.bucket.label,
      if (line2 != null && line2.isNotEmpty) line2,
    ];

    final danger = OmniColors.dangerTextOf(context);
    final row = OmniMoneyRow(
      key: ValueKey('order-unit-${u.id}'),
      title: u.label.isEmpty ? '—' : u.label,
      amount: u.price == null ? null : OrderUi.vnd(u.price),
      subtitle: sub.isEmpty ? null : Text(sub.join(' · ')),
      subtitleMaxLines: inBatch || specs != null ? 2 : 1,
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

/// Hàng mới (phụ kiện, đàn điện theo số lượng) trong một đợt giao: "SL × đơn
/// giá", số khách đã trả.
class _GoodsRow extends StatelessWidget {
  const _GoodsRow({required this.line});
  final OrderLine line;

  @override
  Widget build(BuildContext context) {
    final l = line;
    final sub = [
      ?l.serial,
      ?l.specText,
      if (l.quantity != 1 && l.unitPrice != null)
        '${OrderUi.qty(l.quantity)} × ${OrderUi.vnd(l.unitPrice)}'
      else if (l.quantity != 1)
        'SL ${OrderUi.qty(l.quantity)}',
      if (l.returnedQty > 0) 'khách trả ${OrderUi.qty(l.returnedQty)}',
    ].join(' · ');
    return OmniMoneyRow(
      key: ValueKey('order-goods-${l.id}'),
      title: l.name.isEmpty ? '—' : l.name,
      amount: l.amount == null ? null : OrderUi.vnd(l.amount),
      subtitle: sub.isEmpty ? null : Text(sub),
      subtitleMaxLines: 2,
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

/// "Giá vốn đổi": lợi nhuận đơn sau mỗi lần giá vốn lô tính lại, số cũ gạch
/// ngang.
class _CostChanges extends StatelessWidget {
  const _CostChanges(this.changes);

  final List<OrderCostChange> changes;

  @override
  Widget build(BuildContext context) => OmniGroupSection(
    key: const ValueKey('order-cost-changes'),
    title: 'Giá vốn đổi',
    dividerIndent: 14,
    children: [
      for (final c in changes)
        OmniMoneyRow(
          title: c.lotCode,
          amount: OrderUi.vnd(c.profitAfter),
          subtitle: Text(
            'Tính lại ${c.at == null ? '—' : Formatters.date(c.at)}',
          ),
          status: Text(
            OrderUi.vnd(c.profitBefore),
            style: OmniType.caption.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              decoration: TextDecoration.lineThrough,
              fontFeatures: OmniType.tabular,
            ),
          ),
        ),
    ],
  );
}
