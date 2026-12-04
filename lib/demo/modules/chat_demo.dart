import 'dart:async';

import '../../core/utils/text_search.dart';
import '../../modules/chat/domain/call_ports.dart';
import '../../modules/chat/domain/chat_call.dart';
import '../demo_backend.dart';
import '../demo_seed.dart';

/// Máy chủ demo của **Nhắn tin** (`/chat/*`, omni-flow-docs/api/chat-noi-bo/01-api.md):
/// dữ liệu khớp artifact CN-0 (YK8z) — "Xưởng lên dây" ghim + nhắc bạn, Lan
/// ghim, Hùng chưa đọc, "Giao hàng Thủ Đức" tắt tiếng, nhóm đã rời… Có trạng
/// thái trong RAM: gửi, đọc, ghim, tắt tiếng, cảm xúc, sửa, thu hồi đều đổi dữ
/// liệu. Không realtime (bản demo tắt socket).

const _hung = 'chat-u-hung';
const _lan = 'chat-u-lan';
const _tuan = 'chat-u-tuan';
const _ha = 'chat-u-ha';
const _binh = 'chat-u-binh';
const _minh = 'chat-u-minh';
const _quoc = 'chat-u-quoc';

const _people = <String, (String, String)>{
  _hung: ('Phạm Văn Hùng', 'hung@viomni.vn'),
  _lan: ('Trần Thị Lan', 'lan@viomni.vn'),
  _tuan: ('Lê Minh Tuấn', 'tuan@viomni.vn'),
  _ha: ('Đỗ Thu Hà', 'ha@viomni.vn'),
  _binh: ('Võ Thanh Bình', 'binh@viomni.vn'),
  _minh: ('Đỗ Văn Minh', 'minh@viomni.vn'),
  _quoc: ('Ngô Quốc Anh', 'quocanh@viomni.vn'),
};

/// Ai đang hoạt động (§8): đang ở kênh, hoặc rời bao nhiêu phút. Bản demo
/// không có socket nên `online` là ảnh chụp của API.
const _onlineIds = {_lan, _ha, _binh, _quoc};
const _awayMinutes = <String, int>{_hung: 5, _tuan: 24, _minh: 180};
var _showPresence = true;

Map<String, dynamic> _presence(String id) => !_showPresence
    ? {'online': false, 'last_seen_at': null}
    : {
        'online': _onlineIds.contains(id),
        'last_seen_at': _onlineIds.contains(id)
            ? demoAgo(minutes: 0)
            : (_awayMinutes[id] == null
                  ? null
                  : demoAgo(minutes: _awayMinutes[id]!)),
      };

String _name(String id) =>
    id == demoMeId ? demoMe.name : (_people[id]?.$1 ?? 'Thành viên');

class _Room {
  _Room({
    required this.id,
    required this.type,
    required this.members,
    this.name,
    this.owner = demoMeId,
    this.pinnedAt,
    this.muted = false,
    this.left = false,
    Map<String, int>? reads,
  }) : reads = reads ?? {};

  final String id;
  final String type;
  String? name;
  final List<String> members;
  String owner;
  String? pinnedAt;
  bool muted;
  bool left;

  /// Nền chat riêng của tôi (`my_background`), null = Mặc định.
  String? background;

  /// user_id → last_read_seq.
  final Map<String, int> reads;
  final messages = <Map<String, dynamic>>[];

  int get seq => messages.isEmpty ? 0 : messages.last['seq'] as int;
}

final _rooms = <_Room>[];
var _nextId = 1;

String _id(String prefix) => '$prefix-${_nextId++}';

Map<String, dynamic> _msg(
  _Room room,
  String sender,
  String body, {
  int minutesAgo = 0,
  String kind = 'text',
  List<Map<String, dynamic>> attachments = const [],
  Map<String, dynamic>? replyTo,
  List<String> mentions = const [],
  List<Map<String, dynamic>> reactions = const [],
  bool recalled = false,
  bool edited = false,
  String? clientId,
  Map<String, dynamic>? system,
  Map<String, dynamic>? sticker,
}) {
  final m = <String, dynamic>{
    'id': _id('msg'),
    'room_id': room.id,
    'seq': room.seq + 1,
    'sender_id': sender,
    'sender_name': _name(sender),
    'sender_avatar': null,
    'kind': kind,
    'body': recalled ? '' : body,
    'attachments': recalled ? <Object>[] : attachments,
    'sticker': recalled ? null : sticker,
    'reply_to': replyTo,
    'mentions': mentions,
    'mention_all': false,
    'reactions': reactions,
    'system': system,
    'client_message_id': clientId,
    'created_at': demoAgo(minutes: minutesAgo),
    'edited_at': edited ? demoAgo(minutes: minutesAgo) : null,
    'recalled': recalled,
    'recalled_at': recalled ? demoAgo(minutes: minutesAgo) : null,
  };
  room.messages.add(m);
  return m;
}

Map<String, dynamic> _reaction(String key, List<String> users) => {
  'key': key,
  'emoji':
      const {
        'like': '👍',
        'love': '❤️',
        'haha': '😂',
        'wow': '😮',
        'sad': '😢',
        'angry': '😡',
      }[key] ??
      key,
  'user_ids': users,
  'count': users.length,
};

