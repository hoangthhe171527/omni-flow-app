import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/nav/shell_tab_routes.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../application/nk_providers.dart';
import '../data/nk_api.dart';
import '../domain/nk_format.dart';
import '../domain/nk_models.dart';
import '../domain/nk_process.dart';
import '../routes.dart';
import 'widgets/nk_nav.dart';

/// Quy trình nhập khẩu (artifact nk-process · nk-process-steps · nk-filter,
/// duyệt 07/12/2026; web `process-page.tsx`).
///
/// Phân đoạn "Tiến độ lô": khối tổng (Lô đang chạy · số bước, khoảng N ngày ·
/// Lô còn sót việc — chạm để lọc · Việc đã xong) + "Tiến độ từng lô": mỗi lô
/// đang chạy có bước hiện tại, xong/tổng, việc sót ở bước trước, ETA (trễ thì
/// ghi số ngày); lô còn sót lên đầu. "Lọc" mở sheet Đang ở bước · Nhà cung
/// cấp · Sắp xếp (thay ▾ lọc / sắp xếp từng cột của bảng web). Chạm lô mở
/// Chi tiết lô NGAY dưới màn này (giữ tab).
///
/// Phân đoạn "Các bước": mỗi bước có người, khoảng N ngày, số việc, lô đang ở
/// bước (bước có lô tô đậm); chạm mở sheet mô tả + việc cần làm + các lô.
///
/// "Sửa" (`nk.settings`) ở đầu nhóm Các bước mở Sửa quy trình.
class NkProcessPage extends ConsumerStatefulWidget {
  const NkProcessPage({super.key});

  @override
  ConsumerState<NkProcessPage> createState() => _NkProcessPageState();
}

class _NkProcessPageState extends ConsumerState<NkProcessPage> {
  int _seg = 0;
  NkProcFilter _f = nkNoProcFilter;

  int get _activeFilters =>
      [_f.stepId, _f.supplierId, _f.sort].where((v) => v != null).length;

  void _retry() {
    ref.invalidate(nkSettingsProvider);
    ref.invalidate(nkLotsProvider);
  }

  Future<void> _refresh() async {
    _retry();
    await ref.read(nkProcessViewProvider.future);
  }

  Future<void> _filter(List<NkLot> running, List<NkStep> steps) async {
    final suppliers = nkProcSuppliers(running);
    NkProcFilter of(OmniFilterSelection sel) => (
      stepId: sel['step']?.firstOrNull,
      supplierId: sel['supplier']?.firstOrNull,
      missingOnly: _f.missingOnly,
      sort: NkProcSort.values
          .where((s) => s.name == sel['sort']?.firstOrNull)
          .firstOrNull,
    );
    final stepOptions = [
      for (final (i, s) in steps.indexed)
        if (nkProcLotsAt(running, s.id).isNotEmpty)
          OmniFilterOption(s.id, '${i + 1}. ${s.name}'),
    ];
    final picked = await showOmniFilterSheet(
      context: context,
      resultNoun: 'lô',
      groups: [
        if (stepOptions.isNotEmpty)
          OmniFilterGroup(
            id: 'step',
            title: 'Đang ở bước',
            options: stepOptions,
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
        OmniFilterGroup(
          id: 'sort',
          title: 'Sắp xếp',
          options: [
            for (final s in NkProcSort.values)
              OmniFilterOption(s.name, s.label),
          ],
        ),
      ],
      initial: {
        if (_f.stepId case final v?) 'step': {v},
        if (_f.supplierId case final v?) 'supplier': {v},
        if (_f.sort case final v?) 'sort': {v.name},
      },
      countResults: (sel) => nkProcShown(running, steps, of(sel)).length,
    );
    if (picked == null || !mounted) return;
    setState(() => _f = of(picked));
  }

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(nkPermsProvider);
    final view = ref.watch(nkProcessViewProvider);
    final subPage = !ShellTabRoutes.reachable(context, ImportRoutes.process);
    return Scaffold(
      appBar: OmniAppBar(
        title: 'Quy trình nhập khẩu',
        showAccount: !subPage,
        fallbackBack: subPage
            ? () => GoRouter.maybeOf(context)?.go(ImportRoutes.trackPath)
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
            : OmniAsyncView<({NkSettings settings, List<NkLot> lots})>(
                value: view,
                onRetry: _retry,
                loading: const OmniSkeletonList(count: 6, height: 72),
                data: (v) => _body(context, v.settings.steps, v.lots),
              ),
      ),
    );
  }

