/// Mặt tiền công khai của module **Nhắn tin** (chat nội bộ): màn Ứng dụng vẽ
/// biểu tượng lối vào, thông báo đẩy / chuông mở cuộc trò chuyện.
library;

export 'application/chat_providers.dart'
    show
        chatPermsProvider,
        openChatRoomProvider,
        unreadChatBadgeProvider,
        unreadChatProvider,
        // Hộp thư: nháp theo hội thoại dùng chung kho nháp (khoá `inbox:<id>`).
        chatDraftsProvider;
// Cài đặt › Thông báo: công tắc "Âm thanh tin nhắn"; push tiền cảnh: danh
// sách Nhắn tin đang hiện thì không hiện banner Nhắn tin.
// Hộp thư: cùng tiếng "ting", cùng công tắc, cùng máy phát.
export 'application/chat_sounds.dart'
    show
        ChatSound,
        ChatSoundPlayer,
        chatListVisibleProvider,
        chatSoundEnabledProvider,
        chatSoundPlayerProvider;
// Cài đặt › Thông báo: công tắc "Hiện trạng thái hoạt động" (theo tài khoản).
export 'application/chat_presence.dart' show chatPresenceProvider;
// Hộp thư: bảng emoji thay bàn phím (không thẻ nhãn dán) như Nhắn tin.
export 'presentation/widgets/chat_emoji_panel.dart' show ChatEmojiPanel;
export 'presentation/widgets/chat_entry_button.dart';
export 'routes.dart';
