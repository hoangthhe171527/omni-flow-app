import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../application/nk_providers.dart';
import '../domain/nk_format.dart';
import '../domain/nk_models.dart';
import '../routes.dart';
import 'new_lot_sheet.dart';
import '../../../core/search/omni_fold.dart';

/// Theo dõi lô (docs/nhap-khau NK-2b; artifact "Nhập khẩu trên app" duyệt
/// 05/12/2026): thẻ tổng Đang về (trễ hẹn, chờ chốt, còn trả NCC), tìm mã lô /
/// nhà cung cấp, chip lọc theo chặng, nhóm Đang về / Đã về kho 30 ngày; dòng
/// có "Còn trả ¥" / "Chờ chốt"; chạm dòng đẩy màn Chi tiết lô; nút + Lô mới
/// (`kho.write`). Theo web `/import/track` về nội dung.
class TrackPage extends ConsumerStatefulWidget {
  const TrackPage({super.key, this.openLotId});

  /// Mở sẵn khay của lô này khi danh sách tải xong (`?lot=`).
  final String? openLotId;

  @override
  ConsumerState<TrackPage> createState() => _TrackPageState();
}

class _TrackPageState extends ConsumerState<TrackPage> {
  String _q = '';
  NkStage? _stage;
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

  Future<void> _create() async {
    final lot = await showNkNewLotSheet(context);
    if (lot == null || !mounted) return;
    bumpNk(ref);
    _open(lot);
  }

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
        title: 'Theo dõi lô',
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
                tooltip: 'Lô mới',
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
                data: (all) {
                  final q = _q.trim().toLowerCase();
                  bool hit(NkLot l) =>
                      omniMatchesAny([l.code, l.supplierName], q);
                  final found = [
                    for (final l in all)
                      if (hit(l)) l,
                  ];
                  final open = [
                    for (final l in found)
                      if (l.stage != NkStage.received) l,
                  ]..sort(NkFormat.byEta);
                  final shownOpen = _stage == null
                      ? open
                      : [
                          for (final l in open)
                            if (l.stage == _stage) l,
                        ];
                  final cutoff = NkFormat.daysBefore(today, 30);
                  final received =
                      [
                        for (final l in found)
                          if (l.stage == NkStage.received) l,
                      ]..sort(
                        (a, b) =>
                            (b.receivedAt ?? '').compareTo(a.receivedAt ?? ''),
                      );
                  final recent = [
                    for (final l in received)
                      if ((l.receivedAt ?? '').compareTo(cutoff) >= 0) l,
                  ];
                  final shownReceived = _stage != null
                      ? const <NkLot>[]
                      : (_allReceived ? received : recent);
                  final hidden = received.length - recent.length;

                  return RefreshIndicator.adaptive(
                    onRefresh: () => ref.refresh(nkLotsProvider.future),
                    child: ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: EdgeInsets.fromLTRB(16, 4, 16, bottom),
                      children: [
                        if (open.isNotEmpty || received.isNotEmpty) ...[
                          _TrackTotal(open: open, all: all, today: today),
                          const SizedBox(height: OmniSpacing.md),
                        ],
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
                                    tally: open
                                        .where((l) => l.stage == s)
                                        .length,
                                    selected: _stage == s,
                                    onTap: () => setState(
                                      () => _stage = _stage == s ? null : s,
                                    ),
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
                                  late: l.lateOn(today),
                                  onTap: () => _open(l),
                                ),
                            ],
                          ),
                        ],
                        if (shownReceived.isNotEmpty ||
                            (_stage == null && hidden > 0)) ...[
                          const SizedBox(height: OmniGroupSection.gap),
                          OmniGroupSection(
                            title: _allReceived
                                ? 'Đã về kho'
                                : 'Đã về kho · 30 ngày',
                            trailingTitle: hidden > 0
                                ? TextButton(
                                    key: const ValueKey('nk-track-more'),
                                    onPressed: () => setState(
                                      () => _allReceived = !_allReceived,
                                    ),
                                    child: Text(
                                      _allReceived
                                          ? 'Thu gọn'
                                          : 'Hiện thêm $hidden',
                                    ),
                                  )
                                : null,
                            children: [
                              for (final l in shownReceived)
                                NkLotRow(
                                  key: ValueKey('nk-lot-${l.id}'),
                                  lot: l,
                                  late: false,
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
                        if (shownOpen.isEmpty &&
                            shownReceived.isEmpty &&
                            hidden == 0)
                          q.isEmpty && _stage == null
                              ? const OmniEmptyState(
                                  compact: true,
                                  icon: LucideIcons.ship,
                                  title: 'Chưa có lô nhập khẩu',
                                )
                              : OmniEmptyState.filtered(
                                  title: q.isEmpty
                                      ? 'Không có lô ở chặng này'
                                      : 'Không có lô khớp "$_q"',
                                ),
                      ],
                    ),
                  );
                },
              ),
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

