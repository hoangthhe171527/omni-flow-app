import '../demo_backend.dart';
import '../demo_seed.dart';

/// Góp ý và báo lỗi (`08-GOP-Y.md` §2) cho bản demo: danh sách lọc trạng thái
/// / ưu tiên / `q` / `mine`, chi tiết có tiến độ + trao đổi (có dòng trợ lý
/// AI qua MCP), các bước Nhận việc → Đã sửa → Đã kiểm tra / Mở lại, trả lời,
/// gửi mới (ảnh tải sau). Người dùng demo là quản lý (`feedback.manage`).
void registerFeedbackDemo(DemoRoutes r) {
  final store = _FeedbackStore();

  r.get('/feedback', (req) {
    final status = req.q('status');
    final priority = req.q('priority');
    final q = (req.q('q') ?? '').toLowerCase().replaceAll('#', '');
    final mine = req.q('mine') == '1';
    final app = req.q('app');
    final item = req.q('item');
    final rows = [
      for (final t in store.tickets)
        if ((status == null || t.status == status) &&
            (priority == null || t.priority == priority) &&
            (!mine || t.reporter.id == demoMeId) &&
            (app == null || (app == 'other' ? t.app == null : t.app == app)) &&
            (item == null || app == 'other' || t.item == item) &&
            (q.isEmpty ||
                t.title.toLowerCase().contains(q) ||
                '${t.screen['label'] ?? ''}'.toLowerCase().contains(q) ||
                '${t.screen['record'] ?? ''}'.toLowerCase().contains(q) ||
                '${t.number}' == q))
          t,
    ]..sort((a, b) => b.lastActivity.compareTo(a.lastActivity));
    final perPage = req.qInt('per_page', 20).clamp(1, 100);
    final page = req.qInt('page', 1).clamp(1, 1000);
    final total = rows.length;
    final lastPage = total == 0 ? 1 : ((total - 1) ~/ perPage) + 1;
    final start = (page - 1) * perPage;
    final slice = start >= total
        ? const <_Ticket>[]
        : rows.sublist(start, (start + perPage).clamp(0, total));
    return DemoResponse(200, {
      'success': true,
      'data': [for (final t in slice) t.summary()],
      'meta': {
        'total': total,
        'page': page,
        'per_page': perPage,
        'last_page': lastPage,
        'counts': store.counts(),
        'statuses': [
          for (final s in _statuses.entries) {'key': s.key, 'label': s.value},
        ],
        'priorities': _priorityMeta,
        'can_manage': true,
        'screen_counts': store.screenCounts(),
      },
    });
  });

  r.get('/feedback/{id}', (req) {
    final t = store.find(req.params['id']);
    return t == null ? notFound('Không tìm thấy góp ý.') : _detail(t);
  });

  r.post('/feedback', (req) {
    final b = req.json;
    final title = '${b['title'] ?? ''}'.trim();
    if (title.isEmpty) {
      return DemoResponse(422, {
        'success': false,
        'message': 'Nhập tiêu đề.',
        'errors': {
          'title': ['Nhập tiêu đề.'],
        },
      });
    }
    final screen = b['screen'] is Map ? b['screen'] as Map : const {};
    final t = store.add(
      title: title,
      description: b['description'] as String?,
      screen: Map<String, dynamic>.from(screen),
      priority: (b['priority'] as String?) ?? 'binh_thuong',
      context: b['context'] is Map
          ? Map<String, dynamic>.from(b['context'] as Map)
          : const {},
    );
    return _detail(t, status: 201);
  });

  r.put('/feedback/{id}', (req) {
    final t = store.find(req.params['id']);
    if (t == null) return notFound('Không tìm thấy góp ý.');
    final b = req.json;
    if (b['title'] case final String v) t.title = v;
    if (b.containsKey('description')) {
      t.description = b['description'] as String?;
    }
    if (b.containsKey('screen')) {
      t.screen = b['screen'] is Map
          ? Map<String, dynamic>.from(b['screen'] as Map)
          : const {};
    }
    if (b['priority'] case final String p) t.priority = p;
    t.touch();
    return _detail(t);
  });

  r.post('/feedback/{id}/status', (req) {
    final t = store.find(req.params['id']);
    if (t == null) return notFound('Không tìm thấy góp ý.');
    final to = '${req.json['status']}';
    final ok =
        (to == 'dang_lam' && t.status == 'moi') ||
        (to == 'da_sua' && t.status == 'dang_lam');
    if (!ok) return unprocessable('Góp ý vừa đổi trạng thái, tải lại để xem.');
    t.move(
      to,
      by: _me,
      body: req.json['comment'] as String?,
      pr: req.json['pr_url'] as String?,
    );
    if (to == 'dang_lam') t.handler = _me;
    return _detail(t);
  });

  r.post('/feedback/{id}/verify', (req) {
    final t = store.find(req.params['id']);
    if (t == null) return notFound('Không tìm thấy góp ý.');
    if (t.status != 'da_sua') {
      return unprocessable('Chỉ kiểm tra góp ý Đã sửa.');
    }
    t.move('da_kiem_tra', by: _me, body: req.json['comment'] as String?);
    return _detail(t);
  });

  r.post('/feedback/{id}/reopen', (req) {
    final t = store.find(req.params['id']);
    if (t == null) return notFound('Không tìm thấy góp ý.');
    if (t.status != 'da_sua' && t.status != 'da_kiem_tra') {
      return unprocessable('Chỉ mở lại góp ý Đã sửa hoặc Đã kiểm tra.');
    }
    t.reopened++;
    t.move('dang_lam', by: _me, body: req.json['comment'] as String?);
    return _detail(t);
  });

  r.post('/feedback/{id}/comments', (req) {
    final t = store.find(req.params['id']);
    if (t == null) return notFound('Không tìm thấy góp ý.');
    final c = t.reply(_me, '${req.json['body'] ?? ''}'.trim());
    return created(c.toJson());
  });

  r.post('/feedback/{id}/attachments', (req) {
    final t = store.find(req.params['id']);
    if (t == null) return notFound('Không tìm thấy góp ý.');
    t.attachments++;
    t.touch();
    return _detail(t, status: 201);
  });
}

