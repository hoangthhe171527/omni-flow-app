/// Tên và đường dẫn màn Nhắn tin. Tên route là khoá branch trong router và
/// được chép chuỗi ở `appItemSpecs` (app_shell_layout.dart), `tabIcons`.
abstract final class ChatRoutes {
  /// Danh sách (tab của Bàn làm việc).
  static const list = 'chat.list';
  static const listPath = '/chat';

  /// Cuộc trò chuyện — đẩy lên navigator gốc (che thanh tab). `?m=` cuộn tới
  /// tin (chuông "nhắc bạn"); `?find=1` mở thẳng ô tìm.
  static const room = 'chat.room';
  static const roomPath = '/chat/rooms/:id';

  /// Thông tin nhóm / người.
  static const info = 'chat.info';
  static const infoPath = '/chat/rooms/:id/info';

  /// Thông tin → "Ảnh, tệp, liên kết" (`?k=image|file|link`). Kết quả `pop`
  /// về Thông tin: `ChatJumpTo` (đi tới tin) / `ChatComposeRequest`.
  static const media = 'chat.media';
  static const mediaPath = '/chat/rooms/:id/media';

  /// Kết quả `pop` "Về cuộc trò chuyện" (không làm gì thêm ở luồng).
  static const roomResult = 'room';

  /// Thông tin → "Tìm tin": kết quả `pop` về cuộc trò chuyện (mở chế độ
  /// tìm), hoặc `?find=1` khi Thông tin là màn gốc.
  static const searchResult = 'search';
}
