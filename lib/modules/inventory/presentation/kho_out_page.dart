import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/files/file_io.dart';
import '../../../core/nav/shell_tab_routes.dart';
import '../../../core/sheet/sheet_file.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../orders/routes.dart';
import '../application/kho_providers.dart';
import '../application/kho_out_providers.dart';
import '../domain/inventory_format.dart';
import '../domain/kho_lot_models.dart';
import '../domain/kho_models.dart';
import '../routes.dart';
import 'widgets/inventory_ui.dart';
import 'widgets/kho_catalog_ui.dart';
import 'widgets/kho_ui.dart';

/// Hàng đã giao (KHO-6, artifact kho-out · kho-out-filter cột Đề xuất; web
/// `out-page.tsx`): mỗi dòng của phiếu xuất XK (cây + hàng mới chung danh
/// sách), chia theo ngày giao.
///
/// - Ô tìm số phiếu, serial, tên hàng (máy chủ) + Quét serial.
/// - Viên "Loại · Lô" mở sheet Lọc (Ngày giao 30 · 90 · 365, Thu tiền, Loại,
///   Lô); viên kỳ · Còn phải thu · Đã thu đủ (Thu tiền lọc trên dòng đã tải
///   như web — API không lọc theo tiền đơn).
/// - Khối tổng từ máy chủ trên MỌI phiếu của kỳ: giá bán gồm VAT, giá vốn,
///   lãi gộp, còn phải thu (tiền chỉ khi `kho.cost`).
/// - Tải theo trang 100 phiếu, cuộn tới cuối tải tiếp — không cắt ở 100.
/// - Chạm cây → chi tiết cây (dòng Hóa đơn VAT mở sheet kho-vat); chạm hàng
///   mới → đơn. ⋯ Xuất Excel mọi dòng đang lọc.
class KhoOutPage extends ConsumerStatefulWidget {
  const KhoOutPage({super.key});

  @override
  ConsumerState<KhoOutPage> createState() => _KhoOutPageState();
}

class _KhoOutPageState extends ConsumerState<KhoOutPage> {
  KhoOutQuery _query = const KhoOutQuery();
  KhoOutPay _pay = KhoOutPay.all;
  int _scanSeq = 0;
  bool _busy = false;

  /// Mã lô đã chọn (viên "Lô …").
  String? _lotCode;

  KhoOutQuery get _summaryKey => KhoOutQuery(
    days: _query.days,
    lotId: _query.lotId,
    kindId: _query.kindId,
  );

  Future<void> _openFilters(KhoMeta meta, bool dot4) async {
    final lots = dot4
        ? await ref
              .read(khoLotsProvider.future)
              .catchError((Object _) => const <KhoLot>[])
        : const <KhoLot>[];
    if (!mounted) return;
    final r = await showOmniSheet<_OutFilter>(
      context: context,
      builder: (_) => _OutFilterSheet(
        initial: (query: _query, pay: _pay, lotCode: _lotCode),
        kinds: dot4 ? meta.kinds : const [],
        lots: lots,
      ),
    );
    if (r == null || !mounted) return;
    setState(() {
      _query = r.query;
      _pay = r.pay;
      _lotCode = r.lotCode;
    });
  }

  Future<void> _scan() async {
    final code = await showOmniBarcodeScanner(
      context,
      title: 'Quét serial',
      manualTitle: 'Nhập serial',
    );
    if (code == null || code.trim().isEmpty || !mounted) return;
    setState(() {
      _query = _copy(q: code.trim());
      _scanSeq++;
    });
  }

  KhoOutQuery _copy({
    int? days,
    String? q,
    Object? lotId = _keep,
    Object? kindId = _keep,
  }) => KhoOutQuery(
    days: days ?? _query.days,
    q: q ?? _query.q,
    lotId: identical(lotId, _keep) ? _query.lotId : lotId as String?,
    kindId: identical(kindId, _keep) ? _query.kindId : kindId as String?,
  );