const _statuses = {
  'moi': 'Mới',
  'dang_lam': 'Đang làm',
  'da_sua': 'Đã sửa',
  'da_kiem_tra': 'Đã kiểm tra',
};

const _priorities = {
  'gap': 'Gấp',
  'binh_thuong': 'Bình thường',
  'thap': 'Thấp',
};

final _priorityMeta = [
  for (final p in _priorities.entries) {'key': p.key, 'label': p.value},
];

final _me = demoPeople[0];
final _minhAnh = demoPeople[1];
final _quocBao = demoPeople[2];
final _thuHa = demoPeople[3];
final _long = demoPeople[4];

DemoResponse _detail(_Ticket t, {int status = 200}) => DemoResponse(status, {
  'success': true,
  'data': t.detail(),
  'meta': {'priorities': _priorityMeta},
});

class _Comment {
  _Comment({
    required this.id,
    required this.author,
    required this.at,
    this.body,
    this.kind = 'comment',
    this.from,
    this.to,
    this.agent = false,
    this.pr,
  });

  final String id;
  final DemoPerson author;
  final DateTime at;
  final String? body;
  final String kind;
  final String? from;
  final String? to;
  final bool agent;
  final String? pr;

  Map<String, dynamic> toJson() => {
    'id': id,
    'kind': kind,
    'body': body,
    'from_status': from,
    'to_status': to,
    'author': {'user_id': author.id, 'name': author.name},
    'actor_kind': agent ? 'agent' : 'user',
    'pr_url': pr,
    'attachments': const [],
    'created_at': at.toUtc().toIso8601String(),
  };
}

