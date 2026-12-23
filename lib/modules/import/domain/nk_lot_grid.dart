import 'package:flutter/foundation.dart';

import '../../../core/search/omni_fold.dart';
import '../../../core/sheet/sheet_file.dart';
import '../../../core/utils/fx_money.dart';
import '../../inventory/inventory_domain.dart';

/// Hàng của lô — phần thuần, chép web `src/modules/kho/domain/lot-grid.ts` +
/// `matchColumns` / `buildImportRows` của `stock-import.ts`: cột, dán từ Excel,
/// nhập tệp, serial trùng, gộp, điền theo danh mục, đổi thứ tự, tìm.

/// Khoá so serial (bỏ dấu, chữ thường, bỏ khoảng trắng) — như `Text::key()`.
String nkSerialKey(String? s) =>
    omniFold(s ?? '').replaceAll(RegExp(r'\s+'), '');

String _norm(String? s) => omniFold(s ?? '').trim();

String _text(Object? v) =>
    v == null ? '' : '$v'.replaceAll(RegExp(r'\s+'), ' ').trim();

String? _orNull(String s) => s.isEmpty ? null : s;

/// Một cây của lưới "Hàng cũ · theo từng cây" (web `LotItemInput`).
@immutable
class NkItemRow {
  const NkItemRow({
    this.iid,
    this.kindId = '',
    this.brand,
    this.model = '',
    this.serial,
    this.color,
    this.size,
    this.pedal,
    this.yen,
    this.invoiceYen,
    this.ws,
    this.rt,
    this.retailOnly = false,
    this.hasPre = false,
    this.attrs = const {},
  });

  factory NkItemRow.of(KhoLotItem i) => NkItemRow(
    iid: i.iid.isEmpty ? null : i.iid,
    kindId: i.kindId,
    brand: _orNull(i.brand),
    model: i.model,
    serial: _orNull(i.serial),
    color: i.color,
    size: i.size,
    pedal: i.pedal,
    yen: i.yen?.round(),
    invoiceYen: i.invoiceYen?.round(),
    ws: i.ws?.round(),
    rt: i.rt?.round(),
    retailOnly: i.retailOnly,
    hasPre: i.hasPre,
    attrs: i.attrs,
  );

  final String? iid;
  final String kindId;
  final String? brand;
  final String model;
  final String? serial;
  final String? color;
  final String? size;
  final String? pedal;
  final int? yen;
  final int? invoiceYen;
  final int? ws;
  final int? rt;
  final bool retailOnly;

  /// Cây khách đã đặt trước (API giữ `pre` khi không gửi; xoá cây này API
  /// chặn `lot_pre_locked`).
  final bool hasPre;

  /// Thuộc tính mới của loại hàng — chỉ để hiện: không gửi `attrs` thì API
  /// giữ giá trị đang lưu.
  final Map<String, Object> attrs;

  Object? attr(String key) => switch (key) {
    'color' => color,
    'size' => size,
    'pedal' => pedal,
    _ => khoAttrOf(key, attrs),
  };

  String get name => [?brand, model].where((s) => s.isNotEmpty).join(' ');

  /// Có ô nào khác Model (web `filled`): dòng như vậy mà thiếu Model → chặn lưu.
  bool get filled =>
      [brand, serial, color, size].any((x) => (x ?? '').trim().isNotEmpty) ||
      yen != null ||
      invoiceYen != null ||
      ws != null ||
      rt != null;

  NkItemRow copyWith({
    String? kindId,
    String? Function()? brand,
    String? model,
    String? Function()? serial,
    String? Function()? color,
    String? Function()? size,
    String? Function()? pedal,
    int? Function()? yen,
    int? Function()? invoiceYen,
    int? Function()? ws,
    int? Function()? rt,
    bool? retailOnly,
    bool? hasPre,
  }) => NkItemRow(
    iid: iid,
    kindId: kindId ?? this.kindId,
    brand: brand == null ? this.brand : brand(),
    model: model ?? this.model,
    serial: serial == null ? this.serial : serial(),
    color: color == null ? this.color : color(),
    size: size == null ? this.size : size(),
    pedal: pedal == null ? this.pedal : pedal(),
    yen: yen == null ? this.yen : yen(),
    invoiceYen: invoiceYen == null ? this.invoiceYen : invoiceYen(),
    ws: ws == null ? this.ws : ws(),
    rt: rt == null ? this.rt : rt(),
    retailOnly: retailOnly ?? this.retailOnly,
    hasPre: hasPre ?? this.hasPre,
    attrs: attrs,
  );

