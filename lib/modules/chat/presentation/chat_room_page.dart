import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/error/app_exception.dart';
import '../../../core/realtime/realtime_client.dart';
import '../../../core/utils/formatters.dart';
import '../../../design/components/components.dart';
import '../../../design/platform/omni_platform.dart';
import '../../../design/tokens/tokens.dart';
import '../application/chat_providers.dart';
import '../application/chat_thread_controller.dart';
import '../domain/chat_format.dart';
import '../domain/chat_models.dart';
import '../routes.dart';
import 'chat_disabled_view.dart';
import 'chat_list_page.dart' show ChatRoomAvatar;
import 'widgets/chat_bubble.dart';
import 'widgets/chat_composer.dart';

/// Cuộc trò chuyện (màn đẩy, che thanh tab): đầu màn ‹ · avatar + tên + "6
/// người" / "Hùng đang soạn…" · ⓘ; tin xếp từ dưới lên; ô soạn ghim đáy.
/// Đã rời nhóm → thanh báo thay ô soạn (vẫn đọc tin cũ).
class ChatRoomPage extends ConsumerStatefulWidget {
  const ChatRoomPage({
    super.key,
    required this.roomId,
    this.focusMessageId,
    this.focusSeq,
  });

  final String roomId;

  /// Mở từ chuông "nhắc bạn" / kết quả tìm: cuộn tới tin này (nạp tin cũ tới
  /// [focusSeq] nếu cần) và viền một nhịp.
  final String? focusMessageId;
  final int? focusSeq;

  @override
  ConsumerState<ChatRoomPage> createState() => _ChatRoomPageState();
}