void _seed() {
  if (_rooms.isNotEmpty) return;

  // 1. Nhóm "Xưởng lên dây" — ghim, có @Bạn chưa đọc.
  final xuong = _Room(
    id: 'chat-room-xuong',
    type: 'group',
    name: 'Xưởng lên dây',
    members: [demoMeId, _hung, _lan, _tuan, _ha, _binh],
    pinnedAt: demoAgo(days: 2),
  );
  _rooms.add(xuong);
  // Tin cũ có tệp / liên kết / video (màn "Ảnh, tệp, liên kết", 02/12/2026):
  // trải qua ba tháng, có tệp và ảnh đã hết hạn trên máy chủ.
  const day = 60 * 24;
  Map<String, dynamic> file(
    String id,
    String name,
    String mime,
    int size, {
    bool expired = false,
    String thumb = '',
    int? duration,
  }) => {
    'id': id,
    'name': name,
    'url': 'https://example.com/files/$name',
    'thumb_url': thumb,
    'type': mime.startsWith('image/') ? 'image' : 'file',
    'mime': mime,
    'size': size,
    'expired': expired,
    'duration_s': ?duration,
  };
  _msg(
    xuong,
    _hung,
    'Thư mục ảnh cũ https://drive.google.com/drive/folders/1aB',
    minutesAgo: 49 * day,
  );
  _msg(
    xuong,
    _lan,
    '',
    minutesAgo: 48 * day,
    kind: 'file',
    attachments: [
      file(
        'att-nk',
        'Hop-dong-nhap-khau-NK-2610-02.pdf',
        'application/pdf',
        3984588,
        expired: true,
      ),
      file(
        'att-old-img',
        'phim-cu.jpg',
        'image/jpeg',
        210000,
        expired: true,
        thumb: 'icons/Icon-192.png',
      ),
    ],
  );
  _msg(
    xuong,
    _tuan,
    'Ảnh kiểm kê Kho B tháng trước',
    minutesAgo: 20 * day,
    kind: 'file',
    attachments: [
      file('att-zip', 'Anh-kiem-ke-Kho-B.zip', 'application/zip', 50960793),
    ],
  );
  _msg(
    xuong,
    _ha,
    'Mã vận đơn https://ghn.vn/tra-cuu?ma=GHN58K',
    minutesAgo: 5 * day,
  );
  _msg(
    xuong,
    _binh,
    'Video thử tiếng cây U1',
    minutesAgo: 3 * day,
    kind: 'file',
    attachments: [
      file(
        'att-vid',
        'thu-tieng-U1.mp4',
        'video/mp4',
        18874368,
        thumb: 'icons/Icon-maskable-512.png',
        duration: 42,
      ),
    ],
  );
  _msg(
    xuong,
    _lan,
    'Báo giá + danh sách kiểm kê, bảng tính '
    'https://docs.google.com/spreadsheets/d/1xK9/edit',
    minutesAgo: day,
    kind: 'file',
    attachments: [
      file(
        'att-bg',
        'Bao-gia-thay-bua-Kawai-KU5-sau-tan-trang.pdf',
        'application/pdf',
        2516582,
      ),
      file(
        'att-xlsx',
        'Danh-sach-kiem-ke-12.xlsx',
        'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        839680,
      ),
    ],
  );
  _msg(
    xuong,
    demoMeId,
    'Bạn đã thêm Phạm Văn Hùng vào nhóm',
    minutesAgo: 75,
    kind: 'system',
    system: {'action': 'members_added', 'actor_id': demoMeId},
  );
  _msg(
    xuong,
    _lan,
    '',
    minutesAgo: 70,
    kind: 'file',
    attachments: [
      {
        'id': 'att-1',
        'name': 'PXK-DH-1234.pdf',
        'url': '',
        'type': 'file',
        'mime': 'application/pdf',
        'size': 296960,
      },
    ],
  );
  final bua = _msg(
    xuong,
    _hung,
    'Bộ búa cây U3H thay xong rồi nhé',
    minutesAgo: 66,
    reactions: [
      _reaction('like', [_lan, _tuan, demoMeId]),
      _reaction('love', [_ha]),
    ],
  );
  _msg(xuong, _hung, '', minutesAgo: 65, recalled: true);
  _msg(
    xuong,
    demoMeId,
    'Em hẹn khách 15:00 chiều nay giao luôn ạ',
    minutesAgo: 30,
    edited: true,
    replyTo: {
      'id': bua['id'],
      'seq': bua['seq'],
      'sender_id': _hung,
      'sender_name': _name(_hung),
      'kind': 'text',
      'preview': bua['body'],
    },
  );
  // Album (gửi nhiều ảnh, 02/12/2026): ảnh mẫu là icon của bản web — có sẵn
  // trên cùng origin, không cần mạng ngoài.
  const icons = [
    'icons/Icon-512.png',
    'icons/Icon-maskable-512.png',
    'icons/Icon-192.png',
    'icons/Icon-maskable-192.png',
    'favicon.png',
  ];
  List<Map<String, dynamic>> album(int n, String prefix) => [
    for (var i = 0; i < n; i++)
      {
        'id': '$prefix-$i',
        'name': 'anh-${i + 1}.jpg',
        'url': icons[i % icons.length],
        'thumb_url': icons[i % icons.length],
        'type': 'image',
        'mime': 'image/jpeg',
        'size': 120000,
        'expired': false,
      },
  ];
  _msg(
    xuong,
    _tuan,
    'Đàn U3H số 41 vừa về xưởng, mặt phím ố nhẹ',
    minutesAgo: 20,
    kind: 'file',
    attachments: album(5, 'alb5'),
  );
  _msg(
    xuong,
    demoMeId,
    '',
    minutesAgo: 12,
    kind: 'file',
    attachments: album(9, 'alb9'),
  );
  _msg(
    xuong,
    _hung,
    '@Bạn Cây U3H lên dây xong rồi',
    minutesAgo: 1,
    mentions: [demoMeId],
  );
  // +6: sáu tin cũ có tệp / liên kết ở đầu nhóm.
  xuong.reads.addAll({
    demoMeId: 13,
    _lan: 13,
    _tuan: 13,
    _ha: 13,
    _hung: 14,
    _binh: 9,
  });

  // 2. 1-1 với Lan — ghim, đã đọc hết, tin cuối của tôi.
  final lan = _Room(
    id: 'chat-room-lan',
    type: 'direct',
    members: [demoMeId, _lan],
    pinnedAt: demoAgo(days: 1),
  );
  _rooms.add(lan);
  _msg(lan, _lan, 'Em ơi phiếu thu DH-1230 gửi chị chưa?', minutesAgo: 40);
  _msg(lan, _lan, 'Chị cần đối soát trước 11:00', minutesAgo: 39);
  _msg(lan, demoMeId, 'Em gửi phiếu thu DH-1230 rồi chị', minutesAgo: 30);
  _msg(
    lan,
    _lan,
    '',
    minutesAgo: 29,
    kind: 'sticker',
    sticker: {'pack': 'meo', 'id': 'meo-02'},
  );
  _msg(lan, demoMeId, '👍🎉', minutesAgo: 28);
  lan.reads.addAll({demoMeId: 5, _lan: 5});

  // 3. 1-1 với Hùng — chưa đọc.
  final hung = _Room(
    id: 'chat-room-hung',
    type: 'direct',
    members: [demoMeId, _hung],
  );
  _rooms.add(hung);
  _msg(hung, demoMeId, 'Anh xem giúp em lịch giao chiều nay', minutesAgo: 20);
  _msg(
    hung,
    _hung,
    'Khách DH-1234 chuyển khoản 12.500.000đ rồi em',
    minutesAgo: 2,
  );
  hung.reads.addAll({demoMeId: 1, _hung: 2});

  // 4. Nhóm "Giao hàng Thủ Đức" — tắt tiếng, chưa đọc.
  final giao = _Room(
    id: 'chat-room-giao',
    type: 'group',
    name: 'Giao hàng Thủ Đức',
    members: [demoMeId, _minh, _tuan, _ha],
    owner: _minh,
    muted: true,
  );
  _rooms.add(giao);
  _msg(
    giao,
    _minh,
    'Xe 2 xuất kho lúc 14:00, chở 2 cây cho DH-1234',
    minutesAgo: 50,
  );
  _msg(giao, _minh, 'Xe 2 xuất kho lúc 14:00', minutesAgo: 46);
  giao.reads.addAll({demoMeId: 1, _minh: 2});

  // 5. Tuấn — hôm qua.
  final tuan = _Room(
    id: 'chat-room-tuan',
    type: 'direct',
    members: [demoMeId, _tuan],
  );
  _rooms.add(tuan);
  _msg(
    tuan,
    demoMeId,
    'Mai anh qua kho chính lấy hàng giúp em nhé',
    minutesAgo: 60 * 26,
  );
  _msg(tuan, _tuan, 'Ok chị, mai em qua kho chính', minutesAgo: 60 * 25);
  tuan.reads.addAll({demoMeId: 2, _tuan: 2});

  // 6. Bình — 2 ngày trước.
  final binh = _Room(
    id: 'chat-room-binh',
    type: 'direct',
    members: [demoMeId, _binh],
  );
  _rooms.add(binh);
  _msg(
    binh,
    _binh,
    'Lịch lên dây tuần sau em gửi chị rồi nhé',
    minutesAgo: 60 * 50,
  );
  binh.reads.addAll({demoMeId: 1, _binh: 1});

  // 6b. Quốc Anh — nhật ký cuộc gọi thoại (thiết kế "Gọi thoại" mục 3).
  final quoc = _Room(
    id: 'chat-room-quoc',
    type: 'direct',
    members: [demoMeId, _quoc],
  );
  _rooms.add(quoc);
  _callLog(quoc, demoMeId, ChatCallStatus.ended, minutesAgo: 95, duration: 222);
  _msg(quoc, _quoc, 'Chị gửi file báo giá rồi nhé', minutesAgo: 90);
  _callLog(quoc, _quoc, ChatCallStatus.missed, minutesAgo: 16);
  _callLog(quoc, demoMeId, ChatCallStatus.missed, minutesAgo: 9);
  _callLog(quoc, _quoc, ChatCallStatus.rejected, minutesAgo: 6);
  quoc.reads.addAll({demoMeId: 3, _quoc: 5});

  // 7. Nhóm đã rời — chỉ đọc tin cũ (mở bằng liên kết).
  final cu = _Room(
    id: 'chat-room-cu',
    type: 'group',
    name: 'Giao hàng quận 7',
    members: [_minh, _tuan],
    owner: _minh,
    left: true,
  );
  _rooms.add(cu);
  _msg(
    cu,
    _minh,
    'Xe 2 xuất kho lúc 14:00, chở 2 cây cho DH-1234',
    minutesAgo: 90,
  );
  _msg(cu, _minh, 'Ai đi cùng xe thì báo anh', minutesAgo: 89);
  _msg(cu, demoMeId, 'Em bàn giao lại cho anh Tuấn nhé', minutesAgo: 80);
  _msg(
    cu,
    demoMeId,
    'Bạn đã rời nhóm',
    minutesAgo: 79,
    kind: 'system',
    system: {'action': 'member_left', 'actor_id': demoMeId},
  );
}

