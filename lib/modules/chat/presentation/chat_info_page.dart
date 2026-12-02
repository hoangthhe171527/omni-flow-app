import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/error/app_exception.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../application/chat_providers.dart';
import '../application/chat_rooms_controller.dart';
import '../application/chat_thread_controller.dart';
import '../domain/chat_backgrounds.dart';
import '../domain/chat_format.dart';
import '../domain/chat_media.dart';
import '../domain/chat_models.dart';
import '../routes.dart';
import 'chat_background_page.dart';
import 'chat_list_page.dart' show ChatRoomAvatar;
import 'chat_media_page.dart';
import 'chat_new_sheet.dart';

/// Thông tin nhóm / người (màn đẩy từ ⓘ): avatar 72 + tên + "Nhóm · 6
/// người", hàng thao tác nhanh (Thêm người, Đổi tên — chỉ quản trị; Tắt TB;
/// Ghim), danh sách thành viên (chạm → nhắn riêng), "Rời nhóm" đỏ cuối trang.
class ChatInfoPage extends ConsumerWidget {
  const ChatInfoPage({super.key, required this.roomId});

  final String roomId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(chatThreadProvider(roomId));
    final room = state.room;
    final me = ref.watch(chatMeProvider);
    final scheme = Theme.of(context).colorScheme;

    Future<void> run(Future<void> Function() action) async {
      try {
        await action();
      } on AppException catch (e) {
        if (context.mounted) showOmniToast(context, humanError(e));
      }
    }

