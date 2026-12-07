import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

/// Một tab bảng tính đã đọc (như web `RawSheet`, `src/lib/read-workbook.ts`):
/// [rows] ô thô theo dòng — chuỗi, số (`int` khi là số nguyên) hoặc null;
/// `rows[0]` là dòng [firstLine] của tệp (đánh số từ 1).
class SheetData {
  const SheetData({this.name = '', this.firstLine = 1, this.rows = const []});

  final String name;
  final int firstLine;
  final List<List<Object?>> rows;
}

/// Tệp Excel đời cũ (.xls, định dạng nhị phân BIFF) — app không đọc được.
class SheetLegacyXlsException implements Exception {
  const SheetLegacyXlsException();

  @override
  String toString() => 'SheetLegacyXlsException';
}

/// Không đọc được tệp (hỏng, không phải bảng tính).
class SheetUnreadableException implements Exception {
  const SheetUnreadableException([this.reason = '']);

  final String reason;

  @override
  String toString() => 'SheetUnreadableException($reason)';
}

/// Đuôi tệp đọc được (web nhận `.xlsx,.xls,.csv,.tsv,.txt`).
const sheetFileExtensions = ['xlsx', 'xls', 'csv', 'tsv', 'txt'];

/// Số cột tối đa đọc mỗi dòng (web `MAX_COLUMNS` của read-workbook).
const _maxColumns = 60;

/// Đọc tab đầu của một tệp bảng tính theo tên + nội dung.
///
/// - `.xlsx`: giải nén rồi đọc XML (chuỗi dùng chung, chuỗi tại chỗ, số, đúng /
///   sai); ô lỗi → null.
/// - `.csv` / `.tsv` / `.txt`: văn bản UTF-8; dấu phân cách đoán từ dòng đầu
///   (tab, `;` hoặc `,`), ô giữ nguyên là chuỗi như web (`raw: true`).
/// - `.xls` đời cũ → [SheetLegacyXlsException] ("Lưu lại dạng .xlsx").
SheetData readSheetFile(String fileName, List<int> bytes) {
  final ext = fileName.contains('.')
      ? fileName.split('.').last.toLowerCase()
      : '';
  final isOle =
      bytes.length >= 4 &&
      bytes[0] == 0xD0 &&
      bytes[1] == 0xCF &&
      bytes[2] == 0x11 &&
      bytes[3] == 0xE0;
  final isZip = bytes.length >= 2 && bytes[0] == 0x50 && bytes[1] == 0x4B;
  if (isOle) throw const SheetLegacyXlsException();
  if (isZip || ext == 'xlsx') return readXlsx(bytes);
  if (ext == 'xls') throw const SheetLegacyXlsException();
  final text = utf8.decode(bytes, allowMalformed: true);
  return readDelimitedText(text, tab: ext == 'tsv');
}

/// Văn bản tách cột (CSV / TSV / dán từ Excel) → bảng ô chuỗi. Ô trống → null.
SheetData readDelimitedText(String raw, {bool tab = false}) {
  var text = raw.startsWith('\u{FEFF}') ? raw.substring(1) : raw;
  text = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  final first = text
      .split('\n')
      .firstWhere((l) => l.trim().isNotEmpty, orElse: () => '');
  final String sep;
  if (tab || first.contains('\t')) {
    sep = '\t';
  } else if (';'.allMatches(first).length > ','.allMatches(first).length) {
    sep = ';';
  } else {
    sep = ',';
  }
  final rows = <List<Object?>>[];
  var row = <Object?>[];
  final cell = StringBuffer();
  var quoted = false;
  var any = false;
  void endCell() {
    final v = cell.toString();
    row.add(v.trim().isEmpty ? null : v);
    cell.clear();
  }

  void endRow() {
    endCell();
    rows.add(row);
    row = <Object?>[];
  }

  for (var i = 0; i < text.length; i++) {
    final ch = text[i];
    any = true;
    if (quoted) {
      if (ch == '"') {
        if (i + 1 < text.length && text[i + 1] == '"') {
          cell.write('"');
          i++;
        } else {
          quoted = false;
        }
      } else {
        cell.write(ch);
      }
      continue;
    }
    if (ch == '"' && cell.isEmpty) {
      quoted = true;
    } else if (ch == sep) {
      endCell();
    } else if (ch == '\n') {
      endRow();
      any = false;
    } else {
      cell.write(ch);
    }
  }
  if (any) endRow();
  while (rows.isNotEmpty && rows.last.every((c) => c == null)) {
    rows.removeLast();
  }
  return SheetData(name: 'Sheet1', rows: rows);
}