_Room? _find(String? id) {
  _seed();
  for (final r in _rooms) {
    if (r.id == id) return r;
  }
  return null;
}

Map<String, dynamic> _row(_Room r) {
  final last = r.messages.isEmpty ? null : r.messages.last;
  final myRead = r.reads[demoMeId] ?? 0;
  final peerId = r.type == 'direct'
      ? r.members.firstWhere((m) => m != demoMeId, orElse: () => '')
      : null;
  return {
    'id': r.id,
    'type': r.type,
    'name': r.type == 'group' ? r.name : null,
    'avatar': null,
    'peer': peerId == null
        ? null
        : {
            'id': peerId,
            'name': _name(peerId),
            'avatar': null,
            ..._presence(peerId),
          },
    'seq': r.seq,
    'last_read_seq': myRead,
    'unread': r.left ? 0 : (r.seq - myRead).clamp(0, 1 << 30),
    'last_message': last == null
        ? null
        : {
            'id': last['id'],
            'sender_id': last['sender_id'],
            'sender_name': last['sender_name'],
            'kind': last['kind'],
            'preview': (last['recalled'] as bool)
                ? ''
                : last['kind'] == 'sticker'
                ? 'Nhãn dán'
                : ((last['body'] as String).isNotEmpty
                      ? last['body']
                      : ((last['attachments'] as List).isNotEmpty
                            ? (last['attachments'] as List).first['name']
                            : '')),
            'recalled': last['recalled'],
            'call': last['call'],
            'at': last['created_at'],
          },
    'last_message_at': last?['created_at'],
    'my_role': r.owner == demoMeId ? 'owner' : 'member',
    'muted_until': r.muted ? '2099-01-01T00:00:00.000000Z' : null,
    'muted': r.muted,
    'pinned': r.pinnedAt != null,
    'pinned_at': r.pinnedAt,
    'my_background': r.background,
    'left': r.left,
    'created_by': r.owner,
    'created_at': demoAgo(days: 30),
  };
}

