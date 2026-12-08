import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/nav/shell_tab_routes.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../application/nk_providers.dart';
import '../domain/nk_customs.dart';
import '../domain/nk_format.dart';
import '../domain/nk_models.dart';
import '../routes.dart';
import 'widgets/nk_nav.dart';

/// Tông nhãn tình trạng tờ khai (web `STATUS_TONE`).
OmniTone nkCustomsTone(String status) => switch (status) {
  'cleared' => OmniTone.success,
  'declared' => OmniTone.info,
  _ => OmniTone.neutral,
};

/// Hải quan (artifact nk-customs, duyệt 07/12/2026; web `customs-page.tsx`):
/// tờ khai của từng lô từ chặng "Đã xuất cảng". Ô tìm (mã lô, NCC, số tờ
/// khai, số C/O, giấy nộp thuế) + Lọc (tình trạng, chi phí lô, C/O, NCC) thay
/// lọc từng cột của bảng web. Thẻ tổng (`kho.cost`): Thuế nhập khẩu · VAT NK
/// (vào / không vào giá vốn theo cài đặt) · Phí hải quan, lưu bãi · Lô chưa có
/// tờ khai (chạm để lọc). Danh sách chia nhóm Chưa khai · Đã khai · Đã thông
/// quan (nhóm cuối gọn thành một dòng "N lô ›"). Mỗi lô: số tờ khai, ngày,
/// C/O, "Đã đưa vào / Chưa đưa vào" chi phí lô; có `kho.cost` thêm trị giá,
/// thuế, VAT ("đã vào HĐ đầu vào"), phí. Chạm lô mở Tờ khai NGAY dưới màn này.
class NkCustomsPage extends ConsumerStatefulWidget {
  const NkCustomsPage({super.key});

  @override
  ConsumerState<NkCustomsPage> createState() => _NkCustomsPageState();
}

class _NkCustomsPageState extends ConsumerState<NkCustomsPage> {
  String _q = '';
  NkCustomsFilter _f = nkNoCustomsFilter;
  bool _notDeclared = false;
  bool _showCleared = false;

  int get _activeFilters => [
    _f.status,
    _f.costs,
    _f.co,
    _f.supplierId,
  ].where((v) => v != null).length;

