import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/nav/shell_bar_inset.dart';
import '../../../core/nav/shell_tab_routes.dart';
import '../../../core/search/omni_fold.dart';
import '../../../design/components/components.dart';
import '../application/kho_moi_providers.dart';
import '../domain/inventory_format.dart';
import '../domain/kho_lot_models.dart';
import '../domain/kho_moi_models.dart';
import '../routes.dart';
import 'widgets/inventory_ui.dart';
import 'widgets/kho_moi_ui.dart';

/// Hàng đã giao — Kho mới (web `/kho/out`, `OutPage`): mỗi dòng của phiếu
/// xuất XK (cây + hàng mới chung danh sách) trong 30 · 90 · 365 ngày; ô tổng
/// gộp ở server (trừ cây khách đã trả), số chính là tiền bán; lãi chỉ khi
/// có `kho.cost`.
/// Chạm cây mở chi tiết cây Kho mới. Danh sách nạp 100 phiếu mới nhất — vượt
/// thì báo thiếu, không cắt lặng.
///
/// Đợt 4 (KH-31, duyệt 04/12/2026 artifact app-0412 › Đã giao): viên đầu
/// "Lọc · N" mở sheet Loại + Lô (`lot_id`, `kind_id` trên `/kho/docs`), giá
/// trị đang lọc thành viên ✕; dòng có thêm "Loại · Lô". API cũ thiếu
/// `kho.dot4` → như cũ.
class KhoOutPage extends ConsumerStatefulWidget {
  const KhoOutPage({super.key});

  @override
  ConsumerState<KhoOutPage> createState() => _KhoOutPageState();
}

class _KhoOutPageState extends ConsumerState<KhoOutPage> {
  static const _periods = [30, 90, 365];
  int _days = 90;
  String _q = '';
  String? _lotId;
  String? _kindId;

  /// Mã lô đã chọn (viên "Lô …" khi danh sách phiếu chưa có dòng của lô).
  String? _lotCode;

  Future<void> _openFilters(KhoMeta meta) async {
    final lots = await ref
        .read(khoLotsProvider.future)
        .catchError((Object _) => const <KhoLot>[]);
    if (!mounted) return;
    final sel = await showOmniFilterSheet(
      context: context,
      groups: [
        OmniFilterGroup(
          id: 'kind',
          title: 'Loại',
          options: [for (final k in meta.kinds) OmniFilterOption(k.id, k.name)],
        ),
        if (lots.isNotEmpty)
          OmniFilterGroup(
            id: 'lot',
            title: 'Lô',
            options: [for (final l in lots) OmniFilterOption(l.id, l.code)],
          ),
      ],
      initial: {
        if (_kindId case final k?) 'kind': {k},
        if (_lotId case final l?) 'lot': {l},
      },
    );
    if (sel == null || !mounted) return;
    final lot = sel['lot']?.firstOrNull;
    setState(() {
      _kindId = sel['kind']?.firstOrNull;
      _lotId = lot;
      _lotCode = lots.where((l) => l.id == lot).firstOrNull?.code;
    });
  }

