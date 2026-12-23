import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/nav/shell_bar_inset.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../orders/routes.dart';
import '../application/inventory_providers.dart';
import '../application/kho_catalog_providers.dart';
import '../application/kho_providers.dart';
import '../domain/inventory_format.dart';
import '../domain/kho_models.dart';
import '../domain/kho_report_models.dart';
import '../domain/kho_reports.dart';
import '../routes.dart';
import 'kho_new_goods_forms.dart';
import 'widgets/inventory_ui.dart';
import 'widgets/kho_catalog_ui.dart';
import 'widgets/kho_ui.dart';
import 'widgets/kho_report_ui.dart';

/// Một model hàng mới (KHO-3, artifact kho-ng-item; `GET /kho/items/{id}`):
/// Còn bán + vốn BQ (`kho.cost`) · Tồn · Đã giữ cho đơn · Sắp về; giá lẻ ·
/// sỉ; Dành bán lẻ (Đợt 3a, sửa: `kho.write`); tồn theo kho; đơn đang giữ;
/// Lịch sử nhập xuất (10 dòng) + Thẻ kho. ⋯: Sửa model · Xoá model
/// (`kho.adjust`). Khay: Sửa (`kho.adjust`) · Nhập thêm (`kho.write`).
class KhoNewGoodsItemPage extends ConsumerWidget {
  const KhoNewGoodsItemPage({super.key, required this.itemId});

  final String itemId;

  Future<void> _edit(BuildContext context, KhoItem item) async {
    final r = await openKhoItemEdit(context, item);
    if (r == KhoItemEditResult.deleted && context.mounted) {
      Navigator.of(context).maybePop();
    }
  }

