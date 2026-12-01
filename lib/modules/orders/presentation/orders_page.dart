import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/search/omni_fold.dart';
import '../../../core/utils/formatters.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../inventory/inventory.dart';
import '../application/orders_providers.dart';
import '../domain/order_list.dart';
import '../routes.dart';

/// Danh sách đơn (bản mẫu NWUQNP "Danh sách đơn"): ô tìm, lọc Cần thu / Đang
/// xử lý / Tất cả, dòng "Còn phải thu — số", đơn gom theo thời gian, nút +
/// tạo đơn (chọn đàn → tấm Bán).
class OrdersPage extends ConsumerStatefulWidget {
  const OrdersPage({super.key});

  @override
  ConsumerState<OrdersPage> createState() => _OrdersPageState();
}

class _OrdersPageState extends ConsumerState<OrdersPage> {
  OrderListFilter _filter = OrderListFilter.due;

  Future<void> _create() async {
    final units = await pickOrderUnits(context);
    if (units == null || units.isEmpty || !mounted) return;
    final ok = await openSellSheet(
      context,
      units: units,
      title: 'Tạo đơn',
      // Kho mới: tạo đơn qua `/orders/from-units` như web, không giữ hàng rời.
      khoMoi: ref.read(khoMoiOnProvider),
    );
    if (ok) bumpOrders(ref);
  }

  @override
  Widget build(BuildContext context) {
    final query = (filter: _filter, q: '');
    final res = ref.watch(ordersListProvider(query));
    final due = ref.watch(ordersDueProvider).valueOrNull;
    final perms = ref.watch(inventoryPermsProvider);
    final now = ref.watch(inventoryTodayProvider);
    final weekStart = DateTime(
      now.year,
      now.month,
      now.day,
    ).subtract(Duration(days: now.weekday - 1));

    final listState = res.valueOrNull;
    final rows = listState?.rows;
    // Mỗi phần tử là một SLIVER: nhóm đơn dựng lười (rà soát kiến trúc
    // 27/11/2026) — tới 100 đơn không còn dựng cùng lúc trong một Column.
    final List<Widget> list = [
      SliverToBoxAdapter(
        child: OmniSegmented(
          labels: const ['Cần thu', 'Đang xử lý', 'Tất cả'],
          counts: [
            if (due == null || due.awaiting == 0) null else due.awaiting,
            null,
            null,
          ],
          index: OrderListFilter.values.indexOf(_filter),
          onChanged: (i) => setState(() => _filter = OrderListFilter.values[i]),
        ),
      ),
      // Khối tổng (spec phong cách iOS §3.1): số tiền là số lớn nhất màn.
      if (due != null && due.outstanding > 0)
        SliverToBoxAdapter(
          child: OmniTotalCard(
            key: const ValueKey('orders-due'),
            label: 'Còn phải thu',
            trailingLabel: due.awaiting > 0 ? '${due.awaiting} đơn' : null,
            amount: Formatters.vnd(due.outstanding),
            // Lớp premium (duyệt 25/11): vòng tỉ lệ cạnh số — thu một phần /
            // chưa thu, màu khớp nhãn trạng thái của dòng, không chú thích.
            aside: _filter == OrderListFilter.due && rows != null
                ? _DueRing(rows: rows)
                : null,
          ),
        ),
      ...switch (res) {
        AsyncValue(:final error?) when rows == null => [
          SliverToBoxAdapter(
            child: OmniErrorView(
              error: InvUi.error(error),
              onRetry: () => ref.invalidate(ordersListProvider(query)),
            ),
          ),
        ],
        _ when rows == null => [
          const SliverToBoxAdapter(child: InvSkeleton(count: 5, height: 64)),
        ],
        _ when rows.isEmpty && !listState!.hasMore => [
          const SliverToBoxAdapter(
            child: OmniEmptyState(
              compact: true,
              icon: LucideIcons.fileText,
              title: 'Không có đơn nào',
            ),
          ),
        ],
        _ => [
          for (final (title, group) in [
            (
              'Tuần này',
              [
                for (final o in rows)
                  if (o.createdAt != null && !o.createdAt!.isBefore(weekStart))
                    o,
              ],
            ),
            (
              'Trước đó',
              [
                for (final o in rows)
                  if (o.createdAt == null || o.createdAt!.isBefore(weekStart))
                    o,
              ],
            ),
          ])
            if (group.isNotEmpty)
              OmniSliverGroup(
                key: ValueKey('orders-group-$title'),
                title: title,
                // Tổng tiền đầu nhóm (lớp premium): liếc là biết nhóm bao nhiêu.
                trailingTitle: _GroupSum(
                  Formatters.vnd(
                    group.fold<double>(
                      0,
                      (s, o) => s + (o.remaining > 0 ? o.remaining : o.value),
                    ),
                  ),
                ),
                dividerIndent: 16,
                itemCount: group.length,
                itemBuilder: (context, i) => _OrderRowTile(order: group[i]),
              ),
          if (listState!.hasMore)
            SliverToBoxAdapter(
              child: _LoadMoreTail(
                failed: listState.loadFailed,
                onLoad: () =>
                    ref.read(ordersListProvider(query).notifier).loadMore(),
              ),
            ),
        ],
      },
    ];

    // Thanh tìm chung (01/12/2026): lọc không dấu tại chỗ trên đơn đã tải
    // (khách, mã, sản phẩm) + hỏi máy chủ cho đơn cũ ở mọi trạng thái.
    OmniSearchItem<OrderRow> item(OrderRow o) => OmniSearchItem<OrderRow>(
      id: o.id,
      title: o.customerName.isEmpty ? o.code : o.customerName,
      subtitle: [o.code, o.product].where((s) => s.isNotEmpty).join(' · '),
      trailing: Formatters.vnd(o.value),
      icon: LucideIcons.receipt,
      value: o,
      wordStart: true,
    );
    bool hit(OrderRow o, String q) =>
        omniMatchesAny([o.customerName, o.code, o.product], q);
    final loaded = rows ?? const <OrderRow>[];

    return OmniSearchScreen<OrderRow>(
      id: 'orders',
      recentCards: true,
      onOpen: (it) => context.pushNamed(
        OrdersRoutes.detail,
        pathParameters: {'orderId': it.id},
      ),
      suggestions: () => [for (final o in loaded.take(5)) item(o)],
      local: (q) => [
        OmniSearchGroup('Đơn', [
          for (final o in loaded)
            if (hit(o, q)) item(o),
        ]),
      ],
      remote: (q) async {
        final provider = ordersListProvider((
          filter: OrderListFilter.all,
          q: q.trim(),
        ));
        // Giữ provider tự huỷ sống tới khi có kết quả.
        final sub = ref.listenManual(provider, (_, _) {});
        try {
          final found = await ref.read(provider.future);
          return [
            OmniSearchGroup('Đơn khác', [for (final o in found.rows) item(o)]),
          ];
        } finally {
          sub.close();
        }
      },
      child: _scaffold(context, perms, list, query),
    );
  }

