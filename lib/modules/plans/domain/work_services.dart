import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/utils/json.dart';

/// Phiếu dịch vụ (VIEC-4, artifact viec-dv · viec-dv-tao · viec-dv-phieu ·
/// viec-dv-thu; web `kho/ui/app/services-page.tsx`; API
/// `KhoServiceTickets.php`). Logic thuần — không widget.

/// Dịch vụ (`KhoServiceTickets::KINDS`), nhãn `kho.json svc.kind.*`. Nhãn lấy
/// từ Gói ngành (`industry.catalogs.service_kinds`), thiếu thì chữ ở đây.
enum ServiceKind {
  tuning('tuning', 'Chỉnh âm'),
  repair('repair', 'Sửa chữa'),
  maintenance('maintenance', 'Vệ sinh, bảo dưỡng'),
  install('install', 'Lắp đặt, di dời'),
  other('other', 'Khác');

  const ServiceKind(this.wire, this._label);

  final String wire;

  /// Chữ dự phòng khi gói ngành không gửi nhãn (API cũ).
  final String _label;

  String get label => Vocab.catalogs.serviceKindLabel(wire) ?? _label;

  static ServiceKind of(String? wire) => ServiceKind.values.firstWhere(
    (k) => k.wire == wire,
    orElse: () => ServiceKind.other,
  );
}

/// Tình trạng phiếu (`KhoServiceTickets::STATUSES`), nhãn `svc.status.*`.
enum ServiceStatus {
  fresh('new', 'Mới'),
  scheduled('scheduled', 'Đã hẹn'),
  inProgress('in_progress', 'Đang làm'),
  done('done', 'Xong'),
  cancelled('cancelled', 'Hủy');

  const ServiceStatus(this.wire, this.label);

  final String wire;
  final String label;

  bool get open => this == fresh || this == scheduled || this == inProgress;

  static ServiceStatus of(String? wire) => ServiceStatus.values.firstWhere(
    (s) => s.wire == wire,
    orElse: () => ServiceStatus.fresh,
  );
}

/// Tab danh sách (`KhoServiceTickets::TABS`).
enum ServiceTab {
  open('open', 'Đang mở'),
  done('done', 'Đã xong'),
  all('all', 'Tất cả');

  const ServiceTab(this.wire, this.label);

  final String wire;
  final String label;
}

/// Lần thu tiền của phiếu (`paid`): một lần đủ phí.
class ServicePaid {
  const ServicePaid({
    required this.amount,
    required this.date,
    required this.accountId,
  });

  static ServicePaid? parse(Object? raw) {
    if (raw is! Map) return null;
    final j = raw.cast<String, dynamic>();
    return ServicePaid(
      amount: j.intOr('amount'),
      date: j.strOr('date', ''),
      accountId: j.strOr('account_id', ''),
    );
  }

  final int amount;
  final String date;
  final String accountId;
}

class ServiceTicket {
  const ServiceTicket({
    required this.id,
    required this.code,
    this.customerId,
    this.customerName,
    this.customerLabel,
    this.kind = ServiceKind.tuning,
    this.instrument,
    this.date,
    this.time,
    this.assigneeId,
    this.assigneeName,
    this.status = ServiceStatus.fresh,
    this.fee = 0,
    this.address,
    this.note,
    this.paid,
    this.materialCost,
  });

  factory ServiceTicket.fromJson(Map<String, dynamic> j) => ServiceTicket(
    id: j.strOr('id', ''),
    code: j.strOr('code', ''),
    customerId: j.str('customer_id'),
    customerName: j.str('customer_name'),
    customerLabel: j.str('customer_label'),
    kind: ServiceKind.of(j.str('kind')),
    instrument: j.str('instrument'),
    date: j.str('date'),
    time: j.str('time'),
    assigneeId: j.str('assignee_id'),
    assigneeName: j.str('assignee_name'),
    status: ServiceStatus.of(j.str('status')),
    fee: j.intOr('fee'),
    address: j.str('address'),
    note: j.str('note'),
    paid: ServicePaid.parse(j['paid']),
    // Chỉ người có `kho.cost` nhận khoá này.
    materialCost: j['material_cost'] == null ? null : j.intOr('material_cost'),
  );

