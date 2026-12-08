import '../../../core/search/omni_fold.dart';
import '../../../core/utils/fx_money.dart';
import '../../../core/utils/json.dart';
import '../../inventory/domain/kho_files.dart';
import '../../inventory/domain/kho_lot_models.dart' show KhoSupplierAccount;
import '../../inventory/domain/kho_suppliers.dart' show KhoAcctDraft;
import 'nk_costs.dart' show nkMonthLocked;
import '../../../core/domain/industry_vocabulary.dart';
import 'nk_format.dart';
import 'nk_models.dart';
import 'nk_pay.dart' show nkMonthOf;

/// Đại lý hải quan (NK-6, artifact nk-fwd · nk-fwd-info · nk-fwd-form ·
/// nk-fwd-quotes · nk-quote-form · nk-fwd-del · nk-fwd-detail · nk-bill ·
/// nk-bill-pay, duyệt 07/12/2026) — chép web `forwarders-page.tsx`,
/// `forwarder-extras.tsx`, `forwarder-bills.tsx`; API `KhoForwarders.php`,
/// `NkForwarderRequest`, `NkBillRequest`, `NkBillPayRequest`. Thuần dữ liệu để
/// kiểm đơn vị.

/// Dịch vụ của đại lý (API `KhoForwarders::SERVICES`, nhãn web `fwd.svc.*`).
const nkFwdServices = <String, String>{
  'hq': 'Thủ tục hải quan',
  'cont': 'Kéo container về kho',
  'sea': 'Cước biển',
  'kho': 'Lưu kho, bốc xếp',
};

/// Giới hạn độ dài như `NkForwarderRequest` / `NkBillRequest`.
abstract final class NkFwdLimits {
  static const name = 160;
  static const short = 40;
  static const tax = 40;
  static const contact = 120;
  static const phone = 40;
  static const email = 160;
  static const ports = 200;
  static const address = 300;
  static const note = 2000;
  static const staff = 100000;
  static const biz = 1000;
  static const people = 20;
  static const personName = 120;
  static const personRole = 80;
  static const personPhone = 40;
  static const personEmail = 160;
  static const personZalo = 40;
  static const personNote = 300;
  static const accts = 10;
  static const quoteTitle = 160;
  static const quoteNote = 1000;
  static const lines = 50;
  static const lineName = 160;
  static const lineUnit = 60;
  static const lineNote = 300;
  static const files = 20;
  static const billNo = 60;
  static const billLots = 50;
  static const pays = 10;
}

/// Phí dịch vụ hải quan của một lô (`forwarder.stats.fee_by_lot[lotId]`):
/// phần bảng kê + trạng thái; [status] null = chưa có bảng kê.
class NkServiceFee {
  const NkServiceFee({this.vnd = 0, this.status, this.estimate = 0});

  factory NkServiceFee.fromJson(Map<String, dynamic> j) => NkServiceFee(
    vnd: j.intOr('vnd'),
    status: j.str('status'),
    estimate: j.intOr('estimate'),
  );

  final int vnd;

  /// `paid` | `planned` | null.
  final String? status;

  /// Khoản "dịch vụ hải quan" ước tính chưa trả mà bảng kê sẽ thay.
  final int estimate;

  bool get billed => status != null;
  bool get paid => status == 'paid';
}

/// Một người làm việc với công ty (`people[]`).
class NkFwdPerson {
  const NkFwdPerson({
    this.name = '',
    this.role = '',
    this.phone = '',
    this.email = '',
    this.zalo = '',
    this.note = '',
  });

  factory NkFwdPerson.fromJson(Map<String, dynamic> j) => NkFwdPerson(
    name: j.strOr('name', ''),
    role: j.strOr('role', ''),
    phone: j.strOr('phone', ''),
    email: j.strOr('email', ''),
    zalo: j.strOr('zalo', ''),
    note: j.strOr('note', ''),
  );

  final String name;
  final String role;
  final String phone;
  final String email;
  final String zalo;
  final String note;

  /// API bỏ dòng thiếu cả họ tên, điện thoại, email (thiết kế `lgForm`).
  bool get blank =>
      name.trim().isEmpty && phone.trim().isEmpty && email.trim().isEmpty;

