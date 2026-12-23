import 'package:flutter/foundation.dart';

import '../../../core/search/omni_fold.dart';

/// Thuộc tính hàng theo loại (Đa ngành Đợt 3c — hợp đồng
/// `omni-flow-docs/api/da-nganh/05-THUOC-TINH.md`). Mỗi loại hàng khai bộ
/// thuộc tính (`kinds[].attrs`); cây, mã hàng, hàng theo số lượng trả giá trị
/// ở `attrs`. Thuộc tính CŨ (`color` · `size` · `pedal` · `keys`) vẫn nằm ở
/// trường gốc của bản ghi — nguồn sự thật duy nhất — nên app ghi chúng ở
/// trường gốc như trước; thuộc tính MỚI ghi qua `attrs`.
///
/// API trước Đợt 3c không trả `attrs` → app dùng [khoLegacyAttrs] (đúng các
/// trường đang có), giao diện gói piano giữ nguyên từng ô, nhãn, thứ tự.

/// Kiểu giá trị của một thuộc tính (`type`).
enum KhoAttrType {
  text,
  number,
  select;

  static KhoAttrType? parse(Object? raw) => switch (raw) {
    'text' => text,
    'number' => number,
    'select' => select,
    _ => null,
  };
}

/// Thực thể dùng thuộc tính (`on[]`).
abstract final class KhoAttrOn {
  /// Cây (`kho_units`).
  static const unit = 'unit';

  /// Mã hàng (`kho_catalog`).
  static const catalog = 'catalog';

  /// Hàng theo số lượng (`kho_items`).
  static const item = 'item';
}

/// Nơi hiện một thuộc tính (`show[]`, chuẩn hiển thị hàng hóa): công ty tích
/// ở loại hàng, mọi màn đọc cùng bản khai này.
enum KhoAttrPlace {
  /// Hộp chi tiết cây / mã hàng.
  detail('Chi tiết'),

  /// Bảng của web = dòng phụ danh sách của app.
  table('Danh sách'),

  /// Dòng đơn, báo giá, thẻ việc xưởng.
  order('Dòng đơn'),

  /// Chứng từ in.
  print('Phiếu in');

  const KhoAttrPlace(this.label);

  final String label;

  /// `show` của API; không phải mảng (API cũ) → null = dùng mặc định. Mảng
  /// rỗng giữ nguyên: thuộc tính không hiện ở đâu.
  static Set<KhoAttrPlace>? parse(Object? raw) => raw is! List
      ? null
      : {
          for (final p in values)
            if (raw.contains(p.name)) p,
        };

  /// Mặc định khi chưa khai (như API): chi tiết + danh sách, màu thêm dòng
  /// đơn.
  static Set<KhoAttrPlace> fallback(String key) =>
      key == 'color' ? const {detail, table, order} : const {detail, table};
}

/// Khoá thuộc tính hợp lệ (`^[a-z][a-z0-9_]{0,31}$`).
final _keyRe = RegExp(r'^[a-z][a-z0-9_]{0,31}$');

/// Một định nghĩa thuộc tính của loại hàng (`kinds[].attrs[]`).
@immutable
final class KhoAttrDef {
  const KhoAttrDef({
    required this.key,
    required this.label,
    this.type = KhoAttrType.text,
    this.options = const [],
    this.unit,
    this.filterable = false,
    this.sortable = false,
    this.identity = false,
    this.on = const {},
    this.show,
    this.defaultValue,
  });

