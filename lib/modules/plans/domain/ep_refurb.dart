/// Tân trang đàn điện (API `omni-flow-docs/api/TNP_TAN_TRANG_DAN_DIEN.md`) — kiểu dữ liệu và hàm thuần
/// cho màn "Đàn điện" của app. Cùng luật với web (`omni-flow/src/modules/tasks/domain/ep-refurb.ts`).
library;

import 'package:flutter/foundation.dart' show immutable;

import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/search/omni_fold.dart';

/// Yêu cầu với cây của quy trình checklist (piano: Đàn điện). Trước Đợt 3b
/// là `enum {dung, k2, kall}`; nay là mã chuỗi theo gói ngành
/// (`workflows[flow=checklist].requests`, `04-QUY-TRINH.md` §5) — giữ tên
/// [name], hằng [dung] / [k2] / [kall] và [values] như enum cũ để chỗ dùng
/// không đổi. So sánh theo [name].
@immutable
final class EpRequest {
  const EpRequest(this.name);

  /// Mã lưu (`tasks.ep.request`, `requests.*` của `from-units`).
  final String name;

  static const dung = EpRequest('dung');
  static const k2 = EpRequest('k2');
  static const kall = EpRequest('kall');

  /// DỰ PHÒNG — ba yêu cầu gói `piano`, đúng thứ tự app viết trước Đợt 3b.
  /// Chỉ dùng khi API chưa gửi `industry.catalogs.workflows` (API cũ) hoặc
  /// gửi hỏng.
  static const pianoValues = [dung, k2, kall];

  /// Lựa chọn theo thứ tự hiển thị: yêu cầu của quy trình checklist của gói
  /// ([Vocab.catalogs]); vắng / hỏng → [pianoValues]. Không bao giờ rỗng.
  static List<EpRequest> get values =>
      switch (Vocab.catalogs.checklistRequests) {
        final keys? => [for (final k in keys) EpRequest(k)],
        null => pianoValues,
      };

  /// Yêu cầu mặc định (`default_request`); dự phòng [dung].
  static EpRequest get fallback =>
      switch (Vocab.catalogs.checklistDefaultRequest) {
        final k? => EpRequest(k),
        null => dung,
      };

  @override
  bool operator ==(Object other) => other is EpRequest && other.name == name;

  @override
  int get hashCode => name.hashCode;

  @override
  String toString() => 'EpRequest.$name';
}

/// Quy trình checklist của gói đang chọn là của gói `piano` (khoá
/// `ep_refurb`) hoặc API chưa gửi quy trình: giữ nguyên chữ "đàn điện" cũ.
bool get epPianoChecklist {
  final wf = Vocab.catalogs.workflowOf(IndustryFlow.checklist);
  return wf == null || wf.key == 'ep_refurb' || wf.name == null;
}

/// Tên màn checklist: piano "Đàn điện" (như trước); gói khác = tên quy trình
/// (`workflows[flow=checklist].name`, chung: "Xử lý hàng").
String get epScreenTitle => epPianoChecklist
    ? 'Đàn điện'
    : Vocab.catalogs.workflowOf(IndustryFlow.checklist)!.name!;

/// Tiêu đề màn tạo việc: piano "Tạo việc đàn điện"; gói khác "Tạo việc xử
/// lý hàng".
String get epCreateTitle {
  if (epPianoChecklist) return 'Tạo việc đàn điện';
  final name = epScreenTitle;
  return 'Tạo việc ${name.substring(0, 1).toLowerCase()}${name.substring(1)}';
}

/// Bốn tình trạng thợ chọn — đúng giá trị `mark` API nhận
/// (`EpRefurb::MARKS`, omni-flow-api `Domain/Support/EpRefurb.php:33-41`).
/// "Lỗi" (`error`) và "Không thấy" (`missing`) là HAI kết quả khác nhau: API
/// đếm riêng (`counts.error` / `counts.missing`, `EpRefurbWork.php:207-211`),
/// xác nhận cờ theo đúng tình trạng (`flag_confirmed.st`).
enum EpMark { todo, ready, error, missing }

/// Thanh lọc, đúng thứ tự web (`ep-refurb-page.tsx:384-413`): Tất cả · Chờ
/// admin kiểm tra · Chờ làm · Chờ duyệt · Lỗi · Không thấy · Đã xong tháng
/// này. `check` = chờ duyệt + Lỗi / Không thấy chưa xác nhận (DD-03); `done`
/// là danh sách khác (đã duyệt trong tháng). Lỗi và Không thấy tách hai tab
/// (bản cũ gộp thành "Có vấn đề").
enum EpFilter { all, check, todo, ready, error, missing, done }