class _ChatRoomPageState extends ConsumerState<ChatRoomPage>
    with WidgetsBindingObserver {
  final _scroll = ScrollController();
  final _keys = <String, GlobalKey>{};
  ChatReplyRef? _reply;
  ChatMessage? _editing;
  String? _highlight;
  bool _focused = false;
  late final StateController<String?> _openRoom = ref.read(
    openChatRoomProvider.notifier,
  );

  ChatThreadController get _thread =>
      ref.read(chatThreadProvider(widget.roomId).notifier);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _highlight = widget.focusMessageId;
    _scroll.addListener(() {
      // Danh sách đảo: "đầu" (tin cũ) là cuối cuộn.
      if (_scroll.position.extentAfter < 300) _thread.loadOlder();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _setVisible(true);
    });
  }

  /// Màn đang hiện: đánh dấu đọc + giữ "phòng đang mở" để push tiền cảnh của
  /// chính phòng này không hiện.
  void _setVisible(bool visible) {
    _thread.setVisible(visible);
    if (visible) {
      _openRoom.state = widget.roomId;
    } else if (_openRoom.state == widget.roomId) {
      _openRoom.state = null;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _setVisible(state == AppLifecycleState.resumed);
  }

  @override
  void dispose() {
    final open = _openRoom;
    final id = widget.roomId;
    // Sau khung hình: không đổi provider giữa lúc cây widget đang gỡ.
    Future.microtask(() {
      // Cả ProviderScope có thể đã gỡ cùng màn (đăng xuất, test).
      if (open.mounted && open.state == id) open.state = null;
    });
    WidgetsBinding.instance.removeObserver(this);
    _scroll.dispose();
    super.dispose();
  }

  Future<List<ChatLocalFile>> _pick(bool image) async {
    try {
      if (image) {
        final picked = await ImagePicker().pickMultiImage(
          imageQuality: 85,
          maxWidth: 2048,
          maxHeight: 2048,
          limit: 10,
        );
        return [
          for (final x in picked)
            ChatLocalFile(path: x.path, name: x.name, image: true),
        ];
      }
      final result = await FilePicker.pickFiles(allowMultiple: true);
      return [
        for (final f in result?.files ?? const <PlatformFile>[])
          if (f.path != null) ChatLocalFile(path: f.path!, name: f.name),
      ];
    } on PlatformException {
      if (mounted) {
        showOmniToast(
          context,
          'Không mở được trình chọn. Kiểm tra quyền trong Cài đặt.',
        );
      }
      return const [];
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    try {
      await action();
    } on AppException catch (e) {
      if (mounted) showOmniToast(context, humanError(e));
    }
  }

  void _replyTo(ChatMessage m) {
    setState(() {
      _editing = null;
      _reply = ChatReplyRef(
        id: m.id,
        seq: m.seq,
        senderName: m.senderName,
        preview: m.body.isNotEmpty
            ? m.body
            : (m.attachments.isNotEmpty ? m.attachments.first.name : ''),
      );
    });
  }

  Future<void> _menu(ChatMessage m, bool outbound, Widget bubble) async {
    final myId = ref.read(chatMeProvider).id;
    final canModify = m.canModify(myId, DateTime.now());
    final myKey = m.myReactionKey(myId);
    await showMessageActions(
      context: context,
      bubble: bubble,
      outbound: outbound,
      reactionChoices: ChatReactions.emojis,
      myReaction: myKey == null ? null : ChatReactions.emojiOf(myKey),
      onReact: (emoji) {
        final key = ChatReactions.keyOf(emoji);
        if (key != null) _run(() => _thread.react(m, key));
      },
      items: [
        MessageActionItem(
          label: 'Trả lời',
          icon: LucideIcons.reply,
          onTap: () => _replyTo(m),
        ),
        if (m.body.isNotEmpty)
          MessageActionItem(
            label: 'Sao chép',
            icon: LucideIcons.copy,
            onTap: () {
              Clipboard.setData(ClipboardData(text: m.body));
              showOmniToast(context, 'Đã sao chép');
            },
          ),
        if (canModify && m.body.isNotEmpty)
          MessageActionItem(
            label: 'Sửa',
            icon: LucideIcons.pencil,
            onTap: () => setState(() {
              _reply = null;
              _editing = m;
            }),
          ),
        if (canModify)
          MessageActionItem(
            label: 'Thu hồi',
            icon: LucideIcons.undo2,
            onTap: () => _recall(m),
          ),
      ],
    );
  }

  Future<void> _recall(ChatMessage m) async {
    final sure = await showOmniConfirm(
      context: context,
      title: 'Thu hồi tin này?',
      message: m.body.isNotEmpty
          ? m.body
          : 'Tin và tệp đính kèm sẽ bị xoá với mọi người.',
      confirmLabel: 'Thu hồi',
      destructive: true,
    );
    if (sure) await _run(() => _thread.recall(m.id));
  }

  Future<void> _showReactors(ChatMessage m, ChatRoom? room) async {
    final names = {
      for (final mem in room?.members ?? const <ChatMember>[])
        mem.userId: mem.name,
    };
    final me = ref.read(chatMeProvider);
    await showOmniSheet<void>(
      context: context,
      builder: (_) => OmniSheetBody(
        header: const OmniSheetHeader(title: 'Cảm xúc'),
        children: [
          OmniGroupSection(
            children: [
              for (final r in m.reactions)
                for (final id in r.userIds)
                  OmniGroupRow(
                    leading: Text(r.emoji, style: OmniChatType.reaction),
                    title: id == me.id ? 'Bạn' : (names[id] ?? 'Thành viên'),
                    chevron: false,
                  ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _openInfo() async {
    _setVisible(false);
    // Thông tin trả về một tin khi người dùng chọn kết quả "Tìm tin".
    final hit = await context.pushNamed<ChatMessage>(
      ChatRoutes.info,
      pathParameters: {'id': widget.roomId},
    );
    if (!mounted) return;
    _setVisible(true);
    if (hit != null) await focusOn(hit.id, hit.seq);
  }

  /// Cuộn tới tin [id] (nạp tin cũ tới [seq] nếu chưa có) và viền một nhịp.
  @visibleForTesting
  Future<void> focusOn(String id, int? seq) async {
    if (seq != null && seq > 0) await _thread.ensureLoaded(seq);
    if (!mounted) return;
    setState(() => _highlight = id);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _keys[id]?.currentContext;
      if (ctx != null) {
        Scrollable.ensureVisible(
          ctx,
          alignment: .5,
          duration: const Duration(milliseconds: 250),
        );
      }
    });
    Timer(const Duration(seconds: 2), () {
      if (mounted && _highlight == id) setState(() => _highlight = null);
    });
  }

  void _maybeFocus(ChatThreadState state) {
    final id = widget.focusMessageId;
    if (_focused || id == null || state.loading || state.room == null) return;
    _focused = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) focusOn(id, widget.focusSeq);
    });
  }

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(chatPermsProvider);
    final state = ref.watch(chatThreadProvider(widget.roomId));
    if (!perms.canUse || state.disabled) return const ChatDisabledView();

    final room = state.room;
    final me = ref.watch(chatMeProvider);
    final drafts = ref.read(chatDraftsProvider);
    final status = ref.watch(realtimeStatusProvider).valueOrNull;
    // Chỉ khi mất hẳn kết nối; "suy giảm" là một kênh bị từ chối, không
    // phải mất mạng.
    final offline = status == RealtimeStatus.disconnected;
    _maybeFocus(state);

    final typingNames = state.typing.values
        .map(ChatFormat.shortName)
        .where((n) => n.isNotEmpty)
        .toList();
    final subtitle = typingNames.isNotEmpty
        ? '${typingNames.join(', ')} đang soạn…'
        : (room == null
              ? ''
              : ChatFormat.roomSubtitle(
                  room,
                  removed: state.removedByOther(me.id),
                ));

    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: scheme.surface,
      appBar: _RoomHeader(
        room: room,
        subtitle: subtitle,
        myId: me.id,
        onInfo: room == null ? null : _openInfo,
      ),
      body: Column(
        children: [
          if (offline)
            Container(
              key: const Key('chat-offline'),
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
              color: scheme.surfaceContainerHighest,
              child: Semantics(
                liveRegion: true,
                child: Row(
                  children: [
                    Icon(
                      LucideIcons.wifiOff,
                      size: OmniIconSize.sm,
                      color: scheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Mất mạng · tin chưa gửi được sẽ chờ bạn gửi lại',
                        style: OmniType.caption.copyWith(
                          color: scheme.onSurface,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          Expanded(child: _body(state, me.id)),
          if (room != null && room.left)
            _LeftBar(removed: state.removedByOther(me.id))
          else if (room != null)
            ChatComposer(
              key: ValueKey('composer-${widget.roomId}'),
              initialText: drafts[widget.roomId] ?? '',
              members: room.members ?? const [],
              isGroup: room.isGroup,
              myId: me.id,
              replyTo: _reply,
              editing: _editing,
              onCancelReply: () => setState(() => _reply = null),
              onCancelEdit: () => setState(() => _editing = null),
              onTyping: _thread.typed,
              onChanged: (text) {
                if (_editing != null) return;
                final map = Map.of(ref.read(chatDraftsProvider));
                if (text.trim().isEmpty) {
                  map.remove(widget.roomId);
                } else {
                  map[widget.roomId] = text;
                }
                ref.read(chatDraftsProvider.notifier).state = map;
              },
              onPickFiles: _pick,
              onSend: (c) {
                _thread.send(
                  body: c.body,
                  files: c.files,
                  replyTo: c.replyTo,
                  mentions: c.mentions,
                );
                setState(() => _reply = null);
                if (_scroll.hasClients) _scroll.jumpTo(0);
              },
              onEdit: (m, body) {
                setState(() => _editing = null);
                if (body.isNotEmpty && body != m.body) {
                  _run(() => _thread.edit(m.id, body));
                }
              },
            ),
        ],
      ),
    );
  }

  Widget _body(ChatThreadState state, String? myId) {
    if (state.loading && state.messages.isEmpty) {
      return const Center(child: CircularProgressIndicator.adaptive());
    }
    if (state.error != null && state.room == null) {
      return Center(
        child: OmniEmptyState(
          key: const Key('chat-room-error'),
          icon: LucideIcons.wifiOff,
          tone: OmniEmptyTone.neutral,
          title: 'Không tải được tin nhắn',
          message: 'Kiểm tra kết nối rồi thử lại.',
          actionLabel: 'Thử lại',
          onAction: _thread.load,
        ),
      );
    }
    final room = state.room;
    final messages = state.messages;
    if (messages.isEmpty) {
      return Center(
        child: OmniEmptyState(
          compact: true,
          icon: LucideIcons.messageCircle,
          title: room?.isGroup ?? false
              ? 'Nhóm chưa có tin'
              : 'Chưa có tin nhắn',
          message: 'Gửi lời chào đầu tiên.',
        ),
      );
    }

    // "Đã xem" dưới tin cuối của tôi: đếm thành viên khác đã đọc tới seq đó.
    final lastMine = messages.lastWhere(
      (m) => m.senderId == myId && m.seq > 0 && !m.isSystem && !m.recalled,
      orElse: () => const ChatMessage(
        id: '',
        roomId: '',
        seq: 0,
        senderId: '',
        senderName: '',
        kind: 'text',
        body: '',
      ),
    );
    String? receipt;
    if (lastMine.seq > 0 && room != null) {
      final readers = (room.members ?? const <ChatMember>[])
          .where((mem) => mem.userId != myId && mem.lastReadSeq >= lastMine.seq)
          .length;
      if (readers > 0) {
        receipt = room.isGroup ? '$readers người đã xem' : 'Đã xem';
      }
    }

    final group = room?.isGroup ?? false;
    final items = <Widget>[];
    for (var i = 0; i < messages.length; i++) {
      final m = messages[i];
      final prev = i > 0 ? messages[i - 1] : null;
      final next = i < messages.length - 1 ? messages[i + 1] : null;
      final at = m.createdAt;
      final prevAt = prev?.createdAt;
      final newDay =
          at != null &&
          (prevAt == null ||
              VnTime.day(at) != VnTime.day(prevAt) ||
              at.difference(prevAt).inMinutes > 60);
      if (newDay) items.add(ChatDayStamp(text: Formatters.threadStamp(at)));
      if (m.isSystem) {
        items.add(ChatSystemLine(text: m.body));
        continue;
      }
      bool sameCluster(ChatMessage? a, ChatMessage b) =>
          a != null &&
          !a.isSystem &&
          a.senderId == b.senderId &&
          a.createdAt != null &&
          b.createdAt != null &&
          b.createdAt!.difference(a.createdAt!).inMinutes.abs() <= 5;
      final withPrev = sameCluster(prev, m) && !newDay;
      final withNext = next != null && sameCluster(m, next);
      final outbound = m.senderId == myId;
      final key = _keys.putIfAbsent(m.key, GlobalKey.new);

      final bubble = ChatBubble(
        key: key,
        message: m,
        outbound: outbound,
        myId: myId,
        gutter: group && !outbound,
        showSender: group && !outbound && !withPrev,
        showAvatar: group && !outbound && !withNext,
        groupedWithPrevious: withPrev,
        lastInGroup: !withNext,
        highlight: _highlight != null && _highlight == m.id,
        receipt: identical(m, lastMine) ? receipt : null,
        onMenu: () => _menu(
          m,
          outbound,
          ChatBubble(message: m, outbound: outbound, myId: myId),
        ),
        onReply: () => _replyTo(m),
        onLike: () => _run(() => _thread.react(m, 'like')),
        onRetry: m.clientMessageId == null
            ? null
            : () => _thread.retry(m.clientMessageId!),
        onDiscard: m.clientMessageId == null
            ? null
            : () => _thread.discard(m.clientMessageId!),
        onReactions: () => _showReactors(m, room),
      );
      items.add(bubble);
    }

    // Dựng đủ mọi tin (không lười): cuộn tới một tin cũ (kết quả tìm,
    // chuông "nhắc bạn") cần tin đó có mặt trong cây.
    return SingleChildScrollView(
      key: const Key('chat-messages'),
      controller: _scroll,
      reverse: true,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.only(bottom: 12, top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (state.loadingOlder)
            const Padding(
              padding: EdgeInsets.all(OmniSpacing.lg),
              child: Center(child: CircularProgressIndicator.adaptive()),
            ),
          ...items,
        ],
      ),
    );
  }
}

/// Thanh báo thay ô soạn khi đã rời / bị bớt khỏi nhóm (`.cn-nosend`): khối
/// bo 32 nền xám (khác nền hội thoại cả Sáng lẫn Tối).
class _LeftBar extends StatelessWidget {
  const _LeftBar({this.removed = false});

  /// Bị người khác bớt (khác tự rời).
  final bool removed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Container(
          key: const Key('chat-left-bar'),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(32),
          ),
          child: Semantics(
            liveRegion: true,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  LucideIcons.logOut,
                  size: OmniIconSize.sm,
                  color: scheme.onSurfaceVariant,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    removed
                        ? 'Bạn đã được mời ra khỏi nhóm'
                        : 'Bạn đã rời nhóm, không gửi tin được nữa',
                    textAlign: TextAlign.center,
                    style: OmniType.caption.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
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

/// Đầu màn hội thoại (`.th-head`): ‹ · avatar 36 + tên + dòng phụ · ⓘ.
class _RoomHeader extends StatelessWidget implements PreferredSizeWidget {
  const _RoomHeader({
    required this.room,
    required this.subtitle,
    this.onInfo,
    this.myId,
  });

  final String? myId;

  final ChatRoom? room;
  final String subtitle;
  final VoidCallback? onInfo;

  static const _height = 92.0;

  @override
  Size get preferredSize => const Size.fromHeight(_height);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final r = room;
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.15,
      child: Material(
        color: scheme.surface,
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(color: scheme.outlineVariant, width: .5),
            ),
          ),
          child: SafeArea(
            bottom: false,
            child: SizedBox(
              height: _height - 8,
              child: Row(
                children: [
                  SizedBox(
                    width: 52,
                    child: OmniTopBarAction(
                      icon: isApple(context)
                          ? LucideIcons.chevronLeft
                          : LucideIcons.arrowLeft,
                      tooltip: 'Quay lại',
                      color: scheme.primary,
                      onPressed: () {
                        final nav = Navigator.of(context);
                        if (nav.canPop()) {
                          nav.maybePop();
                        } else {
                          context.goNamed(ChatRoutes.list);
                        }
                      },
                    ),
                  ),
                  Expanded(
                    child: r == null
                        ? const SizedBox.shrink()
                        : Semantics(
                            button: onInfo != null,
                            child: InkWell(
                              borderRadius: BorderRadius.circular(12),
                              onTap: onInfo,
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  ChatRoomAvatar(room: r, size: 36, myId: myId),
                                  const SizedBox(height: 2),
                                  Text(
                                    r.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: OmniType.bodySm.copyWith(
                                      fontWeight: FontWeight.w600,
                                      height: 1.2,
                                      color: scheme.onSurface,
                                    ),
                                  ),
                                  if (subtitle.isNotEmpty)
                                    Text(
                                      subtitle,
                                      key: const Key('chat-room-subtitle'),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: OmniChatType.meta.copyWith(
                                        height: 1.2,
                                        color: scheme.onSurfaceVariant,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                  ),
                  SizedBox(
                    width: 52,
                    child: onInfo == null
                        ? null
                        : OmniTopBarAction(
                            icon: LucideIcons.info,
                            tooltip: r?.isGroup ?? false
                                ? 'Thông tin nhóm'
                                : 'Thông tin',
                            color: scheme.primary,
                            onPressed: onInfo!,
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
}