  /// Một mục của `attrs[]`; khoá sai mẫu / kiểu lạ / không phải object →
  /// null (bỏ mục đó, không hỏng cả loại).
  static KhoAttrDef? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final key = raw['key'];
    if (key is! String || !_keyRe.hasMatch(key)) return null;
    final type = KhoAttrType.parse(raw['type'] ?? 'text');
    if (type == null) return null;
    final label = raw['label'] is String ? (raw['label'] as String).trim() : '';
    final on = raw['on'];
    final options = raw['options'];
    final unit = raw['unit'];
    final dflt = raw['default'];
    return KhoAttrDef(
      key: key,
      label: label.isEmpty ? (_packLabel[key] ?? key) : label,
      type: type,
      options: [
        if (type == KhoAttrType.select && options is List)
          for (final o in options)
            if (o is String && o.trim().isNotEmpty)
              o.trim()
            else if (o is num && o.isFinite)
              khoAttrText(o),
      ],
      unit: unit is String && unit.trim().isNotEmpty ? unit.trim() : null,
      filterable: raw['filterable'] == true,
      sortable: raw['sortable'] == true,
      identity: raw['identity'] == true,
      on: {
        if (on is List)
          for (final e in on)
            if (e is String) e,
      },
      show: KhoAttrPlace.parse(raw['show']),
      defaultValue: switch (dflt) {
        final String s when s.trim().isNotEmpty => s.trim(),
        final num n when n.isFinite => n,
        _ => null,
      },
    );
  }

  /// `kinds[].attrs`: mảng → các định nghĩa hợp lệ (trùng khoá lấy mục
  /// đầu); không phải mảng (API trước Đợt 3c, null) → null = dùng dự phòng.
  static List<KhoAttrDef>? parseList(Object? raw) {
    if (raw is! List) return null;
    final seen = <String>{};
    return List.unmodifiable([
      for (final e in raw)
        if (tryParse(e) case final d? when seen.add(d.key)) d,
    ]);
  }

  final String key;
  final String label;
  final KhoAttrType type;

  /// Lựa chọn (chỉ `select`).
  final List<String> options;

  /// Đơn vị hiển thị (vd `cm`).
  final String? unit;
  final bool filterable;
  final bool sortable;

  /// Nằm trong khoá của hàng theo số lượng (§4).
  final bool identity;

  /// [KhoAttrOn.unit] · [KhoAttrOn.catalog] · [KhoAttrOn.item].
  final Set<String> on;

  /// Nơi hiện công ty đã chọn; null = chưa khai (dùng [places]).
  final Set<KhoAttrPlace>? show;

  /// Nơi hiện thật sự của thuộc tính.
  Set<KhoAttrPlace> get places => show ?? KhoAttrPlace.fallback(key);

  /// Giá trị khi tạo mà không gửi (piano: pedal "3").
  final Object? defaultValue;

  /// Thuộc tính cũ (`color` · `size` · `pedal` · `keys`).
  bool get isLegacy => _packLabel.containsKey(key);

  bool get isNumber => type == KhoAttrType.number;

  /// `select` có lựa chọn — ô chọn thay ô gõ.
  bool get isSelect => type == KhoAttrType.select && options.isNotEmpty;

  /// Nhãn kèm đơn vị: "Rộng (cm)".
  String get fullLabel => unit == null ? label : '$label ($unit)';

  /// Kiểu được phép của khoá này (§1): `color` / `size` / `pedal` chỉ
  /// chữ hoặc lựa chọn, `keys` chỉ số; khoá mới mọi kiểu.
  List<KhoAttrType> get allowedTypes => switch (key) {
    'keys' => const [KhoAttrType.number],
    'color' ||
    'size' ||
    'pedal' => const [KhoAttrType.text, KhoAttrType.select],
    _ => KhoAttrType.values,
  };

  KhoAttrDef copyWith({
    String? label,
    KhoAttrType? type,
    List<String>? options,
    String? Function()? unit,
    bool? filterable,
    bool? sortable,
    bool? identity,
    Set<String>? on,
    Set<KhoAttrPlace>? show,
  }) => KhoAttrDef(
    key: key,
    label: label ?? this.label,
    type: type ?? this.type,
    options: options ?? this.options,
    unit: unit == null ? this.unit : unit(),
    filterable: filterable ?? this.filterable,
    sortable: sortable ?? this.sortable,
    identity: identity ?? this.identity,
    on: on ?? this.on,
    show: show ?? this.show,
    defaultValue: defaultValue,
  );

  /// Một mục của `attrs[]` khi ghi (`PUT /kho/kinds/{id}`, §1): đủ mọi
  /// trường đã đọc — `options` chỉ ở `select`, `unit` / `default` chỉ khi
  /// có — để lượt ghi không làm rơi trường nào. `on` theo thứ tự cây · mã
  /// hàng · hàng mới.
  Map<String, Object?> toJson() => {
    'key': key,
    'label': label,
    'type': type.name,
    if (type == KhoAttrType.select) 'options': options,
    'unit': ?unit,
    'filterable': filterable,
    'sortable': sortable,
    'identity': identity,
    'on': [
      for (final e in const [KhoAttrOn.unit, KhoAttrOn.catalog, KhoAttrOn.item])
        if (on.contains(e)) e,
    ],
    if (show case final s?)
      'show': [
        for (final p in KhoAttrPlace.values)
          if (s.contains(p)) p.name,
      ],
    'default': ?defaultValue,
  };
}

