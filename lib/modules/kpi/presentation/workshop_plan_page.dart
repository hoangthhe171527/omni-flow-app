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
import '../domain/kpi_rules.dart';
import 'workshop_rules_pages.dart';

/// Sửa luật KPI đội thợ trên app (Công việc › KPI đội thợ; artifact "App: sửa
/// đủ luật KPI đội thợ", duyệt 10/12/2026) — đủ như web `/kpi/rules`: chỉ
/// tiêu, thang thưởng (tăng đều / nhảy bậc), rồi ba màn con Chia trong nhóm ·
/// Lỗi trừ thưởng · Cây được tính. Mọi sửa đổi ở màn con nằm trong bản nháp
/// của màn này; MỘT nút Lưu gửi nguyên cấu hình (If-Match) — một phiên bản
/// mới. Riêng ngày công từng người lưu ngay (cần lý do, như web).
///
/// Mở theo chỉ tiêu tháng ([planId]) hoặc theo mẫu ([templateId], áp cho các
/// tháng sau — không có người / quỹ / ngày công).
class WorkshopPlanPage extends ConsumerStatefulWidget {
  const WorkshopPlanPage({super.key, this.planId, this.templateId})
    : assert((planId == null) != (templateId == null));

  final String? planId;
  final String? templateId;

  @override
  ConsumerState<WorkshopPlanPage> createState() => _WorkshopPlanPageState();
}

class _WorkshopPlanPageState extends ConsumerState<WorkshopPlanPage> {
  KpiRules? _base;
  KpiPlanConfig? _plan;
  KpiTemplate? _tpl;
  final _rules = ValueNotifier<KpiRules>(
    const KpiRules({}, subjectType: 'team'),
  );
  final _ctx = ValueNotifier<KpiPlanConfig?>(null);

  /// Báo lỗi ở đầu danh sách: cuộn lên để người dùng thấy.
  final _scroll = ScrollController();

  bool _touched = false;
  bool _busy = false;
  bool _saved = false;
  String? _error;

