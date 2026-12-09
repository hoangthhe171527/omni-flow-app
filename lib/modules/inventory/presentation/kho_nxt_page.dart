import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/nav/shell_bar_inset.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../orders/routes.dart';
import '../application/kho_providers.dart';
import '../application/kho_report_providers.dart';
import '../domain/inventory_format.dart';
import '../domain/kho_models.dart';
import '../routes.dart';
import 'widgets/inventory_ui.dart';
import 'widgets/kho_catalog_ui.dart';
import 'widgets/kho_ui.dart';
import 'widgets/kho_report_ui.dart';

/// Nhập–xuất–tồn (KHO-7, artifact kho-nxt + kho-period; web
/// `reports/nxt-page.tsx`): kỳ × kho × loại, gom theo loại hoặc theo mã. Khối
/// "Tồn cuối kỳ" + đầu kỳ / nhập / xuất trong kỳ; mỗi dòng là một thẻ (bảng
/// của web → thẻ trên phone). Chạm số nhập / xuất / đánh giá lại → phiếu tạo
/// nên số đó ([KhoNxtDocsPage]). ⋯ Xuất Excel đúng cột web. Thiếu `kho.cost`:
/// chỉ số lượng (API bỏ khối giá trị).
class KhoNxtPage extends ConsumerStatefulWidget {
  const KhoNxtPage({super.key});

  @override
  ConsumerState<KhoNxtPage> createState() => _KhoNxtPageState();
}

class _KhoNxtPageState extends ConsumerState<KhoNxtPage> {
  KhoReportFilter? _filter;
  bool _byItem = false;
  bool _busy = false;

  KhoReportFilter get filter => _filter ??= KhoReportFilter(
    period: KhoPeriod.thisMonth(ref.read(khoTodayProvider)),
  );

  Future<void> _pickFilter(KhoMeta meta) async {
    final r = await showKhoReportFilter(
      context,
      initial: filter,
      today: ref.read(khoTodayProvider),
      meta: meta,
      kinds: khoKindsNow(ref, meta),
    );
    if (r != null && mounted) setState(() => _filter = r);
  }

  Future<void> _more(BuildContext anchor, KhoNxt? d, KhoMeta meta) async {
    final pick = await showKhoMenu(
      anchor,
      [
        khoMenuEntry(
          'export',
          LucideIcons.fileDown,
          'Xuất Excel',
          enabled: !_busy && d != null && d.rows.isNotEmpty,
        ),
      ],
      menuKey: const ValueKey('kho-nxt-more-menu'),
      label: 'Thêm thao tác Nhập–xuất–tồn',
    );
    if (pick != 'export' || d == null || !mounted) return;
    setState(() => _busy = true);
    await khoSaveExcel(
      context,
      ref,
      file: khoNxtFileName(filter.period),
      sheet: 'Nhập–xuất–tồn',
      rows: khoNxtExcelRows(
        d,
        money: d.values != null,
        docLabel: (t, l) => meta.docTypes[t] ?? l,
      ),
    );
    if (mounted) setState(() => _busy = false);
  }

  void _openDocs(KhoNxtRow r, KhoNxtCol col) {
    final f = filter;
    final q = Uri(
      queryParameters: {
        'from': f.period.from,
        'to': f.period.to,
        'wh': ?f.warehouseId,
        'kind': ?f.kindId,
        if (_byItem) 'group': 'item',
        'row': r.key,
        'label': r.label,
        'col': col.wire,
        if (r.byQty) 'qty': '1',
      },
    ).query;
    khoPushSub<void>(context, 'docs?$q');
  }

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(khoPermsProvider);
    final meta = ref.watch(khoMetaProvider).valueOrNull ?? const KhoMeta();
    final query = (filter: filter, byItem: _byItem);
    final res = perms.read ? ref.watch(khoNxtProvider(query)) : null;
    final d = res?.valueOrNull;
    // Header sạch (duyệt 09/12/2026): ⋮ cuối hàng lọc, không trên thanh trên.
    final more = perms.read
        ? KhoMoreButton(
            key: const ValueKey('kho-nxt-more'),
            onOpen: (a) => _more(a, d, meta),
          )
        : null;
    final appBar = khoReportAppBar(
      context,
      title: 'Nhập–xuất–tồn',
      routeName: InventoryRoutes.khoNxt,
    );
    if (!perms.read) {
      return Scaffold(
        appBar: appBar,
        body: const OmniEmptyState(
          key: ValueKey('kho-nxt-denied'),
          icon: LucideIcons.lock,
          tone: OmniEmptyTone.neutral,
          title: 'Chưa có quyền xem Kho',
          message: 'Quản trị cấp quyền ở Cài đặt › Vai trò.',
        ),
      );
    }
    final money = perms.cost && d?.values != null;