  NkFwdPerson trimmed() => NkFwdPerson(
    name: name.trim(),
    role: role.trim(),
    phone: phone.trim(),
    email: email.trim(),
    zalo: zalo.trim(),
    note: note.trim(),
  );

  Map<String, Object?> toJson() => {
    'name': name,
    'role': role,
    'phone': phone,
    'email': email,
    'zalo': zalo,
    'note': note,
  };
}

/// Một khoản phí của báo giá.
class NkQuoteLine {
  const NkQuoteLine({required this.name, this.unit, this.price, this.note});

  factory NkQuoteLine.fromJson(Map<String, dynamic> j) => NkQuoteLine(
    name: j.strOr('name', ''),
    unit: j.str('unit'),
    price: j['price'] is num ? (j['price'] as num).round() : null,
    note: j.str('note'),
  );

  final String name;
  final String? unit;
  final int? price;
  final String? note;

  Map<String, Object?> toJson() => {
    'name': name,
    'unit': unit,
    'price': price,
    'note': note,
  };
}

/// Báo giá của đại lý (`quotes[]`): tên, ngày, hiệu lực, dòng phí, tệp.
class NkQuote {
  const NkQuote({
    this.id,
    this.title,
    this.date,
    this.valid,
    this.note,
    this.lines = const [],
    this.files = const [],
  });

  factory NkQuote.fromJson(Map<String, dynamic> j) => NkQuote(
    id: j.str('id'),
    title: j.str('title'),
    date: j.str('date'),
    valid: j.str('valid'),
    note: j.str('note'),
    lines: j.mapList('lines').map(NkQuoteLine.fromJson).toList(),
    files: j.mapList('files').map(KhoFile.fromJson).toList(),
  );

  final String? id;
  final String? title;

  /// Ngày báo giá / hiệu lực đến, `YYYY-MM-DD`.
  final String? date;
  final String? valid;
  final String? note;
  final List<NkQuoteLine> lines;
  final List<KhoFile> files;

  /// Tên hiện ra (web `fwd.quoteDefault`).
  String get label => title ?? 'Báo giá';

  /// Hết hiệu lực khi ngày hiệu lực đã qua (web `q.valid < today`).
  bool expiredOn(String today) => valid != null && valid!.compareTo(today) < 0;

  /// Thân gửi lại (web `quoteBody`).
  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'date': date,
    'valid': valid,
    'note': note,
    'lines': [for (final l in lines) l.toJson()],
    'files': [for (final f in files) f.toJson()],
  };
}

/// Một dòng tài khoản trả bảng kê.
class NkBillPay {
  const NkBillPay({this.accountId, required this.amount});

  factory NkBillPay.fromJson(Map<String, dynamic> j) =>
      NkBillPay(accountId: j.str('account_id'), amount: j.intOr('amount'));

  final String? accountId;
  final int amount;
}

/// Phần của một lô trong bảng kê.
typedef NkBillPart = ({String lotId, int amount});

/// Bảng kê phí của đại lý (`bills[]`).
class NkBill {
  const NkBill({
    required this.id,
    required this.date,
    required this.amount,
    this.no = '',
    this.status = 'planned',
    this.paidAt,
    this.pays = const [],
    this.accountId,
    this.splitBy = NkBillSplitBy.manual,
    this.split = const [],
  });

  factory NkBill.fromJson(Map<String, dynamic> j) => NkBill(
    id: j.strOr('id', ''),
    no: j.strOr('no', ''),
    date: j.strOr('date', ''),
    amount: j.intOr('amount'),
    status: j.strOr('status', 'planned'),
    paidAt: j.str('paid_at'),
    pays: j.mapList('pays').map(NkBillPay.fromJson).toList(),
    accountId: j.str('account_id'),
    splitBy: NkBillSplitBy.parse(j['split_by']),
    split: [
      for (final s in j.mapList('split'))
        (lotId: s.strOr('lot_id', ''), amount: s.intOr('amount')),
    ],
  );

  final String id;

  /// Ghi chú (số bảng kê, hoá đơn…) — API gọi `no`.
  final String no;

  /// Ngày báo phí `YYYY-MM-DD`.
  final String date;
  final int amount;

