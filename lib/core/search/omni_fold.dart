/// Tìm không dấu, không hoa thường cho mọi ô tìm của app (thanh tìm chung
/// kiểu Messenger, duyệt 01/12/2026): gõ "ha" ra "Hà", "Hải"; "duc" ra "Đức".
///
/// Gấp TỪNG KÝ TỰ một-một (không NFD rồi bỏ dấu cả chuỗi) để vị trí khớp trong
/// chữ đã gấp trỏ đúng ký tự trong chữ gốc — [OmniHighlight] cần điều đó để tô
/// đậm đúng phần khớp. Dấu rời (U+0300–U+036F, bàn phím gõ kiểu tổ hợp) bị bỏ
/// và được ghi nhận trong bảng vị trí.
library;

const _groups = <String, String>{
  'a': 'àáảãạăằắẳẵặâầấẩẫậ',
  'e': 'èéẻẽẹêềếểễệ',
  'i': 'ìíỉĩị',
  'o': 'òóỏõọôồốổỗộơờớởỡợ',
  'u': 'ùúủũụưừứửữự',
  'y': 'ỳýỷỹỵ',
  'd': 'đ',
};

final Map<int, int> _map = () {
  final m = <int, int>{};
  _groups.forEach((plain, marked) {
    final base = plain.codeUnitAt(0);
    for (final c in marked.runes) {
      m[c] = base;
      // Chữ hoa tương ứng (Ạ → a…): gấp luôn, không phụ thuộc toLowerCase.
      final upper = String.fromCharCode(c).toUpperCase();
      if (upper.runes.length == 1) m[upper.runes.first] = base;
    }
  });
  return m;
}();

bool _isCombining(int c) => c >= 0x0300 && c <= 0x036F;

/// Chữ đã gấp + vị trí (theo code unit) trong chữ gốc của từng code unit đã gấp.
typedef OmniFolded = ({String text, List<int> source});

/// Gấp [input] và giữ bảng vị trí về chữ gốc.
OmniFolded omniFoldMapped(String input) {
  final out = StringBuffer();
  final source = <int>[];
  var i = 0;
  for (final rune in input.runes) {
    final width = rune > 0xFFFF ? 2 : 1;
    if (_isCombining(rune)) {
      i += width;
      continue;
    }
    var folded = _map[rune];
    if (folded == null) {
      final lower = String.fromCharCode(rune).toLowerCase();
      // Một ký tự hạ thành hai (İ → i̇) thì giữ nguyên để bảng vị trí khớp.
      final runes = lower.runes.toList();
      folded = runes.length == 1 ? (_map[runes.first] ?? runes.first) : rune;
    }
    final s = String.fromCharCode(folded);
    out.write(s);
    for (var k = 0; k < s.length; k++) {
      source.add(i);
    }
    i += width;
  }
  return (text: out.toString(), source: source);
}

/// Bỏ dấu tiếng Việt, đ → d, chữ thường. `omniFold('Đức Hà') == 'duc ha'`.
String omniFold(String input) => omniFoldMapped(input).text;

/// Chuẩn hoá câu tìm: gấp, bỏ khoảng trắng thừa hai đầu và giữa các từ.
String omniFoldQuery(String query) =>
    omniFold(query).trim().replaceAll(RegExp(r'\s+'), ' ');

bool _wordStartAt(String folded, int at) {
  if (at == 0) return true;
  final prev = folded.codeUnitAt(at - 1);
  // Khoảng trắng, gạch, chấm, ngoặc, @, # … đều là ranh giới từ.
  final isAlnum =
      (prev >= 0x30 && prev <= 0x39) ||
      (prev >= 0x61 && prev <= 0x7A) ||
      prev > 0x7F;
  return !isAlnum;
}

/// Vị trí đầu tiên [query] khớp trong [text] (trên chữ đã gấp); -1 = không.
/// [wordStart]: chỉ khớp ở đầu một từ ("ha" khớp "Hà", "Thu Hà" nhưng không
/// khớp "Thanh") — dùng cho tên người, tên khách.
int omniMatchIndex(String text, String query, {bool wordStart = false}) {
  final q = omniFoldQuery(query);
  if (q.isEmpty) return -1;
  final t = omniFold(text);
  var from = 0;
  while (true) {
    final at = t.indexOf(q, from);
    if (at < 0) return -1;
    if (!wordStart || _wordStartAt(t, at)) return at;
    from = at + 1;
  }
}

/// [text] có chứa [query] không (không dấu, không hoa thường). Câu rỗng = có.
bool omniMatches(String? text, String query, {bool wordStart = false}) {
  if (omniFoldQuery(query).isEmpty) return true;
  if (text == null || text.isEmpty) return false;
  return omniMatchIndex(text, query, wordStart: wordStart) >= 0;
}

/// Một trong các [fields] khớp [query]. Câu rỗng = có.
bool omniMatchesAny(Iterable<String?> fields, String query) {
  if (omniFoldQuery(query).isEmpty) return true;
  return fields.any((f) => omniMatches(f, query));
}

/// Khoảng [start, end) trong chữ GỐC [text] khớp [query]; null = không khớp.
({int start, int end})? omniMatchRange(
  String text,
  String query, {
  bool wordStart = false,
}) {
  final q = omniFoldQuery(query);
  if (q.isEmpty) return null;
  final mapped = omniFoldMapped(text);
  var from = 0;
  while (true) {
    final at = mapped.text.indexOf(q, from);
    if (at < 0) return null;
    if (!wordStart || _wordStartAt(mapped.text, at)) {
      final start = mapped.source[at];
      final lastSource = mapped.source[at + q.length - 1];
      // Ký tự cuối có thể là cặp surrogate hoặc kèm dấu rời phía sau.
      var end = lastSource + 1;
      while (end < text.length &&
          (_isCombining(text.codeUnitAt(end)) ||
              (text.codeUnitAt(end) & 0xFC00) == 0xDC00)) {
        end++;
      }
      return (start: start, end: end);
    }
    from = at + 1;
  }
}
