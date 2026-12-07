import '../../core/utils/formatters.dart';
import '../demo_backend.dart';
import '../demo_seed.dart';
import 'kho_demo.dart'
    show demoKhoEpReopened, demoKhoEpStarted, demoKhoUnitSummary;

/// Dữ liệu mẫu Tân trang đàn điện (VIEC-3, `/tasks/ep*` của
/// `EpRefurbController`): danh sách mở + đã duyệt tháng này, số đếm (tách
/// Lỗi / Không thấy như API), KPI đội, cây cho "Tạo việc", đánh dấu, duyệt /
/// xác nhận cờ, mở lại, khách báo lỗi. Ghi chỉ sống trong RAM.
///
/// Đăng ký TRƯỚC Kho và Công việc: `/tasks/ep` phải khớp trước
/// `/tasks/{id}` của Công việc; `from-units` / `reopen` của Kho chuyển về đây
/// (Kho vẫn thấy cây "đang tân trang" qua [demoKhoEpStarted]).
void registerEpDemo(DemoRoutes r) => (_current = _EpDemo()).register(r);

_EpDemo? _current;

/// Hook cho `/tasks/{id}` của Công việc: việc Đàn điện thì trả ở đây.
DemoResponse? epDemoTaskGet(String? id) => _current?._get(id);
DemoResponse? epDemoTaskPut(String? id, Map<String, dynamic> body) =>
    _current?._put(id, body);
DemoResponse? epDemoTaskDelete(String? id) => _current?._delete(id);
DemoResponse? epDemoTaskRestore(String? id) => _current?._restore(id);
DemoResponse? epDemoTaskAttach(String? id) => _current?._attach(id);

final _me = demoPeople[0];
final _tuan = demoPeople[2];
final _ha = demoPeople[3];

String _now() => DateTime.now().toUtc().toIso8601String();

String _ymd(int offset) {
  final d = VnTime.today().add(Duration(days: offset));
  return '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';
}

/// Mốc ISO cách hôm nay [days] ngày (giữa trưa giờ VN).
String _ago(int days) =>
    DateTime.now().toUtc().subtract(Duration(days: days)).toIso8601String();

const _marks = ['todo', 'ready', 'error', 'missing'];
const _requests = ['dung', 'k2', 'kall'];

class _EpDemo {
  int _seq = 100;

