import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/search/omni_fold.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../../security/session/session_controller.dart';
import '../../inventory/inventory.dart';
import '../application/orders_providers.dart';
import '../domain/order_list.dart';
import '../domain/order_merge.dart';
import '../routes.dart';
import 'widgets/approve_orders_sheet.dart';
import 'widgets/merge_orders_sheet.dart';
import 'widgets/merge_request_sheet.dart';
import 'widgets/order_ui.dart';
import 'widgets/orders_select_bar.dart';

/// Danh sách đơn (artifact Bản Chính app › Đơn hàng, duyệt 16/12/2026): ô tìm,
/// tab theo trạng thái (server đếm), nút lọc (thanh toán, ngày), đơn gom theo
/// ngày. Dòng: khách · tổng đơn, dưới là mã · hàng, cảnh báo của đơn chờ duyệt,
/// còn thu, hết hạn giữ. Người có quyền duyệt: nút đáy "Duyệt N đơn" ở tab Chờ
/// duyệt. ⋮: chọn nhiều đơn để duyệt hoặc gộp, yêu cầu gộp đang chờ. Nút + tạo
/// đơn.
class OrdersPage extends ConsumerStatefulWidget {
  const OrdersPage({super.key});

  @override
  ConsumerState<OrdersPage> createState() => _OrdersPageState();
}

class _OrdersPageState extends ConsumerState<OrdersPage> {
  OrderListFilter _tab = OrderListFilter.live;
  OrderPayStatus? _pay;
  OrderWhen? _when;
  OrderCustomerTier? _tier;
  bool _holdExpanded = true;
  bool _holdShowAll = false;

  /// Chọn nhiều đơn còn mở để duyệt hoặc gộp.
  bool _selecting = false;
  final _picked = <String>{};
  bool _opening = false;

  OrderListQuery get _query =>
      (filter: _tab, q: '', pay: _pay, when: _when, tier: _tier);

  List<OrderRow> get _loaded =>
      ref.read(ordersListProvider(_query)).valueOrNull?.rows ?? const [];

  void _create() => openCreateOrder(context, ref);

  Future<void> _filters() async {
    final r = await showOmniFilterSheet(
      context: context,
      title: 'Lọc đơn',
      groups: [
        OmniFilterGroup(
          id: 'tier',
          title: 'Loại khách',
          options: [
            for (final t in OrderCustomerTier.values)
              OmniFilterOption(t.name, t.label),
          ],
        ),
        OmniFilterGroup(
          id: 'pay',
          title: 'Thanh toán',
          options: [
            for (final p in OrderPayStatus.values)
              OmniFilterOption(p.name, p.label),
          ],
        ),
        OmniFilterGroup(
          id: 'when',
          title: 'Ngày chốt',
          options: [
            for (final w in OrderWhen.values) OmniFilterOption(w.name, w.label),
          ],
        ),
      ],
      initial: {
        if (_tier case final t?) 'tier': {t.name},
        if (_pay case final p?) 'pay': {p.name},
        if (_when case final w?) 'when': {w.name},
      },
    );
    if (r == null || !mounted) return;
    setState(() {
      _tier = OrderCustomerTier.values.asNameMap()[r['tier']?.firstOrNull];
      _pay = OrderPayStatus.values.asNameMap()[r['pay']?.firstOrNull];
      _when = OrderWhen.values.asNameMap()[r['when']?.firstOrNull];
    });
  }

  void _startSelect([String? id]) => setState(() {
    _selecting = true;
    if (id != null) _picked.add(id);
  });

  void _exitSelect() => setState(() {
    _selecting = false;
    _picked.clear();
  });

  Future<void> _approve(List<OrderRow> orders) async {
    final done = await openApproveOrdersSheet(
      context,
      orders: [for (final o in orders) o.approvable],
    );
    if (done && mounted) _exitSelect();
  }

  Future<void> _merge(List<OrderRow> orders) async {
    final done = await openMergeOrdersSheet(
      context,
      orderIds: [for (final o in orders) o.id],
      customerName: orders.first.customerName,
    );
    if (done && mounted) _exitSelect();
  }

