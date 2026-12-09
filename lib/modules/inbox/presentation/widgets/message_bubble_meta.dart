part of 'message_bubble.dart';

/// Giữ trạng thái "đã chạm để xem giờ" của một bong bóng qua các lần danh sách
/// dựng lại. Khi giờ đã luôn hiện (tin cuối cụm) thì `toggle` là null: chạm
/// không làm gì, và không bắt chạm. Chạm vào link hay ảnh vẫn thuộc về link,
/// ảnh: bộ nhận dạng nằm sâu hơn thắng trước.
class _TapToRevealMeta extends StatefulWidget {
  const _TapToRevealMeta({required this.alwaysShow, required this.builder});

  final bool alwaysShow;
  final Widget Function(
    BuildContext context,
    bool revealed,
    VoidCallback? toggle,
  )
  builder;

  @override
  State<_TapToRevealMeta> createState() => _TapToRevealMetaState();
}

class _TapToRevealMetaState extends State<_TapToRevealMeta> {
  bool _revealed = false;

  @override
  Widget build(BuildContext context) => widget.builder(
    context,
    _revealed,
    widget.alwaysShow ? null : () => setState(() => _revealed = !_revealed),
  );
}

final _urlPattern = RegExp(
  r'(?:(?:https?://|www\.)[a-zA-Z0-9][^\s<>()]+|(?:[a-zA-Z0-9-]+\.)+(?:vn|com|net|org|io)(?:/[^\s<>()]*)?)',
  caseSensitive: false,
);

class _MessageText extends StatefulWidget {
  const _MessageText({required this.text, required this.color, this.linkColor});

  final String text;
  final Color color;

  /// Màu liên kết; null = xanh kênh chat. Tin ra nền primary dùng trắng.
  final Color? linkColor;

  @override
  State<_MessageText> createState() => _MessageTextState();
}

class _MessageTextState extends State<_MessageText> {
  final _recognizers = <TapGestureRecognizer>[];

  /// Spans (and the recognizers inside them) follow the widget's LIFECYCLE,
  /// not its builds. They used to be rebuilt in `build`, and a bubble rebuilds
  /// whenever the list does — a keystroke in the composer, a receipt, a scroll
  /// — so a link-heavy thread allocated and disposed N recognizers per frame
  /// to produce the same text. Only the text decides them; the colour is
  /// applied on the root span in `build`.
  late List<InlineSpan> _spans = _buildSpans();

  @override
  void didUpdateWidget(covariant _MessageText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text ||
        oldWidget.linkColor != widget.linkColor) {
      _spans = _buildSpans();
    }
  }

  @override
  void dispose() {
    _disposeRecognizers();
    super.dispose();
  }

  void _disposeRecognizers() {
    for (final recognizer in _recognizers) {
      recognizer.dispose();
    }
    _recognizers.clear();
  }

  Future<void> _open(String value) async {
    final normalized = value.toLowerCase().startsWith('http')
        ? value
        : 'https://$value';
    await launchUrl(
      Uri.parse(normalized),
      mode: LaunchMode.externalApplication,
    );
  }

  List<InlineSpan> _buildSpans() {
    _disposeRecognizers();

    final spans = <TextSpan>[];
    var cursor = 0;
    for (final match in _urlPattern.allMatches(widget.text)) {
      if (match.start > cursor) {
        spans.add(TextSpan(text: widget.text.substring(cursor, match.start)));
      }
      final url = match.group(0)!;
      final recognizer = TapGestureRecognizer()..onTap = () => _open(url);
      _recognizers.add(recognizer);
      spans.add(
        TextSpan(
          text: url,
          recognizer: recognizer,
          style: TextStyle(
            color: widget.linkColor ?? Theme.of(context).colorScheme.primary,
            decoration: TextDecoration.underline,
            decorationColor:
                widget.linkColor ?? Theme.of(context).colorScheme.primary,
          ),
        ),
      );
      cursor = match.end;
    }
    if (cursor < widget.text.length) {
      spans.add(TextSpan(text: widget.text.substring(cursor)));
    }
    return spans;
  }

  @override
  Widget build(BuildContext context) {
    return Text.rich(
      TextSpan(
        style: OmniChatType.message.copyWith(color: widget.color),
        children: _spans,
      ),
    );
  }
}

class _QuotedMessage extends StatelessWidget {
  const _QuotedMessage({required this.message, this.onPrimary = false});

  final Message message;

