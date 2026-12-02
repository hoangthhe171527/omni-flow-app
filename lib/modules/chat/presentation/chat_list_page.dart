import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/error/app_exception.dart';
import '../../../core/search/omni_fold.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../application/chat_presence.dart';
import '../application/chat_providers.dart';
import '../application/chat_rooms_controller.dart';
import '../application/chat_sounds.dart';
import '../domain/chat_format.dart';
import '../domain/chat_models.dart';
import '../routes.dart';
import 'chat_disabled_view.dart';
import 'chat_new_sheet.dart';
import 'widgets/chat_active_strip.dart';

/// Màn **Nhắn tin** (tab của Bàn làm việc, CN-0 đã duyệt 30/11/2026): ô tìm,
/// dải "Ai đang hoạt động" (01/12), Tất cả / Chưa đọc / Nhóm, nhóm "Đã ghim"
/// + "Gần đây", nút + mở thẳng "Nhóm mới" (nhắn riêng: chạm dải hoặc tìm).
/// Chạm dòng → đẩy cuộc trò chuyện (ẩn thanh tab).
class ChatListPage extends ConsumerStatefulWidget {
  const ChatListPage({super.key});

  @override
  ConsumerState<ChatListPage> createState() => _ChatListPageState();
}

class _ChatListPageState extends ConsumerState<ChatListPage> {
  int _segment = 0;
  final _scroll = ScrollController();
  bool? _visible;
  late final StateController<bool> _listVisible;