extension EpFilterLabel on EpFilter {
  /// Bốn viên tình trạng lấy nhãn tình trạng của gói ([EpMarkLabel.label]).
  String get label => switch (this) {
    EpFilter.all => 'Tất cả',
    EpFilter.check => 'Chờ admin kiểm tra',
    EpFilter.todo => EpMark.todo.label,
    EpFilter.ready => EpMark.ready.label,
    EpFilter.error => EpMark.error.label,
    EpFilter.missing => EpMark.missing.label,
    EpFilter.done => 'Đã xong tháng này',
  };
}

/// DỰ PHÒNG — nhãn yêu cầu gói `piano` (`label`, `short`), đúng chữ app viết
/// trước Đợt 3b. Dùng khi danh mục `work_requests` vắng / thiếu mã / nhãn rỗng.
const epRequestPianoLabels = <String, (String, String)>{
  'dung': ('Dựng đàn', 'Dựng đàn'),
  'k2': ('Đóng kiện 2 đầu', 'Kiện 2 đầu'),
  'kall': ('Đóng kiện toàn bộ', 'Kiện toàn bộ'),
};

extension EpRequestLabel on EpRequest {
  /// `work_requests[].label`; dự phòng chữ piano, cuối cùng chính mã.
  String get label =>
      Vocab.catalogs.workRequestLabel(name) ??
      epRequestPianoLabels[name]?.$1 ??
      name;

  /// Nhãn ngắn cho dòng phụ và thanh chọn: `work_requests[].short ?? label`;
  /// dự phòng chữ piano.
  String get short =>
      Vocab.catalogs.workRequestShort(name) ??
      epRequestPianoLabels[name]?.$2 ??
      name;
}

/// DỰ PHÒNG — nhãn tình trạng gói `piano` (`label`, `choice`), đúng chữ app
/// viết trước Đợt 3b. Dùng khi `workflows[flow=checklist].marks` vắng / thiếu.
const epMarkPianoLabels = <EpMark, (String, String)>{
  EpMark.todo: ('Chờ làm', 'Chờ làm'),
  EpMark.ready: ('Chờ duyệt', 'Đã xong'),
  EpMark.error: ('Lỗi', 'Lỗi'),
  EpMark.missing: ('Không thấy', 'Không thấy'),
};

IndustryWorkflowMark? _markOf(EpMark m) =>
    Vocab.catalogs.workflowOf(IndustryFlow.checklist)?.marks[m.name];

extension EpMarkLabel on EpMark {
  /// Nhãn tình trạng trên danh sách (`marks[].label`).
  String get label => _markOf(this)?.label ?? epMarkPianoLabels[this]!.$1;

  /// Nhãn lựa chọn của thợ ở chi tiết ("Đã xong" thay "Chờ duyệt") —
  /// `marks[].choice ?? marks[].label`.
  String get choice {
    final m = _markOf(this);
    return m?.choice ?? m?.label ?? epMarkPianoLabels[this]!.$2;
  }
}