  final String id;
  final String code;
  final String? customerId;

  /// Tên gõ tay khi khách chưa có trong danh sách.
  final String? customerName;

  /// Tên hiển thị: hồ sơ khách hoặc tên gõ tay (API `decorate`).
  final String? customerLabel;
  final ServiceKind kind;
  final String? instrument;

  /// `YYYY-MM-DD`.
  final String? date;

  /// `HH:mm`.
  final String? time;
  final String? assigneeId;
  final String? assigneeName;
  final ServiceStatus status;
  final int fee;
  final String? address;
  final String? note;
  final ServicePaid? paid;
  final int? materialCost;

  String get customer => customerLabel ?? customerName ?? '—';

  /// Xong, có tiền thu khách, chưa thu (`svc.paidNo`).
  bool get unpaid => status == ServiceStatus.done && fee > 0 && paid == null;
}

/// Người làm chọn được (`people` của `GET /kho/services`).
class ServicePerson {
  const ServicePerson({required this.userId, required this.name, this.team});

  factory ServicePerson.fromJson(Map<String, dynamic> j) => ServicePerson(
    userId: j.strOr('user_id', ''),
    name: j.strOr('name', ''),
    team: j.str('team'),
  );

  final String userId;
  final String name;
  final String? team;

  /// "Tuấn · Đội đàn cơ" như ô chọn của web.
  String get label => team == null ? name : '$name · $team';
}

/// Quyền theo API (`can`): sửa / tạo (`work.services`), xoá + thu tiền
/// (`work.services.manage`), xem vật tư (`kho.cost`).
class ServiceCan {
  const ServiceCan({
    this.write = false,
    this.manage = false,
    this.cost = false,
  });

  factory ServiceCan.fromJson(Map<String, dynamic> j) => ServiceCan(
    write: j.flag('write'),
    manage: j.flag('manage'),
    cost: j.flag('cost'),
  );

  final bool write;
  final bool manage;
  final bool cost;
}

/// Bốn ô số + số cạnh tab (`stats`).
class ServiceStats {
  const ServiceStats({
    this.open = 0,
    this.doneMonth = 0,
    this.revenueMonth = 0,
    this.unpaid = 0,
    this.unpaidAmount = 0,
    this.done = 0,
    this.all = 0,
  });

  factory ServiceStats.fromJson(Map<String, dynamic> j) => ServiceStats(
    open: j.intOr('open'),
    doneMonth: j.intOr('done_month'),
    revenueMonth: j.intOr('revenue_month'),
    unpaid: j.intOr('unpaid'),
    unpaidAmount: j.intOr('unpaid_amount'),
    done: j.intOr('done'),
    all: j.intOr('all'),
  );

  final int open;
  final int doneMonth;
  final int revenueMonth;
  final int unpaid;
  final int unpaidAmount;
  final int done;
  final int all;

  int countOf(ServiceTab tab) => switch (tab) {
    ServiceTab.open => open,
    ServiceTab.done => done,
    ServiceTab.all => all,
  };
}

/// Một lượt `GET /kho/services` (đã gộp các trang đã tải).
class ServicePage {
  const ServicePage({
    this.rows = const [],
    this.stats = const ServiceStats(),
    this.people = const [],
    this.can = const ServiceCan(),
    this.lastPage = 1,
    this.page = 1,
  });

  factory ServicePage.fromRaw(Map<String, dynamic> raw) {
    final meta = raw['meta'] is Map
        ? (raw['meta'] as Map).cast<String, dynamic>()
        : const <String, dynamic>{};
    return ServicePage(
      rows: raw.mapList('data').map(ServiceTicket.fromJson).toList(),
      stats: ServiceStats.fromJson(raw.child('stats')),
      people: raw.mapList('people').map(ServicePerson.fromJson).toList(),
      can: ServiceCan.fromJson(raw.child('can')),
      lastPage: meta.intOr('last_page', 1),
      page: meta.intOr('page', 1),
    );
  }