Map<String, dynamic> _detail(_Room r) => {
  ..._row(r),
  'member_count': r.members.length,
  'members': r.left
      ? <Object>[]
      : [
          for (final m in r.members)
            {
              'user_id': m,
              'name': _name(m),
              'avatar': null,
              'role': m == r.owner ? 'owner' : 'member',
              'last_read_seq': r.reads[m] ?? 0,
              // Giờ đọc ≈ giờ của tin ở con trỏ đọc (tuong-tac-api §3).
              'last_read_at': r.messages
                  .where((x) => x['seq'] == (r.reads[m] ?? 0))
                  .map((x) => x['created_at'])
                  .firstOrNull,
              'joined_at': demoAgo(days: 30),
            },
        ],
};

DemoResponse _notMember() => const DemoResponse(403, {
  'success': false,
  'message': 'Bạn không ở trong nhóm hoặc cuộc nhắn tin này.',
  'code': 'CHAT_NOT_MEMBER',
  'error_code': 'CHAT_NOT_MEMBER',
});

Map<String, dynamic>? _findMessage(String? id) {
  _seed();
  for (final r in _rooms) {
    for (final m in r.messages) {
      if (m['id'] == id) return m;
    }
  }
  return null;
}

void registerChatDemo(DemoRoutes r) {
  r.get('/chat/rooms', (_) {
    _seed();
    final visible = _rooms
        .where((x) => !x.left && x.messages.isNotEmpty)
        .toList();
    return DemoResponse(200, {
      'success': true,
      'data': [for (final x in visible) _row(x)],
      'meta': {'has_more': false, 'next_before': null},
    });
  });
  r.get('/chat/unread-count', (_) {
    _seed();
    var total = 0;
    var rooms = 0;
    for (final x in _rooms.where((x) => !x.left && !x.muted)) {
      final u = x.seq - (x.reads[demoMeId] ?? 0);
      if (u > 0) {
        total += u;
        rooms++;
      }
    }
    return ok({'total': total, 'rooms': rooms});
  });
  r.get('/chat/people', (req) {
    final q = (req.q('q') ?? '').toLowerCase();
    return ok([
      for (final e in _people.entries)
        if (q.isEmpty ||
            e.value.$1.toLowerCase().contains(q) ||
            e.value.$2.contains(q))
          {
            'id': e.key,
            'name': e.value.$1,
            'avatar': null,
            'email': e.value.$2,
            ..._presence(e.key),
          },
    ]);
  });
  r.get('/chat/me', (_) => ok({'show_presence': _showPresence}));
  r.patch('/chat/me', (req) {
    _showPresence = req.json['show_presence'] != false;
    return ok({'show_presence': _showPresence});
  });
  r.post('/chat/presence/ping', (_) => ok({'recorded': _showPresence}));
  r.post('/chat/presence/away', (_) => ok({'recorded': _showPresence}));
  r.post('/chat/rooms/direct', (req) {
    _seed();
    final user = '${req.json['user_id'] ?? ''}';
    if (!_people.containsKey(user)) {
      return unprocessable('Người này không ở công ty.');
    }
    for (final x in _rooms) {
      if (x.type == 'direct' && x.members.contains(user)) return ok(_detail(x));
    }
    final room = _Room(
      id: _id('chat-room'),
      type: 'direct',
      members: [demoMeId, user],
    );
    _rooms.add(room);
    return created(_detail(room));
  });
  r.post('/chat/rooms', (req) {
    _seed();
    final ids = [for (final v in (req.json['member_ids'] as List? ?? [])) '$v'];
    if (ids.isEmpty) return unprocessable('Chọn ít nhất một người.');
    final room = _Room(
      id: _id('chat-room'),
      type: 'group',
      name: '${req.json['name'] ?? 'Nhóm mới'}',
      members: [demoMeId, ...ids],
    );
    _rooms.add(room);
    _msg(
      room,
      demoMeId,
      'Bạn đã tạo nhóm',
      kind: 'system',
      system: {'action': 'group_created', 'actor_id': demoMeId},
    );
    room.reads[demoMeId] = room.seq;
    return created(_detail(room));
  });
  r.get('/chat/rooms/{id}', (req) {
    final room = _find(req.params['id']);
    return room == null ? notFound() : ok(_detail(room));
  });
  r.patch('/chat/rooms/{id}', (req) {
    final room = _find(req.params['id']);
    if (room == null) return notFound();
    final owner = req.json['owner_id'];
    if (owner is String && room.members.contains(owner)) room.owner = owner;
    final name = req.json['name'];
    if (name is String && name.trim().isNotEmpty) {
      room.name = name.trim();
      _msg(
        room,
        demoMeId,
        'Bạn đã đổi tên nhóm thành ${room.name}',
        kind: 'system',
        system: {'action': 'renamed', 'actor_id': demoMeId},
      );
      room.reads[demoMeId] = room.seq;
    }
    return ok(_detail(room));
  });
  r.patch('/chat/rooms/{id}/me', (req) {
    final room = _find(req.params['id']);
    if (room == null) return notFound();
    final body = req.json;
    if (body['pinned'] is bool) {
      room.pinnedAt = body['pinned'] == true ? demoAgo() : null;
    }
    if (body.containsKey('muted_until')) {
      room.muted = body['muted_until'] != null;
    }
    // Như API: `macdinh` và null đều lưu null.
    if (body.containsKey('background')) {
      final bg = body['background'];
      room.background = bg is String && bg != 'macdinh' ? bg : null;
    }
    return ok(_detail(room));
  });
  r.post('/chat/rooms/{id}/members', (req) {
    final room = _find(req.params['id']);
    if (room == null) return notFound();
    for (final v in (req.json['user_ids'] as List? ?? [])) {
      if (!room.members.contains('$v')) room.members.add('$v');
    }
    return ok(_detail(room));
  });
  r.delete('/chat/rooms/{id}/members/{userId}', (req) {
    final room = _find(req.params['id']);
    if (room == null) return notFound();
    room.members.remove(req.params['userId']);
    if (req.params['userId'] == demoMeId) room.left = true;
    return ok(_detail(room));
  });
  r.post('/chat/rooms/{id}/read', (req) {
    final room = _find(req.params['id']);
    if (room == null) return notFound();
    final seq = (req.json['seq'] as num? ?? 0).toInt().clamp(0, room.seq);
    final now = room.reads[demoMeId] ?? 0;
    if (seq > now) room.reads[demoMeId] = seq;
    final read = room.reads[demoMeId] ?? 0;
    return ok({
      'room_id': room.id,
      'last_read_seq': read,
      'unread': room.seq - read,
    });
  });
  r.get('/chat/rooms/{id}/messages', (req) {
    final room = _find(req.params['id']);
    if (room == null) return notFound();
    final limit = req.qInt('limit', 30).clamp(1, 50);
    final before = int.tryParse(req.q('before_seq') ?? '');
    final after = int.tryParse(req.q('after_seq') ?? '');
    final around = int.tryParse(req.q('around_seq') ?? '');
    var list = room.messages;
    bool more;
    if (around != null) {
      // Trang quanh tin [around] (tuong-tac-api §4): nửa cũ, nửa mới.
      final older = list.where((m) => (m['seq'] as int) <= around).toList();
      final newer = list.where((m) => (m['seq'] as int) > around).toList();
      final half = (limit + 1) ~/ 2;
      final a = older.skip((older.length - half).clamp(0, older.length));
      final b = newer.take(limit - a.length).toList();
      return DemoResponse(200, {
        'success': true,
        'data': [...a, ...b],
        'meta': {
          'has_more': older.length > half,
          'has_more_after': newer.length > b.length,
          'room_seq': room.seq,
        },
      });
    }
    if (after != null) {
      list = list.where((m) => (m['seq'] as int) > after).toList();
      more = list.length > limit;
      list = list.take(limit).toList();
    } else {
      if (before != null) {
        list = list.where((m) => (m['seq'] as int) < before).toList();
      }
      more = list.length > limit;
      list = list.skip((list.length - limit).clamp(0, list.length)).toList();
    }
    return DemoResponse(200, {
      'success': true,
      'data': list,
      'meta': {'has_more': more, 'room_seq': room.seq},
    });
  });
  r.post('/chat/rooms/{id}/messages', (req) {
    final room = _find(req.params['id']);
    if (room == null) return notFound();
    if (room.left) return _notMember();
    final body = req.json;
    final clientId = '${body['client_message_id'] ?? ''}';
    for (final m in room.messages) {
      if (m['client_message_id'] == clientId) return ok(m);
    }
    final text = '${body['body'] ?? ''}'.trim();
    // Nhãn dán (tuong-tac-api §1): chỉ kiểm dạng {pack, id}, không chữ.
    final stickerRaw = body['sticker'];
    final isSticker = body['kind'] == 'sticker';
    if (isSticker && (stickerRaw is! Map || text.isNotEmpty)) {
      return const DemoResponse(422, {
        'success': false,
        'message': 'Nhãn dán không hợp lệ.',
        'errors': {
          'sticker': ['Nhãn dán không hợp lệ.'],
        },
      });
    }
    Map<String, dynamic>? reply;
    final replyId = body['reply_to'];
    if (replyId != null) {
      final orig = _findMessage('$replyId');
      if (orig != null) {
        reply = {
          'id': orig['id'],
          'seq': orig['seq'],
          'sender_id': orig['sender_id'],
          'sender_name': orig['sender_name'],
          'kind': orig['kind'],
          'preview': orig['kind'] == 'sticker' ? 'Nhãn dán' : orig['body'],
        };
      }
    }
    final m = _msg(
      room,
      demoMeId,
      text,
      kind: isSticker ? 'sticker' : 'text',
      sticker: isSticker
          ? {
              'pack': '${(stickerRaw as Map)['pack']}',
              'id': '${stickerRaw['id']}',
            }
          : null,
      clientId: clientId,
      replyTo: reply,
      mentions: [for (final v in (body['mentions'] as List? ?? [])) '$v'],
    );
    room.reads[demoMeId] = room.seq;
    return created(m);
  });
  r.get('/chat/rooms/{id}/search', (req) {
    final room = _find(req.params['id']);
    if (room == null) return notFound();
    // Khớp đầu từ, KHÔNG dấu; lọc người gửi / loại (tuong-tac-api §4).
    final q = foldDiacritics(req.q('q') ?? '').trim();
    final sender = req.q('sender');
    final kind = req.q('kind');
    final before = int.tryParse(req.q('before_seq') ?? '');
    final limit = req.qInt('limit', 30).clamp(1, 50);
    if (q.length < 2 && sender == null && kind == null) {
      return const DemoResponse(200, {
        'success': true,
        'data': <Object>[],
        'meta': {'has_more': false, 'next_before_seq': null},
      });
    }
    bool words(Map<String, dynamic> m) {
      if (q.length < 2) return true;
      final w = foldDiacritics(
        m['body'] as String,
      ).split(RegExp(r'[^\p{L}\p{N}]+', unicode: true));
      return q.split(' ').every((t) => w.any((x) => x.startsWith(t)));
    }

    bool kindOk(Map<String, dynamic> m) {
      final files = (m['attachments'] as List).cast<Map>();
      return switch (kind) {
        null => true,
        'image' => files.any((f) => f['type'] == 'image'),
        'file' => files.any((f) => f['type'] != 'image'),
        'link' => RegExp(r'https?://|www\.').hasMatch(m['body'] as String),
        _ => false,
      };
    }

    final hits = [
      for (final m in room.messages.reversed)
        if (m['kind'] != 'system' &&
            m['recalled'] != true &&
            (sender == null || m['sender_id'] == sender) &&
            kindOk(m) &&
            words(m) &&
            (before == null || (m['seq'] as int) < before))
          {...m, 'snippet': m['kind'] == 'sticker' ? 'Nhãn dán' : m['body']},
    ];
    final page = hits.take(limit).toList();
    final more = hits.length > page.length;
    return DemoResponse(200, {
      'success': true,
      'data': page,
      'meta': {
        'has_more': more,
        'next_before_seq': more ? page.last['seq'] : null,
      },
    });
  });
  // Ảnh, tệp, liên kết (anh-tep-lien-ket, API #190): mỗi phần tử một tệp hoặc
  // một liên kết, mới nhất trước; trang đếm theo TIN có mục đó.
  r.get('/chat/rooms/{id}/media', (req) {
    final room = _find(req.params['id']);
    if (room == null) return notFound();
    final kind = req.q('kind') ?? 'image';
    final before = int.tryParse(req.q('before') ?? '');
    final q = (req.q('q') ?? '').trim();
    final fq = foldDiacritics(q);
    final limit = req.qInt('limit', 60).clamp(1, 100);
    final linkRe = RegExp(r'https?://[^\s]+');

    List<Map<String, dynamic>> itemsOf(Map<String, dynamic> m) {
      final base = {
        'message_id': m['id'],
        'seq': m['seq'],
        'sender': {
          'id': m['sender_id'],
          'name': m['sender_name'],
          'avatar': null,
        },
        'created_at': m['created_at'],
      };
      if (kind == 'link') {
        final urls = linkRe.allMatches(m['body'] as String).toList();
        return [
          for (var i = 0; i < urls.length; i++)
            if (q.isEmpty ||
                urls[i][0]!.toLowerCase().contains(q.toLowerCase()))
              {
                'id': '${m['id']}:$i',
                ...base,
                'attachment': null,
                'link': () {
                  final u = Uri.parse(urls[i][0]!);
                  return {
                    'url': urls[i][0],
                    'host': u.host,
                    'path': '${u.path}${u.hasQuery ? '?${u.query}' : ''}',
                    'title': null,
                  };
                }(),
              },
        ];
      }
      return [
        for (final a in (m['attachments'] as List).cast<Map<String, dynamic>>())
          if ((a['type'] == 'image' || '${a['mime']}'.startsWith('video/')) ==
              (kind == 'image'))
            if (kind == 'image' ||
                fq.isEmpty ||
                foldDiacritics('${a['name']}').contains(fq))
              {
                'id': '${m['id']}:${a['id']}',
                ...base,
                'attachment': {
                  'id': a['id'],
                  'name': a['name'],
                  'mime': a['mime'],
                  'size': a['size'],
                  'thumb_url': a['thumb_url'],
                  'url': a['expired'] == true ? null : a['url'],
                  'expired': a['expired'] == true,
                  'expires_at': null,
                  'duration_s': a['duration_s'],
                  'width': null,
                  'height': null,
                },
                'link': null,
              },
      ];
    }

    final rows = [
      for (final m in room.messages.reversed)
        if (m['kind'] != 'system' &&
            m['recalled'] != true &&
            (before == null || (m['seq'] as int) < before))
          (m, itemsOf(m)),
    ].where((r) => r.$2.isNotEmpty).toList();
    final page = rows.take(limit).toList();
    return DemoResponse(200, {
      'success': true,
      'data': [for (final r in page) ...r.$2],
      'meta': {
        'next_before': rows.length > page.length ? page.last.$1['seq'] : null,
      },
    });
  });
  r.patch('/chat/messages/{id}', (req) {
    final m = _findMessage(req.params['id']);
    if (m == null) return notFound();
    m['body'] = '${req.json['body'] ?? m['body']}';
    m['edited_at'] = demoAgo();
    return ok(m);
  });
  r.delete('/chat/messages/{id}', (req) {
    final m = _findMessage(req.params['id']);
    if (m == null) return notFound();
    m['recalled'] = true;
    m['body'] = '';
    m['attachments'] = <Object>[];
    m['sticker'] = null;
    m['recalled_at'] = demoAgo();
    return ok(m);
  });
  DemoResponse react(DemoRequest req, bool on) {
    final m = _findMessage(req.params['id']);
    if (m == null) return notFound();
    // Cảm xúc tự do (tuong-tac-api §2): 6 emoji nhanh quy về khoá cũ.
    const quick = {
      '👍': 'like',
      '❤️': 'love',
      '😂': 'haha',
      '😮': 'wow',
      '😢': 'sad',
      '😡': 'angry',
    };
    final raw = req.params['key']!;
    final key = quick[raw] ?? raw;
    final list = [
      for (final x in (m['reactions'] as List))
        Map<String, dynamic>.from(x as Map),
    ];
    for (final x in list) {
      (x['user_ids'] as List).remove(demoMeId);
    }
    if (on) {
      final hit = list.where((x) => x['key'] == key).firstOrNull;
      final kinds = list.where((x) => (x['user_ids'] as List).isNotEmpty);
      if (hit == null && kinds.length >= 12) {
        return const DemoResponse(422, {
          'success': false,
          'message': 'Tin đã đủ 12 loại cảm xúc.',
          'code': 'CHAT_REACTION_LIMIT',
        });
      }
      if (hit == null) {
        list.add(_reaction(key, [demoMeId]));
      } else {
        (hit['user_ids'] as List).add(demoMeId);
      }
    }
    for (final x in list) {
      x['count'] = (x['user_ids'] as List).length;
    }
    m['reactions'] = list.where((x) => (x['count'] as int) > 0).toList();
    return ok(m);
  }

  r.put('/chat/messages/{id}/reactions/{key}', (req) => react(req, true));
  r.delete('/chat/messages/{id}/reactions/{key}', (req) => react(req, false));
}