  /// `planned` (Còn nợ) | `paid`.
  final String status;
  final String? paidAt;
  final List<NkBillPay> pays;
  final String? accountId;
  final NkBillSplitBy splitBy;
  final List<NkBillPart> split;

  bool get paid => status == 'paid';

  /// Ngày của khoản lô (Đã trả → ngày trả) — dùng kiểm khoá sổ.
  String get moneyDate => paid ? (paidAt ?? date) : date;

  /// Thân "Bỏ ghi trả" (web `unpay`): giữ số, phần chia, ghi chú.
  Map<String, Object?> unpayBody() => {
    'id': id,
    'no': no,
    'date': date,
    'amount': amount,
    'status': 'planned',
    'split_by': splitBy.wire,
    'split': [
      for (final s in split) {'lot_id': s.lotId, 'amount': s.amount},
    ],
  };
}

/// Bốn thẻ đầu màn (`meta.summary` của `GET /nk/forwarders`).
class NkFwdSummary {
  const NkFwdSummary({
    this.activeLots = 0,
    this.activeCodes = const [],
    this.year,
    this.yearCostVnd,
    this.unassignedLots = 0,
    this.unassignedCodes = const [],
  });

  factory NkFwdSummary.fromJson(Map<String, dynamic> j) => NkFwdSummary(
    activeLots: j.intOr('active_lots'),
    activeCodes: j.strList('active_codes'),
    year: j['year'] is num ? (j['year'] as num).toInt() : null,
    yearCostVnd: j['year_cost_vnd'] is num
        ? (j['year_cost_vnd'] as num).round()
        : null,
    unassignedLots: j.intOr('unassigned_lots'),
    unassignedCodes: j.strList('unassigned_codes'),
  );

  final int activeLots;
  final List<String> activeCodes;
  final int? year;

  /// Thiếu `kho.cost` thì API bỏ.
  final int? yearCostVnd;
  final int unassignedLots;
  final List<String> unassignedCodes;
}

/// Đại lý hải quan (`GET /nk/forwarders`). [name] = tên viết tắt nếu có (tên
/// hiện ở bảng, ô chọn của lô); [fullName] = tên đơn vị. [off] = ngừng dùng:
/// không chọn mới ở lô.
class NkForwarder {
  const NkForwarder({
    required this.id,
    required this.name,
    String? fullName,
    this.short,
    this.off = false,
    this.feeByLot = const {},
    this.tax,
    this.contact,
    this.phone,
    this.email,
    this.ports,
    this.address,
    this.bank,
    this.accts = const [],
    this.staff,
    this.biz,
    this.services = const [],
    this.note,
    this.people = const [],
    this.quotes = const [],
    this.bills = const [],
    this.unpaid = 0,
    this.lots = 0,
    this.active = 0,
    this.received = 0,
    this.costVnd,
    this.perLot,
    this.byLot = const {},
    this.waitingCodes = const [],
  }) : fullName = fullName ?? name;

  factory NkForwarder.fromJson(Map<String, dynamic> j) {
    final st = j.child('stats');
    final fees = st.child('fee_by_lot');
    final byLot = st.child('by_lot');
    return NkForwarder(
      id: j.strOr('id', ''),
      name: j.str('short') ?? j.strOr('name', ''),
      fullName: j.strOr('name', ''),
      short: j.str('short'),
      off: j.flag('off'),
      feeByLot: {
        for (final e in fees.entries)
          if (e.value is Map)
            e.key: NkServiceFee.fromJson(
              Map<String, dynamic>.from(e.value as Map),
            ),
      },
      tax: j.str('tax'),
      contact: j.str('contact'),
      phone: j.str('phone'),
      email: j.str('email'),
      ports: j.str('ports'),
      address: j.str('address'),
      bank: j.str('bank'),
      accts: j.mapList('accts').map(KhoSupplierAccount.fromJson).toList(),
      staff: j['staff'] is num ? (j['staff'] as num).toInt() : null,
      biz: j.str('biz'),
      services: j.strList('services'),
      note: j.str('note'),
      people: j.mapList('people').map(NkFwdPerson.fromJson).toList(),
      quotes: j.mapList('quotes').map(NkQuote.fromJson).toList(),
      bills: j.mapList('bills').map(NkBill.fromJson).toList(),
      unpaid: j.intOr('unpaid'),
      lots: st['lots'] is num ? st.intOr('lots') : j.intOr('lots'),
      active: st.intOr('active'),
      received: st.intOr('received'),
      costVnd: st['cost_vnd'] is num ? (st['cost_vnd'] as num).round() : null,
      perLot: st['per_lot'] is num ? (st['per_lot'] as num).round() : null,
      byLot: {
        for (final e in byLot.entries)
          if (e.value is num) e.key: (e.value as num).round(),
      },
      waitingCodes: st.strList('waiting_codes'),
    );
  }

