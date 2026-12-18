import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/nav/shell_bar_inset.dart';
import '../../../core/utils/formatters.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../../security/session/session_controller.dart';
import '../../customers/routes.dart';
import '../../orders/orders.dart';
import '../../warranty/routes.dart';
import '../application/sales_calendar_providers.dart';
import '../data/sales_api.dart';
import '../domain/sales_calendar.dart';

/// Nguồn đang chọn ở Lịch nhắc; null = tất cả.
final salesCalendarKindProvider = StateProvider.autoDispose<SalesCalendarKind?>(
  (ref) => null,
);

/// Lịch nhắc (Bản Chính 6C, artifact app `bh/lich-nhac`): thu tiền, giao hàng,
/// giữ hàng, bảo hành và nhắc tay trong một danh sách Quá hạn / Hôm nay / Sắp
/// tới (`GET /sales/calendar`, con trỏ). Chạm dòng mở đúng đơn / yêu cầu /
/// khách; tại dòng: gia hạn giữ hàng, xong nhắc tay của mình.
class SalesCalendarScreen extends ConsumerWidget {
  const SalesCalendarScreen({super.key});

  static const _groups = [
    ('late', 'Quá hạn'),
    ('today', 'Hôm nay'),
    ('soon', 'Sắp tới'),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final kind = ref.watch(salesCalendarKindProvider);
    final res = ref.watch(salesCalendarProvider(kind));
    final data = res.valueOrNull;
    final counts = data?.counts ?? const <String, int>{};
    final kinds = [null, ...SalesCalendarKind.values];

    final List<Widget> slivers = switch (res) {
      AsyncValue(:final error?) when data == null => [
        SliverToBoxAdapter(
          child: OmniErrorView(
            key: const ValueKey('sales-calendar-error'),
            error: error,
            onRetry: () => ref.invalidate(salesCalendarProvider(kind)),
          ),
        ),
      ],
      _ when data == null => [
        const SliverToBoxAdapter(
          child: OmniSkeletonList(count: 6, height: 60, inline: true),
        ),
      ],
      _ => _content(context, ref, data, kind),
    };

    return Scaffold(
      appBar: OmniAppBar(
        title: 'Lịch nhắc',
        bottom: OmniPillFilter(
          key: const ValueKey('sales-calendar-kinds'),
          semanticsLabel: 'Loại việc',
          index: kinds.indexOf(kind),
          items: [
            for (final k in kinds)
              OmniPillFilterItem(
                k?.label ?? 'Tất cả',
                count: counts[k?.code ?? 'all'],
              ),
          ],
          onChanged: (i) =>
              ref.read(salesCalendarKindProvider.notifier).state = kinds[i],
        ),
      ),
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(salesCalendarProvider(kind).future),
        child: CustomScrollView(
          key: const ValueKey('sales-calendar-scroll'),
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                OmniSpacing.lg,
                OmniSpacing.sm,
                OmniSpacing.lg,
                ShellBarInset.coveredBottom(context) + OmniSpacing.xxl,
              ),
              sliver: SliverMainAxisGroup(slivers: slivers),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _content(
    BuildContext context,
    WidgetRef ref,
    CursorList<SalesCalendarRow> data,
    SalesCalendarKind? kind,
  ) {
    if (data.rows.isEmpty) {
      return const [
        SliverToBoxAdapter(
          child: OmniEmptyState(
            key: ValueKey('sales-calendar-empty'),
            compact: true,
            icon: LucideIcons.calendarCheck,
            title: 'Không có việc nào cần nhắc',
          ),
        ),
      ];
    }
    final today = data.date ?? DateTime.now();
    final day = DateTime(today.year, today.month, today.day);
    String groupOf(SalesCalendarRow r) {
      final d = DateTime(r.on.year, r.on.month, r.on.day);
      return d.isBefore(day) ? 'late' : (d == day ? 'today' : 'soon');
    }

    final out = <Widget>[];
    final present = {for (final r in data.rows) groupOf(r)};
    for (final (i, (g, label)) in _groups.indexed) {
      final rows = data.rows.where((r) => groupOf(r) == g).toList();
      if (rows.isEmpty) continue;
      // Nhóm đã tải đủ khi không còn trang sau hoặc đã có dòng của nhóm sau
      // (dòng sắp theo ngày): chỉ khi đó mới cộng "Cần thu", không cộng một trang.
      final complete =
          !data.hasMore ||
          _groups.skip(i + 1).any((n) => present.contains(n.$1));
      final money = complete
          ? rows.fold<int>(
              0,
              (s, r) =>
                  s + (r.kind == SalesCalendarKind.thu ? (r.amount ?? 0) : 0),
            )
          : 0;
      out
        ..add(
          SliverToBoxAdapter(
            child: SizedBox(
              height: out.isEmpty ? OmniSpacing.xs : OmniGroupSection.gap,
            ),
          ),
        )
        ..add(
          OmniSliverGroup(
            key: ValueKey('sales-calendar-$g'),
            // Tổng nhóm lấy từ API (mọi trang), không đếm trang đã tải.
            title: '$label · ${data.counts[g] ?? rows.length}',
            trailingTitle: money > 0
                ? Text(
                    'Cần thu ${Formatters.money(money)}',
                    style: OmniType.caption.copyWith(
                      fontWeight: FontWeight.w600,
                      fontFeatures: OmniType.tabular,
                    ),
                  )
                : null,
            dividerIndent: 16,
            itemCount: rows.length,
            itemBuilder: (context, i) => _row(context, ref, rows[i], day, kind),
          ),
        );
    }
    if (data.hasMore) {
      out.add(
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(top: OmniSpacing.lg),
            child: Center(
              child: OutlinedButton(
                key: const ValueKey('sales-calendar-more'),
                onPressed: data.loadingMore
                    ? null
                    : () => ref
                          .read(salesCalendarProvider(kind).notifier)
                          .loadMore(),
                child: const Text('Tải thêm'),
              ),
            ),
          ),
        ),
      );
    }
    return out;
  }

