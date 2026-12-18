import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/domain/industry_vocabulary.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../application/kho_inbound_providers.dart';
import '../application/kho_providers.dart';
import '../domain/inventory_format.dart';
import '../routes.dart';
import 'kho_purchase_forms.dart';
import 'widgets/inventory_ui.dart';
import 'widgets/kho_catalog_ui.dart';
import 'widgets/kho_doc_prices_sheet.dart';
import 'widgets/kho_ui.dart';

/// Nhập kho (KHO-4, artifact kho-in; web `inbound-page.tsx`): một sổ cho mọi
/// lần nhập — lô nhập khẩu, mua trong nước, thu mua của khách, nhập lẻ, hàng
/// mới, khách trả.
///
/// - Ô tìm mã chứng từ, serial, model + Quét serial.
/// - Nút lọc Nguồn trong ô tìm (sheet) — Lọc gọn, duyệt 09/12/2026.
/// - Khối tổng, đầu thẻ là kỳ "Tháng 12/2026 ⌄ ‹ ›" (chạm tên → khoảng ngày
///   tuỳ chọn): Giá trị nhập (`kho.cost`) · N lần nhập · Đàn từng cây · Hàng
///   mới (`GET /kho/docs/summary`, mọi chứng từ khớp lọc, bỏ phiếu huỷ).
/// - Chứng từ chia theo tuần; chạm lô → lô, phiếu mua → chi tiết phiếu (màn
///   con, giữ tab), nhập lẻ → cây.
/// - Khay "Nhập hàng": Nhận lô hàng · Mua trong nước · Thu mua của khách ·
///   Nhập lẻ 1 cây · Nhập hàng mới (mỗi mục theo quyền API).
class KhoInPage extends ConsumerStatefulWidget {
  const KhoInPage({super.key});

  @override
  ConsumerState<KhoInPage> createState() => _KhoInPageState();
}

class _KhoInPageState extends ConsumerState<KhoInPage> {
  KhoInSource? _source;
  String _q = '';
  int _scanSeq = 0;

  /// Ngày bất kỳ trong tháng đang xem (`YYYY-MM-DD`); null = tháng này.
  String? _month;
  ({String from, String to})? _custom;

  ({String from, String to}) _range(String today) =>
      _custom ?? khoMonthRange(_month ?? today);

  KhoInQuery _query(String today) {
    final r = _range(today);
    return KhoInQuery(source: _source, q: _q, from: r.from, to: r.to);
  }

  /// ‹ › đi theo tháng (từ khoảng tuỳ chọn thì lấy tháng của ngày đầu).
  void _step(String today, int delta) => setState(() {
    _month = khoShiftMonth(_custom?.from ?? _month ?? today, delta);
    _custom = null;
  });

  Future<void> _pickSource() async {
    final r = await showInvOptions<KhoInSource>(
      context: context,
      title: 'Nguồn',
      allLabel: 'Tất cả nguồn',
      options: [for (final s in KhoInSource.values) (s, s.label)],
      selected: _source,
    );
    if (r != null && mounted) setState(() => _source = r.value);
  }

  Future<void> _pickRange(String today) async {
    final cur = _range(today);
    final r = await showKhoRangeSheet(
      context,
      from: cur.from,
      to: cur.to,
      today: today,
    );
    if (r != null && mounted) {
      setState(() => _custom = r);
    }
  }

  Future<void> _scan() async {
    final code = await showOmniBarcodeScanner(
      context,
      title: 'Quét serial',
      manualTitle: 'Nhập serial',
    );
    if (code == null || code.trim().isEmpty || !mounted) return;
    setState(() {
      _q = code.trim();
      _scanSeq++;
    });
  }