  /// Dòng gửi `items[]` (`SaveLotRequest`). Không gửi `pre`, `presale`: API
  /// giữ giá trị đang lưu khi vắng khoá. Đa ngành Đợt 4: giá ngoại tệ chỉ gửi
  /// khoá chung (`fx`, `invoice_fx`, số đơn vị nhỏ), không gửi khoá ¥ cũ.
  Map<String, Object?> toJson(String fallbackKind) => {
    'iid': ?iid,
    'kind_id': kindId.isEmpty ? fallbackKind : kindId,
    'brand': brand,
    'model': model.trim(),
    'serial': serial,
    'color': color,
    'size': size,
    'pedal': pedal,
    'fx': yen,
    'invoice_fx': invoiceYen,
    'ws': ws,
    'rt': rt,
    'retail_only': retailOnly,
  };

  @override
  bool operator ==(Object other) =>
      other is NkItemRow &&
      mapEquals(toJson(''), other.toJson('')) &&
      other.hasPre == hasPre;

  @override
  int get hashCode => Object.hashAll(toJson('').values);
}

/// Một dòng "Hàng mới đi chung lô · theo số lượng" (web `LotNewsInput`).
@immutable
class NkNewsRow {
  const NkNewsRow({
    this.nid,
    this.kindId = '',
    this.brand,
    this.model = '',
    this.color,
    this.cond,
    this.qty = 1,
    this.yen,
    this.invoiceYen,
    this.ws,
    this.rt,
  });

  factory NkNewsRow.of(KhoLotNews n) => NkNewsRow(
    nid: n.nid.isEmpty ? null : n.nid,
    kindId: n.kindId,
    brand: _orNull(n.brand),
    model: n.model,
    color: _orNull(n.color),
    qty: n.qty,
    yen: n.yen?.round(),
    ws: n.ws?.round(),
    rt: n.rt?.round(),
  );

  final String? nid;
  final String kindId;
  final String? brand;
  final String model;
  final String? color;

  /// Tình trạng hàng theo số lượng (`cu` | `moi`, Wave 1).
  final String? cond;
  final int qty;
  final int? yen;

  /// Giá invoice / chiếc (đơn vị nhỏ ngoại tệ của lô, Wave 1).
  final int? invoiceYen;
  final int? ws;
  final int? rt;

  String get name =>
      [?brand, model, ?color].where((s) => s.isNotEmpty).join(' · ');

  /// Khoá trùng: hãng + model + màu (web `newsKey`).
  String get key => [brand, model, color].map(_norm).join('|');

  NkNewsRow copyWith({
    String? kindId,
    String? Function()? brand,
    String? model,
    String? Function()? color,
    String? Function()? cond,
    int? qty,
    int? Function()? yen,
    int? Function()? invoiceYen,
    int? Function()? ws,
    int? Function()? rt,
  }) => NkNewsRow(
    nid: nid,
    kindId: kindId ?? this.kindId,
    brand: brand == null ? this.brand : brand(),
    model: model ?? this.model,
    color: color == null ? this.color : color(),
    cond: cond == null ? this.cond : cond(),
    qty: qty ?? this.qty,
    yen: yen == null ? this.yen : yen(),
    invoiceYen: invoiceYen == null ? this.invoiceYen : invoiceYen(),
    ws: ws == null ? this.ws : ws(),
    rt: rt == null ? this.rt : rt(),
  );

  Map<String, Object?> toJson(String fallbackKind) => {
    'nid': ?nid,
    'kind_id': kindId.isEmpty ? fallbackKind : kindId,
    'brand': brand,
    'model': model.trim(),
    'color': color,
    if (cond != null && cond!.isNotEmpty) 'cond': cond,
    'qty': qty,
    'fx': yen,
    if (invoiceYen != null) 'invoice_fx': invoiceYen,
    'ws': ws,
    'rt': rt,
  };

  @override
  bool operator ==(Object other) =>
      other is NkNewsRow && mapEquals(toJson(''), other.toJson(''));

  @override
  int get hashCode => Object.hashAll(toJson('').values);
}

/// Loại hàng để chọn / nhận diện theo tên (web `KindRef`).
typedef NkKindRef = ({String id, String label});

