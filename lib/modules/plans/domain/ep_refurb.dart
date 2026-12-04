/// Tân trang đàn điện (API `omni-flow-docs/api/TNP_TAN_TRANG_DAN_DIEN.md`) — kiểu dữ liệu và hàm thuần
/// cho màn "Đàn điện" của app. Cùng luật với web (`omni-flow/src/modules/tasks/domain/ep-refurb.ts`).
library;

import '../../../core/search/omni_fold.dart';

enum EpRequest { dung, k2, kall }

enum EpMark { todo, ready, error, missing }

/// Thanh lọc: phạm vi loại trừ nhau; `done` là danh sách khác (đã duyệt trong tháng).
/// `check` = "Chờ admin kiểm tra" (Đợt 3b DD-03): chờ duyệt + Lỗi / Không thấy chưa xác nhận.
enum EpFilter { all, todo, ready, issue, check, done }

extension EpRequestLabel on EpRequest {
  String get label => switch (this) {
    EpRequest.dung => 'Dựng đàn',
    EpRequest.k2 => 'Đóng kiện 2 đầu',
    EpRequest.kall => 'Đóng kiện toàn bộ',
  };

  /// Nhãn ngắn cho dòng phụ và thanh chọn.
  String get short => switch (this) {
    EpRequest.dung => 'Dựng đàn',
    EpRequest.k2 => 'Kiện 2 đầu',
    EpRequest.kall => 'Kiện toàn bộ',
  };
}

extension EpMarkLabel on EpMark {
  /// Nhãn tình trạng trên danh sách.
  String get label => switch (this) {
    EpMark.todo => 'Chờ làm',
    EpMark.ready => 'Chờ duyệt',
    EpMark.error => 'Lỗi',
    EpMark.missing => 'Không thấy',
  };

  /// Nhãn lựa chọn của thợ ở chi tiết ("Đã xong" thay "Chờ duyệt").
  String get choice => switch (this) {
    EpMark.todo => 'Chờ làm',
    EpMark.ready => 'Đã xong',
    EpMark.error => 'Lỗi',
    EpMark.missing => 'Không thấy',
  };
}

EpRequest _request(Object? v) => EpRequest.values.firstWhere(
  (e) => e.name == v,
  orElse: () => EpRequest.dung,
);

EpMark _mark(Object? v) =>
    EpMark.values.firstWhere((e) => e.name == v, orElse: () => EpMark.todo);

Map<String, dynamic> _map(Object? v) =>
    v is Map ? v.cast<String, dynamic>() : const <String, dynamic>{};

String? _str(Object? v) => v is String && v.isNotEmpty ? v : null;

int _int(Object? v) => v is num ? v.toInt() : 0;

class EpOrderRef {
  const EpOrderRef({
    required this.id,
    this.code,
    required this.ready,
    required this.total,
  });

  final String id;
  final String? code;
  final int ready;
  final int total;
}

class EpRow {
  const EpRow({
    required this.id,
    required this.title,
    this.unitId,
    this.maker = '',
    this.model = '',
    this.serial,
    this.lotCode,
    this.customerName,
    this.place,
    this.request = EpRequest.dung,
    this.mark = EpMark.todo,
    this.markByName,
    this.markAt,
    this.note = '',
    this.reopenCount = 0,
    this.confirmedByName,
    this.confirmedAt,
    this.flagConfirmedAt,
    this.dueDate,
    this.position,
    this.order,
    this.photoCount = 0,
    this.done = false,
  });

  factory EpRow.fromJson(Map<String, dynamic> j) {
    final ep = _map(j['ep']);
    final mark = _map(ep['mark']);
    final confirmed = _map(ep['confirmed']);
    final flagCf = _map(ep['flag_confirmed']);
    final names = _map(j['ep_names']);
    final unit = j['unit'] is Map ? _map(j['unit']) : null;
    final order = j['ep_order'] is Map ? _map(j['ep_order']) : null;
    final markBy = _str(mark['by']);
    final confirmedBy = _str(confirmed['by']);
    final due = _str(j['due_date']);
    final st = _mark(mark['st']);
    final flagged = st == EpMark.error || st == EpMark.missing;
    return EpRow(
      id: '${j['id'] ?? ''}',
      title: '${j['title'] ?? ''}',
      unitId: unit == null ? null : _str(unit['id']),
      maker: unit == null ? '' : '${unit['maker'] ?? ''}',
      model: unit == null ? '' : '${unit['model'] ?? ''}',
      serial: unit == null ? null : _str(unit['serial']),
      lotCode: unit == null ? null : _str(unit['lot_code']),
      customerName: unit == null ? null : _str(unit['customer_name']),
      place: unit == null ? null : _str(unit['place']),
      request: _request(ep['request']),
      mark: st,
      markByName: markBy == null ? null : _str(names[markBy]),
      markAt: _str(mark['at']),
      note: ep['note'] is String ? ep['note'] as String : '',
      reopenCount: _int(ep['reopen_count']),
      confirmedByName: confirmedBy == null ? null : _str(names[confirmedBy]),
      confirmedAt: _str(confirmed['at']),
      // Cờ chỉ có hiệu lực khi admin xác nhận ĐÚNG tình trạng đang có (API §2).
      flagConfirmedAt: flagged && flagCf['st'] == st.name
          ? (_str(flagCf['at']) ?? '')
          : null,
      dueDate: due != null && due.length >= 10 ? due.substring(0, 10) : null,
      position: j['order'] is num ? (j['order'] as num).toDouble() : null,
      order: order == null
          ? null
          : EpOrderRef(
              id: '${order['id'] ?? ''}',
              code: _str(order['code']),
              ready: _int(order['ready']),
              total: _int(order['total']),
            ),
      photoCount: _int(j['photo_count']),
      done: j['status'] == 'done',
    );
  }