// ---------------------------------------------------------------------------
// Gọi thoại (Đợt 2 app). Bản demo không có socket: "máy chủ" giả phát
// `chat.call.updated` qua [demoCallEvents]; micro / WebRTC / báo hiệu giả ở
// [DemoCallAudio] / [demoCallSignal]. Kịch bản theo `?goi=` trên đường dẫn:
//   (trống)  người kia nghe sau ~3,5 s → Đang nói
//   khong    đổ chuông mãi tới khi huỷ (chụp "Đổ chuông…")
//   ban      409 busy → "Máy bận"
//   den      mở app có cuộc gọi đến từ Quốc Anh
//   tat      cờ `chat_call` tắt (không có nút gọi)
// `?mic=tat` = micro bị từ chối (tấm "Cần micro để gọi").

final demoCallEvents = StreamController<ChatCall>.broadcast();
final _calls = <String, Map<String, dynamic>>{};
var _incomingServed = false;

String get _goi => Uri.base.queryParameters['goi'] ?? '';

Map<String, dynamic> _party(String id) => {
  'id': id,
  'name': _name(id),
  'avatar': null,
};

void _callLog(
  _Room room,
  String caller,
  String status, {
  int minutesAgo = 0,
  int duration = 0,
  String? reason,
}) {
  final m = _msg(room, caller, '', minutesAgo: minutesAgo, kind: 'call');
  m['call'] = {
    'id': _id('call'),
    'status': status,
    'duration_s': duration,
    'caller_id': caller,
    'end_reason': reason,
  };
}

