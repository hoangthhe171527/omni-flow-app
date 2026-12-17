import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/search/omni_fold.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../inventory/inventory.dart';
import '../application/orders_providers.dart';
import '../domain/order_list.dart';
import '../routes.dart';
import 'widgets/approve_orders_sheet.dart';
import 'widgets/order_ui.dart';
import 'widgets/orders_select_bar.dart';

/// Danh sách đơn (artifact Bản Chính app › Đơn hàng, duyệt 16/12/2026): ô tìm,
/// tab theo trạng thái (server đếm), nút lọc (thanh toán, ngày), đơn gom theo
/// ngày. Dòng: khách · tổng đơn, dưới là mã · hàng, cảnh báo của đơn chờ duyệt,
/// còn thu, hết hạn giữ. Người có quyền duyệt: nút đáy "Duyệt N đơn" ở tab Chờ
/// duyệt, ⋮ chọn nhiều đơn. Nút + tạo đơn (chọn đàn → tấm Bán).
class OrdersPage extends ConsumerStatefulWidget {
  const OrdersPage({super.key});

  @override
  ConsumerState<OrdersPage> createState() => _OrdersPageState();
}

class _OrdersPageState extends ConsumerState<OrdersPage> {
  OrderListFilter _tab = OrderListFilter.live;
  OrderPayStatus? _pay;
  OrderWhen? _when;

  /// Chọn nhiều đơn để duyệt: chỉ trong tab Chờ duyệt.
  bool _selecting = false;
  final _picked = <String>{};
  bool _opening = false;

  OrderListQuery get _query => (filter: _tab, q: '', pay: _pay, when: _when);

  List<OrderRow> get _loaded =>
      ref.read(ordersListProvider(_query)).valueOrNull?.rows ?? const [];

  Future<void> _create() async {
    final units = await pickOrderUnits(context);
    if (units == null || units.isEmpty || !mounted) return;
    final ok = await openSellSheet(context, units: units, title: 'Tạo đơn');
    if (ok) bumpOrders(ref);
  }

  Future<void> _filters() async {
    final r = await showOmniFilterSheet(
      context: context,
      title: 'Lọc đơn',
      groups: [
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
        if (_pay case final p?) 'pay': {p.name},
        if (_when case final w?) 'when': {w.name},
      },
    );
    if (r == null || !mounted) return;
    setState(() {
      _pay = OrderPayStatus.values.asNameMap()[r['pay']?.firstOrNull];
      _when = OrderWhen.values.asNameMap()[r['when']?.firstOrNull];
    });
  }

  void _startSelect([String? id]) => setState(() {
    _tab = OrderListFilter.wait;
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

  Future<void> _more(BuildContext btn, int waiting) async {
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
        ],
      ),
    );
    if (!mounted) return;
    switch (pick) {
      case 'select':
        _startSelect();
      case 'approve':
        await _approveWaiting();
    }
  }

  @override
  Widget build(BuildContext context) {
    final query = _query;
    final res = ref.watch(ordersListProvider(query));
    final counts = ref
        .watch(orderTabCountsProvider((pay: _pay, when: _when)))
        .valueOrNull;
    final perms = ref.watch(inventoryPermsProvider);
    final canApprove = ref.watch(canApproveOrdersProvider);
    final today = ref.watch(inventoryTodayProvider);
    final listState = res.valueOrNull;
    final rows = listState?.rows;
    final filtered = _pay != null || _when != null;

    // Mỗi phần tử là một SLIVER: nhóm đơn dựng lười (rà soát kiến trúc
    // 27/11/2026) — tới 100 đơn không còn dựng cùng lúc trong một Column.
    final List<Widget> list = [
      if (!_selecting)
        SliverToBoxAdapter(
          child: OmniPillFilter(
            key: const ValueKey('orders-filter'),
            padding: EdgeInsets.zero,
            leading: OmniFilterLeadPill(
              key: const ValueKey('orders-filter-open'),
              count: (_pay == null ? 0 : 1) + (_when == null ? 0 : 1),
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
              itemBuilder: (context, i) => _row(group[i], today, canApprove),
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
        ? OmniBottomDock(
            key: const ValueKey('orders-dock'),
            title: '${picked.length} đơn',
            subtitle: picked.isEmpty
                ? null
                : OrderUi.vnd(picked.fold<double>(0, (s, o) => s + o.total)),
            action: FilledButton(
              key: const ValueKey('orders-approve'),
              onPressed: picked.isEmpty ? null : () => _approve(picked),
              child: const Text('Duyệt đơn', maxLines: 1),
            ),
          )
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
          more: canApprove && !_selecting
              ? Builder(
                  builder: (btn) => IconButton(
                    key: const ValueKey('orders-more'),
                    tooltip: 'Thêm',
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints.tightFor(
                      width: 44,
                      height: 44,
                    ),
                    onPressed: () => _more(btn, waiting),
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

  Widget _row(OrderRow o, DateTime today, bool canApprove) {
    final on = _picked.contains(o.id);
    return OrderListTile(
      order: o,
      today: today,
      picked: _selecting ? on : null,
      onTap: _selecting
          ? () => setState(() {
              if (!_picked.remove(o.id)) _picked.add(o.id);
            })
          : () => GoRouter.maybeOf(context)?.pushNamed(
              OrdersRoutes.detail,
              pathParameters: {'orderId': o.id},
            ),
      onLongPress: canApprove && !_selecting && o.waiting
          ? () => _startSelect(o.id)
          : null,
    );
  }

  PreferredSizeWidget _selectBar() {
    final loaded = _loaded;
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
    this.onTap,
    this.onLongPress,
  });

  final OrderRow order;
  final DateTime today;

  /// null = không ở chế độ chọn nhiều.
  final bool? picked;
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
        final on? => OmniCheckMark(checked: on),
        null => null,
      },
      title: o.customerName.isEmpty ? o.code : o.customerName,
      amount: OrderUi.vnd(o.total),
      struck: o.dead,
      // Không cắt số tiền, ngày (Chuẩn Mobile UI): tên hàng dài xuống dòng.
      subtitleMaxLines: 5,
      subtitle: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: [
                o.code,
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
            if (o.kept > 0) TextSpan(text: '\nGiữ cọc ${OrderUi.vnd(o.kept)}'),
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
        final on? => '${on ? 'Bỏ chọn' : 'Chọn'} ${o.code}',
        null => null,
      },
      onTap: onTap,
      onLongPress: onLongPress,
    );
  }
}
