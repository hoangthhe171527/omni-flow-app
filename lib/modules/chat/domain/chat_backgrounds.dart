import 'dart:ui' show Color;

/// Loại nền: trơn, chuyển sắc, hoạ tiết lặp.
enum ChatBackgroundKind { plain, gradient, pattern }

/// Hoạ tiết lặp (vẽ bằng `CustomPainter`, không ảnh, không tải mạng).
enum ChatPattern { khuong, phim, not }

/// Màu của một nền ở một chế độ (Sáng hoặc Tối).
class ChatBackgroundShade {
  const ChatBackgroundShade(this.stops, {this.pattern});

  /// Một màu (trơn / hoạ tiết) hoặc hai màu (chuyển sắc 165°).
  final List<Color> stops;

  /// Màu nét hoạ tiết (đã gồm độ đậm ≤ 14 %).
  final Color? pattern;
}

/// Một nền chat trong danh mục tĩnh — cùng 10 mã với web
/// (`backgrounds.ts`) và API (`config/chat.php` → `backgrounds`). API chỉ lưu
/// mã; màu sống ở client.
class ChatBackground {
  const ChatBackground({
    required this.code,
    required this.name,
    required this.kind,
    required this.light,
    required this.dark,
    this.pattern,
  });

  final String code;
  final String name;
  final ChatBackgroundKind kind;
  final ChatBackgroundShade light;
  final ChatBackgroundShade dark;
  final ChatPattern? pattern;

  bool get isDefault => code == ChatBackgrounds.defaultCode;

  /// Hoạ tiết: mốc giờ, tên người gửi, "đã xem", dòng hệ thống nằm trong
  /// viên nền đặc (nền trơn / chuyển sắc đặt thẳng, đã đo ≥ 4,5:1).
  bool get needsPill => kind == ChatBackgroundKind.pattern;

  ChatBackgroundShade shade({required bool dark}) => dark ? this.dark : light;
}

/// Danh mục nền chat (artifact "Nền chat", duyệt 01/12/2026).
abstract final class ChatBackgrounds {
  static const defaultCode = 'macdinh';

  static const all = <ChatBackground>[
    ChatBackground(
      code: defaultCode,
      name: 'Mặc định',
      kind: ChatBackgroundKind.plain,
      light: ChatBackgroundShade([Color(0xFFFFFFFF)]),
      dark: ChatBackgroundShade([Color(0xFF000000)]),
    ),
    ChatBackground(
      code: 'suong',
      name: 'Sương',
      kind: ChatBackgroundKind.plain,
      light: ChatBackgroundShade([Color(0xFFEEF2F7)]),
      dark: ChatBackgroundShade([Color(0xFF12161C)]),
    ),
    ChatBackground(
      code: 'nga',
      name: 'Ngà',
      kind: ChatBackgroundKind.plain,
      light: ChatBackgroundShade([Color(0xFFF7F2E8)]),
      dark: ChatBackgroundShade([Color(0xFF1A1712)]),
    ),
    ChatBackground(
      code: 'reu',
      name: 'Rêu',
      kind: ChatBackgroundKind.plain,
      light: ChatBackgroundShade([Color(0xFFE8F0EA)]),
      dark: ChatBackgroundShade([Color(0xFF101A14)]),
    ),
    ChatBackground(
      code: 'hoanghon',
      name: 'Hoàng hôn',
      kind: ChatBackgroundKind.gradient,
      light: ChatBackgroundShade([Color(0xFFFDE8D8), Color(0xFFEBE4F7)]),
      dark: ChatBackgroundShade([Color(0xFF2E1A22), Color(0xFF141826)]),
    ),
    ChatBackground(
      code: 'bien',
      name: 'Biển sớm',
      kind: ChatBackgroundKind.gradient,
      light: ChatBackgroundShade([Color(0xFFDDEBFF), Color(0xFFF6F9FF)]),
      dark: ChatBackgroundShade([Color(0xFF0E2240), Color(0xFF04070D)]),
    ),
    ChatBackground(
      code: 'oaihuong',
      name: 'Oải hương',
      kind: ChatBackgroundKind.gradient,
      light: ChatBackgroundShade([Color(0xFFEFE7FB), Color(0xFFFBF8FF)]),
      dark: ChatBackgroundShade([Color(0xFF231A3D), Color(0xFF0A0910)]),
    ),
    ChatBackground(
      code: 'khuong',
      name: 'Khuông nhạc',
      kind: ChatBackgroundKind.pattern,
      pattern: ChatPattern.khuong,
      // rgba(11,26,51,.10) · rgba(255,255,255,.09)
      light: ChatBackgroundShade([
        Color(0xFFFAF8F3),
      ], pattern: Color(0x1A0B1A33)),
      dark: ChatBackgroundShade([
        Color(0xFF0A0A0C),
      ], pattern: Color(0x17FFFFFF)),
    ),
    ChatBackground(
      code: 'phim',
      name: 'Phím đàn',
      kind: ChatBackgroundKind.pattern,
      pattern: ChatPattern.phim,
      // rgba(11,26,51,.08) · rgba(255,255,255,.08)
      light: ChatBackgroundShade([
        Color(0xFFF4F6F9),
      ], pattern: Color(0x140B1A33)),
      dark: ChatBackgroundShade([
        Color(0xFF08090B),
      ], pattern: Color(0x14FFFFFF)),
    ),
    ChatBackground(
      code: 'not',
      name: 'Nốt nhạc',
      kind: ChatBackgroundKind.pattern,
      pattern: ChatPattern.not,
      // rgba(29,95,209,.14) · rgba(94,155,255,.14)
      light: ChatBackgroundShade([
        Color(0xFFEEF3FB),
      ], pattern: Color(0x241D5FD1)),
      dark: ChatBackgroundShade([
        Color(0xFF050A14),
      ], pattern: Color(0x245E9BFF)),
    ),
  ];

  static final Map<String, ChatBackground> _byCode = {
    for (final b in all) b.code: b,
  };

  static ChatBackground get fallback => all.first;

  /// Mã từ API → nền. `null`, rỗng hay mã lạ (bản app cũ hơn danh mục) →
  /// Mặc định, không vỡ.
  static ChatBackground of(String? code) => _byCode[code] ?? fallback;

  /// Nền thật sự vẽ: máy bật Tương phản cao → Mặc định (bong bóng trên nền
  /// trơn của theme `hc`).
  static ChatBackground effective(String? code, {bool highContrast = false}) =>
      highContrast ? fallback : of(code);

  /// Mã gửi lên API: Mặc định = `null` (API lưu `null` cho cả hai).
  static String? wire(String code) => code == defaultCode ? null : code;
}
