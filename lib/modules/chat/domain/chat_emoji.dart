import 'package:flutter/widgets.dart' show StringCharacters;

import '../../../core/utils/text_search.dart';

/// Một emoji của bảng chọn: ký tự + từ khoá tìm (không dấu, tiếng Việt rồi
/// tiếng Anh).
typedef ChatEmoji = ({String char, String keys});

class ChatEmojiGroup {
  const ChatEmojiGroup(this.id, this.label, this.items);

  final String id;
  final String label;
  final List<ChatEmoji> items;
}

/// Bảng emoji tự soạn (không thêm gói pub): năm nhóm theo thiết kế (Mặt cười,
/// Cử chỉ, Tim và ký hiệu, Công việc, Đồ vật) + "Gần đây" tính lúc chạy. Chỉ
/// gồm emoji Unicode ≤ 14 có sẵn trên iOS 15 / Android 12 trở lên — bảng nhỏ,
/// đủ dùng trong xưởng; ai cần emoji lạ vẫn gõ từ bàn phím máy.
abstract final class ChatEmojiTable {
  static const groups = [
    ChatEmojiGroup('smileys', 'Mặt cười', [
      (char: '😀', keys: 'cuoi vui grin smile'),
      (char: '😃', keys: 'cuoi vui smile happy'),
      (char: '😄', keys: 'cuoi vui smile happy'),
      (char: '😁', keys: 'cuoi nhe rang grin'),
      (char: '😆', keys: 'cuoi lon laugh'),
      (char: '😅', keys: 'cuoi mo hoi sweat'),
      (char: '🤣', keys: 'cuoi lan rofl laugh'),
      (char: '😂', keys: 'cuoi ra nuoc mat haha joy laugh'),
      (char: '🙂', keys: 'cuoi nhe smile'),
      (char: '🙃', keys: 'lon nguoc upside'),
      (char: '😉', keys: 'nhay mat wink'),
      (char: '😊', keys: 'cuoi e then blush'),
      (char: '😇', keys: 'thien than angel'),
      (char: '🥰', keys: 'yeu thuong love'),
      (char: '😍', keys: 'me yeu heart eyes love'),
      (char: '🤩', keys: 'ngoi sao tuyet star'),
      (char: '😘', keys: 'hon kiss'),
      (char: '😋', keys: 'ngon yum'),
      (char: '😛', keys: 'le luoi tongue'),
      (char: '😜', keys: 'le luoi nhay mat tongue wink'),
      (char: '🤪', keys: 'dien kho zany crazy'),
      (char: '🤗', keys: 'om hug'),
      (char: '🤭', keys: 'che mieng oops'),
      (char: '🤫', keys: 'suyt im lang shush'),
      (char: '🤔', keys: 'nghi suy nghi think'),
      (char: '🤐', keys: 'kin mieng zip'),
      (char: '🤨', keys: 'nghi ngo nhuong may raised eyebrow'),
      (char: '😐', keys: 'binh thuong neutral'),
      (char: '😑', keys: 'can expressionless'),
      (char: '😶', keys: 'khong noi no mouth'),
      (char: '😏', keys: 'nhech mep smirk'),
      (char: '😒', keys: 'chan unamused'),
      (char: '🙄', keys: 'dao mat eye roll'),
      (char: '😬', keys: 'ngai grimace'),
      (char: '😌', keys: 'nhe nhom relieved'),
      (char: '😔', keys: 'buon pensive sad'),
      (char: '😪', keys: 'buon ngu sleepy'),
      (char: '😴', keys: 'ngu sleep'),
      (char: '😷', keys: 'om khau trang mask sick'),
      (char: '🤒', keys: 'sot om fever sick'),
      (char: '🤕', keys: 'dau dau bang hurt'),
      (char: '🤢', keys: 'buon non nausea'),
      (char: '🤧', keys: 'hat hoi sneeze'),
      (char: '🥵', keys: 'nong hot'),
      (char: '🥶', keys: 'lanh cold'),
      (char: '😵', keys: 'choang dizzy'),
      (char: '🤯', keys: 'soc no nao mind blown'),
      (char: '🥳', keys: 'tiec mung party'),
      (char: '😎', keys: 'ngau kinh ram cool'),
      (char: '🤓', keys: 'mot sach nerd'),
      (char: '😕', keys: 'boi roi confused'),
      (char: '😟', keys: 'lo lang worried'),
      (char: '🙁', keys: 'buon frown'),
      (char: '😮', keys: 'wow ngac nhien surprised'),
      (char: '😯', keys: 'ngac nhien hushed'),
      (char: '😲', keys: 'kinh ngac astonished'),
      (char: '😳', keys: 'do mat flushed'),
      (char: '🥺', keys: 'nan ni pleading'),
      (char: '😢', keys: 'khoc buon cry sad'),
      (char: '😭', keys: 'khoc to sob'),
      (char: '😱', keys: 'so het hon scream'),
      (char: '😖', keys: 'boi roi confounded'),
      (char: '😣', keys: 'co gang persevere'),
      (char: '😞', keys: 'that vong disappointed'),
      (char: '😓', keys: 'mo hoi met sweat'),
      (char: '😩', keys: 'met moi weary'),
      (char: '😫', keys: 'met tired'),
      (char: '🥱', keys: 'ngap yawn'),
      (char: '😤', keys: 'buc minh huff'),
      (char: '😡', keys: 'gian tuc angry'),
      (char: '😠', keys: 'gian angry'),
      (char: '🤬', keys: 'chui gian cursing'),
      (char: '👻', keys: 'ma ghost'),
      (char: '💩', keys: 'phan poop'),
      (char: '🤖', keys: 'robot'),
      (char: '😺', keys: 'meo cuoi cat'),
      (char: '😹', keys: 'meo cuoi ra nuoc mat cat joy'),
      (char: '😻', keys: 'meo me cat love'),
    ]),
    ChatEmojiGroup('gestures', 'Cử chỉ', [
      (char: '👍', keys: 'like thich dong y ok thumbs up'),
      (char: '👎', keys: 'khong thich dislike thumbs down'),
      (char: '👌', keys: 'ok duoc'),
      (char: '✌️', keys: 'chien thang victory peace'),
      (char: '🤞', keys: 'cau may crossed fingers luck'),
      (char: '🤟', keys: 'yeu love you'),
      (char: '🤘', keys: 'rock'),
      (char: '🤙', keys: 'goi dien call me'),
      (char: '👈', keys: 'trai left'),
      (char: '👉', keys: 'phai right'),
      (char: '👆', keys: 'len up'),
      (char: '👇', keys: 'xuong down'),
      (char: '☝️', keys: 'mot chu y point up'),
      (char: '✋', keys: 'dung lai tay hand stop'),
      (char: '🖐️', keys: 'ban tay hand'),
      (char: '👋', keys: 'chao vay tay wave hi'),
      (char: '👏', keys: 'vo tay clap'),
      (char: '🙌', keys: 'hoan ho raise hands'),
      (char: '👐', keys: 'mo tay open hands'),
      (char: '🤲', keys: 'cho nhan palms'),
      (char: '🤝', keys: 'bat tay hop tac handshake'),
      (char: '🙏', keys: 'cam on cau xin pray thanks please'),
      (char: '💪', keys: 'co bap manh co len strong'),
      (char: '✍️', keys: 'viet ghi chep write'),
      (char: '🫡', keys: 'chao tuan lenh salute'),
      (char: '🫶', keys: 'tim tay heart hands'),
      (char: '🤌', keys: 'chum ngon pinched'),
      (char: '👀', keys: 'nhin xem mat eyes look'),
      (char: '🧠', keys: 'nao thong minh brain'),
      (char: '🙋', keys: 'gio tay toi raise hand'),
      (char: '🙆', keys: 'dong y ok gesture'),
      (char: '🙅', keys: 'khong duoc no gesture'),
      (char: '🤷', keys: 'nhun vai khong biet shrug'),
      (char: '🤦', keys: 'om mat facepalm'),
      (char: '🙇', keys: 'xin loi cui dau bow sorry'),
      (char: '💁', keys: 'thong tin info'),
      (char: '🏃', keys: 'chay run'),
      (char: '🚶', keys: 'di bo walk'),
    ]),
    ChatEmojiGroup('symbols', 'Tim, ký hiệu', [
      (char: '❤️', keys: 'tim do yeu heart love red'),
      (char: '🧡', keys: 'tim cam heart orange'),
      (char: '💛', keys: 'tim vang heart yellow'),
      (char: '💚', keys: 'tim xanh la heart green'),
      (char: '💙', keys: 'tim xanh duong heart blue'),
      (char: '💜', keys: 'tim tim heart purple'),
      (char: '🖤', keys: 'tim den heart black'),
      (char: '🤍', keys: 'tim trang heart white'),
      (char: '🤎', keys: 'tim nau heart brown'),
      (char: '💔', keys: 'tim vo broken heart'),
      (char: '❣️', keys: 'tim than heart exclamation'),
      (char: '💕', keys: 'hai tim two hearts'),
      (char: '💖', keys: 'tim lap lanh sparkling heart'),
      (char: '💯', keys: 'tram diem 100 hundred'),
      (char: '✅', keys: 'xong dung check done'),
      (char: '☑️', keys: 'da chon check box'),
      (char: '✔️', keys: 'dung check mark'),
      (char: '❌', keys: 'sai huy khong cross no'),
      (char: '❎', keys: 'huy cross'),
      (char: '❗', keys: 'chu y quan trong exclamation'),
      (char: '❓', keys: 'hoi cham hoi question'),
      (char: '‼️', keys: 'gap chu y double exclamation'),
      (char: '⚠️', keys: 'canh bao warning'),
      (char: '🚫', keys: 'cam prohibited'),
      (char: '⛔', keys: 'cam vao no entry'),
      (char: '🔴', keys: 'do red circle'),
      (char: '🟠', keys: 'cam orange circle'),
      (char: '🟡', keys: 'vang yellow circle'),
      (char: '🟢', keys: 'xanh la green circle'),
      (char: '🔵', keys: 'xanh duong blue circle'),
      (char: '⭐', keys: 'sao star'),
      (char: '🌟', keys: 'sao sang glowing star'),
      (char: '✨', keys: 'lap lanh sparkles'),
      (char: '🔥', keys: 'lua chay hot fire'),
      (char: '💥', keys: 'no boom'),
      (char: '💤', keys: 'ngu zzz'),
      (char: '🆗', keys: 'ok'),
      (char: '🆕', keys: 'moi new'),
      (char: '🔝', keys: 'top dinh'),
      (char: '➕', keys: 'cong them plus'),
      (char: '➖', keys: 'tru bot minus'),
      (char: '⬆️', keys: 'len up arrow'),
      (char: '⬇️', keys: 'xuong down arrow'),
      (char: '➡️', keys: 'phai right arrow'),
      (char: '⬅️', keys: 'trai left arrow'),
      (char: '🔁', keys: 'lap lai repeat'),
    ]),
    ChatEmojiGroup('work', 'Công việc', [
      (char: '💼', keys: 'cong viec cap briefcase work'),
      (char: '📅', keys: 'lich ngay calendar date'),
      (char: '🗓️', keys: 'lich ke hoach calendar'),
      (char: '⏰', keys: 'bao thuc gio han alarm clock'),
      (char: '⏳', keys: 'dong ho cat cho hourglass wait'),
      (char: '⌛', keys: 'het gio hourglass'),
      (char: '📌', keys: 'ghim pin'),
      (char: '📍', keys: 'vi tri dia diem location pin'),
      (char: '📎', keys: 'kep giay dinh kem paperclip'),
      (char: '📝', keys: 'ghi chu memo note'),
      (char: '✏️', keys: 'but chi pencil'),
      (char: '🖊️', keys: 'but pen'),
      (char: '📋', keys: 'danh sach clipboard'),
      (char: '📊', keys: 'bieu do chart'),
      (char: '📈', keys: 'tang chart up'),
      (char: '📉', keys: 'giam chart down'),
      (char: '📁', keys: 'thu muc folder'),
      (char: '📄', keys: 'tai lieu giay document'),
      (char: '📦', keys: 'thung hang kho package box'),
      (char: '📮', keys: 'buu dien postbox'),
      (char: '📧', keys: 'email thu'),
      (char: '📞', keys: 'dien thoai goi phone call'),
      (char: '📱', keys: 'dien thoai mobile phone'),
      (char: '💻', keys: 'may tinh laptop'),
      (char: '🖨️', keys: 'may in printer'),
      (char: '🧾', keys: 'hoa don phieu receipt'),
      (char: '💰', keys: 'tien money bag'),
      (char: '💵', keys: 'tien mat cash dollar'),
      (char: '💸', keys: 'tieu tien money'),
      (char: '💳', keys: 'the ngan hang card'),
      (char: '🏦', keys: 'ngan hang bank'),
      (char: '🏢', keys: 'van phong cong ty office'),
      (char: '🏭', keys: 'xuong nha may factory'),
      (char: '🚚', keys: 'xe tai giao hang truck delivery'),
      (char: '🛻', keys: 'xe ban tai pickup'),
      (char: '🔧', keys: 'co le sua wrench fix'),
      (char: '🔨', keys: 'bua hammer'),
      (char: '🛠️', keys: 'dung cu sua tools'),
      (char: '⚙️', keys: 'banh rang cai dat gear'),
      (char: '🔩', keys: 'oc vit bolt'),
      (char: '🧰', keys: 'hop do nghe toolbox'),
      (char: '📐', keys: 'thuoc do ruler'),
      (char: '📏', keys: 'thuoc ke ruler'),
      (char: '🏷️', keys: 'nhan gia tag label'),
      (char: '🔑', keys: 'chia khoa key'),
      (char: '🔒', keys: 'khoa lock'),
    ]),
    ChatEmojiGroup('objects', 'Đồ vật', [
      (char: '🎹', keys: 'dan piano keyboard'),
      (char: '🎵', keys: 'not nhac music note'),
      (char: '🎶', keys: 'nhac music notes'),
      (char: '🎼', keys: 'ban nhac score'),
      (char: '🎸', keys: 'dan guitar'),
      (char: '🎻', keys: 'dan violin'),
      (char: '🥁', keys: 'trong drum'),
      (char: '🎤', keys: 'micro hat mic'),
      (char: '🎧', keys: 'tai nghe headphone'),
      (char: '🎉', keys: 'chuc mung tiec phao party tada'),
      (char: '🎊', keys: 'tiec confetti'),
      (char: '🎁', keys: 'qua gift'),
      (char: '🎂', keys: 'banh sinh nhat cake birthday'),
      (char: '🏆', keys: 'cup thang trophy'),
      (char: '🥇', keys: 'huy chuong vang nhat medal'),
      (char: '🎯', keys: 'muc tieu target'),
      (char: '💡', keys: 'y tuong bong den idea'),
      (char: '📷', keys: 'anh may anh camera photo'),
      (char: '📚', keys: 'sach books'),
      (char: '☕', keys: 'ca phe coffee'),
      (char: '🍵', keys: 'tra tea'),
      (char: '🧋', keys: 'tra sua bubble tea'),
      (char: '🍜', keys: 'pho bun mi noodle'),
      (char: '🍚', keys: 'com rice'),
      (char: '🍞', keys: 'banh mi bread'),
      (char: '🍕', keys: 'pizza'),
      (char: '🍺', keys: 'bia beer'),
      (char: '🍻', keys: 'cung ly bia cheers'),
      (char: '🥤', keys: 'nuoc ngot drink'),
      (char: '🍉', keys: 'dua hau watermelon'),
      (char: '🍊', keys: 'cam orange'),
      (char: '🎈', keys: 'bong bay balloon'),
      (char: '🚗', keys: 'xe hoi oto car'),
      (char: '🛵', keys: 'xe may scooter'),
      (char: '✈️', keys: 'may bay plane'),
      (char: '🏠', keys: 'nha house home'),
      (char: '☀️', keys: 'nang mat troi sun'),
      (char: '🌧️', keys: 'mua rain'),
      (char: '⛅', keys: 'may cloud'),
      (char: '🌙', keys: 'trang dem moon night'),
      (char: '🌈', keys: 'cau vong rainbow'),
      (char: '🌸', keys: 'hoa flower blossom'),
      (char: '🌹', keys: 'hoa hong rose'),
      (char: '🍀', keys: 'co bon la may man clover luck'),
      (char: '🐶', keys: 'cho dog'),
      (char: '🐱', keys: 'meo cat'),
    ]),
  ];

