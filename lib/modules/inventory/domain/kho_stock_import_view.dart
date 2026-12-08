import 'package:flutter/widgets.dart' show StringCharacters;

import 'kho_stock_import.dart';

/// Phép thuần của màn Nhập tồn (`kho_stock_import_page.dart`): nhóm dòng ở
/// bước Dòng, dòng không nhập ở bước Kiểm tra, tên tệp gửi API. Tách nguyên
/// văn khỏi màn (refactor 08/12/2026), không đổi kết quả.

/// Khoá cột có ít nhất một ô đã điền (bỏ `line`) — số "n/m cột" ở bước Dòng.
Set<String> khoImportFilledKeys(List<KhoImportRow> rows) => <String>{
  for (final r in rows)
    for (final e in r.entries)
      if (e.key != 'line' && e.value != null) e.key,
};

/// Dòng bị bỏ qua: (số thứ tự từ 1, dòng, lý do) theo thứ tự trong tệp.
List<(int, KhoImportRow, KhoRowIssue)> khoImportSkippedRows(
  List<KhoImportRow> rows,
  KhoGridCheck check,
) => [
  for (final (i, r) in rows.indexed)
    if (check.issues[r['line']] case final issue?) (i + 1, r, issue),
];

/// Dòng hợp lệ (không trống, không có lý do bỏ qua): (số thứ tự từ 1, dòng).
List<(int, KhoImportRow)> khoImportValidRows(
  List<KhoImportRow> rows,
  KhoGridCheck check,
) => [
  for (final (i, r) in rows.indexed)
    if (!khoBlankRow(r) && !check.issues.containsKey(r['line'])) (i + 1, r),
];

/// Dòng của xem trước sẽ không nhập: máy chủ không sẵn sàng, hoặc bị bỏ do
/// không tạo Loại / Kho mới theo [choices]. Chưa có xem trước → rỗng.
List<KhoImportPreviewRow> khoImportOutRows(
  KhoImportPreview? p,
  KhoCreateChoices? choices,
) => p == null
    ? const <KhoImportPreviewRow>[]
    : [
        for (final r in p.rows)
          if (!r.ready || choices!.drops(r)) r,
      ];

/// `file_name` gửi `POST /kho/imports`: tên tệp, mặc định "Dán từ Excel";
/// tên dài quá 255 đơn vị UTF-16 bị cắt theo cụm ký tự (emoji, chữ có dấu
/// tổ hợp không bị chẻ đôi — chẻ đôi cặp UTF-16 thì JSON gửi đi hỏng).
String khoImportFileName(String? fileName) {
  final name = fileName ?? 'Dán từ Excel';
  if (name.length <= 255) return name;
  final out = StringBuffer();
  for (final c in name.characters) {
    if (out.length + c.length > 255) break;
    out.write(c);
  }
  return out.toString();
}
