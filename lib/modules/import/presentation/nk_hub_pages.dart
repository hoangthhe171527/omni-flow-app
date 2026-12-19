import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/search/omni_fold.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../inventory/inventory.dart';
import '../../../core/nav/shell_tab_routes.dart';
import '../application/nk_providers.dart';
import '../domain/nk_format.dart';
import '../domain/nk_models.dart';
import '../domain/nk_reports.dart';
import '../routes.dart';
import 'costs_page.dart';
import 'deposit_sheets.dart';
import 'forwarders_page.dart';
import 'fx_page.dart';
import 'lots_page.dart';
import 'shipping_page.dart';
import 'supplier_report_page.dart';
import 'suppliers_page.dart';
import 'track_page.dart' show NkLotRow;
import 'widgets/nk_hub.dart';
import 'widgets/nk_nav.dart';

// Menu Nhập khẩu bốn mục có thẻ (Bản Chính 14/12/2026, artifact app
// 1UfobA3Q…): Lô hàng (Danh sách · Theo chặng) · Chi phí lô (Khoản chi · Cược
// đang giữ) · Đối tác (Nhà cung cấp · Đại lý hải quan) · Báo cáo (Phân tích
// NCC · Tỉ giá yên). Đoạn đang mở nằm trong URL (`?seg=`); màn cũ giữ route
// riêng nên link cũ vẫn mở được.

const _lotsSegs = [NkSeg('list', 'Danh sách'), NkSeg('stage', 'Theo chặng')];

/// Lô hàng: Danh sách (còn phải trả NCC) · Theo chặng. Thiếu `nk.read` (chỉ
/// có `kho.read`) thì giữ danh sách lô của Kho như trước.
class NkLotsHubPage extends ConsumerWidget {
  const NkLotsHubPage({super.key, this.seg});

  final String? seg;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(nkPermsProvider).read) return const NkLotsPage();
    final i = nkSegIndex(_lotsSegs, seg);
    return NkHub(
      title: 'Lô hàng',
      tabRoute: ImportRoutes.lots,
      seg: NkSegBar(segs: _lotsSegs, index: i),
      child: _NkLotsBoard(byStage: i == 1),
    );
  }
}

class _NkLotsBoard extends ConsumerStatefulWidget {
  const _NkLotsBoard({required this.byStage});

  final bool byStage;

  @override
  ConsumerState<_NkLotsBoard> createState() => _NkLotsBoardState();
}

class _NkLotsBoardState extends ConsumerState<_NkLotsBoard> {
  String _q = '';

  void _open(NkLot l) => nkPushSub<void>(context, l.id);