  final String id;
  final String name;
  final String fullName;
  final String? short;
  final bool off;

  /// Phí dịch vụ hải quan theo lô (thiếu `kho.cost` thì API bỏ).
  final Map<String, NkServiceFee> feeByLot;
  final String? tax;

  /// Người liên hệ chính.
  final String? contact;
  final String? phone;
  final String? email;
  final String? ports;
  final String? address;

  /// Tài khoản ghi kiểu cũ (chuỗi tự do) — chỉ còn khi chưa nhập [accts].
  final String? bank;
  final List<KhoSupplierAccount> accts;

  /// Số nhân sự công ty.
  final int? staff;

  /// Nghiệp vụ, lĩnh vực.
  final String? biz;
  final List<String> services;
  final String? note;
  final List<NkFwdPerson> people;
  final List<NkQuote> quotes;
  final List<NkBill> bills;

  /// Tiền bảng kê chưa trả (₫).
  final int unpaid;

  /// Số lô đã làm / đang xử lý (chưa về kho) / đã về kho.
  final int lots;
  final int active;
  final int received;

  /// Chi phí logistics các lô (₫) / TB một lô — thiếu `kho.cost` thì null.
  final int? costVnd;
  final int? perLot;

  /// Chi phí logistics từng lô (₫).
  final Map<String, int> byLot;

  /// Lô đã gán chưa có bảng kê ("Chờ báo phí").
  final List<String> waitingCodes;

  /// Người liên hệ: người chính, không có thì người đầu danh sách (web
  /// `contactOf`).
  String get contactName => contact ?? _first((p) => p.name) ?? '';
  String get contactPhone => phone ?? _first((p) => p.phone) ?? '';
  String get contactEmail => email ?? _first((p) => p.email) ?? '';

  /// Số Zalo: Zalo của người đầu tiên có, không thì số điện thoại liên hệ.
  String get contactZalo => _first((p) => p.zalo) ?? contactPhone;

  String? _first(String Function(NkFwdPerson p) of) {
    for (final p in people) {
      final v = of(p).trim();
      if (v.isNotEmpty) return v;
    }
    return null;
  }

  /// Báo giá mới nhất theo ngày (web `latest`).
  NkQuote? get latestQuote {
    if (quotes.isEmpty) return null;
    final sorted = [...quotes]
      ..sort((a, b) => (b.date ?? '').compareTo(a.date ?? ''));
    return sorted.first;
  }

  /// Bảng kê mới trước (web sắp theo ngày báo).
  List<NkBill> get billsNewest =>
      [...bills]..sort((a, b) => b.date.compareTo(a.date));

  int get unpaidBills => bills.where((b) => !b.paid).length;
}

/// Danh bạ + 4 thẻ của màn Đại lý hải quan.
typedef NkFwdPage = ({List<NkForwarder> rows, NkFwdSummary summary});

/// Đang dùng trước, rồi theo tên (web `byUseThenName`).
List<NkForwarder> nkFwdSorted(List<NkForwarder> rows) =>
    [...rows]..sort((a, b) {
      final c = (a.off ? 1 : 0) - (b.off ? 1 : 0);
      return c != 0 ? c : a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });

/// Ô tìm "Tìm đại lý, người liên hệ": tên, tên viết tắt, người liên hệ,
/// nhân sự, cảng — không dấu.
List<NkForwarder> nkFwdSearch(List<NkForwarder> rows, String q) {
  final t = q.trim();
  if (t.isEmpty) return rows;
  return [
    for (final f in rows)
      if (omniMatchesAny([
        f.name,
        f.fullName,
        f.contact,
        f.ports,
        for (final p in f.people) p.name,
      ], t))
        f,
  ];
}