  /// Gộp được khi cùng khách, chưa đơn nào giao; người lập và người bán do tấm
  /// gộp kiểm (máy chủ trả lý do từng đơn).
  static bool _mergeable(List<OrderRow> orders) =>
      orders.length >= MergeRule.min &&
      orders.length <= MergeRule.max &&
      orders.first.customerId != null &&
      orders.every(
        (o) =>
            o.status.open &&
            o.batchesDelivered == 0 &&
            o.customerId == orders.first.customerId,
      );

  Future<void> _mergeRequests(List<MergeRequest> requests) async {
    var id = requests.first.id;
    if (requests.length > 1) {
      final r = await showInvOptions<String>(
        context: context,
        title: 'Yêu cầu gộp',
        options: [
          for (final q in requests)
            (q.id, '${q.customerName} · ${q.orderCodes.join(', ')}'),
        ],
      );
      if (r?.value case final picked?) {
        id = picked;
      } else {
        return;
      }
    }
    if (mounted) await openMergeRequestSheet(context, id);
  }

  /// Duyệt mọi đơn đang chờ: một lượt máy chủ nhận tối đa 50 đơn.
  Future<void> _approveWaiting() async {
    if (_opening) return;
    setState(() => _opening = true);
    try {
      final waiting = await waitingOrders(ref);
      if (!mounted) return;
      if (waiting.isEmpty) {
        InvUi.toast(context, 'Không còn đơn nào chờ duyệt.');
        bumpOrders(ref);
        return;
      }
      await _approve(waiting);
    } catch (e) {
      if (mounted) InvUi.toast(context, InvUi.error(e));
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  Future<void> _more(
    BuildContext btn,
    int waiting,
    List<MergeRequest> merges,
  ) async {
    final box = btn.findRenderObject() as RenderBox?;
    if (box == null) return;
    final pick = await showOmniAnchoredMenu<String>(
      context: context,
      anchor: box.localToGlobal(Offset.zero) & box.size,
      menuKey: const ValueKey('orders-more-menu'),
      semanticsLabel: 'Thêm',
      builder: (menu) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OmniAnchoredMenuItem(
            key: const ValueKey('orders-select'),
            icon: LucideIcons.squareCheckBig,
            label: 'Chọn nhiều đơn',
            onTap: () => Navigator.of(menu).pop('select'),
          ),
          if (waiting > 0)
            OmniAnchoredMenuItem(
              key: const ValueKey('orders-approve-waiting'),
              icon: LucideIcons.circleCheck,
              label: 'Duyệt $waiting đơn đang chờ',
              onTap: () => Navigator.of(menu).pop('approve'),
            ),
          if (merges.isNotEmpty)
            OmniAnchoredMenuItem(
              key: const ValueKey('orders-merge-requests'),
              icon: LucideIcons.combine,
              label: 'Yêu cầu gộp · ${merges.length}',
              onTap: () => Navigator.of(menu).pop('merges'),
            ),
        ],
      ),
    );
    if (!mounted) return;
    switch (pick) {
      case 'select':
        _startSelect();
      case 'approve':
        await _approveWaiting();
      case 'merges':
        await _mergeRequests(merges);
    }
  }

