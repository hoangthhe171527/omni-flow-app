import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/error/app_exception.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../application/kpi_providers.dart';
import '../application/kpi_settings.dart';
import '../domain/kpi_config.dart';
import '../domain/kpi_format.dart';

/// Sửa một chỉ tiêu đội thợ trên app (Công việc › KPI đội thợ): chỉ tiêu,
/// thang thưởng, cách chia trong nhóm, trần trừ lỗi. Hệ số từng người, danh
/// mục lỗi, cách đếm cây giữ nguyên (sửa trên web `/kpi/rules`) — app gửi lại
/// nguyên cấu hình, chỉ thay các ô ở đây. Lưu là một phiên bản mới.
class WorkshopPlanPage extends ConsumerStatefulWidget {
  const WorkshopPlanPage({super.key, required this.planId});

  final String planId;

  @override
  ConsumerState<WorkshopPlanPage> createState() => _WorkshopPlanPageState();
}

class _WorkshopPlanPageState extends ConsumerState<WorkshopPlanPage> {
  KpiPlanConfig? _base;
  double? _target;
  List<KpiTierCfg> _tiers = const [];
  bool _rewardOn = false;
  String? _split;
  double _capPct = 30;

  bool _touched = false;
  bool _busy = false;
  bool _saved = false;
  String? _error;

  void _init(KpiPlanConfig p) {
    _base = p;
    final goals = p.config['goals'];
    final first = goals is List && goals.isNotEmpty && goals.first is Map
        ? (goals.first as Map)['target']
        : null;
    _target = first is num ? first.toDouble() : null;
    final r = p.reward;
    _tiers = r.tiers;
    _rewardOn = r.enabled;
    final split = p.config['split'];
    _split = split is Map ? '${split['mode'] ?? 'percent'}' : null;
    final pen = p.config['penalties'];
    final cap = pen is Map ? pen['cap_pct'] : null;
    _capPct = cap is num ? cap.toDouble() : 30;
  }

  void _edit(VoidCallback f) => setState(() {
    f();
    _touched = true;
    _error = null;
  });

  Future<int?> _num(String title, num? initial, {String unit = 'đ'}) =>
      showOmniMoneyKeypad(
        context: context,
        title: title,
        unit: unit,
        initial: initial,
      );

  Future<void> _pickTier(int? index) async {
    final cur = index == null ? null : _tiers[index];
    final n = (index ?? _tiers.length) + 1;
    final at = await _num('Mức $n: đạt', cur?.at, unit: '');
    if (at == null || !mounted) return;
    final amount = await _num('Mức $n: thưởng', cur?.amount);
    if (amount == null || !mounted) return;
    final t = KpiTierCfg(
      at: at.toDouble(),
      amount: amount,
      ramp: cur?.ramp ?? false,
    );
    _edit(
      () => _tiers = index == null
          ? [..._tiers, t]
          : [
              for (var i = 0; i < _tiers.length; i++)
                i == index ? t : _tiers[i],
            ],
    );
  }

  String? _problem() {
    if (_target != null && _target! <= 0) return 'Chỉ tiêu phải lớn hơn 0.';
    for (var i = 1; i < _tiers.length; i++) {
      if (_tiers[i].at <= _tiers[i - 1].at) {
        return 'Các mức thưởng phải tăng dần.';
      }
    }
    if (_rewardOn && _tiers.isEmpty) return 'Thêm ít nhất một mức thưởng.';
    if (_capPct < 0 || _capPct > 100) return 'Trần trừ lỗi từ 0 đến 100%.';
    return null;
  }

