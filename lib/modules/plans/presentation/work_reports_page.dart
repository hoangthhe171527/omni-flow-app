import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/error/app_exception.dart';
import '../../../core/files/file_io.dart';
import '../../../core/sheet/sheet_file.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../tasks/tasks.dart';
import '../../team/team.dart';
import '../application/plans_providers.dart';
import '../application/work_reports_providers.dart';
import '../domain/plan.dart';
import '../domain/work_reports.dart';

/// Màn "Tiến độ" (artifact viec-bao-cao + viec-kpi-diem + viec-kpi-chi-tieu,
/// duyệt 07/12/2026; web `/work-reports` `WorkReportsPage`).
///
/// - Tổng hợp việc: nhóm theo Người phụ trách · Dự án · Khách hàng · Trạng
///   thái · Ưu tiên; lọc dự án, trạng thái; mỗi dòng % hoàn thành, số việc,
///   số xong, điểm TB, quá hạn (đỏ khi > 0). Xuất Excel như web "Xuất CSV".
/// - KPI điểm (chỉ khi API có `tasks.points` và công ty chưa bật KPI đội):
///   tháng ‹ ›, điểm đội / tổng chỉ tiêu người có chỉ tiêu, từng người điểm /
///   chỉ tiêu; giao chỉ tiêu (`tasks.projects.manage.all`, scope all).
///
/// Không còn tab Dòng việc (kiem-dinh A29, B6: Dòng thời gian chỉ ở ⋯ Dự án).
class WorkReportsPage extends ConsumerStatefulWidget {
  const WorkReportsPage({super.key});

  @override
  ConsumerState<WorkReportsPage> createState() => _WorkReportsPageState();
}

class _WorkReportsPageState extends ConsumerState<WorkReportsPage> {
  int _tab = 0;
  ReportGroupBy _by = ReportGroupBy.assignee;
  String _project = reportAllProjects;
  String _status = 'all';
  String? _month;

