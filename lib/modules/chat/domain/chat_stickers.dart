import 'chat_models.dart';

/// Một nhãn dán trong bộ đóng gói sẵn.
class ChatSticker {
  const ChatSticker(this.pack, this.id, this.label);

  final String pack;
  final String id;

  /// Chữ cho trình đọc màn hình ("Nhãn dán: Cảm ơn").
  final String label;

  ChatStickerRef get ref => ChatStickerRef(pack: pack, id: id);

  /// Ảnh dựng sẵn 1x/2x/3x (tool/chat_assets/render_stickers.py).
  String get asset => 'assets/chat/stickers/$id.png';
}

class ChatStickerPack {
  const ChatStickerPack(this.id, this.name, this.stickers);

  final String id;
  final String name;
  final List<ChatSticker> stickers;
}

/// Ba gói nhãn dán tự vẽ (thiết kế "Tương tác Nhắn tin"), khớp danh mục
/// `config/chat.php` của API: `meo` 01–08, `xuong` 01–04, `chu` 01–04. Mã lạ
/// (gói mới hơn app) vẫn hiện ô "Nhãn dán" thay vì vỡ.
abstract final class ChatStickers {
  static const packs = [
    ChatStickerPack('meo', 'Mèo Viomni', [
      ChatSticker('meo', 'meo-01', 'Chào'),
      ChatSticker('meo', 'meo-02', 'Cảm ơn'),
      ChatSticker('meo', 'meo-03', 'OK nha'),
      ChatSticker('meo', 'meo-04', 'Đang làm'),
      ChatSticker('meo', 'meo-05', 'Xong'),
      ChatSticker('meo', 'meo-06', 'Gấp'),
      ChatSticker('meo', 'meo-07', 'Mai làm'),
      ChatSticker('meo', 'meo-08', 'Huhu'),
    ]),
    ChatStickerPack('xuong', 'Xưởng đàn', [
      ChatSticker('xuong', 'xuong-01', 'Lên dây xong'),
      ChatSticker('xuong', 'xuong-02', 'Đang giao'),
      ChatSticker('xuong', 'xuong-03', 'Nhập kho'),
      ChatSticker('xuong', 'xuong-04', 'Sửa xong'),
    ]),
    ChatStickerPack('chu', 'Chữ nhanh', [
      ChatSticker('chu', 'chu-01', 'OK'),
      ChatSticker('chu', 'chu-02', 'Đã nhận'),
      ChatSticker('chu', 'chu-03', 'Gấp'),
      ChatSticker('chu', 'chu-04', 'Cảm ơn ạ'),
    ]),
  ];

  static ChatSticker? find(ChatStickerRef? ref) {
    if (ref == null) return null;
    for (final p in packs) {
      if (p.id != ref.pack) continue;
      for (final s in p.stickers) {
        if (s.id == ref.id) return s;
      }
    }
    return null;
  }

  /// Khoá lưu "Gần đây" (`meo/meo-05`).
  static String keyOf(ChatStickerRef ref) => '${ref.pack}/${ref.id}';

  static ChatSticker? fromKey(String key) {
    final i = key.indexOf('/');
    if (i <= 0) return null;
    return find(
      ChatStickerRef(pack: key.substring(0, i), id: key.substring(i + 1)),
    );
  }
}
