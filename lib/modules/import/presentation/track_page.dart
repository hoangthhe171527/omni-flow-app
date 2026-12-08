import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/search/omni_fold.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../application/nk_providers.dart';
import '../domain/nk_format.dart';
import '../domain/nk_models.dart';
import '../../inventory/domain/kho_lot_models.dart';
import '../routes.dart';

/// Lọc nhanh từ số tổng (artifact nk-track: "Chạm số tổng để lọc").
enum _Quick { late, waiting, owing }

/// Theo dõi lô hàng (artifact nk-track, duyệt 07/12/2026): thẻ tổng Đang về
/// (Trễ hẹn · Chờ chốt · Còn trả NCC — chạm để lọc), tìm mã lô / nhà cung cấp,
/// chip lọc chặng, nhóm Đang về theo ETA / Đã về kho 30 ngày. Dòng: ngày về +
/// "trễ N ngày"; nhà cung cấp · số cây · tàu, container hoặc "Đại lý: …";
/// nhãn chặng + vạch chặng + tiền NCC trên cùng một hàng. Theo web
/// `/import/track` (`track-page.tsx`) về nội dung.
class TrackPage extends ConsumerStatefulWidget {
  const TrackPage({super.key, this.openLotId});

  /// Mở sẵn chi tiết của lô này khi danh sách tải xong (`?lot=`).
  final String? openLotId;

  @override
  ConsumerState<TrackPage> createState() => _TrackPageState();
}

class _TrackPageState extends ConsumerState<TrackPage> {
  String _q = '';
  NkStage? _stage;
  _Quick? _quick;
  bool _allReceived = false;
  bool _opened = false;

  static const _filterStages = [
    NkStage.ordered,
    NkStage.departed,
    NkStage.onBoard,
    NkStage.atPort,
    NkStage.clearing,
  ];

  void _open(NkLot lot) =>
      context.pushNamed(ImportRoutes.lot, pathParameters: {'lotId': lot.id});

  /// Lô hàng mới (form đủ ô, NK-2) rồi mở lô vừa tạo.
  Future<void> _create() async {
    final made = await context.pushNamed<Object?>(ImportRoutes.lotNew);
    if (made is! KhoLot || !mounted) return;
    context.pushNamed(ImportRoutes.lot, pathParameters: {'lotId': made.id});
  }

  void _toggleQuick(_Quick q) => setState(() {
    _quick = _quick == q ? null : q;
    if (_quick != null) _stage = null;
  });

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(nkPermsProvider);
    final lots = ref.watch(nkLotsProvider);
    final today = ref.watch(nkTodayProvider);
    final bottom = OmniFabLayer.listBottom(context, hasFab: perms.createLot);