  @override
  Widget build(BuildContext context) {
    final query = _query;
    final res = ref.watch(ordersListProvider(query));
    final countsQuery = (pay: _pay, when: _when, tier: _tier);
    final counts = ref.watch(orderTabCountsProvider(countsQuery)).valueOrNull;
    final summary = ref.watch(ordersSummaryProvider(countsQuery)).valueOrNull;
    final overdueHolds =
        ref.watch(ordersOverdueHoldProvider).valueOrNull ?? const <OrderRow>[];
    final perms = ref.watch(inventoryPermsProvider);
    final canApprove = ref.watch(canApproveOrdersProvider);
    final canWrite = ref.watch(accessProvider).can('orders.write');
    final canPick = canApprove || canWrite;
    final merges = canPick
        ? ref.watch(pendingMergesProvider(null)).valueOrNull ??
              const <MergeRequest>[]
        : const <MergeRequest>[];
    final today = ref.watch(inventoryTodayProvider);
    final listState = res.valueOrNull;
    final rows = listState?.rows;
    final filterCount =
        (_pay == null ? 0 : 1) +
        (_when == null ? 0 : 1) +
        (_tier == null ? 0 : 1);
    final filtered = filterCount > 0;

    // Mỗi phần tử là một SLIVER: nhóm đơn dựng lười (rà soát kiến trúc
    // 27/11/2026) — tới 100 đơn không còn dựng cùng lúc trong một Column.
    final List<Widget> list = [
      if (!_selecting && overdueHolds.isNotEmpty)
        SliverToBoxAdapter(
          child: _OverdueHoldCard(
            orders: overdueHolds,
            today: today,
            expanded: _holdExpanded,
            showAll: _holdShowAll,
            onToggleExpand: () =>
                setState(() => _holdExpanded = !_holdExpanded),
            onToggleShowAll: () => setState(() => _holdShowAll = !_holdShowAll),
            onOpenOrder: (id) => GoRouter.maybeOf(
              context,
            )?.pushNamed(OrdersRoutes.detail, pathParameters: {'orderId': id}),
          ),
        ),
      if (!_selecting && summary != null)
        SliverToBoxAdapter(
          child: _OrderSummaryStrip(
            summary: summary,
            onPickTab: (t) => setState(() => _tab = t),
          ),
        ),
      if (!_selecting)
        SliverToBoxAdapter(
          child: OmniPillFilter(
            key: const ValueKey('orders-filter'),
            padding: EdgeInsets.zero,
            leading: OmniFilterLeadPill(
              key: const ValueKey('orders-filter-open'),
              count: filterCount,
              onTap: _filters,
            ),
            items: [
              for (final f in OrderListFilter.values)
                // Số đỏ = cần xử lý: chỉ đơn chờ duyệt, với người duyệt được.
                f == OrderListFilter.wait && canApprove
                    ? OmniPillFilterItem(f.label, count: counts?[f])
                    : OmniPillFilterItem(f.label, tally: counts?[f]),
            ],
            index: _tab.index,
            onChanged: (i) => setState(() => _tab = OrderListFilter.values[i]),
          ),
        ),
      if (!_selecting && filtered)
        SliverToBoxAdapter(
          child: OmniActiveFilterRow(
            padding: EdgeInsets.zero,
            filters: [
              if (_tier case final t?)
                (
                  label: 'Loại khách: ${t.label}',
                  key: const ValueKey('orders-active-tier'),
                  onRemove: () => setState(() => _tier = null),
                ),
              if (_pay case final p?)
                (
                  label: p.label,
                  key: const ValueKey('orders-active-pay'),
                  onRemove: () => setState(() => _pay = null),
                ),
              if (_when case final w?)
                (
                  label: w.label,
                  key: const ValueKey('orders-active-when'),
                  onRemove: () => setState(() => _when = null),
                ),
            ],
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
          SliverToBoxAdapter(
            child: OmniEmptyState(
              compact: true,
              icon: LucideIcons.receiptText,
              title: 'Không có đơn nào',
              actionLabel: filtered ? 'Bỏ lọc' : null,
              onAction: filtered
                  ? () => setState(() {
                      _tier = null;
                      _pay = null;
                      _when = null;
                    })
                  : null,
            ),
          ),
        ],
        _ => [
          for (final (day, group) in _byDay(rows))
            OmniSliverGroup(
              key: ValueKey('orders-group-${day ?? 'khac'}'),
              title: day == null
                  ? 'Chưa có ngày'
                  : DateUtils.isSameDay(day, today)
                  ? 'Hôm nay'
                  : OrderUi.dmy(day),
              dividerIndent: _selecting ? 54 : 16,
              itemCount: group.length,
              itemBuilder: (context, i) => _row(group[i], today, canPick),
            ),
          if (listState!.hasMore)
            SliverToBoxAdapter(
              child: OmniLoadMoreTail(
                key: const ValueKey('orders-load-more'),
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
      trailing: OrderUi.vnd(o.total),
      icon: LucideIcons.receipt,
      value: o,
      wordStart: true,
    );
    bool hit(OrderRow o, String q) =>
        omniMatchesAny([o.customerName, o.code, o.product], q);
    final loaded = rows ?? const <OrderRow>[];
    final waiting = counts?[OrderListFilter.wait] ?? 0;

    final picked = [
      for (final o in loaded)
        if (_picked.contains(o.id)) o,
    ];
    final dock = _selecting
        ? _selectDock(picked, canApprove: canApprove, canWrite: canWrite)
        : canApprove && _tab == OrderListFilter.wait && loaded.isNotEmpty
        ? OmniBottomDock(
            key: const ValueKey('orders-dock'),
            action: FilledButton(
              key: const ValueKey('orders-approve'),
              onPressed: _opening
                  ? null
                  : filtered || waiting == 0
                  ? () => _approve(loaded.take(50).toList())
                  : _approveWaiting,
              child: Text(
                'Duyệt ${filtered || waiting == 0 ? loaded.take(50).length : waiting} đơn',
              ),
            ),
          )
        : null;

    return PopScope(
      canPop: !_selecting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _selecting) _exitSelect();
      },
      child: OmniSearchScreen<OrderRow>(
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
        remote: (q) async => [
          OmniSearchGroup('Đơn khác', [
            for (final o in await searchOrders(ref, q)) item(o),
          ]),
        ],
        child: _scaffold(
          context,
          perms,
          list,
          query,
          dock: dock,
          more: canPick && !_selecting
              ? Builder(
                  builder: (btn) => IconButton(
                    key: const ValueKey('orders-more'),
                    tooltip: 'Thêm',
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints.tightFor(
                      width: 44,
                      height: 44,
                    ),
                    onPressed: () => _more(btn, waiting, merges),
                    icon: OmniMoreIcon(
                      vertical: true,
                      size: OmniIconSize.md,
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                )
              : null,
        ),
      ),
    );
  }

  /// Đơn gom theo ngày chốt, ngày mới trước; giữ thứ tự server trong ngày.
  static List<(DateTime?, List<OrderRow>)> _byDay(List<OrderRow> rows) {
    final days = <DateTime?, List<OrderRow>>{};
    for (final o in rows) {
      final at = o.createdAt;
      (days[at == null ? null : DateTime(at.year, at.month, at.day)] ??= [])
          .add(o);
    }
    final keys = days.keys.toList()
      ..sort(
        (a, b) => a == null
            ? 1
            : b == null
            ? -1
            : b.compareTo(a),
      );
    return [for (final k in keys) (k, days[k]!)];
  }

  /// Đáy khi chọn nhiều: Duyệt các đơn chờ duyệt đang chọn, Gộp khi cùng khách.
  OmniBottomDock _selectDock(
    List<OrderRow> picked, {
    required bool canApprove,
    required bool canWrite,
  }) {
    final waiting = [
      for (final o in picked)
        if (o.waiting) o,
    ];
    final mergeable = _mergeable(picked);
    final approve = canApprove && (waiting.isNotEmpty || !canWrite);
    final merge = Text(
      canApprove ? 'Gộp ${picked.length} đơn' : 'Yêu cầu gộp',
      maxLines: 1,
    );
    void onMerge() => _merge(picked);
    return OmniBottomDock(
      key: const ValueKey('orders-dock'),
      title: '${picked.length} đơn',
      subtitle: picked.isEmpty
          ? null
          : canWrite && picked.length > 1 && !mergeable
          ? 'Chỉ gộp đơn chưa giao của cùng khách'
          : OrderUi.vnd(picked.fold<double>(0, (s, o) => s + o.total)),
      extra: [
        if (approve && mergeable && canWrite)
          OutlinedButton(
            key: const ValueKey('orders-merge'),
            onPressed: onMerge,
            child: merge,
          ),
      ],
      action: approve
          ? FilledButton(
              key: const ValueKey('orders-approve'),
              onPressed: waiting.isEmpty ? null : () => _approve(waiting),
              child: Text(
                waiting.length > 1
                    ? 'Duyệt ${waiting.length} đơn'
                    : 'Duyệt đơn',
                maxLines: 1,
              ),
            )
          : FilledButton(
              key: const ValueKey('orders-merge'),
              onPressed: mergeable ? onMerge : null,
              child: picked.isEmpty
                  ? const Text('Gộp đơn', maxLines: 1)
                  : merge,
            ),
    );
  }

  Widget _row(OrderRow o, DateTime today, bool canPick) {
    final on = _picked.contains(o.id);
    final locked = _selecting && !o.status.open;
    return OrderListTile(
      order: o,
      today: today,
      picked: _selecting ? on : null,
      locked: locked,
      onTap: locked
          ? null
          : _selecting
          ? () => setState(() {
              if (!_picked.remove(o.id)) _picked.add(o.id);
            })
          : () => GoRouter.maybeOf(context)?.pushNamed(
              OrdersRoutes.detail,
              pathParameters: {'orderId': o.id},
            ),
      onLongPress: canPick && !_selecting && o.status.open
          ? () => _startSelect(o.id)
          : null,
    );
  }

  PreferredSizeWidget _selectBar() {
    final loaded = [
      for (final o in _loaded)
        if (o.status.open) o,
    ];
    final all =
        loaded.isNotEmpty && loaded.every((o) => _picked.contains(o.id));
    return OrdersSelectBar(
      count: _picked.length,
      all: all,
      onExit: _exitSelect,
      onToggleAll: () => setState(() {
        if (all) {
          _picked.clear();
        } else {
          // Một lượt duyệt tối đa 50 đơn.
          _picked.addAll([for (final o in loaded.take(50)) o.id]);
        }
      }),
    );
  }

  Widget _scaffold(
    BuildContext context,
    InventoryPerms perms,
    List<Widget> list,
    OrderListQuery query, {
    OmniBottomDock? dock,
    Widget? more,
  }) {
    // Tạo đơn = bán cây trong kho: cần quyền bán (`orders.write` +
    // `inventory.reserve`), như nút Bán ở Tồn kho. Nút đáy "Duyệt" chiếm chỗ.
    final fab = perms.sell && dock == null;
    return Scaffold(
      extendBodyBehindAppBar: true,
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: _selecting
          ? _selectBar()
          : OmniAppBar(
              title: 'Đơn hàng',
              tabs: OmniPageTabs.of(context, OrdersRoutes.list),
              bottom: OmniSearchBottom(
                fieldKey: const ValueKey('orders-search'),
                hint: 'Tìm khách, mã đơn',
                debounce: Duration.zero,
                onChanged: (_) {},
                trailing: more,
              ),
            ),
      // Nút + kính qua OmniFabLayer (rà soát 12/11): một chỗ tính phần đáy bị
      // thanh kính + vùng an toàn che, không cộng tay.
      body: OmniFabLayer(
        fab: fab
            ? OmniLiquidFab(
                key: const ValueKey('orders-create'),
                tooltip: 'Tạo đơn',
                onPressed: (_) => _create(),
              )
            : null,
        body: OmniDockLayer(
          dock: dock,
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
                          dock == null
                              ? OmniFabLayer.listBottom(context, hasFab: fab)
                              : OmniDockLayer.listBottom(context),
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
      ),
    );
  }
}

/// Một dòng đơn: khách · tổng đơn; dưới là mã · hàng, cảnh báo (đơn chờ
/// duyệt), còn thu, hết hạn giữ; nhãn bước đơn. Đơn huỷ / đã gộp gạch ngang.
class OrderListTile extends StatelessWidget {
  const OrderListTile({
    super.key,
    required this.order,
    required this.today,
    this.picked,
    this.locked = false,
    this.onTap,
    this.onLongPress,
  });

  final OrderRow order;
  final DateTime today;

  /// null = không ở chế độ chọn nhiều.
  final bool? picked;

  /// Đang chọn nhiều nhưng đơn này không chọn được (đã giao, huỷ, gộp).
  final bool locked;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final o = order;
    final warn = TextStyle(color: OmniColors.warningTextOf(context));
    final hold = o.holdUntil;
    final lateHold =
        hold != null &&
        o.status.open &&
        hold.isBefore(DateTime(today.year, today.month, today.day));
    return OmniMoneyRow(
      key: ValueKey('order-row-${o.id}'),
      leading: switch (picked) {
        final on? => Opacity(
          opacity: locked ? .4 : 1,
          child: OmniCheckMark(checked: on),
        ),
        null => null,
      },
      title: o.customerName.isEmpty ? o.code : o.customerName,
      amount: OrderUi.vnd(o.mergedSnapshot?.total ?? o.total),
      struck: o.dead,
      // Không cắt số tiền, ngày (Chuẩn Mobile UI): tên hàng dài xuống dòng.
      subtitleMaxLines: 5,
      subtitle: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: [
                o.code,
                if (o.customerTier != null) o.customerTier!.label,
                o.product.trim(),
              ].where((s) => s.isNotEmpty).join(' · '),
            ),
            if (o.waiting && o.flags.isNotEmpty)
              TextSpan(text: '\n${orderFlagLabels(o.flags)}', style: warn),
            if (!o.waiting && o.remaining > 0)
              TextSpan(
                text: '\nCòn thu ${OrderUi.vnd(o.remaining)}',
                style: warn,
              ),
            if (!o.dead && o.batches > 0)
              TextSpan(
                text: '\nĐã giao ${o.batchesDelivered}/${o.batches} đợt',
              ),
            if (o.settlement case final s? when s.owed > 0)
              TextSpan(
                text: '\nPhải trả lại khách ${OrderUi.vnd(s.owed)}',
                style: TextStyle(color: OmniColors.dangerTextOf(context)),
              )
            else if (o.settlement case final s? when s.kept > 0)
              TextSpan(text: '\nGiữ cọc ${OrderUi.vnd(s.kept)}'),
            if (lateHold)
              TextSpan(
                text: '\nHết hạn giữ ${OrderUi.dm(hold)}',
                style: TextStyle(color: OmniColors.dangerTextOf(context)),
              ),
          ],
        ),
      ),
      status: OrderUi.stageLabel(o.stage),
      semanticsLabel: switch (picked) {
        _? when locked => '${o.code}, không chọn được',
        final on? => '${on ? 'Bỏ chọn' : 'Chọn'} ${o.code}',
        null => null,
      },
      onTap: onTap,
      onLongPress: onLongPress,
    );
  }
}