/// Mã yêu cầu đã lưu: thuộc lựa chọn của gói thì giữ, không thì yêu cầu mặc
/// định (piano: `dung`, như trước).
EpRequest _request(Object? v) =>
    EpRequest.values.where((e) => e.name == v).firstOrNull ??
    EpRequest.fallback;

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
    this.customerId,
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
    this.flagConfirmedByName,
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
    final flagBy = _str(flagCf['by']);
    final due = _str(j['due_date']);
    final st = _mark(mark['st']);
    final flagged = st == EpMark.error || st == EpMark.missing;
    final flagOk = flagged && flagCf['st'] == st.name;
    return EpRow(
      id: '${j['id'] ?? ''}',
      title: '${j['title'] ?? ''}',
      unitId: unit == null ? null : _str(unit['id']),
      maker: unit == null ? '' : '${unit['maker'] ?? ''}',
      model: unit == null ? '' : '${unit['model'] ?? ''}',
      serial: unit == null ? null : _str(unit['serial']),
      lotCode: unit == null ? null : _str(unit['lot_code']),
      customerName: unit == null ? null : _str(unit['customer_name']),
      // Khách của cây, thiếu thì của việc — gom "Ưu tiên cả đơn" khi cây chưa
      // có đơn (web `epGroupKey`).
      customerId:
          (unit == null ? null : _str(unit['customer_id'])) ??
          _str(j['customer_id']),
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
      flagConfirmedAt: flagOk ? (_str(flagCf['at']) ?? '') : null,
      flagConfirmedByName: flagOk && flagBy != null
          ? _str(names[flagBy])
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
  final String? customerId;

  /// Nơi cây đang ở (`unit.place`); `delivered` = đã giao khách — Mở lại bị
  /// khoá (API `EpRefurbWork.php:740`).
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
  final String? flagConfirmedByName;

  /// Cây đã giao khách: không mở lại được.
  bool get delivered => place == 'delivered';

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
    this.error,
    this.missing,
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
    error: j['error'] is num ? (j['error'] as num).toInt() : null,
    missing: j['missing'] is num ? (j['missing'] as num).toInt() : null,
    check: j['check'] is num ? (j['check'] as num).toInt() : null,
    unchecked: j['unchecked'] is num ? (j['unchecked'] as num).toInt() : null,
    doneMonth: _int(j['done_month']),
    doneToday: _int(j['done_today']),
  );

  final int all;
  final int todo;
  final int ready;

  /// Lỗi + Không thấy (ô "Lỗi · không thấy" của web). Thanh lọc dùng hai số
  /// riêng [error] / [missing].
  final int issue;

  /// Tab "Lỗi" / "Không thấy" (`EpRefurbWork::countOpen`); null = API cũ chưa
  /// tách — màn đếm từ dòng đang mở ([countOf]).
  final int? error;
  final int? missing;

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

  /// Số trên viên lọc [f]. Lỗi / Không thấy của API cũ đếm từ [open].
  int? countOf(EpFilter f, List<EpRow> open) => switch (f) {
    EpFilter.all => all,
    EpFilter.check => check,
    EpFilter.todo => todo,
    EpFilter.ready => ready,
    EpFilter.error =>
      error ?? open.where((r) => !r.done && r.mark == EpMark.error).length,
    EpFilter.missing =>
      missing ?? open.where((r) => !r.done && r.mark == EpMark.missing).length,
    EpFilter.done => doneMonth,
  };
}

/// Kết quả `POST /tasks/ep/confirm`: cây duyệt được, cờ Lỗi / Không thấy
/// vừa xác nhận (Đợt 3b), lý do cây bị bỏ qua.
typedef EpConfirmResult = ({
  int confirmed,
  int flagConfirmed,
  List<String> skippedReasons,

  /// Lượt duyệt có tính KPI đội không (K7 xuong-01); null = API không trả.
  bool? kpiCounted,
  String? kpiReason,
});

/// Lý do API bỏ qua một cây khi duyệt (`EpRefurbWork::confirm`) — chữ web
/// `ep.reason.*`.
String epSkipReason(String code) => switch (code) {
  'no_photo' => 'chưa có ảnh',
  'not_ready' => 'thợ chưa đánh dấu xong',
  'confirmed' => 'đã duyệt',
  'checked' => 'tình trạng đã được xác nhận',
  'locked' => 'việc đã khoá',
  _ => 'không tìm thấy',
};

/// Lý do lượt duyệt không tính KPI đội — chữ web `ep.kpiReason.*`.
String epKpiReason(String? code) => switch (code) {
  'not_confirmer' => 'người duyệt không thuộc nhóm xác nhận của đội',
  'no_team' => 'chưa có đội nào tính cột “Đã duyệt”',
  _ => 'không rõ lý do',
};

/// Chia lượt duyệt (K7 xuong-08, web `splitApprovable`): cây Chờ duyệt chưa
/// có ảnh KHÔNG gửi — API trả 200 kèm `skipped: no_photo`, dễ hiểu nhầm "đã
/// duyệt" — đếm riêng để báo. Cây khác vẫn gửi để API nói lý do của nó.
({List<String> ids, int noPhoto}) splitApprovable(Iterable<EpRow> rows) {
  final ids = <String>[];
  var noPhoto = 0;
  for (final r in rows) {
    if (!r.done && r.mark == EpMark.ready && r.photoCount == 0) {
      noPhoto++;
    } else {
      ids.add(r.id);
    }
  }
  return (ids: ids, noPhoto: noPhoto);
}

