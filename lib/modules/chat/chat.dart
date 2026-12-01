/// Mặt tiền công khai của module **Nhắn tin** (chat nội bộ): màn Ứng dụng vẽ
/// biểu tượng lối vào, thông báo đẩy / chuông mở cuộc trò chuyện.
library;

export 'application/chat_providers.dart'
    show
        chatPermsProvider,
        openChatRoomProvider,
        unreadChatBadgeProvider,
        unreadChatProvider;
// Cài đặt › Thông báo: công tắc "Âm thanh tin nhắn"; push tiền cảnh: danh
// sách Nhắn tin đang hiện thì không hiện banner Nhắn tin.
export 'application/chat_sounds.dart'
    show chatListVisibleProvider, chatSoundEnabledProvider;
// Cài đặt › Thông báo: công tắc "Hiện trạng thái hoạt động" (theo tài khoản).
export 'application/chat_presence.dart' show chatPresenceProvider;
export 'presentation/widgets/chat_entry_button.dart';
export 'routes.dart';
