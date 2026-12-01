import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../../design/tokens/tokens.dart';
import '../../domain/chat_backgrounds.dart';

/// Cách luồng hội thoại tự vẽ trên một nền khác Mặc định: bong bóng nhận
/// đặc tách khỏi nền, chữ phụ (mốc giờ, tên, "đã xem", dòng hệ thống) vào
/// viên nền khi nền là hoạ tiết.
class ChatBackdropStyle {
  const ChatBackdropStyle({required this.background, required this.dark});

  final ChatBackground background;
  final bool dark;

  /// Bong bóng nhận: Sáng `card` (+ viền 0,5), Tối giữ #2C2C2E.
  Color get incoming => dark ? OmniColors.darkMuted : OmniColors.card;
  Color? get incomingEdge => dark ? null : OmniColors.threadBubbleEdge;

  bool get pill => background.needsPill;
  Color get pillColor =>
      dark ? OmniColors.darkThreadPill : OmniColors.threadPill;
  Color get pillInk => dark
      ? OmniColors.darkThreadPillForeground
      : OmniColors.threadPillForeground;
}

/// Phát [ChatBackdropStyle] xuống bong bóng / mốc giờ. Không có scope = nền
/// Mặc định, widget vẽ như trước.
class ChatBackdropScope extends InheritedWidget {
  const ChatBackdropScope({
    super.key,
    required this.style,
    required super.child,
  });

  final ChatBackdropStyle style;

  static ChatBackdropStyle? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ChatBackdropScope>()?.style;

  @override
  bool updateShouldNotify(ChatBackdropScope old) =>
      old.style.background.code != style.background.code ||
      old.style.dark != style.dark;
}

/// Chữ phụ trong luồng: trên nền hoạ tiết bọc viên nền đặc 90–94 %, còn lại
/// để nguyên. [color] = màu chữ phải dùng (đã đổi khi có viên).
class ChatMetaPill extends StatelessWidget {
  const ChatMetaPill({
    super.key,
    required this.builder,
    this.padding = const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
  });

  final Widget Function(BuildContext context, Color? ink) builder;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final style = ChatBackdropScope.of(context);
    if (style == null || !style.pill) return builder(context, null);
    return DecoratedBox(
      key: const Key('chat-meta-pill'),
      decoration: BoxDecoration(
        color: style.pillColor,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Padding(padding: padding, child: builder(context, style.pillInk)),
    );
  }
}

/// Nền luồng hội thoại theo mã nền riêng. Mặc định (hoặc máy bật Tương phản
/// cao) → trả thẳng [child], không thêm lớp nào.
///
/// Hiệu năng: màu / chuyển sắc + hoạ tiết lặp vẽ bằng một `CustomPainter`
/// trong `RepaintBoundary` riêng — vẽ một lần, cuộn tin không vẽ lại nền.
/// Không `BackdropFilter`, không ảnh, không tải mạng.
class ChatBackdrop extends StatelessWidget {
  const ChatBackdrop({
    super.key,
    required this.code,
    required this.child,
    this.scale = 1,
  });

  /// Mã nền (`my_background`); null / lạ = Mặc định.
  final String? code;
  final Widget child;

  /// Cỡ hoạ tiết (ô chọn nền vẽ nửa cỡ).
  final double scale;

  @override
  Widget build(BuildContext context) {
    final bg = ChatBackgrounds.effective(
      code,
      highContrast: MediaQuery.highContrastOf(context),
    );
    if (bg.isDefault) return child;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return ChatBackdropScope(
      style: ChatBackdropStyle(background: bg, dark: dark),
      child: Stack(
        children: [
          Positioned.fill(
            child: RepaintBoundary(
              child: CustomPaint(
                key: ValueKey('chat-backdrop-${bg.code}'),
                isComplex: true,
                painter: ChatBackgroundPainter(bg, dark: dark, scale: scale),
              ),
            ),
          ),
          child,
        ],
      ),
    );
  }
}

/// Ô màu nhỏ của một nền (dòng "Nền chat" ở Thông tin): vẽ cả Mặc định.
class ChatBackgroundSwatch extends StatelessWidget {
  const ChatBackgroundSwatch({
    super.key,
    required this.background,
    this.size = 22,
    this.radius = 7,
  });

  final ChatBackground background;
  final double size;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(
          color: dark ? OmniColors.darkBorder : OmniColors.border,
          width: .5,
        ),
      ),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(radius)),
      child: CustomPaint(
        painter: ChatBackgroundPainter(background, dark: dark, scale: .5),
      ),
    );
  }
}

/// Vẽ một nền: màu / chuyển sắc 165° rồi hoạ tiết lặp (một lớp, độ đậm của
/// màu nét — chỗ nét chồng nhau không đậm lên, như `mask` của bản web).
class ChatBackgroundPainter extends CustomPainter {
  ChatBackgroundPainter(this.background, {required this.dark, this.scale = 1});

  final ChatBackground background;
  final bool dark;
  final double scale;

