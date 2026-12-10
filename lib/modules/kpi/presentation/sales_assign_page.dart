import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/error/app_exception.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../team/team.dart';
import '../application/kpi_providers.dart';
import '../application/kpi_settings.dart';
import '../domain/kpi_config.dart';
import '../domain/kpi_format.dart';

/// Giao chỉ tiêu bán hàng (artifact tách hoa hồng/KPI/phụ cấp, duyệt
/// 10/12/2026 — màn `bh-giao`; web `assign-drawer.tsx`). Một lượt lưu: chỉ
/// tiêu tháng (giữ ô đang có) rồi hoa hồng của nhóm hoặc một người — mỗi lần
/// sửa thưởng là một phiên bản chỉ tiêu (ai sửa, lúc nào).
class SalesAssignPage extends ConsumerStatefulWidget {
  const SalesAssignPage({
    super.key,
    required this.period,
    this.templateId,
    this.planId,
  });

  final String period;

  /// Sửa nhóm (mẫu `Hoa hồng · <tên>`).
  final String? templateId;

  /// Sửa một người (chỉ tiêu nguồn `crm`).
  final String? planId;

  @override
  ConsumerState<SalesAssignPage> createState() => _SalesAssignPageState();
}

enum _Kind { none, rate, tiers }

class _SalesAssignPageState extends ConsumerState<SalesAssignPage> {
  bool _ready = false;
  SalesAssignTarget _target = const SalesAssignNew();
  bool _group = true;
  KpiUnit? _unit;
  String _name = '';
  String? _person;
  bool _split = false;
  TargetPair _rev = (n: null, o: null);
  TargetPair _profit = (n: null, o: null);
  _Kind _kind = _Kind.rate;
  String _metric = 'sales.profit';
  double _rate = 3;
  int? _cap;
  List<KpiTierCfg> _tiers = const [];
  Map<String, double> _overrides = const {};
  bool _autoNext = true;

  bool _touched = false;
  bool _busy = false;
  bool _saved = false;
  String? _error;

  bool get _isNew => widget.templateId == null && widget.planId == null;

  void _init(List<SalesEntry> entries, bool withProfit) {
    _ready = true;
    _metric = withProfit ? 'sales.profit' : 'sales.revenue';
    CommissionRule rule = CommissionRate(metric: _metric, ratePct: 3);
    for (final e in entries) {
      if (e is SalesGroup && e.template.id == widget.templateId) {
        _target = SalesAssignGroup(e);
        _name = groupNameOf(e.template);
        _autoNext = e.template.autoNext;
        rule =
            e.members.where((m) => !m.own).firstOrNull?.rule ??
            const CommissionNone();
        _overrides = {
          for (final m in e.members)
            if (m.own && m.rule is CommissionRate)
              m.row.subject.id: (m.rule as CommissionRate).ratePct,
        };
      } else if (e is SalesPerson && e.row.planId == widget.planId) {
        _target = SalesAssignPerson(e);
        _group = false;
        _person = e.row.subject.id;
        rule = e.rule;
      }
    }
    switch (rule) {
      case CommissionNone():
        _kind = _Kind.none;
      case CommissionRate(:final metric, :final ratePct, :final cap):
        _kind = _Kind.rate;
        _metric = metric;
        _rate = ratePct;
        _cap = cap;
      case CommissionTiers(:final metric, :final tiers):
        _kind = _Kind.tiers;
        _metric = metric;
        _tiers = tiers;
    }
  }

  void _edit(VoidCallback f) => setState(() {
    f();
    _touched = true;
    _error = null;
  });

  CommissionRule? _rule() => switch (_kind) {
    _Kind.none => const CommissionNone(),
    _Kind.rate =>
      _rate > 0 && _rate <= 100 && (_cap == null || _cap! > 0)
          ? CommissionRate(metric: _metric, ratePct: _rate, cap: _cap)
          : null,
    _Kind.tiers =>
      _tiers.isNotEmpty &&
              _tiers.first.at > 0 &&
              [
                for (var i = 1; i < _tiers.length; i++)
                  _tiers[i].at > _tiers[i - 1].at,
              ].every((ok) => ok)
          ? CommissionTiers(metric: _metric, tiers: _tiers)
          : null,
  };

