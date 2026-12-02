import '../../../core/utils/formatters.dart';
import '../../../core/utils/json.dart';

/// Ba mục của "Ảnh, tệp, liên kết" (`kind` của `GET /chat/rooms/{id}/media`).
/// `image` gồm cả video.
enum ChatMediaKind {
  image('image', 'Ảnh và video', 'ảnh hay video'),
  file('file', 'Tệp', 'tệp'),
  link('link', 'Liên kết', 'liên kết');

  const ChatMediaKind(this.key, this.label, this.noun);

  final String key;
  final String label;

  /// Danh từ trong câu "Chưa có …".
  final String noun;

  static ChatMediaKind of(String? key) => ChatMediaKind.values.firstWhere(
    (k) => k.key == key,
    orElse: () => ChatMediaKind.image,
  );
}

/// Tệp của một phần tử (`attachment`). Hết hạn: [url] rỗng, [thumbUrl] còn,
/// [expired] true.
class ChatMediaFile {
  const ChatMediaFile({
    required this.id,
    required this.name,
    required this.mime,
    required this.size,
    this.thumbUrl = '',
    this.url = '',
    this.expired = false,
    this.expiresAt,
    this.durationS,
    this.width,
    this.height,
  });

  factory ChatMediaFile.fromJson(Map<String, dynamic> json) => ChatMediaFile(
    id: json.strOr('id', ''),
    name: json.strOr('name', ''),
    mime: json.strOr('mime', ''),
    size: json.intOr('size'),
    thumbUrl: json.strOr('thumb_url', ''),
    url: json.strOr('url', ''),
    expired: json['expired'] == true,
    expiresAt: DateUtilsX.parse(json['expires_at']),
    durationS: json['duration_s'] == null ? null : json.intOr('duration_s'),
    width: json['width'] == null ? null : json.intOr('width'),
    height: json['height'] == null ? null : json.intOr('height'),
  );

  final String id;
  final String name;
  final String mime;
  final int size;
  final String thumbUrl;

  /// Rỗng khi bản gốc đã hết hạn (hoặc API không trả).
  final String url;
  final bool expired;
  final DateTime? expiresAt;

  /// Thời lượng video (giây); null = máy chủ chưa biết.
  final int? durationS;
  final int? width;
  final int? height;

  bool get isVideo => mime.startsWith('video/');

  /// Mở được bản gốc trên máy chủ.
  bool get openable => !expired && url.isNotEmpty;

  /// Nhãn loại trong ô 40: đuôi tệp ("PDF", "DOCX"), không có thì theo mime.
  String get ext {
    final dot = name.lastIndexOf('.');
    final raw = dot >= 0 && dot < name.length - 1
        ? name.substring(dot + 1)
        : (mime.split('/').lastOrNull ?? '');
    final up = raw.toUpperCase();
    return up.length > 4 ? up.substring(0, 4) : up;
  }
}

/// Liên kết của một phần tử (`link`).
class ChatMediaLink {
  const ChatMediaLink({
    required this.url,
    this.host = '',
    this.path = '',
    this.title,
  });

  factory ChatMediaLink.fromJson(Map<String, dynamic> json) => ChatMediaLink(
    url: json.strOr('url', ''),
    host: json.strOr('host', ''),
    path: json.strOr('path', ''),
    title: json.str('title'),
  );

  final String url;
  final String host;
  final String path;
  final String? title;

  /// host + đường dẫn ("docs.google.com/spreadsheets/d/…").
  String get address {
    final a = '$host${path == '/' ? '' : path}';
    return a.isEmpty ? url : a;
  }

  /// Dòng đậm: tiêu đề nếu có, không thì host + đường dẫn.
  String get label => (title ?? '').isNotEmpty ? title! : address;
}

/// Một phần tử: một tệp HOẶC một liên kết của một tin (tin 5 ảnh = 5 phần tử).
class ChatMediaItem {
  const ChatMediaItem({
    required this.id,
    required this.messageId,
    required this.seq,
    this.senderId = '',
    this.senderName = '',
    this.senderAvatar,
    this.createdAt,
    this.file,
    this.link,
  });

