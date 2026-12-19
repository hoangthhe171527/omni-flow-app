import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../../core/search/omni_fold.dart';
import '../../../core/utils/json.dart';
import 'kho_models.dart';

/// Nhập tồn kho từ Excel (KH-23, KHO-4) — phần thuần, chép web
/// `domain/stock-import.ts` + `stock-import-grid.ts`: khớp tiêu đề tệp với
/// cột của mẫu (nhãn hoặc tên khác `aliases` của `GET /kho/imports/template
/// ?format=json`), dựng `rows` gửi API, dán có / không tiêu đề, kiểm dòng tại
/// máy, gộp kết quả kiểm của máy chủ, tính lại số sẽ nhập theo lựa chọn tạo
/// Loại / Kho mới.

/// Một dòng gửi API: `line` (số dòng trong tệp) + khoá cột đã nhận ra; ô là
/// chuỗi, số hoặc null.
typedef KhoImportRow = Map<String, Object?>;

/// Một cột của mẫu (`columns[]`).
@immutable
class KhoImportColumn {
  const KhoImportColumn({
    required this.key,
    required this.label,
    this.required = false,
    this.aliases = const [],
  });

  factory KhoImportColumn.fromJson(Map<String, dynamic> j) => KhoImportColumn(
    key: j.strOr('key', ''),
    label: j.strOr('label', ''),
    required: j.flag('required'),
    aliases: j.strList('aliases'),
  );

  final String key;
  final String label;
  final bool required;
  final List<String> aliases;
}

/// Mẫu của máy chủ: cột + trần số dòng một lượt.
@immutable
class KhoImportTemplate {
  const KhoImportTemplate({
    this.columns = const [],
    this.maxRows = 5000,
    this.fileName = 'mau-nhap-ton-kho.xlsx',
  });

  factory KhoImportTemplate.fromJson(Map<String, dynamic> j) =>
      KhoImportTemplate(
        columns: j.mapList('columns').map(KhoImportColumn.fromJson).toList(),
        maxRows: j.intOr('max_rows', 5000),
        fileName: j.strOr('file_name', 'mau-nhap-ton-kho.xlsx'),
      );

  final List<KhoImportColumn> columns;
  final int maxRows;
  final String fileName;

  String labelOf(String key) =>
      columns.where((c) => c.key == key).firstOrNull?.label ?? key;

  /// Thêm cột thuộc tính MỚI (Đợt 3c, `05-THUOC-TINH.md` §6) của cây / hàng
  /// theo số lượng ở các loại [kinds], sau cột Số pedal: khoá
  /// `attr:<khoá>`, nhãn = `label` của thuộc tính, tên khác = khoá. Thuộc
  /// tính đã có cột mẫu (Màu sắc, Size, Số pedal) giữ cột cũ. Gói piano / API
  /// cũ → không thêm gì.
  KhoImportTemplate withAttrs(List<KhoKind> kinds) {
    if (columns.isEmpty || kinds.isEmpty) return this;
    final sets = [for (final k in kinds) k.attrs];
    final have = {for (final c in columns) c.key};
    final seen = <String>{};
    final extra = [
      for (final d in [
        ...khoAttrsUnion(sets, KhoAttrOn.unit),
        ...khoAttrsUnion(sets, KhoAttrOn.item),
      ])
        if (!have.contains(d.key) && d.key != 'keys' && seen.add(d.key))
          KhoImportColumn(
            key: '$khoImportAttrPrefix${d.key}',
            label: d.fullLabel,
            aliases: [d.label, d.key],
          ),
    ];
    if (extra.isEmpty) return this;
    final at = columns.indexWhere((c) => c.key == 'pedal');
    final i = at < 0 ? columns.length : at + 1;
    return KhoImportTemplate(
      columns: [...columns.take(i), ...extra, ...columns.skip(i)],
      maxRows: maxRows,
      fileName: fileName,
    );
  }