/// Dòng phụ của đại lý trong danh sách: người liên hệ · số lô · đang xử lý ·
/// báo giá mới nhất (hết hiệu lực ghi ngày) · TB một lô.
String nkFwdLine(NkForwarder f, String today, {required bool cost}) {
  final q = f.latestQuote;
  return [
    if (f.contactName.isNotEmpty) f.contactName,
    '${NkFormat.number(f.lots)} lô đã làm',
    if (f.active > 0) '${NkFormat.number(f.active)} đang xử lý',
    if (q != null)
      q.expiredOn(today)
          ? 'Báo giá hết hiệu lực ${NkFormat.dayMonth(q.valid!)}'
          : q.label,
    if (cost && f.perLot != null) 'TB ${NkFormat.vnd(f.perLot!)} một lô',
  ].join(' · ');
}

/// Lý do không xoá được đại lý (API `KhoForwarders::delete`: còn lô gắn,
/// có bảng kê). App gộp cả hai lý do vào một câu (parity lệch 16). Null =
/// xoá được.
String? nkFwdDeleteBlock(NkForwarder f) {
  final lots = f.lots;
  final bills = f.bills.isNotEmpty;
  if (lots > 0 && bills) {
    return 'Đơn vị đã gắn với $lots lô và có bảng kê phí nên không xóa được. '
        'Hãy tích “Ngừng dùng”.';
  }
  if (lots > 0) {
    return 'Đơn vị đã gắn với $lots lô nên không xóa được. Hãy tích “Ngừng '
        'dùng”.';
  }
  if (bills) {
    return 'Đơn vị đã có bảng kê phí nên không xóa được. Hãy tích “Ngừng '
        'dùng”.';
  }
  return null;
}

// ---------------- form đại lý ----------------

/// Bản nháp form Thêm / Sửa đại lý — đủ ô web `ForwarderDialog`; [body] dựng
/// thân như web `submit` (báo giá sửa ở hồ sơ, không gửi ở đây).
class NkFwdDraft {
  const NkFwdDraft({
    this.name = '',
    this.short = '',
    this.tax = '',
    this.contact = '',
    this.phone = '',
    this.email = '',
    this.ports = '',
    this.address = '',
    this.staff = '',
    this.biz = '',
    this.services = const ['hq', 'cont'],
    this.note = '',
    this.off = false,
    this.people = const [NkFwdPerson()],
    this.accts = const [KhoAcctDraft()],
  });

  factory NkFwdDraft.of(NkForwarder f) => NkFwdDraft(
    name: f.fullName,
    short: f.short ?? '',
    tax: f.tax ?? '',
    contact: f.contact ?? '',
    phone: f.phone ?? '',
    email: f.email ?? '',
    ports: f.ports ?? '',
    address: f.address ?? '',
    staff: f.staff == null ? '' : '${f.staff}',
    biz: f.biz ?? '',
    services: f.services,
    note: f.note ?? '',
    off: f.off,
    people: f.people.isEmpty ? const [NkFwdPerson()] : f.people,
    accts: f.accts.isEmpty
        ? const [KhoAcctDraft()]
        : [for (final a in f.accts) KhoAcctDraft.of(a)],
  );

  final String name;
  final String short;
  final String tax;
  final String contact;
  final String phone;
  final String email;
  final String ports;
  final String address;

  /// Số nhân sự (chữ số).
  final String staff;
  final String biz;
  final List<String> services;
  final String note;
  final bool off;
  final List<NkFwdPerson> people;
  final List<KhoAcctDraft> accts;

  static final _emailRe = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  int? get staffValue {
    final t = staff.replaceAll(RegExp(r'\D'), '');
    return t.isEmpty ? null : int.tryParse(t);
  }

  /// Kiểm như API trước khi gửi; khoá = trường 422.
  Map<String, String> validate() => {
    if (name.trim().isEmpty) 'name': 'Nhập tên đơn vị.',
    if (email.trim().isNotEmpty && !_emailRe.hasMatch(email.trim()))
      'email': 'Email không hợp lệ.',
    if ((staffValue ?? 0) > NkFwdLimits.staff)
      'staff': 'Số nhân sự tối đa ${NkFormat.number(NkFwdLimits.staff)}.',
  };

