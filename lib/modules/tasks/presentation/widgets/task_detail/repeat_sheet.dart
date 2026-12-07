import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../core/error/app_exception.dart';
import '../../../../../core/utils/formatters.dart';
import '../../../../../design/components/components.dart';
import '../../../../../design/tokens/tokens.dart';
import '../../../domain/task_recurrence.dart';

/// Ghi lặp lại; ném [AppException] thì sheet ở lại và báo lỗi.
typedef RecurrenceSave = Future<void> Function(TaskRecurrence? recurrence);

/// Sheet "Lặp lại" (artifact viec-lap-lai; web `detail-fields.tsx`): bốn kiểu
/// Không lặp · Hàng ngày · Hàng tuần · Hàng tháng; có lặp thì "Mỗi N …" và
/// "Đến ngày" (tuỳ chọn). Lưu → `PUT /tasks/{id} {recurrence}`; 422 hiện dưới
/// đúng ô (`recurrence.interval`, `recurrence.until`).
Future<void> showRepeatSheet(
  BuildContext context, {
  required TaskRecurrence? current,
  required RecurrenceSave onSave,
}) => showOmniSheet<void>(
  context: context,
  builder: (_) => _RepeatSheet(current: current, onSave: onSave),
);

class _RepeatSheet extends StatefulWidget {
  const _RepeatSheet({required this.current, required this.onSave});

  final TaskRecurrence? current;
  final RecurrenceSave onSave;

  @override
  State<_RepeatSheet> createState() => _RepeatSheetState();
}

class _RepeatSheetState extends State<_RepeatSheet> {
  static const _freqs = [null, 'daily', 'weekly', 'monthly'];

  late String? _freq = widget.current?.freq;
  late int _interval = widget.current?.interval ?? 1;
  late DateTime? _until = widget.current?.until;
  bool _busy = false;
  Map<String, String> _errors = const {};
  String? _error;

  TaskRecurrence? get _value => _freq == null
      ? null
      : TaskRecurrence(freq: _freq!, interval: _interval, until: _until);

  Future<void> _pickUntil() async {
    final today = DateUtils.dateOnly(DateTime.now());
    final initial = _until ?? today.add(const Duration(days: 30));
    final picked = await pickOmniDate(
      context: context,
      initialDate: initial.isBefore(today) ? today : initial,
      firstDate: today,
      lastDate: DateTime(today.year + 5, 12, 31),
    );
    if (picked != null && mounted) setState(() => _until = picked);
  }

  Future<void> _save() async {
    if (_busy) return;
    final navigator = Navigator.of(context);
    setState(() {
      _busy = true;
      _errors = const {};
      _error = null;
    });
    try {
      await widget.onSave(_value);
      navigator.pop();
    } on ValidationException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _errors = {
          for (final k in const ['recurrence.interval', 'recurrence.until'])
            k: ?e.firstFor(k),
        };
        _error = _errors.isEmpty ? e.message : null;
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
    final value = _value;

    return OmniSheetBody(
      semanticsLabel: 'Lặp lại',
      header: const OmniSheetHeader(title: 'Lặp lại'),
      footer: FilledButton(
        key: const Key('repeat-save'),
        onPressed: _busy ? null : _save,
        child: Text(_busy ? 'Đang lưu…' : 'Lưu'),
      ),
      children: [
        OmniSegmented(
          key: const Key('repeat-freq'),
          labels: [
            'Không lặp',
            for (final f in _freqs.skip(1)) taskRecurrenceFreqs[f]!,
          ],
          index: _freqs.indexOf(_freq),
          onChanged: (i) => setState(() => _freq = _freqs[i]),
        ),
        if (value != null)
          OmniGroupSection(
            children: [
              OmniGroupRow(
                key: const Key('repeat-interval'),
                title: 'Mỗi',
                icon: LucideIcons.repeat,
                chevron: false,
                error: _errors['recurrence.interval'],
                trailing: OmniStepper(
                  value: _interval,
                  min: 1,
                  max: kRecurrenceMaxInterval,
                  suffix: ' ${value.unit}',
                  decrementLabel: 'Bớt 1 ${value.unit}',
                  incrementLabel: 'Thêm 1 ${value.unit}',
                  onChanged: _busy
                      ? null
                      : (n) => setState(() => _interval = n),
                ),
              ),
              OmniGroupRow(
                key: const Key('repeat-until'),
                title: 'Đến ngày',
                icon: LucideIcons.calendarX2,
                value: _until == null
                    ? 'Không giới hạn'
                    : Formatters.date(_until),
                error: _errors['recurrence.until'],
                onTap: _busy ? null : _pickUntil,
                trailing: _until == null
                    ? null
                    : IconButton(
                        tooltip: 'Bỏ ngày dừng',
                        onPressed: _busy
                            ? null
                            : () => setState(() => _until = null),
                        style: IconButton.styleFrom(
                          minimumSize: const Size(44, 44),
                        ),
                        icon: Icon(
                          LucideIcons.x,
                          size: OmniIconSize.md,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
              ),
            ],
          ),
        if (_error case final e?)
          Text(
            e,
            key: const Key('repeat-error'),
            style: OmniType.bodySm.copyWith(color: scheme.error),
          ),
      ],
    );
  }
}