  /// Cột của lưới: [khoStockGridKeys], cột thuộc tính mới sau Số pedal.
  List<String> get gridKeys {
    final attrs = [
      for (final c in columns)
        if (c.key.startsWith(khoImportAttrPrefix)) c.key,
    ];
    if (attrs.isEmpty) return khoStockGridKeys;
    final i = khoStockGridKeys.indexOf('pedal') + 1;
    return [...khoStockGridKeys.take(i), ...attrs, ...khoStockGridKeys.skip(i)];
  }

  /// Bảng tệp mẫu: tiêu đề (cột bắt buộc có `*`) + hai dòng ví dụ trung lập
  /// (một dòng theo mã/serial, một dòng theo số lượng), theo thứ tự cột.
  List<List<Object?>> table({List<KhoKind> kinds = const []}) {
    final unitKind =
        kinds.where((k) => !k.byQty).firstOrNull?.name ?? 'Hàng theo mã';
    final qtyKind =
        kinds.where((k) => k.byQty).firstOrNull?.name ?? 'Hàng theo số lượng';
    final example = <String, List<Object?>>{
      'kind': [unitKind, qtyKind],
      'brand': ['Hãng A', 'Hãng B'],
      'model': ['MD-01', 'PK-01'],
      'serial': ['SN-0001', null],
      'color': ['Đen', 'Trắng'],
      'size': [null, null],
      'pedal': [null, null],
      'qty': [null, 20],
      'warehouse': ['Kho chính', null],
      'received_at': ['15/10/2026', null],
      'lot': ['LO-01', null],
      'source': ['Nhập khẩu', 'Trong nước'],
      'yen': [126000, null],
      'cost': [23900000, 12000000],
      'ws': [35000000, 13500000],
      'rt': [41000000, 15900000],
    };
    return [
      [for (final c in columns) c.required ? '${c.label}*' : c.label],
      for (var i = 0; i < 2; i++) [for (final c in columns) example[c.key]?[i]],
    ];
  }
}

/// Tìm dòng tiêu đề trong chừng này dòng đầu của tab.
const khoImportHeaderScan = 10;

