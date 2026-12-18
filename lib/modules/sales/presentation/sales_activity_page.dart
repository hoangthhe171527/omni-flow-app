import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/nav/shell_bar_inset.dart';
import '../../../core/utils/formatters.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../orders/orders.dart';
import '../../quotes/routes.dart';
import '../../warranty/routes.dart';
import '../application/sales_calendar_providers.dart';
import '../domain/sales_calendar.dart';
import '../routes.dart';

/// Kỳ đang chọn ở Hoạt động (mặc định 7 ngày).
final salesActivityFilterProvider =
    StateProvider.autoDispose<SalesActivityFilter>(
      (ref) => const SalesActivityFilter(),
    );

/// Hoạt động (Bản Chính 6C, artifact app `bh/hoat-dong`): dòng thời gian theo
/// ngày gộp nhật ký ghi tay với sự kiện máy ghi — tạo đơn, thu / hoàn tiền,
/// báo giá, bảo hành (`GET /sales/activities`, con trỏ). Chạm dòng mở đơn,
/// báo giá hoặc yêu cầu.
class SalesActivityScreen extends ConsumerWidget {
  const SalesActivityScreen({super.key});

  static const _periods = [
    ('1', 'Hôm nay'),
    ('7', '7 ngày'),
    ('30', '30 ngày'),
    ('all', 'Tất cả'),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final f = ref.watch(salesActivityFilterProvider);
    final res = ref.watch(salesActivityProvider(f));
    final data = res.valueOrNull;

    final List<Widget> slivers = switch (res) {
      AsyncValue(:final error?) when data == null => [
        SliverToBoxAdapter(
          child: OmniErrorView(
            key: const ValueKey('sales-activity-error'),
            error: error,
            onRetry: () => ref.invalidate(salesActivityProvider(f)),
          ),
        ),
      ],
      _ when data == null => [
        const SliverToBoxAdapter(
          child: OmniSkeletonList(count: 6, height: 60, inline: true),
        ),
      ],
      _ => _content(context, ref, data, f),
    };

    return Scaffold(
      appBar: OmniAppBar(
        title: 'Hoạt động',
        tabs: OmniPageTabs.of(context, SalesRoutes.activities),
        bottom: OmniPillFilter(
          key: const ValueKey('sales-activity-periods'),
          semanticsLabel: 'Khoảng ngày',
          index: _periods.indexWhere((p) => p.$1 == f.period),
          items: [for (final p in _periods) OmniPillFilterItem(p.$2)],
          onChanged: (i) =>
              ref.read(salesActivityFilterProvider.notifier).state =
                  SalesActivityFilter(period: _periods[i].$1, type: f.type),
        ),
      ),
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(salesActivityProvider(f).future),
        child: CustomScrollView(
          key: const ValueKey('sales-activity-scroll'),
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
    CursorList<SalesActivityRow> data,
    SalesActivityFilter f,
  ) {
    if (data.rows.isEmpty) {
      return const [
        SliverToBoxAdapter(
          child: OmniEmptyState(
            key: ValueKey('sales-activity-empty'),
            compact: true,
            icon: LucideIcons.history,
            title: 'Không có hoạt động nào',
          ),
        ),
      ];
    }
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final days = <(DateTime, List<SalesActivityRow>)>[];
    for (final r in data.rows) {
      final d = DateTime(r.at.year, r.at.month, r.at.day);
      if (days.isNotEmpty && days.last.$1 == d) {
        days.last.$2.add(r);
      } else {
        days.add((d, [r]));
      }
    }
    String label(DateTime d) {
      final n = today.difference(d).inDays;
      return n == 0
          ? 'Hôm nay'
          : n == 1
          ? 'Hôm qua'
          : Formatters.date(d);
    }

    return [
      for (final (i, (d, rows)) in days.indexed) ...[
        SliverToBoxAdapter(
          child: SizedBox(
            height: i == 0 ? OmniSpacing.xs : OmniGroupSection.gap,
          ),
        ),
        OmniSliverGroup(
          key: ValueKey('sales-activity-day-${Formatters.date(d)}'),
          // Ngày cuối có thể còn dòng ở trang sau: chỉ đếm ngày đã tải đủ.
          title: i < days.length - 1 || !data.hasMore
              ? '${label(d)} · ${rows.length}'
              : label(d),
          dividerIndent: 16,
          itemCount: rows.length,
          itemBuilder: (context, j) => _row(context, rows[j]),
        ),
      ],
      if (data.hasMore)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(top: OmniSpacing.lg),
            child: Center(
              child: OutlinedButton(
                key: const ValueKey('sales-activity-more'),
                onPressed: data.loadingMore
                    ? null
                    : () => ref
                          .read(salesActivityProvider(f).notifier)
                          .loadMore(),
                child: const Text('Tải thêm'),
              ),
            ),
          ),
        ),
    ];
  }

  Widget _row(BuildContext context, SalesActivityRow r) {
    final router = GoRouter.maybeOf(context);
    final time = r.timed
        ? '${r.at.hour.toString().padLeft(2, '0')}:${r.at.minute.toString().padLeft(2, '0')}'
        : null;
    final money =
        r.amount != null &&
            r.amount! > 0 &&
            const {'payment', 'refund', 'quote'}.contains(r.source)
        ? Formatters.money(r.amount!)
        : null;
    final sub = [
      ?time,
      r.type.label,
      ?r.customerName,
      if (r.source == 'order') ?r.product,
      if (r.source == 'warranty') ?r.unitLabel,
      ?r.byName,
    ].join(' · ');
    VoidCallback? onTap;
    if (router != null) {
      if (r.source == 'quote' && r.quoteId != null) {
        onTap = () => router.pushNamed(
          QuotesRoutes.detail,
          pathParameters: {'quoteId': r.quoteId!},
        );
      } else if (r.source == 'warranty' && r.claimId != null) {
        onTap = () => router.pushNamed(
          WarrantyRoutes.claim,
          pathParameters: {'claimId': r.claimId!},
        );
      } else if (r.orderId != null) {
        onTap = () => router.pushNamed(
          OrdersRoutes.detail,
          pathParameters: {'orderId': r.orderId!},
        );
      }
    }
    return OmniMoneyRow(
      key: ValueKey('sales-activity-row-${r.key}'),
      title: r.title,
      amount: money,
      subtitle: Text(sub),
      subtitleMaxLines: 2,
      onTap: onTap,
    );
  }
}
