part of 'chat_bubble.dart';

extension _ChatBubbleBody on _ChatBubbleState {
  Widget _bubbleBody(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final out = widget.outbound;
    final onFill = out && !m.recalled;
    // Nền chat khác Mặc định: bong bóng nhận đặc `card` + viền 0,5 (Sáng).
    final backdrop = ChatBackdropScope.of(context);
    final fill = m.recalled
        ? Colors.transparent
        : out
        ? OmniColors.primaryFillOf(context)
        : backdrop?.incoming ??
              OmniColors.byBrightness(
                context,
                OmniColors.muted,
                OmniColors.darkMuted,
              );
    final edge = out || m.recalled ? null : backdrop?.incomingEdge;
    final ink = onFill ? Colors.white : scheme.onSurface;
    const round = Radius.circular(19);
    final top = Radius.circular(widget.groupedWithPrevious ? 6 : 19);
    final tail = Radius.circular(widget.lastInGroup ? 5 : 6);
    final radius = out
        ? BorderRadius.only(
            topLeft: round,
            bottomLeft: round,
            topRight: top,
            bottomRight: tail,
          )
        : BorderRadius.only(
            topRight: round,
            bottomRight: round,
            topLeft: top,
            bottomLeft: tail,
          );

    final media = m.attachments.where((a) => a.isMedia).toList();
    final files = m.attachments.where((a) => !a.isMedia).toList();
    final hasText = m.body.trim().isNotEmpty || m.recalled;

    // Nhãn dán và tin chỉ 1–3 emoji: vẽ to, không bong bóng (thiết kế
    // "Tương tác Nhắn tin"). Trả lời / cảm xúc / thu hồi như tin thường.
    final emojiCount =
        !m.recalled &&
            m.sticker == null &&
            m.attachments.isEmpty &&
            m.replyTo == null
        ? ChatEmojiTable.emojiOnlyCount(m.body)
        : 0;
    if (m.isSticker || (emojiCount >= 1 && emojiCount <= 3)) {
      final Widget art = m.isSticker
          ? _StickerArt(sticker: m.sticker!)
          : Padding(
              key: const Key('chat-big-emoji'),
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Text(
                m.body.trim(),
                textScaler: TextScaler.noScaling,
                style: TextStyle(
                  fontSize: emojiCount == 1 ? 56 : 44,
                  height: 1.15,
                  letterSpacing: 2,
                ),
              ),
            );
      return _gestures(
        context,
        Column(
          crossAxisAlignment: out
              ? CrossAxisAlignment.end
              : CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (m.replyTo != null) _Quote(reply: m.replyTo!, onFill: false),
            DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                border: widget.highlight
                    ? Border.all(color: scheme.primary, width: 2)
                    : null,
              ),
              child: art,
            ),
          ],
        ),
      );
    }

    final content = <Widget>[
      if (m.replyTo != null && !m.recalled)
        _Quote(reply: m.replyTo!, onFill: onFill),
      if (m.recalled)
        Text(
          'Tin nhắn đã được thu hồi',
          style: OmniChatType.message.copyWith(
            fontStyle: FontStyle.italic,
            color: scheme.onSurfaceVariant,
          ),
        )
      else if (hasText)
        _MessageText(
          text: m.body,
          color: ink,
          outbound: out,
          marks: widget.marks,
        ),
    ];

    final textBox = content.isEmpty
        ? null
        : DecoratedBox(
            decoration: BoxDecoration(
              color: fill,
              borderRadius: radius,
              border: m.recalled
                  ? Border.all(color: scheme.outlineVariant)
                  : (widget.highlight
                        ? Border.all(color: scheme.primary, width: 2)
                        : (edge == null
                              ? null
                              : Border.all(color: edge, width: .5))),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: content,
              ),
            ),
          );

    final body = Column(
      crossAxisAlignment: out
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        // Album trên, thẻ tệp dưới, chữ cuối — vẫn MỘT tin (duyệt 02/12/2026).
        if (!m.recalled && media.isNotEmpty)
          Padding(
            padding: EdgeInsets.only(
              bottom: files.isEmpty && textBox == null ? 0 : 4,
            ),
            child: ChatAlbum(
              media: media,
              outbound: out,
              tail: widget.lastInGroup && files.isEmpty && textBox == null,
              onOpen: m.isPending ? null : (i) => _openAlbum(context, media, i),
              onRetry: (a) => widget.onRetryFile != null
                  ? widget.onRetryFile!(a)
                  : widget.onRetry?.call(),
            ),
          ),
        if (!m.recalled)
          for (final f in files) _FileCard(attachment: f),
        ?textBox,
      ],
    );

    return _gestures(context, body);
  }

  /// Mở trình xem đúng ô đã chạm; vuốt qua mọi ảnh của album. Video mở
  /// ngoài (trình xem chỉ cho ảnh).
  void _openAlbum(BuildContext context, List<ChatAttachment> media, int i) {
    final tapped = media[i];
    if (tapped.isVideo) {
      if (tapped.url.isNotEmpty) {
        launchUrl(Uri.parse(tapped.url), mode: LaunchMode.externalApplication);
      }
      return;
    }
    final images = media.where((a) => a.isImage).toList();
    // Người gửi là dòng đậm ([OmniViewerImage.title]); dòng phụ chỉ giờ.
    final caption = m.createdAt == null
        ? null
        : ChatFormat.searchStamp(m.createdAt!);
    openOmniImageViewer(
      context,
      images: [
        for (final a in images)
          OmniViewerImage(
            url: a.expired ? '' : a.url,
            name: a.name,
            title: m.senderName,
            caption: caption,
            thumbUrl: a.thumbUrl.isNotEmpty ? a.thumbUrl : a.url,
          ),
      ],
      initialIndex: images.indexOf(tapped),
    );
  }

  /// Chạm = hiện nút ⋯, nhấn giữ = menu, chạm đúp = 👍; đang gửi thì mờ.
  Widget _gestures(BuildContext context, Widget body) {
    final motion = OmniMotion.enabled(context);
    return GestureDetector(
      onTap: _interactive
          ? () => _setState(() => _showMore = !_showMore)
          : null,
      onLongPress: _interactive && widget.onMenu != null
          ? () {
              HapticFeedback.mediumImpact();
              widget.onMenu!();
            }
          : null,
      onDoubleTap: _interactive ? widget.onLike : null,
      child: AnimatedOpacity(
        opacity: m.sendState == ChatSendState.sending ? .7 : 1,
        duration: motion ? const Duration(milliseconds: 200) : Duration.zero,
        child: body,
      ),
    );
  }

  Widget _reactions(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Transform.translate(
      offset: const Offset(0, -4),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Semantics(
          button: true,
          label:
              'Cảm xúc: ${m.reactions.map((r) => '${r.emoji} ${r.count}').join(', ')}',
          excludeSemantics: true,
          child: InkWell(
            key: ValueKey('chat-reactions-${m.key}'),
            onTap: widget.onReactions,
            borderRadius: BorderRadius.circular(999),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 32),
              child: Wrap(
                spacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (final r in m.reactions)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.surface,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: r.userIds.contains(widget.myId)
                              ? scheme.primary
                              : scheme.outlineVariant,
                        ),
                      ),
                      child: Text(
                        r.count > 1 ? '${r.emoji} ${r.count}' : r.emoji,
                        style: OmniChatType.reactionChip.copyWith(
                          color: scheme.onSurface,
                          fontFeatures: OmniType.tabular,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _meta(BuildContext context, String text, {IconData? icon}) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 2, 4, 0),
      child: ChatMetaPill(
        builder: (context, ink) {
          final color = ink ?? Theme.of(context).colorScheme.onSurfaceVariant;
          return Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: OmniIconSize.xs, color: color),
                const SizedBox(width: 3),
              ],
              Text(text, style: OmniChatType.meta.copyWith(color: color)),
            ],
          );
        },
      ),
    );
  }
}