    final List<Widget> body = switch (res!) {
      AsyncValue(:final error?) when d == null => [
        SliverToBoxAdapter(
          child: OmniErrorView(
            error: error,
            onRetry: () => ref.invalidate(khoNxtProvider(query)),
          ),
        ),
      ],
      _ when d == null => [
        const SliverToBoxAdapter(child: InvSkeleton(count: 4, height: 72)),
      ],
      _ when d.rows.isEmpty => [
        const SliverToBoxAdapter(
          child: OmniEmptyState(
            key: ValueKey('kho-nxt-empty'),
            icon: LucideIcons.chartColumn,
            tone: OmniEmptyTone.neutral,
            title: 'Kỳ này kho không có chuyển động',
            message: 'Chọn kỳ khác hoặc kho khác.',
          ),
        ),
      ],
      _ => _content(d, money),
    };

    return Scaffold(
      appBar: appBar,
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(khoNxtProvider(query).future),
        child: CustomScrollView(
          key: const ValueKey('kho-nxt-scroll'),
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                16,
                8,
                16,
                ShellBarInset.coveredBottom(context) + 24,
              ),
              sliver: SliverMainAxisGroup(
                slivers: [
                  SliverToBoxAdapter(
                    child: OmniPillFilter(
                      key: const ValueKey('kho-nxt-pills'),
                      padding: EdgeInsets.zero,
                      semanticsLabel: 'Kỳ, kho, cách gom',
                      trailing: more,
                      leading: KhoReportLead(
                        filter: filter,
                        today: ref.watch(khoTodayProvider),
                        onTap: () => _pickFilter(meta),
                      ),
                      items: const [
                        OmniPillFilterItem(
                          'Theo loại',
                          key: ValueKey('kho-nxt-by-kind'),
                        ),
                        OmniPillFilterItem(
                          'Theo mã',
                          key: ValueKey('kho-nxt-by-item'),
                        ),
                      ],
                      index: _byItem ? 1 : 0,
                      onChanged: (i) => setState(() => _byItem = i == 1),
                    ),
                  ),
                  const SliverToBoxAdapter(
                    child: SizedBox(height: OmniGroupSection.gap),
                  ),
                  ...body,
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _content(KhoNxt d, bool money) {
    final v = d.values;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return [
      SliverToBoxAdapter(
        child: OmniTotalCard(
          key: const ValueKey('kho-nxt-hero'),
          label: 'Tồn cuối kỳ',
          trailingLabel: filter.period.range,
          amount: money ? KhoUi.vnd(v!.closing) : d.mix((s) => s.closing),
          stats: [
            OmniTotalStat(
              value: money ? KhoUi.vnd(v!.opening) : d.mix((s) => s.opening),
              label: 'Tồn đầu kỳ',
            ),
            OmniTotalStat(
              value: money
                  ? '+${KhoUi.vnd(v!.inbound)}'
                  : d.mix((s) => s.inbound),
              label: 'Nhập trong kỳ',
              positive: true,
            ),
            OmniTotalStat(
              value: money
                  ? '−${KhoUi.vnd(v!.outbound)}'
                  : d.mix((s) => s.outbound),
              label: 'Xuất trong kỳ',
              warning: true,
            ),
            if (money && v!.revalue != 0)
              OmniTotalStat(
                value: '${khoSignedMoney(v.revalue)}đ',
                label: 'Đánh giá lại',
              ),
          ],
        ),
      ),
      const SliverToBoxAdapter(child: SizedBox(height: OmniGroupSection.gap)),
      OmniSliverGroup(
        key: const ValueKey('kho-nxt-rows'),
        title: d.byItem ? 'Theo mã' : 'Theo loại',
        dividerIndent: 16,
        itemCount: d.rows.length,
        itemBuilder: (context, i) => _NxtRowTile(
          key: ValueKey('kho-nxt-row-${d.rows[i].key}'),
          row: d.rows[i],
          money: money,
          byItem: d.byItem,
          onPick: (col) => _openDocs(d.rows[i], col),
        ),
      ),
      if (money && (v!.revalueOnSold ?? 0) != 0) ...[
        const SliverToBoxAdapter(child: SizedBox(height: OmniGroupSection.gap)),
        SliverToBoxAdapter(
          child: OmniGroupSection(
            children: [
              OmniGroupRow(
                key: const ValueKey('kho-nxt-on-sold'),
                title: 'Đánh giá lại hàng đã bán',
                subtitle:
                    'Chênh lệch giá vốn của hàng đã bán — tính vào giá vốn '
                    'hàng bán, không thuộc tồn cuối kỳ.',
                value: '${khoSignedMoney(v.revalueOnSold)}đ',
                chevron: false,
              ),
            ],
          ),
        ),
      ],
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
          child: Text(
            [
              'Chạm số nhập, xuất để xem phiếu.',
              if (d.transfersNetted)
                'Xem tất cả kho: chuyển kho giữa các kho tự triệt tiêu, '
                    'không tính vào nhập / xuất.',
            ].join(' '),
            style: OmniType.caption.copyWith(color: muted),
          ),
        ),
      ),
    ];
  }
}

/// Thẻ một dòng NXT (artifact kho-nxt `.r`): tên · tồn cuối (số lượng); dòng
/// phụ "đầu 38 · nhập 24 · xuất 19" (nhập / xuất / đánh giá lại khác 0 chạm
/// được) · giá trị cuối kỳ.
class _NxtRowTile extends StatelessWidget {
  const _NxtRowTile({
    super.key,
    required this.row,
    required this.money,
    required this.byItem,
    required this.onPick,
  });