/// Mười hai cột của lưới theo thứ tự thiết kế (web `LOT_GRID_KEYS`).
enum NkGridCol {
  kind('Loại hàng'),
  brand('Hãng'),
  model('Model'),
  serial('Serial'),
  color('Màu sắc'),
  size('Size'),
  pedal('Pedal'),
  yen('Giá Yên thực tế'),
  invoiceYen('Giá Invoice (JPY)'),
  ws('Giá sỉ (đ)'),
  rt('Giá lẻ (đ)'),
  retailOnly('Bán lẻ');

  const NkGridCol(this.label);
  final String label;

  /// Nhãn theo ngoại tệ của lô (đa ngành Đợt 4): JPY / thiếu mã giữ chữ cũ
  /// ("Giá Yên thực tế", "Giá Invoice (JPY)"); mã khác "Giá thực tế (USD)",
  /// "Giá Invoice (USD)".
  String labelFor(String? currency) => switch (this) {
    yen => nkFxColLabel('yen', label, currency),
    invoiceYen => nkFxColLabel('invoice_yen', label, currency),
    _ => label,
  };

  bool get money =>
      this == yen || this == invoiceYen || this == ws || this == rt;

  /// Cột sắp theo số (thiết kế `NUMC`).
  bool get numeric => money || this == size || this == pedal;
}

/// Một cột tệp mẫu / nhận diện tiêu đề (web `LOT_IMPORT_COLUMNS`).
typedef NkImportCol = ({
  String key,
  String label,
  bool required,
  List<String> aliases,
});

const nkLotImportColumns = <NkImportCol>[
  (
    key: 'kind',
    label: 'Loại hàng',
    required: false,
    aliases: ['Loại', 'Kind', 'Category'],
  ),
  (
    key: 'brand',
    label: 'Hãng',
    required: false,
    aliases: ['Brand', 'Maker', 'Hãng sản xuất'],
  ),
  (
    key: 'model',
    label: 'Model',
    required: true,
    aliases: ['Tên hàng', 'Model / tên hàng'],
  ),
  (
    key: 'serial',
    label: 'Serial',
    required: false,
    aliases: ['Số serial', 'Seri', 'S/N'],
  ),
  (key: 'color', label: 'Màu sắc', required: false, aliases: ['Màu', 'Color']),
  (key: 'size', label: 'Size', required: false, aliases: ['Kích thước', 'Cỡ']),
  (key: 'pedal', label: 'Pedal', required: false, aliases: ['Số pedal']),
  (
    key: 'qty',
    label: 'Số lượng',
    required: false,
    aliases: ['SL', 'Qty', 'Quantity'],
  ),
  (
    key: 'yen',
    label: 'Giá Yên thực tế',
    required: false,
    aliases: ['Giá Yên', 'Giá yên', 'Yen', 'Giá Yên / chiếc', 'Giá nhập'],
  ),
  (
    key: 'invoice_yen',
    label: 'Giá Invoice (JPY)',
    required: false,
    aliases: ['Giá Invoice', 'Invoice JPY', 'Invoice'],
  ),
  (
    key: 'ws',
    label: 'Giá sỉ (đ)',
    required: false,
    aliases: ['Giá sỉ', 'Wholesale'],
  ),
  (
    key: 'rt',
    label: 'Giá lẻ (đ)',
    required: false,
    aliases: ['Giá lẻ', 'Retail'],
  ),
  (
    key: 'retail_only',
    label: 'Dành bán lẻ',
    required: false,
    aliases: ['Bán lẻ', 'Chỉ bán lẻ', 'Retail only'],
  ),
];

/// Tên tệp mẫu + tên tab (web `lotNk.templateFile` / `templateSheet`).
const nkLotTemplateFile = 'mau-hang-cua-lo.xlsx';
const nkLotTemplateSheet = 'Hàng của lô';

/// Số từ ô Excel: "1.200.000", "¥120,000", "38 000 000 ₫" → số nguyên; trống →
/// null (web `cellMoney`).
int? nkCellMoney(Object? v) {
  if (v == null) return null;
  if (v is num) return v.isFinite ? v.round() : null;
  final digits = '$v'.replaceAll(RegExp(r'[^\d-]'), '');
  if (digits.isEmpty || digits == '-') return null;
  return int.tryParse(digits);
}

/// Ô giá ngoại tệ dán / nhập tệp (đa ngành Đợt 4): số theo đơn vị LỚN →
/// số nguyên đơn vị nhỏ ([exponent] của lô). Exponent 0 (JPY) = [nkCellMoney]
/// y như cũ; mã khác `12,34` / `12.34` / 12.34 → 1234.
int? nkCellFx(Object? v, int exponent) {
  if (exponent <= 0) return nkCellMoney(v);
  if (v == null) return null;
  if (v is num) {
    if (!v.isFinite) return null;
    var p = 1;
    for (var i = 0; i < exponent; i++) {
      p *= 10;
    }
    return (v * p).round();
  }
  return FxMoney.parse('$v', null, exponent: exponent);
}

