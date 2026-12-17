import '../../../core/utils/json.dart';
import 'work_services.dart';

/// Giao hàng và lắp đặt (VIEC-4, artifact viec-giao · viec-giao-chuyen ·
/// viec-giao-chon-xe · viec-giao-xe; web `kho/ui/app/deliveries-page.tsx`;
/// API `KhoDeliveries.php`). Logic thuần — không widget.

/// Tình trạng chuyến (`KhoDeliveries::STATUSES`), nhãn `dlv.status.*`.
enum DeliveryStatus {
  unscheduled('unscheduled', 'Chưa hẹn'),
  scheduled('scheduled', 'Đã hẹn'),
  shipping('shipping', 'Đang giao'),
  delivered('delivered', 'Đã giao'),
  issue('issue', 'Có sự cố');

  const DeliveryStatus(this.wire, this.label);

  final String wire;
  final String label;

  static DeliveryStatus of(String? wire) => DeliveryStatus.values.firstWhere(
    (s) => s.wire == wire,
    orElse: () => DeliveryStatus.unscheduled,
  );
}

/// Tab (`KhoDeliveries::TABS`).
enum DeliveryTab {
  pending('pending', 'Chờ giao'),
  done('done', 'Đã giao 14 ngày');

  const DeliveryTab(this.wire, this.label);

  final String wire;
  final String label;
}

/// Ghi chú chuyến: API nhận ≤ 1000 ký tự (`saveDelivery` `note max:1000`).
const kDeliveryNoteMax = 1000;

/// Danh sách nhà xe: tối đa 200 (`KhoDeliveries::CARRIERS_MAX`).
const kCarriersMax = 200;

/// Một đơn, hoặc một đợt giao của đơn chia đợt, trên bảng giao cùng lịch xe.
class DeliveryRow {
  const DeliveryRow({
    required this.orderId,
    this.code,
    this.shipped = false,
    this.customerName,
    this.deliverOn,
    this.deliveredOn,
    this.items = const [],
    this.itemsMore = 0,
    this.date,
    this.time,
    this.carrier,
    this.fare = 0,
    this.status = DeliveryStatus.unscheduled,
    this.crew,
    this.address,
    this.note,
    this.expenseRecorded = false,
    this.overdue = false,
    this.batchNo,
    this.batchCount = 0,
  });

  factory DeliveryRow.fromJson(Map<String, dynamic> j) => DeliveryRow(
    orderId: j.strOr('order_id', ''),
    code: j.str('code'),
    shipped: j.flag('shipped'),
    customerName: j.str('customer_name'),
    deliverOn: j.str('deliver_on'),
    deliveredOn: j.str('delivered_on'),
    items: j.strList('items'),
    itemsMore: j.intOr('items_more'),
    date: j.str('date'),
    time: j.str('time'),
    carrier: j.str('carrier'),
    fare: j.intOr('fare'),
    status: DeliveryStatus.of(j.str('status')),
    crew: j.str('crew'),
    address: j.str('address'),
    note: j.str('note'),
    expenseRecorded: j.flag('expense_recorded'),
    overdue: j.flag('overdue'),
    batchNo: j['batch_no'] == null ? null : j.intOr('batch_no'),
    batchCount: j.intOr('batch_count'),
  );

  final String orderId;
  final String? code;
  final bool shipped;
  final String? customerName;

  /// Ngày hẹn khách của đơn.
  final String? deliverOn;
  final String? deliveredOn;
  final List<String> items;
  final int itemsMore;

  /// Ngày, giờ của chuyến xe.
  final String? date;
  final String? time;
  final String? carrier;
  final int fare;
  final DeliveryStatus status;
  final String? crew;
  final String? address;
  final String? note;
  final bool expenseRecorded;
  final bool overdue;

  /// Đợt giao của dòng (đơn chia đợt) và tổng số đợt; null = đơn giao một lần.
  final int? batchNo;
  final int batchCount;

  /// "DH-0241 · đợt 2/3".
  String? get codeText =>
      batchNo == null ? code : [?code, 'đợt $batchNo/$batchCount'].join(' · ');

  /// Khoá dòng: một đơn chia đợt có nhiều dòng.
  String get rowKey => batchNo == null ? orderId : '$orderId-$batchNo';