  /// Danh sách đang trước mắt: tab đang chọn (TickerMode bật) và không bị
  /// màn nào che (route hiện hành). Báo cho bộ âm thanh / push tiền cảnh.
  void _syncVisible(BuildContext context) {
    final visible =
        TickerMode.valuesOf(context).enabled &&
        (ModalRoute.of(context)?.isCurrent ?? true);
    if (visible == _visible) return;
    _visible = visible;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _listVisible.mounted) _listVisible.state = visible;
    });
  }

  @override
  void initState() {
    super.initState();
    _listVisible = ref.read(chatListVisibleProvider.notifier);
    _scroll.addListener(() {
      if (_scroll.position.extentAfter < 400) {
        ref.read(chatRoomsProvider.notifier).loadMore();
      }
    });
  }

  @override
  void dispose() {
    final flag = _listVisible;
    Future.microtask(() {
      if (flag.mounted) flag.state = false;
    });
    _scroll.dispose();
    super.dispose();
  }

  void _open(ChatRoom room) {
    HapticFeedback.selectionClick();
    _openId(room.id);
  }

  void _openId(String id) =>
      context.pushNamed(ChatRoutes.room, pathParameters: {'id': id});

  Future<void> _newMessage({bool group = false}) async {
    final room = await showChatNewSheet(context, group: group);
    if (room != null && mounted) _open(room);
  }

  bool _opening = false;

  /// Chạm một người (dải / ô tìm): có phòng 1-1 thì mở, chưa thì tạo
  /// (`POST /chat/rooms/direct`, idempotent) rồi mở. Không hỏi lại.
  Future<void> _openPerson(String userId, {String? roomId}) async {
    HapticFeedback.selectionClick();
    if (roomId != null) return _openId(roomId);
    if (_opening) return;
    _opening = true;
    try {
      final room = await ref.read(chatRoomActionsProvider).openDirect(userId);
      if (mounted) _openId(room.id);
    } on AppException catch (e) {
      if (mounted) showOmniToast(context, humanError(e));
    } finally {
      _opening = false;
    }
  }

  Future<void> _toggle(ChatRoom room, {bool pin = false}) async {
    final actions = ref.read(chatRoomActionsProvider);
    try {
      if (pin) {
        await actions.setPinned(room, !room.pinned);
      } else {
        await actions.setMuted(room, !room.muted);
      }
    } on AppException catch (e) {
      if (mounted) showOmniToast(context, humanError(e));
    }
  }

  Future<void> _rowMenu(ChatRoom room) async {
    final pick = await showOmniSheet<String>(
      context: context,
      builder: (sheet) => OmniSheetBody(
        header: OmniSheetHeader(title: room.title),
        children: [
          OmniGroupSection(
            children: [
              OmniGroupRow(
                icon: room.pinned ? LucideIcons.pinOff : LucideIcons.pin,
                title: room.pinned ? 'Bỏ ghim' : 'Ghim',
                onTap: () => Navigator.of(sheet).pop('pin'),
              ),
              OmniGroupRow(
                icon: room.muted ? LucideIcons.bell : LucideIcons.bellOff,
                title: room.muted ? 'Bật thông báo' : 'Tắt thông báo',
                onTap: () => Navigator.of(sheet).pop('mute'),
              ),
            ],
          ),
        ],
      ),
    );
    if (pick == null || !mounted) return;
    await _toggle(room, pin: pick == 'pin');
  }

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(chatPermsProvider);
    if (!perms.canUse) {
      return const ChatDisabledView(rootTab: true);
    }
    _syncVisible(context);
    // Bộ âm thanh sống cùng màn Nhắn tin ("ting" khi tin tới phòng khác).
    ref.watch(chatSoundsProvider);
    final state = ref.watch(chatRoomsProvider);
    final drafts = ref.watch(chatDraftsProvider);
    final myId = ref.watch(chatMeProvider).id;
    final presence = ref.watch(chatPresenceProvider);
    // Kênh chưa nối (socket tắt / rớt): ảnh chụp `online` của API là nguồn,
    // đọc lại theo nhịp 60 s của presence.
    ref.listen(chatPresenceProvider.select((s) => s.tick), (_, _) {
      if (!ref.read(chatPresenceProvider).live) {
        ref.invalidate(chatPeopleProvider(''));
      }
    });
    final peopleAsync = presence.on
        ? ref.watch(chatPeopleProvider(''))
        : const AsyncValue<List<ChatPerson>>.data([]);
    final everyone = chatPeopleWithPresence(
      people: peopleAsync.valueOrNull ?? const [],
      rooms: state.rooms,
      presence: presence,
      myId: myId,
    );
    final now = DateTime.now();
    final active = chatActiveStrip(everyone, clock: now);
    final Widget? strip = !presence.on
        ? null
        : (peopleAsync.isLoading && !peopleAsync.hasValue)
        ? const ChatActiveStripSkeleton()
        : active.isEmpty
        ? null
        : ChatActiveStrip(
            people: active,
            now: now,
            onOpen: (p) => _openPerson(p.id, roomId: p.roomId),
          );
    bool keep(ChatRoom r) {
      if (_segment == 1 && r.unread <= 0) return false;
      if (_segment == 2 && !r.isGroup) return false;
      return true;
    }

    final pinned = state.pinned.where(keep).toList();
    final recent = state.recent.where(keep).toList();
    final unreadRooms = state.rooms.where((r) => r.unread > 0).length;
    final empty = !state.loading && state.error == null && state.rooms.isEmpty;

    Widget row(ChatRoom r) => _ChatRow(
      room: r,
      myId: myId,
      draft: drafts[r.id],
      onTap: () => _open(r),
      onMenu: () => _rowMenu(r),
      onPin: () => _toggle(r, pin: true),
      onMute: () => _toggle(r),
    );

    // Thanh tìm chung (01/12/2026): lọc không dấu tại chỗ mỗi phím trên các
    // phòng đã tải, nhóm "Người" / "Nhóm"; danh sách gốc giữ nguyên chỗ cuộn.
    OmniSearchItem<ChatRoom> item(ChatRoom r) => OmniSearchItem<ChatRoom>(
      id: r.id,
      title: r.title,
      subtitle: ChatFormat.preview(r, myId),
      trailing: ChatFormat.stamp(r.lastMessageAt),
      avatarUrl: r.avatar,
      leading: ChatRoomAvatar(room: r, size: 40, myId: myId, presence: true),
      value: r,
      wordStart: true,
    );

    // Người (chưa có phòng 1-1 thì mở bằng `/rooms/direct`): id `person:…`.
    OmniSearchItem<ChatRoom> person(ChatActivePerson p) {
      final away = p.awayMinutes(now);
      return OmniSearchItem<ChatRoom>(
        id: p.roomId ?? '$_personPrefix${p.id}',
        title: p.name,
        trailing: p.mark.online || away != null
            ? null
            : ChatFormat.lastSeen(p.mark.lastSeenAt, clock: now),
        avatarUrl: p.avatar,
        leading: OmniAvatar(
          name: p.name,
          imageUrl: p.avatar,
          size: 40,
          online: p.mark.online,
          awayMinutes: away,
        ),
        wordStart: true,
      );
    }

    return OmniSearchScreen<ChatRoom>(
      id: 'chat',
      onOpen: (it) => it.id.startsWith(_personPrefix)
          ? _openPerson(it.id.substring(_personPrefix.length))
          : _openId(it.id),
      suggestions: () => [for (final r in state.rooms.take(5)) item(r)],
      // Chạm ô tìm = danh bạ kiểu Messenger, thay màn "Mọi người" riêng
      // (quyết định 01/12): ai đang hoạt động, rồi những người còn lại.
      browse: () {
        if (!presence.on) return const [];
        final on = [
          for (final p in everyone)
            if (p.mark.online) person(p),
        ];
        return [
          OmniSearchGroup(
            on.isEmpty ? 'Đang hoạt động' : 'Đang hoạt động · ${on.length}',
            on,
          ),
          OmniSearchGroup('Không hoạt động', [
            for (final p in everyone)
              if (!p.mark.online) person(p),
          ]),
        ];
      },
      local: (query) {
        final hits = state.rooms
            .where((r) => omniMatches(r.title, query, wordStart: true))
            .toList();
        final roomPeers = {
          for (final r in hits)
            if (!r.isGroup && r.peer != null) r.peer!.id,
        };
        return [
          OmniSearchGroup('Người', [
            for (final r in hits)
              if (!r.isGroup) item(r),
            // Người chưa từng nhắn: tìm ra là nhắn được, khỏi qua nút +.
            for (final p in everyone)
              if (p.roomId == null &&
                  !roomPeers.contains(p.id) &&
                  omniMatches(p.name, query, wordStart: true))
                person(p),
          ]),
          OmniSearchGroup('Nhóm', [
            for (final r in hits)
              if (r.isGroup) item(r),
          ]),
        ];
      },
      child: _scaffold(
        context,
        state,
        strip,
        empty,
        pinned,
        recent,
        unreadRooms,
        row,
      ),
    );
  }

  Widget _scaffold(
    BuildContext context,
    ChatRoomsState state,
    Widget? strip,
    bool empty,
    List<ChatRoom> pinned,
    List<ChatRoom> recent,
    int unreadRooms,
    Widget Function(ChatRoom) row,
  ) {
    return Scaffold(
      extendBodyBehindAppBar: true,
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: OmniTopBar(
        semanticsTitle: 'Nhắn tin',
        bottom: _SearchRow(enabled: !empty),
      ),
      body: OmniFabLayer(
        // Trống thì ẩn nút +: màn trống đã có nút "Nhắn tin mới".
        fab: empty
            ? null
            : OmniLiquidFab(
                key: const Key('chat-new'),
                tooltip: 'Nhóm mới',
                onPressed: (_) => _newMessage(group: true),
              ),
        body: OmniTopBarOverlap.wrap(
          child: Builder(
            builder: (context) {
              final top = OmniTopBarOverlap.of(context);
              return RefreshIndicator.adaptive(
                edgeOffset: top,
                onRefresh: () {
                  ref.invalidate(chatPeopleProvider(''));
                  return ref.read(chatRoomsProvider.notifier).refresh();
                },
                child: ListView(
                  key: const Key('chat-list'),
                  controller: _scroll,
                  physics: const AlwaysScrollableScrollPhysics(),
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: EdgeInsets.only(
                    top: top + 4,
                    bottom: OmniFabLayer.listBottom(context, hasFab: !empty),
                  ),
                  children: [
                    // Dải "Ai đang hoạt động" chỉ ở "Tất cả"; lọc thì hàng
                    // viên lên sát ô tìm. Viên cuộn cùng nội dung như dải
                    // (duyệt 02/12/2026: ô tìm → dải → viên → danh sách).
                    if (_segment == 0) ?strip,
                    if (!empty)
                      OmniPillFilter(
                        key: const Key('chat-list-filter'),
                        items: [
                          const OmniPillFilterItem(
                            'Tất cả',
                            key: Key('chat-filter-all'),
                          ),
                          OmniPillFilterItem(
                            'Chưa đọc',
                            count: unreadRooms,
                            key: const Key('chat-filter-unread'),
                          ),
                          const OmniPillFilterItem(
                            'Nhóm',
                            key: Key('chat-filter-groups'),
                          ),
                        ],
                        index: _segment,
                        onChanged: (i) => setState(() => _segment = i),
                      ),
                    if (state.loading && state.rooms.isEmpty)
                      const _ListSkeleton()
                    else if (state.error != null && state.rooms.isEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 120),
                        child: OmniEmptyState(
                          key: const Key('chat-list-error'),
                          icon: LucideIcons.wifiOff,
                          title: 'Không tải được tin nhắn',
                          message: 'Kiểm tra kết nối rồi thử lại.',
                          actionLabel: 'Thử lại',
                          tone: OmniEmptyTone.neutral,
                          onAction: () =>
                              ref.read(chatRoomsProvider.notifier).load(),
                        ),
                      )
                    else if (empty)
                      Padding(
                        padding: const EdgeInsets.only(top: 140),
                        child: OmniEmptyState(
                          key: const Key('chat-list-empty'),
                          icon: LucideIcons.messagesSquare,
                          title: 'Chưa có cuộc trò chuyện',
                          actionLabel: 'Nhắn tin mới',
                          onAction: _newMessage,
                        ),
                      )
                    else if (pinned.isEmpty && recent.isEmpty)
                      _segment == 0
                          ? const Padding(
                              padding: EdgeInsets.only(top: 80),
                              child: OmniEmptyState(
                                compact: true,
                                icon: LucideIcons.searchX,
                                title: 'Không có cuộc trò chuyện khớp',
                              ),
                            )
                          : OmniPillFilterEmpty(
                              key: const Key('chat-filter-empty'),
                              icon: _segment == 1
                                  ? LucideIcons.checkCheck
                                  : LucideIcons.users,
                              title: _segment == 1
                                  ? 'Không có tin chưa đọc'
                                  : 'Chưa có nhóm nào',
                              onShowAll: () => setState(() => _segment = 0),
                            )
                    else ...[
                      if (pinned.isNotEmpty) ...[
                        const _Header('Đã ghim'),
                        _Group(rows: [for (final r in pinned) row(r)]),
                        const SizedBox(height: 8),
                      ],
                      if (recent.isNotEmpty) ...[
                        const _Header('Gần đây'),
                        _Group(rows: [for (final r in recent) row(r)]),
                      ],
                      if (state.loadingMore)
                        const Padding(
                          padding: EdgeInsets.all(OmniSpacing.lg),
                          child: Center(
                            child: SizedBox.square(
                              dimension: 20,
                              child: CircularProgressIndicator.adaptive(
                                strokeWidth: 2,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

const _personPrefix = 'person:';

class _SearchRow extends StatelessWidget implements PreferredSizeWidget {
  const _SearchRow({required this.enabled});

  final bool enabled;

  @override
  Size get preferredSize => const Size.fromHeight(44);

  @override
  Widget build(BuildContext context) {
    // Kết quả do lớp tìm của [OmniSearchScreen] dựng (theo chữ trong ô).
    return OmniSearchField(
      key: const Key('chat-search'),
      hint: 'Tìm người, nhóm',
      debounce: Duration.zero,
      onChanged: (_) {},
    );
  }
}

/// Đầu nhóm chữ HOA (như `InboxPinnedSection`); trình đọc màn hình đọc chữ gốc.
class _Header extends StatelessWidget {
  const _Header(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      header: true,
      label: title,
      excludeSemantics: true,
      child: Container(
        constraints: const BoxConstraints(minHeight: 36),
        alignment: Alignment.bottomLeft,
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 6),
        child: Text(
          title.toUpperCase(),
          style: OmniType.overline.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            letterSpacing: 0.4,
          ),
        ),
      ),
    );
  }
}

/// Nhóm lồng: các dòng là MỘT thẻ bo 16 cách mép 16, kẻ mảnh thụt qua avatar.
class _Group extends StatelessWidget {
  const _Group({required this.rows});

  final List<Widget> rows;

  @override
  Widget build(BuildContext context) {
    final divider = Divider(
      height: 1,
      thickness: 1,
      // Lề 20 + avatar 56 + khe 12.
      indent: 88,
      color: OmniColors.byBrightness(
        context,
        OmniColors.divider,
        OmniColors.darkBorder,
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Material(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < rows.length; i++) ...[
              if (i > 0) divider,
              rows[i],
            ],
          ],
        ),
      ),
    );
  }
}

class _ChatRow extends StatelessWidget {
  const _ChatRow({
    required this.room,
    required this.myId,
    required this.draft,
    required this.onTap,
    required this.onMenu,
    required this.onPin,
    required this.onMute,
  });

  final ChatRoom room;
  final String? myId;
  final String? draft;
  final VoidCallback onTap;
  final VoidCallback onMenu;
  final VoidCallback onPin;
  final VoidCallback onMute;

  @override
  Widget build(BuildContext context) {
    final hasDraft = (draft ?? '').trim().isNotEmpty;
    final pinLabel = room.pinned ? 'Bỏ ghim' : 'Ghim';
    final muteLabel = room.muted ? 'Bật TB' : 'Tắt TB';
    final row = OmniConversationRow(
      key: ValueKey('chat-row-${room.id}'),
      title: room.title,
      preview: hasDraft ? draft!.trim() : ChatFormat.preview(room, myId),
      draft: hasDraft,
      stamp: ChatFormat.stamp(room.lastMessageAt),
      leading: ChatRoomAvatar(room: room, size: 56, myId: myId, presence: true),
      onTap: onTap,
      onPeek: onMenu,
      unread: room.unread > 0,
      muted: room.muted,
      pinned: room.pinned,
      semanticActions: {
        CustomSemanticsAction(label: pinLabel): onPin,
        CustomSemanticsAction(
          label: room.muted ? 'Bật thông báo' : 'Tắt thông báo',
        ): onMute,
      },
    );
    return OmniSwipeActions(
      actions: [
        OmniSwipeAction(
          label: pinLabel,
          icon: room.pinned ? LucideIcons.pinOff : LucideIcons.pin,
          color: OmniColors.primaryFillOf(context),
          onTap: onPin,
        ),
        OmniSwipeAction(
          label: muteLabel,
          icon: room.muted ? LucideIcons.bell : LucideIcons.bellOff,
          color: OmniColors.byBrightness(
            context,
            OmniColors.secondaryForeground,
            OmniColors.darkBorder,
          ),
          onTap: onMute,
        ),
      ],
      child: row,
    );
  }
}

/// Avatar của phòng: nhóm = hai vòng chữ cái chồng nhau (chữ ≥ 11 từ cỡ
/// 36 — ghi chú chấm điểm CN-0); 1-1 = avatar người kia, kèm dấu hoạt động
/// (chấm xanh / viên "N phút") khi [presence]. Nhóm không có dấu.
class ChatRoomAvatar extends ConsumerWidget {
  const ChatRoomAvatar({
    super.key,
    required this.room,
    this.size = 42,
    this.myId,
    this.presence = false,
    this.awayPill = true,
  });

  final ChatRoom room;
  final double size;
  final String? myId;
  final bool presence;

  /// Viên "N phút" khi vừa rời. Đầu phòng tắt (avatar 36 nhỏ, dòng chữ dưới
  /// tên đã nói "Hoạt động N phút trước").
  final bool awayPill;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final photo = room.avatar;
    if (room.isGroup && photo != null && photo.isNotEmpty) {
      return OmniAvatar(
        name: room.title,
        imageUrl: photo,
        size: size,
        borderRadius: 999,
      );
    }
    if (room.isGroup) {
      final names = <String>[
        for (final m in room.members ?? const <ChatMember>[])
          if (m.userId != myId) m.name,
      ];
      final last = room.lastMessage;
      if (names.isEmpty && last != null && last.senderId != myId) {
        names.add(last.senderName);
      }
      // Người: chữ đầu tên gọi ("Phạm Văn Hùng" → H); thiếu người thì chữ
      // đầu tên nhóm ("Giao hàng quận 7" → G).
      String letter(String n) {
        final s = ChatFormat.shortName(n).trim();
        return s.isEmpty ? '?' : s.characters.first.toUpperCase();
      }

      final title = room.title.trim();
      final groupLetter = title.isEmpty
          ? '?'
          : title.characters.first.toUpperCase();
      final letters = [for (final n in names.take(2)) letter(n)];
      while (letters.length < 2) {
        letters.insert(0, groupLetter);
      }

      return OmniLetterPairAvatar(
        letters: letters,
        size: size,
        label: room.title,
      );
    }
    final peer = room.peer;
    var mark = ChatPresenceMark.none;
    if (presence && peer != null) {
      mark = ref
          .watch(chatPresenceProvider)
          .mark(
            peer.id,
            snapshotOnline: peer.online,
            snapshotSeen: peer.lastSeenAt,
          );
    }
    return OmniAvatar(
      name: room.title,
      imageUrl: peer?.avatar ?? room.avatar,
      size: size,
      borderRadius: 999,
      online: mark.online,
      awayMinutes: awayPill
          ? ChatFormat.awayMinutes(
              online: mark.online,
              lastSeenAt: mark.lastSeenAt,
            )
          : null,
    );
  }
}

/// Khung xương 6 dòng (tròn 56 + 2 vạch) khi tải lần đầu.
class _ListSkeleton extends StatelessWidget {
  const _ListSkeleton();

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Đang tải',
      child: Padding(
        padding: const EdgeInsets.only(top: 36),
        child: _Group(
          rows: [
            for (final w in const [.46, .38, .52, .34, .44, .40])
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 16, 14),
                child: Row(
                  children: [
                    const OmniSkeletonBox(width: 56, height: 56, radius: 28),
                    const SizedBox(width: 12),
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, c) => Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            OmniSkeletonBox(width: c.maxWidth * w, height: 14),
                            const SizedBox(height: 8),
                            OmniSkeletonBox(
                              width: c.maxWidth * (w + .3).clamp(0, 1),
                              height: 12,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