/// Trường gốc của bản ghi — khoá thuộc tính mới không được trùng (§1).
const _reservedKeys = {
  'id',
  'kind_id',
  'brand',
  'model',
  'name',
  'serial',
  'ws',
  'rt',
  'floor',
  'note',
  'desc',
  'photo',
  'qty',
  'cost',
  'status',
  'attrs',
};

/// Khoá cho thuộc tính mới đặt tên [label]: bỏ dấu, chữ thường, ký tự khác
/// chữ / số thành `_`, bắt đầu bằng chữ, ≤ 32 (`^[a-z][a-z0-9_]{0,31}$`);
/// trùng [taken] / trường gốc / thuộc tính cũ thì thêm số `_2`, `_3`….
String khoAttrNewKey(String label, Iterable<String> taken) {
  var base = omniFold(
    label,
  ).replaceAll(RegExp(r'[^a-z0-9]+'), '_').replaceAll(RegExp(r'^_+|_+$'), '');
  if (base.isEmpty || !RegExp(r'^[a-z]').hasMatch(base)) base = 'tt_$base';
  base = base.replaceAll(RegExp(r'_+$'), '');
  if (base.length > 28) base = base.substring(0, 28);
  final used = {...taken, ..._reservedKeys, ..._packLabel.keys};
  if (!used.contains(base)) return base;
  for (var n = 2; ; n++) {
    final k = '${base}_$n';
    if (!used.contains(k)) return k;
  }
}

/// Chữ của kiểu: "Chữ" · "Số" · "Lựa chọn".
String khoAttrTypeLabel(KhoAttrType t) => switch (t) {
  KhoAttrType.text => 'Chữ',
  KhoAttrType.number => 'Số',
  KhoAttrType.select => 'Lựa chọn',
};

/// Dòng phụ của một thuộc tính trong khay Thuộc tính (artifact da-nganh-ui
/// A): "Chữ · lọc, sắp · cây, hàng mới · khoá hàng".
String khoAttrSummary(KhoAttrDef d, {required String unitWord}) {
  final flags = [if (d.filterable) 'lọc', if (d.sortable) 'sắp'];
  final on = [
    if (d.on.contains(KhoAttrOn.unit)) unitWord,
    if (d.on.contains(KhoAttrOn.catalog)) 'mã hàng',
    if (d.on.contains(KhoAttrOn.item)) 'hàng mới',
  ];
  return [
    khoAttrTypeLabel(d.type),
    ?d.unit,
    if (flags.isNotEmpty) flags.join(', '),
    if (khoAttrText(d.defaultValue) case final v when v.isNotEmpty)
      'mặc định $v',
    if (on.isNotEmpty) on.join(', '),
    if (d.identity) 'khoá hàng',
  ].join(' · ');
}