  Future<void> _create() async {
    final made = await context.pushNamed<Object?>(ImportRoutes.lotNew);
    if (made is KhoLot && mounted) await nkPushSub<void>(context, made.id);
  }

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(nkPermsProvider);
    final lots = ref.watch(nkLotsProvider);
    final today = ref.watch(nkTodayProvider);
    final subPage = !ShellTabRoutes.reachable(context, ImportRoutes.lots);
    return Scaffold(
      appBar: OmniAppBar(
        title: NkHub.titleOr(context, 'Lô hàng'),
        showAccount: !subPage,
        bottom: OmniSearchBottom(
          fieldKey: const ValueKey('nk-lots-search'),
          hint: 'Tìm mã lô, nhà cung cấp',
          onChanged: (v) => setState(() => _q = v),
        ),
      ),
      body: NkHub.wrap(
        context,
        OmniFabLayer(
          fab: perms.createLot
              ? OmniLiquidFab(
                  key: const ValueKey('nk-lots-new'),
                  tooltip: 'Tạo đơn mua',
                  onPressed: (_) => _create(),
                )
              : null,
          body: OmniAsyncView<List<NkLot>>(
            value: lots,
            onRetry: () => ref.invalidate(nkLotsProvider),
            loading: const OmniSkeletonList(count: 6, height: 72),
            data: (all) => RefreshIndicator.adaptive(
              onRefresh: () => ref.refresh(nkLotsProvider.future),
              child: ListView(
                key: ValueKey(
                  widget.byStage ? 'nk-lots-stage' : 'nk-lots-list',
                ),
                physics: const AlwaysScrollableScrollPhysics(),
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: EdgeInsets.fromLTRB(
                  16,
                  4,
                  16,
                  OmniFabLayer.listBottom(context, hasFab: perms.createLot),
                ),
                children: widget.byStage
                    ? _byStage(all, today)
                    : _list(all, today, perms.cost),
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<NkLot> _found(List<NkLot> all) {
    final q = _q.trim().toLowerCase();
    return [
      for (final l in all)
        if (omniMatchesAny([l.code, l.supplierName, l.forwarderName], q)) l,
    ];
  }

  Widget _empty(List<NkLot> all) => all.isEmpty
      ? const OmniEmptyState(
          compact: true,
          icon: LucideIcons.ship,
          title: 'Chưa có lô nhập khẩu nào',
        )
      : OmniEmptyState.filtered(title: 'Không có lô khớp "${_q.trim()}"');

  /// Danh sách: thẻ tổng (còn phải trả NCC theo từng ngoại tệ · tiền hàng
  /// chưa về · cây chưa về kho · chờ chốt) + mọi lô — lô đang về theo ngày
  /// về, lô đã về kho sau cùng (mới nhất trước).
  List<Widget> _list(List<NkLot> all, String today, bool cost) {
    final open = [
      for (final l in all)
        if (l.stage != NkStage.received) l,
    ];
    final due = <String, num>{};
    final goods = <String, num>{};
    var owing = 0;
    for (final l in all) {
      final d = l.dueYen ?? 0;
      if (d > 0) {
        owing++;
        due.update(l.fxCurrency, (v) => v + d, ifAbsent: () => d);
      }
    }
    for (final l in open) {
      final g = l.goodsYen ?? 0;
      if (g > 0) goods.update(l.fxCurrency, (v) => v + g, ifAbsent: () => g);
    }
    final units = open.fold<int>(0, (s, l) => s + l.units);
    final waiting = all.where((l) => l.awaitingClose).length;
    final latestRec = ref.watch(nkLotsPageProvider).valueOrNull?.latestReceived;
    final found = _found(all);
    final rows = [
      ...[
        for (final l in found)
          if (l.stage != NkStage.received) l,
      ]..sort(NkFormat.byEta),
      ...[
        for (final l in found)
          if (l.stage == NkStage.received) l,
      ]..sort((a, b) => (b.receivedAt ?? '').compareTo(a.receivedAt ?? '')),
    ];
    final money = cost && all.any((l) => l.hasMoney);
    return [
      if (all.isNotEmpty) ...[
        OmniTotalCard(
          key: const ValueKey('nk-lots-total'),
          label: money ? 'Còn phải trả nhà cung cấp' : 'Đang về',
          trailingLabel: money
              ? '${NkFormat.number(owing)} lô'
              : '${NkFormat.number(open.length)} lô',
          amount: money
              ? NkFormat.fxTotals(due)
              : '${NkFormat.number(units)} ${Vocab.unit}',
          stats: [
            if (money)
              OmniTotalStat(
                key: const ValueKey('nk-lots-goods'),
                value: NkFormat.fxTotals(goods),
                label: 'Tiền hàng chưa về',
                flex: 2,
              ),
            if (money)
              OmniTotalStat(
                key: const ValueKey('nk-lots-units'),
                value: '${NkFormat.number(units)} ${Vocab.unit}',
                label: 'Chưa về kho',
              ),
            OmniTotalStat(
              key: const ValueKey('nk-lots-waiting'),
              value: '${NkFormat.number(waiting)} lô',
              label: 'Chờ chốt',
              warning: waiting > 0,
            ),
            if (latestRec != null)
              OmniTotalStat(
                key: const ValueKey('nk-lots-latest'),
                value: latestRec.code,
                label: 'Về gần nhất',
              ),
          ],
        ),
        const SizedBox(height: OmniGroupSection.gap),
      ],
      if (rows.isEmpty)
        _empty(all)
      else
        OmniGroupSection(
          key: const ValueKey('nk-lots-rows'),
          title: 'Các lô · ${rows.length}',
          trailingTitle: money ? const _HeadNote('Còn trả') : null,
          dividerIndent: 16,
          children: [
            for (final l in rows)
              _NkLotMoneyRow(
                key: ValueKey('nk-lot-${l.id}'),
                lot: l,
                today: today,
                money: money,
                onTap: () => _open(l),
              ),
          ],
        ),
    ];
  }

  /// Theo chặng: mỗi chặng một nhóm (số lô · số món, trễ hẹn / chờ chốt bên
  /// phải); chặng không có lô gộp một dòng cuối.
  List<Widget> _byStage(List<NkLot> all, String today) {
    final found = _found(all);
    if (found.isEmpty) return [_empty(all)];
    final empty = <String>[];
    final out = <Widget>[];
    for (final s in NkStage.values) {
      final lots = [
        for (final l in found)
          if (l.stage == s) l,
      ];
      if (lots.isEmpty) {
        empty.add(s.label);
        continue;
      }
      if (s == NkStage.received) {
        lots.sort((a, b) => (b.receivedAt ?? '').compareTo(a.receivedAt ?? ''));
      } else {
        lots.sort(NkFormat.byEta);
      }
      final late = lots.where((l) => l.lateOn(today)).length;
      final waiting = lots.where((l) => l.awaitingClose).length;
      final items = lots.fold<int>(0, (n, l) => n + l.units + l.newsQty);
      final note = late > 0
          ? '$late trễ hẹn'
          : waiting > 0
          ? '$waiting chờ chốt'
          : '${NkFormat.number(items)} món';
      if (out.isNotEmpty) out.add(const SizedBox(height: OmniGroupSection.gap));
      out.add(
        OmniGroupSection(
          key: ValueKey('nk-stage-${s.key}'),
          title: '${s.label} · ${lots.length}',
          trailingTitle: _HeadNote(note, warning: late > 0),
          children: [
            for (final l in lots)
              NkLotRow(
                key: ValueKey('nk-lot-${l.id}'),
                lot: l,
                today: today,
                onTap: () => _open(l),
              ),
          ],
        ),
      );
    }
    if (empty.isNotEmpty) {
      out
        ..add(const SizedBox(height: OmniGroupSection.gap))
        ..add(
          OmniGroupSection(
            key: const ValueKey('nk-stage-empty'),
            title: empty.join(' · '),
            children: const [
              OmniGroupRow(title: 'Không có lô', chevron: false),
            ],
          ),
        );
    }
    return out;
  }
}

/// Chữ nhỏ bên phải tiêu đề nhóm ("Còn trả", "1 trễ hẹn").
class _HeadNote extends StatelessWidget {
  const _HeadNote(this.text, {this.warning = false});

  final String text;
  final bool warning;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: OmniType.caption.copyWith(
      color: warning
          ? OmniColors.warningTextOf(context)
          : Theme.of(context).colorScheme.onSurfaceVariant,
    ),
  );
}

/// Dòng lô của Danh sách (artifact nk-lots): "mã · NCC" + còn trả bên phải;
/// "N cây · dự kiến dd/mm" (trễ: "trễ N ngày" đỏ; đã về: "về dd/mm · chờ
/// chốt") + nhãn chặng bên phải.
class _NkLotMoneyRow extends StatelessWidget {
  const _NkLotMoneyRow({
    super.key,
    required this.lot,
    required this.today,
    required this.money,
    required this.onTap,
  });

  final NkLot lot;
  final String today;
  final bool money;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l = lot;
    final received = l.stage == NkStage.received;
    final lateBy = l.lateDays(today);
    final units = l.newsQty > 0
        ? '${NkFormat.number(l.units)} ${Vocab.unit} + ${NkFormat.number(l.newsQty)}'
        : '${NkFormat.number(l.units)} ${Vocab.unit}';
    final when = received
        ? [
            if (l.receivedAt != null) 'về ${NkFormat.dayMonth(l.receivedAt!)}',
            if (l.awaitingClose) 'chờ chốt' else if (l.closed) 'đã chốt',
          ].join(' · ')
        : lateBy > 0
        ? 'trễ $lateBy ngày'
        : l.eta == null
        ? 'chưa có ngày về'
        : 'dự kiến ${NkFormat.dayMonth(l.eta!)}';
    final due = l.dueYen;
    final amount = !money || due == null
        ? null
        : NkFormat.fx(due < 0 ? 0 : due, l.fxCurrency);
    final (label, tone) = received
        ? l.awaitingClose
              ? (
                  l.reclose != null ? 'Cần chốt lại' : 'Chờ chốt',
                  OmniTone.warning,
                )
              : (l.stage.short, OmniTone.neutral)
        : lateBy > 0
        ? (l.stage.short, OmniTone.danger)
        : (l.stage.short, OmniTone.neutral);
    final muted = OmniType.caption.copyWith(color: scheme.onSurfaceVariant);
    return Semantics(
      button: true,
      excludeSemantics: true,
      label: [
        'Lô ${l.code}',
        ?l.supplierName,
        units,
        when,
        label,
        if (amount != null) 'còn trả $amount',
      ].where((s) => s.isNotEmpty).join(', '),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      [l.code, ?l.supplierName].join(' · '),
                      maxLines: 2,
                      style: OmniType.bodyStrong.copyWith(
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                  if (amount != null) ...[
                    const SizedBox(width: 8),
                    Text(
                      amount,
                      key: ValueKey('nk-lot-due-${l.id}'),
                      style: OmniType.bodyStrong.copyWith(
                        color: scheme.onSurface,
                        fontFeatures: OmniType.tabular,
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(text: units),
                          if (when.isNotEmpty) ...[
                            const TextSpan(text: ' · '),
                            TextSpan(
                              text: when,
                              style: lateBy > 0 && !received
                                  ? TextStyle(
                                      color: OmniColors.warningTextOf(context),
                                    )
                                  : null,
                            ),
                          ],
                        ],
                      ),
                      style: muted.copyWith(fontFeatures: OmniType.tabular),
                      maxLines: 2,
                    ),
                  ),
                  const SizedBox(width: 8),
                  OmniStatusLabel(
                    key: ValueKey('nk-lot-stage-${l.id}'),
                    label: label,
                    tone: tone,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Chi phí lô: Khoản chi (màn Chi phí nhập hàng) · Cược đang giữ.
class NkCostsHubPage extends ConsumerWidget {
  const NkCostsHubPage({super.key, this.seg});

  final String? seg;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final perms = ref.watch(nkPermsProvider);
    // Cược cần `nk.read` + `kho.cost` (API #326); thiếu thì chỉ Khoản chi.
    if (!perms.read || !perms.cost) return const NkCostsPage();
    final held = ref.watch(nkDepositsProvider).valueOrNull?.heldCount;
    final segs = [
      const NkSeg('pay', 'Khoản chi'),
      NkSeg('deposits', 'Cược đang giữ', held),
    ];
    final i = nkSegIndex(segs, seg);
    return NkHub(
      title: 'Chi phí lô',
      tabRoute: ImportRoutes.costs,
      seg: NkSegBar(segs: segs, index: i),
      child: i == 0 ? const NkCostsPage() : const _NkDepositsView(),
    );
  }
}

class _NkDepositsView extends ConsumerWidget {
  const _NkDepositsView();

  /// "+": chọn lô (lô chưa về kho trước) rồi khay Ghi tiền cược của lô.
  Future<void> _add(BuildContext context, WidgetRef ref) async {
    final lots = await ref.read(nkLotsProvider.future);
    if (!context.mounted) return;
    final sorted = [
      ...[
        for (final l in lots)
          if (l.stage != NkStage.received) l,
      ]..sort(NkFormat.byEta),
      for (final l in lots)
        if (l.stage == NkStage.received) l,
    ];
    final lot = await showOmniSheet<NkLot>(
      context: context,
      builder: (sheet) => OmniSheetBody(
        header: const OmniSheetHeader(title: 'Ghi tiền cược cho lô'),
        children: [
          OmniGroupSection(
            children: [
              for (final l in sorted)
                OmniGroupRow(
                  key: ValueKey('nk-dep-pick-${l.id}'),
                  title: [l.code, ?l.supplierName].join(' · '),
                  subtitle: l.stageLabel,
                  onTap: () => Navigator.of(sheet).pop(l),
                ),
              if (sorted.isEmpty)
                const OmniGroupRow(title: 'Chưa có lô', chevron: false),
            ],
          ),
        ],
      ),
    );
    if (lot == null || !context.mounted) return;
    await showNkDepositAddSheet(
      context,
      lot: lot,
      today: ref.read(nkTodayProvider),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final perms = ref.watch(nkPermsProvider);
    final page = ref.watch(nkDepositsProvider);
    final subPage = !ShellTabRoutes.reachable(
      context,
      NkHub.tabOr(context, ImportRoutes.costs),
    );
    return Scaffold(
      appBar: OmniAppBar(
        title: NkHub.titleOr(context, 'Cược đang giữ'),
        showAccount: !subPage,
      ),
      body: NkHub.wrap(
        context,
        OmniFabLayer(
          fab: perms.deposit
              ? OmniLiquidFab(
                  key: const ValueKey('nk-dep-add'),
                  tooltip: 'Ghi tiền cược',
                  onPressed: (_) => _add(context, ref),
                )
              : null,
          body: OmniAsyncView<NkDepositsPage>(
            value: page,
            onRetry: () => ref.invalidate(nkDepositsProvider),
            loading: const OmniSkeletonList(count: 4, height: 72),
            data: (p) => RefreshIndicator.adaptive(
              onRefresh: () => ref.refresh(nkDepositsProvider.future),
              child: ListView(
                key: const ValueKey('nk-dep-list'),
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.fromLTRB(
                  16,
                  4,
                  16,
                  OmniFabLayer.listBottom(context, hasFab: perms.deposit),
                ),
                children: _children(context, p),
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _children(BuildContext context, NkDepositsPage p) {
    if (p.rows.isEmpty) {
      return const [
        OmniEmptyState(
          compact: true,
          icon: LucideIcons.wallet,
          title: 'Chưa có tiền cược nào',
          message: 'Ghi cược vỏ container ở lô hoặc bằng nút +.',
        ),
      ];
    }
    final held = [
      for (final r in p.rows)
        if (r.held) r,
    ];
    final back = [
      for (final r in p.rows)
        if (!r.held) r,
    ];
    void open(NkDepositRow r) => nkPushSub<void>(context, r.lotId);
    return [
      OmniTotalCard(
        key: const ValueKey('nk-dep-total'),
        label: 'Cược đang giữ',
        trailingLabel: '${NkFormat.number(p.heldCount)} khoản',
        amount: NkFormat.vnd(p.heldAmount),
        stats: [
          OmniTotalStat(
            key: const ValueKey('nk-dep-long'),
            value: '${NkFormat.number(p.longCount)} khoản',
            label: 'Quá 60 ngày',
            warning: p.longCount > 0,
          ),
          OmniTotalStat(
            key: const ValueKey('nk-dep-back'),
            value: '${NkFormat.number(p.returnedCount)} khoản',
            label: 'Đã hoàn',
          ),
        ],
      ),
      if (held.isNotEmpty) ...[
        const SizedBox(height: OmniGroupSection.gap),
        OmniGroupSection(
          key: const ValueKey('nk-dep-held'),
          title: 'Chờ hoàn · ${held.length}',
          trailingTitle: const _HeadNote('Tiền cược'),
          dividerIndent: 16,
          children: [
            for (final r in held) _DepositRow(row: r, onTap: () => open(r)),
          ],
        ),
      ],
      if (back.isNotEmpty) ...[
        const SizedBox(height: OmniGroupSection.gap),
        OmniGroupSection(
          key: const ValueKey('nk-dep-returned'),
          title: 'Đã hoàn · ${back.length}',
          footer: p.total > p.rows.length
              ? 'Đang hiện ${p.rows.length}/${p.total} khoản.'
              : 'Tiền cược được hoàn, không tính vào giá vốn.',
          dividerIndent: 16,
          children: [
            for (final r in back) _DepositRow(row: r, onTap: () => open(r)),
          ],
        ),
      ],
    ];
  }
}

/// Dòng cược: "lô · nơi giữ" + số tiền; ngày nộp · số ngày (quá 60 ngày đỏ)
/// hoặc "hoàn dd/mm · bị trừ …" + nhãn Chờ hoàn / Đã hoàn.
class _DepositRow extends StatelessWidget {
  const _DepositRow({required this.row, required this.onTap});

  final NkDepositRow row;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final r = row;
    final sub = r.held
        ? [
            if (r.date.isNotEmpty) NkFormat.date(r.date),
            if (r.days != null) '${r.days} ngày',
          ].join(' · ')
        : [
            if (r.returnedAt != null)
              'hoàn ${NkFormat.dayMonth(r.returnedAt!)}',
            if (r.cut > 0) 'bị trừ ${NkFormat.vnd(r.cut)}',
          ].join(' · ');
    return Semantics(
      button: true,
      excludeSemantics: true,
      label: [
        'Lô ${r.lotCode}',
        ?r.holder,
        NkFormat.vnd(r.amount),
        sub,
        r.held ? 'Chờ hoàn' : 'Đã hoàn',
      ].where((s) => s.isNotEmpty).join(', '),
      child: InkWell(
        key: ValueKey('nk-dep-${r.id}'),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      [r.lotCode, ?r.holder].join(' · '),
                      maxLines: 2,
                      style: OmniType.bodyStrong.copyWith(
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    NkFormat.vnd(r.amount),
                    style: OmniType.bodyStrong.copyWith(
                      color: scheme.onSurface,
                      fontFeatures: OmniType.tabular,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      sub,
                      maxLines: 2,
                      style: OmniType.caption.copyWith(
                        color: r.long
                            ? OmniColors.warningTextOf(context)
                            : scheme.onSurfaceVariant,
                        fontFeatures: OmniType.tabular,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OmniStatusLabel(
                    label: r.held ? 'Chờ hoàn' : 'Đã hoàn',
                    tone: r.held ? OmniTone.warning : OmniTone.neutral,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

const _partnerSegs = [
  NkSeg('suppliers', 'Nhà cung cấp'),
  NkSeg('forwarders', 'Đại lý hải quan'),
];

/// Đối tác: Nhà cung cấp (màn NCC của Kho) · Đại lý hải quan. Hồ sơ đại lý mở
/// dưới `fwd/` để không giành `:supplierId` với hồ sơ NCC.
class NkPartnersPage extends StatelessWidget {
  const NkPartnersPage({super.key, this.seg});

  final String? seg;

  static const fwdPrefix = 'fwd/';

  @override
  Widget build(BuildContext context) {
    final i = nkSegIndex(_partnerSegs, seg);
    return NkHub(
      title: 'Đối tác',
      tabRoute: ImportRoutes.partners,
      subPrefix: i == 1 ? fwdPrefix : '',
      seg: NkSegBar(segs: _partnerSegs, index: i),
      child: i == 0 ? const NkSuppliersPage() : const NkForwardersPage(),
    );
  }
}

const _reportSegs = [
  NkSeg('suppliers', 'Phân tích NCC'),
  NkSeg('fx', 'Tỉ giá yên'),
  NkSeg('shipping', 'Vận tải'),
];

/// Báo cáo: Phân tích NCC · Tỉ giá yên · Vận tải. Lô của một lần trả mở dưới `lots/`
/// (không giành `:supplierId` với hồ sơ NCC của Phân tích).
class NkReportsPage extends StatelessWidget {
  const NkReportsPage({super.key, this.seg});

  final String? seg;

  static const lotsPrefix = 'lots/';

  @override
  Widget build(BuildContext context) {
    final i = nkSegIndex(_reportSegs, seg);
    return NkHub(
      title: 'Báo cáo',
      tabRoute: ImportRoutes.reports,
      subPrefix: i == 1 ? lotsPrefix : '',
      seg: NkSegBar(segs: _reportSegs, index: i),
      child: switch (i) {
        0 => const NkSupplierReportPage(),
        1 => const NkFxPage(),
        _ => const NkShippingPage(),
      },
    );
  }
}
