import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/error/app_exception.dart';
import '../../../core/utils/client_id.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../application/plans_providers.dart';
import '../application/project_actions.dart';
import '../data/plans_api.dart';
import '../domain/plan.dart';
import 'edit_plan_page.dart' show planSaveDock;

/// Đổi chỗ [i] với hàng xóm theo [dir] (−1 lên, +1 xuống); ra ngoài thì giữ
/// nguyên — web `moveStatus`.
List<PlanTaskStatus> moveStatus(List<PlanTaskStatus> list, int i, int dir) {
  final target = i + dir;
  if (i < 0 || i >= list.length || target < 0 || target >= list.length) {
    return list;
  }
  final next = [...list];
  final moved = next.removeAt(i);
  next.insert(target, moved);
  return next;
}

/// Bản gửi lên: bỏ trạng thái chưa đặt tên, cắt khoảng trắng, đánh lại thứ
/// tự — web `cleanStatuses`.
List<PlanTaskStatus> cleanStatuses(List<PlanTaskStatus> list) => [
  for (final s in list)
    if (s.name.trim().isNotEmpty) s.copyWith(name: s.name.trim()),
];

/// Trạng thái công việc của dự án (artifact viec-du-an-tt, web
/// `project-form-dialog.tsx` 489-550): màu, tên, ↑↓ thay kéo, xoá, thêm;
/// "Hoàn thành" luôn giữ. Lưu `PUT /projects/{id} {statuses}` (thay cả
/// mảng) — chỉ chủ / quản lý dự án hoặc `manage.all`.
class PlanStatusesPage extends ConsumerStatefulWidget {
  const PlanStatusesPage({super.key, required this.planId});

  final String planId;

  @override
  ConsumerState<PlanStatusesPage> createState() => _PlanStatusesPageState();
}

class _PlanStatusesPageState extends ConsumerState<PlanStatusesPage> {
  List<PlanTaskStatus>? _draft;
  List<PlanTaskStatus> _initial = const [];
  bool _saving = false;

  /// Lỗi 422 theo chỉ số dòng (`statuses.N.name` …).
  Map<int, String> _rowErrors = const {};
  String? _error;

  bool get _dirty {
    final d = _draft;
    if (d == null) return false;
    if (d.length != _initial.length) return true;
    for (var i = 0; i < d.length; i++) {
      if (d[i].id != _initial[i].id ||
          d[i].name != _initial[i].name ||
          d[i].color != _initial[i].color) {
        return true;
      }
    }
    return false;
  }