  /// Thân `POST|PUT /nk/forwarders` (web `submit`, khả năng `nk.dot4`).
  Map<String, Object?> body() {
    String? nul(String v) => v.trim().isEmpty ? null : v.trim();
    return {
      'name': name.trim(),
      'short': nul(short),
      'phone': nul(phone),
      'email': nul(email),
      'address': nul(address),
      'note': nul(note),
      'off': off,
      'people': [
        for (final p in people)
          if (!p.blank) p.trimmed().toJson(),
      ],
      'tax': nul(tax),
      'contact': nul(contact),
      'ports': nul(ports),
      'accts': [
        for (final a in accts)
          if (a.no.trim().isNotEmpty)
            {
              'kind': a.kind,
              'no': a.no.trim(),
              'owner': nul(a.owner),
              'bank': nul(a.bank),
              'swift': nul(a.swift),
            },
      ],
      'staff': staffValue,
      'biz': nul(biz),
      'services': [
        for (final s in nkFwdServices.keys)
          if (services.contains(s)) s,
      ],
    };
  }
}

/// Lỗi báo giá trước khi lưu (web `QuoteDialog`): hiệu lực trước ngày báo
/// giá; cần ít nhất một khoản phí hoặc một tệp.
Map<String, String> nkQuoteProblems({
  required String? date,
  required String? valid,
  required List<NkQuoteLine> lines,
  required int files,
}) => {
  if (valid != null && date != null && valid.compareTo(date) < 0)
    'valid': 'Ngày hiệu lực không được trước ngày báo giá.',
  if (lines.every((l) => l.name.trim().isEmpty) && files == 0)
    'lines': 'Nhập ít nhất một khoản phí hoặc đính kèm tệp báo giá.',
};

/// Tên mặc định khi để trống (web `fwd.quoteDefaultDated`).
String nkQuoteDefaultTitle(String date) => 'Báo giá ${NkFormat.date(date)}';

// ---------------- bảng kê ----------------

/// Cách chia bảng kê (web `FBHOW`, API `NkBillRequest.split_by`).
enum NkBillSplitBy {
  equal('equal'),
  units('units'),
  value('value'),
  container('container'),
  manual('manual');

  const NkBillSplitBy(this.wire);

  final String wire;

  /// Nhãn — getter vì có từ vựng ngành (Vocab), không để trong đối số hằng.
  String get label => switch (this) {
    equal => 'Chia đều mỗi lô',
    units => 'Theo số ${Vocab.unit}',
    value => 'Theo tiền yên',
    container => 'Theo số container',
    manual => 'Tự nhập',
  };

  static NkBillSplitBy parse(Object? v) =>
      values.where((b) => b.wire == v).firstOrNull ?? manual;
}

/// Chia [total] theo trọng số (web `splitByWeight`): làm tròn xuống từng
/// phần, phần dư dồn vào phần cuối. Tổng trọng số ≤ 0 → toàn 0.
List<int> nkSplitByWeight(int total, List<num> weights) {
  final sum = weights.fold<num>(0, (a, w) => a + w);
  if (sum <= 0 || weights.isEmpty) return [for (final _ in weights) 0];
  final out = [for (final w in weights) (total * w / sum).floor()];
  out[out.length - 1] += total - out.fold<int>(0, (a, v) => a + v);
  return out;
}

/// Số container đếm từ ô Container của lô (web `containerCount`): số hiệu
/// chuẩn ISO (4 chữ + 6–7 số), không có thì đếm theo dấu phẩy / chấm phẩy /
/// xuống dòng.
int nkContainerCount(String? container) {
  final text = (container ?? '').trim();
  if (text.isEmpty) return 0;
  final iso = RegExp(r'[A-Za-z]{4}\s?\d{6,7}').allMatches(text).length;
  if (iso > 0) return iso;
  return text
      .split(RegExp(r'[,;\n]+'))
      .where((x) => x.trim().isNotEmpty)
      .length;
}

/// Số cây của lô kể cả hàng mới (web `unitsOf`).
int nkLotAllUnits(NkLot l) => l.units + l.newsQty;