  String? get _serverProject =>
      _project == reportAllProjects || _project == reportNoProject
      ? null
      : _project;

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(workReportPermsProvider);
    if (!perms.tasksRead) {
      return const Scaffold(
        appBar: OmniAppBar(title: 'Tiến độ'),
        body: OmniEmptyState(
          key: ValueKey('rep-denied'),
          icon: LucideIcons.lock,
          tone: OmniEmptyTone.neutral,
          title: 'Chưa có quyền xem việc',
          message: 'Nhờ quản lý cấp ở Vai trò.',
        ),
      );
    }
    final points = perms.pointsOn && _tab == 1;
    final String month = _month ?? ref.watch(workMonthProvider);
    return Scaffold(
      appBar: OmniAppBar(title: 'Tiến độ'),
      body: RefreshIndicator.adaptive(
        onRefresh: () => points
            ? ref.refresh(pointsReportProvider(month).future)
            : ref.refresh(workReportTasksProvider(_serverProject).future),
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            if (perms.pointsOn)
              _pad(
                OmniSegmented(
                  key: const ValueKey('rep-tabs'),
                  labels: const ['Tổng hợp việc', 'KPI điểm'],
                  index: _tab,
                  onChanged: (i) => setState(() => _tab = i),
                ),
              ),
            ...points ? _points(context, perms, month) : _summary(context),
            SliverPadding(
              padding: EdgeInsets.only(
                bottom: OmniFabLayer.listBottom(context, hasFab: false),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _pad(Widget child, {double top = OmniSpacing.md}) => SliverPadding(
    padding: EdgeInsets.fromLTRB(OmniSpacing.lg, top, OmniSpacing.lg, 0),
    sliver: SliverToBoxAdapter(child: child),
  );

  // ------------------------------------------------------- Tổng hợp việc

  String _projectLabel(List<Plan> plans) => switch (_project) {
    reportAllProjects => 'Tất cả dự án',
    reportNoProject => 'Ngoài dự án',
    final id => plans.where((p) => p.id == id).firstOrNull?.name ?? 'Dự án',
  };

  List<Plan> _plans() => [
    for (final t in ref.watch(teamsWithPlansProvider).valueOrNull ?? const [])
      ...t.plans,
  ];

  Future<void> _pickProject() async {
    final plans = _plans();
    final picked = await showOmniSheet<String>(
      context: context,
      builder: (sheet) => OmniSheetBody(
        header: const OmniSheetHeader(title: 'Dự án'),
        children: [
          OmniGroupSection(
            dividerIndent: 16,
            children: [
              for (final (id, name) in [
                (reportAllProjects, 'Tất cả dự án'),
                (reportNoProject, 'Ngoài dự án'),
                for (final p in plans) (p.id, p.name),
              ])
                OmniGroupRow(
                  key: ValueKey('rep-project-$id'),
                  title: name,
                  selected: id == _project,
                  chevron: false,
                  onTap: () => Navigator.of(sheet).pop(id),
                ),
            ],
          ),
        ],
      ),
    );
    if (picked != null && mounted) setState(() => _project = picked);
  }

  Future<void> _pickGroup(Rect anchor) async {
    final picked = await showOmniAnchoredMenu<ReportGroupBy>(
      context: context,
      anchor: anchor,
      menuKey: const ValueKey('rep-group-menu'),
      semanticsLabel: 'Nhóm theo',
      builder: (menu) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (i, g) in ReportGroupBy.values.indexed)
            OmniAnchoredMenuItem(
              key: ValueKey('rep-by-${g.name}'),
              icon: g == _by ? LucideIcons.check : LucideIcons.layers,
              label: 'Theo ${g.label.toLowerCase()}',
              divider: i > 0,
              onTap: () => Navigator.of(menu).pop(g),
            ),
        ],
      ),
    );
    if (picked != null && mounted) setState(() => _by = picked);
  }

  Future<void> _pickStatus() async {
    final picked = await showOmniSheet<String>(
      context: context,
      builder: (sheet) => OmniSheetBody(
        header: const OmniSheetHeader(title: 'Trạng thái'),
        children: [
          OmniGroupSection(
            dividerIndent: 16,
            children: [
              for (final s in ['all', ...reportStatusFilters])
                OmniGroupRow(
                  key: ValueKey('rep-status-$s'),
                  title: s == 'all'
                      ? 'Mọi trạng thái'
                      : taskStatusLabels[s] ?? s,
                  selected: s == _status,
                  chevron: false,
                  onTap: () => Navigator.of(sheet).pop(s),
                ),
            ],
          ),
        ],
      ),
    );
    if (picked != null && mounted) setState(() => _status = picked);
  }

  List<ReportRow> _rows() {
    final data = ref.read(workReportTasksProvider(_serverProject)).valueOrNull;
    if (data == null) return const [];
    final names = ref.read(teamMemberByIdProvider);
    return summarizeTasks(
      filterReportTasks(data.tasks, project: _project, status: _status),
      _by,
      personName: (id) => names[id]?.name,
    );
  }

  Future<void> _export() async {
    final rows = _rows();
    final total = reportTotals(rows);
    final table = <List<Object?>>[
      [
        _by.label,
        'Tổng việc',
        'Hoàn thành',
        'Quá hạn',
        '% hoàn thành',
        'Điểm TB',
      ],
      for (final r in rows)
        [
          r.label,
          r.total,
          r.done,
          r.overdue,
          r.pct,
          r.avgScore == null ? '' : formatScore(r.avgScore),
        ],
      [
        'Tổng cộng',
        total.total,
        total.done,
        total.overdue,
        total.pct,
        total.avgScore == null ? '' : formatScore(total.avgScore),
      ],
    ];
    final file = 'bao-cao-cong-viec-${_by.name}.xlsx';
    try {
      final done = await ref.read(bytesFileSaverProvider)(
        fileName: file,
        bytes: buildXlsxTable('Tiến độ', table),
      );
      if (done && mounted) showOmniToast(context, 'Đã lưu $file');
    } on FileAccessError catch (e) {
      if (mounted) showOmniToast(context, e.message);
    }
  }

  List<Widget> _summary(BuildContext context) {
    final async = ref.watch(workReportTasksProvider(_serverProject));
    final data = async.valueOrNull;
    final names = ref.watch(teamMemberByIdProvider);
    final plans = _plans();
    final rows = data == null
        ? const <ReportRow>[]
        : summarizeTasks(
            filterReportTasks(data.tasks, project: _project, status: _status),
            _by,
            personName: (id) => names[id]?.name,
          );
    final totals = reportTotals(rows);
    final scheme = Theme.of(context).colorScheme;
    return [
      // Header sạch + lọc tối đa 2 hàng (duyệt 09/12/2026): một hàng Dự án ⌄ ·
      // Trạng thái ⌄ + Xuất cuối hàng; "nhóm theo" ở đầu nhóm.
      _pad(
        OmniRowActions.trail(
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                OmniPill(
                  key: const ValueKey('rep-project'),
                  label: _projectLabel(plans),
                  selected: _project != reportAllProjects,
                  onTap: _pickProject,
                ),
                const SizedBox(width: OmniSpacing.sm),
                OmniPill(
                  key: const ValueKey('rep-status'),
                  label: _status == 'all'
                      ? 'Mọi trạng thái'
                      : taskStatusLabels[_status] ?? _status,
                  selected: _status != 'all',
                  onTap: _pickStatus,
                ),
              ],
            ),
          ),
          [
            OmniRowIcon(
              key: const ValueKey('rep-export'),
              tooltip: 'Xuất Excel/CSV',
              onPressed: _export,
              icon: const Icon(LucideIcons.share),
            ),
          ],
        ),
        top: OmniSpacing.sm,
      ),
      if (data != null && data.truncated)
        _pad(
          OmniBanner(
            key: const ValueKey('rep-truncated'),
            message:
                'Đang tính trên ${data.tasks.length}/${data.total} việc mới '
                'nhất. Chọn một dự án để xem đủ.',
          ),
        ),
      ...switch (async) {
        AsyncError(:final error) when data == null => [
          SliverFillRemaining(
            hasScrollBody: false,
            child: OmniErrorView(
              error: error,
              onRetry: () =>
                  ref.invalidate(workReportTasksProvider(_serverProject)),
            ),
          ),
        ],
        _ when data == null => [
          const SliverPadding(
            padding: EdgeInsets.all(OmniSpacing.lg),
            sliver: SliverToBoxAdapter(
              child: OmniSkeletonList(inline: true, height: 64),
            ),
          ),
        ],
        _ when rows.isEmpty => [
          const SliverFillRemaining(
            hasScrollBody: false,
            child: OmniEmptyState(
              key: ValueKey('rep-empty'),
              icon: LucideIcons.chartColumn,
              tone: OmniEmptyTone.neutral,
              title: 'Không có dữ liệu.',
            ),
          ),
        ],
        _ => [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(
              OmniSpacing.lg,
              OmniSpacing.lg,
              OmniSpacing.lg,
              0,
            ),
            sliver: SliverToBoxAdapter(
              child: OmniGroupHeader(
                key: const ValueKey('rep-group'),
                title: 'Theo ${_by.label.toLowerCase()}',
                onTitleTap: _pickGroup,
                trailing: Text(
                  '${totals.total} việc · ${rows.length} nhóm',
                  style: OmniType.caption.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: OmniSpacing.lg),
            sliver: OmniSliverGroup(
              dividerIndent: _by == ReportGroupBy.assignee ? 62 : 16,
              itemCount: rows.length + 1,
              itemBuilder: (context, i) => i == rows.length
                  ? _totalRow(context, totals)
                  : _row(context, rows[i]),
            ),
          ),
        ],
      },
    ];
  }

  Widget _overdue(BuildContext context, int n) => Text(
    '$n quá hạn',
    style: OmniType.caption.copyWith(
      fontWeight: n > 0 ? FontWeight.w600 : null,
      color: n > 0
          ? OmniColors.dangerTextOf(context)
          : Theme.of(context).colorScheme.onSurfaceVariant,
    ),
  );

  String _detail(int total, int done, double? score) => [
    '$total việc',
    '$done xong',
    if (score != null) 'điểm TB ${formatScore(score)}',
  ].join(' · ');

  Widget _row(BuildContext context, ReportRow r) {
    final member = _by == ReportGroupBy.assignee && !r.isNone
        ? ref.watch(teamMemberByIdProvider)[r.key]
        : null;
    return OmniMoneyRow(
      key: ValueKey('rep-row-${r.key}'),
      leading: _by == ReportGroupBy.assignee
          ? OmniAvatar(
              name: r.isNone ? '—' : r.label,
              imageUrl: member?.avatarUrl,
              size: 34,
            )
          : null,
      title: r.label,
      amount: '${r.pct}%',
      subtitle: Text(_detail(r.total, r.done, r.avgScore)),
      status: _overdue(context, r.overdue),
      semanticsLabel:
          '${r.label}, ${r.pct}% hoàn thành, '
          '${_detail(r.total, r.done, r.avgScore)}, ${r.overdue} quá hạn',
    );
  }

  Widget _totalRow(BuildContext context, ReportTotals t) => OmniMoneyRow(
    key: const ValueKey('rep-total'),
    title: 'Tổng cộng',
    amount: '${t.pct}%',
    subtitle: Text(_detail(t.total, t.done, t.avgScore)),
    status: _overdue(context, t.overdue),
  );

  // ------------------------------------------------------------ KPI điểm

  void _shiftMonth(String month, int d) =>
      setState(() => _month = shiftYm(month, d));

  List<Widget> _points(
    BuildContext context,
    WorkReportPerms perms,
    String month,
  ) {
    final async = ref.watch(pointsReportProvider(month));
    final report = async.valueOrNull;
    final canEdit = perms.manageAll && (report?.scopeAll ?? false);
    final names = ref.watch(teamMemberByIdProvider);
    String nameOf(PointsPerson p) =>
        p.name ?? names[p.userId]?.name ?? 'Không rõ tên';
    final scheme = Theme.of(context).colorScheme;
    final current = ref.watch(workMonthProvider);
    return [
      _pad(
        OmniPeriodBar(
          key: const ValueKey('pts-month'),
          label: 'Tháng ${ymLabel(month)}',
          prevKey: const ValueKey('pts-prev'),
          nextKey: const ValueKey('pts-next'),
          prevTooltip: 'Tháng trước',
          nextTooltip: 'Tháng sau',
          onPrev: () => _shiftMonth(month, -1),
          onNext: month.compareTo(current) < 0
              ? () => _shiftMonth(month, 1)
              : null,
        ),
        top: OmniSpacing.sm,
      ),
      ...switch (async) {
        AsyncError() when report == null => [
          SliverFillRemaining(
            hasScrollBody: false,
            child: OmniErrorView(
              error: const ServerException('Không tải được bảng điểm tháng.'),
              onRetry: () => ref.invalidate(pointsReportProvider(month)),
            ),
          ),
        ],
        _ when report == null => [
          const SliverPadding(
            padding: EdgeInsets.all(OmniSpacing.lg),
            sliver: SliverToBoxAdapter(
              child: OmniSkeletonList(inline: true, height: 64),
            ),
          ),
        ],
        _ => [
          _pad(
            OmniTotalCard(
              key: const ValueKey('pts-total'),
              label: 'Điểm đội sản xuất',
              amount: report.totalTarget == null
                  ? '${formatPoints(report.totalPoints)} điểm'
                  : '${formatPoints(report.totalPoints)} / '
                        '${formatPoints(report.totalTarget!)} điểm',
              aside: switch (pointsPct(
                report.totalPoints,
                report.totalTarget,
              )) {
                final pct? => OmniProgressRing(
                  key: const ValueKey('pts-total-pct'),
                  percent: pct,
                  size: 44,
                  color: pct >= 100
                      ? OmniColors.successTextOf(context)
                      : scheme.primary,
                ),
                null => null,
              },
              trailingLabel: switch (pointsPct(
                report.totalPoints,
                report.totalTarget,
              )) {
                final pct? => '$pct%',
                null => null,
              },
            ),
          ),
          if (canEdit)
            _pad(
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  key: const ValueKey('pts-add'),
                  onPressed: () => _addTarget(report, month),
                  icon: const Icon(LucideIcons.plus, size: OmniIconSize.sm),
                  label: const Text('Thêm chỉ tiêu cho…'),
                ),
              ),
              top: OmniSpacing.xs,
            ),
          if (report.people.isEmpty)
            const SliverFillRemaining(
              hasScrollBody: false,
              child: OmniEmptyState(
                key: ValueKey('pts-empty'),
                icon: LucideIcons.trophy,
                tone: OmniEmptyTone.neutral,
                title: 'Tháng này chưa có việc nào được cộng điểm.',
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(
                OmniSpacing.lg,
                OmniSpacing.md,
                OmniSpacing.lg,
                0,
              ),
              sliver: OmniSliverGroup(
                dividerIndent: 62,
                itemCount: report.people.length,
                itemBuilder: (context, i) {
                  final p = report.people[i];
                  return _personRow(
                    context,
                    p,
                    nameOf(p),
                    month,
                    canEdit,
                    names[p.userId]?.avatarUrl,
                  );
                },
              ),
            ),
          _pad(
            Text(
              'Việc nhiều người làm chia điểm đều; chỉ tiêu đội = tổng chỉ '
              'tiêu của người có chỉ tiêu.',
              style: OmniType.caption.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
        ],
      },
    ];
  }

  Widget _personRow(
    BuildContext context,
    PointsPerson p,
    String name,
    String month,
    bool canEdit,
    String? avatar,
  ) {
    final target = p.targetPoints;
    final reached = target != null && p.points >= target;
    final split = p.tasks.where((t) => t.splitLabel != null).firstOrNull;
    final detail = [
      '${p.tasksCount} việc đã cộng điểm',
      if (split != null)
        '${split.title.isEmpty ? '(Việc không tên)' : split.title} '
            '${split.splitLabel}',
    ].join(' · ');
    final Widget status;
    if (target == null && canEdit) {
      status = Text(
        'Giao chỉ tiêu',
        key: ValueKey('pts-assign-${p.userId}'),
        style: OmniType.caption.copyWith(
          fontWeight: FontWeight.w600,
          color: Theme.of(context).colorScheme.primary,
        ),
      );
    } else if (reached) {
      status = const OmniStatusLabel(
        label: 'Đã đạt chỉ tiêu',
        tone: OmniTone.success,
      );
    } else {
      status = Text(
        pointsStatus(p.points, target),
        style: OmniType.caption.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      );
    }
    return OmniMoneyRow(
      key: ValueKey('pts-row-${p.userId}'),
      leading: OmniAvatar(name: name, imageUrl: avatar, size: 34),
      title: name,
      amount: target == null
          ? formatPoints(p.points)
          : '${formatPoints(p.points)} / ${formatPoints(target)}',
      subtitle: Text(detail),
      subtitleMaxLines: 2,
      status: status,
      onTap: () => _openPerson(p, name, month, canEdit),
      semanticsLabel:
          '$name, ${formatPoints(p.points)} điểm, '
          '${pointsStatus(p.points, target)}',
    );
  }

  Future<void> _openPerson(
    PointsPerson p,
    String name,
    String month,
    bool canEdit,
  ) async {
    if (canEdit && p.targetPoints == null) {
      await _editTarget(p.userId, name, month, p.points, null);
      return;
    }
    final scheme = Theme.of(context).colorScheme;
    final edit = await showOmniSheet<bool>(
      context: context,
      builder: (sheet) => OmniSheetBody(
        header: OmniSheetHeader(
          title: name,
          subtitle: 'Tháng ${ymLabel(month)}',
        ),
        footer: canEdit
            ? FilledButton(
                key: const ValueKey('pts-edit-target'),
                onPressed: () => Navigator.of(sheet).pop(true),
                child: const Text('Sửa chỉ tiêu', maxLines: 1),
              )
            : null,
        children: [
          if (p.tasks.isEmpty)
            const OmniEmptyState(
              icon: LucideIcons.listChecks,
              tone: OmniEmptyTone.neutral,
              compact: true,
              title: 'Chưa có việc nào được cộng điểm trong tháng.',
            )
          else
            OmniGroupSection(
              dividerIndent: 16,
              children: [
                for (final t in p.tasks)
                  OmniMoneyRow(
                    key: ValueKey('pts-task-${t.taskId}'),
                    title: t.title.isEmpty ? '(Việc không tên)' : t.title,
                    amount: '+${formatPoints(t.share)}',
                    subtitle: Text(
                      [
                        if (t.projectName.isNotEmpty) t.projectName,
                        ?t.splitLabel,
                      ].join(' · '),
                    ),
                  ),
              ],
            ),
          Text(
            'Điểm cộng khi việc xong hoặc vào nhóm tính KPI; việc bị mở lại '
            'thì điểm bị trừ.',
            style: OmniType.caption.copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
    if (edit == true && mounted) {
      await _editTarget(p.userId, name, month, p.points, p.targetPoints);
    }
  }

  Future<void> _addTarget(PointsReport report, String month) async {
    final have = {for (final p in report.people) p.userId};
    final people = await ref.read(teamMembersProvider.future);
    if (!mounted) return;
    final addable = [
      for (final m in people)
        if (!have.contains(m.userId)) m,
    ];
    if (addable.isEmpty) {
      showOmniToast(context, 'Mọi người đã có trong bảng điểm.');
      return;
    }
    final picked = await showOmniSheet<TeamMember>(
      context: context,
      builder: (sheet) => OmniSheetBody(
        header: const OmniSheetHeader(title: 'Thêm chỉ tiêu cho…'),
        children: [
          OmniGroupSection(
            dividerIndent: 62,
            children: [
              for (final m in addable)
                OmniGroupRow(
                  key: ValueKey('pts-pick-${m.userId}'),
                  leading: OmniAvatar(
                    name: m.name,
                    imageUrl: m.avatarUrl,
                    size: 34,
                  ),
                  title: m.name,
                  chevron: false,
                  onTap: () => Navigator.of(sheet).pop(m),
                ),
            ],
          ),
        ],
      ),
    );
    if (picked != null && mounted) {
      await _editTarget(picked.userId, picked.name, month, 0, null);
    }
  }

  Future<void> _editTarget(
    String userId,
    String name,
    String month,
    double points,
    int? target,
  ) => showOmniSheet<void>(
    context: context,
    builder: (_) => PointsTargetSheet(
      userId: userId,
      name: name,
      month: month,
      points: points,
      target: target,
    ),
  );
}

/// Sửa chỉ tiêu điểm tháng của một người (artifact viec-kpi-chi-tieu): bước
/// −/+ to, gõ số, nói rõ còn bao nhiêu điểm; `PUT /tasks/points/targets`.
/// 422 → chữ đỏ dưới số, không chỉ toast.
class PointsTargetSheet extends ConsumerStatefulWidget {
  const PointsTargetSheet({
    super.key,
    required this.userId,
    required this.name,
    required this.month,
    required this.points,
    this.target,
  });

  final String userId;
  final String name;
  final String month;
  final double points;
  final int? target;

  @override
  ConsumerState<PointsTargetSheet> createState() => _PointsTargetSheetState();
}

class _PointsTargetSheetState extends ConsumerState<PointsTargetSheet> {
  late int _value = widget.target ?? 0;
  bool _sending = false;
  String? _error;

  Future<void> _type() async {
    final v = await showOmniMoneyKeypad(
      context: context,
      title: 'Chỉ tiêu điểm',
      subtitle: widget.name,
      initial: _value,
      unit: 'điểm',
    );
    if (v != null && mounted) {
      setState(() {
        _value = v;
        _error = null;
      });
    }
  }

  Future<void> _save(int? value) async {
    if (_sending) return;
    if (value != null && value > kMaxTargetPoints) {
      setState(() => _error = 'Tối đa ${formatPoints(kMaxTargetPoints)} điểm.');
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref
          .read(workReportsActionsProvider)
          .setTarget(month: widget.month, userId: widget.userId, target: value);
      showOmniToast(
        null,
        value == null ? 'Đã xoá chỉ tiêu' : 'Đã lưu chỉ tiêu',
        messenger: messenger,
      );
      navigator.pop();
    } on ValidationException catch (e) {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _error =
            e.firstFor('items.0.target_points') ??
            e.firstFor('period_month') ??
            e.message;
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
    final left = ((_value - widget.points) * 10).round() / 10;
    final hint = _value > 0 && left > 0
        ? 'Đã đạt ${formatPoints(widget.points)} điểm · còn '
              '${formatPoints(left)} điểm'
        : 'Đã đạt ${formatPoints(widget.points)} điểm';
    return OmniSheetBody(
      semanticsLabel: 'Chỉ tiêu điểm',
      header: OmniSheetHeader(
        title: 'Chỉ tiêu điểm',
        subtitle: '${widget.name} · tháng ${ymLabel(widget.month)}',
      ),
      footer: FilledButton(
        key: const ValueKey('pts-target-save'),
        onPressed: _sending ? null : () => _save(_value),
        child: const Text('Lưu chỉ tiêu', maxLines: 1),
      ),
      children: [
        Center(
          child: OmniStepper(
            key: const ValueKey('pts-target-stepper'),
            value: _value,
            min: 0,
            max: kMaxTargetPoints,
            large: true,
            decrementLabel: 'Bớt 1 điểm',
            incrementLabel: 'Thêm 1 điểm',
            onChanged: _sending
                ? null
                : (v) => setState(() {
                    _value = v;
                    _error = null;
                  }),
          ),
        ),
        Text(
          hint,
          key: const ValueKey('pts-target-hint'),
          textAlign: TextAlign.center,
          style: OmniType.caption.copyWith(color: scheme.onSurfaceVariant),
        ),
        if (_error case final e?)
          Text(
            e,
            key: const ValueKey('pts-target-error'),
            textAlign: TextAlign.center,
            style: OmniType.caption.copyWith(
              color: OmniColors.dangerTextOf(context),
            ),
          ),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            TextButton(
              key: const ValueKey('pts-target-type'),
              onPressed: _sending ? null : _type,
              child: const Text('Gõ số'),
            ),
            if (widget.target != null)
              TextButton(
                key: const ValueKey('pts-target-clear'),
                onPressed: _sending ? null : () => _save(null),
                child: Text(
                  'Xoá chỉ tiêu',
                  style: TextStyle(color: OmniColors.dangerTextOf(context)),
                ),
              ),
          ],
        ),
      ],
    );
  }
}
