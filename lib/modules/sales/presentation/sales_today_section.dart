import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/utils/formatters.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../../security/session/session_controller.dart';
import '../../orders/orders.dart';
import '../application/sales_providers.dart';
import '../domain/sales_today.dart';
import '../routes.dart';

/// Tổng quan bán hàng — "Việc cần làm" theo hàng đợi và "Hôm nay" (Bản Chính
/// 6B, artifact `W1.todos` / `todayCard`; web `TodayPanel`). Một lượt gọi
/// `GET /sales/today`; mỗi hàng đợi 5 dòng + tổng. Chạm dòng mở đơn; giữ hàng
/// quá hạn có Gia hạn / Nhả hàng ngay tại dòng; chờ duyệt có Duyệt.
class SalesTodaySection extends ConsumerWidget {
  const SalesTodaySection({super.key, required this.userId});

  /// null = cả phạm vi người xem.
  final String? userId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final res = ref.watch(salesTodayProvider(userId));
    final data = res.valueOrNull;
    if (data == null) {
      if (res.hasError) {
        return Padding(
          padding: const EdgeInsets.only(bottom: OmniGroupSection.gap),
          child: OmniBanner(
            key: const ValueKey('sales-today-error'),
            tone: OmniBannerTone.danger,
            message: 'Không tải được việc hôm nay.',
            actionLabel: 'Thử lại',
            onAction: () => ref.invalidate(salesTodayProvider(userId)),
          ),
        );
      }
      return const Padding(
        padding: EdgeInsets.only(bottom: OmniGroupSection.gap),
        child: OmniSkeletonList(count: 3, height: 56, inline: true),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ..._queues(context, ref, data),
        _today(context, data),
        const SizedBox(height: OmniGroupSection.gap),
      ],
    );
  }

  List<Widget> _queues(BuildContext context, WidgetRef ref, SalesToday d) {
    final router = GoRouter.maybeOf(context);
    final access = ref.watch(salesAccessProvider);
    final canWrite = ref.watch(sessionProvider).policy.can('orders.write');
    final danger = OmniColors.dangerTextOf(context);
    final today = _date(d.date);
    void open(String? orderId) {
      if (router == null || orderId == null || orderId.isEmpty) return;
      router.pushNamed(
        OrdersRoutes.detail,
        pathParameters: {'orderId': orderId},
      );
    }

    void refresh() => ref.invalidate(salesTodayProvider);

    Widget section(
      String key,
      String label,
      SalesTodayQueue<Object> q,
      List<Widget> rows,
    ) => Padding(
      padding: const EdgeInsets.only(bottom: OmniGroupSection.gap),
      child: OmniGroupSection(
        key: ValueKey('sales-queue-$key'),
        // Tiêu đề nhóm viết HOA → tiền đặt ở phải, giữ chữ "đ" thường.
        title: '$label · ${q.count}',
        trailingTitle: q.amount != null && q.amount! > 0
            ? Text(
                Formatters.money(q.amount),
                style: OmniType.overline.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              )
            : null,
        dividerIndent: 16,
        children: rows,
      ),
    );

    Widget orderRow(
      SalesTodayOrder o, {
      String? sub,
      String? value,
      Widget? trailing,
    }) => OmniGroupRow(
      key: ValueKey('sales-queue-row-${o.id}'),
      title: o.title,
      subtitle: sub,
      value: value,
      trailing: trailing,
      chevron: trailing == null,
      onTap: () => open(o.id),
    );

    final out = <Widget>[];
    if (d.queueTotal == 0) {
      out.add(
        const Padding(
          padding: EdgeInsets.only(bottom: OmniGroupSection.gap),
          child: OmniGroupSection(
            key: ValueKey('sales-queue-none'),
            title: 'Việc cần làm',
            children: [OmniGroupRow(title: 'Không có việc cần xử lý')],
          ),
        ),
      );
      return out;
    }
    if (d.wait.count > 0) {
      final all =
          access.approve &&
          d.wait.count > 1 &&
          d.wait.count == d.wait.rows.length;
      out.add(
        section('wait', 'Đơn chờ duyệt', d.wait, [
          for (final o in d.wait.rows)
            orderRow(o, sub: o.repName, value: Formatters.money(o.total)),
          if (all)
            OmniGroupRow.add(
              key: const ValueKey('sales-queue-approve-all'),
              title: 'Duyệt ${d.wait.count} đơn',
              onTap: () async {
                final done = await openApproveOrdersSheet(
                  context,
                  orders: [
                    for (final o in d.wait.rows)
                      ApprovableOrder(
                        id: o.id,
                        code: o.code ?? '',
                        customerName: o.customerName ?? '',
                        total: o.total.toDouble(),
                      ),
                  ],
                );
                if (done) refresh();
              },
            )
          else if (d.wait.count > d.wait.rows.length && router != null)
            OmniGroupRow(
              title: 'Xem cả ${d.wait.count} đơn',
              chevron: true,
              onTap: () => router.pushNamed(SalesRoutes.todo),
            ),
        ]),
      );
    }
    if (d.merge.count > 0) {
      out.add(
        section('merge', 'Yêu cầu gộp đơn', d.merge, [
          for (final r in d.merge.rows)
            OmniGroupRow(
              title: r.title,
              subtitle: r.sub,
              chevron: true,
              onTap: () => open(r.orderId),
            ),
        ]),
      );
    }
    if (d.planLate.count > 0) {
      out.add(
        section('plan_late', 'Đợt thu quá hạn', d.planLate, [
          for (final o in d.planLate.rows)
            orderRow(
              o,
              sub: o.planDueOn == null
                  ? o.planName
                  : '${o.planName ?? ''} hạn ${Formatters.dayMonth(o.planDueOn!)}, '
                        '${_late(o.planDueOn!, today)}',
              value: Formatters.money(o.planDue),
            ),
        ]),
      );
    }
    if (d.hold.count > 0) {
      out.add(
        section('hold', 'Giữ hàng quá hạn, chưa cọc', d.hold, [
          for (final o in d.hold.rows) ...[
            orderRow(
              o,
              sub: [
                o.product,
                if (o.holdUntil != null)
                  'giữ đến ${Formatters.dayMonth(o.holdUntil!)}, ${_late(o.holdUntil!, today)}',
              ].whereType<String>().join(', '),
              value: Formatters.money(o.total),
            ),
            if (canWrite)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        key: ValueKey('sales-queue-extend-${o.id}'),
                        onPressed: () async {
                          final ok = await showExtendHoldSheet(
                            context,
                            orderId: o.id,
                            code: o.code ?? '',
                            holdUntil: o.holdUntil,
                            items: [?o.product],
                          );
                          if (ok) refresh();
                        },
                        child: const Text('Gia hạn'),
                      ),
                    ),
                    const SizedBox(width: OmniSpacing.sm),
                    Expanded(
                      child: OutlinedButton(
                        key: ValueKey('sales-queue-release-${o.id}'),
                        onPressed: () async {
                          final ok = await confirmReleaseHold(
                            context,
                            ref,
                            orderId: o.id,
                            code: o.code ?? '',
                            customerName: o.customerName ?? 'Khách',
                            count: 1,
                          );
                          if (ok) refresh();
                        },
                        child: const Text('Nhả hàng'),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ]),
      );
    }
    if (d.owe30.count > 0) {
      out.add(
        section('owe30', 'Nợ quá 30 ngày từ lúc giao', d.owe30, [
          for (final o in d.owe30.rows)
            orderRow(
              o,
              sub: o.deliveredOn == null
                  ? null
                  : 'Giao ${Formatters.dayMonth(o.deliveredOn!)}, '
                        '${_days(o.deliveredOn!, today)} ngày',
              trailing: Text(
                Formatters.money(o.outstanding),
                style: TextStyle(color: danger, fontWeight: FontWeight.w600),
              ),
            ),
        ]),
      );
    }
    if (d.shipSoon.count > 0) {
      out.add(
        section('ship_soon', 'Giao tới hẹn', d.shipSoon, [
          for (final o in d.shipSoon.rows)
            orderRow(
              o,
              sub: o.nextDeliveryOn == null
                  ? null
                  : 'Hẹn ${Formatters.dayMonth(o.nextDeliveryOn!)}, '
                        '${_late(o.nextDeliveryOn!, today)}',
            ),
        ]),
      );
    }
    if (d.warrantyNew + d.warrantyLate > 0) {
      out.add(
        Padding(
          padding: const EdgeInsets.only(bottom: OmniGroupSection.gap),
          child: OmniGroupSection(
            key: const ValueKey('sales-queue-warranty'),
            title: 'Bảo hành cần xử lý · ${d.warrantyNew + d.warrantyLate}',
            children: [
              OmniGroupRow(
                title:
                    '${d.warrantyNew} yêu cầu mới, ${d.warrantyLate} quá hạn',
              ),
            ],
          ),
        ),
      );
    }
    if (d.refund.count > 0) {
      out.add(
        section('refund', 'Phải trả lại khách', d.refund, [
          for (final r in d.refund.rows)
            OmniGroupRow(
              title: r.title,
              subtitle: r.sub == 'cancelled'
                  ? (r.on == null
                        ? 'Đã huỷ'
                        : 'Huỷ ${Formatters.dayMonth(r.on!)}')
                  : 'Thu thừa',
              value: Formatters.money(r.amount),
              onTap: () => open(r.orderId),
            ),
        ]),
      );
    }
    if (d.remind.count > 0) {
      out.add(
        section('remind', 'Nhắc quá hạn', d.remind, [
          for (final r in d.remind.rows)
            OmniGroupRow(
              title: r.title,
              subtitle: r.on == null
                  ? r.sub
                  : '${r.sub ?? ''}, ${_late(r.on!, today)}',
            ),
        ]),
      );
    }
    return out;
  }

  Widget _today(BuildContext context, SalesToday d) {
    return _SalesTodayCard(data: d);
  }
}

