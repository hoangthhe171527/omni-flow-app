import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/nav/shell_bar_inset.dart';
import '../../../core/search/omni_fold.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../application/kho_moi_providers.dart';
import '../domain/kho_lot_models.dart';
import '../routes.dart';
import 'widgets/inventory_ui.dart';
import 'widgets/kho_moi_ui.dart';

/// Lô hàng — Kho mới (rà soát Kho/NK/Bán hàng 01/12/2026, câu 25; artifact
/// `nhap-khau.html` › App › Danh sách lô): một nguồn `/kho/lots`; chặng là
/// nhãn duy nhất; "Còn phải trả NCC" gồm cả lô đã về chưa trả; trả dư hiện
/// "Trả trước X ¥". Tạo / sửa lô làm trên web (câu 24) — màn chỉ xem.
class KhoLotsPage extends ConsumerStatefulWidget {
  const KhoLotsPage({super.key});

  @override
  ConsumerState<KhoLotsPage> createState() => _KhoLotsPageState();
}

enum _Tab { all, coming, waiting }

class _KhoLotsPageState extends ConsumerState<KhoLotsPage> {
  String _q = '';
  _Tab _tab = _Tab.all;

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(khoMoiPermsProvider);
    if (!perms.read) {
      return const Scaffold(
        appBar: OmniAppBar(title: 'Lô hàng'),
        body: OmniEmptyState(
          icon: LucideIcons.lock,
          title: 'Chưa có quyền xem Kho',
          message: 'Quản trị cấp quyền ở Cài đặt › Vai trò.',
        ),
      );
    }
    final today = ref.watch(khoTodayProvider);
    final lots = ref.watch(khoLotsProvider);

    return Scaffold(
      appBar: OmniAppBar(
        title: 'Lô hàng',
        bottom: OmniSearchBottom(
          fieldKey: const ValueKey('kho-lots-search'),
          hint: 'Tìm mã lô, nhà cung cấp',
          onChanged: (v) => setState(() => _q = v),
        ),
      ),
      body: OmniAsyncView<List<KhoLot>>(
        value: lots,
        onRetry: () => ref.invalidate(khoLotsProvider),
        loading: const OmniSkeletonList(count: 6, height: 72),
        data: (all) => _list(context, all, perms, today),
      ),
    );
  }

  Widget _list(
    BuildContext context,
    List<KhoLot> all,
    KhoMoiPerms perms,
    String today,
  ) {
    final q = _q.trim().toLowerCase();
    final hit = [
      for (final l in all)
        if (omniMatchesAny([l.code, l.invoice, l.supplierName], q)) l,
    ];
    // Đang về: sớm về trước, lô chưa có ngày xuống cuối.
    final coming = [
      for (final l in hit)
        if (!l.arrived) l,
    ]..sort((a, b) => (a.eta ?? '9999').compareTo(b.eta ?? '9999'));
    // Về kho: mới về trước.
    final arrived = [
      for (final l in hit)
        if (l.arrived && (_tab != _Tab.waiting || l.waitingClose)) l,
    ]..sort((a, b) => (b.receivedAt ?? '').compareTo(a.receivedAt ?? ''));
    final waitingN = hit.where((l) => l.waitingClose).length;

    final groups = [
      if (_tab != _Tab.waiting) ('Đang về', coming),
      if (_tab != _Tab.coming) ('Về kho', arrived),
    ];

    return RefreshIndicator(
      onRefresh: () => ref.refresh(khoLotsProvider.future),
      child: ListView(
        key: const ValueKey('kho-lots-list'),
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
            key: const ValueKey('kho-lots-tabs'),
            padding: EdgeInsets.zero,
            items: [
              const OmniPillFilterItem('Tất cả'),
              OmniPillFilterItem('Đang về', tally: coming.length),
              OmniPillFilterItem('Chờ chốt', count: waitingN),
            ],
            index: _tab.index,
            onChanged: (i) => setState(() => _tab = _Tab.values[i]),
          ),
          const SizedBox(height: OmniGroupSection.gap),
          _hero(all, perms),
          for (final (title, group) in groups)
            if (group.isNotEmpty) ...[
              const SizedBox(height: OmniGroupSection.gap),
              OmniGroupSection(
                title: title,
                dividerIndent: 16,
                trailingTitle: Text(
                  '${group.length} lô',
                  style: invMuted(context),
                ),
                children: [
                  for (final l in group)
                    KhoLotRow(
                      key: ValueKey('kho-lot-${l.id}'),
                      lot: l,
                      today: today,
                      onTap: () => context.pushNamed(
                        InventoryRoutes.khoLot,
                        pathParameters: {'lotId': l.id},
                      ),
                    ),
                ],
              ),
            ],
          if (groups.every((g) => g.$2.isEmpty)) ...[
            const SizedBox(height: OmniGroupSection.gap),
            q.isEmpty
                ? const OmniEmptyState(
                    compact: true,
                    icon: LucideIcons.truck,
                    title: 'Chưa có lô hàng',
                    message: 'Tạo đơn mua trên web.',
                  )
                : OmniEmptyState.filtered(title: 'Không có lô khớp "$_q"'),
          ],
        ],
      ),
    );
  }

  /// Khối tổng: "Còn phải trả NCC" (mọi lô, kể cả đã về) + trả trước · đang
  /// về · đặt trước. Thiếu `kho.cost` (API bỏ tiền): số cây đang về làm số
  /// chính.
  Widget _hero(List<KhoLot> all, KhoMoiPerms perms) {
    final transit = [
      for (final l in all)
        if (!l.arrived && l.stage != KhoLotStage.ordered) l,
    ];
    final units = transit.fold<int>(0, (s, l) => s + l.totals.units);
    final pre = [
      for (final l in all)
        if (!l.closed) l.totals.pre,
    ].fold<int>(0, (s, n) => s + n);
    final owing = [
      for (final l in all)
        if ((l.totals.dueYen ?? 0) > 0) l,
    ];
    final prepaid = [
      for (final l in all)
        if ((l.totals.dueYen ?? 0) < 0) l,
    ];
    final unitsStat = OmniTotalStat(
      value: KhoUi.units(units),
      label: 'Đang về',
    );
    final preStat = OmniTotalStat(value: KhoUi.units(pre), label: 'Đặt trước');
    if (!perms.cost) {
      return OmniTotalCard(
        key: const ValueKey('kho-lots-total'),
        label: 'Đang về',
        trailingLabel: '${transit.length} lô',
        amount: KhoUi.units(units),
        stats: [preStat],
      );
    }
    final due = owing.fold<double>(0, (s, l) => s + l.totals.dueYen!);
    final pre1 = prepaid.fold<double>(0, (s, l) => s - l.totals.dueYen!);
    return OmniTotalCard(
      key: const ValueKey('kho-lots-total'),
      label: 'Còn phải trả NCC',
      trailingLabel: '${owing.length} lô',
      amount: KhoUi.yen(due),
      stats: [
        if (prepaid.isNotEmpty)
          OmniTotalStat(
            key: const ValueKey('kho-lots-prepaid'),
            value: KhoUi.yen(pre1),
            label: prepaid.length == 1
                ? 'Trả trước · ${prepaid.single.code}'
                : 'Trả trước · ${prepaid.length} lô',
          ),
        unitsStat,
        preStat,
      ],
    );
  }
}

