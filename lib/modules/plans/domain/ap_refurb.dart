import '../../../core/utils/text_search.dart';
import '../../tasks/tasks_domain.dart';
import 'plan.dart';
import 'progress_board.dart';

/// Đàn cơ theo tiến độ (yêu cầu anh Lê Nguyên 14/12/2026, artifact
/// AuGua6MUetXQumFHGXDf8Z; đồng bộ web `ap-refurb.ts`). Chặng do API TÍNH từ
/// việc con (`GET /tasks/ap`, `ap.stage`): Chưa làm 0 · Đang làm dưới 80% ·
/// Sắp hoàn thiện 80–99% · Đã hoàn thiện 100% · Đã xác nhận (admin / người
/// quản lý mọi kế hoạch bấm). Không kéo thả.
enum ApStage {
  todo('Chưa làm', 'chưa tick việc con nào'),
  doing('Đang làm', '1–7/10 việc con'),
  near('Sắp hoàn thiện', '8–9/10 việc con'),
  done('Đã hoàn thiện', 'đủ việc con, chờ xác nhận'),
  confirmed('Đã xác nhận', '30 ngày gần nhất');

  const ApStage(this.label, this.hint);

  final String label;

  /// Điều kiện của chặng, hiện ở đầu tấm cạnh số cây.
  final String hint;

  static ApStage parse(Object? v) => switch (v) {
    'doing' => ApStage.doing,
    'near' => ApStage.near,
    'done' => ApStage.done,
    'confirmed' => ApStage.confirmed,
    _ => ApStage.todo,
  };
}

/// Chặng tính lại ở máy từ việc con + trạng thái (cùng luật API) — để tấm chi
/// tiết hiện đúng chặng ngay sau một lượt tick, trước khi bảng tải lại.
ApStage apStageOf(int done, int total, {required bool confirmed}) {
  if (confirmed) return ApStage.confirmed;
  if (total <= 0 || done <= 0) return ApStage.todo;
  if (done >= total) return ApStage.done;
  return done * 5 < total * 4 ? ApStage.doing : ApStage.near;
}

/// Nguồn điểm KPI của cây (`ap.points.source`, API #329).
enum ApPointsSource { own, kind, byDefault, none }

/// Điểm KPI của cây đúng như KPI đội tháng này tính (`ap.points`); null khi
/// đội chưa giao KPI theo điểm.
class ApPoints {
  const ApPoints({
    required this.value,
    required this.source,
    this.kind,
    this.kindPoints = 0,
  });

  static ApPoints? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final p = raw.cast<String, dynamic>();
    return ApPoints(
      value: _int(p['value']),
      source: switch (p['source']) {
        'own' => ApPointsSource.own,
        'kind' => ApPointsSource.kind,
        'default' => ApPointsSource.byDefault,
        _ => ApPointsSource.none,
      },
      kind: _str(p['kind']),
      kindPoints: _int(p['kind_points']),
    );
  }

  final int value;
  final ApPointsSource source;

  /// Loại đàn khớp bảng điểm (null = "loại khác" → điểm mặc định).
  final String? kind;

  /// Điểm theo loại (để "Về theo loại").
  final int kindPoints;
}

/// Bảng điểm theo loại của KPI đội tháng này (`meta.points_rule`): điền sẵn
/// điểm khi tạo cây.
class ApPointsRule {
  const ApPointsRule({required this.kinds, required this.defaultPoints});

  static ApPointsRule? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final r = raw.cast<String, dynamic>();
    final kinds = r['kinds'] is List ? r['kinds'] as List : const [];
    return ApPointsRule(
      kinds: [
        for (final k in kinds)
          if (k is Map && _str(k['name']) != null)
            (name: _str(k['name'])!, points: _int(k['points'])),
      ],
      defaultPoints: _int(r['default_points']),
    );
  }

  final List<({String name, int points})> kinds;
  final int defaultPoints;

  /// Điểm điền sẵn của một loại; null / loại lạ = điểm mặc định.
  int presetOf(String? kind) {
    for (final k in kinds) {
      if (k.name == kind) return k.points;
    }
    return defaultPoints;
  }
}

class ApInfo {
  const ApInfo({
    this.stage = ApStage.todo,
    this.done = 0,
    this.total = 0,
    this.customer,
    this.customerSource,
    this.customerId,
    this.orderId,
    this.orderCode,
    this.confirmedBy,
    this.confirmedAt,
    this.reopenCount = 0,
    this.points,
  });