  final KhoNxtRow row;
  final bool money;
  final bool byItem;
  final ValueChanged<KhoNxtCol> onPick;

  @override
  Widget build(BuildContext context) {
    final r = row;
    final scheme = Theme.of(context).colorScheme;
    final muted = scheme.onSurfaceVariant;
    final small = OmniType.caption.copyWith(
      color: muted,
      fontFeatures: OmniType.tabular,
    );
    Widget link(String text, KhoNxtCol col, num n) => n == 0
        ? Text(text, style: small)
        : _PickNum(
            key: ValueKey('kho-nxt-pick-${r.key}-${col.wire}'),
            text: text,
            semantics: 'Xem phiếu ${col.label} · ${r.label}',
            onTap: () => onPick(col),
          );
    final sep = Text(' · ', style: small);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  r.label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: OmniType.bodyStrong.copyWith(color: scheme.onSurface),
                ),
              ),
              const SizedBox(width: 12),
              Text(
                '${InventoryFormat.number(r.closing.qty)} ${r.unitWord}',
                style: OmniType.bodyStrong.copyWith(
                  color: scheme.onSurface,
                  fontFeatures: OmniType.tabular,
                ),
              ),
            ],
          ),
          if (byItem && r.kindName != null)
            Text(r.kindName!, style: small, maxLines: 1),
          const SizedBox(height: 2),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      'đầu ${InventoryFormat.number(r.opening.qty)}',
                      style: small,
                    ),
                    sep,
                    link(
                      'nhập ${InventoryFormat.number(r.inbound.qty)}',
                      KhoNxtCol.inbound,
                      r.inbound.qty,
                    ),
                    sep,
                    link(
                      'xuất ${InventoryFormat.number(r.outbound.qty)}',
                      KhoNxtCol.outbound,
                      r.outbound.qty,
                    ),
                    if (money && (r.revalue ?? 0) != 0) ...[
                      sep,
                      link(
                        'đánh giá lại ${khoSignedMoney(r.revalue)}',
                        KhoNxtCol.revalue,
                        r.revalue!,
                      ),
                    ],
                  ],
                ),
              ),
              if (money) ...[
                const SizedBox(width: 12),
                Text(
                  KhoUi.vnd(r.closing.value),
                  style: OmniType.body.copyWith(
                    color: scheme.onSurface,
                    fontWeight: FontWeight.w600,
                    fontFeatures: OmniType.tabular,
                  ),
                ),
              ],
            ],
          ),
          if (money && (r.revalueOnSold ?? 0) != 0)
            Text(
              'hàng đã bán ${khoSignedMoney(r.revalueOnSold)}đ',
              style: small,
            ),
        ],
      ),
    );
  }
}