  /// Loại [kindId] và mọi loại con (API lọc `kind_id` gồm loại con).
  static Set<String> _kindTree(KhoMeta meta, String kindId) {
    final out = {kindId};
    var grew = true;
    while (grew) {
      grew = false;
      for (final k in meta.kinds) {
        if (k.parentId != null && out.contains(k.parentId) && out.add(k.id)) {
          grew = true;
        }
      }
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(khoMoiPermsProvider);
    final subPage = !ShellTabRoutes.reachable(context, InventoryRoutes.khoOut);
    void back() => GoRouter.maybeOf(context)?.goNamed(InventoryRoutes.khoStock);
    if (!perms.read) {
      return Scaffold(
        appBar: OmniAppBar(
          title: 'Hàng đã giao',
          fallbackBack: subPage ? back : null,
        ),
        body: const OmniEmptyState(
          icon: LucideIcons.lock,
          title: 'Chưa có quyền xem Kho',
        ),
      );
    }
    final dot4 = ref.watch(khoDot4Provider);
    final meta = ref.watch(khoMetaProvider).valueOrNull ?? const KhoMeta();
    final query = (
      days: _days,
      lotId: dot4 ? _lotId : null,
      kindId: dot4 ? _kindId : null,
    );
    final res = ref.watch(khoOutProvider(query));
    return Scaffold(
      appBar: OmniAppBar(
        title: 'Hàng đã giao',
        showAccount: !subPage,
        fallbackBack: subPage ? back : null,
        bottom: OmniSearchBottom(
          fieldKey: const ValueKey('kho-out-search'),
          hint: 'Serial, model, phiếu',
          onChanged: (v) => setState(() => _q = v),
        ),
      ),
      body: OmniAsyncView<KhoOut>(
        value: res,
        onRetry: () => ref.invalidate(khoOutProvider(query)),
        loading: const OmniSkeletonList(count: 6, height: 64),
        data: (out) => _list(context, out, perms, query, meta, dot4),
      ),
    );
  }

  Widget _list(
    BuildContext context,
    KhoOut out,
    KhoMoiPerms perms,
    KhoOutQuery query,
    KhoMeta meta,
    bool dot4,
  ) {
    final s = out.summary;
    final units = s.qty > 0
        ? '${KhoUi.units(s.units)} + ${InventoryFormat.number(s.qty)}'
        : KhoUi.units(s.units);
    // Server trả cả phiếu có ít nhất một dòng khớp: dòng khác lô / loại của
    // phiếu đó bỏ ở đây.
    final kinds = query.kindId == null ? null : _kindTree(meta, query.kindId!);
    final rows = [
      for (final r in out.rows)
        if (omniMatchesAny([r.name, r.serial, r.docCode], _q) &&
            (query.lotId == null || r.lotId == query.lotId) &&
            (kinds == null || kinds.contains(r.kindId)))
          r,
    ];
    final filters =
        (query.lotId != null ? 1 : 0) + (query.kindId != null ? 1 : 0);
    final active = <OmniActiveFilter>[
      if (query.kindId case final k?)
        (
          label: meta.kindName(k) ?? 'Loại',
          key: const ValueKey('kho-out-active-kind'),
          onRemove: () => setState(() => _kindId = null),
        ),
      if (query.lotId case final l?)
        (
          label:
              'Lô ${_lotCode ?? out.rows.where((r) => r.lotId == l).firstOrNull?.lotCode ?? ''}'
                  .trim(),
          key: const ValueKey('kho-out-active-lot'),
          onRemove: () => setState(() {
            _lotId = null;
            _lotCode = null;
          }),
        ),
    ];
    final router = GoRouter.maybeOf(context);
    return RefreshIndicator(
      onRefresh: () => ref.refresh(khoOutProvider(query).future),
      child: ListView(
        key: const ValueKey('kho-out-list'),
        physics: const AlwaysScrollableScrollPhysics(),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: EdgeInsets.fromLTRB(
          16,
          4,
          16,
          ShellBarInset.coveredBottom(context) + 24,
        ),
        children: [
          OmniPillFilter(
            key: const ValueKey('kho-out-period'),
            padding: EdgeInsets.zero,
            leading: dot4
                ? OmniFilterLeadPill(
                    key: const ValueKey('kho-out-filter'),
                    count: filters,
                    onTap: () => _openFilters(meta),
                  )
                : null,
            items: [for (final d in _periods) OmniPillFilterItem('$d ngày')],
            index: _periods.indexOf(_days),
            onChanged: (i) => setState(() => _days = _periods[i]),
          ),
          OmniActiveFilterRow(filters: active, padding: EdgeInsets.zero),
          const SizedBox(height: OmniGroupSection.gap),
          OmniTotalCard(
            key: const ValueKey('kho-out-total'),
            label: 'Đã giao',
            // Số chính là tiền bán (artifact app-0412 › Đã giao, duyệt
            // 04/12/2026); số cây + chiếc (không cộng chung một đơn vị) lùi
            // về chữ nhỏ bên phải. API không gửi giá bán → số cây làm số
            // chính như cũ.
            trailingLabel: s.price == null
                ? '${InventoryFormat.number(s.orders)} đơn'
                : units,
            amount: s.price == null ? units : KhoUi.vnd(s.price),
            stats: [
              if (perms.cost && s.profit != null)
                OmniTotalStat(
                  value: KhoUi.vnd(s.profit),
                  label: 'Lãi',
                  warning: s.profit! < 0,
                ),
            ],
          ),
          if (out.docTotal > out.rows.map((r) => r.docCode).toSet().length)
            Padding(
              padding: const EdgeInsets.only(top: OmniGroupSection.gap),
              child: OmniBanner(
                key: const ValueKey('kho-out-truncated'),
                tone: OmniBannerTone.warning,
                message:
                    'Đang hiện ${out.rows.map((r) => r.docCode).toSet().length} '
                    'phiếu mới nhất trên ${out.docTotal}. Xem đủ trên web.',
              ),
            ),
          const SizedBox(height: OmniGroupSection.gap),
          if (rows.isEmpty)
            _q.trim().isEmpty && filters == 0
                ? const OmniEmptyState(
                    compact: true,
                    icon: LucideIcons.clipboardCheck,
                    title: 'Chưa có hàng đã giao',
                  )
                : OmniEmptyState.filtered(
                    title: _q.trim().isEmpty
                        ? 'Không có dòng khớp bộ lọc'
                        : 'Không có dòng khớp "$_q"',
                  )
          else
            OmniGroupSection(
              dividerIndent: 16,
              trailingTitle: Text(
                '${rows.length} dòng',
                style: invMuted(context),
              ),
              children: [
                for (final r in rows)
                  OmniMoneyRow(
                    key: ValueKey('kho-out-${r.key}'),
                    title: r.qty > 1 ? '${r.name} × ${r.qty}' : r.name,
                    amount: r.price == null ? null : KhoUi.vnd(r.price),
                    subtitle: Text(
                      [
                        [
                          ?r.serial,
                          r.docCode,
                          InventoryFormat.dmy(r.date),
                        ].join(' · '),
                        // Dòng phụ "Loại · Lô" (Đợt 4, dòng XK mới có).
                        if (dot4)
                          [?meta.kindName(r.kindId), ?r.lotCode].join(' · '),
                      ].where((l) => l.isNotEmpty).join('\n'),
                      // Không cắt mất ngày giao.
                      maxLines: 3,
                    ),
                    status: r.returned
                        ? const OmniStatusLabel(
                            label: 'Khách trả',
                            tone: OmniTone.warning,
                          )
                        : null,
                    onTap: r.unitId == null || router == null
                        ? null
                        : () => router.pushNamed(
                            InventoryRoutes.khoUnit,
                            pathParameters: {'unitId': r.unitId!},
                          ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}