/// Cây duyệt được ngay: Chờ duyệt, chưa xong, có ít nhất một ảnh.
bool canApproveNow(EpRow r) =>
    !r.done && r.mark == EpMark.ready && r.photoCount > 0;

/// Thứ tự mới khi đưa lên đầu / thả giữa hai dòng (web `positionBetween`):
/// trung điểm; đầu danh sách = nhỏ nhất − 1000.
double positionBetween(double? before, double? after) {
  if (before == null && after == null) return 0;
  if (before == null) return after! - 1000;
  if (after == null) return before + 1000;
  return (before + after) / 2;
}

/// Nhóm "Ưu tiên cả đơn" (DD-18, web `epGroupKey`): cây cùng đơn; cây chưa có
/// đơn thì cùng khách; cây chưa bán thì không có nhóm.
String? epGroupKey(EpRow r) {
  if (r.order case final o?) return 'o:${o.id}';
  final c = r.customerId;
  return c == null ? null : 'c:$c';
}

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

/// Lọc theo thanh lọc + ô tìm (web `filterEpRows`). `done` đã là danh sách
/// riêng từ API. Lỗi và Không thấy là hai bộ lọc riêng.
List<EpRow> filterEpRows(List<EpRow> rows, EpFilter filter, String query) {
  final q = query.trim().toLowerCase();
  return rows.where((r) {
    final okFilter = switch (filter) {
      EpFilter.todo => r.mark == EpMark.todo,
      EpFilter.ready => r.mark == EpMark.ready,
      EpFilter.error => r.mark == EpMark.error,
      EpFilter.missing => r.mark == EpMark.missing,
      EpFilter.check => r.awaitingCheck,
      EpFilter.all || EpFilter.done => true,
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
      // Tên việc là bản chép lúc tạo: cây gắn Kho thì tìm theo tên cây (DD-04).
      if (r.unitId == null) r.title,
    ].whereType<String>().join(' ');
    return omniMatches(hay, q);
  }).toList();
}

// ── Lọc + sắp xếp theo cột (thiết kế viec-loc-cot, web `ep-col-view.ts`) ──

/// Cột lọc / sắp xếp được trên điện thoại (artifact viec-loc-cot): Cây đàn ·
/// Lô · Khách hàng · Yêu cầu · Hẹn giao · Tình trạng.
enum EpCol { unit, lot, customer, request, due, status }

extension EpColLabel on EpCol {
  String get label => switch (this) {
    EpCol.unit => '${Vocab.unitCap} đàn',
    EpCol.lot => 'Lô',
    EpCol.customer => 'Khách hàng',
    EpCol.request => 'Yêu cầu',
    EpCol.due => 'Hẹn giao',
    EpCol.status => 'Tình trạng',
  };
}

/// Giá trị hiển thị của một ô theo cột — dùng chung cho lọc, đếm, sắp xếp.
String epColValue(EpRow r, EpCol c) => switch (c) {
  EpCol.unit => r.name,
  EpCol.lot => r.lotCode ?? '—',
  EpCol.customer =>
    r.customerName == null
        ? 'Hàng chưa bán'
        : shortCustomerName(r.customerName),
  EpCol.request => r.request.short,
  EpCol.due =>
    r.dueDate == null || r.dueDate!.length < 10
        ? '—'
        : '${r.dueDate!.substring(8, 10)}/${r.dueDate!.substring(5, 7)}',
  EpCol.status => r.done ? 'Sẵn sàng' : r.mark.label,
};

/// Khoá sắp xếp: Hẹn giao theo ngày thật (không theo "dd/mm").
String _sortKey(EpRow r, EpCol c) =>
    c == EpCol.due ? (r.dueDate ?? '~') : epColValue(r, c);

/// Trạng thái lọc cột: giá trị bị bỏ tích theo cột + sắp xếp (null = thứ tự
/// ưu tiên). Giữ trong trang như web (không lưu máy).
class EpColView {
  const EpColView({this.hide = const {}, this.sort, this.desc = false});

  final Map<EpCol, Set<String>> hide;
  final EpCol? sort;
  final bool desc;

  bool get active => sort != null || hide.values.any((s) => s.isNotEmpty);

  /// Cột đang lọc hoặc sắp xếp (chấm trên viên cột).
  bool touches(EpCol c) => sort == c || (hide[c]?.isNotEmpty ?? false);

  EpColView withHide(EpCol c, Set<String> next) =>
      EpColView(hide: {...hide, c: next}, sort: sort, desc: desc);