/// Nhãn cột tiền ngoại tệ (`yen` · `invoice_yen`) theo mã của lô; JPY / thiếu
/// mã → [fallback] (chữ cũ).
String nkFxColLabel(String key, String fallback, String? currency) {
  if (FxMoney.isLegacy(currency)) return fallback;
  return switch (key) {
    'yen' => 'Giá thực tế ($currency)',
    'invoice_yen' => 'Giá Invoice ($currency)',
    _ => fallback,
  };
}

const _trueWords = {
  'x',
  'co',
  '1',
  'true',
  'yes',
  'y',
  '✓',
  'v',
  'ban le',
  'chi ban le',
};

/// Ô "Bán lẻ": x / có / 1 / true… → đúng (web `cellBool`).
bool nkCellBool(Object? v) {
  if (v == null) return false;
  if (v is num) return v != 0;
  return _trueWords.contains(_norm('$v'));
}

String? _findKind(List<NkKindRef> kinds, String name) {
  final k = _norm(name);
  if (k.isEmpty) return null;
  return kinds.where((x) => _norm(x.label) == k).firstOrNull?.id;
}

/// Gán một giá trị dán / gõ vào đúng ô của dòng cây (web `setCell`).
NkItemRow nkSetCell(
  NkItemRow row,
  NkGridCol col,
  Object? v,
  List<NkKindRef> unitKinds, {
  int fxExponent = 0,
}) {
  switch (col) {
    case NkGridCol.kind:
      final id = _findKind(unitKinds, _text(v));
      return id == null ? row : row.copyWith(kindId: id);
    case NkGridCol.retailOnly:
      return row.copyWith(retailOnly: nkCellBool(v));
    case NkGridCol.yen:
      return row.copyWith(yen: () => nkCellFx(v, fxExponent));
    case NkGridCol.invoiceYen:
      return row.copyWith(invoiceYen: () => nkCellFx(v, fxExponent));
    case NkGridCol.ws:
      return row.copyWith(ws: () => nkCellMoney(v));
    case NkGridCol.rt:
      return row.copyWith(rt: () => nkCellMoney(v));
    case NkGridCol.model:
      return row.copyWith(model: _text(v));
    case NkGridCol.brand:
      return row.copyWith(brand: () => _orNull(_text(v)));
    case NkGridCol.serial:
      return row.copyWith(serial: () => _orNull(_text(v)));
    case NkGridCol.color:
      return row.copyWith(color: () => _orNull(_text(v)));
    case NkGridCol.size:
      return row.copyWith(size: () => _orNull(_text(v)));
    case NkGridCol.pedal:
      return row.copyWith(pedal: () => _orNull(_text(v)));
  }
}

/// Văn bản clipboard (TSV của Excel) → bảng ô; bỏ dòng trống cuối (web
/// `parseClipboard`).
List<List<String>> nkParseClipboard(String raw) {
  final lines = raw.replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n');
  while (lines.isNotEmpty && lines.last.trim().isEmpty) {
    lines.removeLast();
  }
  return [for (final l in lines) l.split('\t')];
}

/// Văn bản dán có dạng bảng (có tab hoặc nhiều dòng)?
bool nkLooksTabular(String raw) {
  final t = raw.replaceFirst(RegExp(r'\r?\n$'), '');
  return t.contains('\t') || t.contains('\n');
}

NkItemRow nkBlankItem(String kindId) => NkItemRow(kindId: kindId);

/// Dán theo ô (không có dòng tiêu đề): bắt đầu ở dòng [row], cột [col] của
/// [NkGridCol]; tràn xuống thêm dòng mới; cột vượt quá bỏ qua (web
/// `pasteCells`).
({List<NkItemRow> items, int pasted, int added}) nkPasteCells(
  List<NkItemRow> items,
  List<List<String>> table,
  int row,
  int col,
  List<NkKindRef> unitKinds,
  String defaultKind, {
  int fxExponent = 0,
}) {
  final out = [...items];
  var added = 0;
  for (var r = 0; r < table.length; r++) {
    final at = row + r;
    if (at >= out.length) {
      out.add(nkBlankItem(defaultKind));
      added++;
    }
    var next = out[at];
    for (var c = 0; c < table[r].length; c++) {
      final i = col + c;
      if (i < NkGridCol.values.length) {
        next = nkSetCell(
          next,
          NkGridCol.values[i],
          table[r][c],
          unitKinds,
          fxExponent: fxExponent,
        );
      }
    }
    out[at] = next;
  }
  return (items: out, pasted: table.length, added: added);
}

