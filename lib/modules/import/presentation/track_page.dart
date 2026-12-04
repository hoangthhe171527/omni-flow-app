import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../application/nk_providers.dart';
import '../domain/nk_format.dart';
import '../domain/nk_models.dart';
import 'lot_sheet.dart';
import '../../../core/search/omni_fold.dart';

/// Theo dõi lô (docs/nhap-khau NK-2b, artifact VVbw): tìm mã lô / nhà cung
/// cấp, chip lọc theo chặng, nhóm Đang về / Đã về kho 30 ngày; chạm dòng mở
/// khay lô để đổi chặng, ghi ngày, tick việc quy trình. Theo web
/// `/import/track` về nội dung.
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

  void _open(NkLot lot) => showNkLotSheet(context, lot);

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(nkPermsProvider);
    final lots = ref.watch(nkLotsProvider);
    final today = ref.watch(nkTodayProvider);
    final bottom = OmniFabLayer.listBottom(context, hasFab: false);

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
    return Semantics(
      button: true,
      label: [
        'Lô ${l.code}',
        if (sub.isNotEmpty) sub,
        l.stage.label,
        if (date != null)
          '${received ? 'về kho' : 'dự kiến về'} ${NkFormat.date(date)}',
        if (late) 'trễ hẹn',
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
                    label: late ? 'Trễ hẹn' : l.stage.short,
                    tone: late
                        ? OmniTone.danger
                        : received
                        ? OmniTone.success
                        : OmniTone.neutral,
                  ),
                  if (!received) ...[
                    const SizedBox(width: 10),
                    Expanded(
                      child: NkStageBar(stage: l.stage, late: late),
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