/// Một lô: mã + còn trả NCC; nhà cung cấp · số cây · ngày (ETA, đỏ khi trễ /
/// ngày về kho); lô đang về có nhãn chặng + vạch chặng, lô về kho có nhãn Chờ
/// chốt / Đã chốt.
class KhoLotRow extends StatelessWidget {
  const KhoLotRow({
    super.key,
    required this.lot,
    required this.today,
    required this.onTap,
  });

  final KhoLot lot;
  final String today;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l = lot;
    final due = l.totals.dueYen;
    final late = l.lateDays(today) > 0;
    final units = l.totals.newsQty > 0
        ? '${KhoUi.units(l.totals.units)} + ${l.totals.newsQty}'
        : KhoUi.units(l.totals.units);
    final head = [?l.supplierName, units].join(' · ');
    final String day;
    if (l.arrived) {
      day = KhoUi.dayMonth(l.receivedAt);
    } else {
      day = l.eta == null ? 'chưa có ngày' : KhoUi.dayMonth(l.eta);
    }
    final sub = Text.rich(
      TextSpan(
        children: [
          TextSpan(text: '$head · '),
          TextSpan(
            text: day,
            style: late
                ? TextStyle(
                    color: OmniColors.dangerTextOf(context),
                    fontWeight: FontWeight.w600,
                  )
                : null,
          ),
        ],
      ),
      // Tên NCC dài thì xuống dòng — không cắt mất ngày (lõi: không cắt ngày).
      maxLines: 2,
    );
    if (l.arrived) {
      return OmniMoneyRow(
        title: l.code,
        amount: KhoUi.due(due),
        amountColor: KhoUi.dueColor(context, due),
        subtitle: sub,
        status: OmniStatusLabel(
          label: l.closed ? 'Đã chốt' : 'Chờ chốt',
          tone: l.closed ? OmniTone.neutral : OmniTone.warning,
        ),
        onTap: onTap,
      );
    }
    return OmniMoneyRow(
      title: l.code,
      amount: KhoUi.due(due),
      amountColor: KhoUi.dueColor(context, due),
      onTap: onTap,
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          sub,
          const SizedBox(height: OmniSpacing.xs),
          Row(
            children: [
              OmniStatusLabel(
                label: late ? 'Trễ hẹn' : l.stage.short,
                tone: late ? OmniTone.danger : OmniTone.neutral,
              ),
              const SizedBox(width: OmniSpacing.sm),
              Expanded(
                child: KhoStageBar(stage: l.stage, late: late),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Vạch sáu chặng của lô: chặng đã qua tô mực; lô trễ hẹn thì chặng kế tiếp
/// (chặng đang chờ) đỏ. Chỉ để nhìn — nhãn chặng nằm cạnh.
class KhoStageBar extends StatelessWidget {
  const KhoStageBar({super.key, required this.stage, this.late = false});

  final KhoLotStage stage;
  final bool late;

  @override
  Widget build(BuildContext context) {
    final at = stage.index;
    final ink = Theme.of(context).colorScheme.onSurface;
    return ExcludeSemantics(
      child: Row(
        children: [
          for (var i = 0; i < KhoLotStage.values.length; i++) ...[
            if (i > 0) const SizedBox(width: 3),
            Expanded(
              child: Container(
                height: 4,
                decoration: BoxDecoration(
                  borderRadius: const BorderRadius.all(Radius.circular(2)),
                  color: i <= at
                      ? ink
                      : late && i == at + 1
                      ? OmniColors.dangerTextOf(context)
                      : OmniColors.trackOf(context),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
