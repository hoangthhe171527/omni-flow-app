import '../../../core/utils/formatters.dart';
import 'ymd.dart';

/// Kiểu lặp của một việc (`recurrence.freq` — `UpdateTaskRequest`
/// `in:daily,weekly,monthly`). Nhãn "Hằng …" như web (`tasks.json`
/// `personalTodo.repeat.*`, Bán hàng Đợt 3).
const taskRecurrenceFreqs = <String, String>{
  'daily': 'Hằng ngày',
  'weekly': 'Hằng tuần',
  'monthly': 'Hằng tháng',
};

/// Đơn vị của "Mỗi N …" theo kiểu lặp.
const _unit = <String, String>{
  'daily': 'ngày',
  'weekly': 'tuần',
  'monthly': 'tháng',
};

/// Trần "mỗi N" của API (`recurrence.interval` `min:1 max:365`).
const kRecurrenceMaxInterval = 365;

/// Ngày trong tháng của API (`recurrence.month_day` `min:1 max:28`).
const kRecurrenceMaxMonthDay = 28;

/// Thứ trong tuần theo số của API (`recurrence.weekdays`, 0 = CN … 6 = T7),
/// xếp T2 → CN như lịch Việt Nam.
const taskWeekdayOrder = [1, 2, 3, 4, 5, 6, 0];

/// Nhãn ngắn trên nút chọn (T2 … CN) và nhãn đầy đủ trong câu tóm tắt.
const taskWeekdayShort = {
  0: 'CN',
  1: 'T2',
  2: 'T3',
  3: 'T4',
  4: 'T5',
  5: 'T6',
  6: 'T7',
};
const taskWeekdayLong = {
  0: 'CN',
  1: 'Thứ 2',
  2: 'Thứ 3',
  3: 'Thứ 4',
  4: 'Thứ 5',
  5: 'Thứ 6',
  6: 'Thứ 7',
};

/// Lặp lại của việc (`recurrence`): kiểu, mỗi N, đến ngày (tuỳ chọn), các thứ
/// trong tuần (hằng tuần), ngày trong tháng (hằng tháng), bỏ lần lỡ. Việc xong
/// thì server tạo việc kế tiếp (`TaskRecurrenceService`).
///
/// Giữ đủ mọi khoá API trả về: trước Bán hàng Đợt 3 app chỉ đọc
/// `freq/interval/until`, nên lưu lặp lại từ app xoá mất các thứ đã chọn trên
/// web và cài đặt bỏ lần lỡ mà máy chủ vẫn trả 200.
class TaskRecurrence {
  const TaskRecurrence({
    required this.freq,
    this.interval = 1,
    this.until,
    this.weekdays = const [],
    this.monthDay,
    this.catchUp,
  });

  /// Như web `mappers.ts`: kiểu lạ / thiếu = không lặp; `interval` thiếu hoặc
  /// < 1 = 1; thứ ngoài 0..6 và ngày ngoài 1..28 bị bỏ.
  static TaskRecurrence? parse(Object? raw) {
    if (raw is! Map) return null;
    final freq = raw['freq'];
    if (freq is! String || !taskRecurrenceFreqs.containsKey(freq)) return null;
    final n = raw['interval'];
    final interval = n is num ? n.toInt() : int.tryParse('$n') ?? 1;
    final until = raw['until'];
    final days = raw['weekdays'];
    final md = raw['month_day'];
    final monthDay = md is num ? md.toInt() : int.tryParse('$md');
    final catchUp = raw['catch_up'];

    return TaskRecurrence(
      freq: freq,
      interval: interval < 1 ? 1 : interval,
      until: until is String && until.isNotEmpty
          ? DateUtilsX.parse(until)
          : null,
      weekdays: days is List
          ? normalizeWeekdays([
              for (final d in days)
                if (d is num) d.toInt(),
            ])
          : const [],
      monthDay:
          monthDay != null &&
              monthDay >= 1 &&
              monthDay <= kRecurrenceMaxMonthDay
          ? monthDay
          : null,
      catchUp: catchUp is bool ? catchUp : null,
    );
  }

  final String freq;
  final int interval;
  final DateTime? until;