/// Chuẩn hoá như `Text::norm()` của API: bỏ dấu, chữ thường, gộp khoảng
/// trắng; bỏ dấu `*` (cột bắt buộc của mẫu) và `:`.
String khoNormHeader(Object? v) {
  if (v == null) return '';
  return omniFold(
    '$v',
  ).replaceAll(RegExp(r'[*:]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// Kết quả khớp tiêu đề.
@immutable
class KhoColumnMatch {
  const KhoColumnMatch({
    this.headerIndex,
    this.mapping = const [],
    this.missing = const [],
    this.matched = 0,
  });

  /// Chỉ số dòng tiêu đề trong bảng; null = không thấy.
  final int? headerIndex;

  /// Cột tệp → khoá cột mẫu (null = không dùng).
  final List<String?> mapping;
  final List<KhoImportColumn> missing;
  final int matched;
}

Map<String, String> _lookup(List<KhoImportColumn> columns) {
  final map = <String, String>{};
  for (final c in columns) {
    for (final name in [c.label, c.key, ...c.aliases]) {
      final k = khoNormHeader(name);
      if (k.isNotEmpty) map.putIfAbsent(k, () => c.key);
    }
  }
  return map;
}

List<String?> _mapRow(List<Object?> row, Map<String, String> names) {
  final used = <String>{};
  final out = <String?>[];
  for (final cell in row) {
    final key = names[khoNormHeader(cell)];
    // Hai cột cùng nghĩa: lấy cột đầu, cột sau bỏ.
    if (key == null || !used.add(key)) {
      out.add(null);
    } else {
      out.add(key);
    }
  }
  return out;
}

/// Dòng tiêu đề = dòng đầu (trong [khoImportHeaderScan] dòng) đủ cột bắt
/// buộc; không có thì dòng khớp nhiều cột nhất (≥ 2) để báo thiếu cột nào.
KhoColumnMatch khoMatchColumns(
  List<List<Object?>> rows,
  List<KhoImportColumn> columns,
) {
  final names = _lookup(columns);
  final required = columns.where((c) => c.required).toList();
  ({int index, List<String?> mapping, int matched})? best;
  final scan = rows.length < khoImportHeaderScan
      ? rows.length
      : khoImportHeaderScan;
  for (var i = 0; i < scan; i++) {
    final mapping = _mapRow(rows[i], names);
    final matched = mapping.where((k) => k != null).length;
    final missing = required.where((c) => !mapping.contains(c.key)).toList();
    if (missing.isEmpty && matched > 0) {
      return KhoColumnMatch(
        headerIndex: i,
        mapping: mapping,
        missing: missing,
        matched: matched,
      );
    }
    if (matched >= 2 && (best == null || matched > best.matched)) {
      best = (index: i, mapping: mapping, matched: matched);
    }
  }
  if (best == null) return KhoColumnMatch(missing: required);
  final b = best;
  return KhoColumnMatch(
    headerIndex: b.index,
    mapping: b.mapping,
    missing: required.where((c) => !b.mapping.contains(c.key)).toList(),
    matched: b.matched,
  );
}

bool _blankCell(Object? v) => v == null || (v is String && v.trim().isEmpty);

String _cellText(Object? v) =>
    v == null ? '' : '$v'.replaceAll(RegExp(r'\s+'), ' ').trim();

/// Cột tiền của lưới: số nguyên (bỏ ¥, dấu chấm…).
const _moneyKeys = {'yen', 'cost', 'ws', 'rt'};

bool khoImportMoneyKey(String key) => _moneyKeys.contains(key);

/// Tiền trong ô ("68.500.000", "¥126,000") → số; trống / không đọc được →
/// null (web `cellMoney`).
int? khoCellMoney(Object? v) {
  if (v == null) return null;
  if (v is num) return v.isFinite ? v.round() : null;
  final digits = '$v'.replaceAll(RegExp(r'[^\d-]'), '');
  if (digits.isEmpty || digits == '-') return null;
  return int.tryParse(digits);
}

/// Gán giá trị vào ô: tiền → số, chữ → cắt khoảng trắng; trống → null.
KhoImportRow khoSetCell(KhoImportRow row, String key, Object? v) => {
  ...row,
  key: _moneyKeys.contains(key)
      ? khoCellMoney(v)
      : (_cellText(v).isEmpty ? null : _cellText(v)),
};

/// Các dòng dưới tiêu đề → `rows` gửi API: `line` = số dòng trong tệp
/// ([firstLine] là số dòng của `rows[0]`), chỉ khoá cột đã nhận ra; tiền đã
/// thành số; dòng trống hết bị bỏ.
List<KhoImportRow> khoRowsFromTable(
  List<List<Object?>> rows,
  KhoColumnMatch match, {
  int firstLine = 1,
}) {
  final h = match.headerIndex;
  if (h == null) return const [];
  final out = <KhoImportRow>[];
  for (var i = h + 1; i < rows.length; i++) {
    final cells = rows[i];
    KhoImportRow row = {'line': firstLine + i};
    var any = false;
    for (var c = 0; c < match.mapping.length; c++) {
      final key = match.mapping[c];
      if (key == null) continue;
      final v = c < cells.length ? cells[c] : null;
      if (_blankCell(v)) {
        row[key] = null;
        continue;
      }
      row = _moneyKeys.contains(key)
          ? khoSetCell(row, key, v)
          : {...row, key: v is String ? v.trim() : v};
      any = true;
    }
    if (any) out.add(row);
  }
  return out;
}

/// Tiền tố khoá cột thuộc tính mới trong dòng của app (`attr:<khoá>`); gửi
/// đi thành `rows[].attrs` ([khoImportWireRow]).
const khoImportAttrPrefix = 'attr:';

/// Dòng gửi API (`/kho/imports/preview`, `/kho/imports`): ô `attr:<khoá>`
/// gom vào `attrs` (bỏ ô trống); dòng không có cột thuộc tính giữ nguyên.
KhoImportRow khoImportWireRow(KhoImportRow row) {
  if (!row.keys.any((k) => k.startsWith(khoImportAttrPrefix))) return row;
  final attrs = <String, Object?>{};
  final out = <String, Object?>{};
  for (final MapEntry(:key, :value) in row.entries) {
    if (!key.startsWith(khoImportAttrPrefix)) {
      out[key] = value;
    } else if (!_blankCell(value)) {
      attrs[key.substring(khoImportAttrPrefix.length)] = value;
    }
  }
  if (attrs.isNotEmpty) out['attrs'] = attrs;
  return out;
}

/// Thân xem trước / nhập: [khoImportWireRow] cho từng dòng của `rows`.
Map<String, Object?> khoImportWireBody(Map<String, Object?> body) {
  final rows = body['rows'];
  if (rows is! List) return body;
  return {
    ...body,
    'rows': [
      for (final r in rows) r is Map<String, Object?> ? khoImportWireRow(r) : r,
    ],
  };
}

/// Cột của lưới theo thứ tự thiết kế (dán theo ô đi theo thứ tự này).
const khoStockGridKeys = [
  'kind',
  'brand',
  'model',
  'serial',
  'color',
  'size',
  'pedal',
  'lot',
  'yen',
  'cost',
  'ws',
  'rt',
];

int _lineOf(KhoImportRow r) => (r['line'] as num?)?.toInt() ?? 0;

/// Số dòng mới kế tiếp (dòng 1 là tiêu đề).
int khoNextLine(List<KhoImportRow> rows) =>
    rows.fold<int>(1, (m, r) => _lineOf(r) > m ? _lineOf(r) : m) + 1;

/// Dòng chưa có ô nào.
bool khoBlankRow(KhoImportRow r) =>
    r.entries.every((e) => e.key == 'line' || _cellText(e.value).isEmpty);

/// Văn bản dán từ Excel → bảng ô (bỏ dòng trống cuối).
List<List<String>> khoParseClipboard(String raw) {
  final lines = raw.replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n');
  while (lines.isNotEmpty && lines.last.trim().isEmpty) {
    lines.removeLast();
  }
  return [for (final l in lines) l.split('\t')];
}

/// Có dạng bảng (có tab hoặc nhiều dòng)?
bool khoLooksTabular(String raw) {
  final t = raw.replaceFirst(RegExp(r'\r?\n$'), '');
  return t.contains('\t') || t.contains('\n');
}

/// Bảng dán có dòng tiêu đề chứa cột Model → kết quả khớp; không → null
/// (dán theo ô).
KhoColumnMatch? khoPastedHeader(
  List<List<Object?>> table,
  List<KhoImportColumn> columns,
) {
  final m = khoMatchColumns(table, columns);
  return m.headerIndex != null && m.mapping.contains('model') ? m : null;
}

/// Dán có tiêu đề: thêm dòng vào cuối (dòng trống bị thay), đánh số tiếp.
({List<KhoImportRow> rows, int added}) khoAppendPasted(
  List<KhoImportRow> rows,
  List<List<Object?>> table,
  KhoColumnMatch match,
) {
  final kept = rows.where((r) => !khoBlankRow(r)).toList();
  var line = khoNextLine(rows);
  final added = [
    for (final r in khoRowsFromTable(table, match)) {...r, 'line': line++},
  ];
  return (rows: [...kept, ...added], added: added.length);
}

/// Dán theo ô (không tiêu đề): bắt đầu ở dòng [row], cột [col] (chỉ số
/// trong [keys] — mặc định [khoStockGridKeys]; có cột thuộc tính thì
/// [KhoImportTemplate.gridKeys]); tràn xuống thêm dòng mới; cột vượt quá bỏ
/// qua.
({List<KhoImportRow> rows, int added}) khoPasteCells(
  List<KhoImportRow> rows,
  List<List<Object?>> table,
  int row,
  int col, {
  List<String> keys = khoStockGridKeys,
}) {
  final out = [...rows];
  var line = khoNextLine(rows);
  var added = 0;
  for (var r = 0; r < table.length; r++) {
    final at = row + r;
    if (at >= out.length) {
      out.add({'line': line++});
      added++;
    }
    var next = out[at];
    for (var c = 0; c < table[r].length; c++) {
      final i = col + c;
      if (i >= keys.length) break;
      next = khoSetCell(next, keys[i], table[r][c]);
    }
    out[at] = next;
  }
  return (rows: out, added: added);
}

/// Lý do một dòng bị bỏ qua.
sealed class KhoRowIssue {
  const KhoRowIssue();
}

/// Thiếu cột bắt buộc ([fields] = nhãn cột).
class KhoRowMissing extends KhoRowIssue {
  const KhoRowMissing(this.fields);
  final List<String> fields;
}

/// Serial trùng dòng [line] trong lưới.
class KhoRowDupFile extends KhoRowIssue {
  const KhoRowDupFile(this.line);
  final int line;
}

/// Serial đã có trong kho (máy chủ kiểm).
class KhoRowExists extends KhoRowIssue {
  const KhoRowExists();
}

/// Lỗi máy chủ báo cho dòng (ô không đọc được…).
class KhoRowServer extends KhoRowIssue {
  const KhoRowServer(this.message);
  final String message;
}

/// Câu của lý do (web `grid.issue.*`); [indexOf]: số thứ tự dòng trên lưới
/// theo `line` (dòng trùng nêu số thứ tự).
String khoRowIssueText(KhoRowIssue x, [int Function(int line)? indexOf]) =>
    switch (x) {
      KhoRowMissing(:final fields) => 'Thiếu ${fields.join(', ')}',
      KhoRowDupFile(:final line) => 'Trùng dòng ${indexOf?.call(line) ?? line}',
      KhoRowExists() => 'Đã có trong kho',
      KhoRowServer(:final message) => message,
    };

/// Khoá serial như web `serialKey`: bỏ dấu, chữ thường, bỏ khoảng trắng.
String khoSerialKey(Object? s) =>
    omniFold(_cellText(s)).replaceAll(RegExp(r'\s+'), '');

/// Kiểm tại máy: dòng trống bỏ qua lặng; thiếu cột bắt buộc; serial trùng
/// dòng trước trong lưới.
Map<int, KhoRowIssue> khoLocalIssues(
  List<KhoImportRow> rows,
  List<KhoImportColumn> columns,
) {
  final required = columns.where((c) => c.required).toList();
  final issues = <int, KhoRowIssue>{};
  final seen = <String, int>{};
  for (final r in rows) {
    if (khoBlankRow(r)) continue;
    final missing = [
      for (final c in required)
        if (_cellText(r[c.key]).isEmpty) c.label,
    ];
    if (missing.isNotEmpty) {
      issues[_lineOf(r)] = KhoRowMissing(missing);
      continue;
    }
    final k = khoSerialKey(r['serial']);
    if (k.isEmpty) continue;
    final first = seen[k];
    if (first != null) {
      issues[_lineOf(r)] = KhoRowDupFile(first);
    } else {
      seen[k] = _lineOf(r);
    }
  }
  return issues;
}

/// Dòng gửi máy chủ kiểm (không trống, không lỗi tại máy).
List<KhoImportRow> khoRowsToVerify(
  List<KhoImportRow> rows,
  Map<int, KhoRowIssue> local,
) => [
  for (final r in rows)
    if (!khoBlankRow(r) && !local.containsKey(_lineOf(r))) r,
];

/// Chữ ký dòng lúc gửi kiểm (dòng sửa sau đó thì kết quả cũ không dùng).
String khoRowSig(KhoImportRow r) => jsonEncode(r);

/// Kết quả kiểm của máy chủ cho một dòng.
typedef KhoRowVerdict = ({String status, String? message, String sig});

/// Kết quả kiểm lưới.
typedef KhoGridCheck = ({
  Map<int, KhoRowIssue> issues,
  List<KhoImportRow> valid,
  int skipped,
});

/// Gộp kiểm tại máy với kết quả máy chủ ([verdicts] theo `line`, chỉ dùng
/// khi dòng chưa đổi): serial đã có trong kho / trùng trong tệp / lỗi máy
/// chủ → bỏ qua. Dòng trống không tính.
KhoGridCheck khoCheckGrid(
  List<KhoImportRow> rows,
  List<KhoImportColumn> columns,
  Map<int, KhoRowVerdict> verdicts,
) {
  final issues = khoLocalIssues(rows, columns);
  final valid = <KhoImportRow>[];
  for (final r in rows) {
    final line = _lineOf(r);
    if (khoBlankRow(r) || issues.containsKey(line)) continue;
    final v = verdicts[line];
    if (v != null && v.sig == khoRowSig(r)) {
      if (v.status == 'skip_serial_exists') {
        issues[line] = const KhoRowExists();
        continue;
      }
      if (v.status == 'error' || v.status == 'skip_serial_dup_file') {
        issues[line] = KhoRowServer(v.message ?? '');
        continue;
      }
    }
    valid.add(r);
  }
  return (issues: issues, valid: valid, skipped: issues.length);
}

// ------------------------------------------------------------ xem trước

/// Một dòng của xem trước (`rows[]`).
@immutable
class KhoImportPreviewRow {
  const KhoImportPreviewRow({
    required this.line,
    required this.status,
    this.message,
    this.kindName = '',
    this.kindNew = false,
    this.warehouseName = '',
    this.warehouseNew = false,
    this.brand = '',
    this.model = '',
    this.serial = '',
    this.qty = 1,
    this.cost,
  });

  factory KhoImportPreviewRow.fromJson(Map<String, dynamic> j) =>
      KhoImportPreviewRow(
        line: j.intOr('line'),
        status: j.strOr('status', 'error'),
        message: j.str('message'),
        kindName: j.strOr('kind_name', ''),
        kindNew: j.flag('kind_new'),
        warehouseName: j.strOr('warehouse_name', ''),
        warehouseNew: j.flag('warehouse_new'),
        brand: j.strOr('brand', ''),
        model: j.strOr('model', ''),
        serial: j.strOr('serial', ''),
        qty: j.intOr('qty', 1),
        cost: j.dbl('cost')?.round(),
      );

  final int line;

  /// `unit_new` · `qty_in` · `skip_serial_dup_file` · `skip_serial_exists`
  /// · `error`.
  final String status;
  final String? message;
  final String kindName;
  final bool kindNew;
  final String warehouseName;
  final bool warehouseNew;
  final String brand;
  final String model;
  final String serial;
  final int qty;
  final int? cost;

  bool get ready => status == 'unit_new' || status == 'qty_in';

  String get name => [brand, model].where((s) => s.trim().isNotEmpty).join(' ');
}

/// Loại hàng mới trong tệp.
typedef KhoImportNewKind = ({String name, String guess, int rows});

/// Kho mới trong tệp.
typedef KhoImportNewWarehouse = ({String name, int rows});

/// `POST /kho/imports/preview`.
@immutable
class KhoImportPreview {
  const KhoImportPreview({
    this.date = '',
    this.periodLocked,
    this.canSettings = false,
    this.canCost = false,
    this.rows = const [],
    this.newKinds = const [],
    this.newWarehouses = const [],
  });

  factory KhoImportPreview.fromJson(Map<String, dynamic> j) {
    final can = j.child('can');
    return KhoImportPreview(
      date: j.strOr('date', ''),
      periodLocked: j.str('period_locked'),
      canSettings: can.flag('settings'),
      canCost: can.flag('cost'),
      rows: j.mapList('rows').map(KhoImportPreviewRow.fromJson).toList(),
      newKinds: [
        for (final k in j.mapList('new_kinds'))
          (
            name: k.strOr('name', ''),
            guess: k.strOr('guess', 'unit'),
            rows: k.intOr('rows'),
          ),
      ],
      newWarehouses: [
        for (final w in j.mapList('new_warehouses'))
          (name: w.strOr('name', ''), rows: w.intOr('rows')),
      ],
    );
  }

  final String date;

  /// Câu khoá sổ của ngày phiếu; null = tháng còn mở.
  final String? periodLocked;
  final bool canSettings;
  final bool canCost;
  final List<KhoImportPreviewRow> rows;
  final List<KhoImportNewKind> newKinds;
  final List<KhoImportNewWarehouse> newWarehouses;
}

/// Lựa chọn tạo mới theo tên Loại / Kho.
@immutable
class KhoCreateChoices {
  const KhoCreateChoices({this.kinds = const {}, this.warehouses = const {}});

  /// Tên loại → (tạo không, kiểu theo dõi `unit` | `qty`).
  final Map<String, ({bool create, String tracking})> kinds;
  final Map<String, bool> warehouses;

  /// Mặc định: tạo hết khi có quyền cài đặt Kho; kiểu theo dõi = đoán của
  /// máy chủ. [user] = lựa chọn người dùng đã đổi (đè lên).
  static KhoCreateChoices of(
    KhoImportPreview p, {
    Map<String, ({bool? create, String? tracking})> userKinds = const {},
    Map<String, bool> userWarehouses = const {},
  }) {
    final can = p.canSettings;
    return KhoCreateChoices(
      kinds: {
        for (final k in p.newKinds)
          k.name: (
            create: can && (userKinds[k.name]?.create ?? true),
            tracking: userKinds[k.name]?.tracking ?? k.guess,
          ),
      },
      warehouses: {
        for (final w in p.newWarehouses)
          w.name: can && (userWarehouses[w.name] ?? true),
      },
    );
  }

  /// Dòng sẵn sàng nhưng dùng Loại / Kho mới không được chọn tạo.
  bool drops(KhoImportPreviewRow r) {
    if (!r.ready) return false;
    if (r.kindNew && kinds[r.kindName]?.create != true) return true;
    if (r.warehouseNew && warehouses[r.warehouseName] != true) return true;
    return false;
  }

  /// Thân `create_kinds` / `create_warehouses` (rỗng khi không có quyền).
  Map<String, Object?> bodies(KhoImportPreview p) {
    if (!p.canSettings) {
      return {
        'create_kinds': const <Object>[],
        'create_warehouses': const <Object>[],
      };
    }
    return {
      'create_kinds': [
        for (final k in p.newKinds)
          if (kinds[k.name]?.create == true)
            {'name': k.name, 'tracking': kinds[k.name]?.tracking ?? k.guess},
      ],
      'create_warehouses': [
        for (final w in p.newWarehouses)
          if (warehouses[w.name] == true) w.name,
      ],
    };
  }
}

/// Số sẽ nhập sau lựa chọn tạo mới (web `tally`).
typedef KhoImportTally = ({
  int ready,
  int units,
  int itemLines,
  int itemQty,
  int? cost,
  int errors,
  int skipped,
  int dropped,
  int notImported,
  int docs,
});

KhoImportTally khoImportTally(KhoImportPreview p, KhoCreateChoices choices) {
  var ready = 0, units = 0, itemLines = 0, itemQty = 0;
  var errors = 0, skipped = 0, dropped = 0;
  int? cost = p.canCost ? 0 : null;
  final warehouses = <String>{};
  for (final r in p.rows) {
    if (r.status == 'error') {
      errors++;
    } else if (!r.ready) {
      skipped++;
    } else if (choices.drops(r)) {
      dropped++;
    } else {
      ready++;
      if (r.status == 'unit_new') {
        units++;
      } else {
        itemLines++;
        itemQty += r.qty;
      }
      if (cost != null) cost += (r.cost ?? 0) * r.qty;
      warehouses.add(r.warehouseName);
    }
  }
  return (
    ready: ready,
    units: units,
    itemLines: itemLines,
    itemQty: itemQty,
    cost: cost,
    errors: errors,
    skipped: skipped,
    dropped: dropped,
    notImported: errors + skipped + dropped,
    docs: warehouses.length,
  );
}

/// Lý do không nhập của một dòng xem trước (pill + câu).
({String pill, bool error, String text}) khoPreviewRowReason(
  KhoImportPreviewRow r,
  KhoCreateChoices choices,
) {
  if (r.status == 'error') {
    return (pill: 'Lỗi', error: true, text: r.message ?? 'Dòng không hợp lệ');
  }
  if (!r.ready) {
    return (
      pill: 'Bỏ qua',
      error: false,
      text:
          r.message ??
          (r.status == 'skip_serial_exists'
              ? 'Serial ${r.serial} đã có trong kho'
              : 'Serial trùng trong tệp'),
    );
  }
  return (pill: 'Bỏ qua', error: false, text: 'Chưa chọn tạo mới');
}

// ------------------------------------------------------------ lượt nhập

/// Số liệu của một lượt (`summary`).
typedef KhoImportSummary = ({
  int ready,
  int units,
  int itemQty,
  int? costTotal,
});

/// Một lượt nhập (`GET /kho/imports`, `import` của lượt nhập / hoàn tác).
@immutable
class KhoImport {
  const KhoImport({
    required this.id,
    this.fileName,
    this.date,
    this.status,
    this.summary,
    this.units = 0,
    this.docCodes = const [],
    this.kindsCreated = 0,
    this.warehousesCreated = 0,
    this.notImportedCount = 0,
    this.createdAt,
    this.undoneAt,
  });

  factory KhoImport.fromJson(Map<String, dynamic> j) {
    final s = j['summary'] is Map ? j.child('summary') : null;
    return KhoImport(
      id: j.strOr('id', ''),
      fileName: j.str('file_name'),
      date: j.str('date'),
      status: j.str('status'),
      summary: s == null
          ? null
          : (
              ready: s.intOr('ready'),
              units: s.intOr('units'),
              itemQty: s.intOr('item_qty'),
              costTotal: s.dbl('cost_total')?.round(),
            ),
      units: j.intOr('units'),
      docCodes: j.strList('doc_codes'),
      kindsCreated: j.intOr('kinds_created'),
      warehousesCreated: j.intOr('warehouses_created'),
      notImportedCount: j.intOr('not_imported_count'),
      createdAt: j.str('created_at'),
      undoneAt: j.str('undone_at'),
    );
  }

  final String id;
  final String? fileName;
  final String? date;

  /// `done` · `running` · `failed`.
  final String? status;
  final KhoImportSummary? summary;
  final int units;
  final List<String> docCodes;
  final int kindsCreated;
  final int warehousesCreated;
  final int notImportedCount;
  final String? createdAt;
  final String? undoneAt;

  int get itemQty => summary?.itemQty ?? 0;

  /// Hoàn tác được: chưa hoàn tác, không lỗi, không đang chạy (web
  /// `statusOf`).
  bool get canUndo =>
      undoneAt == null && status != 'failed' && status != 'running';
}

/// Một dòng không nhập của lượt (`not_imported[]`).
typedef KhoImportNotImported = ({
  int line,
  String status,
  String model,
  String serial,
  String? message,
});

/// Kết quả lượt nhập (`POST /kho/imports`, `GET /kho/imports/{id}`).
typedef KhoImportResult = ({
  KhoImport import,
  List<KhoImportNotImported> notImported,
  bool replayed,
});

KhoImportResult khoImportResultOf(Map<String, dynamic> j) => (
  import: KhoImport.fromJson(j.child('import')),
  notImported: [
    for (final n in j.mapList('not_imported'))
      (
        line: n.intOr('line'),
        status: n.strOr('status', ''),
        model: n.strOr('model', ''),
        serial: n.strOr('serial', ''),
        message: n.str('message'),
      ),
  ],
  replayed: j.flag('replayed'),
);

/// Một cây / hàng vướng khi hoàn tác (422 `blocked[]`).
typedef KhoImportBlocked = ({String serial, String model, String message});

/// Tệp Excel các dòng không nhập: còn dữ liệu gốc thì đủ cột theo tên mẫu +
/// cột Lý do; không thì Dòng, Model, Serial, Lý do (web `exportNotImported`).
List<Map<String, Object?>> khoNotImportedRows(
  List<({int line, String model, String serial, String message})> lines,
  Map<int, KhoImportRow>? inputs,
  List<KhoImportColumn> columns,
) => [
  for (final l in lines)
    {
      'Dòng': l.line,
      if (inputs?[l.line] case final input? when columns.isNotEmpty)
        for (final c in columns) c.label: input[c.key] ?? ''
      else ...{
        columns.where((c) => c.key == 'model').firstOrNull?.label ?? 'Model':
            l.model,
        columns.where((c) => c.key == 'serial').firstOrNull?.label ?? 'Serial':
            l.serial,
      },
      'Lý do': l.message,
    },
];