  @override
  void paint(Canvas canvas, Size size) {
    final shade = background.shade(dark: dark);
    final rect = Offset.zero & size;
    final fill = Paint();
    if (shade.stops.length > 1) {
      fill.shader = LinearGradient(
        begin: const Alignment(-.27, -1),
        end: const Alignment(.27, 1),
        colors: shade.stops,
      ).createShader(rect);
    } else {
      fill.color = shade.stops.first;
    }
    canvas.drawRect(rect, fill);

    final pattern = background.pattern;
    final ink = shade.pattern;
    if (pattern == null || ink == null) return;
    final tile = _ChatPatternTile.of(pattern);
    final solid = ink.withValues(alpha: 1);
    final body = Paint()..color = solid;
    final line = Paint()
      ..color = solid
      ..style = PaintingStyle.stroke
      ..strokeWidth = tile.strokeWidth;
    canvas
      ..save()
      ..clipRect(rect)
      ..saveLayer(rect, Paint()..color = Color.fromRGBO(0, 0, 0, ink.a))
      ..scale(scale);
    final w = size.width / scale, h = size.height / scale;
    for (var y = 0.0; y < h; y += tile.size.height) {
      for (var x = 0.0; x < w; x += tile.size.width) {
        canvas
          ..save()
          ..translate(x, y)
          ..drawPath(tile.fill, body)
          ..drawPath(tile.stroke, line)
          ..restore();
      }
    }
    canvas
      ..restore()
      ..restore();
  }

  @override
  bool shouldRepaint(ChatBackgroundPainter old) =>
      old.background.code != background.code ||
      old.dark != dark ||
      old.scale != scale;
}

/// Một ô hoạ tiết (toạ độ theo SVG của artifact), dựng một lần.
class _ChatPatternTile {
  _ChatPatternTile(this.size, this.fill, this.stroke, this.strokeWidth);

  final Size size;
  final Path fill;
  final Path stroke;
  final double strokeWidth;

  static final _cache = <ChatPattern, _ChatPatternTile>{};

  static _ChatPatternTile of(ChatPattern p) => _cache[p] ??= switch (p) {
    ChatPattern.khuong => _khuong(),
    ChatPattern.phim => _phim(),
    ChatPattern.not => _not(),
  };

  /// Nốt: đầu nốt bầu dục nghiêng −20° + đuôi 1,6 × 25.
  static void _note(Path path, double x, double y) {
    final head = Path()
      ..addOval(Rect.fromCenter(center: Offset(x, y), width: 10, height: 7.2));
    final a = -20 * math.pi / 180;
    final c = math.cos(a), s = math.sin(a);
    // Xoay quanh (x, y): ma trận cột 4×4.
    final m = Float64List.fromList([
      c, s, 0, 0, //
      -s, c, 0, 0, //
      0, 0, 1, 0, //
      x - c * x + s * y, y - s * x - c * y, 0, 1, //
    ]);
    path
      ..addPath(head.transform(m), Offset.zero)
      ..addRect(Rect.fromLTWH(x + 3.6, y - 25, 1.6, 25));
  }

  static Path _quad(List<Offset> points) => Path()..addPolygon(points, true);

  static _ChatPatternTile _khuong() {
    final stroke = Path();
    for (final y in const <double>[30, 37, 44, 51, 58]) {
      stroke
        ..moveTo(0, y)
        ..lineTo(180, y);
    }
    final fill = Path();
    _note(fill, 38, 51);
    _note(fill, 96, 40.5);
    _note(fill, 118, 47);
    fill.addPath(
      _quad(const [
        Offset(99.6, 15.5),
        Offset(123.2, 22),
        Offset(123.2, 26),
        Offset(99.6, 19.5),
      ]),
      Offset.zero,
    );
    _note(fill, 156, 58);
    return _ChatPatternTile(const Size(180, 110), fill, stroke, 1.2);
  }

  static _ChatPatternTile _phim() {
    final fill = Path(), stroke = Path();
    void key(double x, double y) {
      stroke
        ..addRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(x, y, 30, 22),
            const Radius.circular(2),
          ),
        )
        ..moveTo(x + 10, y)
        ..lineTo(x + 10, y + 22)
        ..moveTo(x + 20, y)
        ..lineTo(x + 20, y + 22);
      for (final dx in const <double>[7, 17]) {
        fill.addRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(x + dx, y, 6, 13),
            const Radius.circular(1),
          ),
        );
      }
    }

    key(12, 14);
    key(84, 70);
    return _ChatPatternTile(const Size(144, 112), fill, stroke, 1.2);
  }

  static _ChatPatternTile _not() {
    final fill = Path();
    _note(fill, 28, 50);
    fill
      ..moveTo(33.6, 25)
      ..relativeCubicTo(1, 7, 9, 9, 8, 18)
      ..relativeCubicTo(3, -9, -5, -12, -6.4, -16)
      ..close();
    _note(fill, 100, 32);
    _note(fill, 80, 104);
    _note(fill, 100, 98);
    fill.addPath(
      _quad(const [
        Offset(83.4, 79),
        Offset(105.2, 73),
        Offset(105.2, 77),
        Offset(83.4, 83),
      ]),
      Offset.zero,
    );
    // Dấu thăng.
    final stroke = Path()
      ..moveTo(27, 108)
      ..relativeLineTo(0, 20)
      ..moveTo(33, 106)
      ..relativeLineTo(0, 20)
      ..moveTo(23, 116)
      ..relativeLineTo(14, -4)
      ..moveTo(23, 124)
      ..relativeLineTo(14, -4);
    return _ChatPatternTile(const Size(140, 140), fill, stroke, 1.6);
  }
}