  factory ChatMediaItem.fromJson(Map<String, dynamic> json) {
    final sender = json.child('sender');
    final a = json['attachment'];
    final l = json['link'];
    return ChatMediaItem(
      id: json.strOr('id', ''),
      messageId: json.strOr('message_id', ''),
      seq: json.intOr('seq'),
      senderId: sender.strOr('id', ''),
      senderName: sender.strOr('name', ''),
      senderAvatar: sender.str('avatar'),
      createdAt: DateUtilsX.parse(json['created_at']),
      file: a is Map ? ChatMediaFile.fromJson(a.cast<String, dynamic>()) : null,
      link: l is Map ? ChatMediaLink.fromJson(l.cast<String, dynamic>()) : null,
    );
  }

  final String id;
  final String messageId;
  final int seq;
  final String senderId;
  final String senderName;
  final String? senderAvatar;
  final DateTime? createdAt;
  final ChatMediaFile? file;
  final ChatMediaLink? link;

  /// Tên người gửi; API không biết tên thì "Thành viên".
  String get sender => senderName.isEmpty ? 'Thành viên' : senderName;
}

/// Một trang `media`: [nextBefore] = `meta.next_before` (null = hết).
class ChatMediaBatch {
  const ChatMediaBatch({required this.items, this.nextBefore});

  final List<ChatMediaItem> items;
  final int? nextBefore;
}

/// Kết quả trả về cuộc trò chuyện từ Thông tin / "Ảnh, tệp, liên kết":
/// nhảy tới tin [messageId] (seq [seq]) và tô một nhịp.
class ChatJumpTo {
  const ChatJumpTo(this.messageId, this.seq);

  final String messageId;
  final int seq;

  @override
  bool operator ==(Object other) =>
      other is ChatJumpTo && other.messageId == messageId && other.seq == seq;

  @override
  int get hashCode => Object.hash(messageId, seq);
}

/// Kết quả trả về cuộc trò chuyện: mở trình chọn ảnh ([image]) / tệp để gửi
/// (nút ở trạng thái trống).
class ChatComposeRequest {
  const ChatComposeRequest({required this.image});

  final bool image;

  @override
  bool operator ==(Object other) =>
      other is ChatComposeRequest && other.image == image;

  @override
  int get hashCode => image.hashCode;
}

/// Chữ của "Ảnh, tệp, liên kết".
abstract final class ChatMediaFormat {
  /// Đầu nhóm tháng theo giờ VN: "Tháng 12/2026".
  static String month(DateTime value) {
    final v = VnTime.of(value);
    return 'Tháng ${v.month}/${v.year}';
  }

  /// Khoá nhóm tháng (giờ VN) — so hai phần tử cùng tháng.
  static int monthKey(DateTime? value) {
    if (value == null) return 0;
    final v = VnTime.of(value);
    return v.year * 100 + v.month;
  }

  /// Thời lượng video: 42 → "0:42", 3725 → "1:02:05".
  static String duration(int seconds) {
    final s = seconds < 0 ? 0 : seconds;
    final h = s ~/ 3600;
    final m = (s % 3600) ~/ 60;
    final r = (s % 60).toString().padLeft(2, '0');
    if (h > 0) return '$h:${m.toString().padLeft(2, '0')}:$r';
    return '$m:$r';
  }

  /// Dung lượng kiểu VN (dấu phẩy thập phân): "820 KB", "2,4 MB", "48,6 MB",
  /// "1,2 GB"; 0 / không biết → ''.
  static String size(int bytes) {
    if (bytes <= 0) return '';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).round()} KB';
    String one(double v) => v.toStringAsFixed(1).replaceAll('.', ',');
    final mb = bytes / (1024 * 1024);
    if (mb < 1024) return '${one(mb)} MB';
    return '${one(mb / 1024)} GB';
  }

  /// "dd/mm/yyyy" giờ VN.
  static String day(DateTime? value) =>
      value == null ? '' : Formatters.date(value);

  /// "02/12/2026 · 10:18" — dòng giờ trong trình xem.
  static String stamp(DateTime? value) => value == null
      ? ''
      : '${Formatters.date(value)} · ${Formatters.time(value)}';
}