  late final List<Map<String, dynamic>> _rows = [
    _row(
      't-ku-7',
      unit: _unit('ku-7', 'KAWAI', 'CA48A', 'K880102', lot: 'PM-0118'),
      mark: 'error',
      markBy: _tuan.id,
      markAt: _ago(1),
      note: 'Mất tiếng phím La#5, đã thay mạch chưa hết.',
      order: 1000,
    ),
    _row(
      'ep-2',
      unit: _unit(
        'u-hp704',
        'ROLAND',
        'HP704',
        'R2230981',
        lot: 'NK-0631',
        customer: 'Lê Thu Hà',
        customerId: 'cus-ha',
      ),
      request: 'k2',
      mark: 'ready',
      markBy: _tuan.id,
      markAt: _ago(0),
      note: 'Thiếu ghế, đã báo kho.',
      due: _ymd(0),
      photos: 2,
      epOrder: const {'id': 'o-156', 'code': 'DH-2026-0156'},
      order: 2000,
    ),
    _row(
      'ep-3',
      unit: _unit(
        'u-cn29',
        'KAWAI',
        'CN29',
        'K771203',
        lot: 'NK-0631',
        customer: 'Phạm Minh Đức',
        customerId: 'cus-duc',
      ),
      mark: 'ready',
      markBy: _ha.id,
      markAt: _ago(1),
      photos: 1,
      order: 3000,
    ),
    _row(
      'ep-4',
      unit: _unit('u-clp645', 'YAMAHA', 'CLP-645', 'J334512', lot: 'NK-0629'),
      mark: 'ready',
      markBy: _tuan.id,
      markAt: _ago(2),
      order: 4000,
    ),
    _row(
      'ep-5',
      unit: _unit(
        'u-ap470',
        'CASIO',
        'AP-470',
        'AP47010',
        lot: 'NK-0629',
        customer: 'Trường Mầm non Hoa Sen',
        customerId: 'cus-hs',
      ),
      request: 'kall',
      mark: 'ready',
      markBy: _ha.id,
      markAt: _ago(1),
      photos: 3,
      due: _ymd(4),
      epOrder: const {'id': 'o-151', 'code': 'DH-2026-0151'},
      order: 5000,
    ),
    _row(
      'ep-6',
      unit: _unit('u-lp380', 'KORG', 'LP-380', '1029384', lot: 'NK43827'),
      mark: 'missing',
      markBy: _tuan.id,
      markAt: _ago(1),
      note: 'Không thấy ở kho Q7, đã hỏi thủ kho.',
      order: 6000,
    ),
    _row(
      'ep-7',
      unit: _unit(
        'u-f701',
        'ROLAND',
        'F701',
        'Z1120034',
        lot: 'NK-0631',
        customer: 'Lê Thu Hà',
        customerId: 'cus-ha',
      ),
      due: _ymd(2),
      epOrder: const {'id': 'o-156', 'code': 'DH-2026-0156'},
      order: 7000,
    ),
    _row(
      'ep-8',
      unit: _unit('u-es120', 'KAWAI', 'ES120', 'E550912', lot: 'NK-0629'),
      order: 8000,
    ),
    _row(
      'ep-9',
      unit: _unit('u-p145', 'YAMAHA', 'P-145', 'P145778', lot: 'NK-0629'),
      mark: 'error',
      markBy: _ha.id,
      markAt: _ago(3),
      note: 'Rè loa phải khi vặn to.',
      flag: {'st': 'error', 'by': _me.id, 'at': _ago(2)},
      order: 9000,
    ),
    // Đã duyệt trong tháng.
    _row(
      't-ku-9',
      unit: _unit('ku-9', 'YAMAHA', 'CLP-635', 'CLP635-9', lot: 'TH-0009'),
      mark: 'ready',
      markBy: _tuan.id,
      markAt: _ago(4),
      photos: 2,
      done: true,
      confirmedAt: _ago(3),
      order: 10000,
    ),
    _row(
      'ep-11',
      unit: _unit(
        'u-p525',
        'YAMAHA',
        'P-525',
        'BCZK01234',
        lot: 'NK-0625',
        customer: 'Nguyễn Văn Nam',
        customerId: 'cus-nam',
      ),
      mark: 'ready',
      markBy: _ha.id,
      markAt: _ago(6),
      photos: 3,
      done: true,
      confirmedAt: _ago(5),
      order: 11000,
    ),
    _row(
      'ep-12',
      unit: _unit(
        'u-rd88',
        'ROLAND',
        'RD-88',
        'RD88301',
        lot: 'NK-0625',
        customer: 'Trần Văn An',
        customerId: 'cus-an',
        place: 'delivered',
      ),
      mark: 'ready',
      markBy: _tuan.id,
      markAt: _ago(7),
      photos: 1,
      done: true,
      confirmedAt: _ago(6),
      order: 12000,
    ),
  ];

  final _trash = <Map<String, dynamic>>[];

  /// Cây đàn điện trong kho cho "Tạo việc" (`/tasks/ep/candidates`).
  late final List<Map<String, dynamic>> _cands = [
    _cand(
      'u-hp704',
      'ROLAND',
      'HP704',
      'R2230981',
      'NK-0631',
      order: ('o-156', 'DH-2026-0156', 'Lê Thu Hà', _ymd(0)),
      req: 'k2',
    ),
    _cand(
      'u-ca48b',
      'KAWAI',
      'CA48A',
      'K880119',
      'NK-0631',
      order: ('o-156', 'DH-2026-0156', 'Lê Thu Hà', _ymd(1)),
    ),
    _cand(
      'u-f701',
      'ROLAND',
      'F701',
      'Z1120034',
      'NK-0631',
      order: ('o-156', 'DH-2026-0156', 'Lê Thu Hà', _ymd(2)),
    ),
    _cand(
      'u-ap550',
      'CASIO',
      'AP-550',
      '7710299',
      'NK-0629',
      order: ('o-151', 'DH-2026-0151', 'Trường Mầm non Hoa Sen', _ymd(4)),
      req: 'kall',
    ),
    _cand('ku-8', 'CASIO', 'AP-470', 'AP470-55', 'NL-0004'),
    _cand('ku-10', 'ROLAND', 'FP-30X', null, 'EP 61'),
    _cand('u-p525', 'YAMAHA', 'P-525', 'BCZK01234', 'NK-0625'),
    _cand('u-dgx', 'YAMAHA', 'DGX-670', 'DGX55102', 'NK-0631'),
  ];

