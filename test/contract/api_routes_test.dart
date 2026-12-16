import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Mọi lời gọi API của app phải trỏ tới tuyến có thật (Nền tảng Đợt 3).
///
/// Sai một chữ trong đường dẫn thì analyzer và test với API giả đều không thấy;
/// người dùng mới là người gặp 404, và bản sửa phải chờ kho ứng dụng duyệt.
///
/// API đổi tuyến: `php artisan mcp:openapi` ở omni-flow-api, rồi từ kho này
/// `node ../omni-flow/scripts/sync-api-routes.mjs
/// ../omni-flow-api/docs/openapi/routes.json test/contract/api_routes.txt`.
void main() {
  /// Đường gọi có chủ đích tới tuyến không nằm trong danh sách. Chỉ được ngắn đi.
  const known = <String>{};

  final routes = File('test/contract/api_routes.txt')
      .readAsLinesSync()
      .where((l) => l.isNotEmpty)
      .map((l) => l.split(' '))
      .map((p) => (verb: p[0], parts: p[1].split('/')))
      .toList();

  bool exists(String? verb, List<String> parts) => routes.any(
    (r) =>
        (verb == null || r.verb == verb) &&
        r.parts.length == parts.length &&
        [
          for (var i = 0; i < parts.length; i++)
            parts[i] == r.parts[i] || parts[i].contains('{}'),
        ].every((ok) => ok),
  );

  test('đường gọi API của app trỏ tới tuyến có thật', () {
    var checked = 0;
    final unknown = <String>{};
    for (final file
        in Directory('lib')
            .listSync(recursive: true)
            .whereType<File>()
            .where((f) => f.path.endsWith('.dart'))) {
      final path = file.path.replaceAll(r'\', '/');
      if (path.startsWith('lib/demo/')) continue;
      for (final call in _calls(file.readAsStringSync())) {
        checked++;
        if (!exists(call.verb, call.parts)) {
          unknown.add('${call.verb ?? '*'} ${call.parts.join('/')} ($path)');
        }
      }
    }

    expect(checked, greaterThan(300), reason: 'bộ quét phải còn đọc được');
    expect(unknown.difference(known), isEmpty, reason: unknown.join('\n'));
  });
}

const _verbs = {
  'get': 'GET',
  'getBytes': 'GET',
  'post': 'POST',
  'put': 'PUT',
  'patch': 'PATCH',
  'delete': 'DELETE',
  'send': null,
  '_write': null,
  'upload': 'POST',
  'uploadMany': 'POST',
  'uploadSource': 'POST',
};

Iterable<({String? verb, List<String> parts})> _calls(String code) sync* {
  final call = RegExp(
    r'(?:\.|\b)(get|getBytes|post|put|patch|delete|send|_write|upload|uploadMany|uploadSource)\(',
  );
  for (final m in call.allMatches(code)) {
    var verb = _verbs[m[1]!];
    var at = _space(code, m.end);
    if (_verbs[m[1]!] == null) {
      final method = RegExp(
        r"'(POST|PUT|PATCH|DELETE)'\s*,",
      ).matchAsPrefix(code, at);
      if (method == null) continue;
      verb = method[1];
      at = _space(code, method.end);
    }
    final path = _path(code, at);
    if (path == null || !path.startsWith('/')) continue;
    // `?…` và phần truy vấn nối đuôi không thuộc đường dẫn.
    final clean = path
        .split('?')
        .first
        .replaceFirstMapped(RegExp(r'([^/])\{\}.*$'), (x) => x[1]!);
    yield (verb: verb, parts: clean.replaceFirst(RegExp(r'/$'), '').split('/'));
  }
}

int _space(String code, int at) {
  while (at < code.length && code[at].trim().isEmpty) {
    at++;
  }
  return at;
}

/// Chuỗi (kể cả nhiều chuỗi liền nhau) hoặc tên biến ở [at]; phần nội suy thành
/// `{}`. Null = không suy được.
String? _path(String code, int at) {
  final name = RegExp(r'(\w+)\s*[,)]').matchAsPrefix(code, at);
  if (name != null) return _variable(code, name[1]!, at);
  final out = StringBuffer();
  while (at < code.length && code[at] == "'") {
    at++;
    while (code[at] != "'") {
      if (code[at] != r'$') {
        out.write(code[at++]);
        continue;
      }
      at++;
      String expression;
      if (code[at] == '{') {
        final start = at + 1;
        var depth = 0;
        do {
          if (code[at] == '{') depth++;
          if (code[at] == '}') depth--;
          at++;
        } while (depth > 0);
        expression = code.substring(start, at - 1);
      } else {
        final id = RegExp(r'\w+').matchAsPrefix(code, at)!;
        expression = id[0]!;
        at = id.end;
      }
      out.write(_variable(code, expression, at) ?? '{}');
    }
    at = _space(code, at + 1);
  }
  return out.isEmpty ? null : out.toString();
}

/// Giá trị chuỗi của biến / hằng [name] khai gần nhất TRƯỚC [before], hoặc của
/// hằng khai ở bất cứ đâu trong tệp (`static const _base` có thể nằm dưới).
String? _variable(String code, String name, int before) {
  if (!RegExp(r'^\w+$').hasMatch(name)) return null;
  final all = RegExp(
    '(?:const|final)\\s+(?:String\\s+)?$name\\s*=\\s*(?=\')',
  ).allMatches(code);
  final above = all.where((m) => m.end < before);
  final found = above.isNotEmpty ? above.last : all.firstOrNull;
  return found == null ? null : _path(code, found.end);
}