    final actions = ref.read(chatRoomActionsProvider);
    final thread = ref.read(chatThreadProvider(roomId).notifier);

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: OmniAppBar(
        title: room?.isGroup ?? true ? 'Thông tin nhóm' : 'Thông tin',
        showAccount: false,
        // Mở thẳng (liên kết): ‹ về cuộc trò chuyện.
        fallbackBack: () =>
            context.goNamed(ChatRoutes.room, pathParameters: {'id': roomId}),
      ),
      body: room == null
          ? const Center(child: CircularProgressIndicator.adaptive())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
              children: [
                Center(
                  child: room.isGroup && room.isOwner && !room.left
                      ? _PhotoButton(
                          onTap: () => _groupPhotoMenu(context, ref, room, run),
                          child: ChatRoomAvatar(
                            room: room,
                            size: 72,
                            myId: me.id,
                          ),
                        )
                      : ChatRoomAvatar(room: room, size: 72, myId: me.id),
                ),
                const SizedBox(height: 8),
                Text(
                  room.title,
                  textAlign: TextAlign.center,
                  maxLines: 3,
                  style: OmniType.title.copyWith(color: scheme.onSurface),
                ),
                if (room.isGroup)
                  Text(
                    room.left
                        ? (room.removedBy != null
                              ? 'Bạn đã được mời ra khỏi nhóm'
                              : 'Bạn đã rời nhóm')
                        : 'Nhóm · ${ChatFormat.roomSubtitle(room)}',
                    textAlign: TextAlign.center,
                    style: OmniType.micro.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                const SizedBox(height: 12),
                if (!room.left)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (room.isGroup && room.isOwner) ...[
                        _QuickAction(
                          key: const Key('chat-info-add'),
                          icon: LucideIcons.userPlus,
                          label: 'Thêm người',
                          onTap: () async {
                            final ids = await showChatAddMembersSheet(
                              context,
                              exclude: {
                                for (final m
                                    in room.members ?? const <ChatMember>[])
                                  m.userId,
                              },
                            );
                            if (ids == null || ids.isEmpty) return;
                            await run(() async {
                              await actions.addMembers(roomId, ids);
                              await thread.load();
                            });
                          },
                        ),
                        _QuickAction(
                          key: const Key('chat-info-rename'),
                          icon: LucideIcons.pencil,
                          label: 'Đổi tên',
                          onTap: () async {
                            final name = await showOmniPrompt(
                              context: context,
                              title: 'Đổi tên nhóm',
                              confirmLabel: 'Lưu',
                              initialValue: room.title,
                              maxLength: 80,
                            );
                            if (name == null || name.trim().isEmpty) return;
                            await run(() async {
                              await actions.rename(roomId, name.trim());
                              await thread.load();
                            });
                          },
                        ),
                      ],
                      _QuickAction(
                        key: const Key('chat-info-mute'),
                        icon: room.muted
                            ? LucideIcons.bell
                            : LucideIcons.bellOff,
                        label: room.muted ? 'Bật TB' : 'Tắt TB',
                        onTap: () => run(() async {
                          await actions.setMuted(room, !room.muted);
                          await thread.load();
                        }),
                      ),
                      // Quản trị đã đủ 4 ô; Ghim còn ở vuốt / nhấn giữ dòng.
                      if (!(room.isGroup && room.isOwner))
                        _QuickAction(
                          key: const Key('chat-info-pin'),
                          icon: room.pinned
                              ? LucideIcons.pinOff
                              : LucideIcons.pin,
                          label: room.pinned ? 'Bỏ ghim' : 'Ghim',
                          onTap: () => run(() async {
                            await actions.setPinned(room, !room.pinned);
                            await thread.load();
                          }),
                        ),
                      _QuickAction(
                        key: const Key('chat-info-search'),
                        icon: LucideIcons.search,
                        label: 'Tìm tin',
                        // Về cuộc trò chuyện ở chế độ tìm (ô tìm + lọc,
                        // nhảy giữa kết quả ngay trong luồng).
                        onTap: () {
                          if (Navigator.of(context).canPop()) {
                            Navigator.of(context).pop(ChatRoutes.searchResult);
                          } else {
                            context.goNamed(
                              ChatRoutes.room,
                              pathParameters: {'id': roomId},
                              queryParameters: {'find': '1'},
                            );
                          }
                        },
                      ),
                    ],
                  ),
                // Ảnh và video / Tệp / Liên kết gần nhất (nhóm rỗng ẩn).
                ChatInfoMedia(
                  roomId: roomId,
                  onOpenAll: (kind) => _openMedia(context, roomId, kind),
                  onGoTo: (i) => chatBackToRoom(
                    context,
                    roomId,
                    ChatJumpTo(i.messageId, i.seq),
                  ),
                ),
                if (!room.left) ...[
                  const SizedBox(height: 20),
                  OmniGroupSection(
                    children: [
                      OmniGroupRow(
                        key: const Key('chat-info-background'),
                        icon: LucideIcons.palette,
                        title: 'Nền chat',
                        semanticsLabel:
                            'Nền chat, đang dùng '
                            '${ChatBackgrounds.of(room.myBackground).name}',
                        trailing: ChatBackgroundValue(code: room.myBackground),
                        chevron: true,
                        onTap: () async {
                          final code = await ChatBackgroundPage.open(
                            context,
                            roomId,
                          );
                          if (code == null) return;
                          // Lưu lạc quan: luồng đổi ngay, lỗi thì về nền
                          // cũ + báo.
                          await run(() => thread.setBackground(code));
                        },
                      ),
                    ],
                  ),
                ],
                if (room.isGroup && (room.members ?? const []).isNotEmpty) ...[
                  const SizedBox(height: OmniGroupSection.gap),
                  OmniGroupSection(
                    title: 'Thành viên · ${room.members!.length}',
                    dividerIndent: 60,
                    children: [
                      for (final m in room.members!)
                        OmniGroupRow(
                          key: ValueKey('chat-member-${m.userId}'),
                          leading: OmniAvatar(
                            name: m.name,
                            imageUrl: m.avatar,
                            size: 36,
                            borderRadius: 999,
                          ),
                          title: m.userId == me.id ? '${m.name} (Bạn)' : m.name,
                          trailing: m.isOwner
                              ? Text(
                                  'Quản trị',
                                  style: OmniType.caption.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                )
                              : null,
                          chevron: false,
                          onTap: m.userId == me.id
                              ? null
                              : () => _memberMenu(context, ref, room, m, run),
                        ),
                    ],
                  ),
                ],
                if (room.isGroup && !room.left && me.id != null) ...[
                  const SizedBox(height: 24),
                  OmniGroupSection(
                    children: [
                      OmniGroupRow(
                        key: const Key('chat-info-leave'),
                        title: 'Rời nhóm',
                        destructive: true,
                        chevron: false,
                        onTap: () async {
                          final sure = await showOmniConfirm(
                            context: context,
                            title: 'Rời nhóm ${room.title}?',
                            message: room.isOwner
                                ? 'Quyền quản trị chuyển cho người vào nhóm sớm nhất.'
                                : 'Bạn sẽ không nhận tin của nhóm nữa.',
                            confirmLabel: 'Rời nhóm',
                            destructive: true,
                          );
                          if (!sure) return;
                          await run(() async {
                            await actions.leave(roomId, me.id!);
                            if (context.mounted) {
                              context.goNamed(ChatRoutes.list);
                            }
                          });
                        },
                      ),
                    ],
                  ),
                ],
              ],
            ),
    );
  }
}

