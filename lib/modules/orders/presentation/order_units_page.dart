import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/domain/industry_vocabulary.dart';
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
import '../../inventory/inventory.dart';
import '../application/orders_providers.dart';
import '../domain/order_lines.dart';
import '../domain/order_list.dart';
import '../domain/order_slip.dart';
import '../domain/order_units.dart';
import '../routes.dart';
import 'print/order_print_page.dart';
import 'widgets/cancel_order_sheet.dart';
import 'widgets/deliver_order_sheet.dart';
import 'widgets/order_ui.dart';
import 'widgets/record_payment_sheet.dart';
import 'widgets/split_order_sheet.dart';

/// Chi tiết đơn theo cây (TNP_DON_HANG_THEO_CAY §6; artifact Bán hàng Đợt 2 ›
/// App › Chi tiết đơn): dòng trạng thái (bước đơn một trục + chip thu + hẹn
/// giao), khối Còn phải thu + vạch cây, cây gom theo trạng thái, sổ thu, nhóm
/// Đơn (Hẹn giao, Giữ đến, Sale, Khách · SĐT), "Huỷ đơn" đỏ cuối màn; nút
/// đáy theo bước: Chốt đơn (Mới) → Đã giao (Đã chốt, xác nhận xuất kho). Mở
/// lại đơn đã giao ở ⋯. Dòng chờ (đặt trước theo lô, chưa chọn cây) ở nhóm
/// "Chờ hàng", vuốt "Gỡ" như dòng cây (treo C, 02/12/2026). "…" (treo D):
/// Tách đơn (ghi đơn, đơn còn mở) · In / chia sẻ (mọi người xem đơn, mọi
/// trạng thái) · Mở lại / Huỷ đơn ở nhóm cuối.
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

    final actions = data == null
        ? null
        : _OrderActions(context, ref, orderId, data, canWrite: canWrite);
    final dock = canWrite ? actions?.dock() : null;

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
          if (actions != null)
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
    // Gỡ một cây khỏi đơn (omni-flow-docs/api/kho-moi/03): ghi đơn + giữ hàng, đơn còn mở
    // (chưa giao, chưa huỷ — `OrderLifecycle::isOpen`); server chặn tiếp (thu
    // vượt…) bằng câu của nó.
    final canRemove =
        canPay && d.status.open && ref.watch(inventoryPermsProvider).reserve;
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

    // Thu đàn cũ đổi mới (KHO-4, web `TradeIn` ở khối Thanh toán): Kho Đợt 3a
    // + `kho.write`; đơn chưa huỷ còn phải thu (API trừ tối đa phần còn thu).
    final canTradeIn =
        !d.cancelled &&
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
                    : canSend && u.bucket == OrderUnitBucket.notInShop
                    ? () => send(u)
                    : null,
                onRemove: canRemove && u.bucket != OrderUnitBucket.delivered
                    ? () => remove(u)
                    : null,
              ),
          ],
        ),
      // Dòng chưa có cây (câu 38, treo A1): chặn Sẵn sàng giao; vuốt "Gỡ".
      if (d.pending.isNotEmpty)
        OmniGroupSection(
          key: const ValueKey('order-group-pending'),
          title: 'Chờ hàng',
          dividerIndent: 16,
          children: [
            for (final l in d.pending)
              _PendingRow(
                line: l,
                onRemove: canRemove ? () => removePending(l) : null,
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
                onTap: pay,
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
          // "Yêu cầu với đàn điện" (Đợt 3b DD-22, thiết kế D:667) cạnh ngày
          // hẹn giao; đơn không có đàn điện thì ẩn. Người ghi được đơn (đơn
          // chưa huỷ, như web #202) chạm để đặt mặc định cả đơn; dòng phụ là
          // tóm tắt theo cây. Lựa chọn theo danh mục yêu cầu xử lý của gói
          // (Đợt 3a); gói không có yêu cầu nào (`chung`) → chỉ đọc.
          if (d.epSummary case final ep? when ep.total > 0)
            if (actions != null && !d.cancelled && orderWorkRequests.isNotEmpty)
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
            key: const ValueKey('order-owner'),
            title: 'Sale',
            value: d.ownerName ?? '—',
          ),
          // Khách · SĐT (artifact Bán hàng › App › Chi tiết đơn): chạm để gọi.
          if (d.customerPhone case final phone?)
            OmniGroupRow(
              key: const ValueKey('order-customer-phone'),
              title: 'Khách',
              value: _phoneText(phone),
              semanticsLabel: 'Khách $phone, gọi',
              onTap: () => _call(context, phone),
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

/// Gọi khách bằng ứng dụng điện thoại; không mở được thì báo.
Future<void> _call(BuildContext context, String phone) async {
  final digits = phone.replaceAll(RegExp(r'[^0-9+]'), '');
  var opened = false;
  try {
    opened = await launchUrl(Uri(scheme: 'tel', path: digits));
  } catch (_) {
    opened = false;
  }
  if (!opened && context.mounted) {
    InvUi.toast(context, 'Không mở được cuộc gọi tới $phone.');
  }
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
  final after = amount == null ? null : d.value - amount;
  if (after != null && d.paid > after) {
    InvUi.toast(
      context,
      'Đã thu ${OrderUi.vnd(d.paid)} lớn hơn giá trị đơn sau khi gỡ '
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
      if (after != null) 'Giá trị đơn còn ${OrderUi.vnd(after)}.',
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
            : 'Đã gỡ $what · giá trị đơn còn ${OrderUi.vnd(value)}',
      );
    }
    return true;
  } catch (e) {
    if (context.mounted) InvUi.toast(context, InvUi.error(e));
    return false;
  }
}

/// Các thao tác đổi bước của một đơn — dùng chung cho nút đáy, menu ⋯ và
/// dòng "Huỷ đơn". Mọi lỗi (sai thứ tự, cây chưa giữ / chưa về → 422) hiện
/// câu của server.
class _OrderActions {
  _OrderActions(
    this.context,
    this.ref,
    this.orderId,
    this.d, {
    required this.canWrite,
  });

  final BuildContext context;
  final WidgetRef ref;
  final String orderId;
  final OrderUnits d;

  /// Quyền ghi đơn (`orders.write`): đổi bước, tách, huỷ. In thì ai đọc
  /// được đơn cũng in được.
  final bool canWrite;

  /// Tách đơn (#44): đơn còn mở, có `lines[]` và còn gì để chia.
  bool get canSplit =>
      canWrite && d.status.open && OrderSplitPlan.possible(d.lines);

  /// Khay Tách đơn → đơn mới mở THAY màn này (‹ về danh sách); toast ở lại
  /// với nút "Đơn gốc".
  Future<void> split() async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final router = GoRouter.maybeOf(context);
    final id = await openSplitOrderSheet(context, orderId: orderId, order: d);
    if (id == null || !context.mounted) return;
    if (router != null && id.isNotEmpty) {
      router.pushReplacementNamed(
        OrdersRoutes.detail,
        pathParameters: {'orderId': id},
      );
    }
    showOmniToast(
      null,
      'Đã tách thành đơn mới',
      messenger: messenger,
      actionLabel: router == null ? null : 'Đơn gốc',
      onAction: router == null
          ? null
          : () => router.pushNamed(
              OrdersRoutes.detail,
              pathParameters: {'orderId': orderId},
            ),
    );
  }

  /// In / chia sẻ (#47): phiếu A5 dựng từ đơn đang xem.
  Future<void> printSlip() => openOrderPrint(
    context,
    OrderSlip.of(
      d,
      company: ref.read(sessionProvider).tenant?.name ?? '',
      date: ref.read(inventoryTodayProvider),
    ),
  );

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

  /// Sheet Giao hàng (KH-17): ngày giao + cảnh báo cây còn ở xưởng; lỗi
  /// hiện trong sheet.
  Future<void> deliver() async {
    final ok = await openDeliverOrderSheet(context, orderId: orderId, order: d);
    if (ok && context.mounted) InvUi.toast(context, 'Đã giao — đã xuất kho.');
  }

  Future<void> reopen() async {
    final ok = await showOmniConfirm(
      context: context,
      title: 'Mở lại đơn ${d.code}?',
      message:
          'Huỷ phiếu xuất: ${Vocab.unit} về Đã giữ cho đơn, hàng mới về kho. '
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
            ? '${d.total} ${Vocab.unit} về Còn bán. Đơn huỷ không sửa được nữa.'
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

  /// Đổi "Giữ đến" (`PUT hold_until`): từ hôm nay; đơn chưa cọc không gỡ
  /// được hạn (API 422) nên không có lựa chọn bỏ trống.
  Future<void> pickHoldUntil() async {
    final today = ref.read(inventoryTodayProvider);
    final policy = ref.read(salesPolicyProvider);
    final cur = d.holdUntil;
    // Chế độ N ngày: lịch dừng ở hôm nay + N (máy chủ chặn ngày xa hơn).
    final picked = await pickOmniDate(
      context: context,
      initialDate: policy.clampHold(
        cur == null || cur.isBefore(today)
            ? policy.defaultHoldUntil(today) ??
                  today.add(const Duration(days: SalesPolicy.defaultHoldDays))
            : cur,
        today,
      ),
      firstDate: today,
      lastDate: policy.holdLastDate(today),
      helpText: 'Giữ đến',
    );
    if (picked == null || !context.mounted) return;
    await _run(
      () => updateOrder(ref, orderId, holdUntil: picked),
      'Đã giữ đến ${OrderUi.dmy(picked)}.',
    );
  }

  /// Đơn đang gửi đổi yêu cầu Đàn điện: chặn bấm hai lần (đối tượng này
  /// dựng lại mỗi lần vẽ nên giữ ở mức lớp).
  static final _epSaving = <String>{};

  /// Ô "Yêu cầu đàn điện cả đơn" (DD-22, như web #202): chọn một mục của
  /// [orderWorkRequests] (gói `piano`: ba yêu cầu như cũ) hoặc "Chưa chọn";
  /// cây không đặt riêng đổi theo. Lỗi hiện câu của server.
  Future<void> pickEpDefault() async {
    if (_epSaving.contains(orderId)) return;
    final r = await showInvOptions<String>(
      context: context,
      title: 'Yêu cầu ${Vocab.checklistNoun} cả đơn',
      options: orderWorkRequests,
      selected: d.epRequestDefault,
      allLabel: 'Chưa chọn',
    );
    if (r == null || r.value == d.epRequestDefault || !context.mounted) return;
    if (!_epSaving.add(orderId)) return;
    try {
      await _run(
        () => setOrderEpRequestDefault(ref, orderId, r.value),
        r.value == null
            ? 'Đã bỏ yêu cầu mặc định của đơn.'
            : 'Đã đặt cả đơn: ${orderEpRequestLabel(r.value)}.',
      );
    } finally {
      _epSaving.remove(orderId);
    }
  }

  /// Nút chính ghim đáy theo bước: Mới → Chốt đơn; Đã chốt → Đã giao. Còn
  /// dòng chờ hàng (câu 38: chưa có cây thì chưa sẵn sàng giao) thì không có
  /// "Đã giao" — dòng trạng thái ghi "còn N dòng chờ hàng".
  OmniBottomDock? dock() {
    final (String label, Future<void> Function() onTap, String key)? a =
        switch (d.status) {
          OrderStatus.newOrder => ('Chốt đơn', confirm, 'order-confirm'),
          OrderStatus.processing when d.pending.isEmpty => (
            'Đã giao',
            deliver,
            'order-deliver',
          ),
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
          if (canSplit)
            OmniAnchoredMenuItem(
              key: const ValueKey('order-split'),
              icon: LucideIcons.split,
              label: 'Tách đơn',
              onTap: () => Navigator.of(menu).pop('split'),
            ),
          OmniAnchoredMenuItem(
            key: const ValueKey('order-print'),
            icon: LucideIcons.printer,
            label: 'In / chia sẻ',
            onTap: () => Navigator.of(menu).pop('print'),
          ),
          // Nhóm cuối: đổi bước ngược / huỷ, tách khỏi việc thường.
          if (canWrite && d.status.shipped)
            OmniAnchoredMenuItem(
              key: const ValueKey('order-reopen'),
              icon: LucideIcons.rotateCcw,
              label: 'Mở lại đơn',
              divider: true,
              onTap: () => Navigator.of(menu).pop('reopen'),
            ),
          if (canWrite && d.status.open)
            OmniAnchoredMenuItem(
              key: const ValueKey('order-more-cancel'),
              icon: LucideIcons.circleX,
              label: 'Huỷ đơn',
              destructive: true,
              divider: true,
              onTap: () => Navigator.of(menu).pop('cancel'),
            ),
        ],
      ),
    );
    if (!context.mounted) return;
    switch (pick) {
      case 'split':
        await split();
      case 'print':
        await printSlip();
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