  /// "ROLAND HP704, KAWAI CA48A +1".
  String get itemsText {
    final base = items.take(2).join(', ');
    if (itemsMore <= 0) return base;
    return base.isEmpty ? '+$itemsMore' : '$base +$itemsMore';
  }
}

class DeliveryStats {
  const DeliveryStats({
    this.pending = 0,
    this.unscheduled = 0,
    this.today = 0,
    this.fareMonth = 0,
    this.done = 0,
  });

  factory DeliveryStats.fromJson(Map<String, dynamic> j) => DeliveryStats(
    pending: j.intOr('pending'),
    unscheduled: j.intOr('unscheduled'),
    today: j.intOr('today'),
    fareMonth: j.intOr('fare_month'),
    done: j.intOr('done'),
  );

  final int pending;
  final int unscheduled;
  final int today;
  final int fareMonth;
  final int done;

  int countOf(DeliveryTab tab) => tab == DeliveryTab.done ? done : pending;
}

/// `can` của `GET /kho/deliveries`: lưu chuyến (`work.deliveries`), sửa
/// danh sách nhà xe (`work.deliveries.manage`).
class DeliveryCan {
  const DeliveryCan({this.write = false, this.manage = false});

  factory DeliveryCan.fromJson(Map<String, dynamic> j) =>
      DeliveryCan(write: j.flag('write'), manage: j.flag('manage'));

  final bool write;
  final bool manage;
}

class DeliveryPage {
  const DeliveryPage({
    this.rows = const [],
    this.stats = const DeliveryStats(),
    this.carriers = const [],
    this.can = const DeliveryCan(),
    this.page = 1,
    this.lastPage = 1,
  });

  factory DeliveryPage.fromRaw(Map<String, dynamic> raw) {
    final meta = raw.child('meta');
    return DeliveryPage(
      rows: raw.mapList('data').map(DeliveryRow.fromJson).toList(),
      stats: DeliveryStats.fromJson(raw.child('stats')),
      carriers: raw.strList('carriers'),
      can: DeliveryCan.fromJson(raw.child('can')),
      page: meta.intOr('page', 1),
      lastPage: meta.intOr('last_page', 1),
    );
  }

  final List<DeliveryRow> rows;
  final DeliveryStats stats;
  final List<String> carriers;
  final DeliveryCan can;
  final int page;
  final int lastPage;

  bool get hasMore => page < lastPage;

  DeliveryPage append(DeliveryPage next) => DeliveryPage(
    rows: [...rows, ...next.rows],
    stats: next.stats,
    carriers: next.carriers,
    can: next.can,
    page: next.page,
    lastPage: next.lastPage,
  );
}

class DeliveryGroup {
  const DeliveryGroup(this.key, this.title, this.rows);

  final String key;
  final String title;
  final List<DeliveryRow> rows;
}

/// Bảng Chờ giao thành nhóm: ngày có chuyến (Hôm nay trước, theo ngày, theo
/// giờ), rồi "Chưa hẹn" (đơn chưa có ngày xe, trễ hẹn khách lên đầu). Tab Đã
/// giao: theo ngày giao (mới trước, như API).
List<DeliveryGroup> groupDeliveries(
  List<DeliveryRow> rows,
  String today, {
  required bool done,
}) {
  if (done) {
    final byDay = <String, List<DeliveryRow>>{};
    final order = <String>[];
    for (final r in rows) {
      final d = r.deliveredOn ?? r.date ?? '';
      if (!byDay.containsKey(d)) order.add(d);
      (byDay[d] ??= []).add(r);
    }
    return [
      for (final d in order)
        DeliveryGroup(
          d.isEmpty ? 'none' : d,
          d.length < 10 ? 'Đã giao' : workDayTitle(d, today),
          byDay[d]!,
        ),
    ];
  }
  final byDay = <String, List<DeliveryRow>>{};
  final unscheduled = <DeliveryRow>[];
  for (final r in rows) {
    final d = r.date;
    if (d == null || d.length < 10) {
      unscheduled.add(r);
    } else {
      (byDay[d.substring(0, 10)] ??= []).add(r);
    }
  }
  final days = byDay.keys.toList()..sort();
  unscheduled.sort((a, b) {
    if (a.overdue != b.overdue) return a.overdue ? -1 : 1;
    return (a.deliverOn ?? '9999').compareTo(b.deliverOn ?? '9999');
  });
  return [
    for (final d in days)
      DeliveryGroup(
        d,
        workDayTitle(d, today),
        [...byDay[d]!]..sort((a, b) => (a.time ?? '').compareTo(b.time ?? '')),
      ),
    if (unscheduled.isNotEmpty)
      DeliveryGroup('unscheduled', 'Chưa hẹn', unscheduled),
  ];
}