/// Trọng số chia bảng kê. "Theo tiền yên": tiền hàng ngoại tệ của lô; đa
/// ngành Đợt 4 — khi các lô khác ngoại tệ ([mixedFx]) thì quy ra ₫ theo tỉ
/// lệ tạm của lô (round(fx × tỉ lệ ÷ 10^exponent)) để không so lẫn hai đơn
/// vị. Cùng một ngoại tệ (mọi lô ¥) giữ trọng số cũ.
num nkBillWeight(NkLot l, NkBillSplitBy by, {bool mixedFx = false}) =>
    switch (by) {
      NkBillSplitBy.equal => 1,
      NkBillSplitBy.units => nkLotAllUnits(l),
      NkBillSplitBy.value =>
        mixedFx
            ? FxMoney.toVnd(
                l.goodsYen ?? 0,
                l.rate ?? 0,
                exponent: l.fxExponent,
              )
            : l.goodsYen ?? 0,
      NkBillSplitBy.container => nkContainerCount(l.container),
      NkBillSplitBy.manual => 0,
    };

/// Lô gán đại lý, mới đặt trước (web `lotsOf`).
List<NkLot> nkFwdLots(NkForwarder f, List<NkLot> lots) => [
  for (final l in lots)
    if (l.forwarderId == f.id) l,
]..sort((a, b) => (b.orderedAt ?? '').compareTo(a.orderedAt ?? ''));

/// Lô đã có khoản bảng kê — mỗi lô chỉ chia một lần (web `billed`).
bool nkLotBilled(NkForwarder f, NkLot l) =>
    (f.feeByLot[l.id]?.billed ?? false) ||
    l.costs.any((c) => c.lock == NkCostLock.bill);

/// Lô đang về chưa gán đại lý (API `KhoForwarders::summary`: không đại lý,
/// chưa về kho, đã rời chặng đặt hàng).
List<NkLot> nkUnassignedLots(List<NkLot> lots) => [
  for (final l in lots)
    if (l.forwarderId == null &&
        l.stage != NkStage.received &&
        l.stage != NkStage.ordered)
      l,
];

/// Nhãn trạng thái lô (web `lots.status`): Đã chốt đơn · Đang về · Đã về kho.
String nkLotStatusLabel(NkLot l) => switch (l.stage) {
  NkStage.received => 'Đã về kho',
  NkStage.ordered => 'Đã chốt đơn',
  _ => 'Đang về',
};

/// Phép chia của "Nhập bảng kê phí" (web `BillDialog`): lô của đại lý, lô
/// đã có bảng kê bị khoá; phần chia theo cách chia; tổng phải bằng tổng phí.
class NkBillPlan {
  NkBillPlan({
    required this.forwarder,
    required List<NkLot> lots,
    required this.chosen,
    required this.by,
    required this.manual,
    required this.amount,
  }) : rows = nkFwdLots(forwarder, lots) {
    on = [
      for (final l in rows)
        if (chosen.contains(l.id) && !nkLotBilled(forwarder, l)) l,
    ];
    final mixedFx = on.map((l) => l.fxCurrency).toSet().length > 1;
    final auto = nkSplitByWeight(amount, [
      for (final l in on) nkBillWeight(l, by, mixedFx: mixedFx),
    ]);
    parts = [
      for (var i = 0; i < on.length; i++)
        (
          lotId: on[i].id,
          amount: by == NkBillSplitBy.manual
              ? (manual[on[i].id] ?? 0)
              : auto[i],
        ),
    ];
  }

  final NkForwarder forwarder;
  final Set<String> chosen;
  final NkBillSplitBy by;
  final Map<String, int> manual;
  final int amount;

  /// Lô gán đại lý (cả lô bị khoá).
  final List<NkLot> rows;

  /// Lô đang chọn, chưa có bảng kê.
  late final List<NkLot> on;
  late final List<NkBillPart> parts;

  /// Lô chọn sẵn khi mở: mọi lô chưa có bảng kê (web).
  static Set<String> defaults(NkForwarder f, List<NkLot> lots) => {
    for (final l in nkFwdLots(f, lots))
      if (!nkLotBilled(f, l)) l.id,
  };

  bool locked(NkLot l) => nkLotBilled(forwarder, l);