void _emit(Map<String, dynamic> c) {
  // Sau phản hồi REST, như sự kiện thật tới sau.
  Timer(const Duration(milliseconds: 30), () {
    final call = ChatCall.tryParse(c);
    if (call != null) demoCallEvents.add(call);
  });
}

Map<String, dynamic> _newCall(
  String roomId,
  String caller,
  String callee, {
  String? device,
}) {
  final c = <String, dynamic>{
    'id': _id('call'),
    'room_id': roomId,
    'caller_id': caller,
    'callee_id': callee,
    'caller': _party(caller),
    'callee': _party(callee),
    'status': ChatCallStatus.ringing,
    'ringing_at': null,
    'answered_at': null,
    'ended_at': null,
    'duration_s': 0,
    'end_reason': null,
    'accepted_device_id': null,
    'caller_device_id': device,
    'created_at': DateTime.now().toUtc().toIso8601String(),
  };
  _calls[c['id'] as String] = c;
  return c;
}

void _finish(Map<String, dynamic> c, String status, [String? reason]) {
  if (ChatCallStatus.isFinal('${c['status']}')) return;
  final answered = DateTime.tryParse('${c['answered_at'] ?? ''}');
  c['status'] = status;
  c['end_reason'] = reason;
  c['ended_at'] = DateTime.now().toUtc().toIso8601String();
  c['duration_s'] = answered == null
      ? 0
      : DateTime.now().difference(answered).inSeconds;
  final room = _find('${c['room_id']}');
  if (room != null) {
    _callLog(
      room,
      '${c['caller_id']}',
      status,
      duration: c['duration_s'] as int,
      reason: reason,
    );
  }
  _emit(c);
}