/// Đọc tab đầu của tệp `.xlsx`.
SheetData readXlsx(List<int> bytes) {
  final Archive zip;
  try {
    zip = ZipDecoder().decodeBytes(bytes);
  } on Object {
    throw const SheetUnreadableException('zip');
  }
  String? textOf(String path) {
    final f =
        zip.findFile(path) ??
        zip.files
            .where((x) => x.name.toLowerCase() == path.toLowerCase())
            .firstOrNull;
    if (f == null) return null;
    return utf8.decode(f.content, allowMalformed: true);
  }

  try {
    final workbook = textOf('xl/workbook.xml');
    if (workbook == null) throw const SheetUnreadableException('workbook');
    final wb = XmlDocument.parse(workbook);
    final sheet = wb.findAllElements('sheet').firstOrNull;
    final name = sheet?.getAttribute('name') ?? 'Sheet1';
    final relId = sheet?.attributes
        .where((a) => a.name.local == 'id')
        .firstOrNull
        ?.value;
    var target = 'worksheets/sheet1.xml';
    final rels = textOf('xl/_rels/workbook.xml.rels');
    if (rels != null && relId != null) {
      for (final r in XmlDocument.parse(rels).findAllElements('Relationship')) {
        if (r.getAttribute('Id') == relId) {
          target = r.getAttribute('Target') ?? target;
        }
      }
    }
    final sheetPath = target.startsWith('/')
        ? target.substring(1)
        : 'xl/$target';
    final sheetXml = textOf(sheetPath);
    if (sheetXml == null) throw const SheetUnreadableException('sheet');

    final shared = <String>[];
    final sst = textOf('xl/sharedStrings.xml');
    if (sst != null) {
      for (final si in XmlDocument.parse(sst).findAllElements('si')) {
        shared.add(_richText(si));
      }
    }

    final cells = <int, Map<int, Object?>>{};
    var maxCol = -1;
    var nextRow = 1;
    for (final r in XmlDocument.parse(sheetXml).findAllElements('row')) {
      final rowNo = int.tryParse(r.getAttribute('r') ?? '') ?? nextRow;
      nextRow = rowNo + 1;
      var nextCol = 0;
      for (final c in r.findElements('c')) {
        final ref = c.getAttribute('r');
        final col = ref == null ? nextCol : _colIndex(ref);
        nextCol = col + 1;
        if (col >= _maxColumns) continue;
        final v = _cellValue(c, shared);
        if (v == null) continue;
        (cells[rowNo] ??= {})[col] = v;
        if (col > maxCol) maxCol = col;
      }
    }
    if (cells.isEmpty) return SheetData(name: name);
    final rowNos = cells.keys.toList()..sort();
    final first = rowNos.first;
    final last = rowNos.last;
    return SheetData(
      name: name,
      firstLine: first,
      rows: [
        for (var n = first; n <= last; n++)
          [for (var c = 0; c <= maxCol; c++) cells[n]?[c]],
      ],
    );
  } on SheetUnreadableException {
    rethrow;
  } on Object {
    throw const SheetUnreadableException('xml');
  }
}

/// Chữ của một `<si>` / `<is>`: mọi `<t>`, bỏ phiên âm (`<rPh>`).
String _richText(XmlElement e) {
  final b = StringBuffer();
  for (final t in e.findAllElements('t')) {
    if (t.parentElement?.name.local == 'rPh') continue;
    b.write(t.innerText);
  }
  return b.toString();
}

Object? _cellValue(XmlElement c, List<String> shared) {
  final type = c.getAttribute('t') ?? 'n';
  final raw = c.getElement('v')?.innerText;
  switch (type) {
    case 's':
      final i = int.tryParse(raw ?? '');
      final s = i != null && i >= 0 && i < shared.length ? shared[i] : null;
      return s == null || s.isEmpty ? null : s;
    case 'inlineStr':
      final isEl = c.getElement('is');
      final s = isEl == null ? '' : _richText(isEl);
      return s.isEmpty ? null : s;
    case 'str':
      return raw == null || raw.isEmpty ? null : raw;
    case 'b':
      return raw == '1' ? 'true' : 'false';
    case 'e':
      return null;
    default:
      if (raw == null || raw.isEmpty) return null;
      final n = num.tryParse(raw);
      if (n == null) return raw;
      if (n is double && n.isFinite && n == n.roundToDouble()) {
        return n.abs() < 9e15 ? n.toInt() : n;
      }
      return n;
  }
}

/// `"AB12"` → 27 (cột đánh số từ 0).
int _colIndex(String ref) {
  var n = 0;
  for (final ch in ref.codeUnits) {
    if (ch >= 65 && ch <= 90) {
      n = n * 26 + (ch - 64);
    } else if (ch >= 97 && ch <= 122) {
      n = n * 26 + (ch - 96);
    } else {
      break;
    }
  }
  return n - 1;
}

String _colName(int i) {
  var n = i + 1;
  final out = <String>[];
  while (n > 0) {
    out.insert(0, String.fromCharCode(65 + (n - 1) % 26));
    n = (n - 1) ~/ 26;
  }
  return out.join();
}

String _esc(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]'), '');

