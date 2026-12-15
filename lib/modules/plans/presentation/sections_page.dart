import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/error/app_exception.dart';
import '../../../core/utils/client_id.dart';
import '../../../design/components/components.dart';
import '../../../design/platform/omni_motion_scope.dart';
import '../../../design/tokens/tokens.dart';
import '../../../security/session/session_controller.dart';
import '../application/board_actions.dart';
import '../application/plans_providers.dart';
import '../data/plans_api.dart';
import '../domain/plan.dart';

/// Khả năng API của KPI điểm (`tasks.points`, web `useTaskPointsEnabled`).
const _pointsCapability = 'tasks.points';

/// "Nhóm việc và điểm" (artifact viec-nhom-ds; web hộp nhóm việc + điểm của
/// kế hoạch): điểm KPI mặc định mỗi việc, danh sách nhóm việc theo thứ tự
/// cột — số việc, quy tắc (Cổng chất lượng, Tính KPI); ⋮⋮ kéo để đổi thứ tự
/// (lưu ngay), chạm dòng để sửa (viec-nhom-sua); "Thêm nhóm việc" ở đáy. Cột
/// "Đã giao" (Theo Kho) khoá.
///
/// Chỉ chủ / quản lý kế hoạch mở được trang này (⋯ bảng); API vẫn kiểm lại.
class PlanSectionsPage extends ConsumerStatefulWidget {
  const PlanSectionsPage({super.key, required this.planId});

  final String planId;

  @override
  ConsumerState<PlanSectionsPage> createState() => _PlanSectionsPageState();
}

class _PlanSectionsPageState extends ConsumerState<PlanSectionsPage> {
  /// Thứ tự vừa kéo, đang chờ server (vẽ lạc quan). null = theo kế hoạch.
  List<String>? _pending;
  bool _saving = false;