    if (!_opened && widget.openLotId != null) {
      final hit = lots.valueOrNull
          ?.where((l) => l.id == widget.openLotId)
          .firstOrNull;
      if (hit != null) {
        _opened = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _open(hit);
        });
      }
    }

    return Scaffold(
      appBar: OmniAppBar(
        title: 'Theo dõi lô hàng',
        bottom: perms.read
            ? OmniSearchBottom(
                fieldKey: const ValueKey('nk-track-search'),
                hint: 'Tìm mã lô, nhà cung cấp',
                onChanged: (v) => setState(() => _q = v),
              )
            : null,
      ),
      body: OmniFabLayer(
        fab: perms.createLot
            ? OmniLiquidFab(
                key: const ValueKey('nk-track-new'),
                tooltip: 'Lô hàng mới',
                onPressed: (_) => _create(),
              )
            : null,
        body: !perms.read
            ? const OmniEmptyState(
                icon: LucideIcons.lock,
                title: 'Chưa có quyền xem lô nhập khẩu',
              )
            : OmniAsyncView<List<NkLot>>(
                value: lots,
                onRetry: () => ref.invalidate(nkLotsProvider),
                loading: const OmniSkeletonList(count: 6, height: 76),
                data: (all) => _list(all, today, bottom),
              ),
      ),
    );
  }

  Widget _list(List<NkLot> all, String today, double bottom) {
    final q = _q.trim().toLowerCase();
    final found = [
      for (final l in all)
        if (omniMatchesAny([l.code, l.supplierName, l.forwarderName], q)) l,
    ];
    final open = [
      for (final l in found)
        if (l.stage != NkStage.received) l,
    ]..sort(NkFormat.byEta);
    final cutoff = NkFormat.daysBefore(today, 30);
    final received = [
      for (final l in found)
        if (l.stage == NkStage.received) l,
    ]..sort((a, b) => (b.receivedAt ?? '').compareTo(a.receivedAt ?? ''));
    final recent = [
      for (final l in received)
        if ((l.receivedAt ?? '').compareTo(cutoff) >= 0) l,
    ];
    final hidden = received.length - recent.length;

    final quick = _quick;
    final children = <Widget>[
      if (all.isNotEmpty) ...[
        _TrackTotal(
          open: [
            for (final l in all)
              if (l.stage != NkStage.received) l,
          ],
          all: all,
          today: today,
          quick: quick,
          onQuick: _toggleQuick,
        ),
        const SizedBox(height: OmniSpacing.md),
      ],
    ];

    if (quick != null) {
      final hits = switch (quick) {
        _Quick.late => [
          for (final l in open)
            if (l.lateOn(today)) l,
        ],
        _Quick.waiting => [
          for (final l in received)
            if (l.awaitingClose) l,
        ],
        _Quick.owing => [
          for (final l in [...open, ...received])
            if ((l.dueYen ?? 0) > 0) l,
        ],
      };
      final title = switch (quick) {
        _Quick.late => 'Trễ hẹn',
        _Quick.waiting => 'Chờ chốt',
        _Quick.owing => 'Còn trả NCC',
      };
      children.add(
        OmniGroupSection(
          key: ValueKey('nk-quick-${quick.name}'),
          title: '$title · ${hits.length} lô',
          trailingTitle: TextButton(
            key: const ValueKey('nk-quick-clear'),
            onPressed: () => setState(() => _quick = null),
            child: const Text('Bỏ lọc'),
          ),
          children: [
            for (final l in hits)
              NkLotRow(
                key: ValueKey('nk-lot-${l.id}'),
                lot: l,
                today: today,
                onTap: () => _open(l),
              ),
            if (hits.isEmpty)
              const OmniGroupRow(title: 'Không có lô', chevron: false),
          ],
        ),
      );
    } else {
      final shownOpen = _stage == null
          ? open
          : [
              for (final l in open)
                if (l.stage == _stage) l,
            ];
      final shownReceived = _stage != null
          ? const <NkLot>[]
          : (_allReceived ? received : recent);
      children.addAll([
        SizedBox(
          height: 44,
          child: SingleChildScrollView(
            key: const ValueKey('nk-track-stages'),
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _pill(
                  key: 'all',
                  label: 'Tất cả',
                  tally: open.length,
                  selected: _stage == null,
                  onTap: () => setState(() => _stage = null),
                ),
                for (final s in _filterStages)
                  _pill(
                    key: s.key,
                    label: s.short,
                    tally: open.where((l) => l.stage == s).length,
                    selected: _stage == s,
                    onTap: () =>
                        setState(() => _stage = _stage == s ? null : s),
                  ),
              ],
            ),
          ),
        ),
        if (shownOpen.isNotEmpty) ...[
          const SizedBox(height: OmniGroupSection.gap),
          OmniGroupSection(
            title: _stage == null
                ? 'Đang về · ${shownOpen.length} lô'
                : '${_stage!.label} · ${shownOpen.length} lô',
            children: [
              for (final l in shownOpen)
                NkLotRow(
                  key: ValueKey('nk-lot-${l.id}'),
                  lot: l,
                  today: today,
                  onTap: () => _open(l),
                ),
            ],
          ),
        ],
        if (shownReceived.isNotEmpty || (_stage == null && hidden > 0)) ...[
          const SizedBox(height: OmniGroupSection.gap),
          OmniGroupSection(
            title: _allReceived ? 'Đã về kho' : 'Đã về kho · 30 ngày',
            trailingTitle: hidden > 0
                ? TextButton(
                    key: const ValueKey('nk-track-more'),
                    onPressed: () =>
                        setState(() => _allReceived = !_allReceived),
                    child: Text(_allReceived ? 'Thu gọn' : 'Hiện thêm $hidden'),
                  )
                : null,
            children: [
              for (final l in shownReceived)
                NkLotRow(
                  key: ValueKey('nk-lot-${l.id}'),
                  lot: l,
                  today: today,
                  onTap: () => _open(l),
                ),
              if (shownReceived.isEmpty)
                const OmniGroupRow(
                  title: 'Không có lô về kho trong 30 ngày',
                  chevron: false,
                ),
            ],
          ),
        ],
        if (shownOpen.isEmpty && shownReceived.isEmpty && hidden == 0)
          q.isEmpty && _stage == null
              ? const OmniEmptyState(
                  compact: true,
                  icon: LucideIcons.ship,
                  title: 'Chưa có lô nhập khẩu nào',
                )
              : OmniEmptyState.filtered(
                  title: q.isEmpty
                      ? 'Không có lô ở chặng này'
                      : 'Không có lô khớp "$_q"',
                ),
      ]);
    }

    return RefreshIndicator.adaptive(
      onRefresh: () => ref.refresh(nkLotsProvider.future),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: EdgeInsets.fromLTRB(16, 4, 16, bottom),
        children: children,
      ),
    );
  }

  /// Viên thuốc lọc chặng (dùng chung với Nhắn tin, duyệt 04/12/2026).
  Widget _pill({
    required String key,
    required String label,
    required int tally,
    required bool selected,
    required VoidCallback onTap,
  }) => Padding(
    padding: const EdgeInsets.only(right: 8),
    child: OmniPill(
      key: ValueKey('nk-stage-$key'),
      label: label,
      tally: tally,
      selected: selected,
      onTap: onTap,
    ),
  );
}

