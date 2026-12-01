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
import '../domain/order_list.dart';
import '../domain/order_units.dart';
import '../routes.dart';
import 'widgets/cancel_order_sheet.dart';
import 'widgets/order_ui.dart';
import 'widgets/record_payment_sheet.dart';

/// Chi tiết đơn theo cây (TNP_DON_HANG_THEO_CAY §6; artifact Bán hàng Đợt 2 ›
/// App › Chi tiết đơn): dòng trạng thái (bước đơn một trục + chip thu + hẹn
/// giao), khối Còn phải thu + vạch cây, cây gom theo trạng thái, sổ thu, nhóm
/// Đơn (Hẹn giao, Sale), "Huỷ đơn" đỏ cuối màn; nút đáy theo bước: Chốt đơn
/// (Mới) → Đã giao (Đã chốt, xác nhận xuất kho). Mở lại đơn đã giao ở ⋯.
class OrderUnitsPage extends ConsumerWidget {
  const OrderUnitsPage({super.key, required this.orderId});
  final String orderId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final res = ref.watch(orderUnitsProvider(orderId));
    final data = res.valueOrNull;
    // Đổi bước / huỷ / hẹn giao: quyền ghi đơn (như web `PERMS.ordersWrite`).
    final canWrite = ref.watch(accessProvider).can('orders.write');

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
      _ => _content(context, ref, data, canWrite: canWrite),
    };

    final actions = data == null || !canWrite
        ? null
        : _OrderActions(context, ref, orderId, data);
    final dock = actions?.dock();

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: OmniAppBar(
        title: title,
        // Tên khách + mã đơn dưới (spec phong cách iOS §3.4 Chi tiết đơn);
        // bước đơn nằm ở dòng trạng thái đầu thân (artifact).
        subtitle: data != null && data.customerName.isNotEmpty
            ? data.code
            : null,
        showAccount: false,
        fallbackBack: () =>
            GoRouter.maybeOf(context)?.go(OrdersRoutes.listPath),
        actions: [
          if (actions != null && actions.hasMore)
            Builder(
              builder: (btn) => IconButton(
                key: const ValueKey('order-more'),
                tooltip: 'Thêm',
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(
                  width: 44,
                  height: 44,
                ),
                onPressed: () => actions.openMore(btn),
                icon: Icon(
                  LucideIcons.ellipsis,
                  size: OmniIconSize.md,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
            ),
        ],
      ),
      body: OmniDockLayer(
        dock: dock,
        body: RefreshIndicator(
          onRefresh: () => ref.refresh(orderUnitsProvider(orderId).future),
          child: ListView(
            padding: EdgeInsets.fromLTRB(
              16,
              8,
              16,
              dock == null
                  ? ShellBarInset.coveredBottom(context) + 24
                  : OmniDockLayer.listBottom(context),
            ),
            children: [
              for (var i = 0; i < body.length; i++) ...[
                if (i > 0) const SizedBox(height: OmniGroupSection.gap),
                body[i],
              ],
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _content(
    BuildContext context,
    WidgetRef ref,
    OrderUnits d, {
    required bool canWrite,
  }) {
    final router = GoRouter.maybeOf(context);
    // Ghi thu: quyền ghi đơn (`orders.write`, như web); đơn đã huỷ thì không.
    final canPay = canWrite && !d.cancelled;
    // Gỡ một cây khỏi đơn (docs/kho-moi/03): ghi đơn + giữ hàng, đơn còn mở
    // (chưa giao, chưa huỷ — `OrderLifecycle::isOpen`); server chặn tiếp (thu
    // vượt…) bằng câu của nó.
    final canRemove =
        canPay && d.status.open && ref.watch(inventoryPermsProvider).reserve;
    final actions = canWrite ? _OrderActions(context, ref, orderId, d) : null;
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
      _StatusLine(data: d),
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
          trailingTitle: d.paid > 0 ? _Sum(OrderUi.vnd(d.paid)) : null,
          children: [
            for (final p in d.payments)
              OmniGroupRow(
                title: OrderUi.vnd(p.amount),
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
      // Nhóm Đơn (artifact): hẹn giao chạm để đổi khi đơn còn chưa giao; sale.
      OmniGroupSection(
        key: const ValueKey('order-info'),
        title: 'Đơn',
        children: [
          if (d.status.shipped && d.deliveredOn != null)
            OmniGroupRow(
              key: const ValueKey('order-delivered-on'),
              title: 'Ngày giao',
              value: OrderUi.dmy(d.deliveredOn!),
            )
          else if (!d.cancelled)
            OmniGroupRow(
              key: const ValueKey('order-deliver-on'),
              title: 'Hẹn giao',
              value: d.deliverOn == null
                  ? (actions == null ? '—' : 'Chọn')
                  : OrderUi.dmy(d.deliverOn!),
              onTap: actions == null || d.status.shipped
                  ? null
                  : actions.pickDeliverOn,
            ),
          OmniGroupRow(
            key: const ValueKey('order-owner'),
            title: 'Sale',
            value: d.ownerName ?? '—',
          ),
          // Tổng đơn chỉ đọc trên app (khối đầu "Tổng đơn"): Tổng = Σ dòng
          // (API #179), sửa giá theo dòng làm trên web.
        ],
      ),
      // Huỷ đơn: cuối màn, đỏ, mở hộp / sheet (artifact).
      if (actions != null && d.status.open)
        OmniGroupSection(
          children: [
            OmniGroupRow(
              key: const ValueKey('order-cancel'),
              title: 'Huỷ đơn',
              destructive: true,
              onTap: actions.cancel,
            ),
          ],
        ),
    ];
  }
}

/// Các thao tác đổi bước của một đơn — dùng chung cho nút đáy, menu ⋯ và
/// dòng "Huỷ đơn". Mọi lỗi (sai thứ tự, cây chưa giữ / chưa về → 422) hiện
/// câu của server.
class _OrderActions {
  _OrderActions(this.context, this.ref, this.orderId, this.d);

  final BuildContext context;
  final WidgetRef ref;
  final String orderId;
  final OrderUnits d;

  bool get hasMore => d.status.open || d.status.shipped;

  Future<bool> _run(Future<void> Function() write, String done) async {
    try {
      await write();
      if (context.mounted) InvUi.toast(context, done);
      return true;
    } catch (e) {
      if (context.mounted) InvUi.toast(context, InvUi.error(e));
      return false;
    }
  }

  Future<void> confirm() => _run(
    () => updateOrder(ref, orderId, status: OrderStatus.processing),
    'Đã chốt đơn.',
  );

  Future<void> deliver() async {
    final ok = await showOmniConfirm(
      context: context,
      title: 'Giao đơn ${d.code}?',
      message: [
        'Xuất kho ${d.total} cây và hàng mới của đơn.',
        'Đơn thành Đã giao; thu đủ thì tự Hoàn tất'
            '${d.remaining > 0 ? ' (còn ${OrderUi.vnd(d.remaining)})' : ''}.',
      ].join(' '),
      confirmLabel: 'Đã giao · xuất kho',
    );
    if (!ok || !context.mounted) return;
    await _run(
      () => updateOrder(ref, orderId, status: OrderStatus.delivered),
      'Đã giao — đã xuất kho.',
    );
  }

  Future<void> reopen() async {
    final ok = await showOmniConfirm(
      context: context,
      title: 'Mở lại đơn ${d.code}?',
      message:
          'Huỷ phiếu xuất: cây về Đã giữ cho đơn, hàng mới về kho. '
          'Đơn về Đã chốt.',
      confirmLabel: 'Mở lại · trả hàng về kho',
    );
    if (!ok || !context.mounted) return;
    await _run(
      () => updateOrder(ref, orderId, status: OrderStatus.processing),
      'Đơn đã về Đã chốt.',
    );
  }

  /// Đơn chưa thu: hộp xác nhận một bước. Đã thu: sheet Hoàn / Giữ lại cọc.
  Future<void> cancel() async {
    if (d.paid <= 0) {
      final ok = await showOmniConfirm(
        context: context,
        title: 'Huỷ đơn ${d.code}?',
        message: d.total > 0
            ? '${d.total} cây về Còn bán. Đơn huỷ không sửa được nữa.'
            : 'Đơn huỷ không sửa được nữa.',
        confirmLabel: 'Huỷ đơn',
        cancelLabel: 'Không',
        destructive: true,
      );
      if (!ok || !context.mounted) return;
      await _run(
        () => updateOrder(ref, orderId, status: OrderStatus.cancelled),
        'Đã huỷ đơn ${d.code}.',
      );
      return;
    }
    final done = await openCancelOrderSheet(
      context,
      orderId: orderId,
      order: d,
    );
    if (done && context.mounted) {
      InvUi.toast(context, 'Đã huỷ đơn ${d.code}.');
    }
  }

  Future<void> pickDeliverOn() async {
    final today = ref.read(inventoryTodayProvider);
    final picked = await pickOmniDate(
      context: context,
      initialDate: d.deliverOn ?? today,
      firstDate: today.subtract(const Duration(days: 365)),
      lastDate: today.add(const Duration(days: 365)),
      helpText: 'Hẹn giao',
    );
    if (picked == null || !context.mounted) return;
    await _run(
      () => updateOrder(ref, orderId, deliverOn: picked),
      'Đã hẹn giao ${OrderUi.dmy(picked)}.',
    );
  }

  /// Nút chính ghim đáy theo bước: Mới → Chốt đơn; Đã chốt → Đã giao.
  OmniBottomDock? dock() {
    final (String label, Future<void> Function() onTap, String key)? a =
        switch (d.status) {
          OrderStatus.newOrder => ('Chốt đơn', confirm, 'order-confirm'),
          OrderStatus.processing => ('Đã giao', deliver, 'order-deliver'),
          _ => null,
        };
    if (a == null) return null;
    return OmniBottomDock(
      key: const ValueKey('order-dock'),
      action: OmniTintedButtons(
        child: FilledButton(
          key: ValueKey(a.$3),
          onPressed: a.$2,
          child: Text(a.$1),
        ),
      ),
    );
  }

  Future<void> openMore(BuildContext btn) async {
    final box = btn.findRenderObject() as RenderBox?;
    if (box == null) return;
    final anchor = box.localToGlobal(Offset.zero) & box.size;
    final pick = await showOmniAnchoredMenu<String>(
      context: context,
      anchor: anchor,
      menuKey: const ValueKey('order-more-menu'),
      semanticsLabel: 'Thêm',
      builder: (menu) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (d.status.shipped)
            OmniAnchoredMenuItem(
              key: const ValueKey('order-reopen'),
              icon: LucideIcons.rotateCcw,
              label: 'Mở lại đơn',
              onTap: () => Navigator.of(menu).pop('reopen'),
            ),
          if (d.status.open)
            OmniAnchoredMenuItem(
              key: const ValueKey('order-more-cancel'),
              icon: LucideIcons.x,
              label: 'Huỷ đơn',
              destructive: true,
              onTap: () => Navigator.of(menu).pop('cancel'),
            ),
        ],
      ),
    );
    if (!context.mounted) return;
    switch (pick) {
      case 'reopen':
        await reopen();
      case 'cancel':
        await cancel();
    }
  }
}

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
        ? 'Chưa có cây nào'
        : data.status.shipped
        ? '${data.total} cây đã giao'
        : '${data.done}/${data.total} cây sẵn sàng';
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