  Widget _row(
    BuildContext context,
    WidgetRef ref,
    SalesCalendarRow r,
    DateTime today,
    SalesCalendarKind? kind,
  ) {
    final router = GoRouter.maybeOf(context);
    final danger = OmniColors.dangerTextOf(context);
    final d = DateTime(r.on.year, r.on.month, r.on.day);
    final n = d.difference(today).inDays;
    final when = n == 0
        ? 'hôm nay'
        : n == 1
        ? 'ngày mai'
        : n < 0
        ? 'trễ ${-n} ngày'
        : 'còn $n ngày';
    final sub = [
      r.ref,
      if (r.kind == SalesCalendarKind.giao && r.waitsStock) 'chờ lô về',
      if (r.kind == SalesCalendarKind.giu) 'chưa cọc',
      if (r.kind == SalesCalendarKind.tay && r.time != null) r.time!,
    ].where((s) => s.isNotEmpty).join(' · ');
    final me = ref.watch(sessionProvider.select((s) => s.user?.id));
    final canSell = ref.watch(
      sessionProvider.select((s) => s.policy.can('orders.write')),
    );

    Widget? status;
    if (r.kind == SalesCalendarKind.giu && canSell && r.orderId != null) {
      status = OutlinedButton(
        key: ValueKey('sales-calendar-extend-${r.key}'),
        onPressed: () async {
          final ok = await showExtendHoldSheet(
            context,
            orderId: r.orderId!,
            code: r.orderCode ?? '',
            holdUntil: r.on,
            items: [?r.product],
          );
          if (ok) ref.invalidate(salesCalendarProvider(kind));
        },
        style: _pill,
        child: const Text('Gia hạn'),
      );
    } else if (r.kind == SalesCalendarKind.tay && me != null && r.rep == me) {
      // Nhắc tay chỉ chủ nhắc làm được (API theo người tạo).
      status = OutlinedButton(
        key: ValueKey('sales-calendar-done-${r.key}'),
        onPressed: () => _done(context, ref, r, kind),
        style: _pill,
        child: const Text('Xong'),
      );
    }

    return OmniMoneyRow(
      key: ValueKey('sales-calendar-row-${r.key}'),
      title: r.label,
      amount: r.amount != null && r.amount! > 0
          ? Formatters.money(r.amount!)
          : null,
      subtitle: Text.rich(
        TextSpan(
          text: sub.isEmpty ? '' : '$sub · ',
          children: [
            TextSpan(
              text: '${Formatters.date(r.on)}, $when',
              style: n < 0 ? TextStyle(color: danger) : null,
            ),
          ],
        ),
      ),
      subtitleMaxLines: 2,
      status: status,
      onTap: router == null ? null : () => _open(router, r),
    );
  }

  static final _pill = OutlinedButton.styleFrom(
    minimumSize: const Size(0, 36),
    padding: const EdgeInsets.symmetric(horizontal: 16),
    shape: const StadiumBorder(),
  );

  void _open(GoRouter router, SalesCalendarRow r) {
    if (r.kind == SalesCalendarKind.bh) {
      router.pushNamed(WarrantyRoutes.claim, pathParameters: {'claimId': r.id});
    } else if (r.orderId != null) {
      router.pushNamed(
        OrdersRoutes.detail,
        pathParameters: {'orderId': r.orderId!},
      );
    } else if (r.customerId != null) {
      router.pushNamed(
        CustomerRoutes.detail,
        pathParameters: {'customerId': r.customerId!},
      );
    }
  }

  Future<void> _done(
    BuildContext context,
    WidgetRef ref,
    SalesCalendarRow r,
    SalesCalendarKind? kind,
  ) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      await ref.read(salesApiProvider).completeReminder(r.id);
      ref.invalidate(salesCalendarProvider(kind));
      messenger?.showSnackBar(const SnackBar(content: Text('Đã xong nhắc')));
    } catch (_) {
      messenger?.showSnackBar(
        const SnackBar(content: Text('Không đánh dấu xong được, thử lại.')),
      );
    }
  }
}