void registerChatCallDemo(DemoRoutes r) {
  r.get(
    '/chat/calls/ice',
    (_) => ok({
      'ice_servers': [
        {
          'urls': ['stun:stun.cloudflare.com:3478'],
        },
      ],
      'ttl': 7200,
    }),
  );
  r.get('/chat/calls/active', (_) {
    _seed();
    if (_goi == 'den' && !_incomingServed) {
      _incomingServed = true;
      return ok(_newCall('chat-room-quoc', _quoc, demoMeId));
    }
    for (final c in _calls.values) {
      if (!ChatCallStatus.isFinal('${c['status']}')) return ok(c);
    }
    return ok(null);
  });
  r.post('/chat/calls', (req) {
    final room = _find('${req.json['room_id'] ?? ''}');
    if (room == null) return notFound();
    if (room.type != 'direct') {
      return const DemoResponse(422, {
        'success': false,
        'message': 'Chỉ gọi được trong trò chuyện 1-1.',
        'code': 'not_direct',
      });
    }
    final peer = room.members.firstWhere((m) => m != demoMeId);
    final c = _newCall(
      room.id,
      demoMeId,
      peer,
      device: '${req.json['device_id'] ?? ''}',
    );
    if (_goi == 'ban') {
      _finish(c, ChatCallStatus.busy, 'busy');
      return const DemoResponse(409, {
        'success': false,
        'message': 'Người nhận đang bận.',
        'code': 'busy',
      });
    }
    Timer(const Duration(milliseconds: 1200), () {
      if (c['status'] != ChatCallStatus.ringing) return;
      c['ringing_at'] = DateTime.now().toUtc().toIso8601String();
      _emit(c);
    });
    if (_goi != 'khong') {
      Timer(const Duration(milliseconds: 3500), () {
        if (c['status'] != ChatCallStatus.ringing) return;
        c['status'] = ChatCallStatus.active;
        c['answered_at'] = DateTime.now().toUtc().toIso8601String();
        c['accepted_device_id'] = 'demo-peer';
        _emit(c);
      });
    }
    return created(c);
  });
  Map<String, dynamic>? call(DemoRequest req) => _calls[req.params['id']];
  r.post('/chat/calls/{id}/ringing', (req) {
    final c = call(req);
    if (c == null) return notFound();
    c['ringing_at'] ??= DateTime.now().toUtc().toIso8601String();
    return ok(c);
  });
  r.post('/chat/calls/{id}/accept', (req) {
    final c = call(req);
    if (c == null) return notFound();
    c['status'] = ChatCallStatus.active;
    c['answered_at'] = DateTime.now().toUtc().toIso8601String();
    c['accepted_device_id'] = '${req.json['device_id'] ?? ''}';
    _emit(c);
    return ok(c);
  });
  r.post('/chat/calls/{id}/reject', (req) {
    final c = call(req);
    if (c == null) return notFound();
    _finish(c, ChatCallStatus.rejected, 'rejected');
    return ok(c);
  });
  r.post('/chat/calls/{id}/cancel', (req) {
    final c = call(req);
    if (c == null) return notFound();
    _finish(c, ChatCallStatus.cancelled, 'cancelled');
    return ok(c);
  });
  r.post('/chat/calls/{id}/end', (req) {
    final c = call(req);
    if (c == null) return notFound();
    final reason = '${req.json['reason'] ?? 'hangup'}';
    _finish(
      c,
      reason == 'failed' ? ChatCallStatus.failed : ChatCallStatus.ended,
      reason,
    );
    return ok(c);
  });
  r.post('/chat/calls/{id}/heartbeat', (_) => noContent);
}

