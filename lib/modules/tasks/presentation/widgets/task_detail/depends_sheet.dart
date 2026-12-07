import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../../core/error/app_exception.dart';
import '../../../../../design/components/components.dart';
import '../../../../../design/tokens/tokens.dart';
import '../../../application/tasks_providers.dart';
import '../../../domain/task.dart';

/// Ghi danh sách phụ thuộc mới; ném [AppException] thì sheet ở lại.
typedef DependsSave = Future<void> Function(List<String> ids);

/// Sheet "Phụ thuộc" (artifact viec-phu-thuoc; web `detail-fields.tsx`): tìm
/// việc cùng kế hoạch, tích chọn; tiêu đề nêu số việc đang chờ. Lưu →
/// `PUT /tasks/{id} {depends_on}`. Việc còn phụ thuộc chưa xong thì server
/// không cho Hoàn thành.
///
/// [statusName] đổi mã trạng thái ra tên (bộ trạng thái của kế hoạch).
Future<void> showDependsSheet(
  BuildContext context, {
  required String projectId,
  required String taskId,
  required List<String> current,
  required String Function(String status) statusName,
  required DependsSave onSave,
}) => showOmniSheet<void>(
  context: context,
  builder: (_) => _DependsSheet(
    projectId: projectId,
    taskId: taskId,
    current: current,
    statusName: statusName,
    onSave: onSave,
  ),
);

class _DependsSheet extends ConsumerStatefulWidget {
  const _DependsSheet({
    required this.projectId,
    required this.taskId,
    required this.current,
    required this.statusName,
    required this.onSave,
  });

  final String projectId;
  final String taskId;
  final List<String> current;
  final String Function(String status) statusName;
  final DependsSave onSave;

  @override
  ConsumerState<_DependsSheet> createState() => _DependsSheetState();
}

class _DependsSheetState extends ConsumerState<_DependsSheet> {
  late final List<String> _picked = [...widget.current];

  /// Việc đã thấy (qua mọi lượt tìm): để đếm việc chưa xong trong số đã chọn.
  final _seen = <String, Task>{};
  String _q = '';
  bool _busy = false;
  String? _error;

  int get _waiting =>
      _picked.where((id) => _seen[id] != null && !_seen[id]!.isDone).length;

  Future<void> _save() async {
    if (_busy) return;
    final navigator = Navigator.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onSave(List.of(_picked));
      navigator.pop();
    } on ValidationException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.firstFor('depends_on') ?? e.message;
      });
    } on AppException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final list = ref.watch(
      taskSiblingsProvider((
        projectId: widget.projectId,
        taskId: widget.taskId,
        q: _q,
      )),
    );
    for (final t in list.valueOrNull ?? const <Task>[]) {
      _seen[t.id] = t;
    }
    final waiting = _waiting;

    return OmniSheetBody(
      semanticsLabel: 'Phụ thuộc',
      header: OmniSheetHeader(
        title: 'Phụ thuộc',
        subtitle: waiting == 0
            ? 'Không chờ việc nào'
            : 'Đang chờ $waiting việc chưa xong',
      ),
      footer: FilledButton(
        key: const Key('depends-save'),
        onPressed: _busy ? null : _save,
        child: Text(
          _busy
              ? 'Đang lưu…'
              : waiting == 0
              ? 'Lưu'
              : 'Lưu · chờ $waiting việc',
          maxLines: 1,
        ),
      ),
      children: [
        OmniSearchField(
          hint: 'Tìm việc trong dự án',
          onChanged: (v) => setState(() => _q = v.trim()),
        ),
        if (_error case final e?)
          Text(
            e,
            key: const Key('depends-error'),
            style: OmniType.bodySm.copyWith(color: scheme.error),
          ),
        list.when(
          loading: () =>
              const OmniSkeletonList(count: 4, height: 48, inline: true),
          error: (e, _) => OmniErrorView(
            error: e,
            onRetry: () => ref.invalidate(taskSiblingsProvider),
          ),
          data: (items) => items.isEmpty
              ? OmniEmptyState(
                  title: _q.isEmpty
                      ? 'Không có việc khác trong dự án.'
                      : 'Không có việc khớp “$_q”.',
                )
              : OmniGroupSection(
                  dividerIndent: 16,
                  children: [
                    for (final t in items)
                      OmniGroupRow(
                        key: ValueKey('depends-${t.id}'),
                        title: t.title,
                        value: widget.statusName(t.status),
                        selected: _picked.contains(t.id),
                        chevron: false,
                        onTap: _busy
                            ? null
                            : () => setState(() {
                                _picked.contains(t.id)
                                    ? _picked.remove(t.id)
                                    : _picked.add(t.id);
                              }),
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}
