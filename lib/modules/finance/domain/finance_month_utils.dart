import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/utils/formatters.dart';
import '../../../design/tokens/tokens.dart';

/// Tiện ích tháng `YYYY-MM` / `MM/YYYY` và ngày `YYYY-MM-DD` / `DD/MM`.
abstract final class FinanceMonthUtils {
  /// Định dạng số nguyên kiểu `vi-VN` không kèm hậu tố `đ` (vd `12.000.000`, `-500.000`).
  /// Giữ nguyên dấu âm cho khoản hoàn tiền / chiết khấu nhập từ Excel (API Ruling 18).
  static String formatNumber(num? value) {
    final rounded = (value ?? 0).round();
    if (rounded == 0) return '0';
    final s = Formatters.vnd(rounded.abs());
    final clean = s.endsWith('đ') ? s.substring(0, s.length - 1) : s;
    return rounded < 0 ? '-$clean' : clean;
  }

  /// Tiền đủ số liền `đ` như `Formatters.vnd`: `12.000.000đ` (hoặc
  /// `-500.000đ`). Tên giữ lại cho các chỗ gọi cũ.
  static String formatVndSpace(num? value) => '${formatNumber(value)}đ';

  static String formatByteSize(int? bytes) {
    if (bytes == null || bytes <= 0) return '';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).round()} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  /// Định dạng mốc giờ ISO từ API sang giờ VN (`DD/MM HH:mm`), hoặc giữ nguyên nếu đã định dạng sẵn.
  static String formatServerTimestamp(String? raw, {String fallback = ''}) {
    if (raw == null || raw.trim().isEmpty) return fallback;
    final trimmed = raw.trim();
    final parsed = DateTime.tryParse(trimmed);
    if (parsed != null) {
      final vn = VnTime.of(parsed);
      final d = vn.day.toString().padLeft(2, '0');
      final m = vn.month.toString().padLeft(2, '0');
      final hh = vn.hour.toString().padLeft(2, '0');
      final mm = vn.minute.toString().padLeft(2, '0');
      return '$d/$m $hh:$mm';
    }
    return trimmed;
  }

  /// Trích khoá sắp xếp `YYYY-MM-DD HH:mm:ss` theo giờ VN cho `created_at`.
  static String createdSortKey({
    String? rawCreatedAt,
    required String displayCreatedAt,
    required String fallbackSpentOn,
    required String month,
  }) {
    if (rawCreatedAt != null && rawCreatedAt.trim().isNotEmpty) {
      final parsed = DateTime.tryParse(rawCreatedAt.trim());
      if (parsed != null) {
        final vn = VnTime.of(parsed);
        final y = vn.year.toString().padLeft(4, '0');
        final m = vn.month.toString().padLeft(2, '0');
        final d = vn.day.toString().padLeft(2, '0');
        final hh = vn.hour.toString().padLeft(2, '0');
        final mm = vn.minute.toString().padLeft(2, '0');
        final ss = vn.second.toString().padLeft(2, '0');
        return '$y-$m-$d $hh:$mm:$ss';
      }
    }
    final parts = displayCreatedAt.trim().split(RegExp(r'\s+'));
    final dm = parts.isNotEmpty && parts.first.isNotEmpty
        ? parts.first
        : shortDayMonth(fallbackSpentOn);
    final hm = parts.length > 1 ? parts.last : '00:00';
    final isoDate = toIsoDate(dm, month);
    return '$isoDate $hm:00';
  }

  /// Ngày `YYYY-MM-DD` theo giờ VN của thời điểm nhập `created_at`.
  static String createdDayIso({
    String? rawCreatedAt,
    required String displayCreatedAt,
    required String fallbackSpentOn,
    required String month,
  }) {
    if (rawCreatedAt != null && rawCreatedAt.trim().isNotEmpty) {
      final parsed = DateTime.tryParse(rawCreatedAt.trim());
      if (parsed != null) {
        return formatIsoDate(VnTime.day(parsed));
      }
    }
    final dm = displayCreatedAt.trim().split(RegExp(r'\s+')).first;
    if (dm.isNotEmpty) {
      return toIsoDate(dm, month);
    }
    return fallbackSpentOn;
  }

  static String currentVnMonth([DateTime? clock]) {
    final now = VnTime.now(clock);
    return '${now.year}-${now.month.toString().padLeft(2, '0')}';
  }

  /// 3 tháng mặc định trên thanh chọn nhanh `[M-2, M-1, M]` theo giờ VN.
  static List<String> recentThreeMonths([DateTime? clock]) {
    final cur = currentVnMonth(clock);
    return [shiftMonth(cur, -2), shiftMonth(cur, -1), cur];
  }

  /// Danh sách tháng trong menu chọn kỳ (tháng kế tiếp + 12 tháng gần nhất + `activeMonth` nếu nằm ngoài).
  static List<String> pickerMonths({
    String? activeMonth,
    DateTime? clock,
    int pastMonths = 11,
  }) {
    final cur = currentVnMonth(clock);
    final next = shiftMonth(cur, 1);
    final list = <String>[
      next,
      cur,
      for (var i = 1; i <= pastMonths; i++) shiftMonth(cur, -i),
    ];
    if (activeMonth != null && activeMonth.isNotEmpty) {
      final normalized = toYearMonth(activeMonth, clock);
      if (!list.contains(normalized)) {
        list.add(normalized);
        list.sort((a, b) => b.compareTo(a));
      }
    }
    return list;
  }

  /// Chuẩn hoá chuỗi tháng bất kỳ (`11/2026` hoặc `2026-11`) về `YYYY-MM`.
  static String toYearMonth(String raw, [DateTime? clock]) {
    final trimmed = raw.trim();
    final fallbackYear = VnTime.now(clock).year;
    if (trimmed.contains('/')) {
      final parts = trimmed.split('/');
      if (parts.length == 2) {
        final m = (int.tryParse(parts[0]) ?? 1)
            .clamp(1, 12)
            .toString()
            .padLeft(2, '0');
        final y = (int.tryParse(parts[1]) ?? fallbackYear).toString().padLeft(
          4,
          '0',
        );
        return '$y-$m';
      }
    }
    if (trimmed.contains('-')) {
      final parts = trimmed.split('-');
      if (parts.length >= 2) {
        final y = (int.tryParse(parts[0]) ?? fallbackYear).toString().padLeft(
          4,
          '0',
        );
        final m = (int.tryParse(parts[1]) ?? 1)
            .clamp(1, 12)
            .toString()
            .padLeft(2, '0');
        return '$y-$m';
      }
    }
    return currentVnMonth(clock);
  }

  /// `2026-11` → `11/2026`.
  static String formatMonthSlash(String ymOrSlash) {
    final ym = toYearMonth(ymOrSlash);
    final m = monthNumberOf(ym).toString().padLeft(2, '0');
    final y = yearOf(ym);
    return '$m/$y';
  }

  /// `2026-11` → `Tháng 11/2026`.
  static String formatMonthFull(String ymOrSlash) {
    final ym = toYearMonth(ymOrSlash);
    return 'Tháng ${monthNumberOf(ym)}/${yearOf(ym)}';
  }

  /// `2026-11` → `Tháng 11`.
  static String formatMonthShort(String ymOrSlash) {
    final ym = toYearMonth(ymOrSlash);
    return 'Tháng ${monthNumberOf(ym)}';
  }

  static int yearOf(String ymOrSlash) {
    final ym = toYearMonth(ymOrSlash);
    final parts = ym.split('-');
    return parts.isNotEmpty
        ? (int.tryParse(parts[0]) ?? VnTime.now().year)
        : VnTime.now().year;
  }

  static int monthNumberOf(String ymOrSlash) {
    final ym = toYearMonth(ymOrSlash);
    final parts = ym.split('-');
    return parts.length > 1 ? (int.tryParse(parts[1]) ?? 1) : 1;
  }

  /// Dời `YYYY-MM` đi `deltaMonths` tháng (âm = lùi, dương = tiến).
  static String shiftMonth(String ymOrSlash, int deltaMonths) {
    final ym = toYearMonth(ymOrSlash);
    final y = yearOf(ym);
    final m = monthNumberOf(ym);
    final total = y * 12 + (m - 1) + deltaMonths;
    final nextYear = (total / 12).floor();
    final nextMonth0 = total - nextYear * 12;
    return '$nextYear-${(nextMonth0 + 1).toString().padLeft(2, '0')}';
  }

  /// Dời ngày `YYYY-MM-DD` sang tháng `targetYm` và kẹp ngày cuối tháng hợp lệ (vd 31/01 -> 28/02).
  static String shiftDateToMonth(String ymd, String targetYm) {
    final ym = toYearMonth(targetYm);
    final dt = parseIsoDate(ymd, fallbackMonth: ym);
    final maxDay = DateTime.utc(yearOf(ym), monthNumberOf(ym) + 1, 0).day;
    final clampedDay = math.min(dt.day, maxDay).toString().padLeft(2, '0');
    return '$ym-$clampedDay';
  }

  static String todayIso([DateTime? clock]) {
    final today = VnTime.today(clock);
    return formatIsoDate(today);
  }

  /// Kẹp `paid_on <= today` theo giờ VN (API `SaveExpense::checkedPayments` cấm ngày trả tương lai).
  static String clampPaidOn(String candidateIso, [DateTime? clock]) {
    final today = todayIso(clock);
    if (candidateIso.trim().isEmpty) return today;
    return candidateIso.compareTo(today) <= 0 ? candidateIso : today;
  }

  static String formatIsoDate(DateTime date) {
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  static DateTime parseIsoDate(String ymd, {String? fallbackMonth}) {
    final trimmed = ymd.trim();
    final fallbackYr = fallbackMonth != null
        ? yearOf(fallbackMonth)
        : VnTime.now().year;
    if (trimmed.contains('-') && trimmed.length >= 10) {
      final parts = trimmed.split('-');
      final y = int.tryParse(parts[0]) ?? fallbackYr;
      final m = int.tryParse(parts[1]) ?? 1;
      final d =
          int.tryParse(parts[2].substring(0, math.min(2, parts[2].length))) ??
          1;
      return DateTime(y, m, d);
    }
    if (trimmed.contains('/')) {
      final parts = trimmed.split('/');
      if (parts.length >= 2) {
        final d = int.tryParse(parts[0]) ?? 1;
        final m = int.tryParse(parts[1]) ?? 1;
        final y = parts.length >= 3
            ? (int.tryParse(parts[2]) ?? fallbackYr)
            : fallbackYr;
        return DateTime(y, m, d);
      }
    }
    return DateTime.tryParse(trimmed) ?? VnTime.today();
  }

  /// Chuẩn hoá `02/11` + `2026-11` → `2026-11-02`.
  static String toIsoDate(String dayOrIso, String monthYm) {
    final trimmed = dayOrIso.trim();
    if (trimmed.contains('-') && trimmed.length >= 10) {
      return trimmed.substring(0, 10);
    }
    final ym = toYearMonth(monthYm);
    final y = yearOf(ym).toString().padLeft(4, '0');
    if (trimmed.contains('/')) {
      final parts = trimmed.split('/');
      final mInt = parts.length > 1
          ? (int.tryParse(parts[1]) ?? monthNumberOf(ym)).clamp(1, 12)
          : monthNumberOf(ym);
      final maxDay = DateTime.utc(int.parse(y), mInt + 1, 0).day;
      final dInt = (int.tryParse(parts[0]) ?? 1).clamp(1, maxDay);
      return '$y-${mInt.toString().padLeft(2, '0')}-${dInt.toString().padLeft(2, '0')}';
    }
    return '$ym-01';
  }

  /// `2026-11-02` → `02/11`.
  static String shortDayMonth(String ymd) {
    final trimmed = ymd.trim();
    if (trimmed.length >= 10 && trimmed.contains('-')) {
      return '${trimmed.substring(8, 10)}/${trimmed.substring(5, 7)}';
    }
    if (trimmed.contains('/')) {
      final parts = trimmed.split('/');
      if (parts.length >= 2) {
        return '${parts[0].padLeft(2, '0')}/${parts[1].padLeft(2, '0')}';
      }
    }
    return trimmed;
  }

  /// `2026-11-02` → `02/11/2026`.
  static String fullDayMonthYear(String ymd, {String? fallbackMonth}) {
    final dt = parseIsoDate(ymd, fallbackMonth: fallbackMonth);
    final d = dt.day.toString().padLeft(2, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final y = dt.year.toString().padLeft(4, '0');
    return '$d/$m/$y';
  }

  /// Ngày cuối tháng `YYYY-MM-DD`.
  static String lastDayOfMonth(String ymOrSlash) {
    final ym = toYearMonth(ymOrSlash);
    final y = yearOf(ym);
    final m = monthNumberOf(ym);
    final lastDay = DateTime.utc(y, m + 1, 0).day;
    return '$ym-${lastDay.toString().padLeft(2, '0')}';
  }

  /// Ngày mặc định trong tháng khớp logic Web (`defaultSpentOn`):
  /// - Tháng hiện tại (giờ VN): hôm nay
  /// - Tháng quá khứ: ngày cuối tháng đó
  /// - Tháng tương lai: ngày 01 của tháng đó
  static String defaultSpentOnForMonth(String ymOrSlash, [DateTime? clock]) {
    final ym = toYearMonth(ymOrSlash, clock);
    final current = currentVnMonth(clock);
    if (ym == current) return todayIso(clock);
    if (ym.compareTo(current) < 0) return lastDayOfMonth(ym);
    return '$ym-01';
  }

  /// Nhãn tiêu đề ngày trên danh sách: `Hôm nay · DD/MM/YYYY`, `Hôm qua · DD/MM/YYYY` hoặc `DD/MM/YYYY`.
  static String dayHeaderLabel(
    String ymd, {
    String? activeMonth,
    DateTime? clock,
  }) {
    final iso = toIsoDate(ymd, activeMonth ?? currentVnMonth(clock));
    final full = fullDayMonthYear(iso, fallbackMonth: activeMonth);
    final today = todayIso(clock);
    if (iso == today) {
      return 'Hôm nay · $full';
    }
    final yesterday = formatIsoDate(
      VnTime.today(clock).subtract(const Duration(days: 1)),
    );
    if (iso == yesterday) {
      return 'Hôm qua · $full';
    }
    return full;
  }

  /// Danh sách các ngày gợi ý nhanh trong popover chọn ngày của tháng `ym`.
  static List<({String isoDate, String label})> quickDatesForMonth(
    String ymOrSlash, [
    DateTime? clock,
  ]) {
    final ym = toYearMonth(ymOrSlash, clock);
    final y = yearOf(ym);
    final m = monthNumberOf(ym).toString().padLeft(2, '0');
    final today = todayIso(clock);
    final defaultIso = defaultSpentOnForMonth(ym, clock);
    final defaultDm = shortDayMonth(defaultIso);
    final lastDm = shortDayMonth(lastDayOfMonth(ym));
    final candidates = <String>[
      defaultDm,
      '01/$m',
      '05/$m',
      '10/$m',
      '15/$m',
      '20/$m',
      '25/$m',
      lastDm,
    ];
    final seen = <String>{};
    final result = <({String isoDate, String label})>[];
    for (final dm in candidates) {
      if (!seen.add(dm)) continue;
      final iso = toIsoDate(dm, ym);
      final isToday = iso == today;
      result.add((isoDate: iso, label: '${isToday ? 'Hôm nay · ' : ''}$dm/$y'));
    }
    return result;
  }

  static String adaptTitleToMonth(
    String title, {
    required String fromMonth,
    required String toMonth,
  }) {
    final fromNum = monthNumberOf(fromMonth);
    final toNum = monthNumberOf(toMonth);
    if (fromNum == toNum) return title;
    var updated = title.replaceAllMapped(
      RegExp('tháng\\s*0?$fromNum(?!\\d)', caseSensitive: false),
      (match) {
        final raw = match.group(0) ?? 'tháng $toNum';
        final startsUpper = raw.startsWith('T');
        return '${startsUpper ? 'Tháng' : 'tháng'} $toNum';
      },
    );
    updated = updated.replaceAllMapped(
      RegExp('\\bT0?$fromNum\\b'),
      (_) => 'T$toNum',
    );
    return updated;
  }

  static String normalizeRecurringBaseTitle(String title) {
    return title
        .replaceAll(
          RegExp(
            r'\s*(?:tháng\s*\d{1,2}(?:\/\d{4})?|T\d{1,2})\s*$',
            caseSensitive: false,
          ),
          '',
        )
        .trim();
  }

  static Color parseHexColor(
    String? hex, {
    Color fallback = OmniColors.primary,
  }) {
    if (hex == null || hex.trim().isEmpty) return fallback;
    final cleaned = hex.trim().replaceFirst('#', '');
    if (cleaned.length == 6) {
      final val = int.tryParse('FF$cleaned', radix: 16);
      if (val != null) return Color(val);
    } else if (cleaned.length == 8) {
      final val = int.tryParse(cleaned, radix: 16);
      if (val != null) return Color(val);
    }
    return fallback;
  }
}