  /// "Xoá model" (artifact kho-confirm-del): hỏi lại nêu model + hệ quả,
  /// xoá rồi về danh sách. Chỉ khi tồn 0 và không giữ cho đơn (API cùng
  /// điều kiện, 422 `id` ngược lại).
  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    KhoItem item,
  ) async {
    final ok = await showOmniConfirm(
      context: context,
      title: 'Xoá model ${item.fullName}?',
      message: 'Không khôi phục được.',
      confirmLabel: 'Xoá model',
      destructive: true,
    );
    if (!ok || !context.mounted) return;
    try {
      await ref.read(khoCatalogActionsProvider).deleteItem(item.id);
      if (!context.mounted) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      await Navigator.of(context).maybePop();
      showOmniToast(
        null,
        'Đã xoá model ${item.fullName}',
        messenger: messenger,
      );
    } on Object catch (e) {
      if (context.mounted) InvUi.toast(context, InvUi.error(e));
    }
  }

  Future<void> _more(
    BuildContext context,
    WidgetRef ref,
    BuildContext anchor,
    KhoItem item,
  ) async {
    final canDelete = item.qty == 0 && item.held == 0;
    final pick = await showKhoMenu(
      anchor,
      [
        khoMenuEntry('edit', LucideIcons.pencil, 'Sửa model'),
        khoMenuEntry(
          'delete',
          LucideIcons.trash2,
          'Xoá model',
          destructive: canDelete,
          enabled: canDelete,
          note: canDelete ? null : 'còn tồn',
        ),
      ],
      menuKey: const Key('kho-item-more-menu'),
      label: 'Thao tác model',
    );
    if (!context.mounted) return;
    switch (pick) {
      case 'edit':
        await _edit(context, item);
      case 'delete':
        await _delete(context, ref, item);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final perms = ref.watch(khoPermsProvider);
    final res = ref.watch(khoItemProvider(itemId));
    final d = res.valueOrNull;
    final item = d?.item;
    final meta = ref.watch(khoMetaProvider).valueOrNull ?? const KhoMeta();

    // Header sạch (duyệt 09/12/2026): ⋮ ở thẻ đầu hàng.
    final Widget? more = item != null && perms.adjust
        ? KhoMoreButton(
            key: const ValueKey('kho-item-more'),
            onOpen: (anchor) => _more(context, ref, anchor, item),
          )
        : null;

    final List<Widget> body = switch (res) {
      AsyncValue(:final error?) when d == null => [
        OmniErrorView(
          error: error,
          onRetry: () => ref.invalidate(khoItemProvider(itemId)),
        ),
      ],
      _ when d == null => [const InvSkeleton(count: 4, height: 64)],
      _ => _content(context, ref, d, meta, perms, more),
    };

    final dock = item == null || (!perms.adjust && !perms.write)
        ? null
        : OmniBottomDock(
            key: const ValueKey('kho-item-dock'),
            action: Row(
              children: [
                if (perms.adjust)
                  Expanded(
                    child: OutlinedButton(
                      key: const ValueKey('kho-item-edit'),
                      onPressed: () => _edit(context, item),
                      child: const Text('Sửa', maxLines: 1),
                    ),
                  ),
                if (perms.adjust && perms.write)
                  const SizedBox(width: OmniSpacing.sm),
                if (perms.write)
                  Expanded(
                    child: FilledButton(
                      key: const ValueKey('kho-item-receive'),
                      onPressed: () => openKhoNewGoodsForm(context, item: item),
                      child: const Text('Nhập thêm', maxLines: 1),
                    ),
                  ),
              ],
            ),
          );

    return Scaffold(
      appBar: OmniAppBar(
        title: item == null
            ? 'Hàng mới'
            : [item.brand, item.model].where((s) => s.isNotEmpty).join(' '),
        subtitle: item == null
            ? null
            : [
                if (item.code.isNotEmpty) item.code,
                if (item.color.isNotEmpty) item.color,
                ?meta.kindName(item.kindId),
              ].join(' · '),
        fallbackBack: () =>
            GoRouter.maybeOf(context)?.goNamed(InventoryRoutes.khoNewGoods),
      ),
      body: OmniDockLayer(
        dock: dock,
        body: RefreshIndicator(
          onRefresh: () => ref.refresh(khoItemProvider(itemId).future),
          child: ListView(
            key: const ValueKey('kho-item-list'),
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
    KhoItemDetail d,
    KhoMeta meta,
    KhoPerms perms,
    Widget? more,
  ) {
    final i = d.item;
    final dot3a = ref.watch(khoDot3aProvider);
    final history = khoItemHistory(d.ledger);
    final stock = [
      for (final s in i.stock)
        if (s.qty > 0 || s.held > 0) s,
    ];
    final router = GoRouter.maybeOf(context);
    return [
      OmniTotalCard(
        key: const ValueKey('kho-item-hero'),
        more: more,
        label: 'Còn bán',
        trailingLabel: perms.cost && i.avgCost != null
            ? 'vốn BQ ${KhoUi.vnd(i.avgCost)}'
            : null,
        amount: KhoUi.pieces(i.available),
        stats: [
          OmniTotalStat(value: InventoryFormat.number(i.qty), label: 'Tồn'),
          OmniTotalStat(
            value: InventoryFormat.number(i.held),
            label: 'Đã giữ cho đơn',
          ),
          OmniTotalStat(
            value: InventoryFormat.number(i.incoming),
            label: 'Sắp về',
          ),
        ],
      ),
      OmniGroupSection(
        key: const ValueKey('kho-item-info'),
        dividerIndent: 14,
        footer: i.incoming > 0 && i.incomingLots.isNotEmpty
            ? 'Sắp về ${InventoryFormat.number(i.incoming)} chiếc · lô '
                  '${i.incomingLots.join(', ')}'
            : null,
        children: [
          // Màu đã ở dòng dưới tên.
          for (final d in khoAttrsAt(
            meta.attrsOf(i.kindId, KhoAttrOn.item),
            KhoAttrPlace.detail,
          ))
            if (d.key != 'color')
              if (khoAttrValueText(d, i.attr(d.key)) case final v
                  when v.isNotEmpty)
                OmniGroupRow(
                  key: ValueKey('kho-item-attr-${d.key}'),
                  title: d.label,
                  value: v,
                  chevron: false,
                ),
          OmniGroupRow(
            title: 'Giá lẻ · sỉ',
            value: '${KhoUi.vnd(i.rt)} · ${KhoUi.vnd(i.ws)}',
            chevron: false,
          ),
          if (dot3a)
            OmniGroupRow(
              key: const ValueKey('kho-item-retail'),
              title: 'Dành bán lẻ',
              value: i.retailQty > 0 ? KhoUi.pieces(i.retailQty) : 'Không',
              onTap: perms.write
                  ? () => showKhoItemRetailSheet(context, i)
                  : null,
            ),
          if (meta.multiWarehouse || stock.length > 1)
            for (final s in stock)
              OmniGroupRow(
                key: ValueKey('kho-item-wh-${s.warehouseId}'),
                title: meta.warehouseName(s.warehouseId) ?? 'Kho',
                value: s.held > 0
                    ? '${KhoUi.pieces(s.qty)} · giữ '
                          '${InventoryFormat.number(s.held)}'
                    : KhoUi.pieces(s.qty),
                chevron: false,
              ),
          for (final o in i.held > 0 ? i.heldOrders : const <String>[])
            _HoldRow(orderId: o, router: router),
        ],
      ),
      OmniGroupSection(
        key: const ValueKey('kho-item-history'),
        title: 'Lịch sử nhập xuất',
        trailingTitle: TextButton(
          key: const ValueKey('kho-item-card'),
          onPressed: () => khoPushSub<void>(context, 'card'),
          child: const Text('Thẻ kho'),
        ),
        dividerIndent: 16,
        children: history.isEmpty
            ? [
                const OmniGroupRow(
                  title: 'Chưa có lần nhập xuất nào.',
                  chevron: false,
                ),
              ]
            : [
                for (final (n, h) in history.indexed)
                  KhoHistoryRow(
                    key: ValueKey('kho-item-hist-$n'),
                    line: h,
                    meta: meta,
                    cost: perms.cost,
                  ),
              ],
      ),
    ];
  }
}

/// "Giữ cho DH-…" — chạm mở đơn khi đọc được đơn.
class _HoldRow extends ConsumerWidget {
  const _HoldRow({required this.orderId, required this.router});

  final String orderId;
  final GoRouter? router;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final o = ref.watch(khoHoldOrderProvider(orderId)).valueOrNull;
    final r = router;
    return OmniGroupRow(
      key: ValueKey('kho-item-hold-$orderId'),
      title: o == null ? 'Giữ cho một đơn' : 'Giữ cho ${o.code}',
      value: o?.customerName,
      onTap: o == null || r == null
          ? null
          : () => r.pushNamed(
              OrdersRoutes.detail,
              pathParameters: {'orderId': orderId},
            ),
    );
  }
}

/// Một dòng lịch sử nhập xuất của mã (artifact kho-ng-item): "NK-0052 ·
/// Nhập hàng mới" · +10 / −2; chuyển kho một dòng "từ … sang …".
class KhoHistoryRow extends StatelessWidget {
  const KhoHistoryRow({
    super.key,
    required this.line,
    required this.meta,
    required this.cost,
  });

  final KhoHistoryLine line;
  final KhoMeta meta;
  final bool cost;

  @override
  Widget build(BuildContext context) {
    final h = line;
    final label = [
      meta.docTypes[h.docType] ?? h.docType,
      if (h.reversal) 'huỷ',
    ].join(' ');
    final title = h.docCode.isEmpty ? label : '${h.docCode} · $label';
    final date = InventoryFormat.dmy(h.date);
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    if (h.transfer) {
      final from = meta.warehouseName(h.fromWarehouseId);
      final to = meta.warehouseName(h.toWarehouseId);
      return OmniMoneyRow(
        title: title,
        amount: InventoryFormat.number(h.qty),
        amountColor: muted,
        subtitle: Text(
          [
            date,
            if (from != null) 'từ $from',
            if (to != null) 'sang $to',
          ].join(' · '),
        ),
        subtitleMaxLines: 2,
      );
    }
    return OmniMoneyRow(
      title: title,
      amount: khoSignedQty(h.qty),
      amountColor: h.qty < 0
          ? OmniColors.dangerTextOf(context)
          : h.qty > 0
          ? OmniColors.successTextOf(context)
          : muted,
      subtitle: Text(
        [
          date,
          ?meta.warehouseName(h.warehouseId),
          if (cost && h.value != null && h.value != 0)
            KhoUi.vnd(h.value!.abs()),
        ].join(' · '),
      ),
      subtitleMaxLines: 2,
    );
  }
}

/// Kỳ của thẻ kho mã hàng mới.
enum KhoCardPeriod { month, all }

/// Thẻ kho của một mã hàng mới (artifact kho-card-ledger; `GET
/// /kho/reports/card?item_id=`): kỳ Tháng này / Từ đầu, Kho; tồn cuối kỳ ·
/// đầu kỳ · giá trị cuối kỳ (`kho.cost`) · Cộng kỳ nhập · xuất; dòng phiếu
/// mới nhất trước, "tồn sau N". Xem mọi kho: chuyển kho một dòng xám.
class KhoItemCardPage extends ConsumerStatefulWidget {
  const KhoItemCardPage({super.key, required this.itemId});

  final String itemId;

  @override
  ConsumerState<KhoItemCardPage> createState() => _KhoItemCardPageState();
}

class _KhoItemCardPageState extends ConsumerState<KhoItemCardPage> {
  KhoCardPeriod _period = KhoCardPeriod.month;
  String? _wh;

  String _from() {
    if (_period == KhoCardPeriod.all) return '2000-01-01';
    final t = ref.read(inventoryTodayProvider);
    return InventoryFormat.isoDay(DateTime(t.year, t.month));
  }

  bool _busy = false;

  /// ⋯ Xuất Excel (KHO-3 để lại, KHO-7): đúng cột thẻ kho của web.
  Future<void> _more(
    BuildContext anchor,
    KhoCard? card,
    KhoMeta meta,
    bool cost,
  ) async {
    final pick = await showKhoMenu(
      anchor,
      [
        khoMenuEntry(
          'export',
          LucideIcons.fileDown,
          'Xuất Excel',
          enabled: card != null && !_busy,
        ),
      ],
      menuKey: const ValueKey('kho-icard-more-menu'),
      label: 'Thêm thao tác thẻ kho',
    );
    if (pick != 'export' || card == null || !mounted) return;
    final from = _from();
    final to = ref.read(khoTodayProvider);
    setState(() => _busy = true);
    await khoSaveExcel(
      context,
      ref,
      file: khoCardFileName(from, to),
      sheet: 'Thẻ kho',
      rows: khoCardExcelRows(
        card,
        money: cost && card.openingValue != null,
        from: from,
        warehouseName: meta.warehouseName,
        docLabel: (t, l) => meta.docTypes[t] ?? l,
      ),
    );
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _pickWh(KhoMeta meta) async {
    final r = await showInvOptions<String>(
      context: context,
      title: 'Kho',
      allLabel: 'Tất cả kho',
      options: [for (final w in meta.warehouses) (w.id, w.name)],
      selected: _wh,
    );
    if (r != null && mounted) setState(() => _wh = r.value);
  }

  @override
  Widget build(BuildContext context) {
    final meta = ref.watch(khoMetaProvider).valueOrNull ?? const KhoMeta();
    final cost = ref.watch(khoPermsProvider).cost;
    final item = ref.watch(khoItemProvider(widget.itemId)).valueOrNull?.item;
    final q = KhoItemCardQuery(widget.itemId, from: _from(), warehouseId: _wh);
    final res = ref.watch(khoItemCardProvider(q));
    final card = res.valueOrNull;
    final month = ref.watch(inventoryTodayProvider).month;
    final rows = card?.rows.reversed.toList();

    final slivers = <Widget>[
      SliverToBoxAdapter(
        child: OmniPillFilter(
          key: const ValueKey('kho-icard-period'),
          padding: EdgeInsets.zero,
          // Header sạch (duyệt 09/12/2026): ⋮ cuối hàng dưới header.
          trailing: KhoMoreButton(
            key: const ValueKey('kho-icard-more'),
            onOpen: (anchor) => _more(anchor, card, meta, cost),
          ),
          semanticsLabel: 'Kỳ',
          leading: meta.multiWarehouse
              ? OmniFilterLeadPill(
                  key: const ValueKey('kho-icard-wh'),
                  // Nhãn là giá trị đang chọn → giữ viên chữ.
                  iconOnly: false,
                  label: _wh == null ? 'Kho' : meta.warehouseName(_wh) ?? 'Kho',
                  count: _wh == null ? 0 : 1,
                  onTap: () => _pickWh(meta),
                )
              : null,
          items: [
            OmniPillFilterItem(
              'Tháng $month',
              key: const ValueKey('kho-icard-month'),
            ),
            const OmniPillFilterItem('Từ đầu', key: ValueKey('kho-icard-all')),
          ],
          index: _period.index,
          onChanged: (i) => setState(() => _period = KhoCardPeriod.values[i]),
        ),
      ),
      const SliverToBoxAdapter(child: SizedBox(height: OmniGroupSection.gap)),
      if (card != null) ...[
        SliverToBoxAdapter(
          child: OmniTotalCard(
            key: const ValueKey('kho-icard-hero'),
            label: 'Tồn cuối kỳ',
            trailingLabel: [
              'đầu kỳ ${InventoryFormat.number(card.openingQty)}',
              if (cost && card.openingValue != null)
                KhoUi.vnd(card.openingValue),
            ].join(' · '),
            amount: KhoUi.pieces(card.closingQty),
            stats: [
              if (cost && card.closingValue != null)
                OmniTotalStat(
                  value: KhoUi.vnd(card.closingValue),
                  label: 'Giá trị cuối kỳ',
                ),
              OmniTotalStat(
                value:
                    '${khoSignedQty(card.inQty)} · '
                    '${khoSignedQty(-card.outQty)}',
                label: 'Cộng kỳ nhập · xuất',
              ),
            ],
          ),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: OmniGroupSection.gap)),
      ],
      ...switch (res) {
        AsyncValue(:final error?) when card == null => [
          SliverToBoxAdapter(
            child: OmniErrorView(
              error: error,
              onRetry: () => ref.invalidate(khoItemCardProvider(q)),
            ),
          ),
        ],
        _ when rows == null => [
          const SliverToBoxAdapter(child: InvSkeleton(count: 5, height: 64)),
        ],
        _ when rows.isEmpty => [
          const SliverToBoxAdapter(
            child: OmniEmptyState(
              compact: true,
              icon: LucideIcons.fileText,
              title: 'Chưa có dòng nào trong kỳ',
            ),
          ),
        ],
        _ => [
          OmniSliverGroup(
            key: const ValueKey('kho-icard-rows'),
            dividerIndent: 16,
            itemCount: rows.length,
            itemBuilder: (context, n) {
              final r = rows[n];
              return KhoCardLedgerRow(row: r, meta: meta, cost: cost);
            },
          ),
        ],
      },
    ];

    return Scaffold(
      appBar: OmniAppBar(
        title: item == null
            ? 'Thẻ kho'
            : [item.brand, item.model].where((s) => s.isNotEmpty).join(' '),
        subtitle: [
          if (item != null && item.code.isNotEmpty) item.code,
          if (_wh == null) 'Tất cả kho' else meta.warehouseName(_wh) ?? 'Kho',
        ].join(' · '),
      ),
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(khoItemCardProvider(q).future),
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                16,
                8,
                16,
                ShellBarInset.coveredBottom(context) + 24,
              ),
              sliver: SliverMainAxisGroup(slivers: slivers),
            ),
          ],
        ),
      ),
    );
  }
}

