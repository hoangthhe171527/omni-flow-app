import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/error/app_exception.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../../security/session/session_controller.dart';
import '../application/kpi_providers.dart';
import '../application/kpi_settings.dart';
import '../data/kpi_api.dart';
import '../domain/kpi_format.dart';
import '../domain/kpi_models.dart';
import '../domain/kpi_permissions.dart';
import '../domain/kpi_rules.dart' show kpiCountingMetric;
import 'workshop_rules_pages.dart' show kpiPerLabels;

/// Màn "Chốt thưởng tháng" trên mobile (duyệt artifact 2 ngày 21/12/2026):
/// - Chọn tháng, chuyển đội (Tân trang đàn cơ / Tân trang đàn điện).
/// - 4 thẻ tổng quan: Điểm ghi nhận, Điểm trừ lỗi / trả về, Điểm thực đạt,
///   Thưởng chốt tháng.
/// - Danh sách cây lỗi / khách trả về lọc ĐỘNG theo `plan.rules` (không viết
///   cứng loại lỗi).
/// - Sheet "+ Ghi nhận cây lỗi" CHỈ tìm / chọn cây đã xác nhận
///   (`/projects/{id}/approved`), không nhập tay.
/// - Chốt thưởng / Mở chốt cho người có `kpi.close`.
class WorkshopSettlementPage extends ConsumerStatefulWidget {
  const WorkshopSettlementPage({super.key});

  @override
  ConsumerState<WorkshopSettlementPage> createState() =>
      _WorkshopSettlementPageState();
}