  factory ApInfo.fromJson(Object? raw) {
    final a = raw is Map ? raw.cast<String, dynamic>() : const {};
    final c = a['confirmed'] is Map
        ? (a['confirmed'] as Map).cast<String, dynamic>()
        : const <String, dynamic>{};
    final o = a['order'] is Map
        ? (a['order'] as Map).cast<String, dynamic>()
        : null;
    return ApInfo(
      stage: ApStage.parse(a['stage']),
      done: _int(a['done']),
      total: _int(a['total']),
      customer: _str(a['customer']),
      customerSource: _str(a['customer_source']),
      customerId: _str(a['customer_id']),
      orderId: o == null ? null : _str(o['id']),
      orderCode: o == null ? null : _str(o['code']),
      confirmedBy: _str(c['by']),
      confirmedAt: _str(c['at']),
      reopenCount: _int(a['reopen_count']),
      points: ApPoints.fromJson(a['points']),
    );
  }

  final ApStage stage;
  final int done;
  final int total;

  /// Khách hiện cạnh tên đàn: đơn của cây → khách của việc (danh sách Bán
  /// hàng) → tên cột khách cũ.
  final String? customer;

  /// `order` | `customer` | `section` — khách lấy từ đơn thì không sửa ở đây.
  final String? customerSource;

  /// Khách của việc trong danh sách khách Bán hàng (`customer_source = customer`).
  final String? customerId;
  final String? orderId;
  final String? orderCode;
  final String? confirmedBy;
  final String? confirmedAt;
  final int reopenCount;

  /// Điểm KPI của cây (null = đội chưa tính KPI theo điểm).
  final ApPoints? points;

  bool get fromOrder => customerSource == 'order';
}

class ApRow {
  const ApRow({required this.task, required this.ap});

  factory ApRow.fromJson(Map<String, dynamic> j) =>
      ApRow(task: Task.fromJson(j), ap: ApInfo.fromJson(j['ap']));

  final Task task;
  final ApInfo ap;

  String get id => task.id;

  /// Xác nhận được: đủ việc con (Đã hoàn thiện), hoặc việc không có việc con
  /// (đề xuất 1 đã duyệt: ở Chưa làm tới khi xác nhận).
  bool get confirmable =>
      ap.stage == ApStage.done || (ap.stage == ApStage.todo && ap.total == 0);

  /// Tên đàn: hãng + model của cây; không có cây thì tên việc — bỏ đuôi
  /// " - khách" của bảng cũ CHỈ khi đuôi trùng tên khách đang hiện.
  ({String name, String? serial}) get piano {
    final u = task.unit;
    if (u != null && (u.maker.isNotEmpty || u.model.isNotEmpty)) {
      return (
        name: [u.maker, u.model].where((s) => s.isNotEmpty).join(' '),
        serial: u.serial,
      );
    }
    final m = RegExp(r'^(.+?)\s+-\s+([^-]+)$').firstMatch(task.title);
    final customer = ap.customer?.trim().toLowerCase();
    if (m != null &&
        customer != null &&
        customer.isNotEmpty &&
        m.group(2)!.trim().toLowerCase() == customer) {
      return (name: m.group(1)!.trim(), serial: null);
    }
    return (name: task.title, serial: null);
  }

  /// Thuộc tính của cây: "Đen · 121 cm".
  String? get specs => task.unit?.specText;

  /// Số ngày trễ hạn so với [today] (yyyy-mm-dd, giờ Việt Nam); cây đã xác
  /// nhận không tính trễ.
  int lateDays(DateTime today) {
    final due = task.dueDate;
    if (ap.stage == ApStage.confirmed || due == null) return 0;
    final d = DateTime.utc(due.year, due.month, due.day);
    final t = DateTime.utc(today.year, today.month, today.day);
    final diff = t.difference(d).inDays;
    return diff > 0 ? diff : 0;
  }
}

/// Sắp xếp trong mỗi giai đoạn (sheet Lọc).
enum ApSort {
  late('Trễ nhất'),
  newest('Mới nhất'),
  near('Gần xong');

  const ApSort(this.label);
  final String label;
}

/// Lọc CHUNG cho cả bảng: tìm kiếm không dấu, theo khách (không theo thợ), chỉ
/// cây trễ hạn, sắp xếp.
class ApFilter {
  const ApFilter({
    this.query = '',
    this.customer,
    this.lateOnly = false,
    this.sort = ApSort.late,
  });

  /// Giá trị [customer] cho "Chưa có khách".
  static const noCustomer = '__none';

  /// Từ khoá tìm kiếm (tên đàn, số serial, tên khách, mã đơn, tiêu đề việc).
  final String query;

  /// null = mọi khách; [noCustomer] = cây chưa gắn khách; còn lại = tên khách.
  final String? customer;
  final bool lateOnly;
  final ApSort sort;

  /// Có điều kiện nào thu hẹp bảng (sắp xếp không tính).
  bool get active => query.trim().isNotEmpty || customer != null || lateOnly;

