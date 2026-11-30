/// Mặt tiền công khai của module **Nhắn tin** (chat nội bộ): màn Ứng dụng vẽ
/// biểu tượng lối vào, thông báo đẩy / chuông mở cuộc trò chuyện.
library;

export 'application/chat_providers.dart'
    show
        chatPermsProvider,
        openChatRoomProvider,
        unreadChatBadgeProvider,
        unreadChatProvider;
export 'presentation/widgets/chat_entry_button.dart';
export 'routes.dart';
