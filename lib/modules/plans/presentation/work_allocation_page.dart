import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/error/app_exception.dart';
import '../../../core/utils/formatters.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../application/work_reports_providers.dart';
import '../domain/work_reports.dart' show shiftYm, ymLabel;
import '../domain/workshop_reports.dart';
import 'widgets/work_report_table.dart';

/// Màn "Phân bổ chi phí tân trang" (artifact viec-phan-bo + viec-phan-bo-chia
/// + viec-xn-2 / viec-xn-3, duyệt 07/12/2026; web `/work/allocation`
/// `AllocationPage`). Tháng chọn ở đầu màn; chưa chốt là số tạm tính.
///
/// Quyền như route API: xem cần `kho.cost` + xem kỳ lương; Cách chia, Chốt,
/// Mở chốt cần `hr.payroll.lock` (ba lệnh có `Idempotency-Key`). Chốt hỏi lại
/// kèm số tiền và số cây; Mở chốt hỏi lại.
class WorkAllocationPage extends ConsumerStatefulWidget {
  const WorkAllocationPage({super.key});

  static String get title => 'Phân bổ chi phí ${Vocab.refurb}';

  @override
  ConsumerState<WorkAllocationPage> createState() => _WorkAllocationPageState();
}

class _WorkAllocationPageState extends ConsumerState<WorkAllocationPage> {
  String? _month;
  bool _sending = false;

  Future<void> _lock(AllocView v) async {
    final label = ymLabel(v.month);
    final ok = await showOmniConfirm(
      context: context,
      title: 'Chốt phân bổ chi phí ${Vocab.refurb} tháng $label?',
      message:
          '${Formatters.vnd(v.total)} cộng vào chi phí ${Vocab.refurb} của '
          '${v.doneUnits} ${Vocab.unit}. Không tạo phiếu chi, không đổi dòng tiền và '
          'Lãi lỗ.',
      confirmLabel: 'Chốt phân bổ',
    );
    if (!ok || !mounted) return;
    await _run(
      () => ref.read(workReportsActionsProvider).lock(v.month),
      'Đã chốt phân bổ.',
    );
  }

  Future<void> _unlock(AllocView v) async {
    final ok = await showOmniConfirm(
      context: context,
      title: 'Mở chốt phân bổ tháng ${ymLabel(v.month)}?',
      message:
          'Cách chia và số chia của ${v.doneUnits} ${Vocab.unit} đổi được cho tới khi '
          'chốt lại.',
      confirmLabel: 'Mở chốt',
      destructive: true,
    );
    if (!ok || !mounted) return;
    await _run(
      () => ref.read(workReportsActionsProvider).unlock(v.month),
      'Đã mở chốt phân bổ.',
    );
  }