  /// Số điều kiện của sheet Lọc (chấm đỏ trên nút Lọc).
  int get sheetCount => (customer != null ? 1 : 0) + (lateOnly ? 1 : 0);

  bool accepts(ApRow r, DateTime today) {
    final c = customer;
    if (c == noCustomer
        ? r.ap.customer != null
        : c != null && r.ap.customer != c) {
      return false;
    }
    if (lateOnly && r.lateDays(today) <= 0) return false;
    final tokens = apSearchTokens(query);
    if (tokens.isEmpty) return true;
    final p = r.piano;
    final hay = foldDiacritics(
      [
        p.name,
        p.serial,
        r.ap.customer,
        r.task.title,
        r.ap.orderCode,
      ].whereType<String>().where((s) => s.trim().isNotEmpty).join(' '),
    );
    return tokens.every(hay.contains);
  }

  List<ApRow> apply(Iterable<ApRow> rows, DateTime today) {
    final out = [
      for (final r in rows)
        if (accepts(r, today)) r,
    ];
    switch (sort) {
      case ApSort.late:
        out.sort((a, b) => b.lateDays(today).compareTo(a.lateDays(today)));
      case ApSort.newest:
        final epoch = DateTime.fromMillisecondsSinceEpoch(0);
        out.sort(
          (a, b) =>
              (b.task.createdAt ?? epoch).compareTo(a.task.createdAt ?? epoch),
        );
      case ApSort.near:
        double f(ApRow r) => r.ap.total <= 0 ? 0 : r.ap.done / r.ap.total;
        out.sort((a, b) => f(b).compareTo(f(a)));
    }
    return out;
  }

  ApFilter copyWith({
    String? query,
    String? customer,
    bool clearCustomer = false,
    bool? lateOnly,
    ApSort? sort,
  }) => ApFilter(
    query: query ?? this.query,
    customer: clearCustomer ? null : customer ?? this.customer,
    lateOnly: lateOnly ?? this.lateOnly,
    sort: sort ?? this.sort,
  );
}

/// Tách từ khoá tìm kiếm (đã bỏ dấu, chữ thường) theo khoảng trắng.
List<String> apSearchTokens(String query) {
  final folded = foldDiacritics(query.trim());
  if (folded.isEmpty) return const [];
  return folded.split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
}

/// Tách chuỗi gốc tiếng Việt thành các đoạn khớp / không khớp để tô sáng.
List<({String text, bool hit})> apHighlightSegments(String text, String query) {
  final tokens = apSearchTokens(query);
  if (text.isEmpty) return const [];
  if (tokens.isEmpty) return [(text: text, hit: false)];

  final folded = foldDiacritics(text);
  // foldDiacritics ánh xạ 1-1 rune → ký tự ASCII thường (độ dài bằng nhau).
  final chars = text.runes.map(String.fromCharCode).toList();
  if (folded.length != chars.length) {
    return [(text: text, hit: false)];
  }
  final hits = List<bool>.filled(chars.length, false);
  for (final tok in tokens) {
    var idx = 0;
    while ((idx = folded.indexOf(tok, idx)) != -1) {
      for (var j = idx; j < idx + tok.length && j < hits.length; j++) {
        hits[j] = true;
      }
      idx += tok.length;
    }
  }

  final out = <({String text, bool hit})>[];
  final buf = StringBuffer();
  var curHit = hits.first;
  for (var i = 0; i < chars.length; i++) {
    if (hits[i] != curHit) {
      if (buf.isNotEmpty) {
        out.add((text: buf.toString(), hit: curHit));
        buf.clear();
      }
      curHit = hits[i];
    }
    buf.write(chars[i]);
  }
  if (buf.isNotEmpty) out.add((text: buf.toString(), hit: curHit));
  return out;
}

/// Một trang của bảng: giai đoạn thật của kế hoạch + cây của nó.
class ApColumn {
  const ApColumn(this.section, this.rows);
  final PlanSection section;
  final List<ApRow> rows;
}