  Widget _body(BuildContext context, List<NkStep> steps, List<NkLot> lots) {
    final running = nkProcRunning(lots);
    final sum = NkProcSummary.of(steps, running);
    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(
        key: const ValueKey('nk-proc-list'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          16,
          4,
          16,
          OmniFabLayer.listBottom(context, hasFab: false),
        ),
        children: [
          if (_seg == 0) ...[
            OmniTotalCard(
              key: const ValueKey('nk-proc-total'),
              label: 'Lô đang chạy',
              trailingLabel: nkProcessHeadline(sum.steps, sum.days),
              amount: '${NkFormat.number(sum.running)} lô',
              stats: [
                OmniTotalStat(
                  key: const ValueKey('nk-proc-missing'),
                  value: '${NkFormat.number(sum.missingLots)} lô',
                  label: 'Lô còn sót việc',
                  warning: sum.missingLots > 0,
                  active: _f.missingOnly,
                  onTap: sum.missingLots > 0 || _f.missingOnly
                      ? () => setState(
                          () => _f = (
                            stepId: _f.stepId,
                            supplierId: _f.supplierId,
                            missingOnly: !_f.missingOnly,
                            sort: _f.sort,
                          ),
                        )
                      : null,
                ),
                OmniTotalStat(
                  key: const ValueKey('nk-proc-done'),
                  value: '${sum.done}/${sum.total}',
                  label: 'Việc đã xong',
                ),
              ],
            ),
            const SizedBox(height: OmniGroupSection.gap),
          ],
          OmniSegmented(
            key: const ValueKey('nk-proc-seg'),
            labels: const ['Tiến độ lô', 'Các bước'],
            counts: [sum.running, sum.steps],
            index: _seg,
            onChanged: (i) => setState(() => _seg = i),
          ),
          const SizedBox(height: OmniGroupSection.gap),
          if (_seg == 0)
            ..._progress(context, running, steps)
          else
            _stepList(
              context,
              running,
              steps,
              canEdit: ref.watch(nkPermsProvider).processEdit,
            ),
        ],
      ),
    );
  }

  List<Widget> _progress(
    BuildContext context,
    List<NkLot> running,
    List<NkStep> steps,
  ) {
    if (running.isEmpty) {
      return const [
        OmniEmptyState(
          compact: true,
          icon: LucideIcons.listChecks,
          title: 'Chưa có lô nào đang chạy',
          message: 'Lô chưa về kho hiện ở đây cùng việc đã xong.',
        ),
      ];
    }
    final shown = nkProcShown(running, steps, _f);
    final today = ref.watch(nkTodayProvider);
    final filters = _activeFilters;
    if (shown.isEmpty) {
      return [
        OmniEmptyState.filtered(
          key: const ValueKey('nk-proc-filtered-empty'),
          title: 'Không có lô khớp bộ lọc',
          onAction: () => setState(() => _f = nkNoProcFilter),
        ),
      ];
    }
    return [
      OmniGroupSection(
        key: const ValueKey('nk-proc-progress'),
        title: 'Tiến độ từng lô',
        dividerIndent: 16,
        trailingTitle: TextButton(
          key: const ValueKey('nk-proc-filter'),
          onPressed: () => _filter(running, steps),
          child: Text(filters == 0 ? 'Lọc' : 'Lọc · $filters'),
        ),
        children: [
          for (final l in shown)
            _ProgressRow(
              key: ValueKey('nk-proc-lot-${l.id}'),
              lot: l,
              steps: steps,
              today: today,
              onTap: () => nkPushSub<void>(context, l.id),
            ),
        ],
      ),
    ];
  }

  void _edit() => context.pushNamed(ImportRoutes.processEdit);

  Widget _stepList(
    BuildContext context,
    List<NkLot> running,
    List<NkStep> steps, {
    required bool canEdit,
  }) {
    if (steps.isEmpty) {
      return OmniEmptyState(
        compact: true,
        icon: LucideIcons.listChecks,
        title: 'Chưa có bước nào',
        actionLabel: canEdit ? 'Sửa quy trình' : null,
        onAction: canEdit ? _edit : null,
      );
    }
    // Header sạch (duyệt 09/12/2026): "Sửa" ở đầu nhóm các bước — đúng thứ
    // nó sửa — thay vì trên thanh trên.
    return OmniGroupSection(
      key: const ValueKey('nk-proc-steps'),
      title: '${steps.length} bước',
      trailingTitle: canEdit
          ? TextButton(
              key: const ValueKey('nk-proc-edit'),
              onPressed: _edit,
              child: const Text('Sửa'),
            )
          : null,
      dividerIndent: 56,
      children: [
        for (final (i, s) in steps.indexed)
          () {
            final at = nkProcLotsAt(running, s.id);
            return OmniGroupRow(
              key: ValueKey('nk-proc-step-${s.id}'),
              leading: OmniNumberTile(i + 1, active: at.isNotEmpty),
              title: s.name,
              subtitle: _stepLine(s),
              value: switch (at.length) {
                0 => '—',
                1 => at.single.code,
                _ => '${at.length} lô',
              },
              semanticsLabel: [
                'Bước ${i + 1}',
                s.name,
                _stepLine(s),
                if (at.isEmpty) 'không có lô' else '${at.length} lô ở bước này',
              ].join(', '),
              onTap: () => _openStep(context, i, s, at),
            );
          }(),
      ],
    );
  }

  /// "Admin · khoảng 3 ngày · 3 việc" (web `proc.who`; người trống thì bỏ).
  static String _stepLine(NkStep s) => [
    if (s.who.trim().isNotEmpty) s.who.trim(),
    'khoảng ${s.days} ngày',
    '${s.docs.length} việc',
  ].join(' · ');

  /// Sheet một bước (thẻ bước của web): mô tả, việc cần làm, lô ở bước này.
  Future<void> _openStep(
    BuildContext context,
    int i,
    NkStep s,
    List<NkLot> at,
  ) => showOmniSheet<void>(
    context: context,
    builder: (sheet) => OmniSheetBody(
      key: const ValueKey('nk-proc-step-sheet'),
      header: OmniSheetHeader(
        title: 'Bước ${i + 1} · ${s.name}',
        subtitle: [
          nkStepStageLabels[s.stage]!,
          if (s.who.trim().isNotEmpty) s.who.trim(),
          'khoảng ${s.days} ngày',
        ].join(' · '),
      ),
      children: [
        if (s.desc.trim().isNotEmpty)
          OmniGroupSection(
            children: [
              OmniGroupRow(
                title: s.desc.trim(),
                maxTitleLines: 8,
                chevron: false,
              ),
            ],
          ),
        OmniGroupSection(
          title: 'Việc cần làm · ${s.docs.length}',
          children: [
            for (final d in s.docs) OmniGroupRow(title: d, chevron: false),
            if (s.docs.isEmpty)
              const OmniGroupRow(title: 'Chưa có việc nào.', chevron: false),
          ],
        ),
        OmniGroupSection(
          title: 'Lô ở bước này · ${at.length}',
          children: [
            for (final l in at)
              OmniGroupRow(
                key: ValueKey('nk-proc-step-lot-${l.id}'),
                title: l.code,
                subtitle: [
                  ?l.supplierName,
                  if (l.eta case final e?) 'ETA ${NkFormat.dayMonth(e)}',
                  '${l.proc.done}/${l.proc.total} việc',
                ].join(' · '),
                onTap: () {
                  Navigator.of(sheet).pop();
                  nkPushSub<void>(context, l.id);
                },
              ),
            if (at.isEmpty)
              const OmniGroupRow(
                title: 'Không có lô nào ở bước này.',
                chevron: false,
              ),
          ],
        ),
      ],
    ),
  );
}