  Future<void> _save() async {
    final draft = _draft;
    if (draft == null || _saving) return;
    setState(() {
      _saving = true;
      _rowErrors = const {};
      _error = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    try {
      await ref
          .read(projectActionsProvider)
          .patch(widget.planId, PlanPatch(statuses: cleanStatuses(draft)));
      if (!mounted) return;
      showOmniToast(null, 'Đã cập nhật dự án', messenger: messenger);
      if (navigator.canPop()) {
        navigator.pop(true);
      } else {
        setState(() {
          _saving = false;
          _initial = [...draft];
        });
      }
    } on ValidationException catch (e) {
      if (!mounted) return;
      final rows = <int, String>{};
      for (final entry in e.errors.entries) {
        final m = RegExp(r'^statuses\.(\d+)\.').firstMatch(entry.key);
        if (m != null && entry.value.isNotEmpty) {
          rows[int.parse(m.group(1)!)] = entry.value.first;
        }
      }
      setState(() {
        _saving = false;
        _rowErrors = rows;
        _error = rows.isEmpty ? e.message : null;
      });
    } on AppException catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      showOmniToast(null, e.message, messenger: messenger);
    }
  }

  Future<void> _edit(int index) async {
    final draft = _draft!;
    final result = await showOmniSheet<_StatusEdit>(
      context: context,
      builder: (_) => _StatusSheet(status: draft[index]),
    );
    if (result == null || !mounted) return;
    setState(() {
      final next = [...draft];
      switch (result) {
        case _StatusSave(:final status):
          next[index] = status;
        case _StatusRemove():
          next.removeAt(index);
      }
      _draft = next;
      _rowErrors = const {};
    });
  }

  Future<void> _add() async {
    final raw = newClientId();
    final status = PlanTaskStatus(
      // Như web `st-${crypto.randomUUID().slice(0, 8)}`.
      id: 'st-${raw.substring(raw.length - 8)}',
      name: '',
      color: PlanTaskStatus.customDefaultColor,
    );
    setState(() => _draft = [..._draft!, status]);
    await _edit(_draft!.length - 1);
    // Bỏ trạng thái mới mà chưa đặt tên: không để dòng trống.
    if (mounted && _draft!.isNotEmpty && _draft!.last.id == status.id) {
      if (_draft!.last.name.trim().isEmpty) {
        setState(() => _draft = [..._draft!]..removeLast());
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(planProvider(widget.planId));
    final loaded = async.valueOrNull;
    if (loaded != null && _draft == null) {
      _initial = loaded.effectiveStatuses;
      _draft = [..._initial];
    }
    final draft = _draft;
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: OmniAppBar(title: 'Trạng thái công việc', showAccount: false),
      body: draft == null
          ? OmniAsyncView(
              value: async,
              onRetry: () => ref.invalidate(planProvider(widget.planId)),
              data: (_) => const SizedBox.shrink(),
            )
          : OmniDockLayer(
              // Header sạch (duyệt 09/12/2026): Lưu đặc ở đáy, Thêm trạng
              // thái là nút viền xếp trên.
              dock: planSaveDock(
                saving: _saving,
                onPressed: _dirty ? _save : null,
                extra: [
                  OutlinedButton(
                    key: const Key('statuses-add'),
                    onPressed: _saving ? null : _add,
                    child: const Text(
                      'Thêm trạng thái',
                      maxLines: 1,
                      softWrap: false,
                    ),
                  ),
                ],
              ),
              body: ListView(
                padding: EdgeInsets.fromLTRB(
                  OmniSpacing.lg,
                  OmniGroupSection.gap,
                  OmniSpacing.lg,
                  OmniDockLayer.listBottom(context, rows: 2),
                ),
                children: [
                  OmniGroupSection(
                    dividerIndent: 40,
                    children: [
                      for (var i = 0; i < draft.length; i++)
                        _StatusRow(
                          key: ValueKey('status-row-${draft[i].id}'),
                          status: draft[i],
                          error: _rowErrors[i],
                          canUp: i > 0,
                          canDown: i < draft.length - 1,
                          onTap: _saving ? null : () => _edit(i),
                          onMove: _saving
                              ? null
                              : (dir) => setState(
                                  () => _draft = moveStatus(draft, i, dir),
                                ),
                        ),
                    ],
                  ),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
                      child: Text(
                        _error!,
                        style: OmniType.caption.copyWith(
                          color: OmniColors.dangerTextOf(context),
                        ),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          LucideIcons.info,
                          size: OmniIconSize.sm,
                          color: scheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'Chạm để đổi tên, màu, xoá · “Hoàn thành” luôn giữ',
                            style: OmniType.caption.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}

class _StatusRow extends StatelessWidget {
  const _StatusRow({
    super.key,
    required this.status,
    required this.canUp,
    required this.canDown,
    required this.onTap,
    required this.onMove,
    this.error,
  });

  final PlanTaskStatus status;
  final bool canUp;
  final bool canDown;
  final VoidCallback? onTap;
  final ValueChanged<int>? onMove;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final name = status.name.trim().isEmpty ? 'Chưa đặt tên' : status.name;

    Widget arrow(IconData icon, int dir, bool on, String label) => IconButton(
      key: ValueKey('status-${dir < 0 ? 'up' : 'down'}-${status.id}'),
      tooltip: label,
      onPressed: on && onMove != null ? () => onMove!(dir) : null,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 44, height: 44),
      icon: Icon(icon, size: OmniIconSize.md),
    );

    return OmniGroupRow(
      leading: Container(
        width: 14,
        height: 14,
        decoration: BoxDecoration(
          color: OmniLabelColors.parseHex(status.color),
          shape: BoxShape.circle,
        ),
      ),
      title: name,
      error: error,
      semanticsLabel: status.isDone ? '$name, luôn giữ' : name,
      onTap: onTap,
      chevron: false,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (status.isDone)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: Icon(
                LucideIcons.lock,
                size: OmniIconSize.sm,
                color: scheme.onSurfaceVariant,
              ),
            ),
          arrow(LucideIcons.arrowUp, -1, canUp, 'Chuyển lên: $name'),
          arrow(LucideIcons.arrowDown, 1, canDown, 'Chuyển xuống: $name'),
        ],
      ),
    );
  }
}

sealed class _StatusEdit {
  const _StatusEdit();
}

class _StatusSave extends _StatusEdit {
  const _StatusSave(this.status);
  final PlanTaskStatus status;
}

class _StatusRemove extends _StatusEdit {
  const _StatusRemove();
}

/// Sửa một trạng thái: tên (≤64, `statuses.*.name`), màu, xoá (trừ
/// "Hoàn thành").
class _StatusSheet extends StatefulWidget {
  const _StatusSheet({required this.status});

  final PlanTaskStatus status;

  @override
  State<_StatusSheet> createState() => _StatusSheetState();
}

class _StatusSheetState extends State<_StatusSheet> {
  late final _name = TextEditingController(text: widget.status.name);
  late String _color = widget.status.color;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _done() {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    Navigator.of(
      context,
    ).pop(_StatusSave(widget.status.copyWith(name: name, color: _color)));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final current = OmniLabelColors.tryParseHex(_color);
    return OmniSheetBody(
      header: OmniSheetHeader(
        title: widget.status.name.isEmpty
            ? 'Thêm trạng thái'
            : widget.status.name,
      ),
      footer: FilledButton(
        key: const Key('status-sheet-done'),
        onPressed: _name.text.trim().isEmpty ? null : _done,
        child: const Text('Xong'),
      ),
      children: [
        OmniGroupSection(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
              child: TextField(
                key: const Key('status-sheet-name'),
                controller: _name,
                autofocus: widget.status.name.isEmpty,
                maxLength: 64,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  hintText: 'Tên trạng thái',
                  counterText: '',
                  isDense: true,
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                ),
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) => _done(),
              ),
            ),
          ],
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final c in OmniLabelColors.statusPalette)
              Semantics(
                button: true,
                selected: current == c,
                label: 'Màu trạng thái',
                child: InkWell(
                  key: ValueKey('status-color-${OmniLabelColors.toHex(c)}'),
                  customBorder: const CircleBorder(),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() => _color = OmniLabelColors.toHex(c));
                  },
                  child: SizedBox.square(
                    dimension: 44,
                    child: Center(
                      child: Container(
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(
                          color: c,
                          shape: BoxShape.circle,
                          border: current == c
                              ? Border.all(color: scheme.onSurface, width: 2)
                              : null,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        if (!widget.status.isDone && widget.status.name.isNotEmpty)
          OmniGroupSection(
            children: [
              OmniGroupRow(
                key: const Key('status-sheet-remove'),
                icon: LucideIcons.trash2,
                title: 'Xoá trạng thái',
                destructive: true,
                onTap: () => Navigator.of(context).pop(const _StatusRemove()),
              ),
            ],
          ),
      ],
    );
  }
}