/// Số chạm được trong dòng phụ (chữ màu chính, gạch chân), vùng chạm cao 32.
class _PickNum extends StatelessWidget {
  const _PickNum({
    super.key,
    required this.text,
    required this.semantics,
    required this.onTap,
  });

  final String text;
  final String semantics;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    return Semantics(
      button: true,
      label: semantics,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 32),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Center(
              widthFactor: 1,
              child: Text(
                text,
                style: OmniType.caption.copyWith(
                  color: color,
                  fontWeight: FontWeight.w600,
                  decoration: TextDecoration.underline,
                  decorationColor: color,
                  fontFeatures: OmniType.tabular,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Phiếu tạo nên một ô NXT (KHO-7, artifact kho-nxt-docs; web
/// `nxt-docs-drawer.tsx`): tiêu đề "Nhập · tên dòng", kỳ · số phiếu; viên lọc
/// loại phiếu (khi ô có hơn một loại) + kho; khối tổng (= số trên ô); mỗi
/// dòng một phiếu (mã · loại, diễn giải, số lượng, giá trị); 50 phiếu mỗi lần
/// + "Xem thêm". Chạm phiếu: lô / phiếu mua / đơn / phiếu điều chỉnh.
class KhoNxtDocsPage extends ConsumerStatefulWidget {
  const KhoNxtDocsPage({super.key, required this.params});

  /// Tham số đường dẫn (`from`, `to`, `wh`, `kind`, `group`, `row`, `label`,
  /// `col`, `qty`).
  final Map<String, String> params;

  @override
  ConsumerState<KhoNxtDocsPage> createState() => _KhoNxtDocsPageState();
}

class _KhoNxtDocsPageState extends ConsumerState<KhoNxtDocsPage> {
  late final Map<String, String> p = widget.params;
  late KhoNxtDocsQuery _query = _initial();
  int _pages = 1;

  KhoNxtDocsQuery _initial() {
    final today = ref.read(khoTodayProvider);
    final def = KhoPeriod.thisMonth(today);
    return KhoNxtDocsQuery(
      filter: KhoReportFilter(
        period: KhoPeriod(p['from'] ?? def.from, p['to'] ?? def.to),
        warehouseId: p['wh'],
        kindId: p['kind'],
      ),
      byItem: p['group'] == 'item',
      row: p['row'] ?? '',
      col: KhoNxtCol.parse(p['col']),
    );
  }

  void _set(KhoNxtDocsQuery q) => setState(() {
    _query = q;
    _pages = 1;
  });

  Future<void> _pickWarehouse(KhoMeta meta) async {
    final r = await showInvOptions<String>(
      context: context,
      title: 'Kho',
      allLabel: 'Tất cả kho',
      options: [for (final w in meta.warehouses) (w.id, w.name)],
      selected: _query.filter.warehouseId,
    );
    if (r == null || !mounted) return;
    _set(
      KhoNxtDocsQuery(
        filter: _query.filter.copyWith(warehouseId: r.value),
        byItem: _query.byItem,
        row: _query.row,
        col: _query.col,
        docType: _query.docType,
      ),
    );
  }

  void _open(KhoNxtDoc d) {
    final router = GoRouter.maybeOf(context);
    if (router == null) return;
    final n = d.note;
    if ((d.type == 'LO' || d.type == 'GV') && n.lotId != null) {
      router.pushNamed(
        InventoryRoutes.khoLot,
        pathParameters: {'lotId': n.lotId!},
      );
    } else if (d.type == 'PM') {
      router.pushNamed(
        InventoryRoutes.khoPurchase,
        pathParameters: {'purchaseId': d.docId},
      );
    } else if ((d.type == 'XK' || d.type == 'TH') && n.orderId != null) {
      router.pushNamed(
        OrdersRoutes.detail,
        pathParameters: {'orderId': n.orderId!},
      );
    } else if (d.type == 'DC') {
      router.pushNamed(
        InventoryRoutes.khoAdjustDoc,
        pathParameters: {'docId': d.docId},
      );
    }
  }

  bool _opens(KhoNxtDoc d) =>
      ((d.type == 'LO' || d.type == 'GV') && d.note.lotId != null) ||
      d.type == 'PM' ||
      ((d.type == 'XK' || d.type == 'TH') && d.note.orderId != null) ||
      d.type == 'DC';

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(khoPermsProvider);
    final meta = ref.watch(khoMetaProvider).valueOrNull ?? const KhoMeta();
    final col = _query.col;
    final word = p['qty'] == '1' ? 'chiếc' : Vocab.unit;
    final rowLabel = p['label'] ?? '';
    // Loại phiếu của ô: đọc lại từ NXT cùng bộ lọc (đã có trong bộ nhớ khi mở
    // từ màn NXT).
    final nxt = ref
        .watch(khoNxtProvider((filter: _query.filter, byItem: _query.byItem)))
        .valueOrNull;
    final types =
        nxt?.rows
            .where((r) => r.key == _query.row)
            .firstOrNull
            ?.typesFor(col) ??
        const <KhoNxtDocType>[];
    final first = ref.watch(khoNxtDocsProvider((_query, 1)));
    final head = first.valueOrNull;
    final docs = <KhoNxtDoc>[];
    var loadingMore = false;
    var hasMore = false;
    for (var i = 1; i <= _pages; i++) {
      final page = ref.watch(khoNxtDocsProvider((_query, i)));
      final v = page.valueOrNull;
      if (v == null) {
        loadingMore = page.isLoading;
        break;
      }
      docs.addAll(v.items);
      hasMore = v.hasMore;
    }
    final money = perms.cost && head?.sumValue != null;
    final showQty = col != KhoNxtCol.revalue;
    final whName = _query.filter.warehouseId == null
        ? 'Tất cả kho'
        : meta.warehouseName(_query.filter.warehouseId) ?? 'Kho';

    final List<Widget> body = switch (first) {
      AsyncValue(:final error?) when head == null => [
        SliverToBoxAdapter(
          child: OmniErrorView(
            error: error,
            onRetry: () => ref.invalidate(khoNxtDocsProvider((_query, 1))),
          ),
        ),
      ],
      _ when head == null => [
        const SliverToBoxAdapter(child: InvSkeleton(count: 6, height: 56)),
      ],
      _ when docs.isEmpty => [
        const SliverToBoxAdapter(
          child: OmniEmptyState(
            key: ValueKey('kho-nxt-docs-empty'),
            compact: true,
            icon: LucideIcons.fileText,
            title: 'Không có phiếu.',
          ),
        ),
      ],
      _ => [
        SliverToBoxAdapter(
          child: OmniTotalCard(
            key: const ValueKey('kho-nxt-docs-sum'),
            label: '${col.label} · $rowLabel',
            trailingLabel: '${InventoryFormat.number(head.total)} phiếu',
            amount: money
                ? (col == KhoNxtCol.revalue
                      ? '${khoSignedMoney(head.sumValue)}đ'
                      : KhoUi.vnd(head.sumValue))
                : '${InventoryFormat.number(head.sumQty)} $word',
            stats: [
              if (money && showQty)
                OmniTotalStat(
                  value: '${InventoryFormat.number(head.sumQty)} $word',
                  label: 'Số lượng',
                ),
            ],
          ),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: OmniGroupSection.gap)),
        OmniSliverGroup(
          key: const ValueKey('kho-nxt-docs-rows'),
          dividerIndent: 16,
          itemCount: docs.length,
          itemBuilder: (context, i) {
            final d = docs[i];
            final sign = switch (col) {
              KhoNxtCol.inbound => '+',
              KhoNxtCol.outbound => '−',
              KhoNxtCol.revalue => '',
            };
            final label = meta.docTypes[d.type] ?? d.typeLabel;
            return OmniMoneyRow(
              key: ValueKey('kho-nxt-doc-${d.docId}'),
              title: [
                if (d.code.isNotEmpty) d.code,
                label,
                if (d.note.lotCode != null) d.note.lotCode!,
              ].join(' · '),
              amount: money
                  ? (col == KhoNxtCol.revalue
                        ? '${khoSignedMoney(d.value)}đ'
                        : KhoUi.vnd(d.value))
                  : '$sign${InventoryFormat.number(d.qty)}',
              amountColor: !money && col == KhoNxtCol.inbound
                  ? OmniColors.successTextOf(context)
                  : null,
              subtitle: Text(
                [
                  InventoryFormat.dmy(d.date),
                  if (d.note.orderCode != null || d.note.customerName != null)
                    [?d.note.orderCode, ?d.note.customerName].join(' · '),
                  ?d.note.supplierName,
                  ?d.note.reason,
                  if (money && showQty)
                    '$sign${InventoryFormat.number(d.qty)} $word',
                ].join(' · '),
              ),
              subtitleMaxLines: 2,
              onTap: _opens(d) ? () => _open(d) : null,
            );
          },
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(top: 12),
            child: hasMore || loadingMore
                ? Center(
                    child: OutlinedButton(
                      key: const ValueKey('kho-nxt-docs-more'),
                      onPressed: loadingMore
                          ? null
                          : () => setState(() => _pages++),
                      child: Text(
                        loadingMore ? 'Đang tải phiếu…' : 'Xem thêm',
                        maxLines: 1,
                      ),
                    ),
                  )
                : Text(
                    'Chạm phiếu để mở',
                    textAlign: TextAlign.center,
                    style: OmniType.caption.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
          ),
        ),
      ],
    };

    return Scaffold(
      appBar: OmniAppBar(
        title: '${col.label} · $rowLabel',
        subtitle: [
          _query.filter.period.range,
          whName,
          if (head != null) '${InventoryFormat.number(head.total)} phiếu',
        ].join(' · '),
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          setState(() => _pages = 1);
          ref.invalidate(khoNxtDocsProvider);
        },
        child: CustomScrollView(
          key: const ValueKey('kho-nxt-docs-scroll'),
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                16,
                8,
                16,
                ShellBarInset.coveredBottom(context) + 24,
              ),
              sliver: SliverMainAxisGroup(
                slivers: [
                  if (types.length > 1 || meta.multiWarehouse) ...[
                    SliverToBoxAdapter(
                      child: OmniPillFilter(
                        key: const ValueKey('kho-nxt-docs-types'),
                        padding: EdgeInsets.zero,
                        semanticsLabel: 'Loại phiếu',
                        leading: meta.multiWarehouse
                            ? OmniFilterLeadPill(
                                key: const ValueKey('kho-nxt-docs-wh'),
                                label: 'Kho',
                                count: _query.filter.warehouseId == null
                                    ? 0
                                    : 1,
                                onTap: () => _pickWarehouse(meta),
                              )
                            : null,
                        items: [
                          const OmniPillFilterItem(
                            'Tất cả',
                            key: ValueKey('kho-nxt-docs-type-all'),
                          ),
                          if (types.length > 1)
                            for (final t in types)
                              OmniPillFilterItem(
                                meta.docTypes[t.type] ?? t.label,
                                key: ValueKey('kho-nxt-docs-type-${t.type}'),
                              ),
                        ],
                        index: types.length > 1
                            ? (types.indexWhere(
                                    (t) => t.type == _query.docType,
                                  ) +
                                  1)
                            : 0,
                        onChanged: (i) => _set(
                          _query.withType(i == 0 ? null : types[i - 1].type),
                        ),
                      ),
                    ),
                    const SliverToBoxAdapter(
                      child: SizedBox(height: OmniGroupSection.gap),
                    ),
                  ],
                  ...body,
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