  /// Tìm theo từ khoá không dấu: "cam on" ra 🙏, "dan" ra 🎹.
  static List<String> search(String query, {int limit = 40}) {
    final q = foldDiacritics(query.trim());
    if (q.isEmpty) return const [];
    final out = <String>[];
    for (final g in groups) {
      for (final e in g.items) {
        if (e.char == query.trim() || e.keys.contains(q)) out.add(e.char);
        if (out.length >= limit) return out;
      }
    }
    return out;
  }

  // Một cụm ký tự là emoji: keycap (1️⃣), cờ (hai ký tự vùng), hoặc chuỗi hình
  // + màu da + ZWJ + bộ chọn biến thể (+ thẻ cờ vùng). Xét theo dải mã thay
  // vì `\p{…}` của RegExp (VM Dart không đủ thuộc tính emoji).
  static final _keycap = RegExp('^[#*0-9]\uFE0F?\u20E3\$');

  static const _pictoRanges = [
    (0x1F000, 0x1FAFF), // hình, mặt, cử chỉ, đồ vật, màu da
    (0x2600, 0x27BF), // ký hiệu, dingbat (☀ ✅ ❤ ✌)
    (0x2300, 0x23FF), // ⌛ ⏰ ⏳
    (0x2B00, 0x2BFF), // ⬆ ⬇ ⭐
    (0x2190, 0x21FF), // mũi tên ➡ dùng bộ chọn
    (0x2934, 0x2935),
    (0x25AA, 0x25FE),
    (0x3030, 0x3030),
    (0x303D, 0x303D),
    (0x3297, 0x3299),
    (0x00A9, 0x00A9),
    (0x00AE, 0x00AE),
    (0x203C, 0x203C),
    (0x2049, 0x2049),
    (0x2122, 0x2122),
    (0x2139, 0x2139),
    (0x24C2, 0x24C2),
  ];

  static bool _picto(int r) => _pictoRanges.any((x) => r >= x.$1 && r <= x.$2);

  static bool _isEmojiCluster(String c) {
    if (_keycap.hasMatch(c)) return true;
    final runes = c.runes.toList();
    if (runes.length == 2 && runes.every((r) => r >= 0x1F1E6 && r <= 0x1F1FF)) {
      return true;
    }
    var picture = false;
    for (final r in runes) {
      if (r == 0xFE0F || r == 0x200D || (r >= 0xE0020 && r <= 0xE007F)) {
        continue;
      }
      if (!_picto(r)) return false;
      picture = true;
    }
    return picture;
  }

  /// Số emoji khi [text] CHỈ gồm emoji (cho phép khoảng trắng giữa); 0 khi có
  /// chữ / số / dấu câu. Tin 1 emoji vẽ 56, 2–3 vẽ 44, từ 4 vào bong bóng.
  static int emojiOnlyCount(String text) {
    final t = text.trim();
    if (t.isEmpty || t.length > 80) return 0;
    var n = 0;
    for (final c in t.characters) {
      if (c.trim().isEmpty) continue;
      if (!_isEmojiCluster(c)) return 0;
      n++;
    }
    return n;
  }
}