/// Xếp cây vào giai đoạn THẬT (`section_id`, đồng bộ web `ApBoardView`).
/// Kế hoạch chưa có nhóm (dữ liệu rất cũ) → năm chặng API tính. Việc ở nhóm
/// vừa xoá: đã xác nhận → nhóm duyệt, còn lại → nhóm khớp (bảng tiến độ) hoặc
/// nhóm đầu. Nhóm duyệt chỉ giữ cây xác nhận trong `visible_days` ngày.
({List<ApColumn> columns, int lost}) apColumns(
  List<PlanSection> planSections,
  BoardMode? mode,
  List<ApRow> rows,
  DateTime today,
) {
  final legacy = planSections.isEmpty;
  final sections = legacy
      ? [
          for (final s in ApStage.values)
            PlanSection(
              id: 'stage:${s.name}',
              name: s.label,
              order: s.index,
              approval: s == ApStage.confirmed,
            ),
        ]
      : planSections;
  final index = {for (var i = 0; i < sections.length; i++) sections[i].id: i};
  final approval = approvalSectionOf(sections);
  final buckets = [for (final _ in sections) <ApRow>[]];
  var lost = 0;
  final day = DateTime.utc(today.year, today.month, today.day);
  for (final r in rows) {
    var at = legacy ? r.ap.stage.index : (index[r.task.sectionId ?? ''] ?? -1);
    if (at < 0) {
      at = r.ap.stage == ApStage.confirmed && approval != null
          ? sections.indexOf(approval)
          : mode == BoardMode.progress
          ? stageIndexFor(sections, r.ap.done, r.ap.total)
          : 0;
    }
    if (at < 0) {
      lost++;
      continue;
    }
    final days = sections[at].visibleDays;
    final at0 = r.ap.confirmedAt;
    if (sections[at].approval && days != null && days > 0 && at0 != null) {
      final d = DateTime.tryParse(
        at0.length >= 10 ? at0.substring(0, 10) : at0,
      );
      if (d != null) {
        final age = day.difference(DateTime.utc(d.year, d.month, d.day)).inDays;
        if (age > days) continue;
      }
    }
    buckets[at].add(r);
  }
  return (
    columns: [
      for (var i = 0; i < sections.length; i++)
        ApColumn(sections[i], buckets[i]),
    ],
    lost: lost,
  );
}

class ApBoard {
  const ApBoard({
    required this.projectId,
    required this.rows,
    required this.counts,
    this.confirmedOlder = 0,
    this.recentDays = 30,
    this.pointsRule,
    this.canEditPoints = false,
  });

  factory ApBoard.fromJson(Map<String, dynamic> raw) {
    final meta = raw['meta'] is Map
        ? (raw['meta'] as Map).cast<String, dynamic>()
        : const <String, dynamic>{};
    final c = meta['counts'] is Map
        ? (meta['counts'] as Map).cast<String, dynamic>()
        : const <String, dynamic>{};
    final data = raw['data'] is List ? raw['data'] as List : const [];
    return ApBoard(
      projectId: '${meta['project_id'] ?? ''}',
      rows: [
        for (final r in data)
          if (r is Map && r['id'] is String)
            ApRow.fromJson(r.cast<String, dynamic>()),
      ],
      counts: {for (final s in ApStage.values) s: _int(c[s.name])},
      confirmedOlder: _int(c['confirmed_older']),
      recentDays: _int(meta['recent_days']) > 0
          ? _int(meta['recent_days'])
          : 30,
      pointsRule: ApPointsRule.fromJson(meta['points_rule']),
      canEditPoints: meta['can_edit_points'] == true,
    );
  }

  final String projectId;
  final List<ApRow> rows;
  final Map<ApStage, int> counts;
  final int confirmedOlder;
  final int recentDays;

  /// Bảng điểm theo loại (null = đội chưa tính KPI theo điểm).
  final ApPointsRule? pointsRule;

  /// Người quản lý KPI: đặt điểm khi tạo / sửa điểm cây (`meta.can_edit_points`).
  final bool canEditPoints;

  ApRow? rowOf(String taskId) {
    for (final r in rows) {
      if (r.id == taskId) return r;
    }
    return null;
  }

  List<ApRow> of(ApStage s) => [
    for (final r in rows)
      if (r.ap.stage == s) r,
  ];

  /// Số trên chip: API đếm; thiếu khoá thì đếm dòng đã tải.
  int countOf(ApStage s) => counts[s] ?? of(s).length;
}

/// Kết quả `POST /tasks/ap/confirm`.
typedef ApConfirmResult = ({int confirmed, List<String> skippedReasons});

/// Câu báo sau khi bấm Xác nhận (đồng bộ web `toastApConfirm`).
({String text, bool warn}) apConfirmText(ApConfirmResult r) {
  if (r.confirmed == 0) {
    final reason = r.skippedReasons.isEmpty ? null : r.skippedReasons.first;
    return switch (reason) {
      'confirmed' => (text: 'Cây này đã được xác nhận rồi', warn: false),
      'locked' => (text: 'Việc đang khoá, mở khoá rồi xác nhận', warn: true),
      _ => (text: 'Cây chưa hoàn thiện đủ việc con', warn: true),
    };
  }
  return (text: 'Đã xác nhận ${r.confirmed} cây', warn: false);
}

int _int(Object? v) => v is num ? v.toInt() : 0;

String? _str(Object? v) => v is String && v.trim().isNotEmpty ? v : null;