/// Một dòng thẻ kho dạng sổ (artifact kho-card-ledger): "NK-0052 · Nhập hàng
/// mới" · ±N; dòng phụ ngày · kho · tồn sau · giá trị. Chuyển kho khi xem mọi
/// kho: một dòng xám "từ … sang …". Dùng cho thẻ kho mã hàng mới và báo cáo
/// Thẻ kho (KHO-7).
class KhoCardLedgerRow extends StatelessWidget {
  const KhoCardLedgerRow({
    super.key,
    required this.row,
    required this.meta,
    required this.cost,
  });

  final KhoCardRow row;
  final KhoMeta meta;
  final bool cost;

  @override
  Widget build(BuildContext context) {
    final r = row;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final date = InventoryFormat.dmy(r.date);
    final label = [if (r.reversal) 'Huỷ', r.docLabel].join(' ');
    final title = r.docCode.isEmpty ? label : '${r.docCode} · $label';
    if (r.kind == KhoCardKind.transfer) {
      final from = r.fromWarehouseIds.map(meta.warehouseName).nonNulls;
      final to = r.toWarehouseIds.map(meta.warehouseName).nonNulls;
      return OmniMoneyRow(
        title: title,
        amount: '—',
        amountColor: muted,
        subtitle: Text(
          [
            date,
            if (from.isNotEmpty) 'từ ${from.join(', ')}',
            if (to.isNotEmpty) 'sang ${to.join(', ')}',
            'tất cả kho: tự triệt tiêu',
          ].join(' · '),
        ),
        subtitleMaxLines: 2,
      );
    }
    final who = r.note.orderCode ?? r.note.customerName ?? r.note.supplierName;
    return OmniMoneyRow(
      title: [title, ?who].join(' · '),
      amount: khoSignedQty(r.delta),
      amountColor: r.reversal
          ? muted
          : r.delta < 0
          ? OmniColors.dangerTextOf(context)
          : r.delta > 0
          ? OmniColors.successTextOf(context)
          : null,
      subtitle: Text(
        [
          date,
          ?meta.warehouseName(r.warehouseId),
          'tồn sau ${InventoryFormat.number(r.balanceQty)}',
          if (cost && r.value != null && r.value != 0)
            KhoUi.vnd(r.value!.abs()),
        ].join(' · '),
      ),
      subtitleMaxLines: 2,
    );
  }
}