/// Dòng phụ của đơn trên bảng giao: chuyến đã hẹn "14:00 · Nhà xe · cước",
/// chưa hẹn "Hẹn khách 05/12 · trễ 3 ngày".
String deliveryRowSubtitle(
  DeliveryRow r,
  String today,
  String Function(int) vnd,
) {
  if (r.date != null) {
    final parts = [?r.time, ?r.carrier, if (r.fare > 0) vnd(r.fare)];
    return parts.isEmpty ? r.itemsText : parts.join(' · ');
  }
  final promised = r.deliverOn;
  if (promised == null || promised.length < 10) return r.itemsText;
  final text = 'Hẹn khách ${workDm(promised)}';
  if (!r.overdue) return text;
  final d = DateTime.tryParse('${promised.substring(0, 10)}T00:00:00Z');
  final t = DateTime.tryParse('${today}T00:00:00Z');
  final late = d == null || t == null ? 0 : t.difference(d).inDays;
  return late > 0 ? '$text · trễ $late ngày' : text;
}

/// Nhà xe gợi ý khi gõ (web `<datalist>`): chứa chữ gõ, không phân biệt hoa
/// thường. Trống → cả danh sách.
List<String> filterCarriers(List<String> carriers, String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return carriers;
  return carriers.where((c) => c.toLowerCase().contains(q)).toList();
}

/// Chữ gõ chưa trùng nhà xe nào (không phân biệt hoa thường) → hiện "Dùng …".
bool isNewCarrier(List<String> carriers, String query) {
  final q = query.trim().toLowerCase();
  return q.isNotEmpty && !carriers.any((c) => c.toLowerCase() == q);
}

/// Danh sách nhà xe gửi `PUT /kho/delivery-carriers` (như API `saveCarriers`):
/// bỏ khoảng trắng hai đầu, dòng trống, trùng (không phân biệt hoa thường),
/// cắt ở 200.
List<String> cleanCarriers(List<String> names) {
  final out = <String>[];
  for (final raw in names) {
    final n = raw.trim();
    if (n.isEmpty) continue;
    if (out.any((x) => x.toLowerCase() == n.toLowerCase())) continue;
    out.add(n);
  }
  return out.length > kCarriersMax ? out.sublist(0, kCarriersMax) : out;
}

/// Thân `PUT /kho/deliveries/{orderId}` — đúng tập ô web gửi
/// (`DeliveryDialog.submit`).
Map<String, Object?> deliveryBody({
  int? batchNo,
  required String? date,
  required String? time,
  required String carrier,
  required int fare,
  required DeliveryStatus status,
  required String crew,
  required String address,
  required String note,
}) {
  String? blank(String v) => v.trim().isEmpty ? null : v.trim();
  return {
    'batch_no': ?batchNo,
    'date': date == null || date.isEmpty ? null : date,
    'time': time == null || time.isEmpty ? null : time,
    'carrier': blank(carrier),
    'fare': fare,
    'status': status.wire,
    'crew': blank(crew),
    'address': blank(address),
    'note': blank(note),
  };
}

/// Khoá sổ trước khi gửi: cước > 0 sẽ ghi / sửa khoản chi Sổ chi phí đúng
/// ngày chuyến (không ngày thì hôm nay — API `save`). Ngày thuộc tháng đã
/// khoá → câu khoá sổ dưới ô Ngày (API trả `errors.date`). Chỉ khi khoản chi
/// sẽ đổi: chuyến chưa ghi cước, hoặc đổi cước / ngày / nhà xe.
String? deliveryLockError({
  required DeliveryRow before,
  required String? date,
  required int fare,
  required String carrier,
  required String today,
  required String? lockedThrough,
}) {
  if (lockedThrough == null || fare <= 0) return null;
  final changed =
      !before.expenseRecorded ||
      fare != before.fare ||
      (date ?? '') != (before.date ?? '') ||
      carrier.trim() != (before.carrier ?? '');
  if (!changed) return null;
  final day = date == null || date.isEmpty ? today : date;
  return workMonthLocked(day, lockedThrough)
      ? workPeriodLockedText(lockedThrough)
      : null;
}