  Future<void> _filter(List<NkLot> rows) async {
    final suppliers = <String, String>{
      for (final l in rows) ?l.supplierId: l.supplierName ?? '',
    };
    final forms = {for (final l in rows) ?l.customs?.coForm}.toList()..sort();
    NkCustomsFilter of(Map<String, Set<String>> sel) => (
      status: sel['status']?.firstOrNull,
      costs: sel['costs']?.firstOrNull,
      co: sel['co']?.firstOrNull,
      supplierId: sel['supplier']?.firstOrNull,
    );
    final picked = await showOmniFilterSheet(
      context: context,
      resultNoun: 'lô',
      groups: [
        OmniFilterGroup(
          id: 'status',
          title: 'Tình trạng',
          options: [
            for (final e in nkCustomsStatuses.entries)
              OmniFilterOption(e.key, e.value),
          ],
        ),
        const OmniFilterGroup(
          id: 'costs',
          title: 'Chi phí lô',
          options: [
            OmniFilterOption('added', 'Đã đưa vào'),
            OmniFilterOption('notAdded', 'Chưa đưa vào'),
          ],
        ),
        OmniFilterGroup(
          id: 'co',
          title: 'C/O',
          options: [
            const OmniFilterOption('none', 'Không có'),
            for (final f in forms) OmniFilterOption(f, nkCoLabel(f)),
          ],
        ),
        if (suppliers.length > 1)
          OmniFilterGroup(
            id: 'supplier',
            title: 'Nhà cung cấp',
            options: [
              for (final e in suppliers.entries)
                OmniFilterOption(e.key, e.value),
            ],
          ),
      ],
      initial: {
        if (_f.status case final v?) 'status': {v},
        if (_f.costs case final v?) 'costs': {v},
        if (_f.co case final v?) 'co': {v},
        if (_f.supplierId case final v?) 'supplier': {v},
      },
      countResults: (sel) => nkCustomsFiltered(
        rows,
        of(sel),
        notDeclaredOnly: _notDeclared,
      ).length,
    );
    if (picked == null || !mounted) return;
    setState(() => _f = of(picked));
  }

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(nkPermsProvider);
    final lots = ref.watch(nkLotsProvider);
    final rows = nkCustomsRows(lots.valueOrNull ?? const []);
    final subPage = !ShellTabRoutes.reachable(context, ImportRoutes.customs);
    return Scaffold(
      appBar: OmniAppBar(
        title: 'Hải quan',
        showAccount: !subPage,
        fallbackBack: subPage
            ? () => GoRouter.maybeOf(context)?.go(ImportRoutes.trackPath)
            : null,
        bottom: perms.read
            ? OmniSearchBottom(
                fieldKey: const ValueKey('nk-cus-search'),
                hint: 'Tìm lô, số tờ khai',
                onChanged: (v) => setState(() => _q = v),
                onFilter: () => _filter(rows),
                activeFilters: _activeFilters,
                filterKey: const ValueKey('nk-cus-filter'),
              )
            : null,
      ),
      body: OmniFabLayer(
        body: !perms.read
            ? const OmniEmptyState(
                icon: LucideIcons.lock,
                tone: OmniEmptyTone.neutral,
                title: 'Chưa có quyền xem Nhập khẩu',
                message: 'Quản trị cấp quyền ở Cài đặt › Vai trò.',
              )
            : OmniAsyncView<List<NkLot>>(
                value: lots,
                onRetry: () => ref.invalidate(nkLotsProvider),
                loading: const OmniSkeletonList(count: 6, height: 72),
                data: (_) => _list(context, perms, rows),
              ),
      ),
    );
  }

  Widget _list(BuildContext context, NkPerms perms, List<NkLot> rows) {
    final filtered = nkCustomsFiltered(rows, _f, notDeclaredOnly: _notDeclared);
    final shown = nkCustomsSearch(filtered, _q);
    final sum = NkCustomsSummary.of(rows);
    final vatInto = ref.watch(nkSettingsProvider).valueOrNull?.vatIntoCost;
    final narrowed = _q.trim().isNotEmpty || _activeFilters > 0 || _notDeclared;
    final groups = [
      for (final st in nkCustomsStatuses.keys)
        (
          status: st,
          lots: [
            for (final l in shown)
              if (nkCustomsStatusOf(l) == st) l,
          ],
        ),
    ];
    return RefreshIndicator(
      onRefresh: () => ref.refresh(nkLotsProvider.future),
      child: ListView(
        key: const ValueKey('nk-cus-list'),
        physics: const AlwaysScrollableScrollPhysics(),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: EdgeInsets.fromLTRB(
          16,
          4,
          16,
          OmniFabLayer.listBottom(context, hasFab: false),
        ),
        children: [
          if (perms.cost && rows.isNotEmpty) ...[
            OmniTotalCard(
              key: const ValueKey('nk-cus-total'),
              label: 'Thuế nhập khẩu',
              trailingLabel: '${NkFormat.number(sum.lots)} lô',
              amount: NkFormat.vnd(sum.duty),
              stats: [
                OmniTotalStat(
                  key: const ValueKey('nk-cus-vat'),
                  value: NkFormat.vnd(sum.vat),
                  label: switch (vatInto) {
                    true => 'VAT NK · tính vào giá vốn lô',
                    false => 'VAT NK · không tính vào giá vốn',
                    null => 'VAT nhập khẩu',
                  },
                ),
                OmniTotalStat(
                  key: const ValueKey('nk-cus-fee'),
                  value: NkFormat.vnd(sum.fee),
                  label: 'Phí hải quan, lưu bãi',
                ),
                OmniTotalStat(
                  key: const ValueKey('nk-cus-undeclared'),
                  value: '${NkFormat.number(sum.notDeclared.length)} lô',
                  label: 'Lô chưa có tờ khai',
                  warning: sum.notDeclared.isNotEmpty,
                  active: _notDeclared,
                  onTap: sum.notDeclared.isNotEmpty || _notDeclared
                      ? () => setState(() => _notDeclared = !_notDeclared)
                      : null,
                ),
              ],
            ),
            const SizedBox(height: OmniGroupSection.gap),
          ],
          if (rows.isEmpty)
            OmniEmptyState(
              compact: true,
              icon: LucideIcons.fileText,
              title: 'Chưa có lô nào cần khai',
              message:
                  'Lô từ chặng "${Vocab.catalogs.stageLabel('departed') ?? 'Đã xuất cảng'}" trở đi hiện ở đây.',
            )
          else if (shown.isEmpty)
            OmniEmptyState.filtered(
              title: _q.trim().isEmpty
                  ? 'Không có lô khớp bộ lọc'
                  : 'Không có lô khớp "${_q.trim()}"',
              onAction: () => setState(() {
                _f = nkNoCustomsFilter;
                _notDeclared = false;
              }),
            )
          else
            for (final g in groups)
              if (g.lots.isNotEmpty) ..._group(context, perms, g, narrowed),
        ],
      ),
    );
  }

  /// Một nhóm tình trạng. Nhóm "Đã thông quan" gọn thành một dòng "N lô ›"
  /// khi không tìm / lọc (artifact nk-customs) — chạm để mở.
  List<Widget> _group(
    BuildContext context,
    NkPerms perms,
    ({String status, List<NkLot> lots}) g,
    bool narrowed,
  ) {
    final label = nkCustomsStatuses[g.status]!;
    final folded = g.status == 'cleared' && !narrowed && !_showCleared;
    return [
      if (folded)
        OmniGroupSection(
          key: const ValueKey('nk-cus-cleared'),
          children: [
            OmniGroupRow(
              key: const ValueKey('nk-cus-cleared-open'),
              title: label,
              value: '${NkFormat.number(g.lots.length)} lô',
              onTap: () => setState(() => _showCleared = true),
            ),
          ],
        )
      else
        OmniGroupSection(
          key: ValueKey('nk-cus-group-${g.status}'),
          title: '$label · ${NkFormat.number(g.lots.length)}',
          dividerIndent: 16,
          children: [
            for (final l in g.lots)
              _CustomsRow(
                key: ValueKey('nk-cus-lot-${l.id}'),
                lot: l,
                perms: perms,
                onTap: () => nkPushSub<void>(context, l.id),
              ),
          ],
        ),
      const SizedBox(height: OmniGroupSection.gap),
    ];
  }
}