  Future<void> _run(Future<Object?> Function() send, String done) async {
    if (_sending) return;
    setState(() => _sending = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await send();
      showOmniToast(null, done, messenger: messenger);
    } on AppException catch (e) {
      showOmniToast(null, e.message, messenger: messenger);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _options(AllocView v, bool canEdit) => showOmniSheet<void>(
    context: context,
    builder: (_) => AllocOptionsSheet(view: v, canEdit: canEdit),
  );

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(workReportPermsProvider);
    if (!perms.allocation) {
      return Scaffold(
        appBar: OmniAppBar(title: WorkAllocationPage.title),
        body: const OmniEmptyState(
          key: ValueKey('alloc-denied'),
          icon: LucideIcons.lock,
          tone: OmniEmptyTone.neutral,
          title: 'Chưa có quyền xem',
          message:
              'Màn này có số tiền lương và giá vốn: cần quyền xem kỳ lương và '
              'quyền xem giá vốn kho.',
        ),
      );
    }
    final current = ref.watch(workMonthProvider);
    final month = _month ?? current;
    final async = ref.watch(allocationProvider(month));
    final v = async.valueOrNull;
    final canLock = perms.payrollLock;

    // Header sạch (duyệt 09/12/2026): "Cách chia" cuối hàng tháng.
    final options = v != null
        ? IconButton(
            key: const ValueKey('alloc-options'),
            tooltip: 'Cách chia',
            onPressed: () => _options(v, canLock && !v.isLocked),
            icon: const Icon(
              LucideIcons.slidersHorizontal,
              size: OmniIconSize.md,
            ),
          )
        : null;
    final bar = OmniPeriodBar(
      key: const ValueKey('alloc-month'),
      label: 'Tháng ${ymLabel(month)}',
      prevKey: const ValueKey('alloc-prev'),
      nextKey: const ValueKey('alloc-next'),
      prevTooltip: 'Tháng trước',
      nextTooltip: 'Tháng sau',
      onPrev: () => setState(() => _month = shiftYm(month, -1)),
      onNext: month.compareTo(current) < 0
          ? () => setState(() => _month = shiftYm(month, 1))
          : null,
    );
    final period = options == null ? bar : OmniRowActions.trail(bar, [options]);

    final OmniBottomDock? dock = v == null || !canLock
        ? null
        : OmniBottomDock(
            key: const ValueKey('alloc-dock'),
            action: v.isLocked
                ? OutlinedButton(
                    key: const ValueKey('alloc-unlock'),
                    onPressed: _sending ? null : () => _unlock(v),
                    child: const Text('Mở chốt', maxLines: 1),
                  )
                : FilledButton(
                    key: const ValueKey('alloc-lock'),
                    onPressed: _sending || v.doneUnits == 0
                        ? null
                        : () => _lock(v),
                    child: Text(
                      'Chốt phân bổ tháng ${ymLabel(v.month)}',
                      maxLines: 1,
                    ),
                  ),
          );

    final body = RefreshIndicator.adaptive(
      onRefresh: () => ref.refresh(allocationProvider(month).future),
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          _pad(period, top: OmniSpacing.xs),
          ...switch (async) {
            AsyncError(:final error) when v == null => [
              SliverFillRemaining(
                hasScrollBody: false,
                child: OmniErrorView(
                  error: error,
                  onRetry: () => ref.invalidate(allocationProvider(month)),
                ),
              ),
            ],
            _ when v == null => [
              const SliverPadding(
                padding: EdgeInsets.all(OmniSpacing.lg),
                sliver: SliverToBoxAdapter(
                  child: OmniSkeletonList(inline: true, height: 72),
                ),
              ),
            ],
            _ => _content(context, v),
          },
          SliverPadding(
            padding: EdgeInsets.only(
              bottom: dock != null
                  ? OmniDockLayer.listBottom(context)
                  : OmniFabLayer.listBottom(context, hasFab: false),
            ),
          ),
        ],
      ),
    );

