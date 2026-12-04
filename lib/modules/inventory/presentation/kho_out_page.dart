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
import '../routes.dart';
import 'widgets/inventory_ui.dart';
import 'widgets/kho_moi_ui.dart';

/// Hàng đã giao — Kho mới (web `/kho/out`, `OutPage`): mỗi dòng của phiếu
/// xuất XK (cây + hàng mới chung danh sách) trong 30 · 90 · 365 ngày; ô tổng
/// gộp ở server (trừ cây khách đã trả); giá vốn, lãi chỉ khi có `kho.cost`.
/// Chạm cây mở chi tiết cây Kho mới. Danh sách nạp 100 phiếu mới nhất — vượt
/// thì báo thiếu, không cắt lặng.
class KhoOutPage extends ConsumerStatefulWidget {
  const KhoOutPage({super.key});

  @override
  ConsumerState<KhoOutPage> createState() => _KhoOutPageState();
}

class _KhoOutPageState extends ConsumerState<KhoOutPage> {
  static const _periods = [30, 90, 365];
  int _days = 90;
  String _q = '';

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
    final res = ref.watch(khoOutProvider(_days));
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
        onRetry: () => ref.invalidate(khoOutProvider(_days)),
        loading: const OmniSkeletonList(count: 6, height: 64),
        data: (out) => _list(context, out, perms),
      ),
    );
  }

  Widget _list(BuildContext context, KhoOut out, KhoMoiPerms perms) {
    final s = out.summary;
    final rows = [
      for (final r in out.rows)
        if (omniMatchesAny([r.name, r.serial, r.docCode], _q)) r,
    ];
    final router = GoRouter.maybeOf(context);
    return RefreshIndicator(
      onRefresh: () => ref.refresh(khoOutProvider(_days).future),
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
            items: [for (final d in _periods) OmniPillFilterItem('$d ngày')],
            index: _periods.indexOf(_days),
            onChanged: (i) => setState(() => _days = _periods[i]),
          ),
          const SizedBox(height: OmniGroupSection.gap),
          OmniTotalCard(
            key: const ValueKey('kho-out-total'),
            label: 'Đã giao',
            trailingLabel: '${InventoryFormat.number(s.orders)} đơn',
            // Cây + hàng mới (chiếc) — không cộng chung một đơn vị.
            amount: s.qty > 0
                ? '${KhoUi.units(s.units)} + ${InventoryFormat.number(s.qty)}'
                : KhoUi.units(s.units),
            stats: [
              if (s.price != null)
                OmniTotalStat(value: KhoUi.vnd(s.price), label: 'Giá bán'),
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
            _q.trim().isEmpty
                ? const OmniEmptyState(
                    compact: true,
                    icon: LucideIcons.clipboardCheck,
                    title: 'Chưa có hàng đã giao',
                  )
                : OmniEmptyState.filtered(title: 'Không có dòng khớp "$_q"')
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
                        ?r.serial,
                        r.docCode,
                        InventoryFormat.dmy(r.date),
                      ].join(' · '),
                      // Không cắt mất ngày giao.
                      maxLines: 2,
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
