import 'package:flutter/widgets.dart';

import 'omni_fold.dart';

/// Chữ có phần khớp câu tìm tô đậm 700 (thanh tìm chung, duyệt 01/12/2026):
/// gõ "ha" thì dòng "Thu Hà" in đậm "Hà". Khớp không dấu, không hoa thường —
/// cùng luật với [omniMatches]. Không khớp thì in chữ thường.
class OmniHighlight extends StatelessWidget {
  const OmniHighlight(
    this.text, {
    super.key,
    required this.query,
    this.style,
    this.matchStyle,
    this.wordStart = false,
    this.maxLines = 1,
    this.overflow = TextOverflow.ellipsis,
  });

  final String text;
  final String query;
  final TextStyle? style;

  /// Kiểu phần khớp; null = [style] với độ đậm 700.
  final TextStyle? matchStyle;

  /// Chỉ tô khi khớp ở đầu từ (tên người) — xem [omniMatchIndex].
  final bool wordStart;
  final int? maxLines;
  final TextOverflow overflow;

  /// Các đoạn chữ của [text]: phần khớp mang [match], phần còn lại không kiểu.
  static List<TextSpan> spans(
    String text,
    String query, {
    required TextStyle match,
    bool wordStart = false,
  }) {
    final range = omniMatchRange(text, query, wordStart: wordStart);
    if (range == null) return [TextSpan(text: text)];
    return [
      if (range.start > 0) TextSpan(text: text.substring(0, range.start)),
      TextSpan(text: text.substring(range.start, range.end), style: match),
      if (range.end < text.length) TextSpan(text: text.substring(range.end)),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final base = DefaultTextStyle.of(context).style.merge(style);
    final match = matchStyle ?? base.copyWith(fontWeight: FontWeight.w700);
    return Text.rich(
      TextSpan(
        style: style,
        children: spans(text, query, match: match, wordStart: wordStart),
      ),
      maxLines: maxLines,
      overflow: overflow,
    );
  }
}