class _WorkshopSettlementPageState
    extends ConsumerState<WorkshopSettlementPage> {
  late String _period = ref.read(kpiThisMonthProvider);
  String? _selectedPlanId;
  String _kindFilter = 'all';
  bool _busy = false;

  String _shiftPeriod(String period, int delta) {
    final parts = period.split('-');
    final y = int.tryParse(parts[0]) ?? DateTime.now().year;
    final m = int.tryParse(parts[1]) ?? DateTime.now().month;
    final d = DateTime(y, m + delta);
    return '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}';
  }

  Future<void> _refresh(String? planId) async {
    ref.invalidate(kpiOverviewProvider(_period));
    if (planId != null && planId.isNotEmpty) {
      ref.invalidate(kpiPlanProvider(planId));
    }
  }

  Future<void> _openAddDefect(
    KpiPlanDetail detail,
    String projectId,
    Set<String> loggedTaskIds,
  ) async {
    final saved = await showOmniSheet<bool>(
      context: context,
      builder: (_) => _AddDefectSheet(
        detail: detail,
        projectId: projectId,
        loggedTaskIds: loggedTaskIds,
      ),
    );
    if (saved == true && mounted) {
      await _refresh(detail.id);
    }
  }

  Future<void> _voidDefect(KpiPlanDetail detail, KpiAdjustment adj) async {
    final reason = await showOmniPrompt(
      context: context,
      title: 'Huỷ ghi nhận lỗi',
      hintText: 'Lý do huỷ (ví dụ: ghi nhầm serial)…',
      confirmLabel: 'Xác nhận huỷ',
      maxLength: 500,
    );
    if (reason == null || reason.trim().isEmpty || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref
          .read(kpiApiProvider)
          .voidAdjustment(detail.id, adj.id, reason: reason.trim());
      if (mounted) {
        showOmniToast(context, 'Đã huỷ ghi nhận lỗi.');
        await _refresh(detail.id);
      }
    } on AppException catch (e) {
      if (mounted) showOmniToast(context, e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _closePlan(KpiPlanDetail detail, {bool early = false}) async {
    setState(() => _busy = true);
    try {
      await ref.read(kpiApiProvider).close(detail.id, early: early);
      if (mounted) {
        showOmniToast(
          context,
          'Đã chốt thưởng ${KpiFormat.monthLabel(_period)}.',
        );
        await _refresh(detail.id);
      }
    } on AppException catch (e) {
      if (!mounted) return;
      if (!early &&
          (e.message.toLowerCase().contains('chưa hết') ||
              e.message.contains('EARLY_CLOSE'))) {
        final ok = await showOmniConfirm(
          context: context,
          title: 'Chốt sớm ${KpiFormat.monthLabel(_period)}?',
          message:
              'Tháng này chưa kết thúc. Các lỗi ghi sau khi chốt sẽ chuyển sang kỳ kế.',
          confirmLabel: 'Chốt sớm',
        );
        if (ok && mounted) {
          await _closePlan(detail, early: true);
        }
        return;
      }
      showOmniToast(context, e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reopenPlan(KpiPlanDetail detail) async {
    final reason = await showOmniPrompt(
      context: context,
      title: 'Mở chốt thưởng ${KpiFormat.monthLabel(_period)}',
      hintText: 'Lý do mở lại kỳ đã chốt…',
      confirmLabel: 'Mở chốt',
      maxLength: 500,
    );
    if (reason == null || reason.trim().isEmpty || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref
          .read(kpiApiProvider)
          .voidClose(detail.id, reason: reason.trim());
      if (mounted) {
        showOmniToast(context, 'Đã mở chốt ${KpiFormat.monthLabel(_period)}.');
        await _refresh(detail.id);
      }
    } on AppException catch (e) {
      if (mounted) showOmniToast(context, e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final access = ref.watch(kpiAccessProvider);
    final canClose = ref.watch(
      sessionProvider.select((s) => s.policy.can(KpiPermissions.close)),
    );
    final overviewAsync = ref.watch(kpiOverviewProvider(_period));

    return Scaffold(
      appBar: const OmniAppBar(title: 'Chốt thưởng tháng'),
      body: OmniAsyncView<KpiOverview?>(
        value: overviewAsync,
        onRetry: () async => ref.invalidate(kpiOverviewProvider(_period)),
        data: (overview) {
          final teamRows = [
            for (final r in overview?.rows ?? const <KpiOverviewRow>[])
              if (r.subject.type == 'team' &&
                  (r.goals.any((g) => g.metric == kpiCountingMetric) ||
                      r.source == 'tasks'))
                r,
          ];
          final activeId = teamRows.any((r) => r.planId == _selectedPlanId)
              ? _selectedPlanId!
              : (teamRows.firstOrNull?.planId ?? '');
          final detailAsync = activeId.isEmpty
              ? null
              : ref.watch(kpiPlanProvider(activeId));
          final configAsync = activeId.isEmpty
              ? null
              : ref.watch(kpiPlanConfigProvider(activeId));

          return RefreshIndicator.adaptive(
            onRefresh: () => _refresh(activeId.isEmpty ? null : activeId),
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.fromLTRB(
                OmniSpacing.lg,
                OmniSpacing.sm,
                OmniSpacing.lg,
                OmniFabLayer.listBottom(context, hasFab: false),
              ),
              children: [
                // Month stepper
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton(
                      constraints: const BoxConstraints(
                        minWidth: 44,
                        minHeight: 44,
                      ),
                      icon: const Icon(LucideIcons.chevronLeft),
                      tooltip: 'Tháng trước',
                      onPressed: () => setState(() {
                        _period = _shiftPeriod(_period, -1);
                        _kindFilter = 'all';
                      }),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Text(
                        KpiFormat.monthLabel(_period),
                        style: OmniType.title,
                      ),
                    ),
                    IconButton(
                      constraints: const BoxConstraints(
                        minWidth: 44,
                        minHeight: 44,
                      ),
                      icon: const Icon(LucideIcons.chevronRight),
                      tooltip: 'Tháng sau',
                      onPressed: () => setState(() {
                        _period = _shiftPeriod(_period, 1);
                        _kindFilter = 'all';
                      }),
                    ),
                  ],
                ),
                const SizedBox(height: OmniSpacing.sm),

                // Team chips — Wrap, ZERO scrollbars
                if (teamRows.isNotEmpty)
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final r in teamRows)
                        ChoiceChip(
                          label: Text(r.subject.name),
                          selected: r.planId == activeId,
                          onSelected: (_) => setState(() {
                            _selectedPlanId = r.planId;
                            _kindFilter = 'all';
                          }),
                        ),
                    ],
                  ),
                const SizedBox(height: OmniSpacing.md),

                if (activeId.isEmpty || detailAsync == null)
                  OmniEmptyState(
                    icon: LucideIcons.award,
                    tone: OmniEmptyTone.neutral,
                    title: 'Chưa có chỉ tiêu xưởng',
                    message:
                        '${KpiFormat.monthLabel(_period)} chưa giao KPI cho đội Tân trang đàn cơ / đàn điện.',
                  )
                else
                  OmniAsyncView<KpiPlanDetail>(
                    value: detailAsync,
                    onRetry: () async =>
                        ref.invalidate(kpiPlanProvider(activeId)),
                    data: (detail) {
                      final rawCounting =
                          configAsync?.valueOrNull?.config['counting'];
                      final projectIds =
                          rawCounting is Map &&
                              rawCounting['project_ids'] is List
                          ? (rawCounting['project_ids'] as List)
                                .map((e) => '$e')
                                .where((s) => s.isNotEmpty)
                                .toList()
                          : const <String>[];
                      final projectId = projectIds.isEmpty
                          ? ''
                          : projectIds.first;

                      final defects = [
                        for (final a in detail.adjustments)
                          if (a.kind != 'bonus' && a.kind != 'penalty') a,
                      ];
                      final filtered = _kindFilter == 'all'
                          ? defects
                          : [
                              for (final a in defects)
                                if (a.kind == _kindFilter) a,
                            ];
                      final loggedIds = {
                        for (final a in defects)
                          if (a.refType == 'task' && (a.refId ?? '').isNotEmpty)
                            a.refId!,
                      };
                      final canAdjust =
                          !detail.closed && (access.manage || canClose);
                      final ruleMap = {for (final r in detail.rules) r.kind: r};
                      final grossN = detail.reward.grossN;
                      final ptsDeducted = detail.reward.pointsDeducted > 0
                          ? detail.reward.pointsDeducted
                          : detail.pointsDeducted;
                      final netN = detail.reward.n;

                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // 4 KPI summary tiles
                          GridView.count(
                            crossAxisCount: 2,
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            crossAxisSpacing: 10,
                            mainAxisSpacing: 10,
                            childAspectRatio: 1.7,
                            children: [
                              _StatTile(
                                label: 'Điểm ghi nhận',
                                value: '${KpiFormat.number(grossN)} đ',
                              ),
                              _StatTile(
                                label: 'Trừ lỗi / trả về',
                                value: ptsDeducted > 0
                                    ? '−${KpiFormat.number(ptsDeducted)} đ'
                                    : '0 đ',
                                valueColor: ptsDeducted > 0
                                    ? scheme.error
                                    : null,
                                sub: '${defects.length} cây lỗi',
                              ),
                              _StatTile(
                                label: 'Điểm thực đạt',
                                value: '${KpiFormat.number(netN)} đ',
                                valueColor: scheme.primary,
                              ),
                              _StatTile(
                                label: 'Thưởng chốt tháng',
                                value: KpiFormat.money(detail.pool),
                                sub: detail.reward.goldBonus > 0
                                    ? '★ +${KpiFormat.money(detail.reward.goldBonus)}'
                                    : (detail.closed ? 'Đã chốt' : 'Đang mở'),
                              ),
                            ],
                          ),
                          const SizedBox(height: OmniSpacing.md),

                          if (canAdjust) ...[
                            FilledButton.icon(
                              onPressed: _busy || projectId.isEmpty
                                  ? null
                                  : () => _openAddDefect(
                                      detail,
                                      projectId,
                                      loggedIds,
                                    ),
                              icon: const Icon(LucideIcons.plus, size: 18),
                              label: const Text('Ghi nhận cây lỗi / trả về'),
                            ),
                            const SizedBox(height: OmniSpacing.md),
                          ],

                          // Dynamic rule filter chips
                          if (detail.rules.isNotEmpty) ...[
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                ChoiceChip(
                                  label: Text('Tất cả (${defects.length})'),
                                  selected: _kindFilter == 'all',
                                  onSelected: (_) =>
                                      setState(() => _kindFilter = 'all'),
                                ),
                                for (final r in detail.rules)
                                  ChoiceChip(
                                    label: Text(
                                      '${(r.name ?? '').trim().isNotEmpty ? r.name! : KpiFormat.kindLabel(r.kind)} '
                                      '(${defects.where((d) => d.kind == r.kind).length})',
                                    ),
                                    selected: _kindFilter == r.kind,
                                    onSelected: (_) =>
                                        setState(() => _kindFilter = r.kind),
                                  ),
                              ],
                            ),
                            const SizedBox(height: OmniSpacing.sm),
                          ],

                          // Defect list
                          OmniGroupHeader(
                            title: 'Cây lỗi / trả về (${filtered.length})',
                          ),
                          if (filtered.isEmpty)
                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 16),
                              child: Text(
                                'Chưa có cây lỗi / khách trả về nào trong tháng này.',
                                textAlign: TextAlign.center,
                              ),
                            )
                          else
                            OmniGroupSection(
                              dividerIndent: 14,
                              children: [
                                for (final adj in filtered)
                                  Builder(
                                    builder: (context) {
                                      final rule = ruleMap[adj.kind];
                                      final isPts =
                                          rule?.per == 'points' ||
                                          (adj.points ?? 0) > 0;
                                      final value = isPts
                                          ? '−${KpiFormat.number(adj.points ?? rule?.amount.toDouble() ?? 0)} điểm'
                                          : '−${KpiFormat.money(adj.amount ?? rule?.amount ?? 0)}';
                                      final label =
                                          detail.ruleName(adj.kind) ??
                                          KpiFormat.kindLabel(adj.kind);
                                      return OmniGroupRow(
                                        title:
                                            adj.refLabel ??
                                            adj.refId ??
                                            'Cây đàn',
                                        subtitle: [
                                          label,
                                          if ((adj.note ?? '')
                                              .trim()
                                              .isNotEmpty)
                                            adj.note!.trim(),
                                        ].join(' · '),
                                        value: value,
                                        chevron: false,
                                        onTap: canAdjust
                                            ? () => _voidDefect(detail, adj)
                                            : null,
                                      );
                                    },
                                  ),
                              ],
                            ),
                          const SizedBox(height: OmniSpacing.lg),

                          // Payout preview (coefficient-only, NO workdays)
                          OmniGroupHeader(
                            title:
                                'Tạm chia thành viên (${detail.payouts.length})',
                          ),
                          OmniGroupSection(
                            dividerIndent: 14,
                            children: [
                              for (final p in detail.payouts)
                                OmniGroupRow(
                                  title: p.name,
                                  subtitle:
                                      'Hệ số ${KpiFormat.number(p.weight)}',
                                  value: KpiFormat.money(p.amount),
                                  chevron: false,
                                ),
                            ],
                          ),

                          if (canClose) ...[
                            const SizedBox(height: OmniSpacing.lg),
                            if (detail.closed)
                              OutlinedButton.icon(
                                onPressed: _busy
                                    ? null
                                    : () => _reopenPlan(detail),
                                icon: const Icon(LucideIcons.unlock, size: 18),
                                label: Text(
                                  'Mở chốt ${KpiFormat.monthLabel(_period)}',
                                ),
                              )
                            else
                              FilledButton.icon(
                                onPressed: _busy
                                    ? null
                                    : () => _closePlan(detail),
                                icon: const Icon(LucideIcons.lock, size: 18),
                                label: Text(
                                  'Chốt thưởng ${KpiFormat.monthLabel(_period)}',
                                ),
                              ),
                          ],
                        ],
                      );
                    },
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({
    required this.label,
    required this.value,
    this.sub,
    this.valueColor,
  });

  final String label;
  final String value;
  final String? sub;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: OmniType.caption.copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: OmniType.title.copyWith(
              color: valueColor ?? scheme.onSurface,
            ),
          ),
          if (sub != null) ...[
            const SizedBox(height: 2),
            Text(
              sub!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: OmniType.caption.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
        ],
      ),
    );
  }
}

class _AddDefectSheet extends ConsumerStatefulWidget {
  const _AddDefectSheet({
    required this.detail,
    required this.projectId,
    required this.loggedTaskIds,
  });

  final KpiPlanDetail detail;
  final String projectId;
  final Set<String> loggedTaskIds;

  @override
  ConsumerState<_AddDefectSheet> createState() => _AddDefectSheetState();
}

class _AddDefectSheetState extends ConsumerState<_AddDefectSheet> {
  final _searchCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  final _valueCtrl = TextEditingController();
  final _manualLabelCtrl = TextEditingController();
  final _manualValueCtrl = TextEditingController(text: '10');
  Timer? _debounce;
  List<Map<String, dynamic>> _items = const [];
  bool _loading = true;
  bool _saving = false;
  Map<String, dynamic>? _selected;
  late bool _manualTab = widget.detail.rules.isEmpty;
  bool _manualIsPoints = true;
  late String _kind = widget.detail.rules.firstOrNull?.kind ?? '';

  KpiPenaltyRule? get _activeRule =>
      widget.detail.rules.where((r) => r.kind == _kind).firstOrNull;

  bool get _isPoints => _activeRule?.per == 'points';

  @override
  void initState() {
    super.initState();
    final r = _activeRule;
    if (r != null) _valueCtrl.text = '${r.amount}';
    if (!_manualTab) {
      _fetch('');
    } else {
      _loading = false;
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.dispose();
    _noteCtrl.dispose();
    _valueCtrl.dispose();
    _manualLabelCtrl.dispose();
    _manualValueCtrl.dispose();
    super.dispose();
  }

  Future<void> _fetch(String q) async {
    setState(() => _loading = true);
    try {
      final list = await ref
          .read(kpiApiProvider)
          .approvedByProject(widget.projectId, q: q, perPage: 50);
      if (mounted) {
        setState(() {
          _items = list;
          _loading = false;
        });
      }
    } on AppException catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        showOmniToast(context, e.message);
      }
    }
  }

  Future<void> _submit() async {
    if (_manualTab) {
      final label = _manualLabelCtrl.text.trim();
      final numVal = num.tryParse(_manualValueCtrl.text.trim()) ?? 0;
      if (label.isEmpty || numVal <= 0) return;
      setState(() => _saving = true);
      try {
        await ref
            .read(kpiApiProvider)
            .addAdjustment(
              widget.detail.id,
              kind: _manualIsPoints ? 'manual_points_penalty' : 'penalty',
              amount: _manualIsPoints ? null : numVal.round(),
              points: _manualIsPoints ? numVal : null,
              note: _noteCtrl.text.trim().isEmpty
                  ? null
                  : _noteCtrl.text.trim(),
              refType: null,
              refId: null,
              refLabel: label.length > 200 ? label.substring(0, 200) : label,
            );
        if (mounted) Navigator.of(context).pop(true);
      } on AppException catch (e) {
        if (mounted) showOmniToast(context, e.message);
      } finally {
        if (mounted) setState(() => _saving = false);
      }
      return;
    }

    final tree = _selected;
    final rule = _activeRule;
    if (tree == null || rule == null) return;
    final numVal = num.tryParse(_valueCtrl.text.trim()) ?? rule.amount;
    final title = '${tree['title'] ?? ''}';
    final customer = tree['customer'] is String
        ? tree['customer'] as String
        : '';
    final refLabel = customer.isNotEmpty ? '$title · $customer' : title;

    setState(() => _saving = true);
    try {
      await ref
          .read(kpiApiProvider)
          .addAdjustment(
            widget.detail.id,
            kind: rule.kind,
            amount: _isPoints ? null : numVal.round(),
            points: _isPoints ? numVal : null,
            note: _noteCtrl.text.trim().isEmpty ? null : _noteCtrl.text.trim(),
            refType: 'task',
            refId: '${tree['id'] ?? ''}',
            refLabel: refLabel.length > 200
                ? refLabel.substring(0, 200)
                : refLabel,
          );
      if (mounted) Navigator.of(context).pop(true);
    } on AppException catch (e) {
      if (mounted) showOmniToast(context, e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final rules = widget.detail.rules;
    final manualVal = num.tryParse(_manualValueCtrl.text.trim()) ?? 0;
    final manualReady =
        _manualLabelCtrl.text.trim().isNotEmpty && manualVal > 0;
    final treeReady = _selected != null && _activeRule != null;
    final canSubmit = !_saving && (_manualTab ? manualReady : treeReady);
    final submitText = _manualTab
        ? (_manualIsPoints
              ? 'Ghi nhận lỗi${manualVal > 0 ? ' · −$manualVal điểm' : ''}'
              : 'Ghi nhận lỗi')
        : (_isPoints ? 'Ghi nhận lỗi · Trừ điểm' : 'Ghi nhận lỗi');

    return OmniSheetBody(
      semanticsLabel: 'Ghi nhận cây lỗi / trả về',
      header: const OmniSheetHeader(title: 'Ghi nhận cây lỗi'),
      footer: FilledButton(
        key: const ValueKey('defect-submit'),
        onPressed: canSubmit ? _submit : null,
        child: Text(submitText, maxLines: 1),
      ),
      children: [
        OmniSegmented(
          key: const ValueKey('defect-mode'),
          labels: const ['Chọn cây đã duyệt', 'Ghi lỗi thủ công'],
          index: _manualTab ? 1 : 0,
          onChanged: (i) {
            final nextManual = i == 1;
            setState(() => _manualTab = nextManual);
            if (!nextManual && _items.isEmpty && rules.isNotEmpty) {
              _fetch(_searchCtrl.text);
            }
          },
        ),
        const SizedBox(height: OmniSpacing.md),
        if (_manualTab) ...[
          TextField(
            key: const ValueKey('defect-manual-label'),
            controller: _manualLabelCtrl,
            maxLength: 200,
            decoration: const InputDecoration(
              labelText: 'Tên lỗi / Cây đàn *',
              hintText: 'VD: Xước thùng vận chuyển · YAMAHA U1H',
              counterText: '',
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: OmniSpacing.sm + 2),
          OmniSegmented(
            key: const ValueKey('defect-manual-unit'),
            labels: const ['Trừ điểm KPI', 'Trừ tiền trực tiếp'],
            index: _manualIsPoints ? 0 : 1,
            onChanged: (i) => setState(() {
              _manualIsPoints = i == 0;
              _manualValueCtrl.text = _manualIsPoints ? '10' : '200000';
            }),
          ),
          const SizedBox(height: OmniSpacing.sm + 2),
          TextField(
            key: const ValueKey('defect-manual-value'),
            controller: _manualValueCtrl,
            keyboardType: TextInputType.numberWithOptions(
              decimal: _manualIsPoints,
            ),
            decoration: InputDecoration(
              labelText: _manualIsPoints
                  ? 'Số điểm trừ *'
                  : 'Số tiền trừ (đ) *',
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: OmniSpacing.sm + 2),
          TextField(
            controller: _noteCtrl,
            maxLines: 2,
            decoration: const InputDecoration(
              labelText: 'Ghi chú chi tiết',
              hintText: 'Mô tả tình trạng lỗi, lý do trả về…',
            ),
          ),
        ] else if (rules.isEmpty)
          const Padding(
            padding: EdgeInsets.all(OmniSpacing.lg),
            child: Text(
              'Đội này chưa cấu hình danh mục loại lỗi trong cài đặt Trừ chất lượng. Bạn có thể chuyển sang tab Ghi lỗi thủ công.',
            ),
          )
        else ...[
          TextField(
            controller: _searchCtrl,
            decoration: const InputDecoration(
              prefixIcon: Icon(LucideIcons.search, size: 18),
              hintText: 'Tìm hãng, model, serial, tên khách…',
            ),
            onChanged: (v) {
              _debounce?.cancel();
              _debounce = Timer(
                const Duration(milliseconds: 250),
                () => _fetch(v),
              );
            },
          ),
          const SizedBox(height: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 220),
            child: _loading
                ? const Center(child: CircularProgressIndicator.adaptive())
                : _items.isEmpty
                ? const Padding(
                    padding: EdgeInsets.all(12),
                    child: Text('Không tìm thấy cây đã xác nhận.'),
                  )
                : ListView.separated(
                    shrinkWrap: true,
                    itemCount: _items.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, i) {
                      final c = _items[i];
                      final id = '${c['id'] ?? ''}';
                      final already = widget.loggedTaskIds.contains(id);
                      final picked = '${_selected?['id'] ?? ''}' == id;
                      return ListTile(
                        dense: true,
                        enabled: !already,
                        selected: picked,
                        title: Text('${c['title'] ?? ''}'),
                        subtitle: Text(
                          '${(c['customer'] as String?)?.isNotEmpty == true ? c['customer'] : 'Chưa có khách'}'
                          '${already ? ' · đã ghi lỗi kỳ này' : ''}',
                        ),
                        trailing: c['points'] != null
                            ? Text('${c['points']} đ')
                            : null,
                        onTap: already
                            ? null
                            : () => setState(() => _selected = c),
                      );
                    },
                  ),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _kind.isEmpty ? null : _kind,
            decoration: const InputDecoration(labelText: 'Loại lỗi'),
            items: [
              for (final r in rules)
                DropdownMenuItem(
                  value: r.kind,
                  child: Text(
                    '${(r.name ?? '').trim().isNotEmpty ? r.name! : KpiFormat.kindLabel(r.kind)}'
                    ' (${kpiPerLabels[r.per] ?? r.per})',
                  ),
                ),
            ],
            onChanged: (v) {
              if (v == null) return;
              final nextRule = rules.where((r) => r.kind == v).firstOrNull;
              setState(() {
                _kind = v;
                if (nextRule != null) _valueCtrl.text = '${nextRule.amount}';
              });
            },
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _valueCtrl,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: _isPoints ? 'Điểm trừ' : 'Số tiền trừ (đ)',
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _noteCtrl,
            maxLines: 2,
            decoration: const InputDecoration(
              labelText: 'Ghi chú chi tiết',
              hintText: 'Mô tả tình trạng lỗi, lý do trả về…',
            ),
          ),
        ],
      ],
    );
  }
}