/// DỰ PHÒNG — bộ thuộc tính gói `piano` (`industry_packs.php` →
/// `kind_attrs.piano`), đúng các trường đang có. Chỉ dùng khi loại hàng
/// không có `attrs` (API trước Đợt 3c) hoặc chưa tải được loại hàng.
const khoLegacyAttrs = <KhoAttrDef>[
  KhoAttrDef(
    key: 'color',
    label: 'Màu sắc',
    filterable: true,
    sortable: true,
    identity: true,
    on: {KhoAttrOn.unit, KhoAttrOn.item},
  ),
  KhoAttrDef(
    key: 'size',
    label: 'Size',
    filterable: true,
    sortable: true,
    on: {KhoAttrOn.unit, KhoAttrOn.catalog},
  ),
  KhoAttrDef(
    key: 'pedal',
    label: 'Số pedal',
    filterable: true,
    sortable: true,
    on: {KhoAttrOn.unit, KhoAttrOn.catalog},
    defaultValue: '3',
  ),
  KhoAttrDef(
    key: 'keys',
    label: 'Số phím',
    type: KhoAttrType.number,
    on: {KhoAttrOn.catalog},
  ),
];

/// Nhãn gói piano của thuộc tính cũ — để nhận ra loại dùng đúng bộ mặc định
/// (thì app giữ nhãn riêng của từng màn, xem [khoAttrLabel]).
const _packLabel = {
  'color': 'Màu sắc',
  'size': 'Size',
  'pedal': 'Số pedal',
  'keys': 'Số phím',
};

/// Trường gốc của từng thực thể, theo thứ tự ô của app (§0). Thuộc tính cũ
/// ngoài bộ này (vd `color` của mã hàng) lưu ở `attrs` như thuộc tính mới.
const khoAttrRootKeys = <String, List<String>>{
  KhoAttrOn.unit: ['color', 'size', 'pedal'],
  KhoAttrOn.catalog: ['size', 'keys', 'pedal'],
  KhoAttrOn.item: ['color'],
};

/// [key] là trường gốc của [entity] (ghi ở gốc, không qua `attrs`).
bool khoAttrIsRoot(String entity, String key) =>
    khoAttrRootKeys[entity]?.contains(key) ?? false;

/// Thuộc tính của [entity] trong bộ [defs] (null → [khoLegacyAttrs]): trường
/// gốc đứng trước theo thứ tự ô cũ của app, rồi thuộc tính khác theo thứ tự
/// khai — gói piano ra đúng các ô đang có.
List<KhoAttrDef> khoAttrsFor(List<KhoAttrDef>? defs, String entity) {
  final on = [
    for (final d in defs ?? khoLegacyAttrs)
      if (d.on.contains(entity)) d,
  ];
  final roots = khoAttrRootKeys[entity] ?? const <String>[];
  return [
    for (final k in roots) ...on.where((d) => d.key == k),
    for (final d in on)
      if (!roots.contains(d.key)) d,
  ];
}

/// Gộp thuộc tính [entity] của nhiều bộ (mỗi loại một bộ; null = dự phòng)
/// lọc theo [test], trùng khoá lấy mục đầu; trường gốc đứng trước.
List<KhoAttrDef> khoAttrsUnion(
  Iterable<List<KhoAttrDef>?> sets,
  String entity, [
  bool Function(KhoAttrDef d)? test,
]) {
  final seen = <String>{};
  final all = [
    for (final s in sets)
      for (final d in khoAttrsFor(s, entity))
        if ((test == null || test(d)) && seen.add(d.key)) d,
  ];
  return khoAttrsFor(all, entity);
}

/// Nhãn hiện của [d] trên một màn: loại dùng đúng nhãn gói piano (hoặc dự
/// phòng) của thuộc tính cũ → nhãn riêng của màn trong [legacy] (vd "Cao
/// (cm)", "Pedal"); khác đi → nhãn công ty khai, kèm đơn vị.
String khoAttrLabel(KhoAttrDef d, [Map<String, String> legacy = const {}]) {
  final own = legacy[d.key];
  if (own != null && d.label == _packLabel[d.key]) return own;
  return d.fullLabel;
}

/// `attrs` của một bản ghi: chỉ giữ chuỗi khác rỗng và số hữu hạn (giá trị
/// lạ — mảng, object, bool — bỏ); không phải object → rỗng.
Map<String, Object> khoAttrValues(Object? raw) {
  if (raw is! Map) return const {};
  return Map.unmodifiable({
    for (final MapEntry(:key, :value) in raw.entries)
      if (key is String)
        if (value is String && value.trim().isNotEmpty)
          key: value
        else if (value is num && value.isFinite)
          key: value,
  });
}

