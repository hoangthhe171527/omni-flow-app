import '../../../core/utils/text_search.dart';
import '../../tasks/tasks_domain.dart';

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

  /// Ô lọc mỗi chặng: tên đàn, serial, khách, thợ — không dấu cũng khớp.
  bool matches(String query) {
    final q = foldDiacritics(query.trim());
    if (q.isEmpty) return true;
    final p = piano;
    final hay = foldDiacritics(
      [
        p.name,
        p.serial ?? '',
        task.title,
        ap.customer ?? '',
        ...task.assigneeNames,
      ].join(' '),
    );
    return q.split(RegExp(r'\s+')).every(hay.contains);
  }
}

class ApBoard {
  const ApBoard({
    required this.projectId,
    required this.rows,
    required this.counts,
    this.confirmedOlder = 0,
    this.recentDays = 30,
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
    );
  }

  final String projectId;
  final List<ApRow> rows;
  final Map<ApStage, int> counts;
  final int confirmedOlder;
  final int recentDays;

  List<ApRow> of(ApStage s) => [
    for (final r in rows)
      if (r.ap.stage == s) r,
  ];

  /// Số trên chip: API đếm; thiếu khoá thì đếm dòng đã tải.
  int countOf(ApStage s) => counts[s] ?? of(s).length;
}

/// Kết quả `POST /tasks/ap/confirm`.
typedef ApConfirmResult = ({
  int confirmed,
  List<String> skippedReasons,
  bool? kpiCounted,
  String? kpiReason,
});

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
  if (r.kpiCounted == false) {
    final why = switch (r.kpiReason) {
      'no_team' => 'chưa có đội tính cột Đã xác nhận',
      'not_confirmer' => 'người xác nhận không thuộc nhóm được tính',
      _ => 'không rõ',
    };
    return (
      text: 'Đã xác nhận — lượt này không tính KPI đội ($why)',
      warn: true,
    );
  }
  return (text: 'Đã xác nhận ${r.confirmed} cây', warn: false);
}

int _int(Object? v) => v is num ? v.toInt() : 0;

String? _str(Object? v) => v is String && v.trim().isNotEmpty ? v : null;
