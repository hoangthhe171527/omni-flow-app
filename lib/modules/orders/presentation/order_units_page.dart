import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/error/app_exception.dart';
import '../../../core/nav/shell_bar_inset.dart';
import '../../../core/utils/formatters.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../../security/session/sales_policy.dart';
import '../../../security/session/session_controller.dart';
import '../../plans/plans.dart';
import '../../tasks/application/tasks_providers.dart';
import '../../tasks/domain/progress_level.dart';
import '../../tasks/routes.dart';
import '../../customers/customers.dart';
import '../../inventory/inventory.dart';
import '../../warranty/warranty.dart';
import '../application/orders_providers.dart';
import '../domain/order_batches.dart';
import '../domain/order_lines.dart';
import '../domain/order_list.dart';
import '../domain/order_merge.dart';
import '../domain/order_prints.dart';
import '../domain/order_units.dart';
import '../domain/payment_plan.dart';
import '../routes.dart';
import 'print/order_print_page.dart';
import 'widgets/add_order_goods.dart';
import 'widgets/approve_orders_sheet.dart';
import 'widgets/cancel_order_sheet.dart';
import 'widgets/cancel_refund_sheet.dart';
import 'widgets/deliver_order_sheet.dart';
import 'widgets/edit_batches_sheet.dart';
import 'widgets/merge_orders_sheet.dart';
import 'widgets/merge_request_sheet.dart';
import 'widgets/order_batches_card.dart';
import 'widgets/order_docs_sheet.dart';
import 'widgets/order_hold_sheet.dart';
import 'widgets/order_notes_section.dart';
import 'widgets/order_ui.dart';
import 'widgets/order_vat_ship_sheets.dart';
import 'widgets/payment_plan_sheet.dart';
import 'widgets/record_payment_sheet.dart';

part 'order_units_actions.dart';
part 'order_units_widgets.dart';