  EpColView sorted(EpCol? c, {bool desc = false}) =>
      EpColView(hide: hide, sort: c, desc: desc);

  /// Lọc theo giá trị đã bỏ tích rồi sắp xếp (ổn định: trùng giữ thứ tự ưu tiên).
  List<EpRow> apply(List<EpRow> rows) {
    final cols = [
      for (final e in hide.entries)
        if (e.value.isNotEmpty) e.key,
    ];
    final kept = cols.isEmpty
        ? rows
        : rows
              .where(
                (r) => cols.every((c) => !hide[c]!.contains(epColValue(r, c))),
              )
              .toList();
    final s = sort;
    if (s == null) return kept;
    final indexed = [for (var i = 0; i < kept.length; i++) (i, kept[i])];
    indexed.sort((a, b) {
      final cmp = omniFold(
        _sortKey(a.$2, s),
      ).compareTo(omniFold(_sortKey(b.$2, s)));
      if (cmp != 0) return desc ? -cmp : cmp;
      return a.$1.compareTo(b.$1);
    });
    return [for (final e in indexed) e.$2];
  }
}

/// Giá trị của cột [c] trên [rows] kèm số cây, theo thứ tự chữ.
List<(String, int)> epColValues(List<EpRow> rows, EpCol c) {
  final counts = <String, int>{};
  final keys = <String, String>{};
  for (final r in rows) {
    final v = epColValue(r, c);
    counts[v] = (counts[v] ?? 0) + 1;
    keys[v] = _sortKey(r, c);
  }
  final out = counts.entries.map((e) => (e.key, e.value)).toList()
    ..sort((a, b) => omniFold(keys[a.$1]!).compareTo(omniFold(keys[b.$1]!)));
  return out;
}

/// Dòng hiện thêm gì (artifact viec-loc-cot "Hiện trên dòng"): lưu tại máy
/// như "Cột hiển thị" của web.
class EpRowShow {
  const EpRowShow({this.lot = true, this.markBy = false});

  final bool lot;
  final bool markBy;

  static const standard = EpRowShow();

  EpRowShow copyWith({bool? lot, bool? markBy}) =>
      EpRowShow(lot: lot ?? this.lot, markBy: markBy ?? this.markBy);
}

// ── Tạo việc (thiết kế viec-dien-tao, `GET /tasks/ep/candidates`) ──────────

/// Cây đàn điện trong kho cho "Tạo việc" (`EpRefurbWork::candidates`): kèm
/// đơn còn mở, yêu cầu hiệu lực trên đơn, việc đang mở / đã duyệt.
class EpCandidate {
  const EpCandidate({
    required this.id,
    this.maker = '',
    this.model = '',
    this.serial,
    this.lotCode,
    this.customerName,
    this.orderId,
    this.orderCode,
    this.orderCustomer,
    this.deliverOn,
    this.request,
    this.openTaskId,
    this.doneTaskId,
  });

  factory EpCandidate.fromJson(Map<String, dynamic> j) {
    final o = j['order'] is Map ? _map(j['order']) : null;
    final d = o == null ? null : _str(o['deliver_on']);
    return EpCandidate(
      id: '${j['id'] ?? ''}',
      maker: '${j['maker'] ?? ''}',
      model: '${j['model'] ?? ''}',
      serial: _str(j['serial']),
      lotCode: _str(j['lot_code']),
      customerName: _str(j['customer_name']),
      orderId: o == null ? null : _str(o['id']),
      orderCode: o == null ? null : _str(o['code']),
      orderCustomer: o == null ? null : _str(o['customer_name']),
      deliverOn: d != null && d.length >= 10 ? d.substring(0, 10) : null,
      request: EpRequest.values
          .where((e) => e.name == j['ep_request'])
          .firstOrNull,
      openTaskId: _str(j['open_task_id']),
      doneTaskId: _str(j['done_task_id']),
    );
  }

  final String id;
  final String maker;
  final String model;
  final String? serial;
  final String? lotCode;
  final String? customerName;
  final String? orderId;
  final String? orderCode;
  final String? orderCustomer;

  /// Hẹn giao của đơn (YYYY-MM-DD).
  final String? deliverOn;

  /// Yêu cầu tân trang đã đặt trên dòng đơn; null = theo mặc định.
  final EpRequest? request;
  final String? openTaskId;
  final String? doneTaskId;

  String get name => '$maker $model'.trim();