  Future<void> _save() async {
    final base = _base!;
    final p = _problem();
    if (p != null) {
      setState(() => _error = p);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final r = base.reward;
    try {
      await ref
          .read(kpiSettingsActionsProvider)
          .saveWorkshopPlan(
            widget.planId,
            version: base.version,
            base: base,
            firstTarget: _target,
            reward: KpiRewardCfg(
              enabled: _rewardOn,
              mode: r.mode,
              metric: r.metric,
              tiers: _tiers,
              cap: r.cap,
            ),
            splitMode: _split,
            capPct: _capPct,
          );
      if (!mounted) return;
      setState(() => _saved = true);
      showOmniToast(context, 'Đã lưu KPI của ${base.subject?.name ?? ''}.');
      Navigator.of(context).pop();
    } on AppException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e is RequestRejectedException && e.code == '409'
            ? 'KPI vừa được người khác sửa hoặc kỳ đã chốt. Mở lại để xem bản mới.'
            : e is ValidationException && e.errors.isNotEmpty
            ? e.errors.values.first.first
            : e.message;
      });
    }
  }

  Future<void> _confirmLeave() async {
    final ok = await showOmniConfirm(
      context: context,
      title: 'Rời trang?',
      message: 'Các thay đổi chưa lưu sẽ mất.',
      confirmLabel: 'Rời trang',
      destructive: true,
    );
    if (ok && mounted) {
      setState(() => _saved = true);
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    const title = 'Sửa KPI đội thợ';
    if (!ref.watch(kpiAccessProvider).manage) {
      return const Scaffold(
        appBar: OmniAppBar(title: title),
        body: OmniEmptyState(
          icon: LucideIcons.lock,
          tone: OmniEmptyTone.neutral,
          title: 'Chưa có quyền sửa KPI',
          message: 'Cần quyền quản lý KPI.',
        ),
      );
    }
    final plan = ref.watch(kpiPlanConfigProvider(widget.planId));
    if (_base == null && plan.hasValue) _init(plan.value!);
    final base = _base;
    if (base == null) {
      return Scaffold(
        appBar: const OmniAppBar(title: title),
        body: plan.hasError
            ? OmniEmptyState(
                icon: LucideIcons.circleAlert,
                tone: OmniEmptyTone.neutral,
                title: 'Không tải được KPI',
                message: 'Máy chủ đang bận hoặc mất kết nối.',
                actionLabel: 'Thử lại',
                onAction: () =>
                    ref.invalidate(kpiPlanConfigProvider(widget.planId)),
              )
            : const OmniSkeletonList(count: 6, height: 56),
      );
    }
    final metrics = ref.watch(kpiMetricsProvider).valueOrNull ?? const {};
    final goals = base.config['goals'];
    final firstMetric = goals is List && goals.isNotEmpty && goals.first is Map
        ? '${(goals.first as Map)['metric']}'
        : null;
    final m = firstMetric == null
        ? null
        : KpiFormat.metric(firstMetric, metrics);
    final ro = _busy;
    return PopScope(
      canPop: _saved || !_touched || _busy,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmLeave();
      },
      child: Scaffold(
        appBar: OmniAppBar(title: base.subject?.name ?? title),
        body: OmniDockLayer(
          dock: OmniBottomDock(
            action: FilledButton(
              key: const ValueKey('wp-save'),
              onPressed: ro ? null : _save,
              child: Text(ro ? 'Đang lưu…' : 'Lưu', maxLines: 1),
            ),
          ),
          body: ListView(
            padding: EdgeInsets.fromLTRB(
              16,
              4,
              16,
              OmniDockLayer.listBottom(context),
            ),
            children: [
              if (_error case final e?) ...[
                OmniBanner(
                  key: const ValueKey('wp-error'),
                  tone: OmniBannerTone.danger,
                  title: 'Chưa lưu được',
                  message: e,
                ),
                const SizedBox(height: OmniSpacing.md),
              ],
              OmniGroupSection(
                key: const ValueKey('wp-target'),
                title: 'Chỉ tiêu tháng',
                dividerIndent: 14,
                children: [
                  OmniGroupRow(
                    key: const ValueKey('wp-target-row'),
                    title: m?.label ?? 'Chỉ tiêu',
                    value: _target == null
                        ? '—'
                        : KpiFormat.value(_target!, m?.unit ?? ''),
                    onTap: ro || _target == null
                        ? null
                        : () async {
                            final v = await _num(
                              m?.label ?? 'Chỉ tiêu',
                              _target,
                              unit: m?.unit == 'money' ? 'đ' : '',
                            );
                            if (v != null && mounted) {
                              _edit(() => _target = v.toDouble());
                            }
                          },
                  ),
                ],
              ),
              const SizedBox(height: OmniGroupSection.gap),
              OmniGroupSection(
                key: const ValueKey('wp-reward'),
                title: 'Thưởng',
                dividerIndent: 14,
                children: [
                  OmniGroupRow(
                    key: const ValueKey('wp-reward-on'),
                    title: 'Có thưởng',
                    chevron: false,
                    trailing: Switch.adaptive(
                      value: _rewardOn,
                      onChanged: ro ? null : (v) => _edit(() => _rewardOn = v),
                    ),
                  ),
                  if (_rewardOn) ...[
                    for (var i = 0; i < _tiers.length; i++)
                      OmniGroupRow(
                        key: ValueKey('wp-tier-$i'),
                        title:
                            'Mức ${i + 1}: đạt ${KpiFormat.number(_tiers[i].at)}',
                        value: KpiFormat.money(_tiers[i].amount),
                        onTap: ro ? null : () => _pickTier(i),
                        chevron: false,
                        trailing: IconButton(
                          tooltip: 'Bỏ mức ${i + 1}',
                          icon: const Icon(LucideIcons.x, size: 18),
                          onPressed: ro
                              ? null
                              : () => _edit(
                                  () => _tiers = [
                                    for (var j = 0; j < _tiers.length; j++)
                                      if (j != i) _tiers[j],
                                  ],
                                ),
                        ),
                      ),
                    OmniGroupRow.add(
                      key: const ValueKey('wp-tier-add'),
                      title: 'Thêm mức',
                      onTap: () => _pickTier(null),
                    ),
                  ],
                ],
              ),
              if (_split != null) ...[
                const SizedBox(height: OmniGroupSection.gap),
                const OmniGroupHeader(title: 'Chia trong nhóm'),
                OmniSegmented(
                  key: const ValueKey('wp-split'),
                  labels: [for (final l in splitModeLabels.values) l],
                  index: splitModeLabels.keys
                      .toList()
                      .indexOf(_split!)
                      .clamp(0, splitModeLabels.length - 1),
                  onChanged: (i) =>
                      _edit(() => _split = splitModeLabels.keys.elementAt(i)),
                ),
              ],
              const SizedBox(height: OmniGroupSection.gap),
              OmniGroupSection(
                key: const ValueKey('wp-penalty'),
                title: 'Lỗi trừ thưởng',
                dividerIndent: 14,
                children: [
                  OmniGroupRow(
                    key: const ValueKey('wp-cap'),
                    title: 'Trừ tối đa',
                    value: '${KpiFormat.number(_capPct)}% thưởng',
                    onTap: ro
                        ? null
                        : () async {
                            final v = await _num(
                              'Trừ tối đa (% thưởng)',
                              _capPct,
                              unit: '%',
                            );
                            if (v != null && mounted) {
                              _edit(() => _capPct = v.toDouble());
                            }
                          },
                  ),
                  OmniGroupRow(
                    key: const ValueKey('wp-more'),
                    title: 'Hệ số, danh mục lỗi, đếm cây',
                    value: 'Sửa trên web',
                    chevron: false,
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