/// Khối cảnh báo gom các đơn giữ hàng quá hạn chưa cọc (artifact Nhóm 2).
class _OverdueHoldCard extends StatelessWidget {
  const _OverdueHoldCard({
    required this.orders,
    required this.today,
    required this.expanded,
    required this.showAll,
    required this.onToggleExpand,
    required this.onToggleShowAll,
    required this.onOpenOrder,
  });

  final List<OrderRow> orders;
  final DateTime today;
  final bool expanded;
  final bool showAll;
  final VoidCallback onToggleExpand;
  final VoidCallback onToggleShowAll;
  final ValueChanged<String> onOpenOrder;

  @override
  Widget build(BuildContext context) {
    final warn = OmniColors.warningTextOf(context);
    final warnBg = OmniTone.warning.of(context).$2;
    final day0 = DateTime(today.year, today.month, today.day);
    final shown = showAll ? orders : orders.take(2).toList();
    return Container(
      key: const ValueKey('orders-overdue-hold'),
      decoration: BoxDecoration(
        color: warnBg,
        borderRadius: BorderRadius.circular(OmniRadius.lg),
        border: Border.all(color: warn.withValues(alpha: 0.35), width: 0.5),
      ),
      padding: const EdgeInsets.fromLTRB(
        OmniSpacing.md,
        OmniSpacing.xs,
        OmniSpacing.xs,
        OmniSpacing.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                LucideIcons.triangleAlert,
                size: OmniIconSize.sm,
                color: warn,
              ),
              const SizedBox(width: OmniSpacing.xs),
              Expanded(
                child: Text(
                  'Giữ hàng quá hạn · ${orders.length} đơn',
                  style: OmniType.bodySm.copyWith(
                    color: warn,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              TextButton(
                key: const ValueKey('orders-overdue-toggle'),
                style: TextButton.styleFrom(
                  minimumSize: const Size(44, 44),
                  padding: const EdgeInsets.symmetric(
                    horizontal: OmniSpacing.sm,
                  ),
                ),
                onPressed: onToggleExpand,
                child: Text(expanded ? 'Thu gọn' : 'Mở xem'),
              ),
            ],
          ),
          if (expanded) ...[
            for (final o in shown)
              InkWell(
                onTap: () => onOpenOrder(o.id),
                borderRadius: BorderRadius.circular(OmniRadius.sm),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: OmniSpacing.xs,
                    horizontal: OmniSpacing.xs,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              o.customerName.isEmpty ? o.code : o.customerName,
                              style: OmniType.bodySm.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            Text(
                              '${o.code} · ${OrderUi.vnd(o.total)}',
                              style: OmniType.caption.copyWith(
                                color: Theme.of(
                                  context,
                                ).colorScheme.onSurfaceVariant,
                                fontFeatures: OmniType.tabular,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: OmniSpacing.sm),
                      if (o.createdAt != null)
                        OmniStatusLabel(
                          label:
                              'Giữ ${day0.difference(DateTime(o.createdAt!.year, o.createdAt!.month, o.createdAt!.day)).inDays} ngày',
                          tone: OmniTone.warning,
                        ),
                    ],
                  ),
                ),
              ),
            if (orders.length > 2)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  style: TextButton.styleFrom(
                    minimumSize: const Size(44, 44),
                    padding: const EdgeInsets.symmetric(
                      horizontal: OmniSpacing.xs,
                    ),
                  ),
                  onPressed: onToggleShowAll,
                  child: Text(
                    showAll
                        ? 'Thu gọn danh sách'
                        : 'Xem thêm ${orders.length - 2} đơn',
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

/// Dải tóm tắt 2×2 ở đầu màn Đơn hàng (`orders-summary-strip`, artifact Nhóm 2).
class _OrderSummaryStrip extends StatelessWidget {
  const _OrderSummaryStrip({required this.summary, required this.onPickTab});

  final OrderSummaryData summary;
  final ValueChanged<OrderListFilter> onPickTab;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final wait = summary.tabCounts[OrderListFilter.wait] ?? 0;
    final live = summary.tabCounts[OrderListFilter.live] ?? 0;
    final divider = BorderSide(color: scheme.outlineVariant, width: 0.5);

    Widget cell({
      required String label,
      required String value,
      String? sub,
      Color? valueColor,
      VoidCallback? onTap,
      Border? border,
    }) => Expanded(
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: OmniSpacing.md,
            vertical: OmniSpacing.sm,
          ),
          decoration: BoxDecoration(border: border),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: OmniType.caption.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 2),
              Text(
                value,
                style: OmniType.bodyStrong.copyWith(
                  color: valueColor ?? scheme.onSurface,
                  fontFeatures: OmniType.tabular,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              if (sub != null)
                Text(
                  sub,
                  style: OmniType.caption.copyWith(
                    color: scheme.onSurfaceVariant,
                    fontFeatures: OmniType.tabular,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
            ],
          ),
        ),
      ),
    );

    return Container(
      key: const ValueKey('orders-summary-strip'),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(OmniRadius.lg),
        border: Border.all(color: scheme.outlineVariant, width: 0.5),
      ),
      child: Column(
        children: [
          Row(
            children: [
              cell(
                label: 'Chờ duyệt',
                value: '$wait',
                valueColor: wait > 0 ? OmniColors.warningTextOf(context) : null,
                onTap: () => onPickTab(OrderListFilter.wait),
                border: Border(right: divider, bottom: divider),
              ),
              cell(
                label: 'Chưa hoàn thành',
                value: '$live',
                sub: OrderUi.vnd(summary.grandTotal),
                onTap: () => onPickTab(OrderListFilter.live),
                border: Border(bottom: divider),
              ),
            ],
          ),
          Row(
            children: [
              cell(
                label: 'Đã thu',
                value: OrderUi.vnd(summary.totalPaid),
                valueColor: OmniColors.successTextOf(context),
                border: Border(right: divider),
              ),
              cell(
                label: 'Còn phải thu',
                value: OrderUi.vnd(summary.outstanding),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