  /// Cây đã có việc đang mở (tạo lại sẽ bị `skipped`) hoặc đã duyệt (mở lại
  /// việc cũ, DD-01): không chọn được.
  bool get locked => openTaskId != null || doneTaskId != null;

  /// Chữ khoá dòng (web `ep.createDlg.inList` / `doneReopen`).
  String? get lockText => openTaskId != null
      ? 'đã có việc'
      : doneTaskId != null
      ? 'đã duyệt, mở lại ở tab Đã duyệt'
      : null;
}

/// Cây đã bán còn trong kho, gom theo đơn (thứ tự đơn theo lần đầu gặp) —
/// web `groupByOrder`.
List<
  ({String orderId, String? code, String? customer, List<EpCandidate> units})
>
epGroupByOrder(List<EpCandidate> units) {
  final map =
      <
        String,
        ({
          String orderId,
          String? code,
          String? customer,
          List<EpCandidate> units,
        })
      >{};
  for (final u in units) {
    final id = u.orderId;
    if (id == null) continue;
    final g = map.putIfAbsent(
      id,
      () => (
        orderId: id,
        code: u.orderCode,
        customer: u.orderCustomer ?? u.customerName,
        units: <EpCandidate>[],
      ),
    );
    g.units.add(u);
  }
  return map.values.toList();
}

/// Kết quả `POST /tasks/ep/from-units` (`meta`): số việc tạo + cây bỏ qua.
class EpCreateResult {
  const EpCreateResult({
    required this.created,
    this.taskIds = const [],
    this.skipped = 0,
    this.notElectric = 0,
    this.noRefurb = 0,
    this.notInStock = 0,
    this.confirmed = 0,
  });

  final int created;
  final List<String> taskIds;
  final int skipped;
  final int notElectric;
  final int noRefurb;
  final int notInStock;
  final int confirmed;

  /// Câu phụ của toast (chữ web `ep.createDlg.*`).
  String get extra => [
    if (notElectric > 0) '$notElectric ${Vocab.unit} đàn cơ bị bỏ qua.',
    if (noRefurb > 0)
      '$noRefurb ${Vocab.unit} không cần ${Vocab.refurb} bị bỏ qua.',
    if (notInStock > 0) '$notInStock ${Vocab.unit} đã giao bị bỏ qua.',
    if (skipped > 0) '$skipped ${Vocab.unit} đã có việc.',
    if (confirmed > 0)
      '$confirmed ${Vocab.unit} đã duyệt: mở lại việc cũ thay vì tạo việc mới.',
  ].join(' ');
}

/// Một dòng lịch sử của cây (`activity` loại `ep_*` của `GET /tasks/{id}`),
/// câu theo web `ep.hist.*`.
class EpHistoryEntry {
  const EpHistoryEntry({required this.text, this.at});

  final String text;
  final DateTime? at;

  static EpHistoryEntry? fromJson(Map<String, dynamic> a) {
    final type = '${a['type'] ?? ''}';
    if (!type.startsWith('ep_')) return null;
    final who = _str(a['user_name']) ?? 'Ai đó';
    final to = _str(a['to']) ?? '';
    String markText(String v) =>
        EpMark.values.where((m) => m.name == v).firstOrNull?.choice ?? v;
    String requestText(String v) => EpRequest(v).label;
    final text = switch (type) {
      'ep_mark' => '$who đánh dấu ${markText(to)}',
      'ep_note' => '$who ghi chú: $to',
      'ep_request' => '$who đổi yêu cầu sang ${requestText(to)}',
      'ep_confirmed' => '$who duyệt sẵn sàng',
      'ep_flag_confirmed' => '$who xác nhận ${markText(to)}',
      'ep_reopened' => '$who mở lại: $to',
      'ep_defect' => '$who ghi lỗi khách báo: $to',
      _ => type,
    };
    final at = _str(a['created_at']);
    return EpHistoryEntry(
      text: text,
      at: at == null ? null : DateTime.tryParse(at)?.toLocal(),
    );
  }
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
    this.today,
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
      today: j['today'] is num ? (j['today'] as num).toInt() : null,
    );
  }

  final String? teamName;
  final bool closed;
  final int trees;
  final int? gross;
  final EpNextTier? next;

  /// Cây được tính HÔM NAY — cùng nguồn với [trees] (K7 xuong-01); null =
  /// API cũ, màn dùng số của danh sách.
  final int? today;

  bool get hasTeam => teamName != null;
}