  Widget _scaffold(
    BuildContext context,
    InventoryPerms perms,
    List<Widget> list,
    OrderListQuery query,
  ) {
    return Scaffold(
      extendBodyBehindAppBar: true,
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: OmniAppBar(
        title: 'Đơn hàng',
        bottom: OmniSearchBottom(
          fieldKey: const ValueKey('orders-search'),
          hint: 'Tìm khách, mã đơn',
          debounce: Duration.zero,
          onChanged: (_) {},
        ),
      ),
      // Nút + kính qua OmniFabLayer (rà soát 12/11): một chỗ tính phần đáy bị
      // thanh kính + vùng an toàn che, không cộng tay.
      body: OmniFabLayer(
        // Tạo đơn = bán cây trong kho: cần quyền bán (`orders.write` +
        // `inventory.reserve`), như nút Bán ở Tồn kho.
        fab: perms.sell
            ? OmniLiquidFab(
                key: const ValueKey('orders-create'),
                tooltip: 'Tạo đơn',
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
                  bumpOrders(ref);
                  await ref
                      .read(ordersListProvider(query).future)
                      .then((_) {}, onError: (_) {});
                },
                child: CustomScrollView(
                  key: const ValueKey('orders-scroll'),
                  physics: const AlwaysScrollableScrollPhysics(),
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  slivers: [
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(
                        16,
                        topInset + 4,
                        16,
                        OmniFabLayer.listBottom(context, hasFab: perms.sell),
                      ),
                      sliver: SliverMainAxisGroup(
                        slivers: [
                          for (var i = 0; i < list.length; i++) ...[
                            if (i > 0)
                              const SliverToBoxAdapter(
                                child: SizedBox(height: OmniGroupSection.gap),
                              ),
                            list[i],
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
    );
  }
}

/// Cuối danh sách khi server còn đơn: dựng tới đâu (sliver lười — chỉ khi đã
/// cuộn gần cuối) thì tự tải trang sau. Lượt trước hỏng thì thành nút "Thử
/// lại" thay vì tự gọi lại mãi.
class _LoadMoreTail extends StatefulWidget {
  const _LoadMoreTail({required this.failed, required this.onLoad});

  final bool failed;
  final VoidCallback onLoad;

  @override
  State<_LoadMoreTail> createState() => _LoadMoreTailState();
}

class _LoadMoreTailState extends State<_LoadMoreTail> {
  @override
  void initState() {
    super.initState();
    _autoLoad();
  }

  @override
  void didUpdateWidget(_LoadMoreTail old) {
    super.didUpdateWidget(old);
    _autoLoad();
  }

  void _autoLoad() {
    if (widget.failed) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onLoad();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      key: const ValueKey('orders-load-more'),
      padding: const EdgeInsets.symmetric(vertical: OmniSpacing.lg),
      child: Center(
        child: widget.failed
            ? TextButton(onPressed: widget.onLoad, child: const Text('Thử lại'))
            : const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator.adaptive(strokeWidth: 2),
              ),
      ),
    );
  }
}

class _DueRing extends StatelessWidget {
  const _DueRing({required this.rows});
  final List<OrderRow> rows;

  @override
  Widget build(BuildContext context) {
    double sum(OrderPayStatus st) => rows.fold<double>(
      0,
      (s, o) => s + (!o.cancelled && o.payStatus == st ? o.remaining : 0),
    );
    final partial = sum(OrderPayStatus.partial);
    final unpaid = sum(OrderPayStatus.unpaid);
    if (partial + unpaid <= 0) return const SizedBox.shrink();
    return OmniSplitRing(
      key: const ValueKey('orders-due-ring'),
      parts: [
        (partial, OmniTone.info.of(context).$1),
        (unpaid, OmniTone.warning.of(context).$1),
      ],
      semanticsLabel:
          'Thu một phần ${Formatters.vnd(partial)}, chưa thu ${Formatters.vnd(unpaid)}',
    );
  }
}

class _GroupSum extends StatelessWidget {
  const _GroupSum(this.text);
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

class _OrderRowTile extends StatelessWidget {
  const _OrderRowTile({required this.order});
  final OrderRow order;

  /// "5 cây: KAWAI BL-71, …" → "5 cây". Tên hàng tự do (đơn cũ) giữ nguyên.
  static String? _unitCount(String product) {
    final p = product.trim();
    if (p.isEmpty) return null;
    final m = RegExp(r'^(\d+ cây)\b').firstMatch(p);
    return m?.group(1) ?? p;
  }

  @override
  Widget build(BuildContext context) {
    final o = order;
    final router = GoRouter.maybeOf(context);
    final money = o.remaining > 0 ? o.remaining : o.value;
    final (label, tone) = o.cancelled
        ? (o.status.label, OmniTone.neutral)
        // Hoàn tất = đã giao + thu đủ (server tự suy, API #184).
        : o.status == OrderStatus.completed
        ? (o.status.label, OmniTone.success)
        : switch (o.payStatus) {
            OrderPayStatus.unpaid => (o.payStatus.label, OmniTone.warning),
            // Còn tiền phải thu → vàng như "Chưa thu" (duyệt 26/11/2026).
            OrderPayStatus.partial => (o.payStatus.label, OmniTone.warning),
            OrderPayStatus.paid => (o.payStatus.label, OmniTone.success),
          };

    return OmniMoneyRow(
      key: ValueKey('order-row-${o.id}'),
      title: o.customerName.isEmpty ? o.code : o.customerName,
      amount: Formatters.vnd(money),
      // Dòng phụ chỉ "mã · n cây" (spec §3.1): danh sách model ở màn chi tiết.
      subtitle: Text([o.code, ?_unitCount(o.product)].join(' · ')),
      status: OmniStatusLabel(label: label, tone: tone),
      onTap: router == null
          ? null
          : () => router.pushNamed(
              OrdersRoutes.detail,
              pathParameters: {'orderId': o.id},
            ),
    );
  }
}