  /// Lịch sử `ep_*` theo việc (mới nhất cuối, như `activity` của API).
  final _activity = <String, List<Map<String, dynamic>>>{};

  Map<String, dynamic> _unit(
    String id,
    String maker,
    String model,
    String? serial, {
    String? lot,
    String? customer,
    String? customerId,
    String place = 'in_stock',
  }) => {
    'id': id,
    'maker': maker,
    'model': model,
    'serial': serial,
    'lot_code': lot,
    'customer_name': customer,
    'customer_id': customerId,
    'place': place,
    'category': 'Đàn điện',
  };

  Map<String, dynamic> _cand(
    String id,
    String maker,
    String model,
    String? serial,
    String lot, {
    (String, String, String, String)? order,
    String? req,
  }) => {
    'id': id,
    'maker': maker,
    'model': model,
    'serial': serial,
    'category': 'Đàn điện',
    'lot_code': lot,
    'sale': order == null ? 'available' : 'sold',
    'customer_name': order?.$3,
    'order': order == null
        ? null
        : {
            'id': order.$1,
            'code': order.$2,
            'status': 'confirmed',
            'open': true,
            'customer_name': order.$3,
            'deliver_on': order.$4,
          },
    'ep_request': req,
  };

  Map<String, dynamic> _row(
    String id, {
    required Map<String, dynamic> unit,
    String request = 'dung',
    String mark = 'todo',
    String? markBy,
    String? markAt,
    String note = '',
    String? due,
    int photos = 0,
    Map<String, String>? epOrder,
    Map<String, dynamic>? flag,
    bool done = false,
    String? confirmedAt,
    required double order,
  }) => {
    'id': id,
    'title': 'Tân trang ${unit['model']}',
    'status': done ? 'done' : (mark == 'ready' ? 'doing' : 'todo'),
    'due_date': due,
    'order': order,
    'unit': unit,
    'ep': {
      'request': request,
      'mark': {'st': mark, 'by': markBy, 'at': markAt},
      'note': note,
      'reopen_count': 0,
      'confirmed': done ? {'by': _me.id, 'at': confirmedAt ?? _now()} : null,
      'flag_confirmed': flag,
    },
    '_order': epOrder,
    'photo_count': photos,
    'created_at': _ago(10),
  };

  Map<String, dynamic>? _find(String? id) =>
      _rows.where((x) => x['id'] == id).firstOrNull;

  Map<String, dynamic> _ep(Map<String, dynamic> t) =>
      (t['ep'] as Map).cast<String, dynamic>();

  String _markOf(Map<String, dynamic> t) =>
      '${((_ep(t)['mark'] as Map?) ?? const {})['st'] ?? 'todo'}';

  bool _isDone(Map<String, dynamic> t) => t['status'] == 'done';

  bool _flagged(Map<String, dynamic> t) {
    final m = _markOf(t);
    return m == 'error' || m == 'missing';
  }

  bool _checked(Map<String, dynamic> t) {
    final f = _ep(t)['flag_confirmed'];
    return _flagged(t) && f is Map && f['st'] == _markOf(t);
  }

  String _name(String? id) =>
      demoPeople.where((p) => p.id == id).firstOrNull?.name ?? 'Ai đó';

  void _log(Map<String, dynamic> t, String type, {String? to}) {
    (_activity[t['id'] as String] ??= []).add({
      'id': demoNewId(),
      'type': type,
      'user_id': _me.id,
      'user_name': _me.name,
      'to': to,
      'created_at': _now(),
    });
  }

