import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/error/app_exception.dart';
import '../../../core/utils/save_image_to_gallery.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../application/chat_media_controller.dart';
import '../domain/chat_media.dart';
import '../routes.dart';
import 'widgets/chat_media_parts.dart';

/// Về cuộc trò chuyện từ Thông tin / "Ảnh, tệp, liên kết" với [result]
/// (`ChatJumpTo`, `ChatComposeRequest`, `ChatRoutes.roomResult`): còn màn dưới
/// thì `pop` (màn dưới chuyển tiếp), mở thẳng (liên kết) thì đi tới phòng —
/// `?m=&s=` khi là đi tới tin.
void chatBackToRoom(BuildContext context, String roomId, Object result) {
  final nav = Navigator.of(context);
  if (nav.canPop()) {
    nav.pop(result);
    return;
  }
  context.goNamed(
    ChatRoutes.room,
    pathParameters: {'id': roomId},
    queryParameters: result is ChatJumpTo
        ? {'m': result.messageId, 's': '${result.seq}'}
        : const {},
  );
}

/// Ảnh (không gồm video) của [items] cho trình xem; ảnh hết hạn chỉ còn bản
/// nhỏ (`thumb_url`).
List<(ChatMediaItem, OmniViewerImage)> _viewerImages(
  List<ChatMediaItem> items,
) => [
  for (final i in items)
    if (i.file case final f? when !f.isVideo)
      if ((f.expired ? f.thumbUrl : f.url).isNotEmpty)
        (
          i,
          OmniViewerImage(
            url: f.expired ? f.thumbUrl : f.url,
            name: f.name,
            title: i.sender,
            caption: [
              ChatMediaFormat.stamp(i.createdAt),
              if (f.expired) 'Đã hết hạn trên máy chủ',
            ].where((s) => s.isNotEmpty).join(' · '),
            thumbUrl: f.thumbUrl.isNotEmpty ? f.thumbUrl : f.url,
          ),
        ),
];

/// Chạm một ô: ảnh → trình xem vuốt qua mọi ảnh của [items] (đúng ô đã chạm,
/// "x / N", người gửi + giờ, Lưu, "Đi tới tin nhắn"); video → mở ngoài.
/// Trả phần tử khi người dùng chọn "Đi tới tin nhắn".
Future<ChatMediaItem?> openChatMediaViewer(
  BuildContext context,
  List<ChatMediaItem> items,
  ChatMediaItem tapped,
) async {
  final f = tapped.file;
  if (f == null) return null;
  if (f.isVideo) {
    await openChatMediaFile(context, tapped);
    return null;
  }
  final pairs = _viewerImages(items);
  final at = pairs.indexWhere((p) => identical(p.$1, tapped));
  if (at < 0) {
    showOmniToast(context, 'Ảnh đã hết hạn trên máy chủ');
    return null;
  }
  final picked = await openOmniImageViewer(
    context,
    images: [for (final p in pairs) p.$2],
    initialIndex: at,
    actionLabel: 'Đi tới tin nhắn',
    actionIcon: LucideIcons.messageSquare,
  );
  if (picked == null) return null;
  for (final p in pairs) {
    if (identical(p.$2, picked)) return p.$1;
  }
  return null;
}

/// **Ảnh, tệp, liên kết** của một cuộc trò chuyện (đẩy từ Thông tin): bộ lọc
/// viên thuốc ba mục; Tệp / Liên kết có ô tìm; nhóm theo tháng (giờ VN); cuộn
/// vô hạn theo `next_before`. Không còn là thành viên (404) → báo + về.
class ChatMediaPage extends ConsumerStatefulWidget {
  const ChatMediaPage({
    super.key,
    required this.roomId,
    this.initialKind = ChatMediaKind.image,
  });

  final String roomId;
  final ChatMediaKind initialKind;

  @override
  ConsumerState<ChatMediaPage> createState() => _ChatMediaPageState();
}