  Future<void> _more(BuildContext anchor, KhoMeta meta) async {
    final pick = await showKhoMenu(
      anchor,
      [
        khoMenuEntry(
          'export',
          LucideIcons.fileDown,
          'Xuất Excel',
          enabled: !_busy,
        ),
      ],
      menuKey: const Key('kho-out-more-menu'),
      label: 'Thêm thao tác Hàng đã giao',
    );
    if (pick == 'export' && mounted) await _export(meta);
  }

  /// Xuất Excel mọi dòng đang lọc (mọi trang, không chỉ phần đã tải — như
  /// web `excelRows` trên mọi dòng của bảng).
  Future<void> _export(KhoMeta meta) async {
    setState(() => _busy = true);
    try {
      final perms = ref.read(khoOutPermsProvider);
      final actions = ref.read(khoOutActionsProvider);
      final all = await actions.fetchAllOut(_query);
      final rows = khoOutVisible(
        all,
        kinds: _query.kindId == null
            ? null
            : khoKindTree(meta.kinds, _query.kindId!),
        lotId: _query.lotId,
        pay: _pay,
      );
      final orders = await actions.orders([for (final r in rows) ?r.orderId]);
      final table = khoOutExcelRows(
        rows,
        kindName: meta.kindName,
        customer: (id) => orders[id]?.customerName,
        orderCode: (id) => orders[id]?.code,
        cost: perms.cost,
        dot4: perms.dot4,
      );
      final file = 'hang-da-giao-${ref.read(khoTodayProvider)}.xlsx';
      final done = await ref.read(bytesFileSaverProvider)(
        fileName: file,
        bytes: buildXlsx('Hàng đã giao', table),
      );
      if (done && mounted) {
        showOmniToast(context, 'Đã lưu $file · ${table.length} dòng');
      }
    } on FileAccessError catch (e) {
      if (mounted) showOmniToast(context, e.message);
    } on Object catch (e) {
      if (mounted) showOmniToast(context, InvUi.error(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(khoOutPermsProvider);
    final subPage = !ShellTabRoutes.reachable(context, InventoryRoutes.khoOut);
    void back() => GoRouter.maybeOf(context)?.goNamed(InventoryRoutes.khoStock);
    if (!perms.read) {
      return Scaffold(
        appBar: OmniAppBar(
          title: 'Hàng đã giao',
          fallbackBack: subPage ? back : null,
        ),
        body: const OmniEmptyState(
          key: ValueKey('kho-out-denied'),
          icon: LucideIcons.lock,
          tone: OmniEmptyTone.neutral,
          title: 'Chưa có quyền xem Kho',
          message: 'Quản trị cấp quyền ở Cài đặt › Vai trò.',
        ),
      );
    }
    final meta = ref.watch(khoMetaProvider).valueOrNull ?? const KhoMeta();
    // Lô / Loại chỉ khi API có `kho.dot4` (dòng XK cũ không mang lô / loại).
    final query = perms.dot4
        ? _query
        : KhoOutQuery(days: _query.days, q: _query.q);
    final list = ref.watch(khoOutListProvider(query));
    final summary = ref.watch(khoOutSummaryProvider(_summaryKey)).valueOrNull;

    return Scaffold(
      appBar: OmniAppBar(
        title: 'Hàng đã giao',
        tabs: subPage ? null : OmniPageTabs.of(context, InventoryRoutes.khoOut),
        showAccount: !subPage,
        fallbackBack: subPage ? back : null,
        actions: [
          KhoMoreButton(
            key: const ValueKey('kho-out-more'),
            onOpen: (anchor) => _more(anchor, meta),
          ),
        ],
        bottom: OmniSearchBottom(
          key: ValueKey('kho-out-search-$_scanSeq'),
          fieldKey: const ValueKey('kho-out-search'),
          hint: 'Serial, tên hàng, mã phiếu',
          initialValue: _query.q,
          onChanged: (v) => setState(() => _query = _copy(q: v.trim())),
          trailing: IconButton(
            key: const ValueKey('kho-out-scan'),
            tooltip: 'Quét serial',
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 44, height: 44),
            onPressed: _scan,
            icon: const Icon(LucideIcons.scanBarcode, size: OmniIconSize.md),
          ),
        ),
      ),
      body: NotificationListener<ScrollNotification>(
        onNotification: (n) {
          if (n.metrics.extentAfter < 400) {
            ref
                .read(khoOutListProvider(query).notifier)
                .loadMore()
                .catchError((Object _) {});
          }
          return false;
        },
        child: RefreshIndicator(
          onRefresh: () {
            ref.invalidate(khoOutSummaryProvider(_summaryKey));
            return ref.refresh(khoOutListProvider(query).future);
          },
          child: ListView(
            key: const ValueKey('kho-out-list'),
            physics: const AlwaysScrollableScrollPhysics(),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: EdgeInsets.fromLTRB(
              OmniSpacing.lg,
              OmniSpacing.xs,
              OmniSpacing.lg,
              OmniFabLayer.listBottom(context, hasFab: false),
            ),
            children: [
              _pills(meta, perms, summary),
              OmniActiveFilterRow(
                filters: _active(meta, perms),
                padding: EdgeInsets.zero,
              ),
              const SizedBox(height: OmniGroupSection.gap),
              _hero(summary, perms),
              const SizedBox(height: OmniGroupSection.gap),
              ...list.when(
                skipLoadingOnReload: true,
                loading: () => const [InvSkeleton(count: 5, height: 64)],
                error: (e, _) => [
                  OmniErrorView(
                    error: e,
                    onRetry: () => ref.invalidate(khoOutListProvider(query)),
                  ),
                ],
                data: (d) => _rows(d, meta, perms),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _pills(KhoMeta meta, KhoOutPerms perms, KhoOutSummary? s) {
    final filters =
        (_query.lotId != null ? 1 : 0) + (_query.kindId != null ? 1 : 0);
    return OmniPillFilter(
      key: const ValueKey('kho-out-period'),
      padding: EdgeInsets.zero,
      semanticsLabel: 'Thu tiền',
      leading: OmniFilterLeadPill(
        key: const ValueKey('kho-out-filter'),
        label: perms.dot4 ? 'Loại · Lô' : 'Lọc',
        count: perms.dot4 ? filters : 0,
        onTap: () => _openFilters(meta, perms.dot4),
      ),
      items: [
        OmniPillFilterItem(
          '${_query.days} ngày',
          key: const ValueKey('kho-out-pay-all'),
        ),
        // Thu tiền chỉ có khi xem được tiền đơn (`order_money` cần
        // `kho.cost`).
        if (perms.cost) ...[
          OmniPillFilterItem(
            KhoOutPay.owing.label,
            tally: s?.receivableOrders,
            key: const ValueKey('kho-out-pay-owing'),
          ),
          OmniPillFilterItem(
            KhoOutPay.paid.label,
            key: const ValueKey('kho-out-pay-paid'),
          ),
        ],
      ],
      index: perms.cost ? _pay.index : 0,
      onChanged: (i) => setState(() => _pay = KhoOutPay.values[i]),
    );
  }

  List<OmniActiveFilter> _active(KhoMeta meta, KhoOutPerms perms) => [
    if (perms.dot4 && _query.kindId != null)
      (
        label: meta.kindName(_query.kindId) ?? 'Loại',
        key: const ValueKey('kho-out-active-kind'),
        onRemove: () => setState(() => _query = _copy(kindId: null)),
      ),
    if (perms.dot4 && _query.lotId != null)
      (
        label: 'Lô ${_lotCode ?? ''}'.trim(),
        key: const ValueKey('kho-out-active-lot'),
        onRemove: () => setState(() {
          _query = _copy(lotId: null);
          _lotCode = null;
        }),
      ),
  ];

  Widget _hero(KhoOutSummary? s, KhoOutPerms perms) {
    final pieces = s == null ? '—' : '${InventoryFormat.number(s.pieces)} món';
    final orders = s == null ? null : '${InventoryFormat.number(s.orders)} đơn';
    final money = perms.cost && s?.price != null;
    return OmniTotalCard(
      key: const ValueKey('kho-out-total'),
      label: money ? 'Giá bán gồm VAT' : 'Đã giao',
      trailingLabel: money ? [pieces, ?orders].join(' · ') : orders,
      amount: money ? KhoUi.vnd(s!.price) : pieces,
      stats: [
        if (money) ...[
          OmniTotalStat(
            key: const ValueKey('kho-out-cost'),
            value: KhoUi.vnd(s!.cost),
            label: 'Giá vốn',
          ),
          OmniTotalStat(
            key: const ValueKey('kho-out-profit'),
            value: KhoUi.vnd(s.profit),
            label: 'Lãi gộp',
            warning: (s.profit ?? 0) < 0,
            positive: (s.profit ?? 0) > 0,
          ),
          OmniTotalStat(
            key: const ValueKey('kho-out-owing'),
            value: KhoUi.vnd(s.receivable ?? 0),
            label: 'Còn phải thu',
            warning: (s.receivable ?? 0) > 0,
          ),
        ],
      ],
    );
  }

  List<Widget> _rows(KhoPaged<KhoOutRow> d, KhoMeta meta, KhoOutPerms perms) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final rows = khoOutVisible(
      d.items,
      kinds: perms.dot4 && _query.kindId != null
          ? khoKindTree(meta.kinds, _query.kindId!)
          : null,
      lotId: perms.dot4 ? _query.lotId : null,
      pay: perms.cost ? _pay : KhoOutPay.all,
    );
    final filtered =
        _query.q.isNotEmpty ||
        _query.lotId != null ||
        _query.kindId != null ||
        _pay != KhoOutPay.all;
    if (rows.isEmpty && !d.hasMore) {
      return [
        if (filtered)
          OmniEmptyState.filtered(
            key: const ValueKey('kho-out-empty'),
            title: _query.q.isEmpty
                ? 'Không có dòng khớp bộ lọc'
                : 'Không có dòng khớp "${_query.q}"',
          )
        else
          const OmniEmptyState(
            key: ValueKey('kho-out-empty'),
            compact: true,
            icon: LucideIcons.clipboardCheck,
            tone: OmniEmptyTone.neutral,
            title: 'Chưa có hàng nào đã giao trong khoảng này',
          ),
      ];
    }
    final first = khoOutFirstOfOrder(rows);
    return [
      for (final g in khoOutDayGroups(rows)) ...[
        OmniGroupSection(
          key: ValueKey('kho-out-day-${g.date}'),
          title: KhoUi.dayMonth(g.date),
          dividerIndent: 16,
          children: [
            for (final r in g.rows)
              _OutRow(
                key: ValueKey('kho-out-${r.key}'),
                row: r,
                meta: meta,
                perms: perms,
                firstOfOrder: first.contains(r.key),
              ),
          ],
        ),
        const SizedBox(height: OmniGroupSection.gap),
      ],
      if (d.loadingMore)
        const InvSkeleton(count: 1, height: 64)
      else if (d.hasMore)
        Center(
          child: TextButton(
            key: const ValueKey('kho-out-load-more'),
            onPressed: () => ref
                .read(khoOutListProvider(_queryFor(perms)).notifier)
                .loadMore()
                .catchError((Object e) {
                  if (mounted) showOmniToast(context, InvUi.error(e));
                }),
            child: const Text('Tải thêm'),
          ),
        )
      else
        Text(
          'Đã hiện hết ${InventoryFormat.number(d.total)} phiếu xuất của kỳ.',
          key: const ValueKey('kho-out-end'),
          textAlign: TextAlign.center,
          style: OmniType.caption.copyWith(color: muted),
        ),
    ];
  }

  KhoOutQuery _queryFor(KhoOutPerms perms) =>
      perms.dot4 ? _query : KhoOutQuery(days: _query.days, q: _query.q);
}

const _keep = Object();

/// Một dòng đã giao: tên (× số chiếc) · giá bán gồm VAT; "serial · khách ·
/// mã đơn"; Loại · Lô · hóa đơn; nhãn thu tiền của đơn.
class _OutRow extends ConsumerWidget {
  const _OutRow({
    super.key,
    required this.row,
    required this.meta,
    required this.perms,
    required this.firstOfOrder,
  });

  final KhoOutRow row;
  final KhoMeta meta;
  final KhoOutPerms perms;
  final bool firstOfOrder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = row;
    final order = r.orderId == null
        ? null
        : ref.watch(khoHoldOrderProvider(r.orderId!)).valueOrNull;
    final title = r.unitId == null
        ? '${r.name} × ${InventoryFormat.number(r.qty)}'
        : r.name;
    final inv = r.invoice;
    final line1 = [
      if ((r.serial ?? '').isNotEmpty) r.serial!,
      ?order?.customerName,
      if (r.returned) 'không tính tổng' else ?order?.code,
    ].join(' · ');
    final line2 = [
      if (perms.dot4) ...[?meta.kindName(r.kindId), ?r.lotCode],
      if (r.returnedQty > 0 && !r.returned) 'khách trả ${r.returnedQty}',
      if (perms.invoices && inv != null && !r.returned) 'HĐ ${inv.label}',
    ].join(' · ');
    final Widget? status;
    if (r.returned) {
      status = const OmniStatusLabel(label: 'Khách đã trả');
    } else if (!perms.cost || r.due == null) {
      status = null;
    } else if (!firstOfOrder) {
      status = const OmniStatusLabel(label: 'cùng đơn');
    } else if (r.due! > 0) {
      status = OmniStatusLabel(
        label: 'Còn ${KhoUi.vnd(r.due)}',
        tone: OmniTone.warning,
      );
    } else {
      status = const OmniStatusLabel(
        label: 'Đã thu đủ',
        tone: OmniTone.success,
      );
    }
    final router = GoRouter.maybeOf(context);
    return OmniMoneyRow(
      title: title,
      amount: perms.cost && r.price != null ? KhoUi.vnd(r.price) : null,
      struck: r.returned,
      subtitle: Text(
        [line1, line2].where((l) => l.isNotEmpty).join('\n'),
        // Không cắt mất khách / mã đơn / lô.
        maxLines: 3,
      ),
      subtitleMaxLines: 3,
      status: status,
      onTap: router == null
          ? null
          : r.unitId != null
          ? () => router.pushNamed(
              InventoryRoutes.khoUnit,
              pathParameters: {'unitId': r.unitId!},
            )
          : r.orderId != null
          ? () => router.pushNamed(
              OrdersRoutes.detail,
              pathParameters: {'orderId': r.orderId!},
            )
          : null,
    );
  }
}

/// Kết quả sheet Lọc của Hàng đã giao.
typedef _OutFilter = ({KhoOutQuery query, KhoOutPay pay, String? lotCode});

/// Sheet Lọc (artifact kho-out-filter; web: Ngày giao 30/90/365, Thu tiền,
/// Loại, Lô). Nút ghi số món của kỳ + Loại / Lô (máy chủ) khi không lọc Thu
/// tiền.
class _OutFilterSheet extends ConsumerStatefulWidget {
  const _OutFilterSheet({
    required this.initial,
    required this.kinds,
    required this.lots,
  });

  final _OutFilter initial;
  final List<KhoKind> kinds;
  final List<KhoLot> lots;

  @override
  ConsumerState<_OutFilterSheet> createState() => _OutFilterSheetState();
}

class _OutFilterSheetState extends ConsumerState<_OutFilterSheet> {
  late int _days = widget.initial.query.days;
  late KhoOutPay _pay = widget.initial.pay;
  late String? _kind = widget.initial.query.kindId;
  late String? _lot = widget.initial.query.lotId;
  late String? _lotCode = widget.initial.lotCode;

  Future<void> _pickKind() async {
    final r = await showInvOptions<String>(
      context: context,
      title: 'Loại hàng',
      allLabel: 'Tất cả',
      options: [for (final k in widget.kinds) (k.id, k.name)],
      selected: _kind,
    );
    if (r != null && mounted) setState(() => _kind = r.value);
  }

  Future<void> _pickLot() async {
    final r = await showInvOptions<String>(
      context: context,
      title: 'Lô',
      allLabel: 'Tất cả',
      options: [for (final l in widget.lots) (l.id, l.code)],
      selected: _lot,
    );
    if (r == null || !mounted) return;
    setState(() {
      _lot = r.value;
      _lotCode = widget.lots.where((l) => l.id == r.value).firstOrNull?.code;
    });
  }

  @override
  Widget build(BuildContext context) {
    final cost = ref.watch(khoOutPermsProvider).cost;
    final key = KhoOutQuery(days: _days, lotId: _lot, kindId: _kind);
    final s = ref.watch(khoOutSummaryProvider(key)).valueOrNull;
    final label = _pay == KhoOutPay.all && s != null
        ? 'Xem ${InventoryFormat.number(s.pieces)} món'
        : 'Áp dụng';
    return OmniSheetBody(
      header: const OmniSheetHeader(title: 'Lọc'),
      footer: FilledButton(
        key: const ValueKey('kho-out-filter-apply'),
        onPressed: () => Navigator.of(context).pop((
          query: KhoOutQuery(
            days: _days,
            q: widget.initial.query.q,
            lotId: _lot,
            kindId: _kind,
          ),
          pay: _pay,
          lotCode: _lot == null ? null : _lotCode,
        )),
        child: Text(label, maxLines: 1),
      ),
      children: [
        OmniGroupHeader(title: 'Ngày giao'),
        OmniSegmented(
          key: const ValueKey('kho-out-filter-days'),
          labels: [for (final d in khoOutPeriods) '$d ngày'],
          index: khoOutPeriods.indexOf(_days).clamp(0, 2),
          onChanged: (i) => setState(() => _days = khoOutPeriods[i]),
        ),
        if (cost) ...[
          const SizedBox(height: OmniGroupSection.sheetGap),
          OmniGroupHeader(title: 'Thu tiền'),
          OmniSegmented(
            key: const ValueKey('kho-out-filter-pay'),
            labels: [for (final p in KhoOutPay.values) p.label],
            index: _pay.index,
            onChanged: (i) => setState(() => _pay = KhoOutPay.values[i]),
          ),
        ],
        if (widget.kinds.isNotEmpty || widget.lots.isNotEmpty) ...[
          const SizedBox(height: OmniGroupSection.sheetGap),
          OmniGroupSection(
            dividerIndent: 14,
            children: [
              if (widget.kinds.isNotEmpty)
                OmniGroupRow(
                  key: const ValueKey('kho-out-filter-kind'),
                  title: 'Loại hàng',
                  value:
                      widget.kinds
                          .where((k) => k.id == _kind)
                          .firstOrNull
                          ?.name ??
                      'Tất cả',
                  onTap: _pickKind,
                ),
              if (widget.lots.isNotEmpty)
                OmniGroupRow(
                  key: const ValueKey('kho-out-filter-lot'),
                  title: 'Lô',
                  value: _lotCode ?? 'Tất cả',
                  onTap: _pickLot,
                ),
            ],
          ),
        ],
        const SizedBox(height: OmniSpacing.xs),
      ],
    );
  }
}