class _Ticket {
  _Ticket({
    required this.id,
    required this.number,
    required this.title,
    required this.screen,
    required this.priority,
    required this.status,
    required this.reporter,
    required this.createdAt,
    this.description,
    this.attachments = 0,
    this.context = const {'client': 'web', 'version': 'f3ab2d3'},
  }) : lastActivity = createdAt;

  final String id;
  final int number;
  String title;

  /// `{kind, app, item, label, url, record}` (API #299); phiếu cũ chỉ nhãn.
  Map<String, dynamic> screen;
  String priority;
  String status;
  final DemoPerson reporter;
  final DateTime createdAt;
  String? description;
  DemoPerson? handler;
  int attachments;
  int reopened = 0;
  final Map<String, dynamic> context;
  DateTime lastActivity;
  final comments = <_Comment>[];
  final stamps = <String, (DateTime, DemoPerson, bool)>{};

  /// Ứng dụng / màn để lọc (như API: kind `other` / không kind = không app).
  String? get app =>
      screen['kind'] == 'other' ? null : screen['app'] as String?;
  String? get item =>
      screen['kind'] == 'item' ? screen['item'] as String? : null;

  void touch() => lastActivity = DateTime.now();

  void move(
    String to, {
    required DemoPerson by,
    String? body,
    String? pr,
    bool agent = false,
    DateTime? at,
  }) {
    final when = at ?? DateTime.now();
    comments.add(
      _Comment(
        id: '$id-c${comments.length + 1}',
        author: by,
        at: when,
        kind: 'status',
        from: status,
        to: to,
        body: (body ?? '').trim().isEmpty ? null : body!.trim(),
        agent: agent,
        pr: pr,
      ),
    );
    status = to;
    stamps[to] = (when, by, agent);
    lastActivity = when;
  }

  _Comment reply(
    DemoPerson by,
    String body, {
    bool agent = false,
    String? pr,
    DateTime? at,
  }) {
    final c = _Comment(
      id: '$id-c${comments.length + 1}',
      author: by,
      at: at ?? DateTime.now(),
      body: body,
      agent: agent,
      pr: pr,
    );
    comments.add(c);
    lastActivity = c.at;
    return c;
  }

  int get _commentCount =>
      comments.where((c) => (c.body ?? '').isNotEmpty).length;

  Map<String, dynamic> summary() => {
    'id': id,
    'number': number,
    'title': title,
    'screen': screen.isEmpty ? null : screen,
    'priority': priority,
    'priority_label': _priorities[priority] ?? priority,
    'status': status,
    'status_label': _statuses[status],
    'reporter': {'user_id': reporter.id, 'name': reporter.name},
    'comment_count': _commentCount,
    'attachment_count': attachments,
    'agent_touched': comments.any((c) => c.agent),
    'created_at': createdAt.toUtc().toIso8601String(),
    'updated_at': lastActivity.toUtc().toIso8601String(),
    'last_activity_at': lastActivity.toUtc().toIso8601String(),
  };

