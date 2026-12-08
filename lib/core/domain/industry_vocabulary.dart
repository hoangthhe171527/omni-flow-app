import 'package:flutter/foundation.dart';

import 'industry_catalogs.dart';

export 'industry_catalogs.dart';

/// Từ vựng ngành của công ty đang chọn (Gói ngành, Đợt 1 —
/// `omni-flow-docs/api/da-nganh/00-KE-HOACH.md`).
///
/// API trả kèm `GET /api/v1/apps`:
/// `industry: {pack, vocabulary: {unit, unit_cap, refurb, refurb_cap, …}}`.
/// Thiếu khoá / API cũ / giá trị rỗng → chữ của gói `piano`, tức đúng chữ app
/// viết cứng trước Đợt 1: công ty đang dùng thấy y như cũ. Khoá lạ (đợt sau)
/// được giữ nguyên để đọc qua `[]`.
///
/// Đợt 2 thêm `industry.catalogs` (chặng lô, loại phiếu dịch vụ) → [catalogs];
/// vắng thì [IndustryCatalogs.empty] và module dùng hằng số đang có.
@immutable
final class IndustryVocabulary {
  const IndustryVocabulary._(
    this.pack,
    this._words,
    this.raw, [
    this.catalogs = IndustryCatalogs.empty,
  ]);

  /// Đọc khối `industry` của bản khai báo. Không phải Map → [piano].
  factory IndustryVocabulary.fromJson(Object? json) {
    if (json is! Map) return piano;
    final pack = json['pack'] is String && (json['pack'] as String).isNotEmpty
        ? json['pack'] as String
        : piano.pack;
    final words = <String, String>{};
    final vocab = json['vocabulary'];
    if (vocab is Map) {
      for (final MapEntry(:key, :value) in vocab.entries) {
        if (key is String && value is String && value.trim().isNotEmpty) {
          words[key] = value;
        }
      }
    }
    return IndustryVocabulary._(
      pack,
      Map.unmodifiable(words),
      Map.unmodifiable(<String, Object?>{
        for (final MapEntry(:key, :value) in json.entries)
          if (key is String) key: value,
      }),
      IndustryCatalogs.fromJson(json['catalogs']),
    );
  }

  /// Gói `piano` — đúng các chữ đang viết cứng (giao diện không đổi).
  static const piano = IndustryVocabulary._('piano', _pianoWords, {});

  static const _pianoWords = <String, String>{
    'unit': 'cây',
    'unit_cap': 'Cây',
    'refurb': 'tân trang',
    'refurb_cap': 'Tân trang',
  };

  /// Mã gói (`piano`, `chung`, …).
  final String pack;

  /// Mọi từ API gửi (cả khoá app chưa biết).
  final Map<String, String> _words;

  /// Khối `industry` nguyên văn — giữ khoá lạ cho đợt sau.
  final Map<String, Object?> raw;

  /// Danh mục của gói (Đợt 2). API cũ → [IndustryCatalogs.empty].
  final IndustryCatalogs catalogs;

  /// Một món hàng đếm được ("cây").
  String get unit => this['unit']!;

  /// [unit] viết hoa đầu ("Cây").
  String get unitCap => this['unit_cap']!;

  /// Việc làm lại hàng cũ ("tân trang").
  String get refurb => this['refurb']!;

  /// [refurb] viết hoa đầu ("Tân trang").
  String get refurbCap => this['refurb_cap']!;

  /// Từ theo mã; khoá chưa có trong gói `piano` mà API không gửi → `null`.
  String? operator [](String key) => _words[key] ?? _pianoWords[key];

  @override
  bool operator ==(Object other) =>
      other is IndustryVocabulary &&
      other.pack == pack &&
      mapEquals(other._words, _words) &&
      other.catalogs == catalogs;

  @override
  int get hashCode => Object.hash(
    pack,
    Object.hashAllUnordered([
      for (final e in _words.entries) Object.hash(e.key, e.value),
    ]),
    catalogs,
  );

  @override
  String toString() => 'IndustryVocabulary($pack, $_words)';
}

/// Từ vựng ngành dùng chung cả app, cho chuỗi giao diện nằm trong widget và
/// hàm domain không có `ref`: `'Thêm ${Vocab.unit}'`.
///
/// Tầng app (`lib/app/apps/app_manifest.dart`) đặt [current] theo bản khai
/// báo của công ty đang chọn, và trả về [IndustryVocabulary.piano] ngay khi đổi
/// công ty / đăng xuất — từ của công ty này không lọt sang công ty khác.
abstract final class Vocab {
  /// Từ vựng đang dùng. Chỉ tầng app ghi (và test).
  static IndustryVocabulary current = IndustryVocabulary.piano;

  /// "cây"
  static String get unit => current.unit;

  /// "Cây"
  static String get unitCap => current.unitCap;

  /// "tân trang"
  static String get refurb => current.refurb;

  /// "Tân trang"
  static String get refurbCap => current.refurbCap;

  /// Danh mục của gói (chặng lô, loại phiếu dịch vụ) — tra theo mã, `null`
  /// thì dùng hằng số của module.
  static IndustryCatalogs get catalogs => current.catalogs;

  /// Về gói `piano` (đổi công ty, đăng xuất, test).
  static void reset() => current = IndustryVocabulary.piano;
}
