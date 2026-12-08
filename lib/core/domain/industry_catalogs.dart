import 'package:flutter/foundation.dart';

/// Nhãn một chặng lô nhập (`industry.catalogs.import_stages[]`).
@immutable
final class IndustryStageLabel {
  const IndustryStageLabel({this.label, this.short, this.long});

  /// Tên đầy đủ ("Đã xuất cảng").
  final String? label;

  /// Nhãn trên thanh chặng ("Xuất cảng").
  final String? short;

  /// Chỉ có khi khác [label] ("Đã xuất cảng Nhật" — chuông, màn Nhập khẩu).
  final String? long;

  @override
  bool operator ==(Object other) =>
      other is IndustryStageLabel &&
      other.label == label &&
      other.short == short &&
      other.long == long;

  @override
  int get hashCode => Object.hash(label, short, long);
}

/// Danh mục của Gói ngành (Đợt 2 — `omni-flow-docs/api/da-nganh/02-DANH-MUC.md`).
///
/// API trả kèm `GET /api/v1/apps` → `industry.catalogs`:
/// `{import_stages: [{key, label, short, long?}], service_kinds: [{key, label}]}`.
///
/// **Mã cố định, gói chỉ đổi nhãn:** module giữ enum mã và chữ cũ làm dự
/// phòng; ở đây chỉ tra nhãn theo mã. Thiếu danh mục / thiếu mã / nhãn rỗng /
/// sai kiểu → `null`, module dùng hằng số đang có (API cũ chạy y như trước).
/// Mã lạ được giữ nhưng không ai đọc tới.
@immutable
final class IndustryCatalogs {
  const IndustryCatalogs._(this._stages, this._serviceKinds);

  /// Không có danh mục nào (API cũ): mọi tra cứu trả `null`.
  static const empty = IndustryCatalogs._({}, {});

  /// Đọc `industry.catalogs`. Không phải Map → [empty]; phần tử hỏng bị bỏ
  /// qua, không bao giờ ném lỗi.
  factory IndustryCatalogs.fromJson(Object? json) {
    if (json is! Map) return empty;
    final stages = <String, IndustryStageLabel>{};
    for (final e in _entries(json['import_stages'])) {
      final key = e.key;
      final stage = IndustryStageLabel(
        label: _text(e.value['label']),
        short: _text(e.value['short']),
        long: _text(e.value['long']),
      );
      if (stage.label == null && stage.short == null && stage.long == null) {
        continue;
      }
      stages.putIfAbsent(key, () => stage);
    }
    final kinds = <String, String>{};
    for (final e in _entries(json['service_kinds'])) {
      final label = _text(e.value['label']);
      if (label != null) kinds.putIfAbsent(e.key, () => label);
    }
    if (stages.isEmpty && kinds.isEmpty) return empty;
    return IndustryCatalogs._(
      Map.unmodifiable(stages),
      Map.unmodifiable(kinds),
    );
  }

  final Map<String, IndustryStageLabel> _stages;
  final Map<String, String> _serviceKinds;

  /// Có danh mục chặng lô từ API.
  bool get hasImportStages => _stages.isNotEmpty;

  /// Có danh mục loại phiếu dịch vụ từ API.
  bool get hasServiceKinds => _serviceKinds.isNotEmpty;

  /// Tên đầy đủ của chặng (`label`) — Kho (`KhoLotStage`), bước quy trình.
  String? stageLabel(String key) => _stages[key]?.label;

  /// Nhãn ngắn của chặng (`short`) — thanh chặng, chip lọc.
  String? stageShort(String key) => _stages[key]?.short;

  /// `long ?? label` — các màn Nhập khẩu (`NkStage`).
  String? stageLong(String key) {
    final s = _stages[key];
    return s?.long ?? s?.label;
  }

  /// Nhãn loại phiếu dịch vụ (`service_kinds[].label`).
  String? serviceKindLabel(String key) => _serviceKinds[key];

  /// Phần tử Map có `key` là chuỗi khác rỗng, theo thứ tự mảng.
  static Iterable<MapEntry<String, Map<Object?, Object?>>> _entries(
    Object? list,
  ) sync* {
    if (list is! List) return;
    for (final item in list) {
      if (item is! Map) continue;
      final key = item['key'];
      if (key is! String || key.isEmpty) continue;
      yield MapEntry(key, item);
    }
  }

  static String? _text(Object? v) =>
      v is String && v.trim().isNotEmpty ? v : null;

  @override
  bool operator ==(Object other) =>
      other is IndustryCatalogs &&
      mapEquals(other._stages, _stages) &&
      mapEquals(other._serviceKinds, _serviceKinds);

  @override
  int get hashCode => Object.hash(
    Object.hashAllUnordered([
      for (final e in _stages.entries) Object.hash(e.key, e.value),
    ]),
    Object.hashAllUnordered([
      for (final e in _serviceKinds.entries) Object.hash(e.key, e.value),
    ]),
  );

  @override
  String toString() => 'IndustryCatalogs($_stages, $_serviceKinds)';
}