  @override
  void dispose() {
    _rules.dispose();
    _ctx.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _initPlan(KpiPlanConfig p) {
    _plan = p;
    _ctx.value = p;
    _base = KpiRules(p.config, subjectType: p.subject?.type ?? 'team');
    _rules.value = _base!;
  }

  void _initTemplate(KpiTemplate t) {
    _tpl = t;
    _base = KpiRules(kpiConfigOf(t.raw), subjectType: t.subjectType);
    _rules.value = _base!;
  }

  bool get _readOnly => _busy || (_plan?.closed ?? false);

  void _edit(KpiRules next) {
    _rules.value = next;
    setState(() {
      _touched = true;
      _error = null;
    });
  }

  Future<int?> _num(String title, num? initial, {String unit = 'đ'}) =>
      showOmniMoneyKeypad(
        context: context,
        title: title,
        unit: unit,
        initial: initial,
      );

  Future<void> _addTier() async {
    final tiers = _rules.value.reward.tiers;
    final n = tiers.length + 1;
    final at = await _num('Mức $n: đạt', null, unit: '');
    if (at == null || !mounted) return;
    final amount = await _num('Mức $n: thưởng', null);
    if (amount == null || !mounted) return;
    _setTiers([...tiers, KpiTierCfg(at: at.toDouble(), amount: amount)]);
  }

  Future<void> _editTier(int index) async {
    final tiers = _rules.value.reward.tiers;
    final res = await showWorkshopTierSheet(
      context: context,
      index: index,
      tier: tiers[index],
    );
    if (res == null || !mounted) return;
    _setTiers([
      for (var i = 0; i < tiers.length; i++)
        if (i != index) tiers[i] else ?res.tier,
    ]);
  }

  void _setTiers(List<KpiTierCfg> tiers) {
    final r = _rules.value.reward;
    _edit(
      _rules.value.withReward(
        KpiRewardCfg(
          enabled: r.enabled,
          mode: r.mode,
          metric: r.metric ?? _rules.value.firstMetric,
          tiers: tiers,
          cap: r.cap,
        ),
      ),
    );
  }

  void _setRewardOn(bool on) {
    final r = _rules.value.reward;
    _edit(
      _rules.value.withReward(
        KpiRewardCfg(
          enabled: on,
          mode: r.mode,
          metric: r.metric ?? _rules.value.firstMetric,
          tiers: r.tiers,
          cap: r.cap,
        ),
      ),
    );
  }

  /// Ngày công lưu ngay (không chờ Lưu): cập nhật quỹ / ngày công của màn.
  Future<void> _saveWorkdays(
    String membershipId,
    double days,
    String reason,
  ) async {
    final plan = _plan!;
    final res = await ref
        .read(kpiSettingsActionsProvider)
        .setWorkdays(plan.id, membershipId, days: days, reason: reason);
    if (!mounted) return;
    if (res.routedFrom == null) {
      _ctx.value = res.plan;
      showOmniToast(context, 'Đã lưu ngày công.');
    } else {
      showOmniToast(
        context,
        '${KpiFormat.monthLabel(res.routedFrom!)} đã chốt: ghi sang '
        '${KpiFormat.monthLabel(res.plan.period).toLowerCase()}.',
      );
    }
  }

  Future<void> _push(Widget page) => Navigator.of(
    context,
  ).push(omniPageRoute<void>(context: context, builder: (_) => page));

  Future<void> _save() async {
    final rules = _rules.value;
    final p = rules.problem;
    if (p != null) {
      setState(() => _error = p);
      _toTop();
      return;
    }
    final plan = _plan;
    if (plan != null &&
        rules.canCount &&
        !KpiCountingCfg.same(_base!.counting, rules.counting)) {
      final ok = await showOmniConfirm(
        context: context,
        title: 'Đếm lại cả tháng?',
        message:
            'Cột đếm mới áp cho cả '
            '${KpiFormat.monthLabel(plan.period).toLowerCase()}: số cây '
            'được đếm lại từ lịch sử duyệt.',
        confirmLabel: 'Lưu và đếm lại',
      );
      if (!ok || !mounted) return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final actions = ref.read(kpiSettingsActionsProvider);
    try {
      if (plan != null) {
        await actions.saveWorkshopRules(
          plan.id,
          version: plan.version,
          rules: rules,
        );
      } else {
        await actions.saveWorkshopTemplate(_tpl!, rules);
      }
      if (!mounted) return;
      setState(() => _saved = true);
      showOmniToast(
        context,
        plan != null
            ? 'Đã lưu KPI của ${plan.subject?.name ?? ''}.'
            : 'Đã lưu mẫu ${_tpl!.name}.',
      );
      Navigator.of(context).pop();
    } on AppException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e is RequestRejectedException && e.code == '409'
            ? (plan != null
                  ? 'KPI vừa được người khác sửa hoặc kỳ đã chốt. Mở lại để xem bản mới.'
                  : 'Mẫu vừa được người khác sửa. Mở lại để xem bản mới.')
            : e is ValidationException && e.errors.isNotEmpty
            ? e.errors.values.first.first
            : e.message;
      });
      _toTop();
    }
  }

  void _toTop() {
    if (_scroll.hasClients) _scroll.jumpTo(0);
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
    final AsyncValue<Object?> source;
    if (widget.planId case final id?) {
      final plan = ref.watch(kpiPlanConfigProvider(id));
      if (_base == null && plan.hasValue) _initPlan(plan.value!);
      source = plan;
    } else {
      final list = ref.watch(kpiTemplatesProvider);
      final t = list.valueOrNull
          ?.where((t) => t.id == widget.templateId)
          .firstOrNull;
      if (_base == null && t != null) _initTemplate(t);
      source = list.hasValue && t == null
          ? AsyncValue.error('missing', StackTrace.empty)
          : list;
    }
    if (_base == null) {
      return Scaffold(
        appBar: const OmniAppBar(title: title),
        body: source.hasError
            ? OmniEmptyState(
                icon: LucideIcons.circleAlert,
                tone: OmniEmptyTone.neutral,
                title: widget.planId != null
                    ? 'Không tải được KPI'
                    : 'Không tìm thấy mẫu',
                message: 'Máy chủ đang bận hoặc mất kết nối.',
                actionLabel: 'Thử lại',
                onAction: () => widget.planId != null
                    ? ref.invalidate(kpiPlanConfigProvider(widget.planId!))
                    : ref.invalidate(kpiTemplatesProvider),
              )
            : const OmniSkeletonList(count: 6, height: 56),
      );
    }
    final rules = _rules.value;
    final plan = _plan;
    final metrics = ref.watch(kpiMetricsProvider).valueOrNull ?? const {};
    final m = rules.firstMetric == null
        ? null
        : KpiFormat.metric(rules.firstMetric!, metrics);
    final ro = _readOnly;
    final reward = rules.reward;
    final split = rules.split;
    final pen = rules.penalties;
    final counting = rules.counting;
    final target = rules.target;
    final name = plan?.subject?.name ?? _tpl?.name ?? title;
    // Đơn vị đếm của cột đếm ("điểm" / "cây") cho chỉ tiêu và mốc.
    final unitWord = plan?.countUnit;
    final countSuffix = unitWord == null ? '' : ' $unitWord';
    return PopScope(
      canPop: _saved || !_touched || _busy,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmLeave();
      },
      child: Scaffold(
        appBar: OmniAppBar(title: name),
        body: OmniDockLayer(
          dock: OmniBottomDock(
            action: FilledButton(
              key: const ValueKey('wp-save'),
              onPressed: ro ? null : _save,
              child: Text(
                _busy
                    ? 'Đang lưu…'
                    : plan?.closed == true
                    ? 'Tháng đã chốt'
                    : 'Lưu',
                maxLines: 1,
              ),
            ),
          ),
          body: ListView(
            controller: _scroll,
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
              if (plan != null) ...[
                _MonthHead(plan: plan, target: target),
                const SizedBox(height: OmniSpacing.md),
              ],
              OmniGroupSection(
                key: const ValueKey('wp-target'),
                title: plan != null ? 'Chỉ tiêu tháng' : 'Chỉ tiêu mỗi tháng',
                dividerIndent: 14,
                children: [
                  OmniGroupRow(
                    key: const ValueKey('wp-target-row'),
                    title: m?.label ?? 'Chỉ tiêu',
                    value: target == null
                        ? '—'
                        : '${KpiFormat.value(target, m?.unit ?? '')}$countSuffix',
                    onTap: ro || target == null
                        ? null
                        : () async {
                            final v = await _num(
                              m?.label ?? 'Chỉ tiêu',
                              target,
                              unit: m?.unit == 'money' ? 'đ' : '',
                            );
                            if (v != null && mounted) {
                              _edit(_rules.value.withTarget(v.toDouble()));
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
                      value: reward.enabled,
                      onChanged: ro ? null : _setRewardOn,
                    ),
                  ),
                  if (reward.enabled) ...[
                    for (var i = 0; i < reward.tiers.length; i++)
                      OmniGroupRow(
                        key: ValueKey('wp-tier-$i'),
                        title:
                            'Mức ${i + 1}: đạt '
                            '${KpiFormat.number(reward.tiers[i].at)}$countSuffix',
                        subtitle: !reward.tiers[i].ramp
                            ? 'Nhảy bậc'
                            : i == 0
                            ? 'Tăng đều từ 0'
                            : 'Tăng đều',
                        value: KpiFormat.money(reward.tiers[i].amount),
                        onTap: ro ? null : () => _editTier(i),
                      ),
                    if (!ro)
                      OmniGroupRow.add(
                        key: const ValueKey('wp-tier-add'),
                        title: 'Thêm mức',
                        onTap: _addTier,
                      ),
                  ],
                ],
              ),
              const SizedBox(height: OmniGroupSection.gap),
              OmniGroupSection(
                key: const ValueKey('wp-more'),
                title: split != null
                    ? 'Chia thưởng, trừ chất lượng'
                    : 'Trừ chất lượng',
                dividerIndent: 14,
                children: [
                  if (split != null)
                    OmniGroupRow(
                      key: const ValueKey('wp-split-row'),
                      title: 'Chia thưởng',
                      subtitle: workshopSplitSummary(split),
                      onTap: () => _push(
                        WorkshopSplitPage(
                          rules: _rules,
                          ctx: _ctx,
                          readOnly: ro,
                          onChanged: _edit,
                          onWorkdays: plan == null || ro ? null : _saveWorkdays,
                        ),
                      ),
                    ),
                  OmniGroupRow(
                    key: const ValueKey('wp-penalty-row'),
                    title: 'Trừ chất lượng',
                    subtitle: [
                      pen.rules.isEmpty
                          ? 'Chưa có mục trừ'
                          : '${pen.rules.length} mục trừ',
                      'trừ tối đa ${KpiFormat.number(pen.capPct)}%',
                    ].join(' · '),
                    onTap: () => _push(
                      WorkshopPenaltyPage(
                        rules: _rules,
                        readOnly: ro,
                        onChanged: _edit,
                      ),
                    ),
                  ),
                  if (rules.canCount)
                    OmniGroupRow(
                      key: const ValueKey('wp-count-row'),
                      title: 'Cây được tính',
                      subtitle: counting == null
                          ? 'Theo KPI đội cũ'
                          : '${counting.sectionIds.length} cột · '
                                '${counting.projectIds.length} kế hoạch',
                      onTap: () => _push(
                        WorkshopCountingPage(
                          rules: _rules,
                          recount: plan != null,
                          readOnly: ro,
                          onChanged: _edit,
                        ),
                      ),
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

/// Đầu trang KPI của tổ: tháng + nhãn "Giống tháng 11" / "Đã sửa cho tháng
/// 12" (`carried_from`, API #327) + số đạt tháng này.
class _MonthHead extends StatelessWidget {
  const _MonthHead({required this.plan, required this.target});

  final KpiPlanConfig plan;
  final double? target;

  @override
  Widget build(BuildContext context) {
    final carried = plan.carriedFrom;
    final unit = plan.countUnit;
    final achieved = plan.achieved;
    return OmniGroupSection(
      key: const ValueKey('wp-month'),
      children: [
        OmniGroupRow(
          key: const ValueKey('wp-month-row'),
          title: KpiFormat.monthLabel(plan.period),
          subtitle: carried?.label(plan.period),
          value: achieved == null || target == null
              ? null
              : '${KpiFormat.number(achieved)} / '
                    '${KpiFormat.number(target!)}'
                    '${unit == null ? '' : ' $unit'}',
          chevron: false,
        ),
      ],
    );
  }
}

/// Dòng phụ "Chia thưởng": kiểu chia (× ngày công) · số người.
@visibleForTesting
String workshopSplitSummary(KpiSplitCfg s) {
  final mode = splitModeShort[s.mode] ?? s.mode;
  return [
    s.workday ? '$mode × ngày công' : mode,
    '${s.members.length} người',
  ].join(' · ');
}