  /// Một dòng như `GET /tasks/ep` (TaskPresenter + `ep_order` + `photo_count`).
  Map<String, dynamic> _present(Map<String, dynamic> t) {
    final ep = _ep(t);
    final ids = {
      (ep['mark'] as Map?)?['by'],
      (ep['confirmed'] as Map?)?['by'],
      (ep['flag_confirmed'] as Map?)?['by'],
    }.whereType<String>();
    final o = t['_order'] as Map?;
    Map<String, dynamic>? epOrder;
    if (o != null) {
      final same = _rows.where((x) => (x['_order'] as Map?)?['id'] == o['id']);
      epOrder = {
        'id': o['id'],
        'code': o['code'],
        'ready': same.where((x) => _isDone(x) || _markOf(x) == 'ready').length,
        'total': same.length,
      };
    }
    return {
      for (final e in t.entries)
        if (!e.key.startsWith('_')) e.key: e.value,
      'ep_names': {for (final id in ids) id: _name(id)},
      'ep_order': epOrder,
      'activity': _activity[t['id']] ?? const <Object>[],
    };
  }

  Map<String, int> _counts() {
    final open = _rows.where((t) => !_isDone(t));
    var todo = 0, ready = 0, issue = 0, error = 0, missing = 0;
    var check = 0, unchecked = 0;
    for (final t in open) {
      final m = _markOf(t);
      if (m == 'ready') {
        ready++;
      } else if (m == 'error' || m == 'missing') {
        issue++;
      } else {
        todo++;
      }
      if (m == 'error') error++;
      if (m == 'missing') missing++;
      final unc = _flagged(t) && !_checked(t);
      if (unc) unchecked++;
      if (m == 'ready' || unc) check++;
    }
    final done = _rows.where(_isDone).toList();
    final today = _ymd(0);
    return {
      'all': open.length,
      'todo': todo,
      'ready': ready,
      'issue': issue,
      'error': error,
      'missing': missing,
      'check': check,
      'unchecked': unchecked,
      'done_month': done.length,
      'done_today': done
          .where(
            (t) => '${(_ep(t)['confirmed'] as Map?)?['at'] ?? ''}'.startsWith(
              today,
            ),
          )
          .length,
    };
  }