  Future<void> _save(List<PlanSection> next, {String? done}) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _saving = true);
    try {
      await ref.read(boardActionsProvider).saveSections(widget.planId, next);
      if (done != null) showOmniToast(null, done, messenger: messenger);
    } on AppException catch (e) {
      showOmniToast(null, e.message, messenger: messenger);
    } finally {
      if (mounted) {
        setState(() {
          _saving = false;
          _pending = null;
        });
      }
    }
  }

  Future<void> _reorder(Plan plan, List<String> ids, int from, int to) async {
    if (_saving || from == to || to < 0 || to >= ids.length) return;
    HapticFeedback.selectionClick();
    final next = [...ids];
    next.insert(to, next.removeAt(from));
    setState(() => _pending = next);
    // Ghép vào bản MỚI NHẤT: nhóm người khác vừa thêm nối cuối, vừa xoá thì bỏ.
    final latest = await ref.read(planProvider(widget.planId).future);
    final byId = {for (final s in latest.sections) s.id: s};
    await _save([
      for (final id in next) ?byId[id],
      for (final s in latest.sections)
        if (!next.contains(s.id)) s,
    ], done: 'Đã đổi thứ tự nhóm việc.');
  }

  Future<void> _edit(Plan plan, PlanSection? section, int taskCount) async {
    final index = section == null ? -1 : plan.sections.indexOf(section);
    final result = await showSectionEditSheet(
      context,
      section: section,
      taskCount: taskCount,
      canMoveLeft: index > 0,
      canMoveRight: index >= 0 && index < plan.sections.length - 1,
      canDelete: section != null && plan.sections.length > 1,
    );
    if (result == null || !mounted) return;
    final latest = await ref.read(planProvider(widget.planId).future);
    final list = [...latest.sections];
    switch (result) {
      case SectionSaved(:final name, :final gate, :final kpi, :final shift):
        // Sửa nhóm có sẵn: copyWith giữ luật tiến độ + khoá server của nó.
        final edited =
            section?.copyWith(
              name: name,
              requiresChecklist: gate,
              countsForKpi: kpi,
            ) ??
            PlanSection(
              id: newClientId(),
              name: name,
              requiresChecklist: gate,
              countsForKpi: kpi,
            );
        final at = list.indexWhere((s) => s.id == edited.id);
        if (at < 0) {
          list.add(edited);
        } else {
          list[at] = edited;
          final to = (at + shift).clamp(0, list.length - 1);
          if (to != at) list.insert(to, list.removeAt(at));
        }
        await _save(list, done: section == null ? 'Đã thêm nhóm việc.' : null);
      case SectionDeleted():
        await _save([
          for (final s in list)
            if (s.id != section!.id) s,
        ], done: 'Đã xoá nhóm việc.');
    }
  }

  Future<void> _editPoints(Plan plan) async {
    final saved = await showOmniSheet<bool>(
      context: context,
      builder: (_) => _PointsSheet(plan: plan),
    );
    if (saved == true && mounted) {
      showOmniToast(context, 'Đã lưu điểm mặc định.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final planAsync = ref.watch(planProvider(widget.planId));
    final tasks = ref.watch(planTasksProvider(widget.planId)).valueOrNull;
    final points = ref.watch(
      sessionProvider.select((s) => s.apiSupports(_pointsCapability)),
    );

    return Scaffold(
      appBar: OmniAppBar(
        title: 'Nhóm việc và điểm',
        showAccount: false,
        fallbackBack: () => context.go('/plans/${widget.planId}'),
      ),
      body: OmniAsyncView(
        value: planAsync,
        onRetry: () => ref.invalidate(planProvider(widget.planId)),
        data: (plan) {
          final byId = {for (final s in plan.sections) s.id: s};
          final ids = _pending ?? [for (final s in plan.sections) s.id];
          final shown = [for (final id in ids) ?byId[id]];
          int countOf(String id) =>
              tasks?.tasks.where((t) => t.sectionId == id).length ?? 0;
          final delivered =
              tasks?.tasks.where((t) => t.isDeliveredRefurbish).length ?? 0;
          final reorderable = OmniMotion.enabled(context) && !_saving;

          Widget rowOf(int i) => _SectionRow(
            key: ValueKey('section-row-${shown[i].id}'),
            section: shown[i],
            index: i,
            first: i == 0,
            last: i == shown.length - 1 && delivered == 0,
            count: tasks == null ? null : countOf(shown[i].id),
            showGrip: reorderable,
            onTap: () => _edit(plan, shown[i], countOf(shown[i].id)),
          );

          return OmniDockLayer(
            dock: OmniBottomDock(
              action: FilledButton(
                key: const Key('sections-add'),
                onPressed: _saving ? null : () => _edit(plan, null, 0),
                child: const Text('Thêm nhóm việc'),
              ),
            ),
            body: CustomScrollView(
              slivers: [
                if (points)
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(
                      16,
                      OmniGroupSection.gap,
                      16,
                      0,
                    ),
                    sliver: SliverToBoxAdapter(
                      child: OmniGroupSection(
                        dividerIndent: 16,
                        children: [
                          OmniGroupRow(
                            key: const Key('sections-points'),
                            title: 'Điểm KPI mặc định mỗi việc',
                            value: '${plan.defaultPoints} điểm',
                            chevron: true,
                            onTap: () => _editPoints(plan),
                          ),
                        ],
                      ),
                    ),
                  ),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(
                    16,
                    OmniGroupSection.gap,
                    16,
                    0,
                  ),
                  sliver: DecoratedSliver(
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.surface,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    sliver: reorderable
                        ? SliverReorderableList(
                            itemCount: shown.length,
                            itemBuilder: (context, i) => rowOf(i),
                            onReorderStart: (_) =>
                                HapticFeedback.mediumImpact(),
                            onReorderItem: (from, to) => _reorder(
                              plan,
                              [for (final s in shown) s.id],
                              from,
                              to,
                            ),
                            proxyDecorator: (child, _, _) => Material(
                              color: Theme.of(context).colorScheme.surface,
                              elevation: 0,
                              shadowColor: Colors.transparent,
                              borderRadius: BorderRadius.circular(16),
                              child: child,
                            ),
                          )
                        : SliverList.list(
                            children: [
                              for (var i = 0; i < shown.length; i++) rowOf(i),
                            ],
                          ),
                  ),
                ),
                if (delivered > 0)
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    sliver: SliverToBoxAdapter(
                      child: _DeliveredRow(count: delivered),
                    ),
                  ),
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    20,
                    10,
                    20,
                    OmniDockLayer.listBottom(context),
                  ),
                  sliver: SliverToBoxAdapter(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          LucideIcons.gripVertical,
                          size: 14,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'Chạm giữ tay cầm, kéo để đổi thứ tự · chạm dòng '
                            'để sửa',
                            style: OmniType.caption.copyWith(
                              color: Theme.of(
                                context,
                              ).colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _SectionRow extends StatelessWidget {
  const _SectionRow({
    super.key,
    required this.section,
    required this.index,
    required this.first,
    required this.last,
    required this.count,
    required this.showGrip,
    required this.onTap,
  });

  final PlanSection section;
  final int index;
  final bool first;
  final bool last;
  final int? count;
  final bool showGrip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    const corner = Radius.circular(16);
    final rules = [
      if (section.requiresChecklist)
        const OmniStatusLabel(label: 'Cổng chất lượng', tone: OmniTone.success),
      if (section.countsForKpi)
        const OmniStatusLabel(label: 'Tính KPI', tone: OmniTone.info),
    ];
    return Material(
      color: scheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: first ? corner : Radius.zero,
          bottom: last ? corner : Radius.zero,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!first)
              Padding(
                padding: EdgeInsets.only(left: showGrip ? 54 : 16),
                child: SizedBox(
                  height: 1,
                  width: double.infinity,
                  child: ColoredBox(
                    color: scheme.outlineVariant.withValues(alpha: .7),
                  ),
                ),
              ),
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 60),
              child: Row(
                children: [
                  if (showGrip) ...[
                    _InstantDragStartListener(
                      index: index,
                      child: Semantics(
                        label: 'Kéo để đổi chỗ ${section.name}',
                        child: ExcludeSemantics(
                          child: ColoredBox(
                            color: Colors.transparent,
                            child: SizedBox(
                              width: 44,
                              height: 44,
                              child: Center(
                                child: OmniIconTile(LucideIcons.gripVertical),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                  ] else
                    const SizedBox(width: 16),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            section.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: OmniType.body.copyWith(
                              fontWeight: FontWeight.w500,
                              color: scheme.onSurface,
                            ),
                          ),
                          const SizedBox(height: 4),
                          if (rules.isEmpty)
                            Text(
                              'Không quy tắc',
                              style: OmniType.caption.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            )
                          else
                            Wrap(spacing: 6, runSpacing: 4, children: rules),
                        ],
                      ),
                    ),
                  ),
                  if (count case final n?)
                    Text(
                      '$n',
                      key: ValueKey('section-count-${section.id}'),
                      style: OmniType.body.copyWith(
                        color: scheme.onSurfaceVariant,
                        fontFeatures: OmniType.tabular,
                      ),
                    ),
                  const SizedBox(width: 4),
                  Icon(
                    LucideIcons.chevronRight,
                    size: 18,
                    color: scheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 12),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Cột ảo "Đã giao" (Theo Kho): khoá, không sửa.
class _DeliveredRow extends StatelessWidget {
  const _DeliveredRow({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Opacity(
      opacity: .6,
      child: Container(
        key: const Key('sections-delivered'),
        constraints: const BoxConstraints(minHeight: 60),
        decoration: BoxDecoration(
          color: scheme.surface,
          borderRadius: const BorderRadius.vertical(
            bottom: Radius.circular(16),
          ),
          border: Border(
            top: BorderSide(color: scheme.outlineVariant.withValues(alpha: .7)),
          ),
        ),
        padding: const EdgeInsets.fromLTRB(10, 10, 16, 10),
        child: Row(
          children: [
            const SizedBox(
              width: 44,
              child: Center(child: OmniIconTile(LucideIcons.lock)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Đã giao',
                    style: OmniType.body.copyWith(
                      fontWeight: FontWeight.w500,
                      color: scheme.onSurface,
                    ),
                  ),
                  Text(
                    'Cột tự động, không sửa',
                    style: OmniType.caption.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const OmniStatusLabel(label: 'Theo Kho'),
            const SizedBox(width: 8),
            Text(
              '$count',
              style: OmniType.body.copyWith(
                color: scheme.onSurfaceVariant,
                fontFeatures: OmniType.tabular,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Kết quả của "Sửa nhóm việc".
sealed class SectionEditResult {
  const SectionEditResult();
}

class SectionSaved extends SectionEditResult {
  const SectionSaved({
    required this.name,
    required this.gate,
    required this.kpi,
    this.shift = 0,
  });

  final String name;
  final bool gate;
  final bool kpi;

  /// −1 sang trái, +1 sang phải (0 = giữ chỗ).
  final int shift;
}

class SectionDeleted extends SectionEditResult {
  const SectionDeleted();
}

/// Tên nhóm việc tối đa (API `sections.*.name max:128`).
const sectionNameMax = 128;

/// "Sửa nhóm việc" / "Thêm nhóm việc" (artifact viec-nhom-sua; web
/// `project-board-dialogs.tsx` quy tắc nhóm việc): tên, Cổng chất lượng, Đếm
/// vào KPI tháng, ‹ Sang trái / Sang phải ›, Xoá nhóm việc (hỏi lại, viec-xn-1).
Future<SectionEditResult?> showSectionEditSheet(
  BuildContext context, {
  required PlanSection? section,
  required int taskCount,
  required bool canMoveLeft,
  required bool canMoveRight,
  required bool canDelete,
}) => showOmniSheet<SectionEditResult>(
  context: context,
  builder: (_) => _SectionEditSheet(
    section: section,
    taskCount: taskCount,
    canMoveLeft: canMoveLeft,
    canMoveRight: canMoveRight,
    canDelete: canDelete,
  ),
);

class _SectionEditSheet extends StatefulWidget {
  const _SectionEditSheet({
    required this.section,
    required this.taskCount,
    required this.canMoveLeft,
    required this.canMoveRight,
    required this.canDelete,
  });

  final PlanSection? section;
  final int taskCount;
  final bool canMoveLeft;
  final bool canMoveRight;
  final bool canDelete;

  @override
  State<_SectionEditSheet> createState() => _SectionEditSheetState();
}

class _SectionEditSheetState extends State<_SectionEditSheet> {
  late final _name = TextEditingController(text: widget.section?.name ?? '');
  late bool _gate = widget.section?.requiresChecklist ?? false;
  late bool _kpi = widget.section?.countsForKpi ?? false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _done([int shift = 0]) {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Nhập tên nhóm việc.');
      return;
    }
    Navigator.of(
      context,
    ).pop(SectionSaved(name: name, gate: _gate, kpi: _kpi, shift: shift));
  }

  Future<void> _delete() async {
    final s = widget.section!;
    final n = widget.taskCount;
    final ok = await showOmniConfirm(
      context: context,
      title: 'Xoá nhóm việc “${s.name}”?',
      message: n > 0
          ? '$n việc trong nhóm không bị xoá, chuyển sang Chưa phân nhóm.'
          : 'Nhóm việc này sẽ biến mất trên cả điện thoại và web.',
      confirmLabel: 'Xoá nhóm',
      destructive: true,
    );
    if (ok && mounted) Navigator.of(context).pop(const SectionDeleted());
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final editing = widget.section != null;

    Widget rule(
      String key,
      String title,
      String note,
      bool on,
      VoidCallback t,
    ) => OmniGroupRow(
      key: ValueKey('section-edit-$key'),
      title: title,
      subtitle: note,
      chevron: false,
      trailing: Switch.adaptive(value: on, onChanged: (_) => t()),
      onTap: t,
    );

    return OmniSheetBody(
      semanticsLabel: editing ? 'Sửa nhóm việc' : 'Thêm nhóm việc',
      header: OmniSheetHeader(
        title: editing ? 'Sửa nhóm việc' : 'Thêm nhóm việc',
      ),
      footer: FilledButton(
        key: const Key('section-edit-save'),
        onPressed: _done,
        child: Text(editing ? 'Lưu' : 'Thêm nhóm việc'),
      ),
      children: [
        OmniGroupSection(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Tên nhóm việc',
                    style: OmniType.micro.copyWith(
                      color: scheme.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  TextField(
                    key: const Key('section-edit-name'),
                    controller: _name,
                    autofocus: !editing,
                    maxLength: sectionNameMax,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: InputDecoration(
                      hintText: 'VD: Giai đoạn thiết kế',
                      counterText: '',
                      filled: false,
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(vertical: 4),
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      errorText: _error,
                    ),
                    onChanged: (_) {
                      if (_error != null) setState(() => _error = null);
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
        OmniGroupSection(
          dividerIndent: 16,
          children: [
            rule(
              'gate',
              'Cổng chất lượng',
              'Chưa tick đủ việc con thì không chuyển vào được',
              _gate,
              () => setState(() => _gate = !_gate),
            ),
            rule(
              'kpi',
              'Đếm vào KPI tháng',
              'Mỗi việc vào nhóm này tính một đơn vị xong',
              _kpi,
              () => setState(() => _kpi = !_kpi),
            ),
          ],
        ),
        if (editing)
          Wrap(
            spacing: 8,
            children: [
              OmniChoicePill(
                key: const Key('section-edit-left'),
                label: '‹ Sang trái',
                selected: false,
                onTap: widget.canMoveLeft ? () => _done(-1) : null,
              ),
              OmniChoicePill(
                key: const Key('section-edit-right'),
                label: 'Sang phải ›',
                selected: false,
                onTap: widget.canMoveRight ? () => _done(1) : null,
              ),
            ],
          ),
        if (editing && widget.canDelete)
          OmniGroupSection(
            children: [
              OmniGroupRow(
                key: const Key('section-edit-delete'),
                icon: LucideIcons.trash2,
                title: 'Xoá nhóm việc',
                destructive: true,
                onTap: _delete,
              ),
            ],
          ),
      ],
    );
  }
}

/// Điểm KPI mặc định mỗi việc (`PUT /projects/{id} {default_points}`): số
/// nguyên 0–100.000 như API; 422 hiện dưới ô.
class _PointsSheet extends ConsumerStatefulWidget {
  const _PointsSheet({required this.plan});

  final Plan plan;

  @override
  ConsumerState<_PointsSheet> createState() => _PointsSheetState();
}

class _PointsSheetState extends ConsumerState<_PointsSheet> {
  late final _value = TextEditingController(
    text: '${widget.plan.defaultPoints}',
  );
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _value.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final n = int.tryParse(_value.text.trim().replaceAll('.', ''));
    if (n == null || n < 0 || n > 100000) {
      setState(
        () => _error = 'Điểm KPI mặc định phải là số nguyên từ 0 đến 100.000',
      );
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final navigator = Navigator.of(context);
    try {
      await ref
          .read(boardActionsProvider)
          .patch(widget.plan.id, PlanPatch(defaultPoints: n));
      navigator.pop(true);
    } on ValidationException catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = e.errors['default_points']?.firstOrNull ?? e.message;
        });
      }
    } on AppException catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = e.message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return OmniSheetBody(
      header: const OmniSheetHeader(title: 'Điểm KPI mặc định mỗi việc'),
      footer: FilledButton(
        key: const Key('sections-points-save'),
        onPressed: _saving ? null : _save,
        child: const Text('Lưu'),
      ),
      children: [
        OmniGroupSection(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
              child: TextField(
                key: const Key('sections-points-input'),
                controller: _value,
                autofocus: true,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(
                  suffixText: 'điểm',
                  filled: false,
                  isDense: true,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  errorText: _error,
                ),
              ),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Text(
            '0 = kế hoạch không dùng điểm',
            style: OmniType.caption.copyWith(color: scheme.onSurfaceVariant),
          ),
        ),
      ],
    );
  }
}

/// Tay cầm nhấc ngay: nhận kéo sau 2px thay vì touch slop 18px, nên bản nổi
/// đi theo ngón từ khung đầu. Chỉ tay cầm dùng nó; vuốt chỗ khác vẫn cuộn.
class _InstantDragStartListener extends ReorderableDragStartListener {
  const _InstantDragStartListener({required super.index, required super.child});

  @override
  MultiDragGestureRecognizer createRecognizer() =>
      _InstantMultiDragRecognizer(debugOwner: this);
}

class _InstantMultiDragRecognizer extends MultiDragGestureRecognizer {
  _InstantMultiDragRecognizer({super.debugOwner});

  @override
  MultiDragPointerState createNewPointerState(PointerDownEvent event) =>
      _InstantPointerState(event.position, event.kind, gestureSettings);

  @override
  String get debugDescription => 'instant multidrag';
}

class _InstantPointerState extends MultiDragPointerState {
  _InstantPointerState(
    super.initialPosition,
    super.kind,
    super.gestureSettings,
  );

  @override
  void checkForResolutionAfterMove() {
    if (pendingDelta!.distance > 2) resolve(GestureDisposition.accepted);
  }

  @override
  void accepted(GestureMultiDragStartCallback starter) =>
      starter(initialPosition);
}