class _ChatMediaPageState extends ConsumerState<ChatMediaPage> {
  late ChatMediaKind _kind = widget.initialKind;
  final _scroll = ScrollController();
  bool _left = false;

  (String, ChatMediaKind) get _key => (widget.roomId, _kind);

  @override
  void didUpdateWidget(ChatMediaPage old) {
    super.didUpdateWidget(old);
    // Cùng màn, đổi `?k=` (liên kết mở lại): theo mục mới.
    if (old.initialKind != widget.initialKind) _kind = widget.initialKind;
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _goTo(ChatMediaItem item) {
    chatBackToRoom(
      context,
      widget.roomId,
      ChatJumpTo(item.messageId, item.seq),
    );
  }

  /// Không còn là thành viên: báo một lần rồi về danh sách / màn trước.
  void _leave() {
    if (_left) return;
    _left = true;
    showOmniToast(context, 'Bạn không còn trong cuộc trò chuyện này');
    final nav = Navigator.of(context);
    if (nav.canPop()) {
      nav.pop();
    } else {
      context.goNamed(ChatRoutes.list);
    }
  }

  void _maybeFill(ChatMediaState s) {
    if (!s.hasMore || s.loadingMore || s.moreError) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      if (_scroll.position.maxScrollExtent <= 0) {
        ref.read(chatMediaProvider(_key).notifier).loadMore();
      }
    });
  }

  Future<void> _more(ChatMediaItem item) async {
    final pick = await showChatMediaActions(context, item);
    if (pick == null || !mounted) return;
    switch (pick) {
      case ChatMediaAction.goTo:
        _goTo(item);
      case ChatMediaAction.open:
        await openChatMediaLink(context, item);
      case ChatMediaAction.copy:
        await copyChatMediaLink(context, item.link!.url);
      case ChatMediaAction.save:
        final f = item.file!;
        if (f.mime.startsWith('image/')) {
          final messenger = ScaffoldMessenger.of(context);
          try {
            await saveNetworkImageToGallery(f.url, name: f.name);
            showOmniToast(
              null,
              'Đã lưu ảnh vào thư viện',
              messenger: messenger,
            );
          } on SaveImageException catch (e) {
            showOmniToast(null, e.message, messenger: messenger);
          }
        } else {
          await openChatMediaFile(context, item);
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<ChatMediaState>(chatMediaProvider(_key), (_, next) {
      final e = next.error;
      if (e is NotFoundException && !e.routeMissing) _leave();
    });
    final state = ref.watch(chatMediaProvider(_key));
    final ctrl = ref.read(chatMediaProvider(_key).notifier);

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: OmniAppBar(
        title: 'Ảnh, tệp, liên kết',
        showAccount: false,
        fallbackBack: () => context.goNamed(
          ChatRoutes.info,
          pathParameters: {'id': widget.roomId},
        ),
        bottom: OmniPillFilter(
          semanticsLabel: 'Loại',
          items: [
            for (final k in ChatMediaKind.values)
              OmniPillFilterItem(k.label, key: ValueKey('chat-media-${k.key}')),
          ],
          index: _kind.index,
          onChanged: (i) {
            setState(() => _kind = ChatMediaKind.values[i]);
            if (_scroll.hasClients) _scroll.jumpTo(0);
          },
        ),
      ),
      body: Column(
        children: [
          if (_kind != ChatMediaKind.image && state.error == null)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                OmniSpacing.lg,
                OmniSpacing.sm,
                OmniSpacing.lg,
                0,
              ),
              child: OmniSearchField(
                key: ValueKey('chat-media-search-${_kind.key}'),
                fieldKey: const Key('chat-media-q'),
                hint: _kind == ChatMediaKind.file
                    ? 'Tìm tên tệp'
                    : 'Tìm liên kết',
                value: state.query,
                onChanged: ctrl.search,
              ),
            ),
          Expanded(child: _body(state, ctrl)),
        ],
      ),
    );
  }

  Widget _body(ChatMediaState s, ChatMediaController ctrl) {
    if (s.loading) return _Skeleton(kind: _kind);
    if (s.error != null) {
      return OmniEmptyState(
        key: const Key('chat-media-error'),
        icon: LucideIcons.circleAlert,
        title: 'Chưa tải được',
        message: 'Kiểm tra mạng rồi thử lại.',
        tone: OmniEmptyTone.neutral,
        actionLabel: 'Thử lại',
        onAction: ctrl.load,
      );
    }
    if (s.items.isEmpty) {
      if (s.query.isNotEmpty) {
        return OmniEmptyState.filtered(
          key: const Key('chat-media-no-match'),
          title: 'Không có ${_kind.noun} khớp "${s.query}"',
          actionLabel: 'Xoá tìm',
          onAction: () => ctrl.search(''),
        );
      }
      final (icon, action) = switch (_kind) {
        ChatMediaKind.image => (LucideIcons.image, 'Gửi ảnh'),
        ChatMediaKind.file => (LucideIcons.fileText, 'Gửi tệp'),
        ChatMediaKind.link => (LucideIcons.link, 'Về cuộc trò chuyện'),
      };
      return OmniEmptyState(
        key: ValueKey('chat-media-empty-${_kind.key}'),
        icon: icon,
        title: 'Chưa có ${_kind.noun}',
        tone: _kind == ChatMediaKind.link
            ? OmniEmptyTone.neutral
            : OmniEmptyTone.accent,
        actionLabel: action,
        onAction: () => chatBackToRoom(context, widget.roomId, switch (_kind) {
          ChatMediaKind.image => const ChatComposeRequest(image: true),
          ChatMediaKind.file => const ChatComposeRequest(image: false),
          ChatMediaKind.link => ChatRoutes.roomResult,
        }),
      );
    }

    _maybeFill(s);
    final groups = <List<ChatMediaItem>>[];
    for (final i in s.items) {
      if (groups.isEmpty ||
          ChatMediaFormat.monthKey(groups.last.first.createdAt) !=
              ChatMediaFormat.monthKey(i.createdAt)) {
        groups.add([i]);
      } else {
        groups.last.add(i);
      }
    }

    final slivers = <Widget>[];
    for (final g in groups) {
      final when = g.first.createdAt;
      slivers.add(
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(top: OmniSpacing.md),
            child: OmniGroupHeader(
              title: when == null ? 'Khác' : ChatMediaFormat.month(when),
            ),
          ),
        ),
      );
      if (_kind == ChatMediaKind.image) {
        slivers.add(
          SliverGrid.builder(
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              mainAxisSpacing: 2,
              crossAxisSpacing: 2,
            ),
            itemCount: g.length,
            itemBuilder: (context, i) => ChatMediaTile(
              item: g[i],
              onTap: () async {
                final go = await openChatMediaViewer(context, s.items, g[i]);
                if (go != null && mounted) _goTo(go);
              },
              onLongPress: () => _more(g[i]),
            ),
          ),
        );
      } else {
        slivers.add(
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: OmniSpacing.lg),
            sliver: SliverToBoxAdapter(
              child: OmniGroupSection(
                dividerIndent: 68,
                children: [for (final i in g) _row(i)],
              ),
            ),
          ),
        );
      }
    }
    slivers.add(SliverToBoxAdapter(child: _footer(s, ctrl)));

    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (n.metrics.axis == Axis.vertical && n.metrics.extentAfter < 600) {
          ctrl.loadMore();
        }
        return false;
      },
      child: CustomScrollView(
        key: PageStorageKey('chat-media-list-${_kind.key}'),
        controller: _scroll,
        slivers: slivers,
      ),
    );
  }

  Widget _row(ChatMediaItem i) {
    if (i.link case final l?) {
      return ChatMediaRow(
        key: ValueKey('chat-media-row-${i.id}'),
        leading: const ChatMediaTypeBox(icon: LucideIcons.link),
        title: l.label,
        subtitle: chatLinkSubtitle(i),
        onTap: () => openChatMediaLink(context, i),
        onMore: () => _more(i),
        moreLabel: 'Tuỳ chọn cho ${l.label}',
      );
    }
    final f = i.file!;
    final (sub, icon) = chatFileSubtitle(i);
    return ChatMediaRow(
      key: ValueKey('chat-media-row-${i.id}'),
      leading: ChatMediaTypeBox(ext: f.ext),
      title: f.name,
      subtitle: sub,
      subtitleIcon: icon,
      dim: f.expired,
      onTap: () => openChatMediaFile(context, i),
      onMore: () => _more(i),
      moreLabel: 'Tuỳ chọn cho ${f.name}',
    );
  }

  Widget _footer(ChatMediaState s, ChatMediaController ctrl) {
    final scheme = Theme.of(context).colorScheme;
    final pad = const EdgeInsets.fromLTRB(
      OmniSpacing.lg,
      OmniSpacing.lg,
      OmniSpacing.lg,
      OmniSpacing.section,
    );
    if (s.loadingMore) {
      return Padding(
        padding: pad,
        child: const Center(
          child: SizedBox.square(
            dimension: 22,
            child: CircularProgressIndicator.adaptive(strokeWidth: 2),
          ),
        ),
      );
    }
    if (s.moreError) {
      return Padding(
        padding: pad,
        child: Center(
          child: TextButton.icon(
            key: const Key('chat-media-more-retry'),
            onPressed: ctrl.loadMore,
            icon: const Icon(LucideIcons.rotateCw, size: 16),
            label: const Text('Thử lại'),
          ),
        ),
      );
    }
    if (s.hasMore || _kind == ChatMediaKind.link) {
      return SizedBox(height: pad.bottom);
    }
    return Padding(
      padding: pad,
      child: Text(
        'Bản gốc giữ 30 ngày trên máy chủ',
        textAlign: TextAlign.center,
        style: OmniType.micro.copyWith(color: scheme.onSurfaceVariant),
      ),
    );
  }
}