  final List<ServiceTicket> rows;
  final ServiceStats stats;
  final List<ServicePerson> people;
  final ServiceCan can;
  final int lastPage;
  final int page;

  bool get hasMore => page < lastPage;

  /// Nối trang sau vào trang đang có (số, quyền lấy của lượt mới nhất).
  ServicePage append(ServicePage next) => ServicePage(
    rows: [...rows, ...next.rows],
    stats: next.stats,
    people: next.people,
    can: next.can,
    lastPage: next.lastPage,
    page: next.page,
  );
}

/// Một nhóm trên danh sách phiếu: "Chờ thu tiền" (kèm tổng) hoặc một ngày hẹn.
class ServiceGroup {
  const ServiceGroup(this.key, this.title, this.rows, {this.sum});

  final String key;
  final String title;
  final List<ServiceTicket> rows;
  final int? sum;
}

/// "Hôm nay · 08/12", "Ngày mai · 09/12", "Thứ Năm · 10/12" — tên ngày theo
/// lịch VN; [today] `YYYY-MM-DD`.
String workDayTitle(String ymd, String today) {
  final d = DateTime.tryParse('${ymd}T00:00:00Z');
  final t = DateTime.tryParse('${today}T00:00:00Z');
  if (d == null || t == null) return ymd;
  final dm = workDm(ymd);
  final diff = d.difference(t).inDays;
  final name = switch (diff) {
    0 => 'Hôm nay',
    1 => 'Ngày mai',
    -1 => 'Hôm qua',
    _ => workWeekday(d),
  };
  return '$name · $dm';
}

/// "Thứ Hai" … "Chủ nhật".
String workWeekday(DateTime d) => switch (d.weekday) {
  DateTime.monday => 'Thứ Hai',
  DateTime.tuesday => 'Thứ Ba',
  DateTime.wednesday => 'Thứ Tư',
  DateTime.thursday => 'Thứ Năm',
  DateTime.friday => 'Thứ Sáu',
  DateTime.saturday => 'Thứ Bảy',
  _ => 'Chủ nhật',
};

/// `YYYY-MM-DD` → `dd/MM`.
String workDm(String? ymd) => ymd == null || ymd.length < 10
    ? ''
    : '${ymd.substring(8, 10)}/${ymd.substring(5, 7)}';

/// `YYYY-MM-DD` → `dd/MM/yyyy`.
String workDmy(String? ymd) => ymd == null || ymd.length < 10
    ? ''
    : '${ymd.substring(8, 10)}/${ymd.substring(5, 7)}/${ymd.substring(0, 4)}';

/// "Thứ Năm, 10/12 · 09:00" cho ô "Ngày, giờ hẹn".
String workDateTimeText(String? ymd, String? time) {
  if (ymd == null || ymd.length < 10) return time ?? '';
  final d = DateTime.tryParse('${ymd}T00:00:00Z');
  final day = d == null ? workDmy(ymd) : '${workWeekday(d)}, ${workDm(ymd)}';
  return time == null || time.isEmpty ? day : '$day · $time';
}

/// Danh sách phiếu thành nhóm: phiếu Xong chưa thu tiền lên đầu ("Chờ thu
/// tiền" kèm tổng), còn lại theo ngày hẹn (gần trước), "Chưa hẹn ngày" cuối.
/// Trong một ngày: theo giờ. Thứ tự của API giữ nguyên khi bằng nhau.
List<ServiceGroup> groupServices(List<ServiceTicket> rows, String today) {
  final unpaid = rows.where((r) => r.unpaid).toList();
  final rest = rows.where((r) => !r.unpaid).toList();
  final byDay = <String, List<ServiceTicket>>{};
  final noDay = <ServiceTicket>[];
  for (final r in rest) {
    final d = r.date;
    if (d == null || d.length < 10) {
      noDay.add(r);
    } else {
      (byDay[d.substring(0, 10)] ??= []).add(r);
    }
  }
  final days = byDay.keys.toList()..sort();
  return [
    if (unpaid.isNotEmpty)
      ServiceGroup(
        'unpaid',
        'Chờ thu tiền',
        unpaid,
        sum: unpaid.fold<int>(0, (s, r) => s + r.fee),
      ),
    for (final d in days)
      ServiceGroup(
        d,
        workDayTitle(d, today),
        [...byDay[d]!]..sort((a, b) => (a.time ?? '').compareTo(b.time ?? '')),
      ),
    if (noDay.isNotEmpty) ServiceGroup('none', 'Chưa hẹn ngày', noDay),
  ];
}

