import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/module/module_route.dart';
import '../../core/module/nav_destination.dart';
import '../../core/module/omni_module.dart';
import '../../security/guard/access_requirement.dart';
import 'application/chat_providers.dart';
import 'domain/chat_media.dart';
import 'domain/chat_models.dart';
import 'presentation/chat_info_page.dart';
import 'presentation/chat_list_page.dart';
import 'presentation/chat_media_page.dart';
import 'presentation/chat_room_page.dart';
import 'routes.dart';

/// **Nhắn tin** — chat nội bộ 1-1 và nhóm (omni-flow-docs/api/chat-noi-bo CN-3). Tab của
/// Bàn làm việc (`appItemSpecs['chat']`); cuộc trò chuyện đẩy lên navigator
/// gốc (che thanh tab, như Hộp thư).
///
/// Route không gác quyền ở router: liên kết / thông báo cũ mở khi cờ `chat`
/// đã tắt thì màn tự báo "Nhắn tin chưa bật" (không màn trắng). Lối vào (tab,
/// biểu tượng) thì gác đủ cờ + quyền + khả năng API.
class ChatModule extends OmniModule {
  const ChatModule();

  static const moduleId = 'chat';

  @override
  String get id => moduleId;

  @override
  String get title => 'Nhắn tin';

  @override
  List<String> get permissions => ChatPermissions.all;

  @override
  List<ModuleRoute> routes() => [
    ModuleRoute(
      path: ChatRoutes.listPath,
      name: ChatRoutes.list,
      builder: (_, _) => const ChatListPage(),
    ),
    ModuleRoute(
      path: ChatRoutes.roomPath,
      name: ChatRoutes.room,
      rootNavigator: true,
      builder: (_, state) => ChatRoomPage(
        roomId: state.pathParameters['id']!,
        focusMessageId: state.uri.queryParameters['m'],
        focusSeq: int.tryParse(state.uri.queryParameters['s'] ?? ''),
        startSearch: state.uri.queryParameters['find'] == '1',
      ),
    ),
    ModuleRoute(
      path: ChatRoutes.infoPath,
      name: ChatRoutes.info,
      rootNavigator: true,
      builder: (_, state) => ChatInfoPage(roomId: state.pathParameters['id']!),
    ),
    ModuleRoute(
      path: ChatRoutes.mediaPath,
      name: ChatRoutes.media,
      rootNavigator: true,
      builder: (_, state) => ChatMediaPage(
        roomId: state.pathParameters['id']!,
        initialKind: ChatMediaKind.of(state.uri.queryParameters['k']),
      ),
    ),
  ];

  @override
  List<ModuleNavEntry> navEntries() => [
    ModuleNavEntry(
      moduleId: moduleId,
      label: 'Nhắn tin',
      subtitle: 'Nhắn với đồng nghiệp',
      icon: LucideIcons.messagesSquare,
      selectedIcon: LucideIcons.messagesSquare,
      routeName: ChatRoutes.list,
      area: NavArea.communication,
      order: 20,
      access: const AccessRequirement.all([ChatPermissions.use]),
      feature: ChatPermissions.feature,
      capabilities: const [ChatPermissions.capability],
      badge: unreadChatBadgeProvider,
      badgeDisplay: NavBadgeDisplay.dot,
    ),
  ];
}