  /// Thành viên của nhóm đang chọn (bộ phận mới chọn, hoặc nhóm đang sửa).
  List<String> _groupMembers(List<TeamMember> people) {
    final t = _target;
    if (_unit == null) {
      return t is SalesAssignGroup
          ? [for (final m in t.group.members) m.row.subject.id]
          : const [];
    }
    final byUser = {for (final p in people) p.userId: p.membershipId};
    return [for (final u in _unit!.memberIds) ?byUser[u]];
  }

  // ── Chọn giá trị ─────────────────────────────────────────────────────────

  Future<String?> _pick(
    String title,
    Map<String, String> options, {
    String? current,
    Map<String, String> subtitles = const {},
  }) => showOmniSheet<String>(
    context: context,
    builder: (sheet) => OmniSheetBody(
      header: OmniSheetHeader(title: title),
      children: [
        OmniGroupSection(
          children: [
            for (final e in options.entries)
              OmniGroupRow(
                key: ValueKey('sa-opt-${e.key}'),
                title: e.value,
                subtitle: subtitles[e.key],
                selected: e.key == current,
                chevron: false,
                onTap: () => Navigator.of(sheet).pop(e.key),
              ),
          ],
        ),
      ],
    ),
  );

  Future<int?> _money(String title, num? initial) =>
      showOmniMoneyKeypad(context: context, title: title, initial: initial);

  Future<void> _pickUnit(List<KpiUnit> units, List<TeamMember> people) async {
    final byUser = {for (final p in people) p.userId};
    final id = await _pick(
      'Chọn nhóm',
      {for (final u in units) u.id: u.name},
      current: _unit?.id,
      subtitles: {
        for (final u in units)
          u.id: '${u.memberIds.where(byUser.contains).length} người',
      },
    );
    if (id == null || !mounted) return;
    final u = units.firstWhere((x) => x.id == id);
    _edit(() {
      _unit = u;
      if (_name.isEmpty || _isNew) _name = u.name;
    });
  }

  Future<void> _pickName() async {
    final v = await showOmniPrompt(
      context: context,
      title: 'Tên nhóm',
      confirmLabel: 'Xong',
      initialValue: _name,
      maxLength: 60,
      fieldKey: const ValueKey('sa-name-input'),
    );
    if (v != null && v.trim().isNotEmpty && mounted) {
      _edit(() => _name = v.trim());
    }
  }

  Future<void> _pickPerson(List<TeamMember> people) async {
    final id = await _pick('Chọn người', {
      for (final p in people) p.membershipId: p.name,
    }, current: _person);
    if (id != null && mounted) _edit(() => _person = id);
  }

  Future<void> _pickTarget(String label, bool profit, bool old) async {
    final cur = profit ? _profit : _rev;
    final v = await _money(label, old ? cur.o : cur.n);
    if (v == null || !mounted) return;
    _edit(() {
      final next = old ? (n: cur.n, o: v) : (n: v, o: cur.o);
      if (profit) {
        _profit = next;
      } else {
        _rev = next;
      }
    });
  }

  Future<void> _pickRate() async {
    final v = await showOmniMoneyKeypad(
      context: context,
      title: 'Tỉ lệ (%)',
      unit: '%',
      decimals: 2,
      initial: _rate * 100,
    );
    if (v != null && mounted) _edit(() => _rate = v / 100);
  }

  Future<void> _pickCap() async {
    final v = await _money('Tối đa mỗi người · 0 = không giới hạn', _cap);
    if (v != null && mounted) _edit(() => _cap = v > 0 ? v : null);
  }

  Future<void> _pickTier(int? index) async {
    final cur = index == null ? null : _tiers[index];
    final n = (index ?? _tiers.length) + 1;
    final at = await _money('Mức $n: đạt', cur?.at);
    if (at == null || !mounted) return;
    final amount = await _money('Mức $n: thưởng', cur?.amount);
    if (amount == null || !mounted) return;
    final t = KpiTierCfg(at: at.toDouble(), amount: amount);
    _edit(
      () => _tiers = index == null
          ? [..._tiers, t]
          : [
              for (var i = 0; i < _tiers.length; i++)
                i == index ? t : _tiers[i],
            ],
    );
  }

  Future<void> _addOverride(
    List<String> members,
    Map<String, String> names,
  ) async {
    final id = await _pick('Thêm người', {
      for (final m in members)
        if (!_overrides.containsKey(m)) m: names[m] ?? m,
    });
    if (id == null || !mounted) return;
    final v = await showOmniMoneyKeypad(
      context: context,
      title: 'Tỉ lệ riêng của ${names[id] ?? ''}',
      unit: '%',
      decimals: 2,
      initial: _rate * 100,
    );
    if (v != null && v > 0 && mounted) {
      _edit(() => _overrides = {..._overrides, id: v / 100});
    }
  }