  /// Các thứ làm việc (0 = CN … 6 = T7), xếp T2 → CN; chỉ dùng khi hằng tuần.
  /// Rỗng = theo thứ của hạn (như API).
  final List<int> weekdays;

  /// Ngày trong tháng (1–28); chỉ dùng khi hằng tháng. Null = theo ngày hạn.
  final int? monthDay;

  /// `false` = bỏ các lần đã lỡ; null = API mặc định. App không sửa khoá này,
  /// chỉ giữ nguyên khi ghi lại.
  final bool? catchUp;

  bool get isWeekly => freq == 'weekly';
  bool get isMonthly => freq == 'monthly';

  /// Thân `PUT /tasks/{id}` `{recurrence: …}`. Không lặp gửi mảng rỗng như
  /// web (`detail-fields.tsx`): `UpdateTaskDTO` lọc null nên null không xoá.
  /// Thứ / ngày trong tháng chỉ gửi theo đúng kiểu lặp.
  Map<String, Object?> toJson() => {
    'freq': freq,
    'interval': interval,
    if (until case final u?) 'until': ymd(u),
    if (isWeekly && weekdays.isNotEmpty) 'weekdays': weekdays,
    if (isMonthly && monthDay != null) 'month_day': monthDay,
    if (catchUp != null) 'catch_up': catchUp,
  };

  /// "Hằng tuần", "Thứ 2, Thứ 5 hằng tuần", "Ngày 15 hằng tháng", "Mỗi 2
  /// tuần · Thứ 2", kèm ", đến 31/12/2026" khi có ngày dừng.
  String get summary {
    final days = isWeekly && weekdays.isNotEmpty
        ? weekdays.map((d) => taskWeekdayLong[d]!).join(', ')
        : null;
    final day = isMonthly && monthDay != null ? 'Ngày $monthDay' : null;
    final what = days ?? day;
    final String every;
    if (interval <= 1) {
      final base = taskRecurrenceFreqs[freq]!;
      every = what == null ? base : '$what ${base.toLowerCase()}';
    } else {
      final base = 'Mỗi $interval ${_unit[freq]}';
      every = what == null ? base : '$base · $what';
    }
    final end = until;

    return end == null ? every : '$every, đến ${Formatters.date(end)}';
  }

  /// Đơn vị cho ô "Mỗi N …".
  String get unit => _unit[freq]!;

  TaskRecurrence copyWith({
    String? freq,
    int? interval,
    DateTime? Function()? until,
    List<int>? weekdays,
    int? Function()? monthDay,
  }) => TaskRecurrence(
    freq: freq ?? this.freq,
    interval: interval ?? this.interval,
    until: until != null ? until() : this.until,
    weekdays: weekdays ?? this.weekdays,
    monthDay: monthDay != null ? monthDay() : this.monthDay,
    catchUp: catchUp,
  );
}

/// Ngày đầu tiên ≥ [from] khớp kiểu lặp — hạn của lần đầu khi tạo việc lặp
/// chưa có hạn (web `firstOccurrence`): hằng ngày = [from]; hằng tuần = thứ
/// chọn gần nhất (không chọn thứ = [from]); hằng tháng = ngày [monthDay] của
/// tháng này, đã qua thì tháng sau.
DateTime firstOccurrence(TaskRecurrence r, DateTime from) {
  final base = DateTime(from.year, from.month, from.day);
  if (r.isWeekly && r.weekdays.isNotEmpty) {
    for (var i = 0; i < 7; i++) {
      final d = base.add(Duration(days: i));
      if (r.weekdays.contains(d.weekday % 7)) return d;
    }
  }
  if (r.isMonthly) {
    final md = r.monthDay ?? base.day;
    final same = DateTime(base.year, base.month, md);
    return same.isBefore(base) ? DateTime(base.year, base.month + 1, md) : same;
  }
  return base;
}

/// Bỏ trùng + số ngoài 0..6, xếp T2 → CN.
List<int> normalizeWeekdays(Iterable<int> days) {
  final set = {
    for (final d in days)
      if (d >= 0 && d <= 6) d,
  };
  return [
    for (final d in taskWeekdayOrder)
      if (set.contains(d)) d,
  ];
}