/// "Xem tất cả" → màn Ảnh, tệp, liên kết ở mục [kind]; kết quả (đi tới tin,
/// gửi ảnh / tệp, về luồng) chuyển tiếp về cuộc trò chuyện.
Future<void> _openMedia(
  BuildContext context,
  String roomId,
  ChatMediaKind kind,
) async {
  final result = await context.pushNamed<Object>(
    ChatRoutes.media,
    pathParameters: {'id': roomId},
    queryParameters: {'k': kind.key},
  );
  if (result == null || !context.mounted) return;
  chatBackToRoom(context, roomId, result);
}

/// Ảnh nhóm (quản trị): chạm avatar → Đổi ảnh nhóm · Xoá ảnh (đỏ, hỏi lại).
/// Ảnh nén ở client (≤ 1024, 85%) trước khi tải; API từ chối (422: sai loại,
/// quá 5 MB) → toast câu của API.
Future<void> _groupPhotoMenu(
  BuildContext context,
  WidgetRef ref,
  ChatRoom room,
  Future<void> Function(Future<void> Function()) run,
) async {
  final hasPhoto = (room.avatar ?? '').isNotEmpty;
  final pick = await showOmniSheet<String>(
    context: context,
    builder: (sheet) => OmniSheetBody(
      header: const OmniSheetHeader(title: 'Ảnh nhóm'),
      children: [
        OmniGroupSection(
          children: [
            OmniGroupRow(
              key: const Key('chat-photo-change'),
              icon: LucideIcons.image,
              title: hasPhoto ? 'Đổi ảnh nhóm' : 'Chọn ảnh nhóm',
              onTap: () => Navigator.of(sheet).pop('change'),
            ),
          ],
        ),
        if (hasPhoto)
          OmniGroupSection(
            children: [
              OmniGroupRow(
                key: const Key('chat-photo-remove'),
                title: 'Xoá ảnh',
                destructive: true,
                chevron: false,
                onTap: () => Navigator.of(sheet).pop('remove'),
              ),
            ],
          ),
      ],
    ),
  );
  if (pick == null || !context.mounted) return;
  final actions = ref.read(chatRoomActionsProvider);
  final thread = ref.read(chatThreadProvider(room.id).notifier);
  if (pick == 'change') {
    final String? path;
    try {
      path = await ref.read(chatPickGroupPhotoProvider)();
    } on Object {
      if (context.mounted) {
        showOmniToast(context, 'Không mở được thư viện ảnh. Vui lòng thử lại.');
      }
      return;
    }
    if (path == null) return;
    await run(() async {
      await actions.setAvatar(room.id, path!);
      await thread.load();
    });
    return;
  }
  final sure = await showOmniConfirm(
    context: context,
    title: 'Xoá ảnh nhóm ${room.title}?',
    message: 'Nhóm sẽ hiện chữ cái đầu thay cho ảnh.',
    confirmLabel: 'Xoá ảnh',
    destructive: true,
  );
  if (!sure) return;
  await run(() async {
    await actions.removeAvatar(room.id);
    await thread.load();
  });
}