  final String id;
  final String title;
  final String? unitId;
  final String maker;
  final String model;
  final String? serial;
  final String? lotCode;
  final String? customerName;
  final String? place;
  final EpRequest request;
  final EpMark mark;
  final String? markByName;
  final String? markAt;
  final String note;
  final int reopenCount;
  final String? confirmedByName;
  final String? confirmedAt;

  /// Lúc admin xác nhận cờ Lỗi / Không thấy (DD-03); null = chưa xác nhận
  /// hoặc cây không mang cờ. Chuỗi rỗng = đã xác nhận, API không gửi giờ.
  final String? flagConfirmedAt;

  /// Thợ báo Lỗi / Không thấy.
  bool get flagged => mark == EpMark.error || mark == EpMark.missing;

  /// Cờ Lỗi / Không thấy đã được admin xác nhận: Kho và Đơn mới hiện lỗi.
  bool get flagChecked => flagged && flagConfirmedAt != null;

  /// "Chờ admin kiểm tra": thợ báo xong (chờ duyệt) hoặc báo Lỗi / Không thấy
  /// mà admin chưa xác nhận (thiết kế `epSt(p) && !epCf(p)`).
  bool get awaitingCheck =>
      !done && (mark == EpMark.ready || (flagged && !flagChecked));

  /// Hạn của việc (YYYY-MM-DD) — "Hẹn giao" (chốt 29/11).
  final String? dueDate;
  final double? position;
  final EpOrderRef? order;
  final int photoCount;
  final bool done;

  /// "ROLAND HP704" — hãng + model, thiếu cây thì tên việc.
  String get name =>
      maker.isEmpty && model.isEmpty ? title : '$maker $model'.trim();
}

class EpCounts {
  const EpCounts({
    this.all = 0,
    this.todo = 0,
    this.ready = 0,
    this.issue = 0,
    this.check,
    this.unchecked,
    this.doneMonth = 0,
    this.doneToday = 0,
  });

  factory EpCounts.fromJson(Map<String, dynamic> j) => EpCounts(
    all: _int(j['all']),
    todo: _int(j['todo']),
    ready: _int(j['ready']),
    issue: _int(j['issue']),
    check: j['check'] is num ? (j['check'] as num).toInt() : null,
    unchecked: j['unchecked'] is num ? (j['unchecked'] as num).toInt() : null,
    doneMonth: _int(j['done_month']),
    doneToday: _int(j['done_today']),
  );

  final int all;
  final int todo;
  final int ready;
  final int issue;

  /// "Chờ admin kiểm tra" (Đợt 3b): chờ duyệt + Lỗi / Không thấy chưa xác
  /// nhận. null = API trước Đợt 3b.
  final int? check;

  /// Riêng Lỗi / Không thấy chưa xác nhận (Đợt 3b); null = API cũ.
  final int? unchecked;
  final int doneMonth;
  final int doneToday;

  /// API đã có Đợt 3b (xác nhận cờ, mở lại không cần lý do). API không có
  /// khoá năng lực riêng cho đợt này: dựa vào `meta.counts.check`.
  bool get dot3b => check != null;
}

/// Kết quả `POST /tasks/ep/confirm`: cây duyệt được, cờ Lỗi / Không thấy
/// vừa xác nhận (Đợt 3b), lý do cây bị bỏ qua.
typedef EpConfirmResult = ({
  int confirmed,
  int flagConfirmed,
  List<String> skippedReasons,
});

class EpList {
  const EpList({required this.rows, required this.counts});

  final List<EpRow> rows;
  final EpCounts counts;
}