/// Nhãn tình trạng trên dòng: phiếu Xong chưa thu tiền ghi rõ "Xong · chưa
/// thu"; đã thu ghi "Đã thu".
String serviceRowStatus(ServiceTicket t) => t.unpaid
    ? 'Xong · chưa thu'
    : t.paid != null
    ? 'Đã thu'
    : t.status.label;

/// Thân gửi `POST` / `PUT /kho/services` — đúng tập ô web gửi
/// (`ServiceTicketDialog.submit`). Phiếu đã thu không gửi tình trạng, số tiền
/// (API khoá). Khách trong danh sách thì bỏ tên gõ tay.
Map<String, Object?> serviceBody({
  required String? customerId,
  required String customerName,
  required ServiceKind kind,
  required String instrument,
  required String? date,
  required String? time,
  required String? assigneeId,
  required String address,
  required String note,
  required ServiceStatus status,
  required int fee,
  required bool paid,
}) {
  String? blank(String v) => v.trim().isEmpty ? null : v.trim();
  final hasCustomer = customerId != null && customerId.isNotEmpty;
  return {
    'customer_id': hasCustomer ? customerId : null,
    'customer_name': hasCustomer ? null : blank(customerName),
    'kind': kind.wire,
    'instrument': blank(instrument),
    'date': date == null || date.isEmpty ? null : date,
    'time': time == null || time.isEmpty ? null : time,
    'assignee_id': assigneeId == null || assigneeId.isEmpty ? null : assigneeId,
    'address': blank(address),
    'note': blank(note),
    if (!paid) ...{'status': status.wire, 'fee': fee},
  };
}

/// Lỗi trước khi gửi, cùng câu với web / API (`svc_customer_required`):
/// chưa chọn khách và chưa ghi tên → lỗi dưới ô tên khách.
String? serviceCustomerError(String? customerId, String customerName) =>
    (customerId == null || customerId.isEmpty) && customerName.trim().isEmpty
    ? 'Chọn hoặc ghi tên khách.'
    : null;

/// Thu tiền được: quyền `work.services.manage`, phiếu Xong, có phí, chưa thu
/// (API `collect`; web `canCollect`).
bool canCollectService(ServiceTicket t, ServiceCan can) =>
    can.manage && t.paid == null && t.status == ServiceStatus.done && t.fee > 0;

/// Tài khoản nhận tiền (`GET /kho/money-accounts`, rút gọn).
class WorkMoneyAccount {
  const WorkMoneyAccount({required this.id, required this.name});

  factory WorkMoneyAccount.fromJson(Map<String, dynamic> j) =>
      WorkMoneyAccount(id: j.strOr('id', ''), name: j.strOr('name', ''));

  final String id;
  final String name;
}

/// Ngày `YYYY-MM-DD` thuộc tháng đã khoá sổ ([lockedThrough] `YYYY-MM`).
bool workMonthLocked(String? ymd, String? lockedThrough) =>
    lockedThrough != null &&
    lockedThrough.length >= 7 &&
    ymd != null &&
    ymd.length >= 7 &&
    ymd.substring(0, 7).compareTo(lockedThrough.substring(0, 7)) <= 0;

/// Câu khoá sổ của API (`lang/vi/kho.php` `period_locked`).
String workPeriodLockedText(String lockedThrough) {
  final p = lockedThrough.split('-');
  final month = p.length >= 2
      ? '${int.tryParse(p[1]) ?? p[1]}/${p[0]}'
      : lockedThrough;
  return 'Sổ đã khóa đến hết tháng $month. Nhờ admin mở khóa ở Tài chính › '
      'Khóa sổ nếu cần sửa.';
}
