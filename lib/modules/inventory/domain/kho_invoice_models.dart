part of 'kho_out.dart';

// ---------------------------------------------------------------- Hóa đơn VAT

/// Thuế suất hóa đơn (API `KhoSalesInvoices::VAT_RATES`, nhãn web `vat.vr`).
const khoVatRates = <(String, String)>[
  ('10', '10%'),
  ('8', '8% (giảm thuế)'),
  ('5', '5%'),
  ('0', '0%'),
  ('kct', 'Không chịu thuế'),
];

String khoVatRateLabel(String? vr) =>
    khoVatRates.where((r) => r.$1 == vr).firstOrNull?.$2 ?? '';

/// Tình trạng hóa đơn (`none` · `created` · `issued` · `not_required`, nhãn web `vat.status`).
const khoInvoiceStatuses = <(String, String)>[
  ('none', 'Chưa xuất'),
  ('created', 'Đã tạo'),
  ('issued', 'Đã xuất'),
  ('not_required', 'Không xuất'),
];

/// Phạm vi "Hàng" của màn VAT (`scope`).
enum KhoInvoiceScope {
  all(null, 'Tất cả'),
  inStock('in', 'Đang trong kho'),
  out('out', 'Đã giao');

  const KhoInvoiceScope(this.wire, this.label);
  final String? wire;
  final String label;
}

/// Lọc của màn Xuất hóa đơn VAT (ô tìm, phạm vi, lô, tab tình trạng).
@immutable
class KhoInvoiceFilter {
  const KhoInvoiceFilter({
    this.q = '',
    this.scope = KhoInvoiceScope.all,
    this.lotId,
    this.status = 'none',
  });

  final String q;
  final KhoInvoiceScope scope;
  final String? lotId;

  /// Tab: `none` · `created` · `issued` · null (Tất cả).
  final String? status;

  Map<String, Object?> get params => {
    'q': q.trim().isEmpty ? null : q.trim(),
    'scope': scope.wire,
    'lot_id': lotId,
    'status': status,
  };

  KhoInvoiceFilter copyWith({
    String? q,
    KhoInvoiceScope? scope,
    Object? lotId = _keep,
    Object? status = _keep,
  }) => KhoInvoiceFilter(
    q: q ?? this.q,
    scope: scope ?? this.scope,
    lotId: identical(lotId, _keep) ? this.lotId : lotId as String?,
    status: identical(status, _keep) ? this.status : status as String?,
  );

  @override
  bool operator ==(Object other) =>
      other is KhoInvoiceFilter &&
      other.q == q &&
      other.scope == scope &&
      other.lotId == lotId &&
      other.status == status;

  @override
  int get hashCode => Object.hash(q, scope, lotId, status);
}

const _keep = Object();

/// Một cây của màn Xuất hóa đơn VAT (`GET /kho/invoices`).
@immutable
class KhoInvoiceRow {
  const KhoInvoiceRow({
    required this.id,
    this.brand = '',
    this.model = '',
    this.serial = '',
    this.kindId,
    this.lotId,
    this.lotCode,
    this.sale = '',
    this.orderId,
    this.customerName,
    this.invoiceJpy,
    this.byYen = false,
    this.rate,
    this.rateSet = false,
    this.lotRate,
    this.invoiceVnd,
    this.salePrice,
    this.invoice = KhoUnitInvoice.none,
    this.profit,
    this.fxCurrency = FxMoney.legacy,
  });

  factory KhoInvoiceRow.fromJson(Map<String, dynamic> j) => KhoInvoiceRow(
    id: j.strOr('id', ''),
    brand: j.strOr('brand', ''),
    model: j.strOr('model', ''),
    serial: j.strOr('serial', ''),
    kindId: j.str('kind_id'),
    lotId: j.str('lot_id'),
    lotCode: j.str('lot_code'),
    sale: j.strOr('sale', ''),
    orderId: j.str('order_id'),
    customerName: j.str('customer_name'),
    // Đa ngành Đợt 4: chỉ đọc `invoice_fx` / `by_fx`.
    invoiceJpy: j.dbl('invoice_fx')?.round(),
    byYen: j.flag('by_fx'),
    rate: j.dbl('rate'),
    rateSet: j.flag('rate_set'),
    lotRate: j.dbl('lot_rate'),
    invoiceVnd: j.dbl('invoice_vnd')?.round(),
    salePrice: j.dbl('sale_price')?.round(),
    invoice: KhoUnitInvoice.fromJson(j.child('invoice')),
    profit: j.dbl('profit')?.round(),
    fxCurrency: FxMoney.code(j['fx_currency']),
  );

  final String id;
  final String brand;
  final String model;
  final String serial;
  final String? kindId;
  final String? lotId;
  final String? lotCode;

  /// `available` · `reserved` · `delivered`.
  final String sale;
  final String? orderId;
  final String? customerName;

  /// Giá Invoice (JPY) — giá Yên khi chưa nhập Invoice ([byYen]).
  final int? invoiceJpy;
  final bool byYen;

  /// Tỉ giá xuất hóa đơn đang dùng; [rateSet] = đã điền (không theo lô).
  final double? rate;
  final bool rateSet;
  final double? lotRate;
  final int? invoiceVnd;
  final int? salePrice;
  final KhoUnitInvoice invoice;

  /// Lãi trên hóa đơn = giá xuất − giá Invoice (VNĐ).
  final int? profit;

  /// Ngoại tệ của giá Invoice (đa ngành Đợt 4; thiếu = JPY): [invoiceJpy] là
  /// đơn vị nhỏ của mã này, [rate] là ₫ / 1 đơn vị lớn.
  final String fxCurrency;

  String get name {
    final n = [brand, model].where((s) => s.isNotEmpty).join(' ');
    return n.isEmpty ? '—' : n;
  }

