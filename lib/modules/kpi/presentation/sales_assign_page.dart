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
import '../domain/sales_commission.dart';
import '../domain/sales_kpi_detail.dart';
import 'sales_commission_pages.dart';

/// Giao chỉ tiêu bán hàng (artifact tách hoa hồng/KPI/phụ cấp, duyệt
/// 10/12/2026 — màn `bh-giao`; web `assign-drawer.tsx`). Một lượt lưu: chỉ
/// tiêu tháng (giữ ô đang có) rồi hoa hồng của nhóm hoặc một người — mỗi lần
/// sửa là một phiên bản chỉ tiêu (ai sửa, lúc nào).
///
/// Công thức hoa hồng + Bảng KPI chi tiết (artifact R93Szw9xfya6zGvMaMwnY8,
/// duyệt 13/12/2026): trang này chỉ có dòng tóm tắt, mỗi phần một màn con
/// (`sales_commission_pages.dart`); không còn "Mức riêng" trong nhóm — ai cần
/// công thức khác thì giao riêng (chế độ Người), như web.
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
  late CommissionDraft _draft;
  late DetailEditor _detail;
  DetailDraft _initialDetail = DetailDraft();
  final _try = CommissionTry();
  bool _autoNext = true;

  bool _touched = false;
  bool _busy = false;
  bool _saved = false;
  String? _error;

  bool get _isNew => widget.templateId == null && widget.planId == null;

  void _init(List<SalesEntry> entries, bool withProfit) {
    _ready = true;
    SalesFormula formula = const SalesFormula(null, null);
    var goals = const <Goal>[];
    var fresh = true;
    for (final e in entries) {
      if (e is SalesGroup && e.template.id == widget.templateId) {
        _target = SalesAssignGroup(e);
        _name = groupNameOf(e.template);
        _autoNext = e.template.autoNext;
        formula = e.formula;
        goals = goalsOfJson(e.template.goals);
        fresh = false;
      } else if (e is SalesPerson && e.row.planId == widget.planId) {
        _target = SalesAssignPerson(e);
        _group = false;
        _person = e.row.subject.id;
        formula = e.formula;
        goals = [
          for (final g in e.row.goals)
            (metric: g.metric, target: g.target, weight: g.weight),
        ];
        fresh = false;
      }
    }
    _draft = CommissionDraft.of(formula.commission, formula.scoreCap);
    if (fresh && !withProfit) {
      // Công ty chưa bật lợi nhuận: mặc định hoa hồng theo doanh thu.
      _draft.lines['sales.profit']!.on = false;
      _draft.lines['sales.revenue']!.on = true;
      _draft.leadBy = 'sales.revenue';
    }
    _initialDetail = detailOfGoals(goals);
    _detail = DetailEditor(_initialDetail.copy());
    if (!withProfit) {
      // Công ty đã tắt lợi nhuận: dòng cần lợi nhuận bị ẩn nên không để bật
      // (tổng trọng số báo sai để người giao chia lại).
      for (final m in needsProfit) {
        _detail.draft.rows[m]?.on = false;
      }
    }
    _draft.addListener(_markTouched);
    _detail.addListener(_markTouched);
    _try.addListener(_rebuild);
  }

  void _markTouched() {
    if (!mounted) return;
    setState(() {
      _touched = true;
      _error = null;
    });
  }

  void _rebuild() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    if (_ready) {
      _draft.dispose();
      _detail.dispose();
    }
    _try.dispose();
    super.dispose();
  }

  void _edit(VoidCallback f) => setState(() {
    f();
    _touched = true;
    _error = null;
  });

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

  Future<void> _pickScoreCap() async {
    final v = await showOmniMoneyKeypad(
      context: context,
      title: 'Mức đạt tối đa mỗi chỉ tiêu',
      unit: '%',
      initial: _draft.scoreCap,
      caption: 'Từ 100 đến 1000% · 0 = không giới hạn',
    );
    if (v != null && mounted) {
      _draft.edit(() => _draft.scoreCap = v > 0 ? v.toDouble() : null);
    }
  }

  void _open(Widget page) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

  /// Chỉ tiêu Doanh thu / Lợi nhuận đang thấy (số vừa nhập, không thì của bộ
  /// mục tiêu đang có) — cho Tính thử.
  Map<String, double> _targetsForTry(bool withProfit) {
    final known = switch (_target) {
      SalesAssignGroup(:final group) => goalsOfJson(group.template.goals),
      SalesAssignPerson(:final entry) => [
        for (final g in entry.row.goals)
          (metric: g.metric, target: g.target, weight: g.weight),
      ],
      _ => const <Goal>[],
    };
    double? typed(TargetPair v) {
      final n = v.n;
      final o = _split ? v.o : null;
      return n == null && o == null ? null : ((n ?? 0) + (o ?? 0)).toDouble();
    }

    final rev = typed(_rev) ?? familyTarget(known, 'sales.revenue');
    final profit = withProfit
        ? typed(_profit) ?? familyTarget(known, 'sales.profit')
        : null;
    return {'sales.revenue': ?rev, 'sales.profit': ?profit};
  }

  // ── Lưu ─────────────────────────────────────────────────────────────────

  SalesAssignInput _input(
    List<TeamMember> people,
    bool withProfit,
    List<String> subjects,
    CommissionResult f,
  ) => SalesAssignInput(
    period: widget.period,
    target: _target,
    group: _group,
    name: _name,
    subjects: subjects,
    userOf: {for (final p in people) p.membershipId: p.userId},
    split: _split,
    revenue: _rev,
    profit: _profit,
    autoNext: _autoNext,
    withProfit: withProfit,
    commission: f.commission,
    scoreCap: f.scoreCap,
    detail: _detail.draft,
    initialDetail: _initialDetail,
  );

  Future<void> _save(List<TeamMember> people, bool withProfit) async {
    final f = _draft.result();
    final subjects = _group ? _groupMembers(people) : [?_person];
    final hasTargets =
        _rev.n != null ||
        _rev.o != null ||
        _profit.n != null ||
        _profit.o != null;
    final problem =
        f.problem ??
        (subjects.isEmpty
            ? 'Chọn nhóm có người, hoặc chọn một người.'
            : _group && _name.trim().isEmpty
            ? 'Đặt tên nhóm.'
            : _group && _target is! SalesAssignGroup && !hasTargets
            ? needTargetText
            : null);
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    final input = _input(people, withProfit, subjects, f);
    // Kiểm bảng KPI trước mọi lượt ghi. Một người chưa biết chỉ tiêu đang có
    // thì tạm coi Doanh thu / Lợi nhuận đã có (lượt lưu kiểm lại).
    try {
      final known = switch (_target) {
        SalesAssignGroup(:final group) => goalsOfJson(group.template.goals),
        SalesAssignPerson(:final entry) => [
          for (final g in entry.row.goals)
            (metric: g.metric, target: g.target, weight: g.weight),
        ],
        _ => null,
      };
      final above = input.aboveOf(known);
      if (!_group && _target is! SalesAssignPerson) {
        above['sales.revenue'] ??= 1;
        if (withProfit) above['sales.profit'] ??= 1;
      }
      input.tableGoals(above);
    } on KpiInputError catch (e) {
      setState(() => _error = e.message);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final skipped = await ref
          .read(kpiSettingsActionsProvider)
          .saveSalesAssign(input);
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
          OmniGroupSection(
            key: const ValueKey('sa-score'),
            title: 'Điểm KPI',
            children: [_detailRow(withProfit, ro)],
          ),
          const SizedBox(height: OmniGroupSection.gap),
          OmniGroupSection(
            key: const ValueKey('sa-commission'),
            title: 'Hoa hồng',
            dividerIndent: 14,
            children: _commissionRows(withProfit, ro),
          ),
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

  Widget _detailRow(bool withProfit, bool ro) {
    final d = _detail.draft;
    final sum = weightSum(d);
    final bad = d.on && d.count > 1 && (sum - 100).abs() > 0.01;
    return OmniGroupRow(
      key: const ValueKey('sa-detail'),
      title: 'Bảng KPI chi tiết',
      subtitle: d.on ? '${d.count} chỉ tiêu' : 'Theo doanh thu và lợi nhuận',
      value: d.on ? 'Trọng số ${KpiFormat.number(sum)}%' : 'Tắt',
      error: bad ? 'Tổng trọng số phải bằng 100%.' : null,
      onTap: ro
          ? null
          : () => _open(
              SalesKpiDetailPage(editor: _detail, withProfit: withProfit),
            ),
    );
  }

  List<Widget> _commissionRows(bool withProfit, bool ro) {
    final d = _draft;
    String? lineSub(LineDraft l) {
      if (!l.on) return null;
      final tiers = validTiers(l);
      final mode = l.mode == 'flat'
          ? 'Một tỉ lệ theo mức đạt'
          : 'Lũy tiến từng phần';
      return tiers == null
          ? '$mode · các mức chưa hợp lệ'
          : '$mode · ${tiersSummary(tiers)}';
    }

    final bonus = [
      if (d.scoreOn) 'Đạt KPI ${d.marks.length} mốc',
      if (d.targetOn) 'đạt chỉ tiêu',
      if (d.leadOn) 'dẫn đầu ${KpiFormat.money(d.leadAmount ?? 0)}',
    ];
    final bonusOn = d.scoreOn || d.targetOn || d.leadOn;
    final r = d.result();
    final inputs = _try;
    final preview = r.problem == null
        ? previewCommission(
            r.commission,
            values: {
              'sales.revenue': inputs.revenue,
              if (withProfit) 'sales.profit': inputs.profit,
            },
            score: inputs.score,
            targets: _targetsForTry(withProfit),
          )
        : null;
    final tryBase = withProfit
        ? 'Lợi nhuận ${KpiFormat.money(inputs.profit.round())}'
        : 'Doanh thu ${KpiFormat.money(inputs.revenue.round())}';
    return [
      for (final m in const ['sales.profit', 'sales.revenue'])
        if (withProfit || m != 'sales.profit')
          OmniGroupRow(
            key: ValueKey('sa-line-$m'),
            title: commissionLineLabel(m),
            subtitle: lineSub(d.lines[m]!),
            value: d.lines[m]!.on ? 'Bật' : 'Tắt',
            onTap: ro ? null : () => _open(SalesLinePage(draft: d, metric: m)),
          ),
      OmniGroupRow(
        key: const ValueKey('sa-bonus'),
        title: 'Thưởng',
        subtitle: bonus.isEmpty ? null : bonus.join(' · '),
        value: bonusOn ? 'Bật' : 'Tắt',
        onTap: ro
            ? null
            : () => _open(SalesBonusPage(draft: d, withProfit: withProfit)),
      ),
      OmniGroupRow(
        key: const ValueKey('sa-cap'),
        title: 'Mức đạt tối đa mỗi chỉ tiêu',
        value: d.scoreCap == null
            ? 'Không giới hạn'
            : '${KpiFormat.number(d.scoreCap!)}%',
        onTap: ro ? null : _pickScoreCap,
      ),
      OmniGroupRow(
        key: const ValueKey('sa-try'),
        title: 'Tính thử',
        subtitle: preview == null
            ? r.problem
            : '$tryBase · KPI ${KpiFormat.number(inputs.score)} điểm',
        value: preview == null ? null : KpiFormat.money(preview.total),
        onTap: ro
            ? null
            : () => _open(
                SalesTryPage(
                  draft: d,
                  inputs: inputs,
                  withProfit: withProfit,
                  targets: _targetsForTry(withProfit),
                ),
              ),
      ),
    ];
  }
}
