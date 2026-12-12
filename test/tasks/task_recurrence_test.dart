import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:omni_app/modules/tasks/domain/task_recurrence.dart';

/// Lặp lại giữ đủ khoá của API (Bán hàng Đợt 3): trước đây app chỉ đọc
/// `freq/interval/until`, lưu từ app xoá mất thứ trong tuần, ngày trong tháng
/// và bỏ lần lỡ đã đặt trên web mà máy chủ vẫn trả 200.
void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));

  test('parse giữ weekdays (xếp T2 → CN, bỏ trùng/ngoài 0..6), month_day, '
      'catch_up; toJson gửi lại đủ', () {
    final r = TaskRecurrence.parse({
      'freq': 'weekly',
      'interval': 1,
      'weekdays': [0, 4, 1, 4, 9],
      'catch_up': false,
    })!;
    expect(r.weekdays, [1, 4, 0]);
    expect(r.catchUp, isFalse);
    expect(r.toJson(), {
      'freq': 'weekly',
      'interval': 1,
      'weekdays': [1, 4, 0],
      'catch_up': false,
    });
    expect(r.summary, 'Thứ 2, Thứ 5, CN hằng tuần');

    final m = TaskRecurrence.parse({
      'freq': 'monthly',
      'month_day': 15,
      'until': '2026-12-31',
    })!;
    expect(m.toJson(), {
      'freq': 'monthly',
      'interval': 1,
      'until': '2026-12-31',
      'month_day': 15,
    });
    expect(m.summary, 'Ngày 15 hằng tháng, đến 31/12/2026');
  });

  test('ngày trong tháng ngoài 1..28 bị bỏ; thứ chỉ gửi khi hằng tuần', () {
    expect(
      TaskRecurrence.parse({'freq': 'monthly', 'month_day': 31})!.monthDay,
      isNull,
    );
    const daily = TaskRecurrence(freq: 'daily', weekdays: [1], monthDay: 3);
    expect(daily.toJson(), {'freq': 'daily', 'interval': 1});
    expect(daily.summary, 'Hằng ngày');
    const every2 = TaskRecurrence(freq: 'weekly', interval: 2, weekdays: [3]);
    expect(every2.summary, 'Mỗi 2 tuần · Thứ 4');
  });

  test(
    'firstOccurrence: thứ gần nhất / ngày trong tháng, đã qua thì tháng sau',
    () {
      final fri = DateTime(2026, 12, 11); // Thứ 6
      expect(
        firstOccurrence(
          const TaskRecurrence(freq: 'weekly', weekdays: [1]),
          fri,
        ),
        DateTime(2026, 12, 14),
      );
      expect(
        firstOccurrence(
          const TaskRecurrence(freq: 'monthly', monthDay: 5),
          fri,
        ),
        DateTime(2027, 1, 5),
      );
      expect(
        firstOccurrence(
          const TaskRecurrence(freq: 'monthly', monthDay: 20),
          fri,
        ),
        DateTime(2026, 12, 20),
      );
      expect(firstOccurrence(const TaskRecurrence(freq: 'daily'), fri), fri);
    },
  );
}
