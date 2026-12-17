import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/search/omni_fold.dart';
import '../../../design/components/components.dart';
import '../../inventory/inventory.dart';
import '../application/quotes_providers.dart';
import '../domain/quote.dart';
import '../routes.dart';
import 'widgets/quote_ui.dart';

/// Danh sách báo giá (artifact Bản Chính app › Báo giá, duyệt 16/12/2026): ô
/// tìm, tab trạng thái có số đếm, khối "Đang chờ khách trả lời" ở tab Tất cả,
/// nút + soạn báo giá (chọn đàn → tấm Bán ở chế độ báo giá).
class QuotesPage extends ConsumerStatefulWidget {
  const QuotesPage({super.key});

  @override
  ConsumerState<QuotesPage> createState() => _QuotesPageState();
}

class _QuotesPageState extends ConsumerState<QuotesPage> {
  /// null = Tất cả.
  QuoteStatus? _tab;

  Future<void> _create() async {
    final units = await pickOrderUnits(context);
    if (units == null || units.isEmpty || !mounted) return;
    final ok = await openSellSheet(
      context,
      units: units,
      title: 'Soạn báo giá',
      quote: true,
    );
    if (ok && mounted) bumpQuotes(ref);
  }

  void _open(String id) => GoRouter.maybeOf(
    context,
  )?.pushNamed(QuotesRoutes.detail, pathParameters: {'quoteId': id});

