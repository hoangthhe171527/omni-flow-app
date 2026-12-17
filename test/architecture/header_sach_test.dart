import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Header sạch (duyệt 09/12/2026, artifact 1zezcFKyQnKTmjWJQf1dL3): thanh trên
/// chỉ có ‹ · tên màn (màn gốc thêm chuông + tài khoản). Thao tác của một khối
/// nằm ở đầu khối đó; thao tác của cả màn nằm cuối hàng NGAY DƯỚI thanh trên
/// (`OmniRowActions`, `OmniPillFilter.trailing`, `OmniTotalCard.more`), hoặc
/// cạnh ô tìm khi thanh có `bottom:` tìm kiếm (`besideSearch`).
///
/// Bài này chặn `OmniAppBar(actions: …)` / `OmniTopBar(actions: …)` không có
/// `bottom:` — trừ vài chỗ đã duyệt giữ nguyên.
void main() {
  // Đã duyệt giữ trên thanh trên (bảng "Giữ nguyên" của artifact).
  const allowed = {
    // Lối vào Nhắn tin cạnh chuông ở màn Ứng dụng.
    'lib/app/apps/apps_page.dart',
    // Chế độ chọn nhiều: "Chọn tất cả" / "Bỏ chọn".
    'lib/modules/inventory/presentation/kho_stock_slivers.dart',
    'lib/modules/inventory/presentation/kho_vat_page.dart',
    'lib/modules/orders/presentation/widgets/orders_select_bar.dart',
    // Thanh dùng chung: chuyển `actions` của màn xuống OmniTopBar.
    'lib/design/components/omni_app_bar.dart',
  };

  test('thanh trên không mang nút thao tác (trừ cạnh ô tìm)', () {
    final offenders = <String>[];
    final files = [
      ...Directory('lib/app').listSync(recursive: true),
      ...Directory('lib/modules').listSync(recursive: true),
      ...Directory('lib/design').listSync(recursive: true),
    ].whereType<File>().where((f) => f.path.endsWith('.dart'));

    for (final file in files) {
      final path = file.path.replaceAll(r'\', '/');
      if (allowed.contains(path)) continue;
      final src = _blankStringsAndComments(file.readAsStringSync());
      final call = RegExp(r'\b(OmniAppBar|OmniTopBar)\(');
      for (final m in call.allMatches(src)) {
        final close = _close(src, m.end - 1);
        if (close < 0) continue;
        final args = src.substring(m.end, close);
        final actions = _topLevel(args, 'actions:');
        if (actions < 0) continue;
        final value = args.substring(actions + 'actions:'.length).trimLeft();
        if (value.startsWith('const []') || value.startsWith('[]')) continue;
        if (_topLevel(args, 'bottom:') >= 0) continue;
        final line = '\n'.allMatches(src.substring(0, m.start)).length + 1;
        offenders.add('$path:$line ${m.group(1)}');
      }
    }

    expect(
      offenders,
      isEmpty,
      reason:
          'Header sạch: đưa nút xuống đầu khối (OmniTotalCard.more, '
          'OmniGroupSection.trailingTitle) hoặc cuối hàng dưới thanh trên '
          '(OmniRowActions.trail, OmniPillFilter.trailing, OmniActionRow); '
          'nút Lưu của form ở OmniBottomDock.\n${offenders.join('\n')}',
    );
  });
}

/// Thay nội dung chuỗi và chú thích bằng dấu cách (giữ vị trí, bỏ ngoặc lạc).
String _blankStringsAndComments(String s) {
  final out = StringBuffer();
  var i = 0;
  while (i < s.length) {
    final c = s[i];
    if (s.startsWith('//', i)) {
      final e = s.indexOf('\n', i);
      final stop = e < 0 ? s.length : e;
      out.write(' ' * (stop - i));
      i = stop;
    } else if (s.startsWith('/*', i)) {
      final e = s.indexOf('*/', i + 2);
      final stop = e < 0 ? s.length : e + 2;
      out.write(s.substring(i, stop).replaceAll(RegExp(r'[^\n]'), ' '));
      i = stop;
    } else if (c == "'" || c == '"') {
      final triple = s.startsWith(c * 3, i);
      final q = triple ? c * 3 : c;
      var j = i + q.length;
      while (j < s.length && !s.startsWith(q, j)) {
        if (s[j] == r'\') j++;
        if (j >= s.length || (!triple && s[j] == '\n')) break;
        j++;
      }
      j = j.clamp(0, s.length);
      final stop = (j + q.length).clamp(0, s.length);
      out.write(q);
      out.write(s.substring(i + q.length, j).replaceAll(RegExp(r'[^\n]'), ' '));
      out.write(q);
      i = stop;
    } else {
      out.write(c);
      i++;
    }
  }
  return out.toString();
}

/// Vị trí ngoặc đóng khớp với ngoặc mở ở [open].
int _close(String s, int open) {
  var depth = 0;
  for (var i = open; i < s.length; i++) {
    final c = s[i];
    if (c == '(' || c == '[' || c == '{') depth++;
    if (c == ')' || c == ']' || c == '}') {
      depth--;
      if (depth == 0) return i;
    }
  }
  return -1;
}

/// Vị trí `key` ở mức tham số trực tiếp của lời gọi (không lồng), -1 nếu không.
int _topLevel(String args, String key) {
  var depth = 0;
  for (var i = 0; i < args.length; i++) {
    final c = args[i];
    if (c == '(' || c == '[' || c == '{') depth++;
    if (c == ')' || c == ']' || c == '}') depth--;
    if (depth == 0 &&
        args.startsWith(key, i) &&
        (i == 0 || !RegExp(r'\w').hasMatch(args[i - 1]))) {
      return i;
    }
  }
  return -1;
}
