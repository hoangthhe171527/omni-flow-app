import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/error/app_exception.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../design/components/components.dart';
import '../../../tasks/domain/task.dart';
import '../../application/board_actions.dart';
import '../../domain/board_views.dart';
import 'calendar_view.dart' show boardDayTitle;

/// Sửa ngày bắt đầu và hạn của một việc (Dòng thời gian: chạm thanh / "Đặt
/// ngày"; web kéo thanh `onReschedule`). Lưu cả hai trong một lượt; bắt đầu
/// sau hạn thì báo dưới ô. Trả true khi đã lưu.
Future<bool> showScheduleSheet(
  BuildContext context, {
  required Task task,
}) async =>
    await showOmniSheet<bool>(
      context: context,
      builder: (_) => _ScheduleSheet(task: task),
    ) ??
    false;

class _ScheduleSheet extends ConsumerStatefulWidget {
  const _ScheduleSheet({required this.task});

  final Task task;

  @override
  ConsumerState<_ScheduleSheet> createState() => _ScheduleSheetState();
}

class _ScheduleSheetState extends ConsumerState<_ScheduleSheet> {
  late DateTime? _start = _local(widget.task.startDate);
  late DateTime? _due = _local(widget.task.dueDate);
  Map<String, List<String>> _errors = const {};
  bool _saving = false;

  /// Ngày lịch (giờ VN) dưới dạng ngày cục bộ 00:00 cho ô chọn ngày.
  static DateTime? _local(DateTime? v) {
    if (v == null) return null;
    final d = VnTime.day(v);
    return DateTime(d.year, d.month, d.day);
  }

  Future<DateTime?> _pick(DateTime? current, String help) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    return pickOmniDate(
      context: context,
      initialDate: current ?? today,
      firstDate: DateTime(today.year - 3),
      lastDate: DateTime(today.year + 5),
      helpText: help,
    );
  }

  Future<void> _save() async {
    final s = _start, d = _due;
    if (s != null && d != null && s.isAfter(d)) {
      setState(
        () => _errors = {
          'start_date': const ['Ngày bắt đầu phải trước hoặc bằng hạn.'],
        },
      );
      return;
    }
    setState(() {
      _saving = true;
      _errors = const {};
    });
    final navigator = Navigator.of(context);
    try {
      await ref
          .read(boardActionsProvider)
          .setSchedule(widget.task, start: s, due: d);
      navigator.pop(true);
    } on ValidationException catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _errors = e.errors.isEmpty
              ? {
                  'due_date': [e.message],
                }
              : e.errors;
        });
      }
    } on AppException catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        showOmniToast(context, e.message);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    String label(DateTime? d) => d == null ? 'Chưa đặt' : boardDayTitle(d);

    return OmniSheetBody(
      semanticsLabel: 'Thời gian',
      header: OmniSheetHeader(
        title: 'Thời gian',
        subtitle: boardTitle(widget.task),
      ),
      footer: FilledButton(
        key: const Key('schedule-save'),
        onPressed: _saving ? null : _save,
        child: const Text('Lưu'),
      ),
      children: [
        OmniGroupSection(
          dividerIndent: 16,
          children: [
            OmniGroupRow(
              key: const Key('schedule-start'),
              title: 'Bắt đầu',
              value: label(_start),
              error: _errors['start_date']?.firstOrNull,
              chevron: true,
              onTap: () async {
                final v = await _pick(_start, 'Bắt đầu');
                if (v != null && mounted) setState(() => _start = v);
              },
            ),
            OmniGroupRow(
              key: const Key('schedule-due'),
              title: 'Hạn chót',
              value: label(_due),
              error: _errors['due_date']?.firstOrNull,
              chevron: true,
              onTap: () async {
                final v = await _pick(_due, 'Hạn chót');
                if (v != null && mounted) setState(() => _due = v);
              },
            ),
          ],
        ),
        if (_start != null || _due != null)
          OmniGroupSection(
            children: [
              OmniGroupRow(
                key: const Key('schedule-clear'),
                title: 'Bỏ đặt lịch',
                destructive: true,
                onTap: () => setState(() {
                  _start = null;
                  _due = null;
                }),
              ),
            ],
          ),
      ],
    );
  }
}