/// "Nguyễn Thanh Hùng" → "NT.Hùng"; công ty → bỏ tiền tố pháp lý, giữ 2 từ cuối.
String shortCustomerName(String? name) {
  final full = (name ?? '').trim().replaceAll(RegExp(r'\s+'), ' ');
  if (full.isEmpty) return '';
  final lower = full.toLowerCase();
  if (RegExp('công ty|cty|tnhh').hasMatch(lower)) {
    final rest = full
        .replaceAll(
          RegExp(
            '(công ty|cong ty|cty|tnhh|cổ phần|co phan|jsc|ltd)\\.?',
            caseSensitive: false,
          ),
          '',
        )
        .trim()
        .split(' ')
        .where((w) => w.isNotEmpty)
        .toList();
    return rest.isEmpty
        ? full
        : rest.skip(rest.length > 2 ? rest.length - 2 : 0).join(' ');
  }
  final words = full.split(' ');
  if (words.length == 1) return full;
  final initials = words
      .take(words.length - 1)
      .map((w) => w.substring(0, 1).toUpperCase())
      .join();
  return '$initials.${words.last}';
}

enum DueTone { bad, warn }

class DueInfo {
  const DueInfo(this.date, this.label, this.tone, this.days);

  /// "30/11"
  final String date;

  /// Chỉ khi còn ≤ 3 ngày: "Ngày mai", "Còn 3 ngày", "Trễ 2 ngày".
  final String? label;
  final DueTone? tone;
  final int days;
}

/// Hạn: luôn có ngày; chữ đếm chỉ khi còn ≤ 3 ngày (đỏ ≤ 1, cam ≤ 3). `today` YYYY-MM-DD giờ VN.
DueInfo? dueInfo(String? dueDate, String today) {
  if (dueDate == null || dueDate.length < 10) return null;
  final d = DateTime.tryParse('${dueDate.substring(0, 10)}T00:00:00Z');
  final t = DateTime.tryParse('${today}T00:00:00Z');
  if (d == null || t == null) return null;
  final days = d.difference(t).inDays;
  final date = '${dueDate.substring(8, 10)}/${dueDate.substring(5, 7)}';
  final label = days < 0
      ? 'Trễ ${-days} ngày'
      : days == 0
      ? 'Hôm nay'
      : days == 1
      ? 'Ngày mai'
      : days <= 3
      ? 'Còn $days ngày'
      : null;
  return DueInfo(
    date,
    label,
    days <= 1 ? DueTone.bad : (days <= 3 ? DueTone.warn : null),
    days,
  );
}

/// Cây gấp: chưa duyệt và hạn còn ≤ 1 ngày.
bool isUrgent(EpRow row, String today) {
  final d = dueInfo(row.dueDate, today);
  return !row.done && d != null && d.days <= 1;
}

/// Hôm nay theo giờ Việt Nam (YYYY-MM-DD).
String vnToday([DateTime? now]) => (now ?? DateTime.now())
    .toUtc()
    .add(const Duration(hours: 7))
    .toIso8601String()
    .substring(0, 10);

/// Lọc theo thanh lọc + ô tìm. `done` đã là danh sách riêng từ API.
List<EpRow> filterEpRows(List<EpRow> rows, EpFilter filter, String query) {
  final q = query.trim().toLowerCase();
  return rows.where((r) {
    final okFilter = switch (filter) {
      EpFilter.todo => r.mark == EpMark.todo,
      EpFilter.ready => r.mark == EpMark.ready,
      EpFilter.issue => r.flagged,
      EpFilter.check => r.awaitingCheck,
      _ => true,
    };
    if (!okFilter) return false;
    if (q.isEmpty) return true;
    final hay = [
      r.maker,
      r.model,
      r.serial,
      r.lotCode,
      r.customerName,
      r.order?.code,
      r.note,
    ].whereType<String>().join(' ');
    return omniMatches(hay, q);
  }).toList();
}

/// Mốc kế của KPI đội: còn [need] cây tới mốc [at]; [gain] chỉ có với quản lý.
class EpNextTier {
  const EpNextTier({required this.at, required this.need, this.gain});

  final int at;
  final int need;
  final int? gain;
}

/// Dải KPI (`GET /tasks/ep/kpi`): đội đàn điện trong KPI đội v2. Chưa đội nào tính cột
/// "Đã duyệt" thì [teamName] null — màn giữ số đã duyệt của danh sách.
class EpKpi {
  const EpKpi({
    this.teamName,
    this.closed = false,
    this.trees = 0,
    this.gross,
    this.next,
  });

  factory EpKpi.fromJson(Map<String, dynamic> j) {
    final team = j['team'] is Map ? _map(j['team']) : null;
    final next = j['next_tier'] is Map ? _map(j['next_tier']) : null;
    return EpKpi(
      teamName: team == null ? null : '${team['name'] ?? ''}',
      closed: j['closed'] == true,
      trees: _int(j['trees']),
      gross: j['gross'] is num ? (j['gross'] as num).toInt() : null,
      next: next == null
          ? null
          : EpNextTier(
              at: _int(next['at']),
              need: _int(next['need']),
              gain: next['gain'] is num ? (next['gain'] as num).toInt() : null,
            ),
    );
  }

  final String? teamName;
  final bool closed;
  final int trees;
  final int? gross;
  final EpNextTier? next;

  bool get hasTeam => teamName != null;
}
