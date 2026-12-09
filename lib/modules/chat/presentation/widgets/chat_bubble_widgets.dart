part of 'chat_bubble.dart';

/// Nhãn dán 120 × 120, không bong bóng. Mã lạ (gói mới hơn app) → ô xám
/// "Nhãn dán" thay vì vỡ.
class _StickerArt extends StatelessWidget {
  const _StickerArt({required this.sticker});

  final ChatStickerRef sticker;

  @override
  Widget build(BuildContext context) {
    final s = ChatStickers.find(sticker);
    final scheme = Theme.of(context).colorScheme;
    final fallback = Container(
      width: 120,
      height: 120,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Text(
        'Nhãn dán',
        style: OmniChatType.meta.copyWith(color: scheme.onSurfaceVariant),
      ),
    );
    return Semantics(
      key: const Key('chat-sticker'),
      image: true,
      label: s == null ? 'Nhãn dán' : 'Nhãn dán: ${s.label}',
      excludeSemantics: true,
      child: s == null
          ? fallback
          : Image.asset(
              s.asset,
              width: 120,
              height: 120,
              errorBuilder: (_, _, _) => fallback,
            ),
    );
  }
}

/// Nhóm: chỉ avatar người đã xem (tối đa 5 chồng nhau, quá thì "+N"), không chữ; cả dòng là nút cao 44 mở
/// danh sách Đã xem / Chưa xem. 1-1: một avatar người kia, không bấm (giờ xem ở nhãn đọc màn hình). Tin đã
/// sửa thêm "Đã sửa" phía trước.
class _ReceiptButton extends StatelessWidget {
  const _ReceiptButton({required this.receipt, this.prefix = ''});