    return Scaffold(
      appBar: OmniAppBar(title: WorkAllocationPage.title),
      body: OmniDockLayer(body: body, dock: dock),
    );
  }

  Widget _pad(Widget child, {double top = OmniSpacing.md}) => SliverPadding(
    padding: EdgeInsets.fromLTRB(OmniSpacing.lg, top, OmniSpacing.lg, 0),
    sliver: SliverToBoxAdapter(child: child),
  );

  List<Widget> _content(BuildContext context, AllocView v) {
    final scheme = Theme.of(context).colorScheme;
    String avg(AllocSide s) =>
        s.avg == null ? '' : ' · TB ${Formatters.vnd(s.avg)} / ${Vocab.unit}';
    return [
      _pad(
        OmniTotalCard(
          key: const ValueKey('alloc-total'),
          label: 'Tổng chi phí ${Vocab.refurb} tháng',
          amount: Formatters.vnd(v.total),
          stats: [
            for (final t in v.templates)
              OmniTotalStat(
                key: ValueKey('alloc-stat-${t.key}'),
                value: Formatters.vnd(v.side(t.key).pool),
                label:
                    '${workshopShort(t)} · ${v.side(t.key).n} ${Vocab.unit} '
                    'xong${avg(v.side(t.key))}',
              ),
          ],
          child: Align(
            alignment: Alignment.centerLeft,
            child: v.isLocked
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const OmniStatusLabel(
                        key: ValueKey('alloc-locked'),
                        label: 'Đã chốt phân bổ',
                        tone: OmniTone.success,
                        icon: LucideIcons.lock,
                      ),
                      const SizedBox(height: OmniSpacing.xs),
                      Text(
                        'ngày ${vnDateText(v.locked!.at)} bởi '
                        '${v.locked!.byName ?? '—'}',
                        style: OmniType.caption.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  )
                : const OmniStatusLabel(
                    key: ValueKey('alloc-draft'),
                    label: 'Chưa chốt · đang tạm tính',
                    tone: OmniTone.warning,
                  ),
          ),
        ),
      ),
      for (final w in v.warnings)
        _pad(
          OmniBanner(
            key: ValueKey('alloc-warn-${w.code}-${w.kind ?? ''}'),
            tone: OmniBannerTone.warning,
            message: allocWarningText(w, v.month, templates: v.templates),
          ),
        ),
      _pad(
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const OmniGroupHeader(title: 'Chi phí cần chia'),
            WorkReportTable(
              key: const ValueKey('alloc-pool'),
              columns: [
                const WorkReportColumn('Khoản', flex: 4),
                for (final t in v.templates)
                  WorkReportColumn(workshopShort(t), flex: 3),
              ],
              bold: const {3},
              rows: [
                [
                  'Lương, tăng ca, thưởng KPI',
                  for (final t in v.templates)
                    Formatters.vnd(v.labor.of(t.key)),
                ],
                [
                  'Vật tư xưởng xuất dùng chung',
                  for (final t in v.templates) Formatters.vnd(v.mat.of(t.key)),
                ],
                [
                  'Chi phí xưởng từ Sổ chi phí',
                  for (final t in v.templates) Formatters.vnd(v.exp.of(t.key)),
                ],
                [
                  'Tổng',
                  for (final t in v.templates) Formatters.vnd(v.poolOf(t.key)),
                ],
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                OmniSpacing.lg,
                OmniSpacing.sm,
                OmniSpacing.lg,
                0,
              ),
              child: Text(
                [
                  for (final t in v.templates)
                    '${v.people.of(t.key)} người đội ${workshopShortLower(t)}',
                ].join(' · '),
                style: OmniType.caption.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
        top: OmniSpacing.lg,
      ),
      for (final t in v.templates) ..._units(context, v, t),
    ];
  }

  List<Widget> _units(BuildContext context, AllocView v, IndustryTemplate t) {
    final kind = t.key;
    final side = v.side(kind);
    final how = workshopByPoints(t)
        ? (v.opt.co == 'eq' ? 'chia đều' : 'theo điểm KPI')
        : 'chia đều';
    final title =
        '${workshopShort(t)} · ${side.n} ${Vocab.unit} xong tháng '
        '${ymLabel(v.month)} · $how';
    return [
      _pad(OmniGroupHeader(title: title), top: OmniSpacing.lg),
      if (side.items.isEmpty)
        _pad(
          Text(
            workshopIsBoard(t)
                ? 'Chưa có ${Vocab.unit} nào nghiệm thu đạt trong tháng này.'
                : 'Chưa có ${Vocab.unit} nào được admin xác nhận xong trong tháng này.',
            key: ValueKey('alloc-empty-$kind'),
            style: OmniType.caption.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          top: 0,
        )
      else
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: OmniSpacing.lg),
          sliver: OmniSliverGroup(
            dividerIndent: 16,
            itemCount: side.items.length,
            itemBuilder: (context, i) {
              final it = side.items[i];
              final sub = [
                if (it.finishedAt != null)
                  'Xong ${Formatters.dayMonth(it.finishedAt!)}',
                if (it.points != null) '${it.points} điểm',
              ].join(' · ');
              return OmniMoneyRow(
                key: ValueKey('alloc-unit-${it.unitId}'),
                title: it.title,
                amount: Formatters.vnd(it.share),
                subtitle: Text(sub),
                status: Text(
                  'tổng ${Formatters.vnd(it.cost)}',
                  style: OmniType.caption.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                semanticsLabel:
                    '${it.title}, phần chia ${Formatters.vnd(it.share)}, '
                    '$sub, chi phí ${Vocab.refurb} sau chia '
                    '${Formatters.vnd(it.cost)}',
              );
            },
          ),
        ),
    ];
  }
}

/// "Cách chia" (artifact viec-phan-bo-chia): đàn cơ theo điểm / đều, nhóm Sổ
/// chi phí tính vào chi phí xưởng. API lưu MỘT cách chia cho mọi tháng chưa
/// chốt (kiem-dinh A32); tháng đã chốt giữ cách chia trong bản chốt.
class AllocOptionsSheet extends ConsumerStatefulWidget {
  const AllocOptionsSheet({
    super.key,
    required this.view,
    required this.canEdit,
  });

  final AllocView view;

  /// `hr.payroll.lock` và tháng đang xem chưa chốt.
  final bool canEdit;

  @override
  ConsumerState<AllocOptionsSheet> createState() => _AllocOptionsSheetState();
}

class _AllocOptionsSheetState extends ConsumerState<AllocOptionsSheet> {
  late String _co = widget.view.opt.co;
  late final Set<String> _cats = {...widget.view.opt.cats};
  bool _sending = false;
  String? _catsError;

  Future<void> _save() async {
    if (_sending) return;
    setState(() {
      _sending = true;
      _catsError = null;
    });
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref
          .read(workReportsActionsProvider)
          .saveAllocOptions(
            AllocOptions(
              co: _co,
              cats: [
                for (final g in widget.view.groups)
                  if (_cats.contains(g.id)) g.id,
              ],
            ),
          );
      showOmniToast(null, 'Đã lưu cách chia', messenger: messenger);
      navigator.pop();
    } on ValidationException catch (e) {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _catsError = e.firstFor('cats') ?? e.firstFor('co') ?? e.message;
      });
    } on AppException catch (e) {
      if (!mounted) return;
      setState(() => _sending = false);
      showOmniToast(null, e.message, messenger: messenger);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final edit = widget.canEdit && !_sending;
    final muted = OmniType.caption.copyWith(color: scheme.onSurfaceVariant);
    return OmniSheetBody(
      semanticsLabel: 'Cách chia',
      header: const OmniSheetHeader(
        title: 'Cách chia',
        subtitle: 'Áp cho mọi tháng chưa chốt',
      ),
      footer: widget.canEdit
          ? FilledButton(
              key: const ValueKey('alloc-opt-save'),
              onPressed: _sending ? null : _save,
              child: const Text('Lưu cách chia', maxLines: 1),
            )
          : null,
      children: [
        if (widget.view.isLocked)
          Text(
            'Đã chốt nên cách chia của tháng này giữ nguyên. Mở chốt để đổi.',
            key: const ValueKey('alloc-opt-locked'),
            style: muted,
          ),
        // Nhóm chia theo điểm (piano: Đàn cơ) chọn được cách chia; nhóm
        // chia đều chỉ nêu cách chia (Đợt 3b: theo `templates[].alloc`).
        for (final t in widget.view.templates)
          if (workshopByPoints(t)) ...[
            Text(workshopShort(t), style: OmniType.bodyStrong),
            OmniChoiceTiles(
              key: const ValueKey('alloc-opt-co'),
              columns: 1,
              tiles: [
                OmniChoiceTile(
                  'Theo điểm KPI của ${Vocab.unit}',
                  key: const ValueKey('alloc-co-pts'),
                ),
                OmniChoiceTile(
                  'Chia đều mỗi ${Vocab.unit}',
                  key: const ValueKey('alloc-co-eq'),
                ),
              ],
              selected: _co == 'eq' ? 1 : 0,
              onSelected: edit
                  ? (i) => setState(() => _co = i == 1 ? 'eq' : 'pts')
                  : null,
            ),
          ],
        for (final t in widget.view.templates)
          if (!workshopByPoints(t))
            Text(
              '${workshopShort(t)}: chia đều mỗi ${Vocab.unit} xác nhận xong '
              'trong tháng',
              style: muted,
            ),
        Text(
          'Nhóm Sổ chi phí tính vào chi phí xưởng',
          style: OmniType.bodyStrong,
        ),
        if (widget.view.groups.isEmpty)
          Text('Chưa có nhóm chi phí nào.', style: muted)
        else
          OmniGroupSection(
            dividerIndent: 16,
            children: [
              for (final g in widget.view.groups)
                OmniGroupRow(
                  key: ValueKey('alloc-cat-${g.id}'),
                  title: g.name,
                  selected: _cats.contains(g.id),
                  chevron: false,
                  onTap: edit
                      ? () => setState(() {
                          if (!_cats.remove(g.id)) _cats.add(g.id);
                          _catsError = null;
                        })
                      : null,
                ),
            ],
          ),
        if (_catsError case final e?)
          Text(
            e,
            key: const ValueKey('alloc-opt-error'),
            style: OmniType.caption.copyWith(
              color: OmniColors.dangerTextOf(context),
            ),
          ),
        Text(
          'Không chọn nhóm Lương vì lương đã lấy từ Bảng lương. Chỉ chọn nhóm '
          'chi cho riêng xưởng (thuê xưởng, điện xưởng, dụng cụ…).',
          style: muted,
        ),
      ],
    );
  }
}