/// Giá trị của [key]: chỉ đọc `attrs` (`05-THUOC-TINH.md` §2 — API phản
/// chiếu thuộc tính cũ đã khai vào `attrs`); không đọc trường gốc nữa.
Object? khoAttrOf(String key, Map<String, Object> attrs) => attrs[key];

/// Chữ của một giá trị: số nguyên không phần thập phân ("210"), số lẻ giữ
/// nguyên ("175.5"); null → "".
String khoAttrText(Object? v) => switch (v) {
  null => '',
  final num n when n.isFinite && n == n.roundToDouble() => '${n.round()}',
  final num n => '$n',
  _ => '$v'.trim(),
};

/// Ô nhập → giá trị gửi API: trống → null; số đọc được → số (phẩy thập
/// phân thành chấm); số không đọc được giữ chuỗi để máy chủ báo 422 dưới ô.
Object? khoAttrInput(KhoAttrDef d, String raw) {
  final t = raw.trim();
  if (t.isEmpty) return null;
  if (!d.isNumber) return t;
  final n = num.tryParse(t.replaceAll(',', '.'));
  if (n == null || !n.isFinite) return t;
  return n == n.roundToDouble() ? n.round() : n;
}

/// Thuộc tính đã đổi (vá từng khoá, null = xoá): so ô [input] (khoá → chữ
/// đang gõ) với giá trị cũ [was]. Cả thuộc tính cũ (`color`, `size`…) cũng gửi
/// qua `attrs` — API ghi vào trường gốc (§3), app không gửi trường gốc nữa.
Map<String, Object?> khoAttrPatch(
  List<KhoAttrDef> defs,
  Map<String, String> input,
  Object? Function(String key) was,
) => {
  for (final d in defs)
    if (input.containsKey(d.key))
      if (khoAttrInput(d, input[d.key]!) case final v
          when khoAttrText(v) != khoAttrText(was(d.key)))
        d.key: v,
};

/// Lỗi 422 của thuộc tính cũ gửi qua `attrs` (`attrs.color`) hiện dưới ô
/// của trường gốc (`color` — ô giữ khoá cũ của [entity]).
Map<String, String> khoAttrRootErrors(
  String entity,
  Map<String, String> errors,
) => {
  ...errors,
  for (final k in khoAttrRootKeys[entity] ?? const <String>[])
    k: ?errors['attrs.$k'],
};

/// Thuộc tính hiện ở [place].
List<KhoAttrDef> khoAttrsAt(Iterable<KhoAttrDef> defs, KhoAttrPlace place) => [
  for (final d in defs)
    if (d.places.contains(place)) d,
];

/// Một giá trị kèm đơn vị: "121 cm"; trống → "".
String khoAttrValueText(KhoAttrDef d, Object? value) {
  final t = khoAttrText(value);
  return t.isEmpty || d.unit == null ? t : '$t ${d.unit}';
}

/// Giá trị gọn cho dòng phụ, không có nhãn đi kèm: số trần của Size / Pedal
/// thêm "cm" / "pedal", còn lại kèm đơn vị đã khai (web `attrShort`).
String khoAttrShort(KhoAttrDef d, Object? value) {
  final t = khoAttrText(value);
  if (d.unit == null && RegExp(r'^\d+$').hasMatch(t)) {
    if (d.key == 'size') return '$t cm';
    if (d.key == 'pedal') return '$t pedal';
  }
  return khoAttrValueText(d, value);
}

/// Dòng thông số "Đen · 121 cm · 3 pedal": giá trị các thuộc tính theo thứ
/// tự, bỏ ô trống.
String khoAttrSpec(
  List<KhoAttrDef> defs,
  Object? Function(String key) valueOf,
) => [
  for (final d in defs)
    if (khoAttrShort(d, valueOf(d.key)) case final t when t.isNotEmpty) t,
].join(' · ');