/// Báo hiệu giả: offer của máy này được "trả lời" sau 0,3 s; cuộc đến thì
/// "máy kia" gửi offer ngay khi vào kênh.
CallSignal demoCallSignal(
  String callId,
  void Function(String name, Map<String, dynamic> data) onSignal,
) {
  final c = _calls[callId];
  final s = _DemoSignal(onSignal);
  if (c != null && c['caller_id'] != demoMeId) {
    Timer(const Duration(milliseconds: 400), () {
      s.deliver('offer', {'sdp': 'demo-offer', 'from_device': 'demo-peer'});
    });
  }
  return s;
}

class _DemoSignal implements CallSignal {
  _DemoSignal(this._onSignal);

  final void Function(String name, Map<String, dynamic> data) _onSignal;
  bool _left = false;

  void deliver(String name, Map<String, dynamic> data) {
    if (!_left) _onSignal(name, data);
  }

  @override
  void send(String name, Map<String, dynamic> data) {
    if (name != 'offer' && name != 'restart') return;
    Timer(const Duration(milliseconds: 300), () {
      deliver('answer', {'sdp': 'demo-answer', 'from_device': 'demo-peer'});
    });
  }

  @override
  void leave() => _left = true;
}

/// Micro + WebRTC giả: không chạm plugin; nối "được" ngay khi có mô tả xa.
class DemoCallAudio implements CallAudio {
  const DemoCallAudio();

  @override
  Future<bool> requestMicPermission() async =>
      Uri.base.queryParameters['mic'] != 'tat';

  @override
  Future<CallMic> openMic() async => _DemoMic();

  @override
  CallPeer createPeer(List<ChatIceServer> iceServers) => _DemoPeer();

  @override
  Future<void> setSpeaker(bool on) async {}

  @override
  Future<void> openSettings() async {}
}

class _DemoMic implements CallMic {
  @override
  void setEnabled(bool enabled) {}

  @override
  Future<void> dispose() async {}
}

class _DemoPeer implements CallPeer {
  void Function(PeerLinkState)? _link;
  bool _remote = false;

  @override
  set onIceCandidate(void Function(Map<String, dynamic>)? cb) {}

  @override
  set onLinkState(void Function(PeerLinkState)? cb) => _link = cb;

  @override
  Future<void> addMic(CallMic mic) async {}

  @override
  Future<String> createOffer({bool iceRestart = false}) async => 'demo-offer';

  @override
  Future<String> createAnswer() async => 'demo-answer';

  @override
  Future<void> setRemote(String type, String sdp) async {
    _remote = true;
    Timer(const Duration(milliseconds: 300), () {
      _link?.call(PeerLinkState.connected);
    });
  }

  @override
  bool get hasRemote => _remote;

  @override
  Future<void> addIceCandidate(Map<String, dynamic> candidate) async {}

  @override
  Future<void> close() async => _link = null;
}

/// Bản demo không kêu.
class DemoCallRinger implements CallRinger {
  const DemoCallRinger();

  @override
  void start(CallRing kind) {}

  @override
  void stop() {}
}