/// Một lô của "Tiến độ từng lô" (artifact nk-process): mã · chặng, xong/tổng
/// bên phải; dòng phụ "Bước N · tên bước · NCC · ETA dd/mm (trễ N ngày)", dòng
/// `Sót: tên bước: việc và N việc khác`; nhãn đỏ "Sót N".
class _ProgressRow extends StatelessWidget {
  const _ProgressRow({
    super.key,
    required this.lot,
    required this.steps,
    required this.today,
    required this.onTap,
  });

  final NkLot lot;
  final List<NkStep> steps;
  final String today;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l = lot;
    final no = nkProcStepNo(l, steps);
    final late = l.lateDays(today);
    final miss = nkProcMissLine(l, steps);
    final lines = [
      [
        if (no > 0) 'Bước $no · ${steps[no - 1].name}',
        ?l.supplierName,
        if (l.eta case final e?)
          [
            'ETA ${NkFormat.dayMonth(e)}',
            if (late > 0) 'trễ $late ngày',
          ].join(' · ')
        else
          'chưa có ETA',
      ].join(' · '),
      ?miss,
    ];
    return OmniMoneyRow(
      title: '${l.code} · ${l.stage.short}',
      amount: l.proc.total == 0 ? '—' : '${l.proc.done}/${l.proc.total}',
      subtitle: Text(
        lines.join('\n'),
        maxLines: 4,
        style: TextStyle(fontFeatures: OmniType.tabular),
      ),
      subtitleMaxLines: 4,
      status: l.proc.missing.isEmpty
          ? null
          : OmniStatusLabel(
              label: 'Sót ${l.proc.missing.length}',
              tone: OmniTone.danger,
            ),
      semanticsLabel: [
        l.code,
        l.stageLabel,
        '${l.proc.done} trên ${l.proc.total} việc đã xong',
        ...lines,
      ].join(', '),
      onTap: onTap,
    );
  }
}