/// Chi tiết đơn theo cây (TNP_DON_HANG_THEO_CAY §6; artifact Bán hàng Đợt 2 ›
/// App › Chi tiết đơn): dòng trạng thái (bước đơn một trục + chip thu + hẹn
/// giao), khối Còn phải thu + vạch cây, cây gom theo trạng thái, sổ thu, nhóm
/// Đơn (Hẹn giao, Giữ đến, Sale, Khách · SĐT), "Huỷ đơn" đỏ cuối màn; nút
/// đáy theo bước: Duyệt đơn (Chờ duyệt, có `orders.approve`; không có thì Thu
/// cọc) → Đã giao (Đã xác nhận, xuất kho). Mở
/// lại đơn đã giao ở ⋯. Dòng chờ (đặt trước theo lô, chưa chọn cây) ở nhóm
/// "Chờ hàng", vuốt "Gỡ" như dòng cây (treo C, 02/12/2026). Đơn chia đợt (Bản
/// Chính đợt 3): mỗi đợt giao một nhóm. Lịch thu nằm ngay trên sổ thu. Đơn huỷ
/// đã thu: khối đầu đổi thành tiền phải trả khách, nút đáy Hoàn tiền khách.
/// "…": Chia / sửa đợt giao (ghi đơn, đơn còn mở) · Lịch thu · Gộp đơn · Chứng từ (mọi người xem đơn, mọi trạng thái) · Mở lại / Huỷ đơn ở
/// nhóm cuối.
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

    final actions = data == null
        ? null
        : _OrderActions(context, ref, orderId, data, canWrite: canWrite);
    // Header sạch (duyệt 09/12/2026): ⋮ cuối hàng trạng thái ngay dưới header.
    // Đơn đã gộp chỉ để xem: mọi việc, cả in chứng từ, làm ở đơn mới.
    final Widget? more = actions != null && data?.status != OrderStatus.merged
        ? Builder(
            builder: (btn) => IconButton(
              key: const ValueKey('order-more'),
              tooltip: 'Thêm',
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints.tightFor(width: 44, height: 44),
              onPressed: () => actions.openMore(btn),
              icon: OmniMoreIcon(
                vertical: true,
                size: OmniIconSize.md,
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
          )
        : null;

    final List<Widget> body = switch (res) {
      AsyncValue(:final error?) when data == null => [
        OmniErrorView(
          error: InvUi.error(error),
          onRetry: () => ref.invalidate(orderUnitsProvider(orderId)),
        ),
      ],
      _ when data == null => [const InvSkeleton(count: 4, height: 64)],
      _ => _content(context, ref, data, canWrite: canWrite, more: more),
    };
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
    Widget? more,
  }) {
    final router = GoRouter.maybeOf(context);
    // Ghi thu: quyền ghi đơn (`orders.write`, như web); đơn đã huỷ / gộp thì không.
    final canPay = canWrite && !d.dead;
    // Đổi hàng / giá (Bản Chính đợt 2): đơn còn mở; đã duyệt rồi thì chỉ người
    // có quyền duyệt đổi được (API 403), như web.
    final canEditGoods =
        canWrite &&
        d.status.open &&
        (d.waiting || ref.watch(canApproveOrdersProvider));
    // Gỡ một cây khỏi đơn (omni-flow-docs/api/kho-moi/03): thêm quyền giữ
    // hàng; server chặn tiếp (thu vượt…) bằng câu của nó.
    final canRemove = canEditGoods && ref.watch(inventoryPermsProvider).reserve;
    final actions = canWrite
        ? _OrderActions(context, ref, orderId, d, canWrite: true)
        : null;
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

    // Cây chưa vào xưởng: chạm là "Đưa vào xưởng" (artifact viec-dua-xuong,
    // web `order-units-card` nút Đưa vào xưởng) — cần `tasks.write`.
    final canSend = ref.watch(taskAccessProvider).canCreate;
    Future<void> send(OrderUnit u) async {
      final done = await showSendToWorkshopSheet(
        context,
        units: [
          (
            id: u.id,
            label: [u.label, ?u.serial].join(' · '),
            note: u.lotCode,
            busy: false,
          ),
        ],
      );
      if (done) bumpOrders(ref);
    }

    Future<void> removePending(OrderPendingLine l) async {
      final done = await _confirmRemovePending(context, ref, orderId, d, l);
      if (done) bumpOrders(ref);
    }

    // Dòng khác (Tạo đơn 9): ghi đơn + đơn còn mở; giá vốn chỉ khi xem được
    // giá đơn (`orders.cost`, như web).
    final extras = [
      for (final l in d.extras)
        if (!d.batches.any((b) => b.no == l.batchNo)) l,
    ];
    final canExtra = canEditGoods;
    final extrasTotal = extras.any((l) => l.amount == null)
        ? null
        : extras.fold<double>(0, (a, l) => a + (l.amount ?? 0));
    Future<void> addExtra() async {
      final line = await showExtraLineSheet(
        context,
        showCost: ref.read(accessProvider).can('orders.cost'),
      );
      if (line == null || line is SellExtraRemoved || !context.mounted) {
        return;
      }
      try {
        await addOrderExtraLine(ref, orderId, line);
        if (context.mounted) {
          InvUi.toast(context, 'Đã thêm ${line.name}.');
        }
      } catch (e) {
        if (context.mounted) InvUi.toast(context, InvUi.error(e));
      }
    }

    Future<void> removeExtra(OrderLine l) async {
      final amount = l.amount;
      final ok = await showOmniConfirm(
        context: context,
        title: 'Gỡ ${l.name} khỏi đơn?',
        message: amount == null
            ? 'Dòng khác không chạm kho.'
            : 'Tổng đơn còn ${OrderUi.vnd(d.totalAt(d.value - amount))}.',
        confirmLabel: 'Gỡ khỏi đơn',
        destructive: true,
      );
      if (!ok || !context.mounted) return;
      try {
        await removeOrderExtraLine(ref, orderId, l.id);
        if (context.mounted) InvUi.toast(context, 'Đã gỡ ${l.name}.');
      } catch (e) {
        if (context.mounted) InvUi.toast(context, InvUi.error(e));
      }
    }

    // Thu đàn cũ đổi mới (KHO-4, web `TradeIn` ở khối Thanh toán): Kho Đợt 3a
    // + `kho.write`; đơn chưa huỷ còn phải thu (API trừ tối đa phần còn thu).
    final canTradeIn =
        !d.dead &&
        d.remaining >= 1 &&
        ref.watch(khoInboundPermsProvider).tradeIn;
    Future<void> tradeIn() async {
      final done = await openKhoTradeIn(
        context,
        orderId: orderId,
        orderCode: d.code,
        due: d.remaining.floor(),
        sellerName: d.customerName.trim().isEmpty ? null : d.customerName,
      );
      if (done) bumpOrders(ref);
    }

    final specsOf = {for (final l in d.lines) ?l.unitId: ?l.specText};
    Widget unitRow(OrderUnit u, {bool inBatch = false}) => _UnitRow(
      unit: u,
      specs: specsOf[u.id],
      inBatch: inBatch,
      onTap: router != null && u.taskId != null
          ? () => router.pushNamed(
              TaskRoutes.detail,
              pathParameters: {'id': u.taskId!},
            )
          : canSend && u.bucket == OrderUnitBucket.notInShop
          ? () => send(u)
          : null,
      onRemove: canRemove && u.bucket != OrderUnitBucket.delivered
          ? () => remove(u)
          : null,
    );
    Widget pendingRow(OrderPendingLine l) => _PendingRow(
      line: l,
      onRemove: canRemove ? () => removePending(l) : null,
    );
    Widget extraRow(OrderLine l) =>
        _ExtraRow(line: l, onRemove: canExtra ? () => removeExtra(l) : null);

    // Đơn chia đợt: hàng xếp theo đợt, không lặp ở các nhóm theo trạng thái.
    final unitById = {for (final u in d.units) u.id: u};
    final pendingById = {for (final l in d.pending) l.lineId: l};
    final nos = {for (final b in d.batches) b.no};
    final placed = [
      for (final l in d.lines)
        if (nos.contains(l.batchNo)) l,
    ];
    final placedIds = {
      for (final l in placed) ...[l.id, ?l.unitId],
    };
    Widget batchRow(OrderLine l) {
      if (unitById[l.unitId] case final u?) return unitRow(u, inBatch: true);
      if (pendingById[l.id] case final p?) return pendingRow(p);
      return l.kind == OrderLineKind.free ? extraRow(l) : _GoodsRow(line: l);
    }

    final pendingMerges = d.status.open
        ? ref.watch(pendingMergesProvider(orderId)).valueOrNull ??
              const <MergeRequest>[]
        : const <MergeRequest>[];
    final canPlan = actions?.canPlan ?? false;

    return [
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (more != null)
            OmniRowActions.trail(_StatusLine(data: d), [more])
          else
            _StatusLine(data: d),
          OrderClaimBanners(orderId: orderId),
        ],
      ),
      // Cảnh báo của đơn chờ duyệt (B2): không chặn duyệt.
      if (d.waiting && d.flags.isNotEmpty)
        OmniBanner(
          key: const ValueKey('order-flags'),
          tone: OmniBannerTone.warning,
          message: [for (final f in d.flags) f.text].join('\n'),
        ),
      if (d.cancellation case final c? when d.dead && c.reason.isNotEmpty)
        OmniBanner(
          key: const ValueKey('order-cancel-reason'),
          title: [
            c.rejected ? 'Từ chối duyệt' : 'Đã huỷ',
            ?c.byName,
          ].join(' · '),
          message: c.reason,
        ),
      // Bản Chính 6A: quá hạn giữ, khách chưa cọc → Gia hạn / Nhả hàng ngay
      // trên đầu đơn (artifact A1 `don`).
      if (actions != null && _holdLate(ref, d))
        Column(
          key: const ValueKey('order-hold-late'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            OmniBanner(
              tone: OmniBannerTone.danger,
              icon: LucideIcons.clockAlert,
              message:
                  'Hết hạn giữ hàng từ ${OrderUi.dmy(d.holdUntil!)}, '
                  'khách chưa cọc.',
            ),
            const SizedBox(height: OmniSpacing.xs),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    key: const ValueKey('order-hold-extend'),
                    onPressed: actions.extendHold,
                    child: const Text('Gia hạn giữ'),
                  ),
                ),
                const SizedBox(width: OmniSpacing.xs),
                Expanded(
                  child: OutlinedButton(
                    key: const ValueKey('order-hold-release'),
                    onPressed: actions.releaseHold,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: OmniColors.dangerTextOf(context),
                    ),
                    child: const Text('Nhả hàng'),
                  ),
                ),
              ],
            ),
          ],
        ),
      if (d.mergedInto case final into?)
        OmniGroupSection(
          children: [_orderRow(context, 'Gộp vào', into, 'order-merged-into')],
        ),
      if (pendingMerges.isNotEmpty) _PendingMerges(requests: pendingMerges),
      _ProgressBlock(
        data: d,
        onPay: canPay && d.remaining > 0 ? actions?.pay : null,
        onRefund: actions != null && actions.canRefund ? actions.refund : null,
      ),
      if (d.mergedSnapshot case final s? when s.lines.isNotEmpty)
        OmniGroupSection(
          key: const ValueKey('order-merged-lines'),
          title: 'Hàng lúc gộp',
          dividerIndent: 16,
          children: [
            for (final l in s.lines)
              OmniGroupRow(
                title: l.name,
                value: l.quantity > 1 ? '× ${l.quantity}' : null,
              ),
          ],
        ),
      for (final (bucket, units) in d.groups)
        if (units.where((u) => !placedIds.contains(u.id)).toList()
            case final rest when rest.isNotEmpty)
          OmniGroupSection(
            key: ValueKey('order-group-${bucket.name}'),
            title: bucket.label,
            dividerIndent: 16,
            children: [for (final u in rest) unitRow(u)],
          ),
      // Dòng chưa có cây (câu 38, treo A1): chặn Sẵn sàng giao; vuốt "Gỡ".
      if (d.pending.where((l) => !placedIds.contains(l.lineId)).toList()
          case final rest when rest.isNotEmpty)
        OmniGroupSection(
          key: const ValueKey('order-group-pending'),
          title: 'Chờ hàng',
          dividerIndent: 16,
          children: [for (final l in rest) pendingRow(l)],
        ),
      // Các đợt giao (Bản Chính đợt 3); đơn giao một lần không có nhóm nào.
      for (final b in d.batches)
        OrderBatchSection(
          batch: b,
          rows: [
            for (final l in placed)
              if (l.batchNo == b.no) batchRow(l),
          ],
          today: ref.watch(inventoryTodayProvider),
          onDeliver: actions != null && b.canDeliver
              ? () => actions.deliver(b)
              : null,
          onUndeliver:
              actions != null &&
                  !d.dead &&
                  b.no == lastDeliveredBatch(d.batches)?.no
              ? () => actions.undeliver(b)
              : null,
          onPrint: b.docCode == null
              ? null
              : () => _OrderActions(
                  context,
                  ref,
                  orderId,
                  d,
                  canWrite: canWrite,
                ).printBatch(b.no),
        ),
      if ((canRemove && d.customerId != null) ||
          (actions != null && actions.canBatch))
        OmniGroupSection(
          children: [
            if (canRemove && d.customerId != null)
              OmniGroupRow.add(
                key: const ValueKey('order-add-goods'),
                title: 'Thêm hàng',
                onTap: () =>
                    addOrderGoods(context, ref, orderId: orderId, order: d),
              ),
            if (actions != null && actions.canBatch)
              OmniGroupRow(
                key: const ValueKey('order-batches-edit'),
                icon: LucideIcons.calendarRange,
                title: d.batches.isEmpty
                    ? 'Chia nhiều đợt giao'
                    : 'Sửa các đợt giao',
                onTap: actions.editBatches,
              ),
          ],
        ),
      // Dòng khác (Tạo đơn 9): tổng ở đầu nhóm, vuốt "Gỡ" như dòng cây.
      if (d.mergedSnapshot == null && (extras.isNotEmpty || canExtra))
        OmniGroupSection(
          key: const ValueKey('order-group-extras'),
          title: extras.isEmpty ? 'Dòng khác' : 'Dòng khác · ${extras.length}',
          trailingTitle: extras.isEmpty || extrasTotal == null
              ? null
              : _Sum(OrderUi.vnd(extrasTotal)),
          dividerIndent: 16,
          children: [
            for (final l in extras) extraRow(l),
            if (canExtra)
              OmniGroupRow.add(
                key: const ValueKey('order-extra-add'),
                title: 'Thêm dòng khác',
                onTap: addExtra,
              ),
          ],
        ),
      if (d.costChanges.isNotEmpty) _CostChanges(d.costChanges),
      // Lịch thu (Bản Chính đợt 3): chạm một đợt để ghi thu.
      if (!d.dead && (d.plan.isNotEmpty || canPlan))
        OmniGroupSection(
          key: const ValueKey('order-plan'),
          title: 'Lịch thu',
          dividerIndent: 16,
          children: [
            for (final p in d.plan)
              _PlanRow(item: p, onPay: canPay ? actions?.pay : null),
            if (d.plan.isNotEmpty && d.unplanned > 0)
              OmniGroupRow(
                key: const ValueKey('order-unplanned'),
                title: 'Chưa xếp lịch',
                value: OrderUi.vnd(d.unplanned),
              ),
            if (canPlan)
              OmniGroupRow.add(
                key: const ValueKey('order-plan-edit'),
                icon: LucideIcons.calendarClock,
                title: d.plan.isEmpty ? 'Lập lịch thu' : 'Sửa lịch thu',
                onTap: actions!.editPlan,
              ),
          ],
        ),
      // Sổ thu (bản mẫu NWUQNP "Chi tiết đơn · đã thu"): mỗi đợt một dòng.
      if (d.payments.isNotEmpty || canPay || canTradeIn)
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
                  // Thu cũ đổi mới (KH-25): mã phiếu mua đã trừ vào đơn.
                  ?p.sourceCode,
                  ?p.note,
                ].join(' · '),
              ),
            if (canPay && d.remaining > 0)
              OmniGroupRow.add(
                key: const ValueKey('order-pay-add'),
                title: 'Ghi thu',
                onTap: actions?.pay ?? () {},
              ),
            if (canTradeIn)
              OmniGroupRow.add(
                key: const ValueKey('order-tradein'),
                title: 'Thu ${Vocab.goods} cũ đổi mới',
                icon: LucideIcons.repeat,
                onTap: tradeIn,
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
          else if (!d.dead)
            OmniGroupRow(
              key: const ValueKey('order-deliver-on'),
              title: 'Hẹn giao',
              value: d.deliverOn == null
                  ? (actions == null ? '—' : 'Chọn')
                  : OrderUi.dmy(d.deliverOn!),
              // Đơn chia đợt: ngày hẹn nằm ở từng đợt.
              onTap: actions == null || d.status.shipped || d.batches.isNotEmpty
                  ? null
                  : actions.pickDeliverOn,
            ),
          // "Yêu cầu với đàn điện" (Đợt 3b DD-22, thiết kế D:667) cạnh ngày
          // hẹn giao; đơn không có đàn điện thì ẩn. Người ghi được đơn (đơn
          // chưa huỷ, như web #202) chạm để đặt mặc định cả đơn; dòng phụ là
          // tóm tắt theo cây. Lựa chọn theo danh mục yêu cầu xử lý của gói
          // (Đợt 3a); gói không có yêu cầu nào (`chung`) → chỉ đọc.
          if (d.epSummary case final ep? when ep.total > 0)
            if (actions != null && !d.dead && orderWorkRequests.isNotEmpty)
              OmniGroupRow(
                key: const ValueKey('order-ep-request'),
                title: 'Yêu cầu ${Vocab.checklistNoun}',
                subtitle: ep.text,
                value: orderEpRequestLabel(d.epRequestDefault),
                onTap: actions.pickEpDefault,
              )
            else
              OmniGroupRow(
                key: const ValueKey('order-ep-request'),
                title: 'Yêu cầu với ${Vocab.checklistNoun}',
                value: ep.text,
              ),
          // Giữ đến (Đợt 5 câu 37): đơn còn mở có hạn giữ, hoặc chưa cọc mà
          // giữ hàng. Chạm để đổi ngày; quá hạn → nhãn đỏ.
          // Công ty "Không giới hạn" (08-GOP-Y §1.2): đơn chưa cọc không cần
          // hạn — chỉ hiện dòng khi đơn đã có hạn.
          if (d.status.open &&
              (d.holdUntil != null ||
                  (d.holdRequired &&
                      !ref.watch(salesPolicyProvider).unlimited)))
            _holdRow(ref, d, actions),
          OmniGroupRow(
            key: const ValueKey('order-vat'),
            title: 'Thuế VAT',
            value: d.vat > 0
                ? '${d.vatLabel} · ${OrderUi.vnd(d.vat)}'
                : d.vatLabel,
            onTap: actions != null && actions.canEditVat
                ? actions.editVat
                : null,
          ),
          OmniGroupRow(
            key: const ValueKey('order-owner'),
            title: 'Sale',
            value: d.ownerName ?? '—',
            onTap: actions != null && actions.canReassignOwner
                ? actions.reassignOwner
                : null,
          ),
          if ((d.shipTo != null && !d.shipTo!.isEmpty) ||
              (actions != null && actions.canEditShipTo))
            OmniGroupRow(
              key: const ValueKey('order-ship-to'),
              title: 'Giao đến',
              value: d.shipTo == null || d.shipTo!.isEmpty
                  ? 'Thêm địa chỉ'
                  : d.shipTo!.summary,
              onTap: actions != null && actions.canEditShipTo
                  ? actions.editShipTo
                  : null,
            ),
          if (d.approvedByName case final by?)
            OmniGroupRow(
              key: const ValueKey('order-approved-by'),
              title: 'Người duyệt',
              value: by,
            ),
          if (OrderUi.priceMode(d.priceMode) case final mode?)
            OmniGroupRow(
              key: const ValueKey('order-price-mode'),
              title: 'Bảng giá',
              value: mode,
            ),
          for (final from in d.mergedFrom)
            _orderRow(context, 'Gộp từ', from, 'order-merged-${from.id}'),
          // Khách · SĐT (artifact Bán hàng › App › Chi tiết đơn): chạm để gọi.
          if (d.customerPhone case final phone?)
            OmniGroupRow(
              key: const ValueKey('order-customer-phone'),
              title: 'Khách',
              value: _phoneText(phone),
              semanticsLabel: 'Khách $phone, gọi',
              onTap: () => callPhone(context, phone),
            ),
          // Tổng đơn chỉ đọc trên app (khối đầu "Tổng đơn"): Tổng = Σ dòng
          // (API #179), sửa giá theo dòng làm trên web.
        ],
      ),
      OrderNotesSection(
        orderId: orderId,
        canWrite: d.status != OrderStatus.merged,
      ),
      // Huỷ đơn: cuối màn, đỏ, mở tấm huỷ (artifact).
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