/// Khung xương đúng hình: đầu tháng + lưới 3 cột (ảnh) / thẻ 5 dòng (tệp,
/// liên kết).
class _Skeleton extends StatelessWidget {
  const _Skeleton({required this.kind});

  final ChatMediaKind kind;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListView(
      key: const Key('chat-media-skeleton'),
      physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.zero,
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(
            OmniSpacing.lg,
            OmniSpacing.xl,
            OmniSpacing.lg,
            OmniSpacing.sm,
          ),
          child: Align(
            alignment: Alignment.centerLeft,
            child: OmniSkeletonBox(width: 110, height: 13),
          ),
        ),
        if (kind == ChatMediaKind.image)
          GridView.count(
            crossAxisCount: 3,
            mainAxisSpacing: 2,
            crossAxisSpacing: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            children: [
              for (var i = 0; i < 15; i++) const OmniSkeletonBox(radius: 0),
            ],
          )
        else
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: OmniSpacing.lg),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: scheme.surface,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                children: [
                  for (var j = 0; j < 5; j++)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: OmniSpacing.lg,
                        vertical: OmniSpacing.md,
                      ),
                      child: Row(
                        children: [
                          const OmniSkeletonBox(width: 40, height: 40),
                          const SizedBox(width: OmniSpacing.md),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                FractionallySizedBox(
                                  widthFactor: .78 - j * .07,
                                  child: const OmniSkeletonBox(height: 13),
                                ),
                                const SizedBox(height: OmniSpacing.sm),
                                const FractionallySizedBox(
                                  widthFactor: .46,
                                  child: OmniSkeletonBox(height: 11),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// Lối vào ở Thông tin phòng: "ẢNH VÀ VIDEO" dải 4 ô, "TỆP" và "LIÊN KẾT" 2
/// dòng gần nhất, mỗi nhóm "Xem tất cả". Nhóm rỗng ẩn; cả ba rỗng (hay API
/// chưa có `/media`) thì không vẽ gì.
class ChatInfoMedia extends ConsumerWidget {
  const ChatInfoMedia({
    super.key,
    required this.roomId,
    required this.onOpenAll,
    required this.onGoTo,
  });

  final String roomId;
  final ValueChanged<ChatMediaKind> onOpenAll;
  final ValueChanged<ChatMediaItem> onGoTo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final preview = ref.watch(chatMediaPreviewProvider(roomId)).valueOrNull;
    if (preview == null || preview.isEmpty) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;

    Widget seeAll(ChatMediaKind kind) => Semantics(
      button: true,
      label: 'Xem tất cả ${kind.label.toLowerCase()}',
      excludeSemantics: true,
      child: InkWell(
        key: ValueKey('chat-info-media-all-${kind.key}'),
        borderRadius: BorderRadius.circular(OmniRadius.sm),
        onTap: () => onOpenAll(kind),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 32, minWidth: 44),
          child: Center(
            child: Text(
              'Xem tất cả',
              style: OmniType.body.copyWith(color: scheme.primary),
            ),
          ),
        ),
      ),
    );

    final groups = <Widget>[
      if (preview.images.isNotEmpty)
        Column(
          key: const Key('chat-info-media-images'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            OmniGroupHeader(
              title: 'Ảnh và video',
              trailing: seeAll(ChatMediaKind.image),
            ),
            DecoratedBox(
              decoration: BoxDecoration(
                color: scheme.surface,
                borderRadius: BorderRadius.circular(16),
                boxShadow: OmniShadows.groupOf(context),
              ),
              child: Padding(
                padding: const EdgeInsets.all(OmniSpacing.md),
                child: Row(
                  children: [
                    for (var i = 0; i < 4; i++) ...[
                      if (i > 0) const SizedBox(width: OmniSpacing.xs),
                      Expanded(
                        child: AspectRatio(
                          aspectRatio: 1,
                          child: i < preview.images.length
                              ? ChatMediaTile(
                                  item: preview.images[i],
                                  radius: 6,
                                  onTap: () async {
                                    final go = await openChatMediaViewer(
                                      context,
                                      preview.images,
                                      preview.images[i],
                                    );
                                    if (go != null) onGoTo(go);
                                  },
                                )
                              : const SizedBox.shrink(),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      if (preview.files.isNotEmpty)
        OmniGroupSection(
          key: const Key('chat-info-media-files'),
          trailingTitle: seeAll(ChatMediaKind.file),
          title: 'Tệp',
          dividerIndent: 68,
          children: [
            for (final i in preview.files)
              Builder(
                builder: (context) {
                  final (sub, icon) = chatFileSubtitle(i, compact: true);
                  return ChatMediaRow(
                    key: ValueKey('chat-info-media-${i.id}'),
                    leading: ChatMediaTypeBox(ext: i.file!.ext),
                    title: i.file!.name,
                    subtitle: sub,
                    subtitleIcon: icon,
                    dim: i.file!.expired,
                    onTap: () => openChatMediaFile(context, i),
                  );
                },
              ),
          ],
        ),
      if (preview.links.isNotEmpty)
        OmniGroupSection(
          key: const Key('chat-info-media-links'),
          title: 'Liên kết',
          trailingTitle: seeAll(ChatMediaKind.link),
          dividerIndent: 68,
          children: [
            for (final i in preview.links)
              ChatMediaRow(
                key: ValueKey('chat-info-media-${i.id}'),
                leading: const ChatMediaTypeBox(icon: LucideIcons.link),
                title: i.link!.label,
                subtitle: chatLinkSubtitle(i, compact: true),
                onTap: () => openChatMediaLink(context, i),
              ),
          ],
        ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final g in groups) ...[
          const SizedBox(height: OmniGroupSection.gap),
          g,
        ],
      ],
    );
  }
}