  void _open(KhoInDoc d) {
    final router = GoRouter.maybeOf(context);
    switch (d.type) {
      case 'LO' when d.lotId != null:
        router?.pushNamed(
          InventoryRoutes.khoLot,
          pathParameters: {'lotId': d.lotId!},
        );
      case 'PM':
        khoPushSub(context, 'p/${d.id}');
      case 'NL' when d.lines.firstOrNull?.unitId != null:
        router?.pushNamed(
          InventoryRoutes.khoUnit,
          pathParameters: {'unitId': d.lines.first.unitId!},
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(khoInboundPermsProvider);
    if (!perms.read) {
      return const Scaffold(
        appBar: OmniAppBar(title: 'Nhập kho'),
        body: OmniEmptyState(
          key: ValueKey('kho-in-denied'),
          icon: LucideIcons.lock,
          tone: OmniEmptyTone.neutral,
          title: 'Chưa có quyền xem Kho',
          message: 'Quản trị cấp quyền ở Cài đặt › Vai trò.',
        ),
      );
    }
    final today = ref.watch(khoTodayProvider);
    final query = _query(today);
    final docs = ref.watch(khoInDocsProvider(query));
    final summary = ref.watch(khoInSummaryProvider(query));
    final period = KhoPeriodBar(
      keyPrefix: 'kho-in',
      range: _range(today),
      custom: _custom != null,
      today: today,
      onPickRange: () => _pickRange(today),
      onStep: (d) => _step(today, d),
    );

    final dock = perms.canInbound
        ? OmniBottomDock(
            key: const ValueKey('kho-in-dock'),
            action: Builder(
              builder: (anchor) => FilledButton(
                key: const ValueKey('kho-in-add'),
                onPressed: () {
                  final box = anchor.findRenderObject() as RenderBox?;
                  if (box == null || !box.hasSize) return;
                  showKhoInboundMenu(
                    box.localToGlobal(Offset.zero) & box.size,
                    context,
                    perms,
                  );
                },
                child: const Text('Nhập hàng', maxLines: 1),
              ),
            ),
          )
        : null;

    return Scaffold(
      appBar: OmniAppBar(
        title: 'Nhập kho',
        tabs: OmniPageTabs.of(context, InventoryRoutes.khoIn),
        bottom: OmniSearchBottom(
          key: ValueKey('kho-in-search-$_scanSeq'),
          fieldKey: const ValueKey('kho-in-search'),
          hint: 'Mã chứng từ, serial, model',
          initialValue: _q,
          onChanged: (v) => setState(() => _q = v.trim()),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                key: const ValueKey('kho-in-scan'),
                tooltip: 'Quét serial',
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(
                  width: 44,
                  height: 44,
                ),
                onPressed: _scan,
                icon: const Icon(
                  LucideIcons.scanBarcode,
                  size: OmniIconSize.md,
                ),
              ),
              OmniSearchFilterButton(
                key: const ValueKey('kho-in-source'),
                semanticsLabel: _source == null
                    ? 'Lọc nguồn'
                    : 'Lọc nguồn · đang bật 1',
                activeFilters: _source == null ? 0 : 1,
                onPressed: _pickSource,
              ),
            ],
          ),
        ),
      ),
      body: OmniDockLayer(
        dock: dock,
        body: RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(khoInDocsProvider(query));
            ref.invalidate(khoInSummaryProvider(query));
          },
          child: ListView(
            key: const ValueKey('kho-in-list'),
            physics: const AlwaysScrollableScrollPhysics(),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: EdgeInsets.fromLTRB(
              OmniSpacing.lg,
              OmniSpacing.xs,
              OmniSpacing.lg,
              dock == null
                  ? OmniFabLayer.listBottom(context, hasFab: false)
                  : OmniDockLayer.listBottom(context),
            ),
            children: [
              if (_source case final s?)
                OmniActiveFilterRow(
                  padding: EdgeInsets.zero,
                  filters: [
                    (
                      label: s.label,
                      key: const ValueKey('kho-in-active-source'),
                      onRemove: () => setState(() => _source = null),
                    ),
                  ],
                ),
              const SizedBox(height: OmniSpacing.sm),
              ...docs.when(
                loading: () => const [InvSkeleton()],
                error: (e, _) => [
                  period,
                  OmniEmptyState(
                    key: const ValueKey('kho-in-error'),
                    compact: true,
                    icon: LucideIcons.circleAlert,
                    tone: OmniEmptyTone.neutral,
                    title: 'Không tải được sổ nhập kho',
                    message: InvUi.error(e),
                    actionLabel: 'Thử lại',
                    onAction: () => ref.invalidate(khoInDocsProvider(query)),
                  ),
                ],
                data: (d) =>
                    _content(d, summary.valueOrNull, perms, today, period),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _content(
    ({List<KhoInDoc> items, int total}) d,
    KhoDocsSummary? s,
    KhoInboundPerms perms,
    String today,
    Widget period,
  ) {
    // Khối tổng chỉ đọc từ máy chủ (`/kho/docs/summary`, cùng lọc kể cả
    // nguồn phiếu mua — API #278); đang tải / lỗi thì "—", không cộng trên
    // trang 100 dòng đã tải.
    final groups = khoInWeekGroups(d.items, today);
    return [
      OmniTotalCard(
        key: const ValueKey('kho-in-hero'),
        header: period,
        label: perms.cost ? 'Giá trị nhập' : 'Số lần nhập',
        trailingLabel: s == null
            ? '— lần nhập'
            : '${InventoryFormat.number(s.docs)} lần nhập',
        amount: s == null
            ? '—'
            : perms.cost
            ? KhoUi.vnd(s.cost ?? 0)
            : InventoryFormat.number(s.docs),
        stats: [
          OmniTotalStat(
            key: const ValueKey('kho-in-units'),
            value: s == null ? '—' : KhoUi.units(s.units),
            label: '${Vocab.goodsCap} từng ${Vocab.unit}',
          ),
          OmniTotalStat(
            key: const ValueKey('kho-in-items'),
            value: s == null ? '—' : KhoUi.pieces(s.qty),
            label: 'Hàng mới',
          ),
        ],
      ),
      const SizedBox(height: OmniGroupSection.gap),
      if (d.items.isEmpty)
        OmniEmptyState(
          key: const ValueKey('kho-in-empty'),
          compact: true,
          icon: LucideIcons.arrowDownToLine,
          tone: OmniEmptyTone.neutral,
          title: 'Chưa có lần nhập nào',
          message:
              'Lô về kho, ${Vocab.unit} nhập lẻ, hàng mới và hàng khách trả đều hiện ở '
              'đây.',
        ),
      for (final g in groups) ...[
        OmniGroupSection(
          key: ValueKey('kho-in-week-${g.label}'),
          title: g.label,
          trailingTitle: Text(
            '${g.docs.length} lần',
            style: OmniType.caption.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          dividerIndent: 16,
          children: [
            for (final x in g.docs)
              KhoInDocRow(
                key: ValueKey('kho-in-doc-${x.id}'),
                doc: x,
                onTap: switch (x.type) {
                  // Bản Chính 5B-3: NK chờ giá → điền giá ngay (NK không
                  // có màn chi tiết).
                  'NK' when x.awaitingPrice && perms.cost =>
                    () => showKhoDocPricesSheet(
                      context,
                      id: x.id,
                      code: x.code,
                      lines: x.priceLines,
                    ),
                  'LO' when x.lotId != null => () => _open(x),
                  'PM' => () => _open(x),
                  'NL' when x.lines.firstOrNull?.unitId != null => () => _open(
                    x,
                  ),
                  _ => null,
                },
              ),
          ],
        ),
        const SizedBox(height: OmniGroupSection.gap),
      ],
      if (d.total > d.items.length)
        Text(
          'Hiện ${d.items.length}/${d.total} lần nhập mới nhất. Chọn kỳ ngắn '
          'hơn để xem đủ.',
          style: OmniType.caption.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
    ];
  }
}

/// Một chứng từ nhập: "LO-0043 · Nhận lô NK43819" · số cây / chiếc · ngày ·
/// bên bán · nhãn nguồn (phiếu huỷ gạch ngang).
class KhoInDocRow extends StatelessWidget {
  const KhoInDocRow({super.key, required this.doc, this.onTap});

  final KhoInDoc doc;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final d = doc;
    final src = d.source;
    final what = switch (d.type) {
      'LO' => 'Nhận lô ${d.lotCode ?? ''}'.trim(),
      'PM' => src?.label ?? 'Mua',
      _ => d.goods,
    };
    final amount = [
      if (d.units > 0) KhoUi.units(d.units),
      if (d.qty > 0) KhoUi.pieces(d.qty),
    ].join(' · ');
    return OmniMoneyRow(
      title: what.isEmpty ? d.code : '${d.code} · $what',
      amount: amount.isEmpty ? null : amount,
      struck: d.cancelled,
      subtitle: Text(
        [
          KhoUi.dayMonth(d.date),
          if ((d.party ?? '').isNotEmpty) d.party!,
          // Phiếu mua: tên cây (ít dòng); lô nhiều cây chỉ ghi số cây.
          if (d.type == 'PM' && d.goods.isNotEmpty) d.goods,
        ].join(' · '),
        maxLines: 2,
      ),
      subtitleMaxLines: 2,
      status: d.awaitingPrice && !d.cancelled
          ? const OmniStatusLabel(label: 'Chờ giá', tone: OmniTone.warning)
          : OmniStatusLabel(
              label: d.cancelled ? 'Đã huỷ' : (src?.label ?? d.type),
            ),
      onTap: onTap,
    );
  }
}

/// Tuỳ chọn khoảng ngày (sổ Nhập kho, Chuyển kho — KHO-5): trả `{from, to}`
/// `YYYY-MM-DD` hoặc null khi đóng.
Future<({String from, String to})?> showKhoRangeSheet(
  BuildContext context, {
  required String from,
  required String to,
  required String today,
}) => showOmniSheet<({String from, String to})>(
  context: context,
  builder: (_) => _RangeSheet(from: from, to: to, today: today),
);

/// Tuỳ chọn khoảng ngày của sổ Nhập kho.
class _RangeSheet extends StatefulWidget {
  const _RangeSheet({
    required this.from,
    required this.to,
    required this.today,
  });

  final String from;
  final String to;
  final String today;

  @override
  State<_RangeSheet> createState() => _RangeSheetState();
}

class _RangeSheetState extends State<_RangeSheet> {
  late String _from = widget.from;
  late String _to = widget.to;

  Future<void> _pick(bool from) async {
    final today = DateTime.parse(widget.today);
    final cur = DateTime.parse(from ? _from : _to);
    final d = await pickOmniDate(
      context: context,
      initialDate: cur.isAfter(today) ? today : cur,
      firstDate: DateTime(2000),
      lastDate: DateTime(today.year + 1, 12, 31),
      helpText: from ? 'Từ ngày' : 'Đến ngày',
    );
    if (d == null || !mounted) return;
    setState(() {
      final v = InventoryFormat.isoDay(d);
      if (from) {
        _from = v;
        if (_to.compareTo(v) < 0) _to = v;
      } else {
        _to = v;
        if (_from.compareTo(v) > 0) _from = v;
      }
    });
  }

  @override
  Widget build(BuildContext context) => OmniSheetBody(
    header: const OmniSheetHeader(title: 'Tuỳ chọn khoảng ngày'),
    footer: FilledButton(
      key: const ValueKey('kho-in-range-apply'),
      onPressed: () => Navigator.of(context).pop((from: _from, to: _to)),
      child: const Text('Áp dụng', maxLines: 1),
    ),
    children: [
      OmniGroupSection(
        children: [
          OmniGroupRow(
            key: const ValueKey('kho-in-range-from'),
            title: 'Từ ngày',
            value: InventoryFormat.dmy(_from),
            onTap: () => _pick(true),
          ),
          OmniGroupRow(
            key: const ValueKey('kho-in-range-to'),
            title: 'Đến ngày',
            value: InventoryFormat.dmy(_to),
            onTap: () => _pick(false),
          ),
        ],
      ),
    ],
  );
}

/// Kỳ "Tháng 12/2026 ⌄ ‹ ›" của sổ Kho (Lọc gọn, duyệt 09/12/2026) — thay
/// hàng chip Tháng này · Tháng trước · Tuỳ chọn. Chạm tên → khoảng ngày tuỳ
/// chọn; ‹ › đi theo tháng, không đi quá tháng này. Khoá: `<keyPrefix>-period`,
/// `-custom` (tên kỳ), `-prev`, `-next`.
class KhoPeriodBar extends StatelessWidget {
  const KhoPeriodBar({
    super.key,
    required this.keyPrefix,
    required this.range,
    required this.custom,
    required this.today,
    required this.onPickRange,
    required this.onStep,
  });

  final String keyPrefix;
  final ({String from, String to}) range;
  final bool custom;
  final String today;
  final VoidCallback onPickRange;
  final ValueChanged<int> onStep;

  @override
  Widget build(BuildContext context) {
    final label = custom
        ? '${KhoUi.dayMonth(range.from)} – ${KhoUi.dayMonth(range.to)}'
        : 'Tháng ${int.parse(range.from.substring(5, 7))}/'
              '${range.from.substring(0, 4)}';
    final atLatest =
        !custom && range.from.substring(0, 7) == today.substring(0, 7);
    return OmniPeriodBar(
      key: ValueKey('$keyPrefix-period'),
      label: label,
      labelKey: ValueKey('$keyPrefix-custom'),
      labelTooltip: 'Chọn khoảng ngày',
      labelSemantics: '$label, chọn khoảng ngày',
      onTapLabel: onPickRange,
      prevKey: ValueKey('$keyPrefix-prev'),
      nextKey: ValueKey('$keyPrefix-next'),
      prevTooltip: 'Tháng trước',
      nextTooltip: 'Tháng sau',
      onPrev: () => onStep(-1),
      onNext: atLatest ? null : () => onStep(1),
    );
  }
}
