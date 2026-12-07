import '../../../core/utils/formatters.dart';

/// Một mốc nhanh của "Nhắc việc": nhãn web (`tasks.json` `reminder.*`) và
/// thời điểm thật (UTC).
typedef ReminderPreset = ({String key, String label, DateTime at});

/// Nhãn mốc nhanh như web.
const _labels = <String, String>{
  'inHour': 'Sau 1 giờ',
  'thisAfternoon': 'Chiều nay',
  'tomorrowMorning': 'Sáng mai',
  'tomorrowAfternoon': 'Chiều mai',
  'nextWeek': 'Đầu tuần sau',
};

/// `CreateTaskReminderRequest`: `before:+366 days`.
const _maxAhead = Duration(days: 366);

/// [hour]:00 giờ VN của (ngày VN của [now] + [addDays]), trả về mốc UTC.
DateTime _vnAt(DateTime now, int addDays, int hour) {
  final vn = VnTime.now(now);
  return DateTime.utc(
    vn.year,
    vn.month,
    vn.day + addDays,
    hour,
  ).subtract(VnTime.offset);
}

/// Mốc nhanh theo giờ VN (UTC+7 cố định), chép `reminder-presets.ts` của web:
/// - Sau 1 giờ (bỏ giây);
/// - Chiều nay 17:00; còn dưới một phút (hoặc đã qua) thì thay bằng Chiều mai
///   17:00, đặt sau Sáng mai;
/// - Sáng mai 08:00;
/// - Đầu tuần sau: 08:00 thứ Hai tuần sau. Chủ nhật thì trùng Sáng mai → bỏ
///   Sáng mai, xếp các mục sau "Sau 1 giờ" theo giờ.
List<ReminderPreset> reminderPresets(DateTime now) {
  final utcNow = now.toUtc();
  final inHourMs =
      ((utcNow.millisecondsSinceEpoch +
              const Duration(hours: 1).inMilliseconds) ~/
          Duration.millisecondsPerMinute) *
      Duration.millisecondsPerMinute;
  final inHour = DateTime.fromMillisecondsSinceEpoch(inHourMs, isUtc: true);
  final today17 = _vnAt(utcNow, 0, 17);
  final tomorrowMorning = _vnAt(utcNow, 1, 8);
  // `weekday`: thứ Hai = 1 … Chủ nhật = 7 → số ngày tới thứ Hai sau.
  final dowMon0 = VnTime.now(utcNow).weekday - 1;
  final nextWeek = _vnAt(utcNow, 7 - dowMon0, 8);

  ReminderPreset p(String key, DateTime at) =>
      (key: key, label: _labels[key]!, at: at);

  final presets = <ReminderPreset>[p('inHour', inHour)];
  if (today17.difference(utcNow) >= const Duration(minutes: 1)) {
    presets
      ..add(p('thisAfternoon', today17))
      ..add(p('tomorrowMorning', tomorrowMorning));
  } else {
    presets
      ..add(p('tomorrowMorning', tomorrowMorning))
      ..add(p('tomorrowAfternoon', _vnAt(utcNow, 1, 17)));
  }
  presets.add(p('nextWeek', nextWeek));
  if (tomorrowMorning != nextWeek) return presets;

  final kept = presets.where((x) => x.key != 'tomorrowMorning').toList();
  final rest = kept.skip(1).toList()..sort((a, b) => a.at.compareTo(b.at));
  return [kept.first, ...rest];
}

/// Hợp lệ theo `CreateTaskReminderRequest`: sau [now] và trước [now] + 366
/// ngày.
bool isValidReminderTime(DateTime at, DateTime now) =>
    at.isAfter(now) && at.isBefore(now.add(_maxAhead));

/// Giờ VN [hour]:[minute] của ngày lịch [day] (ngày chọn trong lịch) → mốc
/// UTC. Không theo múi giờ máy (web `vnDateTime`).
DateTime vnDateTime(DateTime day, int hour, int minute) => DateTime.utc(
  day.year,
  day.month,
  day.day,
  hour,
  minute,
).subtract(VnTime.offset);