  Map<String, dynamic> detail() {
    final order = _statuses.keys.toList();
    final at = order.indexOf(status);
    final mine = reporter.id == demoMeId;
    return {
      ...summary(),
      'description': description,
      'context': context,
      'handler': handler == null
          ? null
          : {'user_id': handler!.id, 'name': handler!.name},
      'attachments': [
        for (var i = 0; i < attachments; i++)
          {
            'id': '$id-a$i',
            'name': 'man-hinh-${i + 1}.png',
            // Ảnh mẫu không có thật trong demo: khung xám + icon.
            'url': '',
            'type': 'image',
            'size': 120000,
          },
      ],
      'timeline': [
        for (final (i, s) in order.indexed)
          {
            'status': s,
            'label': _statuses[s],
            'state': i < at || (i == at && s == 'da_kiem_tra')
                ? 'done'
                : i == at
                ? 'current'
                : 'todo',
            'at': i <= at
                ? (i == 0 ? createdAt : stamps[s]?.$1)
                      ?.toUtc()
                      .toIso8601String()
                : null,
            'by': i <= at
                ? (i == 0
                      ? {
                          'user_id': reporter.id,
                          'name': reporter.name,
                          'kind': 'user',
                        }
                      : stamps[s] == null
                      ? null
                      : {
                          'user_id': stamps[s]!.$2.id,
                          'name': stamps[s]!.$2.name,
                          'kind': stamps[s]!.$3 ? 'agent' : 'user',
                        })
                : null,
          },
      ],
      'reopened_count': reopened,
      'can': {
        'edit': mine && status == 'moi',
        'change_priority': true,
        'start': status == 'moi',
        'fix': status == 'dang_lam',
        'verify': status == 'da_sua' && mine,
        'reopen': (status == 'da_sua' || status == 'da_kiem_tra') && mine,
        'comment': true,
        'attach_pr': true,
      },
      'comments': [for (final c in comments) c.toJson()],
      'comments_total': comments.length,
    };
  }
}

class _FeedbackStore {
  _FeedbackStore() {
    final now = DateTime.now();
    DateTime ago({int days = 0, int hours = 0, int minutes = 0}) =>
        now.subtract(Duration(days: days, hours: hours, minutes: minutes));

    // #27: người báo Minh Anh, giao trợ lý AI sửa (artifact › Người xử lý).
    final t27 = _Ticket(
      id: 'fb-27',
      number: 27,
      title: 'Bảng lô không thấy cột giá bên phải',
      screen: _item(
        'import',
        'nk_lots',
        'Nhập khẩu › Lô hàng',
        record: 'NK2611-07',
      ),
      priority: 'gap',
      status: 'moi',
      reporter: _minhAnh,
      createdAt: ago(hours: 3),
      description:
          'Bảng chỉ thấy tới cột Giá Invoice. Cuộn hết 92 dòng mới có thanh '
          'cuộn ngang.',
      attachments: 2,
      context: const {
        'client': 'web',
        'version': 'f3ab2d3',
        'platform': 'Chrome 131',
        'viewport': '1440x900',
      },
    );
    t27.reply(
      _me,
      'Giao trợ lý AI sửa, ưu tiên Gấp.',
      at: ago(hours: 2, minutes: 10),
    );
    t27.move(
      'dang_lam',
      by: _me,
      agent: true,
      body: 'Đã nhận, đang sửa bảng dùng chung.',
      at: ago(hours: 2),
    );
    t27.handler = _me;

    // #26: chính người dùng demo báo, trợ lý AI đã sửa có PR (artifact ›
    // Người báo: Mở lại | Đã kiểm tra).
    final t26 = _Ticket(
      id: 'fb-26',
      number: 26,
      title: 'Nút Lưu bị che khi mở bàn phím',
      screen: _item('stock', 'kho_in', 'Kho › Nhập kho'),
      priority: 'binh_thuong',
      status: 'moi',
      reporter: _me,
      createdAt: ago(days: 1, hours: 5),
      description: 'Màn Nhận hàng, gõ số lượng thì bàn phím che nút Lưu.',
      attachments: 1,
      context: const {
        'client': 'app',
        'version': '0.1.13',
        'platform': 'iOS',
        'viewport': '390x844',
      },
    );
    t26.move('dang_lam', by: _quocBao, at: ago(days: 1, hours: 2));
    t26.handler = _quocBao;
    t26.move(
      'da_sua',
      by: _quocBao,
      agent: true,
      body: 'Đã sửa: khay đáy nâng theo bàn phím.',
      pr: 'https://github.com/viomni/omni-flow-app/pull/123',
      at: ago(hours: 1),
    );

    tickets.addAll([
      t27,
      _Ticket(
        id: 'fb-25',
        number: 25,
        title: 'Đơn chưa cọc vẫn bắt chọn Giữ đến',
        screen: const {'kind': 'app', 'app': 'sales', 'label': 'Bán hàng'},
        priority: 'binh_thuong',
        status: 'moi',
        reporter: _quocBao,
        createdAt: ago(hours: 4),
      ),
      _Ticket(
        id: 'fb-24',
        number: 24,
        title: 'In phiếu giao bị lệch lề trên máy Canon',
        screen: _item(
          'stock',
          'inventory_delivered',
          'Kho › Hàng đã giao',
          record: 'PG-2612-031',
        ),
        priority: 'gap',
        status: 'moi',
        reporter: _thuHa,
        createdAt: ago(hours: 5),
      ),
      t26,
      _Ticket(
        id: 'fb-23',
        number: 23,
        title: 'Thêm lọc theo kho ở Tra cứu kho',
        screen: _item('sales', 'sales_stock', 'Bán hàng › Tra cứu kho'),
        priority: 'thap',
        status: 'moi',
        reporter: _long,
        createdAt: ago(days: 2),
      ),
      _Ticket(
        id: 'fb-22',
        number: 22,
        title: 'Ảnh gửi trong Hộp thư tải chậm trên app',
        // Phiếu cũ: chỉ nhãn, không gắn menu.
        screen: const {'label': 'App › Hộp thư'},
        priority: 'binh_thuong',
        status: 'moi',
        reporter: _minhAnh,
        createdAt: ago(days: 2, hours: 4),
      ),
      _Ticket(
        id: 'fb-21',
        number: 21,
        title: 'Xuất Excel tồn kho thiếu cột Serial',
        screen: _item('stock', 'kho_stock', 'Kho › Tồn kho'),
        priority: 'binh_thuong',
        status: 'moi',
        reporter: _thuHa,
        createdAt: ago(days: 6),
      ),
    ]);
    final t21 = tickets.last;
    t21.move('dang_lam', by: _me, at: ago(days: 5));
    t21.move('da_sua', by: _me, at: ago(days: 4));
    t21.move('da_kiem_tra', by: _thuHa, at: ago(days: 3));
    _next = 28;
  }