  int partOf(NkLot l) =>
      parts.where((p) => p.lotId == l.id).firstOrNull?.amount ?? 0;

  int get sum => parts.fold(0, (a, p) => a + p.amount);

  /// Tổng phí − đã chia.
  int get diff => amount - sum;

  /// Lỗi trước khi gửi (web `submit`): tổng phí, lô, tổng chia.
  String? get problem => amount <= 0
      ? 'Nhập tổng phí.'
      : parts.isEmpty
      ? 'Chọn ít nhất một lô.'
      : sum != amount
      ? 'Tổng phần chia ${NkFormat.vnd(sum)} chưa bằng tổng phí '
            '${NkFormat.vnd(amount)}.'
      : null;

  /// Câu tổng (web `fbf.total`): "2 lô · đã chia 18.500.000đ · lệch 0đ".
  String get totalLine =>
      '${parts.length} lô · đã chia ${NkFormat.vnd(sum)} · lệch '
      '${NkFormat.vnd(diff.abs())}';

  /// Thân `PUT /nk/forwarders/{id}/bills` (web: bảng kê mới luôn Chưa trả).
  Map<String, Object?> body({required String date, String? no}) => {
    'id': null,
    'no': (no ?? '').trim().isEmpty ? null : no!.trim(),
    'date': date,
    'amount': amount,
    'split_by': by.wire,
    'split': [
      for (final p in parts)
        if (p.amount > 0) {'lot_id': p.lotId, 'amount': p.amount},
    ],
  };
}

/// Một dòng tài khoản đang nhập ở "Ghi đã trả".
typedef NkPayRow = ({String? accountId, int amount});

/// Kiểm "Ghi đã trả" như API `NkBillPayRequest` + `KhoForwarders::payment`:
/// ngày ≤ hôm nay, không tháng khoá sổ, 1–10 dòng, mỗi dòng có tài khoản,
/// tổng = số tiền bảng kê. Khoá = trường 422 (`paid_at`, `pays`).
Map<String, String> nkBillPayProblems({
  required int amount,
  required String paidAt,
  required String today,
  required String? lockedThrough,
  required List<NkPayRow> rows,
}) {
  final used = rows.where((r) => r.amount > 0).toList();
  final sum = used.fold(0, (a, r) => a + r.amount);
  return {
    if (paidAt.isEmpty)
      'paid_at': 'Chọn ngày trả.'
    else if (paidAt.compareTo(today) > 0)
      'paid_at': 'Ngày trả chưa tới. Ghi khi đã trả thật.'
    else if (nkMonthLocked(paidAt, lockedThrough))
      'paid_at': nkPeriodLockedText(lockedThrough!),
    if (used.isEmpty)
      'pays': 'Nhập số tiền trả.'
    else if (used.length > NkFwdLimits.pays)
      'pays': 'Tối đa ${NkFwdLimits.pays} tài khoản.'
    else if (used.any((r) => (r.accountId ?? '').isEmpty))
      'pays': 'Chọn tài khoản cho từng dòng tiền trả.'
    else if (sum != amount)
      'pays': 'Tổng các tài khoản phải bằng ${NkFormat.vnd(amount)}.',
  };
}

/// Câu đủ / thiếu / thừa của "Ghi đã trả" (web `fwd.pay.enough|short|over`).
String nkPaySumLine(int amount, int sum) => sum == amount
    ? 'Đủ ${NkFormat.vnd(amount)}'
    : sum < amount
    ? 'Còn thiếu ${NkFormat.vnd(amount - sum)}'
    : 'Thừa ${NkFormat.vnd(sum - amount)}';

/// Câu khoá sổ của API (`kho.period_locked`).
String nkPeriodLockedText(String lockedThrough) =>
    'Sổ đã khóa đến hết tháng ${nkMonthOf(lockedThrough)}. Nhờ admin mở khóa '
    'ở Tài chính › Khóa sổ nếu cần sửa.';

/// Bảng kê đã trả trong tháng đã khoá sổ: API chặn bỏ ghi trả, sửa thanh
/// toán, xoá (`KhoForwarders::unfill` → `assertDateOpen`).
bool nkBillLocked(NkBill b, String? lockedThrough) =>
    b.paid && nkMonthLocked(b.moneyDate, lockedThrough);
