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

/// Một mục yêu cầu xử lý trên dòng đơn (`industry.catalogs.work_requests[]`,
/// Đợt 3a — `omni-flow-docs/api/da-nganh/03-YEU-CAU-XU-LY.md`).
@immutable
final class IndustryWorkRequest {
  const IndustryWorkRequest({required this.key, this.label, this.kind});

  /// Mã lưu trên dòng đơn (`work_request.value`, `ep_request`).
  final String key;

  /// Nhãn hiển thị; `null` khi API gửi rỗng / sai kiểu (module tự lấy dự
  /// phòng).
  final String? label;

  /// Quy trình nhận yêu cầu (`ep_refurb`, …); có thể `null`.
  final String? kind;

  @override
  bool operator ==(Object other) =>
      other is IndustryWorkRequest &&
      other.key == key &&
      other.label == label &&
      other.kind == kind;

  @override
  int get hashCode => Object.hash(key, label, kind);

  @override
  String toString() => 'IndustryWorkRequest($key, $label, $kind)';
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
///
/// Đợt 3a thêm `work_requests: [{key, label, kind}]` → [workRequests]: khác
/// hai danh mục trên, ở đây danh mục quyết định cả **mã** (thứ tự mảng = thứ
/// tự hiển thị). Mảng rỗng là hợp lệ (gói `chung` chưa đặt được yêu cầu).
@immutable
final class IndustryCatalogs {
  const IndustryCatalogs._(
    this._stages,
    this._serviceKinds, [
    this.workRequests,
  ]);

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
    final requests = _workRequests(json['work_requests']);
    if (stages.isEmpty && kinds.isEmpty && requests == null) return empty;
    return IndustryCatalogs._(
      Map.unmodifiable(stages),
      Map.unmodifiable(kinds),
      requests,
    );
  }

  final Map<String, IndustryStageLabel> _stages;
  final Map<String, String> _serviceKinds;

  /// Yêu cầu xử lý trên dòng đơn, theo thứ tự của API (Đợt 3a).
  ///
  /// `null` = API không gửi hoặc gửi hỏng (không phải mảng; mảng có phần tử mà
  /// không phần tử nào đọc được) → module dùng hằng số dự phòng của mình.
  /// `[]` = gói không có yêu cầu nào (ẩn ô chọn).
  final List<IndustryWorkRequest>? workRequests;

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

  /// `work_requests` → danh sách (bỏ phần tử hỏng, mã trùng giữ mục đầu).
  /// Không phải mảng, hoặc mảng khác rỗng mà không phần tử nào hợp lệ →
  /// `null` (coi như vắng).
  static List<IndustryWorkRequest>? _workRequests(Object? list) {
    if (list is! List) return null;
    final seen = <String>{};
    final out = <IndustryWorkRequest>[
      for (final e in _entries(list))
        if (seen.add(e.key))
          IndustryWorkRequest(
            key: e.key,
            label: _text(e.value['label']),
            kind: _text(e.value['kind']),
          ),
    ];
    if (out.isEmpty && list.isNotEmpty) return null;
    return List.unmodifiable(out);
  }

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
      mapEquals(other._serviceKinds, _serviceKinds) &&
      listEquals(other.workRequests, workRequests);

  @override
  int get hashCode => Object.hash(
    Object.hashAllUnordered([
      for (final e in _stages.entries) Object.hash(e.key, e.value),
    ]),
    Object.hashAllUnordered([
      for (final e in _serviceKinds.entries) Object.hash(e.key, e.value),
    ]),
    workRequests == null ? null : Object.hashAll(workRequests!),
  );

  @override
  String toString() =>
      'IndustryCatalogs($_stages, $_serviceKinds, $workRequests)';
}