/// Dòng lô (artifact nk-track): mã + ngày bên phải (trễ: "01/12 · trễ 6
/// ngày" màu cảnh báo; về kho: "về 28/11"; chưa có ETA: "Chưa có ngày về");
/// nhà cung cấp · số cây · tàu, container hoặc "Đại lý: …"; nhãn chặng (trễ:
/// đỏ, vẫn ghi tên chặng) + vạch 6 đoạn + tiền NCC. Lô đã về: Về kho + Đã chốt
/// / Cần chốt lại / Chờ chốt.
class NkLotRow extends StatelessWidget {
  const NkLotRow({
    super.key,
    required this.lot,
    required this.today,
    required this.onTap,
  });

  final NkLot lot;
  final String today;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final muted = OmniType.caption.copyWith(color: scheme.onSurfaceVariant);
    final l = lot;
    final received = l.stage == NkStage.received;
    final lateBy = l.lateDays(today);
    final late = lateBy > 0;
    final units = l.newsQty > 0
        ? '${NkFormat.number(l.units)} ${Vocab.unit} + ${NkFormat.number(l.newsQty)}'
        : '${NkFormat.number(l.units)} ${Vocab.unit}';
    final ship = [?l.vessel, ?l.container].join(' · ');
    final sub = [
      ?l.supplierName,
      units,
      if (ship.isNotEmpty)
        ship
      else if (l.forwarderName != null)
        'Đại lý: ${l.forwarderName}',
    ].join(' · ');
    final dateText = received
        ? (l.receivedAt == null
              ? '—'
              : 'về ${NkFormat.dayMonth(l.receivedAt!)}')
        : l.eta == null
        ? 'Chưa có ngày về'
        : [NkFormat.dayMonth(l.eta!), if (late) 'trễ $lateBy ngày'].join(' · ');
    final due = l.dueYen;
    final money = due == null
        ? null
        : due == 0
        ? 'Đã trả đủ'
        : due < 0
        ? 'Trả trước ${NkFormat.fx(-due, l.fxCurrency)}'
        : 'Còn trả ${NkFormat.fx(due, l.fxCurrency)}';
    final (closeLabel, closeTone) = l.closed
        ? ('Đã chốt', OmniTone.neutral)
        : l.reclose != null
        ? ('Cần chốt lại', OmniTone.danger)
        : ('Chờ chốt', OmniTone.warning);
    return Semantics(
      button: true,
      label: [
        'Lô ${l.code}',
        sub,
        l.stage.label,
        if (received && l.receivedAt != null)
          'về kho ${NkFormat.date(l.receivedAt!)}',
        if (!received && l.eta != null) 'dự kiến về ${NkFormat.date(l.eta!)}',
        if (late) 'trễ $lateBy ngày',
        ?money,
        if (received) closeLabel,
      ].join(', '),
      excludeSemantics: true,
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
                      l.code,
                      style: OmniType.section.copyWith(color: scheme.onSurface),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    dateText,
                    key: ValueKey('nk-row-date-${l.id}'),
                    style: OmniType.bodyStrong.copyWith(
                      color: late
                          ? OmniColors.warningTextOf(context)
                          : (l.eta == null && !received)
                          ? scheme.onSurfaceVariant
                          : scheme.onSurface,
                      fontFeatures: OmniType.tabular,
                    ),
                  ),
                ],
              ),
              Text(sub, style: muted, maxLines: 2),
              const SizedBox(height: 6),
              Row(
                children: [
                  OmniStatusLabel(
                    key: ValueKey('nk-row-stage-${l.id}'),
                    label: l.stage.short,
                    tone: late
                        ? OmniTone.danger
                        : received
                        ? OmniTone.success
                        : OmniTone.neutral,
                  ),
                  if (received) ...[
                    const SizedBox(width: 6),
                    OmniStatusLabel(
                      key: ValueKey('nk-row-close-${l.id}'),
                      label: closeLabel,
                      tone: closeTone,
                    ),
                  ] else ...[
                    const SizedBox(width: 10),
                    SizedBox(
                      width: 66,
                      child: NkStageBar(stage: l.stage, late: late),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: money == null
                          ? const SizedBox.shrink()
                          : Text(
                              money,
                              key: ValueKey('nk-row-due-${l.id}'),
                              textAlign: TextAlign.end,
                              style: OmniType.caption.copyWith(
                                color: scheme.onSurfaceVariant,
                                fontFeatures: OmniType.tabular,
                              ),
                            ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Thanh 6 đoạn: đoạn đã qua tô màu, đoạn đang đứng (khi trễ) tô đỏ.
class NkStageBar extends StatelessWidget {
  const NkStageBar({super.key, required this.stage, this.late = false});

  final NkStage stage;
  final bool late;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final at = stage.index;
    return ExcludeSemantics(
      child: Row(
        children: [
          for (var i = 0; i < NkStage.values.length; i++) ...[
            if (i > 0) const SizedBox(width: 3),
            Expanded(
              child: Container(
                height: 4,
                decoration: BoxDecoration(
                  borderRadius: const BorderRadius.all(Radius.circular(2)),
                  color: i < at || (i == at && !late)
                      ? scheme.primary
                      : i == at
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

/// Thẻ tổng đầu màn (artifact): Đang về N lô · số cây; Trễ hẹn, Chờ chốt,
/// Còn trả NCC (chỉ khi thấy tiền) — chạm số để lọc danh sách.
class _TrackTotal extends StatelessWidget {
  const _TrackTotal({
    required this.open,
    required this.all,
    required this.today,
    required this.quick,
    required this.onQuick,
  });

  final List<NkLot> open;
  final List<NkLot> all;
  final String today;
  final _Quick? quick;
  final ValueChanged<_Quick> onQuick;

  @override
  Widget build(BuildContext context) {
    final units = open.fold<int>(0, (s, l) => s + l.units);
    final late = open.where((l) => l.lateOn(today)).length;
    final waiting = all.where((l) => l.awaitingClose).length;
    final money = all.any((l) => l.hasMoney);
    final owing = all.where((l) => (l.dueYen ?? 0) > 0).length;
    return OmniTotalCard(
      key: const ValueKey('nk-track-total'),
      label: 'Đang về',
      trailingLabel: '${open.length} lô',
      amount: '${NkFormat.number(units)} ${Vocab.unit}',
      stats: [
        OmniTotalStat(
          key: const ValueKey('nk-total-late'),
          value: '$late lô',
          label: 'Trễ hẹn',
          warning: late > 0,
          active: quick == _Quick.late,
          onTap: () => onQuick(_Quick.late),
        ),
        OmniTotalStat(
          key: const ValueKey('nk-total-close'),
          value: '$waiting lô',
          label: 'Chờ chốt',
          active: quick == _Quick.waiting,
          onTap: () => onQuick(_Quick.waiting),
        ),
        if (money)
          OmniTotalStat(
            key: const ValueKey('nk-total-owing'),
            value: '$owing lô',
            label: 'Còn trả NCC',
            active: quick == _Quick.owing,
            onTap: () => onQuick(_Quick.owing),
          ),
      ],
    );
  }
}