  @override
  Widget build(BuildContext context) {
    final provider = quotesListProvider(_tab);
    final res = ref.watch(provider);
    final data = res.valueOrNull;
    final rows = data?.rows;
    final stats = ref.watch(quoteStatsProvider).valueOrNull;
    final today = ref.watch(inventoryTodayProvider);
    final perms = ref.watch(inventoryPermsProvider);
    // Soạn báo giá chọn từ tồn kho: cần đọc Kho, không cần quyền giữ hàng.
    final canCreate = ref.watch(quoteAccessProvider).create && perms.read;

    final list = <Widget>[
      SliverToBoxAdapter(
        child: OmniPillFilter(
          key: const ValueKey('quotes-filter'),
          padding: EdgeInsets.zero,
          items: [
            OmniPillFilterItem(
              'Tất cả',
              tally: stats?.counts.values.fold<int>(0, (a, n) => a + n),
            ),
            for (final s in QuoteStatus.values)
              OmniPillFilterItem(s.label, tally: stats?.counts[s]),
          ],
          index: _tab == null ? 0 : _tab!.index + 1,
          onChanged: (i) =>
              setState(() => _tab = i == 0 ? null : QuoteStatus.values[i - 1]),
        ),
      ),
      if (_tab == null && stats != null && (rows?.isNotEmpty ?? false))
        SliverToBoxAdapter(child: _Waiting(stats)),
      ...switch (res) {
        AsyncValue(:final error?) when rows == null => [
          SliverToBoxAdapter(
            child: OmniErrorView(
              error: InvUi.error(error),
              onRetry: () => ref.invalidate(provider),
            ),
          ),
        ],
        _ when rows == null => [
          const SliverToBoxAdapter(child: InvSkeleton(count: 5, height: 64)),
        ],
        _ when rows.isEmpty => [
          SliverToBoxAdapter(
            child: OmniEmptyState(
              compact: true,
              icon: LucideIcons.fileText,
              title: _tab == null
                  ? 'Chưa có báo giá nào'
                  : 'Không có báo giá ${_tab!.label.toLowerCase()}',
              actionLabel: _tab == null && canCreate ? 'Soạn báo giá' : null,
              onAction: _tab == null && canCreate ? _create : null,
            ),
          ),
        ],
        _ => [
          OmniSliverGroup(
            key: const ValueKey('quotes-group'),
            dividerIndent: 16,
            itemCount: rows.length,
            itemBuilder: (context, i) => QuoteListTile(
              quote: rows[i],
              today: today,
              onTap: () => _open(rows[i].id),
            ),
          ),
          if (data!.hasMore)
            SliverToBoxAdapter(
              child: OmniLoadMoreTail(
                key: const ValueKey('quotes-load-more'),
                failed: data.loadFailed,
                onLoad: () => ref.read(provider.notifier).loadMore(),
              ),
            ),
        ],
      },
    ];

    OmniSearchItem<Quote> item(Quote q) => OmniSearchItem<Quote>(
      id: q.id,
      title: q.customerName.isEmpty ? q.no : q.customerName,
      subtitle: [q.no, q.summary].where((s) => s.isNotEmpty).join(' · '),
      trailing: QuoteUi.vnd(q.total),
      icon: LucideIcons.fileText,
      value: q,
      wordStart: true,
    );
    final loaded = rows ?? const <Quote>[];

    return OmniSearchScreen<Quote>(
      id: 'quotes',
      recentCards: true,
      onOpen: (it) => _open(it.id),
      suggestions: () => [for (final q in loaded.take(5)) item(q)],
      local: (text) => [
        OmniSearchGroup('Báo giá', [
          for (final q in loaded)
            if (omniMatchesAny([
              q.no,
              q.customerName,
              ?q.title,
              for (final l in q.lines) ...[l.name, ?l.serial],
            ], text))
              item(q),
        ]),
      ],
      remote: (text) async => [
        OmniSearchGroup('Báo giá khác', [
          for (final q in await searchQuotes(ref, text)) item(q),
        ]),
      ],
      child: Scaffold(
        extendBodyBehindAppBar: true,
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        appBar: OmniAppBar(
          title: 'Báo giá',
          bottom: OmniSearchBottom(
            fieldKey: const ValueKey('quotes-search'),
            hint: 'Tìm khách, mã báo giá, tên ${Vocab.goods}',
            debounce: Duration.zero,
            onChanged: (_) {},
          ),
        ),
        body: OmniFabLayer(
          fab: canCreate
              ? OmniLiquidFab(
                  key: const ValueKey('quotes-create'),
                  tooltip: 'Soạn báo giá',
                  onPressed: (_) => _create(),
                )
              : null,
          body: OmniTopBarOverlap.wrap(
            child: Builder(
              builder: (context) {
                final topInset = OmniTopBarOverlap.of(context);
                return RefreshIndicator(
                  edgeOffset: topInset,
                  onRefresh: () async {
                    bumpQuotes(ref);
                    await ref
                        .read(provider.future)
                        .then((_) {}, onError: (_) {});
                  },
                  child: CustomScrollView(
                    key: const ValueKey('quotes-scroll'),
                    physics: const AlwaysScrollableScrollPhysics(),
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    slivers: [
                      SliverPadding(
                        padding: EdgeInsets.fromLTRB(
                          16,
                          topInset + 4,
                          16,
                          OmniFabLayer.listBottom(context, hasFab: canCreate),
                        ),
                        sliver: SliverMainAxisGroup(
                          slivers: [
                            for (final (i, s) in list.indexed) ...[
                              if (i > 0)
                                const SliverToBoxAdapter(
                                  child: SizedBox(height: OmniGroupSection.gap),
                                ),
                              s,
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// "Đang chờ khách trả lời": tổng tiền báo giá đã gửi + tỉ lệ khách đồng ý.
class _Waiting extends StatelessWidget {
  const _Waiting(this.stats);

  final QuoteStats stats;

  @override
  Widget build(BuildContext context) {
    int of(QuoteStatus s) => stats.counts[s] ?? 0;
    final accepted = of(QuoteStatus.accepted);
    final answered = accepted + of(QuoteStatus.rejected);
    final waiting = stats.waiting;
    return OmniTotalCard(
      key: const ValueKey('quotes-waiting'),
      label: 'Đang chờ khách trả lời',
      amount: waiting == null
          ? '${of(QuoteStatus.sent)} báo giá'
          : QuoteUi.vnd(waiting),
      stats: [
        if (waiting != null)
          OmniTotalStat(value: '${of(QuoteStatus.sent)}', label: 'Đang chờ'),
        OmniTotalStat(value: '$accepted / $answered', label: 'Đồng ý'),
      ],
    );
  }
}