class _SalesTodayCard extends ConsumerWidget {
  const _SalesTodayCard({required this.data});

  final SalesToday data;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final d = data;
    final leadsEnabled = ref.watch(
      sessionProvider.select((s) => s.featureEnabled('leads')),
    );
    final danger = OmniColors.dangerTextOf(context);
    final aged = d.aged;
    return OmniGroupSection(
      key: const ValueKey('sales-today-card'),
      title: 'Hôm nay · ${Formatters.date(d.date)}',
      dividerIndent: 16,
      children: [
        if (d.unreadInboxCount != null)
          OmniGroupRow(
            key: const ValueKey('sales-today-inbox'),
            title: 'Hộp thư chưa đọc',
            value: '${d.unreadInboxCount}',
          ),
        OmniGroupRow(
          key: const ValueKey('sales-today-orders'),
          title: 'Đơn mới',
          subtitle: d.ordersToday > 0
              ? Formatters.money(d.ordersTodayAmount)
              : null,
          value: '${d.ordersToday}',
        ),
        OmniGroupRow(
          key: const ValueKey('sales-today-collected'),
          title: 'Đã thu',
          value: Formatters.money(d.collected),
        ),
        OmniGroupRow(title: 'Đã giao', value: '${d.deliveries}'),
        OmniGroupRow(
          title: 'Nhắc khách',
          subtitle: d.reminders.rows.isEmpty
              ? null
              : d.reminders.rows
                    .map((r) => '${r.title}: ${r.sub ?? ''}')
                    .join(' · '),
          value: '${d.reminders.count}',
        ),
        if (leadsEnabled)
          OmniGroupRow(
            key: const ValueKey('sales-today-leads'),
            title: 'Khách tiềm năng mới',
            subtitle: d.leads.rows.isEmpty
                ? null
                : d.leads.rows.map((r) => r.title).join(', '),
            value: '${d.leads.count}',
          ),
        if (d.quotes.count > 0)
          OmniGroupRow(
            title: 'Báo giá chờ khách',
            subtitle: d.quotes.rows.map((r) => r.title).join(', '),
            value: '${d.quotes.count}',
          ),
        if (aged != null && aged.count > 0)
          OmniGroupRow(
            key: const ValueKey('sales-today-aged'),
            title: 'Cây tồn lâu',
            subtitle: [
              if (aged.oldestDays != null) 'Lâu nhất ${aged.oldestDays} ngày',
              if (aged.cost != null) 'vốn ${Formatters.money(aged.cost)}',
            ].join(', '),
            value: '${aged.count}',
          ),
        for (final l in d.lateLots?.rows ?? const <SalesTodayItem>[])
          OmniGroupRow(
            title: 'Lô ${l.title}',
            subtitle: l.on == null ? null : 'Dự kiến ${Formatters.date(l.on)}',
            trailing: Text(
              'trễ ${l.amount ?? 0} ngày',
              style: TextStyle(color: danger, fontWeight: FontWeight.w600),
            ),
          ),
      ],
    );
  }
}

DateTime _date(DateTime d) => DateTime(d.year, d.month, d.day);

/// Số ngày từ [from] tới [to] (theo ngày, bỏ giờ); dương = [from] đã qua.
int _days(DateTime from, DateTime to) =>
    _date(to).difference(_date(from)).inHours ~/ 24;

/// "quá N ngày" / "hôm nay" / "ngày mai" / "còn N ngày".
String _late(DateTime on, DateTime today) {
  final n = _days(on, today);
  if (n > 0) return 'quá $n ngày';
  if (n == 0) return 'hôm nay';
  if (n == -1) return 'ngày mai';
  return 'còn ${-n} ngày';
}