  // ── Lưu ─────────────────────────────────────────────────────────────────

  Future<void> _save(List<TeamMember> people, bool withProfit) async {
    final rule = _rule();
    final subjects = _group ? _groupMembers(people) : [?_person];
    final hasTargets =
        _rev.n != null ||
        _rev.o != null ||
        _profit.n != null ||
        _profit.o != null;
    final problem = rule == null
        ? 'Kiểm lại tỉ lệ (0–100%), mức tối đa hoặc các mức thưởng (tăng dần).'
        : subjects.isEmpty
        ? 'Chọn nhóm có người, hoặc chọn một người.'
        : _group && _name.trim().isEmpty
        ? 'Đặt tên nhóm.'
        : _group && _target is! SalesAssignGroup && !hasTargets
        ? 'Nhập chỉ tiêu doanh thu hoặc lợi nhuận trước khi giao hoa hồng.'
        : null;
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final skipped = await ref
          .read(kpiSettingsActionsProvider)
          .saveSalesAssign(
            SalesAssignInput(
              period: widget.period,
              target: _target,
              group: _group,
              name: _name,
              subjects: subjects,
              userOf: {for (final p in people) p.membershipId: p.userId},
              rule: rule!,
              split: _split,
              revenue: _rev,
              profit: _profit,
              overrides: _group && rule is CommissionRate
                  ? {
                      for (final o in _overrides.entries)
                        if (subjects.contains(o.key)) o.key: o.value,
                    }
                  : const {},
              autoNext: _autoNext,
              withProfit: withProfit,
            ),
          );
      if (!mounted) return;
      setState(() => _saved = true);
      showOmniToast(
        context,
        skipped > 0
            ? '$skipped người chưa áp được (kỳ đã chốt hoặc không có quyền)'
            : 'Đã lưu chỉ tiêu và hoa hồng',
      );
      Navigator.of(context).pop();
    } on KpiInputError catch (e) {
      _fail(e.message);
    } on AppException catch (e) {
      _fail(
        e is ValidationException && e.errors.isNotEmpty
            ? e.errors.values.first.first
            : e.message,
      );
    }
  }

  void _fail(String message) {
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = message;
    });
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

  // ── Giao diện ───────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final title = _isNew ? 'Giao chỉ tiêu bán hàng' : 'Sửa chỉ tiêu & hoa hồng';
    if (!ref.watch(kpiAccessProvider).manage) {
      return Scaffold(
        appBar: OmniAppBar(title: title),
        body: const OmniEmptyState(
          icon: LucideIcons.lock,
          tone: OmniEmptyTone.neutral,
          title: 'Chưa có quyền giao chỉ tiêu',
          message: 'Cần quyền quản lý KPI.',
        ),
      );
    }
    final withProfit = ref.watch(kpiProfitProvider);
    final entries = ref.watch(salesEntriesProvider(widget.period));
    final people = ref.watch(teamMembersProvider);
    if (!_ready && entries.hasValue) {
      _init(entries.value!, withProfit);
      if (!withProfit) _metric = 'sales.revenue';
    }
    if (!_ready || !people.hasValue) {
      final failed = entries.hasError || people.hasError;
      return Scaffold(
        appBar: OmniAppBar(title: title),
        body: failed
            ? OmniEmptyState(
                icon: LucideIcons.circleAlert,
                tone: OmniEmptyTone.neutral,
                title: 'Không tải được chỉ tiêu',
                message: 'Máy chủ đang bận hoặc mất kết nối.',
                actionLabel: 'Thử lại',
                onAction: () => ref
                  ..invalidate(salesEntriesProvider(widget.period))
                  ..invalidate(teamMembersProvider),
              )
            : const OmniSkeletonList(count: 6, height: 56),
      );
    }
    final missing = !_isNew && _target is SalesAssignNew;
    if (missing) {
      return Scaffold(
        appBar: OmniAppBar(title: title),
        body: OmniEmptyState(
          icon: LucideIcons.searchX,
          tone: OmniEmptyTone.neutral,
          title: 'Không tìm thấy chỉ tiêu này',
          message: 'Có thể đã bị xoá hoặc đổi tháng.',
          actionLabel: 'Quay lại',
          onAction: () => Navigator.of(context).maybePop(),
        ),
      );
    }
    return PopScope(
      canPop: _saved || !_touched || _busy,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmLeave();
      },
      child: Scaffold(
        appBar: OmniAppBar(title: title),
        body: _form(context, people.value!, withProfit),
      ),
    );
  }

  Widget _form(BuildContext context, List<TeamMember> people, bool withProfit) {
    final units = ref.watch(kpiUnitsProvider).valueOrNull ?? const [];
    final names = {for (final p in people) p.membershipId: p.name};
    final members = _groupMembers(people);
    final ro = _busy;
    final rule = _rule();
    const sample = 182000000;
    final example = rule == null || rule is CommissionNone
        ? null
        : commissionFor(rule, sample.toDouble());

    String keep(int? v) => v == null ? 'Giữ số đang có' : KpiFormat.money(v);

    List<OmniGroupRow> pair(String label, bool profit) {
      final v = profit ? _profit : _rev;
      return [
        OmniGroupRow(
          key: ValueKey('sa-$label-n'),
          title: _split ? '$label · khách mới' : label,
          value: keep(v.n),
          onTap: ro ? null : () => _pickTarget(label, profit, false),
        ),
        if (_split)
          OmniGroupRow(
            key: ValueKey('sa-$label-o'),
            title: '$label · khách cũ',
            value: keep(v.o),
            onTap: ro ? null : () => _pickTarget(label, profit, true),
          ),
      ];
    }

    Widget remove(String label, VoidCallback onTap) => IconButton(
      tooltip: label,
      icon: const Icon(LucideIcons.x, size: 18),
      onPressed: ro ? null : onTap,
    );

    return OmniDockLayer(
      dock: OmniBottomDock(
        action: FilledButton(
          key: const ValueKey('sa-save'),
          onPressed: ro ? null : () => _save(people, withProfit),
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
              key: const ValueKey('sa-error'),
              tone: OmniBannerTone.danger,
              title: 'Chưa lưu được',
              message: e,
            ),
            const SizedBox(height: OmniSpacing.md),
          ],
          OmniGroupHeader(
            title: 'Giao cho · ${KpiFormat.monthLabel(widget.period)}',
          ),
          if (_isNew) ...[
            OmniSegmented(
              key: const ValueKey('sa-mode'),
              labels: const ['Nhóm', 'Người'],
              index: _group ? 0 : 1,
              onChanged: (i) => _edit(() => _group = i == 0),
            ),
            const SizedBox(height: OmniSpacing.sm),
          ],
          OmniGroupSection(
            key: const ValueKey('sa-who'),
            dividerIndent: 14,
            children: _group
                ? [
                    OmniGroupRow(
                      key: const ValueKey('sa-unit'),
                      title: 'Nhóm',
                      value:
                          _unit?.name ??
                          (_isNew ? 'Chọn nhóm' : 'Giữ người đang có'),
                      subtitle: '${members.length} người trong nhóm',
                      onTap: ro ? null : () => _pickUnit(units, people),
                    ),
                    OmniGroupRow(
                      key: const ValueKey('sa-name'),
                      title: 'Tên nhóm',
                      value: _name.isEmpty ? 'Đặt tên' : _name,
                      onTap: ro ? null : _pickName,
                    ),
                  ]
                : [
                    OmniGroupRow(
                      key: const ValueKey('sa-person'),
                      title: 'Người',
                      value: names[_person] ?? 'Chọn người',
                      onTap: ro || _target is SalesAssignPerson
                          ? null
                          : () => _pickPerson(people),
                      chevron: _target is! SalesAssignPerson,
                    ),
                  ],
          ),
          const SizedBox(height: OmniGroupSection.gap),
          OmniGroupSection(
            key: const ValueKey('sa-targets'),
            title: _group ? 'Chỉ tiêu tháng mỗi người' : 'Chỉ tiêu tháng',
            dividerIndent: 14,
            children: [
              ...pair('Doanh thu', false),
              if (withProfit) ...pair('Lợi nhuận', true),
              OmniGroupRow(
                key: const ValueKey('sa-split'),
                title: 'Tách khách mới / khách cũ',
                chevron: false,
                trailing: Switch.adaptive(
                  value: _split,
                  onChanged: ro ? null : (v) => _edit(() => _split = v),
                ),
              ),
            ],
          ),
          const SizedBox(height: OmniGroupSection.gap),
          const OmniGroupHeader(title: 'Hoa hồng'),
          OmniSegmented(
            key: const ValueKey('sa-kind'),
            labels: const ['Không', '% trên số làm ra', 'Theo mức đạt'],
            index: _kind.index,
            onChanged: (i) => _edit(() => _kind = _Kind.values[i]),
          ),
          if (_kind != _Kind.none) ...[
            const SizedBox(height: OmniSpacing.sm),
            OmniGroupSection(
              key: const ValueKey('sa-rule'),
              dividerIndent: 14,
              children: [
                OmniGroupRow(
                  key: const ValueKey('sa-metric'),
                  title: 'Tính trên',
                  value: salesMetrics[_metric] ?? _metric,
                  onTap: ro
                      ? null
                      : () async {
                          final v = await _pick('Tính trên', {
                            for (final m in salesMetrics.entries)
                              if (withProfit || m.key != 'sales.profit')
                                m.key: m.value,
                          }, current: _metric);
                          if (v != null && mounted) _edit(() => _metric = v);
                        },
                ),
                if (_kind == _Kind.rate) ...[
                  OmniGroupRow(
                    key: const ValueKey('sa-rate'),
                    title: 'Tỉ lệ',
                    value: '${KpiFormat.number(_rate)}%',
                    onTap: ro ? null : _pickRate,
                  ),
                  OmniGroupRow(
                    key: const ValueKey('sa-cap'),
                    title: 'Tối đa mỗi người',
                    value: _cap == null
                        ? 'Không giới hạn'
                        : KpiFormat.money(_cap!),
                    onTap: ro ? null : _pickCap,
                  ),
                ] else ...[
                  for (var i = 0; i < _tiers.length; i++)
                    OmniGroupRow(
                      key: ValueKey('sa-tier-$i'),
                      title:
                          'Mức ${i + 1}: đạt ${KpiFormat.number(_tiers[i].at)}',
                      value: KpiFormat.money(_tiers[i].amount),
                      onTap: ro ? null : () => _pickTier(i),
                      chevron: false,
                      trailing: remove(
                        'Bỏ mức ${i + 1}',
                        () => _edit(
                          () => _tiers = [
                            for (var j = 0; j < _tiers.length; j++)
                              if (j != i) _tiers[j],
                          ],
                        ),
                      ),
                    ),
                  OmniGroupRow.add(
                    key: const ValueKey('sa-tier-add'),
                    title: 'Thêm mức',
                    onTap: () => _pickTier(null),
                  ),
                ],
                if (example != null)
                  OmniGroupRow(
                    key: const ValueKey('sa-example'),
                    title: 'Làm ra ${KpiFormat.money(sample)}',
                    value: KpiFormat.money(example),
                    semanticsLabel:
                        'Làm ra ${KpiFormat.money(sample)}, hoa hồng '
                        '${KpiFormat.money(example)}',
                    chevron: false,
                  ),
              ],
            ),
          ],
          if (_group && _kind == _Kind.rate) ...[
            const SizedBox(height: OmniGroupSection.gap),
            OmniGroupSection(
              key: const ValueKey('sa-own'),
              title: 'Mức riêng',
              dividerIndent: 14,
              children: [
                for (final o in _overrides.entries)
                  if (members.contains(o.key))
                    OmniGroupRow(
                      key: ValueKey('sa-own-${o.key}'),
                      title: names[o.key] ?? 'Không rõ',
                      value: '${KpiFormat.number(o.value)}%',
                      chevron: false,
                      trailing: remove(
                        'Bỏ mức riêng của ${names[o.key] ?? ''}',
                        () => _edit(
                          () => _overrides = {..._overrides}..remove(o.key),
                        ),
                      ),
                    ),
                OmniGroupRow.add(
                  key: const ValueKey('sa-own-add'),
                  title: 'Thêm người',
                  onTap: () => _addOverride(members, names),
                ),
              ],
            ),
          ],
          if (_group) ...[
            const SizedBox(height: OmniGroupSection.gap),
            OmniGroupSection(
              children: [
                OmniGroupRow(
                  key: const ValueKey('sa-auto'),
                  title: 'Tự giao lại tháng sau',
                  chevron: false,
                  trailing: Switch.adaptive(
                    value: _autoNext,
                    onChanged: ro ? null : (v) => _edit(() => _autoNext = v),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
