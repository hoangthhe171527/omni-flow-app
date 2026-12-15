/// Tháng `YYYY-MM` của nhóm Báo cáo Công việc (Năng suất xưởng, Phân bổ).
/// Tiến độ (Tổng hợp việc · KPI điểm) và Mốc thưởng đã bỏ như web #323
/// (15/12/2026).
library;

/// Tháng theo giờ VN `YYYY-MM` của [day].
String ymOf(DateTime day) =>
    '${day.year.toString().padLeft(4, '0')}-'
    '${day.month.toString().padLeft(2, '0')}';

/// Dời `YYYY-MM` đi [delta] tháng.
String shiftYm(String ym, int delta) {
  final y = int.tryParse(ym.length >= 4 ? ym.substring(0, 4) : '') ?? 2000;
  final m = int.tryParse(ym.length >= 7 ? ym.substring(5, 7) : '') ?? 1;
  final total = y * 12 + (m - 1) + delta;
  return ymOf(DateTime(total ~/ 12, total % 12 + 1));
}

/// `2026-11` → `11/2026`.
String ymLabel(String ym) => ym.length < 7
    ? ym
    : '${int.tryParse(ym.substring(5, 7)) ?? ym.substring(5, 7)}/'
          '${ym.substring(0, 4)}';