/// Dòng mở đơn ở đầu kia của một lần gộp.
Widget _orderRow(
  BuildContext context,
  String title,
  OrderRef order,
  String key,
) => OmniGroupRow(
  key: ValueKey(key),
  title: title,
  value: order.code,
  onTap: () => GoRouter.maybeOf(
    context,
  )?.pushNamed(OrdersRoutes.detail, pathParameters: {'orderId': order.id}),
);

/// Đơn mở, giữ hàng, chưa cọc mà đã qua ngày giữ (như `OrderHold::state`
/// `overdue` của API): hiện dải Gia hạn / Nhả hàng.
bool _holdLate(WidgetRef ref, OrderUnits d) {
  final until = d.holdUntil;
  if (until == null || !d.status.open || !d.holdRequired) return false;
  final today = ref.watch(inventoryTodayProvider);
  return DateTime(
    until.year,
    until.month,
    until.day,
  ).isBefore(DateTime(today.year, today.month, today.day));
}

/// Dòng "Giữ đến": ngày (quá hạn → nhãn đỏ) + chạm đổi khi ghi được đơn.
Widget _holdRow(WidgetRef ref, OrderUnits d, _OrderActions? actions) {
  final today = ref.watch(inventoryTodayProvider);
  final until = d.holdUntil;
  final overdue =
      until != null &&
      DateTime(
        until.year,
        until.month,
        until.day,
      ).isBefore(DateTime(today.year, today.month, today.day));
  return OmniGroupRow(
    key: const ValueKey('order-hold-until'),
    title: 'Giữ đến',
    subtitle: overdue ? OrderUi.dmy(until) : null,
    value: until == null
        ? (actions == null ? '—' : 'Chọn')
        : (overdue ? null : OrderUi.dmy(until)),
    trailing: overdue
        ? const OmniStatusLabel(label: 'Quá hạn giữ', tone: OmniTone.danger)
        : null,
    onTap: actions?.pickHoldUntil,
  );
}