  final tickets = <_Ticket>[];
  int _next = 1;

  /// `meta.screen_counts`: số góp ý theo ứng dụng / màn / không ứng dụng.
  Map<String, dynamic> screenCounts() {
    final apps = <String, int>{};
    final items = <String, int>{};
    var other = 0;
    for (final t in tickets) {
      final app = t.app;
      if (app == null) {
        other++;
        continue;
      }
      apps[app] = (apps[app] ?? 0) + 1;
      if (t.item case final i?) items[i] = (items[i] ?? 0) + 1;
    }
    return {'apps': apps, 'items': items, 'other': other};
  }

  _Ticket? find(String? id) {
    for (final t in tickets) {
      if (t.id == id) return t;
    }
    return null;
  }

  Map<String, int> counts() => {
    'all': tickets.length,
    for (final s in _statuses.keys)
      s: tickets.where((t) => t.status == s).length,
    'mine': tickets.where((t) => t.reporter.id == demoMeId).length,
  };

  _Ticket add({
    required String title,
    String? description,
    required Map<String, dynamic> screen,
    required String priority,
    Map<String, dynamic> context = const {},
  }) {
    final n = _next++;
    final t = _Ticket(
      id: 'fb-$n',
      number: n,
      title: title,
      screen: screen,
      priority: _priorities.containsKey(priority) ? priority : 'binh_thuong',
      status: 'moi',
      reporter: _me,
      createdAt: DateTime.now(),
      description: description,
      context: context,
    );
    tickets.insert(0, t);
    return t;
  }
}

Map<String, dynamic> _item(
  String app,
  String item,
  String label, {
  String? record,
}) => {
  'kind': 'item',
  'app': app,
  'item': item,
  'label': label,
  'url': null,
  'record': record,
};