  void register(DemoRoutes r) {
    r.get('/tasks/ep', (req) {
      final done = req.q('scope') == 'done';
      final rows = _rows.where((t) => _isDone(t) == done).toList()
        ..sort((a, b) => (a['order'] as num).compareTo(b['order'] as num));
      return DemoResponse(200, {
        'success': true,
        'data': [for (final t in rows) _present(t)],
        'meta': {'project_id': 'p-ep', 'counts': _counts()},
      });
    });

    r.get('/tasks/ep/counts', (_) {
      final c = _counts()
        ..remove('done_month')
        ..remove('done_today');
      return ok(c);
    });

    r.get('/tasks/ep/kpi', (_) {
      final trees = 11 + _rows.where(_isDone).length;
      final at = trees < 20 ? 20 : 30;
      return ok({
        'period': _ymd(0).substring(0, 7),
        'team': {'id': 'team-ep', 'name': 'Đội đàn điện'},
        'closed': false,
        'trees': trees,
        'target': 20,
        'gross': 3000000,
        'next_tier': {'at': at, 'need': at - trees, 'gain': 1500000},
        'today': _counts()['done_today'],
      });
    });

    r.get('/tasks/ep/candidates', (req) {
      final q = (req.q('q') ?? '').toLowerCase();
      final open = {
        for (final t in _rows)
          if (!_isDone(t)) (t['unit'] as Map)['id']: t['id'],
      };
      final done = {
        for (final t in _rows)
          if (_isDone(t)) (t['unit'] as Map)['id']: t['id'],
      };
      return ok([
        for (final c in _cands)
          if (q.isEmpty ||
              '${c['maker']} ${c['model']} ${c['serial'] ?? ''}'
                  .toLowerCase()
                  .contains(q))
            {
              ...c,
              'open_task_id': open[c['id']],
              'done_task_id': open.containsKey(c['id']) ? null : done[c['id']],
            },
      ]);
    });

    r.post('/tasks/ep/from-units', (req) {
      final ids = [
        for (final v in (req.json['unit_ids'] as List?) ?? const []) '$v',
      ];
      if (ids.isEmpty) {
        return unprocessable('Chọn ít nhất một cây.');
      }
      final requests = (req.json['requests'] is Map)
          ? (req.json['requests'] as Map).cast<String, dynamic>()
          : const <String, dynamic>{};
      final def = _requests.contains(req.json['default_request'])
          ? '${req.json['default_request']}'
          : 'dung';
      final made = <Map<String, dynamic>>[];
      final skipped = <String>[];
      final confirmed = <Map<String, String>>[];
      for (final id in ids) {
        final busy = _rows.where(
          (t) => (t['unit'] as Map)['id'] == id && !_isDone(t),
        );
        if (busy.isNotEmpty) {
          skipped.add(id);
          continue;
        }
        final doneTask = _rows
            .where((t) => (t['unit'] as Map)['id'] == id && _isDone(t))
            .firstOrNull;
        if (doneTask != null) {
          confirmed.add({'unit_id': id, 'task_id': '${doneTask['id']}'});
          continue;
        }
        final c =
            _cands.where((x) => x['id'] == id).firstOrNull ??
            demoKhoUnitSummary(id);
        final o = c?['order'] as Map?;
        final req0 = requests[id] ?? c?['ep_request'];
        final first = _rows.isEmpty
            ? 0.0
            : _rows
                  .map((t) => (t['order'] as num).toDouble())
                  .reduce((a, b) => a > b ? a : b);
        final t = _row(
          'ep-n${_seq++}',
          unit: _unit(
            id,
            '${c?['maker'] ?? 'Đàn'}',
            '${c?['model'] ?? id}',
            c?['serial'] as String?,
            lot: c?['lot_code'] as String?,
            customer: c?['customer_name'] as String?,
            customerId: o == null ? null : 'cus-${o['id']}',
          ),
          request: _requests.contains(req0) ? '$req0' : def,
          epOrder: o == null
              ? null
              : {'id': '${o['id']}', 'code': '${o['code']}'},
          order: first + 1000,
        );
        _rows.add(t);
        _log(t, 'ep_request', to: _ep(t)['request'] as String);
        demoKhoEpStarted(id, '${t['id']}');
        made.add(t);
      }
      return DemoResponse(201, {
        'success': true,
        'data': [for (final t in made) _present(t)],
        'meta': {
          'created': made.length,
          'skipped': skipped,
          'not_electric': const <String>[],
          'no_refurb': const <String>[],
          'not_in_stock': const <String>[],
          'confirmed': confirmed,
        },
      });
    });

    r.patch('/tasks/{id}/ep', (req) {
      final t = _find(req.params['id']);
      if (t == null) return notFound('Not found.');
      final ep = _ep(t);
      final body = req.json;
      if (body.containsKey('request')) {
        if (!_requests.contains(body['request'])) {
          return unprocessable('Yêu cầu không hợp lệ.');
        }
        if (body['request'] != ep['request']) {
          ep['request'] = body['request'];
          _log(t, 'ep_request', to: '${body['request']}');
        }
      }
      if (body.containsKey('note')) {
        final note = '${body['note'] ?? ''}'.trim();
        if (note != ep['note']) {
          ep['note'] = note;
          _log(t, 'ep_note', to: note);
        }
      }
      if (body.containsKey('mark')) {
        final m = body['mark'];
        if (!_marks.contains(m)) {
          return unprocessable('Tình trạng không hợp lệ.');
        }
        if (_isDone(t)) {
          return unprocessable(
            'Cây đã được duyệt. Mở lại trước khi đổi tình trạng.',
          );
        }
        if (m != _markOf(t)) {
          ep['mark'] = {'st': m, 'by': _me.id, 'at': _now()};
          ep['flag_confirmed'] = null;
          t['status'] = m == 'ready' ? 'doing' : 'todo';
          _log(t, 'ep_mark', to: '$m');
        }
      }
      return ok(_present(t));
    });

    r.post('/tasks/ep/confirm', (req) {
      final ids = [
        for (final v in (req.json['task_ids'] as List?) ?? const []) '$v',
      ];
      final confirmed = <Map<String, dynamic>>[];
      final flagged = <Map<String, dynamic>>[];
      final skipped = <Map<String, String>>[];
      for (final id in ids.toSet()) {
        final t = _find(id);
        final reason = t == null
            ? 'not_found'
            : _isDone(t)
            ? 'confirmed'
            : _checked(t)
            ? 'checked'
            : _flagged(t)
            ? null
            : _markOf(t) != 'ready'
            ? 'not_ready'
            : (t['photo_count'] as int) == 0
            ? 'no_photo'
            : null;
        if (reason != null) {
          skipped.add({'id': id, 'reason': reason});
          continue;
        }
        final ep = _ep(t!);
        if (_flagged(t)) {
          ep['flag_confirmed'] = {'st': _markOf(t), 'by': _me.id, 'at': _now()};
          _log(t, 'ep_flag_confirmed', to: _markOf(t));
          flagged.add(t);
          continue;
        }
        t['status'] = 'done';
        ep['confirmed'] = {'by': _me.id, 'at': _now()};
        _log(t, 'ep_confirmed');
        confirmed.add(t);
      }
      return DemoResponse(200, {
        'success': true,
        'data': [
          for (final t in [...confirmed, ...flagged]) _present(t),
        ],
        'meta': {
          'confirmed': confirmed.length,
          'flag_confirmed': flagged.length,
          'skipped': skipped,
          'kpi_counted': confirmed.isNotEmpty,
          'kpi_reason': null,
          'kpi_team_id': 'team-ep',
        },
      });
    });

    r.post('/tasks/{id}/ep/reopen', (req) {
      final t = _find(req.params['id']);
      if (t == null) return notFound('Not found.');
      if (!_isDone(t)) {
        return unprocessable('Cây chưa được duyệt nên không cần mở lại.');
      }
      if ((t['unit'] as Map)['place'] == 'delivered') {
        return unprocessable('Cây đã giao cho khách, không mở lại được.');
      }
      final ep = _ep(t);
      final reason = '${req.json['reason'] ?? ''}'.trim();
      t['status'] = 'todo';
      ep
        ..['mark'] = {'st': 'todo', 'by': _me.id, 'at': _now()}
        ..['confirmed'] = null
        ..['flag_confirmed'] = null
        ..['reopen_count'] = ((ep['reopen_count'] as int?) ?? 0) + 1;
      if (reason.isNotEmpty) ep['note'] = 'Sửa lại: $reason';
      _log(t, 'ep_reopened', to: reason);
      demoKhoEpReopened('${t['id']}');
      return ok(_present(t));
    });

    r.post('/tasks/{id}/ep/defect', (req) {
      final t = _find(req.params['id']);
      if (t == null) return notFound('Not found.');
      if (!_isDone(t)) {
        return unprocessable('Chỉ ghi lỗi khách báo cho cây đã duyệt.');
      }
      _log(t, 'ep_defect', to: '${req.json['note'] ?? ''}');
      return created({'task_id': t['id'], 'note': req.json['note']});
    });
  }

  // ── Hook `/tasks/{id}` của Công việc ────────────────────────────────────

  DemoResponse? _get(String? id) {
    final t = _find(id);
    return t == null ? null : ok(_present(t));
  }

  DemoResponse? _put(String? id, Map<String, dynamic> body) {
    final t = _find(id);
    if (t == null) return null;
    if (body.containsKey('due_date')) {
      final d = body['due_date'];
      t['due_date'] = d is String && d.length >= 10 ? d.substring(0, 10) : null;
    }
    if (body['order'] is num) t['order'] = (body['order'] as num).toDouble();
    return ok(_present(t));
  }

  DemoResponse? _delete(String? id) {
    final t = _find(id);
    if (t == null) return null;
    _rows.remove(t);
    _trash.add(t);
    return ok(null);
  }

  DemoResponse? _restore(String? id) {
    final t = _trash.where((x) => x['id'] == id).firstOrNull;
    if (t == null) return null;
    _trash.remove(t);
    _rows.add(t);
    return ok(_present(t));
  }

  DemoResponse? _attach(String? id) {
    final t = _find(id);
    if (t == null) return null;
    t['photo_count'] = ((t['photo_count'] as int?) ?? 0) + 1;
    return created(_present(t));
  }
}
