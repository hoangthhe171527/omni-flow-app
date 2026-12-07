import '../../../core/utils/formatters.dart';
import 'ymd.dart';

/// Kiểu lặp của một việc (`recurrence.freq` — `UpdateTaskRequest`
/// `in:daily,weekly,monthly`). Nhãn như web (`tasks.json` `detail.recur*`).
const taskRecurrenceFreqs = <String, String>{
  'daily': 'Hàng ngày',
  'weekly': 'Hàng tuần',
  'monthly': 'Hàng tháng',
};

/// Đơn vị của "Mỗi N …" theo kiểu lặp.
const _unit = <String, String>{
  'daily': 'ngày',
  'weekly': 'tuần',
  'monthly': 'tháng',
};

/// Trần "mỗi N" của API (`recurrence.interval` `min:1 max:365`).
const kRecurrenceMaxInterval = 365;

/// Lặp lại của việc (`recurrence`): kiểu, mỗi N, đến ngày (tuỳ chọn). Việc
/// xong thì server tạo việc kế tiếp (`TaskRecurrenceService`).
class TaskRecurrence {
  const TaskRecurrence({required this.freq, this.interval = 1, this.until});

  /// `{freq, interval, until}` như web `mappers.ts`: kiểu lạ / thiếu = không
  /// lặp; `interval` thiếu hoặc < 1 = 1.
  static TaskRecurrence? parse(Object? raw) {
    if (raw is! Map) return null;
    final freq = raw['freq'];
    if (freq is! String || !taskRecurrenceFreqs.containsKey(freq)) return null;
    final n = raw['interval'];
    final interval = n is num ? n.toInt() : int.tryParse('$n') ?? 1;
    final until = raw['until'];

    return TaskRecurrence(
      freq: freq,
      interval: interval < 1 ? 1 : interval,
      until: until is String && until.isNotEmpty
          ? DateUtilsX.parse(until)
          : null,
    );
  }

  final String freq;
  final int interval;
  final DateTime? until;

  /// Thân `PUT /tasks/{id}` `{recurrence: …}`. Không lặp gửi mảng rỗng như
  /// web (`detail-fields.tsx`): `UpdateTaskDTO` lọc null nên null không xoá.
  Map<String, Object?> toJson() => {
    'freq': freq,
    'interval': interval,
    if (until case final u?) 'until': ymd(u),
  };

  /// "Hàng tuần", "Mỗi 2 tuần", kèm "đến 31/12/2026" khi có ngày dừng.
  String get summary {
    final every = interval <= 1
        ? taskRecurrenceFreqs[freq]!
        : 'Mỗi $interval ${_unit[freq]}';
    final end = until;

    return end == null ? every : '$every, đến ${Formatters.date(end)}';
  }

  /// Đơn vị cho ô "Mỗi N …".
  String get unit => _unit[freq]!;
}