/// Chuẩn hoá tiêu đề như `Text::norm()` của API (+ bỏ `*`, `:`).
String nkNormHeader(Object? v) => v == null
    ? ''
    : _norm(
        '$v',
      ).replaceAll(RegExp(r'[*:]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();

/// Dòng tiêu đề tìm trong chừng này dòng đầu (web `HEADER_SCAN_ROWS`).
const _headerScanRows = 10;

/// Kết quả khớp tiêu đề (web `ColumnMatch`).
typedef NkColumnMatch = ({int? headerIndex, List<String?> mapping});

/// Dòng tiêu đề = dòng đầu tiên (trong 10 dòng) có đủ cột bắt buộc; không có
/// thì dòng khớp nhiều cột nhất (≥ 2); không dòng nào → `headerIndex` null.
NkColumnMatch nkMatchColumns(List<List<Object?>> rows) {
  final names = <String, String>{};
  for (final c in nkLotImportColumns) {
    for (final n in [
      c.label,
      c.key,
      ...c.aliases,
      // Tiêu đề theo ngoại tệ của lô (tệp mẫu của lô USD…, đa ngành Đợt 4).
      for (final cur in FxMoney.codes) nkFxColLabel(c.key, c.label, cur),
    ]) {
      final k = nkNormHeader(n);
      if (k.isNotEmpty) names.putIfAbsent(k, () => c.key);
    }
  }
  List<String?> mapRow(List<Object?> row) {
    final used = <String>{};
    return [
      for (final cell in row)
        switch (names[nkNormHeader(cell)]) {
          final String k when used.add(k) => k,
          _ => null,
        },
    ];
  }

  final required = [
    for (final c in nkLotImportColumns)
      if (c.required) c.key,
  ];
  ({int index, List<String?> mapping, int matched})? best;
  final scan = rows.length < _headerScanRows ? rows.length : _headerScanRows;
  for (var i = 0; i < scan; i++) {
    final mapping = mapRow(rows[i]);
    final matched = mapping.whereType<String>().length;
    if (matched > 0 && required.every(mapping.contains)) {
      return (headerIndex: i, mapping: mapping);
    }
    if (matched >= 2 && (best == null || matched > best.matched)) {
      best = (index: i, mapping: mapping, matched: matched);
    }
  }
  return best == null
      ? (headerIndex: null, mapping: const <String?>[])
      : (headerIndex: best.index, mapping: best.mapping);
}

/// Bảng có dòng tiêu đề chứa cột Model (web `tableHasHeader`).
bool nkTableHasHeader(List<List<Object?>> table) {
  final m = nkMatchColumns(table);
  return m.headerIndex != null && m.mapping.contains('model');
}

/// Kết quả đọc bảng có tiêu đề (web `ImportedRows`).
typedef NkImported = ({
  List<NkItemRow> units,
  List<NkNewsRow> news,
  int noSerial,
});

/// Bảng có dòng tiêu đề → cây + hàng mới. Dòng có "Loại hàng" là loại theo số
/// lượng thành hàng mới (Số lượng mặc định 1); còn lại là cây. Không thấy cột
/// Model → null (web `rowsFromSheet`).
NkImported? nkRowsFromSheet(
  List<List<Object?>> rows,
  List<NkKindRef> unitKinds,
  List<NkKindRef> qtyKinds,
  String defaultKind, {
  int fxExponent = 0,
}) {
  final match = nkMatchColumns(rows);
  final header = match.headerIndex;
  if (header == null || !match.mapping.contains('model')) return null;
  final units = <NkItemRow>[];
  final news = <NkNewsRow>[];
  var noSerial = 0;
  for (var i = header + 1; i < rows.length; i++) {
    final cells = rows[i];
    final r = <String, Object?>{};
    for (var c = 0; c < match.mapping.length; c++) {
      final key = match.mapping[c];
      if (key == null) continue;
      final v = c < cells.length ? cells[c] : null;
      r[key] = v is String ? (v.trim().isEmpty ? null : v.trim()) : v;
    }
    final model = _text(r['model']);
    if (model.isEmpty) continue;
    final newKind = _findKind(qtyKinds, _text(r['kind']));
    if (newKind != null) {
      final q = nkCellMoney(r['qty']) ?? 1;
      news.add(
        NkNewsRow(
          kindId: newKind,
          brand: _orNull(_text(r['brand'])),
          model: model,
          color: _orNull(_text(r['color'])),
          qty: q < 1 ? 1 : q,
          yen: nkCellFx(r['yen'], fxExponent),
          ws: nkCellMoney(r['ws']),
          rt: nkCellMoney(r['rt']),
        ),
      );
      continue;
    }
    var row = nkBlankItem(
      _findKind(unitKinds, _text(r['kind'])) ?? defaultKind,
    );
    for (final col in NkGridCol.values) {
      if (col == NkGridCol.kind) continue;
      final key = _importKey(col);
      if (!r.containsKey(key)) continue;
      row = nkSetCell(row, col, r[key], unitKinds, fxExponent: fxExponent);
    }
    if ((row.serial ?? '').isEmpty) noSerial++;
    units.add(row);
  }
  return (units: units, news: news, noSerial: noSerial);
}

String _importKey(NkGridCol c) => switch (c) {
  NkGridCol.invoiceYen => 'invoice_yen',
  NkGridCol.retailOnly => 'retail_only',
  _ => c.name,
};

/// Kết quả gộp (web `MergeResult`).
typedef NkMerge = ({
  List<NkItemRow> items,
  List<NkNewsRow> news,
  int added,
  int updated,
  int newsAdded,
  int newsUpdated,
});

/// Gộp dòng nhập vào lưới: cây cùng serial → cập nhật ô có giá trị, giữ
/// `iid` / đặt trước; khác → thêm. Hàng mới cùng hãng + model + màu → cập
/// nhật; khác → thêm. Dòng trống ở lưới bị bỏ (web `mergeImported`).
NkMerge nkMergeImported(
  List<NkItemRow> items,
  List<NkNewsRow> news,
  NkImported imp,
) {
  final outItems = [
    for (final i in items)
      if (i.model.trim().isNotEmpty || i.iid != null) i,
  ];
  final bySerial = <String, int>{};
  for (var n = 0; n < outItems.length; n++) {
    final k = nkSerialKey(outItems[n].serial);
    if (k.isNotEmpty) bySerial[k] = n;
  }
  var added = 0;
  var updated = 0;
  for (final u in imp.units) {
    final k = nkSerialKey(u.serial);
    final at = k.isEmpty ? null : bySerial[k];
    if (at == null) {
      outItems.add(u);
      if (k.isNotEmpty) bySerial[k] = outItems.length - 1;
      added++;
      continue;
    }
    final p = outItems[at];
    String? keep(String? nv, String? old) => (nv ?? '').isEmpty ? old : nv;
    outItems[at] = NkItemRow(
      iid: p.iid,
      kindId: u.kindId.isEmpty ? p.kindId : u.kindId,
      brand: keep(u.brand, p.brand),
      model: u.model.isEmpty ? p.model : u.model,
      serial: keep(u.serial, p.serial),
      color: keep(u.color, p.color),
      size: keep(u.size, p.size),
      pedal: keep(u.pedal, p.pedal),
      yen: u.yen ?? p.yen,
      invoiceYen: u.invoiceYen ?? p.invoiceYen,
      ws: u.ws ?? p.ws,
      rt: u.rt ?? p.rt,
      retailOnly: u.retailOnly,
      hasPre: p.hasPre,
      attrs: p.attrs,
    );
    updated++;
  }
  final outNews = [
    for (final n in news)
      if (n.model.trim().isNotEmpty || n.nid != null) n,
  ];
  var newsAdded = 0;
  var newsUpdated = 0;
  for (final n in imp.news) {
    final at = outNews.indexWhere((x) => x.key == n.key);
    if (at < 0) {
      outNews.add(n);
      newsAdded++;
    } else {
      final p = outNews[at];
      outNews[at] = NkNewsRow(
        nid: p.nid,
        kindId: n.kindId,
        brand: n.brand,
        model: n.model,
        color: n.color,
        qty: n.qty,
        yen: n.yen,
        ws: n.ws,
        rt: n.rt,
      );
      newsUpdated++;
    }
  }
  return (
    items: outItems,
    news: outNews,
    added: added,
    updated: updated,
    newsAdded: newsAdded,
    newsUpdated: newsUpdated,
  );
}

/// Chỉ số các dòng có serial trùng: trùng nhau trong lưới, hoặc trùng serial
/// máy chủ báo đã có ([taken], khoá [nkSerialKey]). Serial trống không tính.
Set<int> nkDuplicateSerialRows(List<NkItemRow> items, [Set<String>? taken]) {
  final seen = <String, List<int>>{};
  for (var n = 0; n < items.length; n++) {
    final k = nkSerialKey(items[n].serial);
    if (k.isNotEmpty) (seen[k] ??= []).add(n);
  }
  return {
    for (final e in seen.entries)
      if (e.value.length > 1 || (taken?.contains(e.key) ?? false)) ...e.value,
  };
}

/// Dòng đầu tiên cùng serial với dòng [n] (để nói "trùng dòng 9"), hoặc null.
int? nkDuplicateOf(List<NkItemRow> items, int n) {
  final k = nkSerialKey(items[n].serial);
  if (k.isEmpty) return null;
  for (var i = 0; i < items.length; i++) {
    if (i != n && nkSerialKey(items[i].serial) == k) return i;
  }
  return null;
}

/// Chuyển dòng [from] tới vị trí [to]; ngoài biên trả nguyên (web `moveRowTo`).
List<T> nkMoveRowTo<T>(List<T> list, int from, int to) {
  if (from == to ||
      from < 0 ||
      to < 0 ||
      from >= list.length ||
      to >= list.length) {
    return list;
  }
  final out = [...list];
  final row = out.removeAt(from);
  out.insert(to, row);
  return out;
}

/// Mục danh mục dùng để điền lưới (`GET /kho/catalog`).
typedef NkCatalogRef = ({
  String? kindId,
  String? brand,
  String? model,
  String? size,
  String? pedal,
  int? ws,
  int? rt,
});

/// "Điền theo danh mục": dòng có Hãng + Model khớp một mục được điền các ô ĐANG
/// TRỐNG — loại hàng (chỉ loại theo từng cây), size, pedal, giá sỉ, giá lẻ (web
/// `fillFromCatalog`).
({List<NkItemRow> items, int matched, int filled}) nkFillFromCatalog(
  List<NkItemRow> items,
  List<NkCatalogRef> catalog,
  List<NkKindRef> unitKinds,
) {
  String key(String? b, String? m) =>
      '${_text(b).toLowerCase()}|${_text(m).toLowerCase()}';
  final byKey = <String, NkCatalogRef>{};
  for (final c in catalog) {
    if (_text(c.brand).isEmpty || _text(c.model).isEmpty) continue;
    byKey.putIfAbsent(key(c.brand, c.model), () => c);
  }
  final unitIds = {for (final k in unitKinds) k.id};
  bool blank(Object? v) => v == null || (v is String && v.trim().isEmpty);
  var matched = 0;
  var filled = 0;
  final out = [
    for (final row in items)
      () {
        if (_text(row.brand).isEmpty || row.model.trim().isEmpty) return row;
        final c = byKey[key(row.brand, row.model)];
        if (c == null) return row;
        matched++;
        var changed = false;
        var next = row;
        if (blank(row.kindId) &&
            c.kindId != null &&
            unitIds.contains(c.kindId)) {
          next = next.copyWith(kindId: c.kindId);
          changed = true;
        }
        if (blank(row.size) && !blank(c.size)) {
          next = next.copyWith(size: () => c.size);
          changed = true;
        }
        if (blank(row.pedal) && !blank(c.pedal)) {
          next = next.copyWith(pedal: () => c.pedal);
          changed = true;
        }
        if (row.ws == null && c.ws != null) {
          next = next.copyWith(ws: () => c.ws);
          changed = true;
        }
        if (row.rt == null && c.rt != null) {
          next = next.copyWith(rt: () => c.rt);
          changed = true;
        }
        if (changed) filled++;
        return next;
      }(),
  ];
  return (items: filled > 0 ? out : items, matched: matched, filled: filled);
}

/// Chỉ số dòng khớp ô tìm (model, serial, hãng, màu — bỏ dấu); trống = mọi
/// dòng (web `filterRows`).
List<int> nkFilterRows(List<NkItemRow> items, String q) {
  final term = _norm(q);
  return [
    for (var n = 0; n < items.length; n++)
      if (term.isEmpty ||
          [
            items[n].model,
            items[n].serial,
            items[n].brand,
            items[n].color,
          ].any((x) => _norm(x).contains(term)))
        n,
  ];
}

/// Giá trị hiển thị của một ô để sắp theo cột (web `gridCellValue`).
String nkGridCellValue(
  NkItemRow it,
  NkGridCol col,
  String Function(String id) kindLabel,
) => switch (col) {
  NkGridCol.kind => it.kindId.isEmpty ? '' : kindLabel(it.kindId),
  NkGridCol.retailOnly => it.retailOnly ? 'Có' : 'Không',
  NkGridCol.brand => it.brand ?? '',
  NkGridCol.model => it.model.trim(),
  NkGridCol.serial => it.serial ?? '',
  NkGridCol.color => it.color ?? '',
  NkGridCol.size => it.size ?? '',
  NkGridCol.pedal => it.pedal ?? '',
  NkGridCol.yen => it.yen?.toString() ?? '',
  NkGridCol.invoiceYen => it.invoiceYen?.toString() ?? '',
  NkGridCol.ws => it.ws?.toString() ?? '',
  NkGridCol.rt => it.rt?.toString() ?? '',
};

num _num(String s) => num.tryParse(s.replaceAll(RegExp(r'[^\d.-]'), '')) ?? 0;

/// Sắp cả lưới theo một cột (thứ tự này lưu cùng lô): ô trống luôn ở cuối;
/// dòng bằng nhau giữ thứ tự cũ (web `sortItemsBy`).
List<NkItemRow> nkSortItemsBy(
  List<NkItemRow> items,
  NkGridCol col,
  int dir,
  String Function(String id) kindLabel,
) {
  final rows = [
    for (var n = 0; n < items.length; n++)
      (it: items[n], n: n, v: nkGridCellValue(items[n], col, kindLabel)),
  ];
  rows.sort((x, y) {
    if (x.v.isEmpty != y.v.isEmpty) return x.v.isEmpty ? 1 : -1;
    final c = col.numeric
        ? _num(x.v).compareTo(_num(y.v))
        : _norm(x.v).compareTo(_norm(y.v));
    return c * dir != 0 ? c * dir : x.n - y.n;
  });
  return [for (final r in rows) r.it];
}

/// Dòng hàng mới trùng (cùng hãng + model + màu): tên dòng trùng đầu, hoặc
/// null (web `duplicateNews`).
String? nkDuplicateNews(List<NkNewsRow> news) {
  final seen = <String>{};
  for (final n in news) {
    if (n.model.trim().isEmpty) continue;
    if (!seen.add(n.key)) {
      return [
        n.brand,
        n.model,
        n.color,
      ].where((s) => (s ?? '').isNotEmpty).join(' ');
    }
  }
  return null;
}

/// Bảng tệp mẫu: tiêu đề theo [nkLotImportColumns] + dòng ví dụ dựng từ
/// danh sách loại hàng của công ty (hoặc trung tính khi vắng).
List<List<Object?>> nkTemplateTable({
  String? currency,
  List<KhoKind>? kinds,
  String? unitKindName,
  String? qtyKindName,
}) {
  final unitKind =
      unitKindName ??
      kinds?.where((k) => !k.byQty).firstOrNull?.name ??
      'Hàng theo mã';
  final qtyKind =
      qtyKindName ??
      kinds?.where((k) => k.byQty).firstOrNull?.name ??
      'Hàng theo số lượng';
  final examples = <Map<String, Object>>[
    {
      'kind': unitKind,
      'brand': 'Hãng A',
      'model': 'MODEL-01',
      'serial': 'SN-00001',
      'color': 'Đen',
      'yen': 120000,
      'invoice_yen': 100000,
      'ws': 35000000,
      'rt': 41000000,
    },
    {
      'kind': qtyKind,
      'brand': 'Hãng B',
      'model': 'MODEL-02',
      'color': 'Trắng',
      'qty': 20,
      'yen': 52000,
      'ws': 13500000,
      'rt': 15900000,
    },
  ];
  return [
    [
      for (final c in nkLotImportColumns)
        nkFxColLabel(c.key, c.label, currency),
    ],
    for (final ex in examples) [for (final c in nkLotImportColumns) ex[c.key]],
  ];
}

/// Đọc tệp bảng tính đã chọn → hàng của lô (tab đầu). Không có cột Model →
/// null; tệp hỏng / .xls cũ → ném lỗi của `readSheetFile`.
NkImported? nkRowsFromFile(
  String name,
  List<int> bytes,
  List<NkKindRef> unitKinds,
  List<NkKindRef> qtyKinds,
  String defaultKind, {
  int fxExponent = 0,
}) => nkRowsFromSheet(
  readSheetFile(name, bytes).rows,
  unitKinds,
  qtyKinds,
  defaultKind,
  fxExponent: fxExponent,
);
