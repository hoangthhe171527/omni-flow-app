import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../application/kho_inbound_providers.dart';
import '../application/kho_moi_providers.dart';
import '../domain/inventory_format.dart';
import '../routes.dart';
import 'kho_purchase_forms.dart';
import 'widgets/inventory_ui.dart';
import 'widgets/kho_catalog_ui.dart';
import 'widgets/kho_moi_ui.dart';

/// Kỳ của sổ Nhập kho: tháng này · tháng trước · tuỳ chọn.
enum _Period { thisMonth, lastMonth, custom }

/// Nhập kho (KHO-4, artifact kho-in; web `inbound-page.tsx`): một sổ cho mọi
/// lần nhập — lô nhập khẩu, mua trong nước, thu mua của khách, nhập lẻ, hàng
/// mới, khách trả.
///
/// - Ô tìm mã chứng từ, serial, model + Quét serial.
/// - Viên Nguồn (sheet) rồi Tháng này · Tháng trước · Tuỳ chọn (khoảng ngày).
/// - Khối tổng: Giá trị nhập (`kho.cost`) · N lần nhập · Đàn từng cây · Hàng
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
  _Period _period = _Period.thisMonth;
  ({String from, String to})? _custom;

  KhoInQuery _query(String today) {
    final r = switch (_period) {
      _Period.thisMonth => khoMonthRange(today),
      _Period.lastMonth => khoMonthRange(khoPrevMonth(today)),
      _Period.custom => _custom ?? khoMonthRange(today),
    };
    return KhoInQuery(source: _source, q: _q, from: r.from, to: r.to);
  }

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
    final cur = _custom ?? khoMonthRange(today);
    final r = await showKhoRangeSheet(
      context,
      from: cur.from,
      to: cur.to,
      today: today,
    );
    if (r != null && mounted) {
      setState(() {
        _custom = r;
        _period = _Period.custom;
      });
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
    final thisMonth = int.parse(today.substring(5, 7));
    final lastMonth = int.parse(khoPrevMonth(today).substring(5, 7));
    final customLabel = _custom == null
        ? 'Tuỳ chọn'
        : '${KhoUi.dayMonth(_custom!.from)} – ${KhoUi.dayMonth(_custom!.to)}';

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
        bottom: OmniSearchBottom(
          key: ValueKey('kho-in-search-$_scanSeq'),
          fieldKey: const ValueKey('kho-in-search'),
          hint: 'Mã chứng từ, serial, model',
          initialValue: _q,
          onChanged: (v) => setState(() => _q = v.trim()),
          trailing: IconButton(
            key: const ValueKey('kho-in-scan'),
            tooltip: 'Quét serial',
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 44, height: 44),
            onPressed: _scan,
            icon: const Icon(LucideIcons.scanBarcode, size: OmniIconSize.md),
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
              OmniPillFilter(
                key: const ValueKey('kho-in-period'),
                padding: EdgeInsets.zero,
                semanticsLabel: 'Kỳ',
                leading: OmniFilterLeadPill(
                  key: const ValueKey('kho-in-source'),
                  label: 'Nguồn',
                  count: _source == null ? 0 : 1,
                  onTap: _pickSource,
                ),
                items: [
                  OmniPillFilterItem(
                    'Tháng $thisMonth',
                    key: const ValueKey('kho-in-this'),
                  ),
                  OmniPillFilterItem(
                    'Tháng $lastMonth',
                    key: const ValueKey('kho-in-last'),
                  ),
                  OmniPillFilterItem(
                    customLabel,
                    key: const ValueKey('kho-in-custom'),
                  ),
                ],
                index: _period.index,
                onChanged: (i) {
                  if (i == 2) {
                    _pickRange(today);
                  } else {
                    setState(() => _period = _Period.values[i]);
                  }
                },
              ),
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
              const SizedBox(height: OmniGroupSection.gap),
              ...docs.when(
                loading: () => const [InvSkeleton()],
                error: (e, _) => [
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
                data: (d) => _content(d, summary.valueOrNull, perms, today),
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
  ) {
    final live = [
      for (final x in d.items)
        if (!x.cancelled) x,
    ];
    // Lọc riêng Mua trong nước / Thu mua: máy chủ không tách được → cộng
    // trên danh sách (như web).
    final sum =
        s ??
        KhoDocsSummary(
          docs: live.length,
          units: live.fold(0, (a, x) => a + x.units),
          qty: live.fold(0, (a, x) => a + x.qty),
          cost: perms.cost
              ? live.fold<int>(0, (a, x) => a + (x.value ?? 0))
              : null,
        );
    final groups = khoInWeekGroups(d.items, today);
    return [
      OmniTotalCard(
        key: const ValueKey('kho-in-hero'),
        label: perms.cost ? 'Giá trị nhập' : 'Số lần nhập',
        trailingLabel: '${InventoryFormat.number(sum.docs)} lần nhập',
        amount: perms.cost
            ? KhoUi.vnd(sum.cost ?? 0)
            : InventoryFormat.number(sum.docs),
        stats: [
          OmniTotalStat(
            key: const ValueKey('kho-in-units'),
            value: KhoUi.units(sum.units),
            label: 'Đàn từng cây',
          ),
          OmniTotalStat(
            key: const ValueKey('kho-in-items'),
            value: KhoUi.pieces(sum.qty),
            label: 'Hàng mới',
          ),
        ],
      ),
      const SizedBox(height: OmniGroupSection.gap),
      if (d.items.isEmpty)
        const OmniEmptyState(
          key: ValueKey('kho-in-empty'),
          compact: true,
          icon: LucideIcons.arrowDownToLine,
          tone: OmniEmptyTone.neutral,
          title: 'Chưa có lần nhập nào',
          message:
              'Lô về kho, cây nhập lẻ, hàng mới và hàng khách trả đều hiện ở '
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
      if (d.total > d.items.length && _source == null)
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
      status: OmniStatusLabel(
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
