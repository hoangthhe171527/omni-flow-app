import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/nav/shell_bar_inset.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../application/kho_providers.dart';
import '../application/kho_report_providers.dart';
import '../domain/inventory_format.dart';
import '../domain/kho_models.dart';
import '../domain/kho_report_models.dart';
import '../routes.dart';
import 'widgets/inventory_ui.dart';
import 'widgets/kho_catalog_ui.dart';
import 'widgets/kho_ui.dart';
import 'widgets/kho_report_ui.dart';

/// Tồn lâu (KHO-7, artifact kho-aged; web `reports/aged-page.tsx`): viên
/// "Kho · Loại" + Cây / Hàng mới; khối "Vốn quá ngưỡng" (thiếu `kho.cost`: số
/// cây) + tuổi tồn trung bình + 5 mốc tuổi như API (0–30 · 31–90 · 91–180 ·
/// 181–365 · trên 365); cây quá ngưỡng (xếp theo số ngày quá, "+13 ngày",
/// "ngưỡng 180"; cây khách trả tính từ ngày trả) và hàng mới quá ngưỡng (tuổi
/// từ lần bán gần nhất). Chạm cây → chi tiết cây; chạm hàng mới → thẻ kho của
/// mã. ⋯ Xuất Excel đúng cột web. Đọc `GET /kho/reports/aged`.
class KhoAgedPage extends ConsumerStatefulWidget {
  const KhoAgedPage({super.key});

  @override
  ConsumerState<KhoAgedPage> createState() => _KhoAgedPageState();
}

class _KhoAgedPageState extends ConsumerState<KhoAgedPage> {
  String? _wh;
  String? _kind;
  bool _items = false;
  bool _busy = false;

  ({String? warehouseId, String? kindId}) get _query =>
      (warehouseId: _wh, kindId: _kind);

  Future<void> _pickFilter(KhoMeta meta) async {
    final today = ref.read(khoTodayProvider);
    final r = await showKhoReportFilter(
      context,
      initial: KhoReportFilter(
        period: KhoPeriod.thisMonth(today),
        warehouseId: _wh,
        kindId: _kind,
      ),
      today: today,
      meta: meta,
      kinds: khoKindsNow(ref, meta),
      period: false,
      netHint: false,
      title: 'Lọc',
    );
    if (r != null && mounted) {
      setState(() {
        _wh = r.warehouseId;
        _kind = r.kindId;
      });
    }
  }