/// SĐT di động 10 số đọc theo nhóm "0903 412 778" (artifact); số khác giữ
/// nguyên như API trả.
String _phoneText(String raw) {
  final d = raw.replaceAll(RegExp(r'\D'), '');
  if (d.length != 10 || !d.startsWith('0')) return raw;
  return '${d.substring(0, 4)} ${d.substring(4, 7)} ${d.substring(7)}';
}

/// Gỡ một dòng chờ khỏi đơn (treo C, theo mẫu gỡ cây): hộp xác nhận nêu
/// tiền bị trừ + giá trị đơn mới; đã thu lớn hơn giá trị mới thì báo, không
/// hỏi (API 422 `payments`). Server chưa có bản xem trước cho dòng chờ nên số
/// tính từ dòng đơn (như web #190); người không có quyền giá chỉ thấy tên.
Future<bool> _confirmRemovePending(
  BuildContext context,
  WidgetRef ref,
  String orderId,
  OrderUnits d,
  OrderPendingLine l,
) async {
  final amount = l.amount;
  final after = amount == null ? null : d.totalAt(d.value - amount);
  if (after != null && d.paid > after) {
    InvUi.toast(
      context,
      'Đã thu ${OrderUi.vnd(d.paid)} lớn hơn tổng đơn sau khi gỡ '
      '(${OrderUi.vnd(after)}) — không gỡ được.',
    );
    return false;
  }
  final what = l.kind == OrderPendingKind.lotItem && l.qty > 1
      ? '${l.name} ×${l.qty}'
      : l.name;
  final ok = await showOmniConfirm(
    context: context,
    title: 'Gỡ $what khỏi đơn?',
    message: [
      if (amount != null) 'Trừ ${OrderUi.vnd(amount)}.',
      if (after != null) 'Tổng đơn còn ${OrderUi.vnd(after)}.',
      if (l.kind != OrderPendingKind.pick) 'Hàng trở lại mở bán trước của lô.',
    ].join('\n'),
    confirmLabel: 'Gỡ khỏi đơn',
    destructive: true,
  );
  if (!ok || !context.mounted) return false;
  try {
    final value = await removeOrderPendingLine(ref, orderId, l.lineId);
    if (context.mounted) {
      InvUi.toast(
        context,
        value == null
            ? 'Đã gỡ $what.'
            : 'Đã gỡ $what · tổng đơn còn ${OrderUi.vnd(d.totalAt(value))}',
      );
    }
    return true;
  } catch (e) {
    if (context.mounted) InvUi.toast(context, InvUi.error(e));
    return false;
  }
}
