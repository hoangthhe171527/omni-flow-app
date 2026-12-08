import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/search/omni_fold.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../inventory/inventory.dart';
import '../application/orders_providers.dart';
import '../domain/order_list.dart';
import '../routes.dart';
import 'widgets/order_ui.dart';

/// Danh sách đơn (bản mẫu NWUQNP "Danh sách đơn"; artifact Bán hàng Đợt 2 ›
/// App): ô tìm, thanh chọn Cần thu · Cần giao · Tất cả (câu 30), dòng "Còn
/// phải thu — số", đơn gom theo thời gian, nút + tạo đơn (chọn đàn → tấm Bán).
/// Mỗi dòng MỘT số: còn phải thu; thu đủ rồi thì tổng đơn + "Đã thu đủ". Nhãn
/// là bước đơn một trục; đơn huỷ gạch ngang, không cộng vào tổng nhóm.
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
    final ok = await openSellSheet(context, units: units, title: 'Tạo đơn');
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
        // Lọc viên thuốc như Nhắn tin (duyệt 04/12/2026): số đỏ = cần xử lý.
        child: OmniPillFilter(
          key: const ValueKey('orders-filter'),
          padding: EdgeInsets.zero,
          items: [
            OmniPillFilterItem(OrderListFilter.due.label, count: due?.awaiting),
            OmniPillFilterItem(
              OrderListFilter.values[1].label,
              count: due?.toDeliver,
            ),
            for (final f in OrderListFilter.values.skip(2))
              OmniPillFilterItem(f.label),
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
            amount: OrderUi.vnd(due.outstanding),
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
                  OrderUi.vnd(
                    group.fold<double>(
                      0,
                      // Đơn huỷ không cộng (artifact: "Huỷ gạch, không cộng nhóm").
                      (s, o) => o.cancelled
                          ? s
                          : s + (o.remaining > 0 ? o.remaining : o.value),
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
      trailing: OrderUi.vnd(o.value),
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
          'Thu một phần ${OrderUi.vnd(partial)}, chưa thu ${OrderUi.vnd(unpaid)}',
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

  /// "5 cây: KAWAI BL-71, …" → "5 cây"; "2 dòng: Lên dây đàn, …" → "2 dòng".
  /// Tên hàng tự do (đơn cũ) giữ nguyên.
  static String? _unitCount(String product) {
    final p = product.trim();
    if (p.isEmpty) return null;
    final m = RegExp(r'^(\d+ (?:cây|dòng))\b').firstMatch(p);
    return m?.group(1) ?? p;
  }

  /// Dòng phụ (artifact): "mã · n cây" (chưa xong hết: "x/y cây") · "hẹn
  /// dd/MM" / "giao dd/MM"; đơn huỷ: "mã · giữ cọc X ₫".
  static String subtitleOf(OrderRow o) {
    if (o.cancelled) {
      return [
        o.code,
        if (o.kept > 0) 'giữ cọc ${OrderUi.vnd(o.kept)}',
      ].join(' · ');
    }
    final u = o.units;
    final String? units = u == null || u.total == 0
        ? _unitCount(o.product)
        : o.status.shipped || u.done >= u.total
        ? '${u.total} ${Vocab.unit}'
        : '${u.done}/${u.total} ${Vocab.unit}';
    final String? when = o.status.shipped
        ? (o.deliveredOn == null ? null : 'giao ${OrderUi.dm(o.deliveredOn!)}')
        : (o.deliverOn == null ? null : 'hẹn ${OrderUi.dm(o.deliverOn!)}');
    return [o.code, ?units, ?when].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final o = order;
    final router = GoRouter.maybeOf(context);
    final money = o.remaining > 0 ? o.remaining : o.value;
    // Hoàn tất (đã giao + thu đủ, server tự suy): tổng + "Đã thu đủ" xanh lá,
    // không nhãn bước. Còn lại: nhãn bước đơn một trục.
    final Widget status = o.status == OrderStatus.completed
        ? Text(
            OrderPayStatus.paid.label,
            style: OmniType.caption.copyWith(
              fontWeight: FontWeight.w600,
              color: OmniTone.success.of(context).$1,
            ),
          )
        : OrderUi.stageLabel(o.stage);

    return OmniMoneyRow(
      key: ValueKey('order-row-${o.id}'),
      title: o.customerName.isEmpty ? o.code : o.customerName,
      amount: OrderUi.vnd(money),
      struck: o.cancelled,
      // Không cắt ngày hẹn / số cây (Chuẩn Mobile UI): mã dài thì xuống dòng.
      subtitleMaxLines: 2,
      subtitle: Text(subtitleOf(o)),
      status: status,
      onTap: router == null
          ? null
          : () => router.pushNamed(
              OrdersRoutes.detail,
              pathParameters: {'orderId': o.id},
            ),
    );
  }
}
