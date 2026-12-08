import '../../../core/utils/json.dart';

/// Một mốc thưởng: bao nhiêu việc xong thì được bao nhiêu tiền.
class BonusTier {
  const BonusTier({required this.count, required this.bonus});

  final int count;

  /// ĐỒNG đủ số (D3 07/12/2026: `tiers_vnd` / `bonus_vnd` của `GET
  /// /tasks/kpi`), không phải triệu.
  final int bonus;
}

/// Số đồng từ trường CŨ (`tiers`, `reached_bonus`, `next_tier.bonus`) của API
/// chưa có `*_vnd`: API trả số triệu khi tròn triệu, nguyên số đồng khi lẻ
/// (`BonusTiers::legacyAmount`) — dưới 1000 là triệu, từ 1000 là đồng.
int legacyBonusToVnd(num value) {
  final n = value.toInt();
  return n >= 1000 ? n : n * 1000000;
}

int _vndOf(Map<String, dynamic> json, String vndKey, String legacyKey) {
  final vnd = json[vndKey];
  if (vnd is num) return vnd.toInt();
  final legacy = json[legacyKey];
  return legacy is num ? legacyBonusToVnd(legacy) : 0;
}

/// Mốc kế tiếp, kèm khoảng cách còn lại.
class NextTier extends BonusTier {
  const NextTier({
    required super.count,
    required super.bonus,
    required this.remaining,
  });

  final int remaining;
}

/// "Tháng này xong bao nhiêu cây, còn bao xa tới mốc thưởng."
///
/// §B4 của `TNP_PIANO_WORKSHOP_FLOW.md`: con số này thay hoàn toàn việc đếm
/// tay trên Zalo, và cuối tháng chủ xưởng đọc nó để trao thưởng.
///
/// Một lỗi ở đây không hiện ra thành màn trắng. Nó hiện ra thành một con số
/// sai, trông y hệt một con số đúng — nên mọi trường đều có mặc định an toàn
/// và mọi phép chia đều canh mẫu số.
class WorkshopKpi {
  const WorkshopKpi({
    required this.delivered,
    required this.reachedBonus,
    required this.daysLeft,
    required this.tiers,
    required this.isConfigured,
    this.rework = 0,
    this.nextTier,
  });

  factory WorkshopKpi.fromJson(Map<String, dynamic> json) {
    final next = json.child('next_tier');

    // D3: bảng ĐỒNG `tiers_vnd`; API cũ chưa có thì đổi bảng triệu `tiers`.
    final inVnd = json['tiers_vnd'] is Map;
    int bonusOf(Object? v) => v is! num
        ? 0
        : inVnd
        ? v.toInt()
        : legacyBonusToVnd(v);
    final tiers =
        json
            .child(inVnd ? 'tiers_vnd' : 'tiers')
            .entries
            .map(
              (e) => BonusTier(
                count: int.tryParse(e.key) ?? 0,
                bonus: bonusOf(e.value),
              ),
            )
            .where((t) => t.count > 0)
            .toList()
          // JSON object không đảm bảo thứ tự khoá, và một bảng mốc hiện lộn
          // xộn đọc như dữ liệu hỏng.
          ..sort((a, b) => a.count.compareTo(b.count));

    return WorkshopKpi(
      delivered: json.intOr('delivered'),
      reachedBonus: _vndOf(json, 'reached_bonus_vnd', 'reached_bonus'),
      daysLeft: json.intOr('days_left'),
      tiers: tiers,
      // Rỗng nghĩa là chưa dự án nào đánh dấu cột đích, và `delivered` sẽ
      // luôn là 0. Một số 0 vì chưa cấu hình trông y hệt một số 0 vì chưa làm
      // được cây nào — widget phải nói ra là cái nào.
      isConfigured: json.strList('counting_sections').isNotEmpty,
      rework: json.intOr('rework'),
      nextTier: next.isEmpty
          ? null
          : NextTier(
              count: next.intOr('count'),
              bonus: _vndOf(next, 'bonus_vnd', 'bonus'),
              remaining: next.intOr('remaining'),
            ),
    );
  }

  final int delivered;

  /// Tiền thưởng (đồng) của mốc CAO NHẤT đã đạt. 0 khi chưa tới mốc đầu.
  final int reachedBonus;

  final int daysLeft;
  final List<BonusTier> tiers;
  final NextTier? nextTier;

  /// Đã có dự án nào đánh dấu cột đích chưa.
  final bool isConfigured;

  /// Số LẦN công việc bị kéo lùi trong tháng (§B3).
  ///
  /// Đếm lần chứ không đếm cây: một cây trượt QC ba lần là ba lần cả xưởng
  /// làm lại. Không kèm tên ai — §3 và §7 nói rõ không dùng dữ liệu cá nhân
  /// làm căn cứ lương và không public xếp hạng cá nhân trong xưởng.
  final int rework;

  /// Đã vượt mốc cao nhất — tin tốt, không phải lỗi.
  bool get isAtTopTier => nextTier == null && tiers.isNotEmpty;

  /// Số cây cần xong mỗi ngày để kịp mốc kế tiếp.
  ///
  /// null khi không còn mốc nào, hoặc khi hết ngày: chia cho 0 cho ra Infinity,
  /// và Infinity in thẳng ra màn hình.
  double? get perDayNeeded {
    final next = nextTier;
    if (next == null || daysLeft <= 0) return null;

    return next.remaining / daysLeft;
  }

  /// 0.0–1.0 tới mốc kế tiếp. 1.0 khi đã vượt mốc cao nhất.
  double get progressToNext {
    final next = nextTier;
    if (next == null) return 1;
    if (next.count <= 0) return 0;

    return (delivered / next.count).clamp(0, 1);
  }
}