  bool get delivered => sale == 'delivered';
}

/// Một trang của màn VAT + ô số trên MỌI cây khớp lọc.
@immutable
class KhoInvoicePage {
  const KhoInvoicePage({
    this.rows = const [],
    this.total = 0,
    this.page = 1,
    this.counts = const {},
    this.kpi = const {},
    this.truncated = false,
    this.kpiFx = const {},
  });

  factory KhoInvoicePage.fromRaw(Map<String, dynamic> raw) {
    final meta = raw.child('meta');
    final rows = raw.mapList('data').map(KhoInvoiceRow.fromJson).toList();
    return KhoInvoicePage(
      rows: rows,
      total: meta.intOr('total', rows.length),
      page: meta.intOr('page', 1),
      counts: meta.countMap('counts'),
      kpi: meta.countMap('kpi'),
      truncated: meta.flag('truncated'),
      kpiFx: FxMoney.map(meta.child('kpi')['fx']),
    );
  }

  final List<KhoInvoiceRow> rows;
  final int total;
  final int page;

  /// `all` · `none` · `created` · `issued`.
  final Map<String, int> counts;

  /// `none_vnd` · `created_price` · `issued_price` · `jpy` · `vnd`.
  final Map<String, int> kpi;
  final bool truncated;

  /// `kpi.fx`: giá Invoice theo từng ngoại tệ (đa ngành Đợt 4; `jpy` chỉ
  /// cộng cây ¥). Rỗng ở API cũ.
  final Map<String, int> kpiFx;
}

/// Bản nháp của sheet "Tình trạng xuất hóa đơn" (web `InvoiceForm`).
@immutable
class KhoInvoiceDraft {
  const KhoInvoiceDraft({
    this.status = 'none',
    this.no = '',
    this.date = '',
    this.price,
    this.vr = '',
    this.note = '',
    this.rate = '',
  });

  /// Bản đầu từ hóa đơn đang có.
  factory KhoInvoiceDraft.of(KhoUnitInvoice inv, {double? rate}) =>
      KhoInvoiceDraft(
        status: inv.status,
        no: inv.no ?? '',
        date: inv.date ?? '',
        price: inv.price,
        vr: inv.vr ?? '',
        note: inv.note ?? '',
        rate: rate == null ? '' : khoRateText(rate),
      );

  final String status;
  final String no;
  final String date;
  final int? price;
  final String vr;
  final String note;

  /// Tỉ giá như người dùng gõ (`parseDecimalInput` đọc khi lưu).
  final String rate;

  bool get on => status == 'created' || status == 'issued';

  KhoInvoiceDraft copyWith({
    String? status,
    String? no,
    String? date,
    Object? price = _keep,
    String? vr,
    String? note,
    String? rate,
  }) => KhoInvoiceDraft(
    status: status ?? this.status,
    no: no ?? this.no,
    date: date ?? this.date,
    price: identical(price, _keep) ? this.price : price as int?,
    vr: vr ?? this.vr,
    note: note ?? this.note,
    rate: rate ?? this.rate,
  );
}

/// `172.5` → `172,5` (tỉ giá như web `fmtRate`: tối đa 4 số lẻ, bỏ số 0).
String khoRateText(double v) {
  var s = v.toStringAsFixed(4);
  s = s.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
  final parts = s.split('.');
  final whole = parts[0].replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => '.',
  );
  return parts.length > 1 ? '$whole,${parts[1]}' : whole;
}

/// Thân `PUT /kho/units/{id}/invoice`: CHỈ trường đã đổi (web `InvoiceForm`
/// — API sửa từng phần, trường không gửi giữ nguyên). [full] = biết giá
/// xuất / thuế suất / ghi chú đang có (thuế suất mặc định 10% khi bật).
/// [rate] đã đọc từ ô (`null` = trống); [rateChanged] = người dùng đã sửa ô.
Map<String, Object?> khoInvoiceChanges({
  required KhoInvoiceDraft init,
  required KhoInvoiceDraft draft,
  required String today,
  required bool full,
  double? rate,
  bool rateChanged = false,
}) {
  final body = <String, Object?>{};
  if (draft.status != init.status) body['status'] = draft.status;
  if (draft.on) {
    final date = draft.date.isEmpty ? today : draft.date;
    final vr = draft.vr.isEmpty && full ? '10' : draft.vr;
    if (draft.no.trim() != init.no) {
      body['no'] = draft.no.trim().isEmpty ? null : draft.no.trim();
    }
    if (date != init.date) body['date'] = date;
    if (draft.price != init.price) body['price'] = draft.price;
    if (vr != init.vr) body['vr'] = vr.isEmpty ? null : vr;
  }
  if (draft.note.trim() != init.note) {
    body['note'] = draft.note.trim().isEmpty ? null : draft.note.trim();
  }
  if (rateChanged) body['rate'] = rate;
  return body;
}

/// Số cây sẽ bị bỏ qua khi đánh dấu / bỏ đánh dấu vì tháng đã khoá sổ (như
/// API `KhoSalesInvoices::mark`): ngày hóa đơn thuộc tháng khoá, hoặc đánh
/// dấu đã xuất cây chưa có ngày khi tháng hiện tại đã khoá.
int khoInvoiceLockedCount(
  Iterable<KhoInvoiceRow> rows, {
  required bool issued,
  required String? lockedThrough,
  required String today,
}) {
  if (lockedThrough == null) return 0;
  var n = 0;
  for (final r in rows) {
    final date = r.invoice.date ?? '';
    if ((date.isNotEmpty && khoMonthLocked(date, lockedThrough)) ||
        (issued && date.isEmpty && khoMonthLocked(today, lockedThrough))) {
      n++;
    }
  }
  return n;
}