/// Một tab Excel từ các dòng có tiêu đề (như web `exportRowsToExcel`): dòng
/// tiêu đề đậm, cố định dòng đầu, bật lọc, độ rộng cột theo chữ dài nhất (tối
/// đa 45). [rows]: mỗi dòng là `tiêu đề → giá trị` (chuỗi hoặc số).
Uint8List buildXlsx(String sheetName, List<Map<String, Object?>> rows) {
  final columns = <String>{
    for (final r in rows)
      for (final k in r.keys) k,
  }.toList();
  return buildXlsxTable(sheetName, [
    columns,
    for (final r in rows) [for (final c in columns) r[c]],
  ]);
}

/// Một tab Excel từ bảng ô thô; dòng đầu là tiêu đề.
Uint8List buildXlsxTable(String sheetName, List<List<Object?>> table) {
  final cleaned = sheetName.replaceAll(RegExp(r'[\[\]:*?/\\]'), ' ').trim();
  final name = cleaned.isEmpty ? 'Sheet1' : cleaned;
  final safeName = name.length > 31 ? name.substring(0, 31) : name;
  final colCount = table.fold<int>(0, (m, r) => r.length > m ? r.length : m);
  final widths = List<int>.filled(colCount, 8);
  for (final r in table) {
    for (var c = 0; c < r.length; c++) {
      final len = '${r[c] ?? ''}'.length + 2;
      if (len > widths[c]) widths[c] = len > 45 ? 45 : len;
    }
  }
  final sheet = StringBuffer()
    ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
    ..write(
      '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
      'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">',
    )
    ..write(
      '<sheetViews><sheetView workbookViewId="0">'
      '<pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" state="frozen"/>'
      '</sheetView></sheetViews>',
    );
  if (colCount > 0) {
    sheet.write('<cols>');
    for (var c = 0; c < colCount; c++) {
      sheet.write(
        '<col min="${c + 1}" max="${c + 1}" width="${widths[c]}" customWidth="1"/>',
      );
    }
    sheet.write('</cols>');
  }
  sheet.write('<sheetData>');
  for (var r = 0; r < table.length; r++) {
    sheet.write('<row r="${r + 1}">');
    for (var c = 0; c < table[r].length; c++) {
      final v = table[r][c];
      if (v == null || (v is String && v.isEmpty)) continue;
      final ref = '${_colName(c)}${r + 1}';
      final style = r == 0 ? ' s="1"' : '';
      if (v is num && v.isFinite) {
        sheet.write('<c r="$ref"$style><v>$v</v></c>');
      } else {
        sheet.write(
          '<c r="$ref" t="inlineStr"$style><is><t xml:space="preserve">'
          '${_esc('$v')}</t></is></c>',
        );
      }
    }
    sheet.write('</row>');
  }
  sheet.write('</sheetData>');
  if (colCount > 0 && table.isNotEmpty) {
    sheet.write(
      '<autoFilter ref="A1:${_colName(colCount - 1)}${table.length}"/>',
    );
  }
  sheet.write('</worksheet>');

  const contentTypes =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
      '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
      '<Default Extension="xml" ContentType="application/xml"/>'
      '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
      '<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
      '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>'
      '</Types>';
  const rootRels =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
      '</Relationships>';
  final workbook =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
      'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
      '<sheets><sheet name="${_esc(safeName)}" sheetId="1" r:id="rId1"/></sheets>'
      '${table.isEmpty || colCount == 0 ? '' : '<definedNames><definedName name="_xlnm._FilterDatabase" localSheetId="0" hidden="1">\'${_esc(safeName).replaceAll("'", "''")}\'!\$A\$1:\$${_colName(colCount - 1)}\$${table.length}</definedName></definedNames>'}'
      '</workbook>';
  const workbookRels =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>'
      '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>'
      '</Relationships>';
  const styles =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
      '<fonts count="2"><font><sz val="11"/><name val="Calibri"/></font>'
      '<font><b/><sz val="11"/><name val="Calibri"/></font></fonts>'
      '<fills count="2"><fill><patternFill patternType="none"/></fill>'
      '<fill><patternFill patternType="gray125"/></fill></fills>'
      '<borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders>'
      '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
      '<cellXfs count="2"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>'
      '<xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"/></cellXfs>'
      '</styleSheet>';

  final archive = Archive()
    ..addFile(ArchiveFile.string('[Content_Types].xml', contentTypes))
    ..addFile(ArchiveFile.string('_rels/.rels', rootRels))
    ..addFile(ArchiveFile.string('xl/workbook.xml', workbook))
    ..addFile(ArchiveFile.string('xl/_rels/workbook.xml.rels', workbookRels))
    ..addFile(ArchiveFile.string('xl/styles.xml', styles))
    ..addFile(ArchiveFile.string('xl/worksheets/sheet1.xml', sheet.toString()));
  return ZipEncoder().encodeBytes(archive);
}