/// Một lô trên màn Hải quan. Chưa khai: chặng + ngày + đại lý. Đã khai: số tờ
/// khai, ngày, C/O, chi phí lô; có `kho.cost` thêm số tiền (thuế + VAT + phí)
/// và dòng trị giá, thuế, VAT, phí.
class _CustomsRow extends StatelessWidget {
  const _CustomsRow({
    super.key,
    required this.lot,
    required this.perms,
    required this.onTap,
  });

  final NkLot lot;
  final NkPerms perms;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l = lot;
    final c = l.customs;
    final st = nkCustomsStatusOf(l);
    String day(String v) => NkFormat.dayMonth(v);
    // Tờ khai đã có số (null = chưa khai).
    final d = c != null && c.declared ? c : null;
    final lines = <String>[
      if (d == null)
        [
          switch (l.stage) {
            NkStage.atPort || NkStage.clearing => [
              l.stage.short,
              if (l.ata ?? l.eta case final v?) day(v),
            ].join(' '),
            _ => l.eta == null ? l.stage.short : 'ETA ${day(l.eta!)}',
          },
          ?l.forwarderName,
        ].join(' · ')
      else
        [
          ?l.supplierName,
          if (d.date case final v?) day(v),
          if (d.coForm case final f?)
            ['C/O ${nkCoLabel(f)}', ?d.coNo].join(' '),
          d.costAdded ? 'Đã đưa vào chi phí' : 'Chưa đưa vào chi phí',
        ].join(' · '),
      if (d != null && perms.cost)
        [
          if ((d.value ?? 0) > 0) 'Trị giá ${NkFormat.vnd(d.value!)}',
          if (d.duty case final v?) 'Thuế ${NkFormat.vnd(v)}',
          if (d.vat case final v?)
            'VAT ${NkFormat.vnd(v)}'
                '${perms.vin && v > 0 ? ' (đã vào HĐ đầu vào)' : ''}',
          if (d.fee case final v?) 'Phí ${NkFormat.vnd(v)}',
        ].join(' · '),
    ].where((s) => s.isNotEmpty).toList();
    final total = (c?.duty ?? 0) + (c?.vat ?? 0) + (c?.fee ?? 0);
    return OmniMoneyRow(
      title: [l.code, d != null ? d.no : l.supplierName].nonNulls.join(' · '),
      amount: !perms.cost
          ? null
          : d != null && total > 0
          ? NkFormat.vnd(total)
          : '—',
      subtitle: Text(
        lines.join('\n'),
        maxLines: 6,
        style: TextStyle(fontFeatures: OmniType.tabular),
      ),
      subtitleMaxLines: 6,
      status: OmniStatusLabel(
        label: nkCustomsStatuses[st]!,
        tone: nkCustomsTone(st),
      ),
      onTap: onTap,
    );
  }
}