  /// Nằm trong bong bóng tin ra nền primary: màu phải đảo sang trắng.
  final bool onPrimary;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // Vạch trích theo màu chữ của bong bóng, không xanh (duyệt 26/11/2026).
    final accent = onPrimary ? Colors.white : scheme.onSurfaceVariant;
    // Chữ trích trong tin gửi trắng đặc: trắng .85 trên trắng .16 chỉ
    // 3,0–3,5:1 (C2).
    final bodyColor = onPrimary ? Colors.white : scheme.onSurfaceVariant;
    final author = message.replyToAuthorName ?? 'Tin nhắn trước đó';
    final text = message.replyToText?.trim();
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 7),
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
      decoration: BoxDecoration(
        color: onPrimary
            ? OmniColors.ink.withValues(alpha: 0.16)
            : scheme.onSurface.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(10),
        border: Border(
          left: BorderSide(color: accent.withValues(alpha: 0.85), width: 3),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            author,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: OmniChatType.meta.copyWith(
              color: accent,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            text == null || text.isEmpty ? 'Tin nhắn được trích dẫn' : text,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: OmniChatType.meta.copyWith(color: bodyColor),
          ),
        ],
      ),
    );
  }
}

class _MetaLine extends StatelessWidget {
  const _MetaLine({required this.message, this.onRetry, this.onDiscard});

  final Message message;
  final VoidCallback? onRetry;
  final VoidCallback? onDiscard;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final failed = message.status == DeliveryStatus.failed;
    // Kênh không có đường gửi đi: "Gửi lại" không bao giờ thành công.
    final onRetry = message.isChannelUnsupported ? null : this.onRetry;

    if (failed) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                LucideIcons.circleAlert,
                size: OmniIconSize.sm,
                color: OmniColors.dangerTextOf(context),
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  message.error ??
                      (message.isChannelUnsupported
                          ? kChannelUnsupportedText
                          : 'Gửi lỗi'),
                  style: OmniType.micro.copyWith(
                    color: OmniColors.dangerTextOf(context),
                  ),
                ),
              ),
            ],
          ),
          if (onRetry != null || onDiscard != null)
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: Wrap(
                spacing: 2,
                children: [
                  if (onRetry != null)
                    TextButton(
                      onPressed: onRetry,
                      style: TextButton.styleFrom(
                        minimumSize: const Size(48, 44),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: const Text('Gửi lại'),
                    ),
                  if (onDiscard != null)
                    TextButton(
                      onPressed: onDiscard,
                      style: TextButton.styleFrom(
                        minimumSize: const Size(48, 44),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        foregroundColor: scheme.onSurfaceVariant,
                      ),
                      child: const Text('Bỏ'),
                    ),
                ],
              ),
            ),
        ],
      );
    }

    // Time and tick now live inside the bubble, so a delivered message needs
    // nothing here at all — this line exists only to explain a failure.
    return const SizedBox.shrink();
  }
}

class _DeliveryReceipt extends StatelessWidget {
  const _DeliveryReceipt({
    required this.status,
    required this.fallbackColor,
    required this.showLabel,
    this.readAt,
  });

  final DeliveryStatus status;
  final Color fallbackColor;
  final bool showLabel;

  /// Khách xem lúc nào (`read_at`): "Đã xem 10:42".
  final DateTime? readAt;

  @override
  Widget build(BuildContext context) {
    final read = status == DeliveryStatus.read;
    final failed = status == DeliveryStatus.failed;
    // "Đã xem" xám như các dòng phụ khác — xanh chỉ cho hành động (duyệt
    // 26/11/2026).
    final color = failed ? OmniColors.dangerTextOf(context) : fallbackColor;
    final label = switch (status) {
      DeliveryStatus.queued => 'Đang gửi…',
      DeliveryStatus.sent => 'Đã gửi',
      DeliveryStatus.delivered => 'Đã nhận',
      DeliveryStatus.read when readAt != null =>
        'Đã xem ${Formatters.time(readAt)}',
      DeliveryStatus.read => 'Đã xem',
      DeliveryStatus.failed => 'Gửi lỗi',
      _ => 'Đã gửi',
    };
    final icon = switch (status) {
      DeliveryStatus.queued => LucideIcons.clock,
      DeliveryStatus.sent => LucideIcons.check,
      DeliveryStatus.delivered || DeliveryStatus.read => LucideIcons.checkCheck,
      DeliveryStatus.failed => LucideIcons.circleAlert,
      _ => LucideIcons.check,
    };

    return Semantics(
      label: label,
      child: AnimatedSwitcher(
        duration: OmniDuration.base,
        reverseDuration: OmniDuration.fast,
        switchInCurve: Curves.easeOutBack,
        switchOutCurve: Curves.easeIn,
        transitionBuilder: (child, animation) => FadeTransition(
          opacity: animation,
          child: ScaleTransition(scale: animation, child: child),
        ),
        child: Row(
          key: ValueKey('delivery-receipt-${status.name}'),
          mainAxisSize: MainAxisSize.min,
          children: [
            // Tin cuối: chỉ chữ "Đã xem" (kiểu iMessage); tin khác: dấu tích.
            if (!showLabel) Icon(icon, size: OmniIconSize.sm, color: color),
            if (showLabel) ...[
              Text(
                label,
                style: OmniChatType.meta.copyWith(
                  color: color,
                  fontWeight: read ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
