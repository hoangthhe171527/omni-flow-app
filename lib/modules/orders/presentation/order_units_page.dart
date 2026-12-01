import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/nav/shell_bar_inset.dart';
import '../../../core/utils/formatters.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../../security/session/session_controller.dart';
import '../../tasks/domain/progress_level.dart';
import '../../tasks/routes.dart';
import '../../inventory/inventory.dart';
import '../application/orders_providers.dart';
import '../domain/order_units.dart';
import '../routes.dart';
import 'widgets/record_payment_sheet.dart';

/// Chi tiết đơn theo cây (TNP_DON_HANG_THEO_CAY §6, bản mẫu 7LZPEX "App · Đơn
/// hàng"): dòng "N/M cây xong" + vạch màu, cây gom theo trạng thái (nhóm lồng),
/// mỗi cây hai dòng. Chạm cây có việc xưởng → màn việc (công đoạn, bình luận,
/// báo vấn đề).
class OrderUnitsPage extends ConsumerWidget {
  const OrderUnitsPage({super.key, required this.orderId});
  final String orderId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final res = ref.watch(orderUnitsProvider(orderId));
    final data = res.valueOrNull;
    final bottom = ShellBarInset.coveredBottom(context);

    final title = data == null
        ? 'Đơn hàng'
        : data.customerName.isEmpty
        ? data.code
        : data.customerName;

    final List<Widget> body = switch (res) {
      AsyncValue(:final error?) when data == null => [
        OmniErrorView(
          error: InvUi.error(error),
          onRetry: () => ref.invalidate(orderUnitsProvider(orderId)),
        ),
      ],
      _ when data == null => [const InvSkeleton(count: 4, height: 64)],
      _ => _content(context, ref, data),
    };

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: OmniAppBar(
        title: title,
        // Tên khách + mã đơn dưới (spec phong cách iOS §3.4 Chi tiết đơn).
        // + trạng thái đơn (Đã chốt / Đã giao / Hoàn tất…, API #184).
        subtitle: data == null
            ? null
            : [
                if (data.customerName.isNotEmpty) data.code,
                data.status.label,
              ].join(' · '),
        showAccount: false,
        fallbackBack: () =>
            GoRouter.maybeOf(context)?.go(OrdersRoutes.listPath),
      ),
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(orderUnitsProvider(orderId).future),
        child: ListView(
          padding: EdgeInsets.fromLTRB(16, 8, 16, bottom + 24),
          children: [
            for (var i = 0; i < body.length; i++) ...[
              if (i > 0) const SizedBox(height: OmniGroupSection.gap),
              body[i],
            ],
          ],
        ),
      ),
    );
  }

  List<Widget> _content(BuildContext context, WidgetRef ref, OrderUnits d) {
    final router = GoRouter.maybeOf(context);
    // Ghi thu: quyền ghi đơn (`orders.write`, như web); đơn đã huỷ thì không.
    final canPay =
        ref.watch(accessProvider).can('orders.write') && !d.cancelled;
    // Gỡ một cây khỏi đơn (docs/kho-moi/03): ghi đơn + giữ hàng, đơn còn mở
    // (chưa giao, chưa huỷ — `OrderLifecycle::isOpen`); server chặn tiếp (thu
    // vượt…) bằng câu của nó.
    final canRemove =
        canPay && d.status.open && ref.watch(inventoryPermsProvider).reserve;
    Future<void> remove(OrderUnit u) async {
      final done = await confirmRemoveFromOrder(
        context,
        ref,
        orderId: orderId,
        unitId: u.id,
        label: [u.label, ?u.serial].join(' '),
      );
      if (done) bumpOrders(ref);
    }

    Future<void> pay() async {
      final ok = await openRecordPaymentSheet(
        context,
        orderId: orderId,
        orderCode: d.code,
        remaining: d.remaining,
      );
      if (ok && context.mounted) InvUi.toast(context, 'Đã ghi thu.');
    }

    return [
      _ProgressBlock(data: d, onPay: canPay && d.remaining > 0 ? pay : null),
      for (final (bucket, units) in d.groups)
        OmniGroupSection(
          key: ValueKey('order-group-${bucket.name}'),
          title: bucket.label,
          dividerIndent: 16,
          children: [
            for (final u in units)
              _UnitRow(
                unit: u,
                onTap: router != null && u.taskId != null
                    ? () => router.pushNamed(
                        TaskRoutes.detail,
                        pathParameters: {'id': u.taskId!},
                      )
                    : null,
                onRemove: canRemove && u.bucket != OrderUnitBucket.delivered
                    ? () => remove(u)
                    : null,
              ),
          ],
        ),
      // Sổ thu (bản mẫu NWUQNP "Chi tiết đơn · đã thu"): mỗi đợt một dòng.
      if (d.payments.isNotEmpty || canPay)
        OmniGroupSection(
          key: const ValueKey('order-payments'),
          title: 'Đã thu',
          children: [
            for (final p in d.payments)
              OmniGroupRow(
                title: Formatters.vnd(p.amount),
                subtitle: [
                  if (p.paidAt case final at?) Formatters.date(at),
                  p.method.label,
                  ?p.note,
                ].join(' · '),
              ),
            if (canPay && d.remaining > 0)
              OmniGroupRow.add(
                key: const ValueKey('order-pay-add'),
                title: 'Ghi thu',
                onTap: pay,
              ),
          ],
        ),
    ];
  }
}

/// Khối đầu (spec phong cách iOS §3.4 Chi tiết đơn): Còn phải thu là số chính,
/// "N/M cây xong" cùng hàng nhãn, vạch gộp (đã giao, sẵn sàng, có vấn đề, ở
/// xưởng, chưa vào — theo số cây), Tổng đơn · Đã thu ngay dưới. Chạm khối mở
/// Ghi thu (tiền chạm để sửa).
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
        ? 'Chưa có cây nào'
        : '${data.done}/${data.total} cây xong';
    final hasMoney = data.value > 0;
    final due = data.remaining > 0;
    final label = !hasMoney
        ? 'Tiến độ'
        : due
        ? 'Còn phải thu'
        : 'Đã thu đủ';
    final amount = !hasMoney
        ? progress
        : Formatters.vnd(due ? data.remaining : data.value);

    return OmniTotalCard(
      key: ValueKey(onPay == null ? 'order-progress' : 'order-due'),
      label: label,
      trailingLabel: hasMoney ? progress : null,
      amount: amount,
      onTap: onPay,
      semanticsLabel: onPay == null ? null : '$label $amount, ghi thu',
      stats: [
        if (hasMoney) ...[
          OmniTotalStat(value: Formatters.vnd(data.value), label: 'Tổng đơn'),
          OmniTotalStat(value: Formatters.vnd(data.paid), label: 'Đã thu'),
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
        : null;
    final sub = [?u.serial, if (line2 != null && line2.isNotEmpty) line2];

    final danger = OmniColors.dangerTextOf(context);
    final row = OmniMoneyRow(
      key: ValueKey('order-unit-${u.id}'),
      title: u.label.isEmpty ? '—' : u.label,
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
