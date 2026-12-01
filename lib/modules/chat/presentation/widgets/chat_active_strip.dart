import 'package:flutter/material.dart';

import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../application/chat_presence.dart';
import '../../domain/chat_format.dart';

/// Dải "Ai đang hoạt động" đầu danh sách Nhắn tin (artifact đã duyệt
/// 01/12/2026, theo Messenger): avatar 60 + tên gọi, chấm xanh = đang hoạt
/// động, viên "N phút" = vừa rời. Không tiêu đề, cuộn ngang. Chạm → phòng 1-1.
class ChatActiveStrip extends StatelessWidget {
  const ChatActiveStrip({
    super.key,
    required this.people,
    required this.onOpen,
    this.now,
  });

  final List<ChatActivePerson> people;
  final ValueChanged<ChatActivePerson> onOpen;
  final DateTime? now;

  static const _avatar = 60.0;
  static const _item = 74.0;
  static const _height = 104.0;

  @override
  Widget build(BuildContext context) {
    final ring = Theme.of(context).scaffoldBackgroundColor;
    final at = now ?? DateTime.now();
    return SizedBox(
      key: const Key('chat-active-strip'),
      height: _height,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(10, 10, 10, 6),
        itemCount: people.length,
        separatorBuilder: (_, _) => const SizedBox(width: 2),
        itemBuilder: (context, i) {
          final p = people[i];
          final away = p.awayMinutes(at);
          final state = p.mark.online
              ? 'đang hoạt động'
              : (away == null ? '' : 'hoạt động $away phút trước');
          return Semantics(
            button: true,
            label: 'Nhắn ${p.name}${state.isEmpty ? '' : ', $state'}',
            excludeSemantics: true,
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                key: ValueKey('chat-active-${p.id}'),
                borderRadius: BorderRadius.circular(14),
                onTap: () => onOpen(p),
                child: SizedBox(
                  width: _item,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      OmniAvatar(
                        name: p.name,
                        imageUrl: p.avatar,
                        size: _avatar,
                        online: p.mark.online,
                        awayMinutes: away,
                        ringColor: ring,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        ChatFormat.shortName(p.name),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textScaler: MediaQuery.textScalerOf(
                          context,
                        ).clamp(maxScaleFactor: 1.2),
                        style: OmniType.micro.copyWith(
                          fontWeight: FontWeight.w500,
                          color: Theme.of(context).colorScheme.onSurface,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Khung xương 6 ô khi danh sách người đang tải lần đầu.
class ChatActiveStripSkeleton extends StatelessWidget {
  const ChatActiveStripSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Đang tải',
      child: SizedBox(
        key: const Key('chat-active-skeleton'),
        height: ChatActiveStrip._height,
        child: ListView(
          scrollDirection: Axis.horizontal,
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(10, 10, 10, 6),
          children: [
            for (var i = 0; i < 6; i++)
              const SizedBox(
                width: ChatActiveStrip._item + 2,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    OmniSkeletonBox(width: 60, height: 60, radius: 30),
                    SizedBox(height: 9),
                    OmniSkeletonBox(width: 38, height: 10),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