  Future<void> _more(BuildContext anchor, KhoAged? a, KhoMeta meta) async {
    final pick = await showKhoMenu(
      anchor,
      [
        khoMenuEntry(
          'export',
          LucideIcons.fileDown,
          'Xuất Excel',
          enabled:
              !_busy && a != null && (a.units.isNotEmpty || a.items.isNotEmpty),
        ),
      ],
      menuKey: const ValueKey('kho-aged-more-menu'),
      label: 'Thêm thao tác Tồn lâu',
    );
    if (pick != 'export' || a == null || !mounted) return;
    setState(() => _busy = true);
    await khoSaveExcel(
      context,
      ref,
      file: 'ton-lau-${a.asOf}.xlsx',
      sheet: 'Tồn lâu',
      rows: khoAgedExcelRows(
        a,
        meta,
        money: ref.read(khoPermsProvider).cost && a.over.value != null,
      ),
    );
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(khoPermsProvider);
    final meta = ref.watch(khoMetaProvider).valueOrNull ?? const KhoMeta();
    final res = perms.read ? ref.watch(khoAgedProvider(_query)) : null;
    final data = res?.valueOrNull;
    // Header sạch (duyệt 09/12/2026): ⋮ cuối hàng lọc, không trên thanh trên.
    final more = perms.read
        ? KhoMoreButton(
            key: const ValueKey('kho-aged-more'),
            onOpen: (a) => _more(a, data, meta),
          )
        : null;
    final appBar = khoReportAppBar(
      context,
      title: 'Tồn lâu',
      routeName: InventoryRoutes.khoAged,
    );
    if (!perms.read) {
      return Scaffold(
        appBar: appBar,
        body: const OmniEmptyState(
          icon: LucideIcons.lock,
          tone: OmniEmptyTone.neutral,
          title: 'Chưa có quyền xem Kho',
          message: 'Quản trị cấp quyền ở Cài đặt › Vai trò.',
        ),
      );
    }

    final List<Widget> slivers = switch (res!) {
      AsyncValue(:final error?) when data == null => [
        SliverToBoxAdapter(
          child: OmniErrorView(
            error: error,
            onRetry: () => ref.invalidate(khoAgedProvider(_query)),
          ),
        ),
      ],
      _ when data == null => [
        const SliverToBoxAdapter(child: InvSkeleton(count: 4, height: 64)),
      ],
      _ => _content(context, data, meta, perms.cost),
    };

    return Scaffold(
      appBar: appBar,
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(khoAgedProvider(_query).future),
        child: CustomScrollView(
          key: const ValueKey('kho-aged-scroll'),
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
                      key: const ValueKey('kho-aged-pills'),
                      padding: EdgeInsets.zero,
                      semanticsLabel: 'Lọc Tồn lâu',
                      trailing: more,
                      leading: OmniFilterLeadPill(
                        key: const ValueKey('kho-aged-scope'),
                        label: 'Kho · Loại',
                        count: (_wh == null ? 0 : 1) + (_kind == null ? 0 : 1),
                        onTap: () => _pickFilter(meta),
                      ),
                      items: [
                        OmniPillFilterItem(
                          Vocab.unitCap,
                          key: const ValueKey('kho-aged-tab-units'),
                          count: data?.unitsTotal,
                        ),
                        OmniPillFilterItem(
                          'Hàng mới',
                          key: const ValueKey('kho-aged-tab-items'),
                          count: data?.itemsTotal,
                        ),
                      ],
                      index: _items ? 1 : 0,
                      onChanged: (i) => setState(() => _items = i == 1),
                    ),
                  ),
                  const SliverToBoxAdapter(
                    child: SizedBox(height: OmniGroupSection.gap),
                  ),
                  ...slivers,
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _content(
    BuildContext context,
    KhoAged a,
    KhoMeta meta,
    bool cost,
  ) {
    final value = cost ? a.over.value : null;
    const labels = ['0–30', '31–90', '91–180', '181–365', 'trên 365'];
    final b = a.buckets;
    return [
      SliverToBoxAdapter(
        child: OmniTotalCard(
          key: const ValueKey('kho-aged-hero'),
          label: value != null
              ? 'Vốn quá ngưỡng'
              : '${Vocab.unitCap} quá ngưỡng',
          trailingLabel: a.avgDays == null
              ? (value != null ? KhoUi.units(a.over.qty) : null)
              : 'tuổi tồn TB ${a.avgDays} ngày',
          amount: value != null ? KhoUi.vnd(value) : KhoUi.units(a.over.qty),
          stats: [
            for (var i = 0; i < labels.length; i++)
              OmniTotalStat(
                key: ValueKey('kho-aged-bucket-$i'),
                value: InventoryFormat.number(b[i]),
                label: labels[i],
                warning: i >= 3 && b[i] > 0,
              ),
          ],
        ),
      ),
      const SliverToBoxAdapter(child: SizedBox(height: OmniGroupSection.gap)),
      if (!_items)
        if (a.units.isEmpty)
          SliverToBoxAdapter(
            child: OmniEmptyState(
              key: const ValueKey('kho-aged-empty'),
              compact: true,
              icon: LucideIcons.check,
              tone: OmniEmptyTone.neutral,
              title: 'Không có ${Vocab.unit} nào quá ngưỡng của loại.',
            ),
          )
        else
          OmniSliverGroup(
            key: const ValueKey('kho-aged-units'),
            title: '${Vocab.unitCap} quá ngưỡng',
            dividerIndent: 16,
            itemCount: a.units.length,
            itemBuilder: (context, i) => _unitRow(context, a.units[i], cost),
          )
      else if (a.items.isEmpty)
        const SliverToBoxAdapter(
          child: OmniEmptyState(
            key: ValueKey('kho-aged-items-empty'),
            compact: true,
            icon: LucideIcons.check,
            tone: OmniEmptyTone.neutral,
            title: 'Không có hàng mới nào quá ngưỡng của loại.',
          ),
        )
      else
        OmniSliverGroup(
          key: const ValueKey('kho-aged-items'),
          title: 'Hàng mới quá ngưỡng',
          dividerIndent: 16,
          itemCount: a.items.length,
          itemBuilder: (context, i) => _itemRow(context, a.items[i], cost),
        ),
      if (!_items && a.unitsTotal > a.units.length)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              '${InventoryFormat.number(a.units.length)}/'
              '${InventoryFormat.number(a.unitsTotal)} ${Vocab.unit}',
              textAlign: TextAlign.center,
              style: OmniType.caption.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
    ];
  }

  Widget _overPill(int over) =>
      OmniStatusLabel(label: '+$over ngày', tone: OmniTone.warning);

  Widget _unitRow(BuildContext context, KhoAgedUnit x, bool cost) {
    final u = x.unit;
    final days = u.days ?? 0;
    return OmniMoneyRow(
      key: ValueKey('kho-aged-unit-${u.id}'),
      title: u.name,
      // Có kho.cost: giá vốn (khớp tổng "Vốn quá ngưỡng"); thiếu quyền: giá lẻ.
      amount: KhoUi.vnd(cost ? u.cost : u.rt),
      subtitle: Text(
        [
          if (u.serial.isEmpty) 'Chưa có serial' else u.serial,
          if (x.sinceReturn || (x.since == null && u.returned))
            'khách trả ${KhoUi.dayMonth(x.since ?? u.returnedAt)}',
          '$days ngày',
          'ngưỡng ${u.agedDays}',
        ].join(' · '),
        style: TextStyle(fontFeatures: OmniType.tabular),
      ),
      subtitleMaxLines: 2,
      status: _overPill(x.overDays),
      onTap: () => GoRouter.maybeOf(
        context,
      )?.pushNamed(InventoryRoutes.khoUnit, pathParameters: {'unitId': u.id}),
    );
  }

  Widget _itemRow(BuildContext context, KhoAgedItem i, bool cost) {
    return OmniMoneyRow(
      key: ValueKey('kho-aged-item-${i.id}'),
      title: i.name,
      amount: cost && i.value != null
          ? KhoUi.vnd(i.value)
          : KhoUi.pieces(i.qty),
      subtitle: Text(
        [
          ?i.code,
          if (cost && i.value != null) KhoUi.pieces(i.qty),
          '${i.days} ngày',
          'ngưỡng ${i.threshold}',
          if (i.since != null)
            i.sinceSale
                ? 'bán gần nhất ${KhoUi.dayMonth(i.since)}'
                : 'nhập gần nhất ${KhoUi.dayMonth(i.since)}',
        ].join(' · '),
        style: TextStyle(fontFeatures: OmniType.tabular),
      ),
      subtitleMaxLines: 2,
      status: _overPill(i.overDays),
      onTap: () => GoRouter.maybeOf(
        context,
      )?.pushNamed(InventoryRoutes.khoCard, queryParameters: {'item': i.id}),
    );
  }
}

/// Hàng Excel của Tồn lâu — đúng cột web (`aged-page.tsx` exportRows): cây
/// quá ngưỡng rồi hàng mới quá ngưỡng.
List<Map<String, Object?>> khoAgedExcelRows(
  KhoAged a,
  KhoMeta meta, {
  required bool money,
}) {
  final multi = meta.multiWarehouse;
  return [
    for (final x in a.units)
      {
        'Hàng': x.unit.name,
        'Loại hàng': meta.kindName(x.unit.kindId) ?? '',
        'Serial': x.unit.serial,
        'Lô / nguồn': x.unit.lotText ?? '',
        if (multi) 'Kho': meta.warehouseName(x.unit.warehouseId) ?? '',
        'Tính từ': InventoryFormat.dmy(x.since ?? x.unit.receivedAt),
        'Ngày tồn': x.unit.days ?? '',
        'Ngưỡng': x.unit.agedDays,
        'Quá': x.overDays,
        'Tình trạng': x.unit.sale.label,
        if (money) 'Giá vốn (₫)': x.unit.cost ?? 0,
        'Giá bán lẻ': x.unit.rt ?? x.unit.ws ?? '',
      },
    for (final i in a.items)
      {
        'Hàng': i.name,
        'Loại hàng': meta.kindName(i.kindId) ?? '',
        'Serial': i.code ?? '',
        'Lô / nguồn': '',
        if (multi) 'Kho': '',
        'Tính từ': InventoryFormat.dmy(i.since),
        'Ngày tồn': i.days,
        'Ngưỡng': i.threshold,
        'Quá': i.overDays,
        'Tình trạng': '',
        if (money) 'Giá vốn (₫)': i.value ?? 0,
        'Giá bán lẻ': '',
        'Số lượng': i.qty,
      },
  ];
}