/// Avatar chạm được (quản trị) + huy hiệu máy ảnh nhỏ ở góc.
class _PhotoButton extends StatelessWidget {
  const _PhotoButton({required this.child, required this.onTap});

  final Widget child;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: 'Ảnh nhóm, chạm để đổi',
      excludeSemantics: true,
      child: InkWell(
        key: const Key('chat-photo'),
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            child,
            Positioned(
              right: -2,
              bottom: -2,
              child: Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  color: scheme.surface,
                  shape: BoxShape.circle,
                  border: Border.all(color: scheme.outlineVariant),
                ),
                child: Icon(
                  LucideIcons.camera,
                  size: OmniIconSize.sm,
                  color: scheme.primary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Chạm một thành viên: Nhắn riêng; quản trị thêm Chuyển quyền quản trị và
/// Bớt khỏi nhóm (đỏ, cuối) — cả hai hỏi lại bằng `showOmniConfirm`.
Future<void> _memberMenu(
  BuildContext context,
  WidgetRef ref,
  ChatRoom room,
  ChatMember m,
  Future<void> Function(Future<void> Function()) run,
) async {
  final admin = room.isGroup && room.isOwner && !room.left;
  final pick = await showOmniSheet<String>(
    context: context,
    builder: (sheet) => OmniSheetBody(
      header: OmniSheetHeader(title: m.name),
      children: [
        OmniGroupSection(
          children: [
            OmniGroupRow(
              key: const Key('chat-member-direct'),
              icon: LucideIcons.messageCircle,
              title: 'Nhắn riêng',
              onTap: () => Navigator.of(sheet).pop('direct'),
            ),
            if (admin)
              OmniGroupRow(
                key: const Key('chat-member-owner'),
                icon: LucideIcons.crown,
                title: 'Chuyển quyền quản trị',
                onTap: () => Navigator.of(sheet).pop('owner'),
              ),
          ],
        ),
        if (admin)
          OmniGroupSection(
            children: [
              OmniGroupRow(
                key: const Key('chat-member-remove'),
                title: 'Bớt khỏi nhóm',
                destructive: true,
                chevron: false,
                onTap: () => Navigator.of(sheet).pop('remove'),
              ),
            ],
          ),
      ],
    ),
  );
  if (pick == null || !context.mounted) return;
  final actions = ref.read(chatRoomActionsProvider);
  final thread = ref.read(chatThreadProvider(room.id).notifier);
  switch (pick) {
    case 'direct':
      await run(() async {
        final direct = await actions.openDirect(m.userId);
        if (context.mounted) {
          context.pushReplacementNamed(
            ChatRoutes.room,
            pathParameters: {'id': direct.id},
          );
        }
      });
    case 'owner':
      final sure = await showOmniConfirm(
        context: context,
        title: 'Chuyển quyền quản trị cho ${m.name}?',
        message: 'Bạn sẽ không đổi tên, thêm hay bớt người được nữa.',
        confirmLabel: 'Chuyển quyền',
      );
      if (sure) {
        await run(() async {
          await actions.transferOwner(room.id, m.userId);
          await thread.load();
        });
      }
    case 'remove':
      final sure = await showOmniConfirm(
        context: context,
        title: 'Bớt ${m.name} khỏi ${room.title}?',
        message: '${m.name} không nhận tin của nhóm nữa.',
        confirmLabel: 'Bớt khỏi nhóm',
        destructive: true,
      );
      if (sure) {
        await run(() async {
          await actions.removeMember(room.id, m.userId);
          await thread.load();
        });
      }
  }
}

/// Nút thao tác nhanh 72 rộng: ô icon tròn + nhãn 12/600 (`.cn-qa`).
class _QuickAction extends StatelessWidget {
  const _QuickAction({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: 76,
      child: Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: scheme.surface,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(icon, size: 20, color: scheme.primary),
                ),
                const SizedBox(height: 5),
                Text(
                  label,
                  textAlign: TextAlign.center,
                  style: OmniType.micro.copyWith(
                    color: scheme.onSurface,
                    fontWeight: FontWeight.w600,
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