/// Dòng lô: mã + ngày dự kiến về bên phải; nhà cung cấp · số món · tàu / cảng;
/// nhãn chặng (trễ hẹn: ngày vàng + nhãn đỏ "Trễ hẹn") + thanh 6 đoạn.
class NkLotRow extends StatelessWidget {
  const NkLotRow({
    super.key,
    required this.lot,
    required this.late,
    required this.onTap,
  });

  final NkLot lot;
  final bool late;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final muted = OmniType.caption.copyWith(color: scheme.onSurfaceVariant);
    final l = lot;
    final received = l.stage == NkStage.received;
    final date = received ? l.receivedAt : l.eta;
    final sub = [
      ?l.supplierName,
      if (l.units > 0) '${NkFormat.number(l.units)} món',
      ?(l.vessel ?? l.port),
    ].join(' · ');
    final dateText = date == null ? '—' : NkFormat.dayMonth(date);
    // Còn trả ¥ ngay trên dòng (artifact) — thay vạch chặng khi thấy tiền.
    final due = l.dueYen;
    final money = due == null
        ? null
        : due == 0
        ? 'Đã trả đủ'
        : due < 0
        ? 'Trả trước ${NkFormat.number(-due)} ¥'
        : 'Còn trả ${NkFormat.number(due)} ¥';
    return Semantics(
      button: true,
      label: [
        'Lô ${l.code}',
        if (sub.isNotEmpty) sub,
        l.stage.label,
        if (date != null)
          '${received ? 'về kho' : 'dự kiến về'} ${NkFormat.date(date)}',
        if (late) 'trễ hẹn',
        ?money,
        if (l.awaitingClose) 'chờ chốt giá vốn',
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
                    style: OmniType.bodyStrong.copyWith(
                      color: late
                          ? OmniColors.warningTextOf(context)
                          : scheme.onSurface,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
              if (sub.isNotEmpty) Text(sub, style: muted, maxLines: 2),
              const SizedBox(height: 6),
              Row(
                children: [
                  OmniStatusLabel(
                    key: ValueKey('nk-row-stage-${l.id}'),
                    label: late ? 'Trễ hẹn' : l.stage.short,
                    tone: late
                        ? OmniTone.danger
                        : received
                        ? OmniTone.success
                        : OmniTone.neutral,
                  ),
                  if (l.awaitingClose) ...[
                    const SizedBox(width: 6),
                    OmniStatusLabel(
                      key: ValueKey('nk-row-close-${l.id}'),
                      label: 'Chờ chốt',
                      tone: OmniTone.warning,
                    ),
                  ],
                  if (!received) ...[
                    const SizedBox(width: 10),
                    Expanded(
                      child: money == null
                          ? NkStageBar(stage: l.stage, late: late)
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
/// Còn trả NCC (chỉ khi thấy tiền).
class _TrackTotal extends StatelessWidget {
  const _TrackTotal({
    required this.open,
    required this.all,
    required this.today,
  });

  final List<NkLot> open;
  final List<NkLot> all;
  final String today;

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
      amount: '${NkFormat.number(units)} cây',
      stats: [
        OmniTotalStat(
          key: const ValueKey('nk-total-late'),
          value: '$late lô',
          label: 'Trễ hẹn',
          warning: late > 0,
        ),
        OmniTotalStat(
          key: const ValueKey('nk-total-close'),
          value: '$waiting lô',
          label: 'Chờ chốt',
        ),
        if (money)
          OmniTotalStat(
            key: const ValueKey('nk-total-owing'),
            value: '$owing lô',
            label: 'Còn trả NCC',
          ),
      ],
    );
  }
}