  final ChatReceipt receipt;
  final String prefix;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final backdrop = ChatBackdropScope.of(context);
    final pill = backdrop != null && backdrop.pill;
    final color = pill ? backdrop.pillInk : scheme.onSurfaceVariant;
    final faces = receipt.avatars.take(5).toList();
    final more = receipt.avatars.length - faces.length;
    return Semantics(
      button: receipt.onTap != null,
      label: receipt.onTap != null
          ? '$prefix${receipt.text}, xem danh sách'
          : '$prefix${receipt.text}',
      excludeSemantics: true,
      child: InkWell(
        key: const Key('chat-receipt'),
        onTap: receipt.onTap,
        borderRadius: BorderRadius.circular(8),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Align(
              widthFactor: 1,
              heightFactor: 1,
              child: ChatMetaPill(
                builder: (_, _) => Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (faces.isNotEmpty) ...[
                      SizedBox(
                        width: 16 + 12.0 * (faces.length - 1),
                        height: 16,
                        child: Stack(
                          children: [
                            for (var i = 0; i < faces.length; i++)
                              Positioned(
                                left: 12.0 * i,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: pill
                                          ? backdrop.pillColor
                                          : OmniColors.threadOf(context),
                                      width: 1.5,
                                    ),
                                  ),
                                  child: OmniAvatar(
                                    name: faces[i].name,
                                    imageUrl: faces[i].avatar,
                                    size: 16,
                                    borderRadius: 999,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                    if (more > 0)
                      Padding(
                        padding: const EdgeInsets.only(left: 4),
                        child: Text(
                          '+$more',
                          style: OmniChatType.meta.copyWith(color: color),
                        ),
                      ),
                    // Không có avatar (dữ liệu cũ) → giữ chữ để vẫn biết đã xem.
                    if (prefix.isNotEmpty || faces.isEmpty)
                      Padding(
                        padding: EdgeInsets.only(left: faces.isEmpty ? 0 : 6),
                        child: Text(
                          faces.isEmpty
                              ? '$prefix${receipt.text}'
                              : prefix.replaceAll(' · ', ''),
                          style: OmniChatType.meta.copyWith(color: color),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Chữ tin: `@Tên` đậm (nhắc người), liên kết bấm được.
class _MessageText extends StatelessWidget {
  const _MessageText({
    required this.text,
    required this.color,
    required this.outbound,
    this.marks = const [],
  });

  final String text;
  final Color color;
  final bool outbound;
  final List<String> marks;

  static final _token = RegExp(r'(@[^\s@]+)|(https?://\S+)');
  static final _word = RegExp(r'[\p{L}\p{N}]+', unicode: true);

  /// Chữ thường kèm tô vàng phần đầu từ khớp [marks] (khớp không dấu, như
  /// máy chủ).
  void _plain(List<InlineSpan> spans, String chunk) {
    if (marks.isEmpty) {
      spans.add(TextSpan(text: chunk));
      return;
    }
    var at = 0;
    for (final w in _word.allMatches(chunk)) {
      final folded = foldDiacritics(w.group(0)!);
      var len = 0;
      for (final t in marks) {
        if (t.isNotEmpty && folded.startsWith(t) && t.length > len) {
          len = t.length;
        }
      }
      if (len == 0) continue;
      if (w.start > at) spans.add(TextSpan(text: chunk.substring(at, w.start)));
      spans.add(
        TextSpan(
          text: chunk.substring(w.start, w.start + len),
          style: const TextStyle(
            backgroundColor: OmniColors.searchMark,
            color: OmniColors.searchMarkForeground,
          ),
        ),
      );
      at = w.start + len;
    }
    if (at < chunk.length) spans.add(TextSpan(text: chunk.substring(at)));
  }

  @override
  Widget build(BuildContext context) {
    final base = OmniChatType.message.copyWith(color: color);
    final spans = <InlineSpan>[];
    var at = 0;
    for (final match in _token.allMatches(text)) {
      if (match.start > at) {
        _plain(spans, text.substring(at, match.start));
      }
      final value = match.group(0)!;
      if (match.group(1) != null) {
        spans.add(
          TextSpan(
            text: value,
            style: TextStyle(
              fontWeight: FontWeight.w600,
              decoration: outbound ? TextDecoration.underline : null,
              decorationColor: color,
            ),
          ),
        );
      } else {
        spans.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.baseline,
            baseline: TextBaseline.alphabetic,
            child: GestureDetector(
              onTap: () {
                final uri = Uri.tryParse(value);
                if (uri != null) {
                  launchUrl(uri, mode: LaunchMode.externalApplication);
                }
              },
              child: Text(
                value,
                style: base.copyWith(
                  decoration: TextDecoration.underline,
                  decorationColor: color,
                ),
              ),
            ),
          ),
        );
      }
      at = match.end;
    }
    if (at < text.length) _plain(spans, text.substring(at));
    return Text.rich(TextSpan(children: spans), style: base);
  }
}

/// Vòng vàng quanh kết quả tìm đang chọn (`.x-tgt`): nhấp nháy 2 lần rồi
/// đứng; giảm chuyển động → đứng ngay.
class _TargetRing extends StatefulWidget {
  const _TargetRing({super.key, required this.child});

  final Widget child;

  @override
  State<_TargetRing> createState() => _TargetRingState();
}

class _TargetRingState extends State<_TargetRing>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );
  late final Animation<double> _blink = TweenSequence<double>([
    TweenSequenceItem(tween: Tween(begin: 0, end: 1), weight: 1),
    TweenSequenceItem(tween: Tween(begin: 1, end: .15), weight: 1),
    TweenSequenceItem(tween: Tween(begin: .15, end: 1), weight: 1),
    TweenSequenceItem(tween: Tween(begin: 1, end: .15), weight: 1),
    TweenSequenceItem(tween: Tween(begin: .15, end: 1), weight: 2),
  ]).animate(_c);
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (OmniMotion.enabled(context)) {
      _c.forward();
    } else {
      _c.value = 1;
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _blink,
      builder: (_, child) => DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(21),
          border: Border.all(
            color: OmniColors.searchMark.withValues(alpha: _blink.value),
            width: 2.5,
          ),
        ),
        child: child,
      ),
      child: Padding(padding: const EdgeInsets.all(3), child: widget.child),
    );
  }
}

/// Trích tin được trả lời trong bong bóng: vạch trái 3 theo màu chữ bong
/// bóng (không xanh — `.th-q`), bo 10.
class _Quote extends StatelessWidget {
  const _Quote({required this.reply, required this.onFill});

  final ChatReplyRef reply;
  final bool onFill;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ink = onFill ? Colors.white : scheme.onSurface;
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
      decoration: BoxDecoration(
        color: onFill
            ? Colors.white.withValues(alpha: .16)
            : scheme.surface.withValues(alpha: .7),
        borderRadius: BorderRadius.circular(10),
        border: Border(left: BorderSide(color: ink, width: 3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            reply.senderName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: OmniChatType.meta.copyWith(
              color: ink,
              fontWeight: FontWeight.w600,
            ),
          ),
          Text(
            reply.preview,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: OmniChatType.meta.copyWith(color: ink),
          ),
        ],
      ),
    );
  }
}

/// Thẻ tệp (`.th-file`): nền `card` đặc, ô icon 40 nền nhấn nhạt, tên ≤ 2
/// dòng, dòng phụ "PDF · 290 KB".
class _FileCard extends StatelessWidget {
  const _FileCard({required this.attachment});

  final ChatAttachment attachment;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final meta = ChatFormat.fileMeta(attachment);
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Material(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: scheme.outlineVariant, width: .5),
        ),
        child: InkWell(
          onTap: attachment.url.isEmpty
              ? null
              : () => launchUrl(
                  Uri.parse(attachment.url),
                  mode: LaunchMode.externalApplication,
                ),
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: OmniColors.byBrightness(
                      context,
                      OmniColors.accent,
                      OmniColors.darkAccent,
                    ),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    LucideIcons.fileText,
                    size: 20,
                    color: OmniColors.byBrightness(
                      context,
                      OmniColors.accentForeground,
                      OmniColors.darkAccentForeground,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        attachment.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: OmniType.bodySm.copyWith(
                          color: scheme.onSurface,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (meta.isNotEmpty)
                        Text(
                          meta,
                          style: OmniChatType.meta.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Tin gửi lỗi: "Chưa gửi được" đỏ + Gửi lại · Bỏ (vùng chạm 44). Không bao
/// giờ tự gửi lại.
class _FailedLine extends StatelessWidget {
  const _FailedLine({this.onRetry, this.onDiscard, this.error});

  final VoidCallback? onRetry;
  final VoidCallback? onDiscard;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final red = OmniColors.dangerTextOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2, right: 2),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(LucideIcons.circleAlert, size: OmniIconSize.sm, color: red),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  error == null || error!.isEmpty ? 'Chưa gửi được' : error!,
                  style: OmniType.micro.copyWith(color: red),
                ),
              ),
            ],
          ),
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextButton(
              key: const Key('chat-retry'),
              onPressed: onRetry,
              style: TextButton.styleFrom(minimumSize: const Size(48, 44)),
              child: const Text('Gửi lại'),
            ),
            TextButton(
              key: const Key('chat-discard'),
              onPressed: onDiscard,
              style: TextButton.styleFrom(
                minimumSize: const Size(48, 44),
                foregroundColor: scheme.onSurfaceVariant,
              ),
              child: const Text('Bỏ'),
            ),
          ],
        ),
      ],
    );
  }
}
