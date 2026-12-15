import 'package:intl/intl.dart';

import '../../../core/utils/fx_money.dart';
import '../../../core/utils/json.dart';
import 'nk_format.dart';

/// Báo cáo Nhập khẩu (NK-9, artifact nk-shipping · nk-ship-lots · nk-fx ·
/// nk-fx-pays · nk-supplier-report; web `shipping-page.tsx`, `fx-page.tsx`,
/// `supplier-report-page.tsx`; API `KhoImportReports`). Chỉ đọc: số do máy
/// chủ tính, app chỉ định dạng như web.

// ---------------------------------------------------------------- vận chuyển

/// Năm nhóm phí vận chuyển (`ImportRules::SHIPPING_CATS`), nhãn web
/// `import.json` `ship.cat.*` — đúng thứ tự cột web.
const nkShippingCats = <String, String>{
  'sea': 'Cước biển',
  'truck': 'Vận chuyển nội địa',
  'port': 'Phí cảng, lưu kho bãi',
  'customs_fee': 'Phí hải quan',
  'service': 'Phí dịch vụ, khai báo',
};

/// Công ty chưa ghi (web `ship.noForwarder`).
const nkNoForwarder = 'Chưa ghi';

Map<String, int> _byCat(Map<String, dynamic> j) {
  final raw = j.child('by_cat');
  return {for (final c in nkShippingCats.keys) c: raw.intOr(c)};
}

/// Một công ty vận chuyển (`forwarders[]` của `GET /nk/reports/shipping`).
class NkShipForwarder {
  const NkShipForwarder({
    this.id,
    this.name,
    this.lots = 0,
    this.units = 0,
    this.byCat = const {},
    this.total = 0,
    this.perLot,
    this.perUnit,
  });

  factory NkShipForwarder.fromJson(Map<String, dynamic> j) => NkShipForwarder(
    id: j.str('forwarder_id'),
    name: j.str('forwarder'),
    lots: j.intOr('lots'),
    units: j.intOr('units'),
    byCat: _byCat(j),
    total: j.intOr('total'),
    perLot: j['per_lot'] == null ? null : j.intOr('per_lot'),
    perUnit: j['per_unit'] == null ? null : j.intOr('per_unit'),
  );

  final String? id;
  final String? name;
  final int lots;

  /// Số món = cây + hàng mới.
  final int units;
  final Map<String, int> byCat;
  final int total;
  final int? perLot;
  final int? perUnit;

  String get label => name ?? nkNoForwarder;
}

/// Chi phí vận chuyển của một lô (`lots[]`).
class NkShipLot {
  const NkShipLot({
    required this.lotId,
    required this.code,
    this.forwarder,
    this.eta,
    this.units = 0,
    this.byCat = const {},
    this.total = 0,
    this.perUnit,
  });

  factory NkShipLot.fromJson(Map<String, dynamic> j) => NkShipLot(
    lotId: j.strOr('lot_id', ''),
    code: j.strOr('code', ''),
    forwarder: j.str('forwarder'),
    eta: j.str('eta'),
    units: j.intOr('units'),
    byCat: _byCat(j),
    total: j.intOr('total'),
    perUnit: j['per_unit'] == null ? null : j.intOr('per_unit'),
  );

  final String lotId;
  final String code;
  final String? forwarder;
  final String? eta;
  final int units;
  final Map<String, int> byCat;
  final int total;
  final int? perUnit;

  String get forwarderLabel => forwarder ?? nkNoForwarder;
}

class NkShipping {
  const NkShipping({this.forwarders = const [], this.lots = const []});

  factory NkShipping.fromJson(Map<String, dynamic> j) => NkShipping(
    forwarders: j.mapList('forwarders').map(NkShipForwarder.fromJson).toList(),
    lots: j.mapList('lots').map(NkShipLot.fromJson).toList(),
  );

  final List<NkShipForwarder> forwarders;
  final List<NkShipLot> lots;
}

/// Tiền của ô web `money()`: 0 / không có thì "—".
String nkMoneyOrDash(int? v) => v == null || v == 0 ? '—' : NkFormat.vnd(v);

/// Tên tệp "Xuất Excel" (web `exportRowsToExcel(…, "van-chuyen-nhap-khau")`).
const nkShippingExportFile = 'van-chuyen-nhap-khau.xlsx';

/// Dòng "Xuất Excel" — đúng cột web `exportXlsx`: Lô, Công ty, ETA, Số món, 5
/// nhóm phí, Tổng (₫), TB một món (₫).
List<Map<String, Object?>> nkShippingExportRows(List<NkShipLot> lots) => [
  for (final l in lots)
    <String, Object?>{
      'Lô': l.code,
      'Công ty': l.forwarderLabel,
      'ETA': l.eta == null ? '' : NkFormat.date(l.eta!),
      'Số món': l.units,
      for (final e in nkShippingCats.entries) e.value: l.byCat[e.key] ?? 0,
      'Tổng (₫)': l.total,
      'TB một món (₫)': l.perUnit ?? '',
    },
];

// ---------------------------------------------------------------- tỉ giá yên

/// Tỉ giá bình quân một tháng (`GET /nk/reports/fx`, mới nhất trước).
class NkFxMonth {
  const NkFxMonth({
    required this.month,
    this.count = 0,
    this.jpy = 0,
    this.vnd = 0,
    this.rate = 0,
    this.change,
    this.currency = FxMoney.legacy,
  });

  /// Đa ngành Đợt 4: `fx` thắng `jpy` (cùng số đơn vị nhỏ); `fx_currency`
  /// thiếu = JPY. `rate` = ₫ / 1 đơn vị lớn.
  factory NkFxMonth.fromJson(Map<String, dynamic> j) => NkFxMonth(
    month: j.strOr('month', ''),
    count: j.intOr('count'),
    jpy: j.intOr('fx'),
    vnd: j.intOr('vnd'),
    rate: j.dbl('rate') ?? 0,
    change: j.dbl('change'),
    currency: FxMoney.code(j['fx_currency']),
  );

  /// `YYYY-MM`.
  final String month;
  final int count;
  final int jpy;
  final int vnd;
  final double rate;

  /// % so với tháng trước (đã làm tròn 1 số lẻ ở API); null = tháng đầu.
  final double? change;

  /// Ngoại tệ của dòng; [jpy] là đơn vị nhỏ của mã này.
  final String currency;
}

/// Một lần trả tiền yên (`payments[]` của `GET /nk/reports/fx/payments`).
class NkFxPayment {
  const NkFxPayment({
    required this.date,
    required this.lotId,
    required this.lotCode,
    this.name,
    this.jpy = 0,
    this.vnd = 0,
    this.rate = 0,
    this.accountId,
    this.currency = FxMoney.legacy,
  });

  factory NkFxPayment.fromJson(Map<String, dynamic> j) => NkFxPayment(
    date: j.strOr('date', ''),
    lotId: j.strOr('lot_id', ''),
    lotCode: j.strOr('lot_code', ''),
    name: j.str('name'),
    jpy: j.intOr('fx'),
    vnd: j.intOr('vnd'),
    rate: j.dbl('rate') ?? 0,
    accountId: j.str('account_id'),
    currency: FxMoney.code(j['fx_currency']),
  );

  final String date;
  final String lotId;
  final String lotCode;
  final String? name;
  final int jpy;
  final int vnd;
  final double rate;
  final String? accountId;

  /// Ngoại tệ của lần trả (đa ngành Đợt 4; thiếu = JPY).
  final String currency;
}

/// Thẻ + bảng từng lần trả. [count] / [average] tính trên MỌI lần trả;
/// [payments] tối đa 200 lần gần nhất.
class NkFxPayments {
  const NkFxPayments({
    this.count = 0,
    this.average,
    this.last,
    this.payments = const [],
    this.currency = FxMoney.legacy,
    this.currencies,
  });

  factory NkFxPayments.fromJson(Map<String, dynamic> j) {
    final s = j.child('summary');
    final last = s.child('last');
    return NkFxPayments(
      count: s.intOr('count'),
      average: s.dbl('average'),
      last: last.isEmpty ? null : NkFxPayment.fromJson(last),
      payments: j.mapList('payments').map(NkFxPayment.fromJson).toList(),
      currency: FxMoney.code(s['fx_currency']),
      currencies: nkFxCodes(j['currencies'] ?? s['currencies']),
    );
  }

  /// Mã ngoại tệ công ty đang có (`currencies`, API thêm sau Đợt 4); null =
  /// API chưa trả.
  final List<String>? currencies;

  final int count;
  final double? average;
  final NkFxPayment? last;
  final List<NkFxPayment> payments;

  /// Ngoại tệ của báo cáo (`summary.fx_currency`; thiếu = JPY).
  final String currency;
}

/// Màn Tỉ giá yên: theo tháng + (API có `nk.dot4`) từng lần trả và tên nguồn
/// tiền.
typedef NkFxView = ({
  List<NkFxMonth> months,
  NkFxPayments? pays,
  Map<String, String> accounts,

  /// Mã ngoại tệ có báo cáo (`currencies` của API); null = API chưa trả →
  /// màn tự suy từ các dòng đã đọc.
  List<String>? currencies,
});

/// Một trang `GET /nk/reports/fx`: các tháng + `currencies` (nếu API trả,
/// ở `meta.currencies` hoặc gốc phản hồi).
typedef NkFxMonthsPage = ({List<NkFxMonth> months, List<String>? currencies});

/// `currencies` của API → mã ISO hợp lệ, viết hoa, không lặp, giữ thứ tự;
/// không phải mảng → null.
List<String>? nkFxCodes(Object? raw) {
  if (raw is! List) return null;
  final out = <String>[];
  for (final e in raw) {
    final c = FxMoney.iso(e);
    if (c != null && c != FxMoney.vndCode && !out.contains(c)) out.add(c);
  }
  return out;
}

/// Mã cho hàng viên chọn ngoại tệ của báo cáo Tỉ giá (artifact da-nganh-ui
/// C): [api] khi API trả; không thì suy từ các mã đã thấy ([seen]) — JPY
/// trước, mã khác theo ABC. Hàng viên chỉ hiện khi có từ hai mã.
List<String> nkFxCurrencyChoices(List<String>? api, Iterable<String> seen) {
  if (api != null) return api;
  final set = {for (final c in seen) FxMoney.code(c)}.toList()
    ..sort((a, b) {
      if (a == b) return 0;
      if (FxMoney.isLegacy(a)) return -1;
      if (FxMoney.isLegacy(b)) return 1;
      return a.compareTo(b);
    });
  return set;
}

/// Trần dòng từng lần trả của API (`fxPayments(limit: 200)`).
const nkFxPaymentsLimit = 200;

/// `11/2026` từ `2026-11` (web `month()`).
String nkMonthLabel(String ym) =>
    ym.length >= 7 ? '${ym.substring(5, 7)}/${ym.substring(0, 4)}' : ym;

/// `167,42 đ/¥` · `25.400,00 đ/USD` (đa ngành Đợt 4: [currency], thiếu = ¥).
String nkRatePerYen(double r, [String? currency]) =>
    '${NkFormat.rate(r)} ${NkFormat.perFx(currency)}';

String _dec(num n, int max) {
  final f = NumberFormat.decimalPattern('vi_VN')
    ..minimumFractionDigits = 0
    ..maximumFractionDigits = max;
  return f.format(n);
}

/// Chênh so với tháng trước: `+0,8%`, `-0,4%`, `0%` (web `pct`, tối đa 1 số
/// lẻ).
String nkFxPct(double n) => '${n > 0 ? '+' : ''}${_dec(n, 1)}%';

/// Ngày của một lần trả: `26/11` trong năm nay, `26/11/2025` năm khác.
String nkPayDay(String ymd, String today) =>
    ymd.length >= 4 &&
        today.length >= 4 &&
        ymd.substring(0, 4) == today.substring(0, 4)
    ? NkFormat.dayMonth(ymd)
    : NkFormat.date(ymd);

// ---------------------------------------------------------- phân tích NCC

/// Một model nhập nhiều (3 model đầu, kèm giá ¥ TB).
typedef NkTopModel = ({String model, int count, int avgYen});

/// Một nhà cung cấp (`GET /nk/reports/suppliers?year=`).
class NkSupplierStat {
  const NkSupplierStat({
    required this.supplierId,
    this.name,
    this.lots = 0,
    this.units = 0,
    this.missing = 0,
    this.missingPct,
    this.avgYen,
    this.avgCost,
    this.bad = 0,
    this.badPct,
    this.newsQty = 0,
    this.newsYen = 0,
    this.leadDays,
    this.topModels = const [],
    this.currency = FxMoney.legacy,
  });

  factory NkSupplierStat.fromJson(Map<String, dynamic> j) {
    final tops = [
      for (final m in j.mapList('top_models'))
        (
          model: m.strOr('model', ''),
          count: m.intOr('count'),
          avgYen: m.intOr('avg_yen'),
        ),
    ];
    final top = j.child('top_model');
    return NkSupplierStat(
      supplierId: j.strOr('supplier_id', ''),
      name: j.str('supplier'),
      lots: j.intOr('lots'),
      units: j.intOr('units'),
      missing: j.intOr('missing'),
      missingPct: j.dbl('missing_pct'),
      avgYen: j['avg_yen'] == null ? null : j.intOr('avg_yen'),
      avgCost: j['avg_cost'] == null ? null : j.intOr('avg_cost'),
      bad: j.intOr('bad'),
      badPct: j.dbl('bad_pct'),
      newsQty: j.intOr('news_qty'),
      newsYen: j.intOr('news_yen'),
      leadDays: j['lead_days'] == null ? null : j.intOr('lead_days'),
      // API cũ chỉ có `top_model` (không giá ¥).
      topModels: tops.isNotEmpty || top.isEmpty
          ? tops
          : [
              (
                model: top.strOr('model', ''),
                count: top.intOr('count'),
                avgYen: 0,
              ),
            ],
      currency: FxMoney.code(j['fx_currency']),
    );
  }

  final String supplierId;
  final String? name;
  final int lots;
  final int units;
  final int missing;
  final double? missingPct;
  final int? avgYen;

  /// Giá vốn về kho TB (giá vốn thật của cây đã nhận).
  final int? avgCost;

  /// Cây lỗi (việc xưởng báo sự cố, tân trang "Lỗi", điều chỉnh xuất "Hỏng").
  final int bad;
  final double? badPct;
  final int newsQty;
  final int newsYen;
  final int? leadDays;
  final List<NkTopModel> topModels;

  /// Ngoại tệ của dòng (API gom theo NCC + ngoại tệ, đa ngành Đợt 4; thiếu =
  /// JPY): [avgYen], [newsYen], giá TB của [topModels] là đơn vị nhỏ của mã.
  final String currency;

  String get label => name ?? '—';

  /// Cây lỗi tô đỏ khi ≥ 10% (web `badPct >= 10`).
  bool get badAlert => (badPct ?? 0) >= 10;
}

/// `4%` (web `pct` của Phân tích NCC: làm tròn, không số lẻ).
String nkSupPct(double n) => '${_dec(n, 0)}%';

/// Ô "Cây lỗi": `2 (12%)` như web; không lỗi thì `0`.
String nkSupBad(NkSupplierStat s) => s.bad > 0 && s.badPct != null
    ? '${NkFormat.number(s.bad)} (${nkSupPct(s.badPct!)})'
    : NkFormat.number(s.bad);

/// Ô "Cây thiếu": `3 · 1,0%` (artifact) — tỉ lệ trên cây đã nhận + thiếu.
String nkSupMissing(NkSupplierStat s) => s.missing > 0 && s.missingPct != null
    ? '${NkFormat.number(s.missing)} · ${_dec(s.missingPct!, 1)}%'
    : NkFormat.number(s.missing);

/// Một model: `Yamaha U1H ×84 · 126.000 ¥` (web cột "Model nhập nhiều").
String nkTopModelLine(NkTopModel m, [String? currency]) => m.avgYen > 0
    ? '${m.model} ×${m.count} · ${NkFormat.fx(m.avgYen, currency)}'
    : '${m.model} ×${m.count}';

/// Ô "Hàng mới": `46 · 207.000 ¥`; không có thì "—".
String nkSupNews(NkSupplierStat s) => s.newsQty > 0
    ? '${NkFormat.number(s.newsQty)} · ${NkFormat.fx(s.newsYen, s.currency)}'
    : '—';

/// Lọc năm của web: Tất cả, năm nay, hai năm trước.
List<int> nkSupplierYears(String today) {
  final y =
      int.tryParse(today.length >= 4 ? today.substring(0, 4) : '') ??
      DateTime.now().year;
  return [y, y - 1, y - 2];
}

// ---------------------------------------------------------------- cược vỏ
/// Một khoản cược vỏ container của mọi lô (`GET /nk/deposits`, Bản Chính —
/// tab Chi phí lô › Cược đang giữ; API #326).
class NkDepositRow {
  const NkDepositRow({
    required this.id,
    required this.lotId,
    required this.lotCode,
    required this.amount,
    required this.date,
    required this.held,
    this.holder,
    this.days,
    this.long = false,
    this.returned,
    this.returnedAt,
    this.cut = 0,
  });

  factory NkDepositRow.fromJson(Map<String, dynamic> j) => NkDepositRow(
    id: j.strOr('id', ''),
    lotId: j.strOr('lot_id', ''),
    lotCode: j.strOr('lot_code', ''),
    amount: j.intOr('amount'),
    date: j.strOr('date', ''),
    held: j.str('status') != 'returned',
    holder: j.str('holder') ?? j.str('forwarder'),
    days: j['days'] is num ? (j['days'] as num).round() : null,
    long: j['long'] == true,
    returned: j['returned'] is num ? (j['returned'] as num).round() : null,
    returnedAt: j.str('returned_at'),
    cut: j.intOr('cut'),
  );

  final String id;
  final String lotId;
  final String lotCode;
  final int amount;

  /// Ngày nộp cược `YYYY-MM-DD`.
  final String date;

  /// Còn giữ (chưa hoàn).
  final bool held;

  /// Nộp cho (đại lý / hãng tàu).
  final String? holder;

  /// Số ngày từ ngày nộp tới hôm nay (đang giữ) hoặc tới ngày hoàn.
  final int? days;

  /// Đang giữ quá 60 ngày.
  final bool long;
  final int? returned;
  final String? returnedAt;

  /// Phần bị trừ khi hoàn (= khoản chi lô "Phí trừ cược vỏ container").
  final int cut;
}

/// Trang cược (`GET /nk/deposits?status=all`): dòng + thẻ tổng của máy chủ.
class NkDepositsPage {
  const NkDepositsPage({
    this.rows = const [],
    this.heldCount = 0,
    this.heldAmount = 0,
    this.longCount = 0,
    this.returnedCount = 0,
    this.cutAmount = 0,
    this.total = 0,
  });

  factory NkDepositsPage.fromRaw(Map<String, dynamic> raw) {
    final s = raw.child('summary');
    final meta = raw.child('meta');
    final rows = [
      for (final r in (raw['data'] is List ? raw['data'] as List : const []))
        if (r is Map) NkDepositRow.fromJson(r.cast<String, dynamic>()),
    ];
    return NkDepositsPage(
      rows: rows,
      heldCount: s.intOr('held_count'),
      heldAmount: s.intOr('held_amount'),
      longCount: s.intOr('long_count'),
      returnedCount: s.intOr('returned_count'),
      cutAmount: s.intOr('cut_amount'),
      total: meta.intOr('total', rows.length),
    );
  }

  final List<NkDepositRow> rows;
  final int heldCount;
  final int heldAmount;
  final int longCount;
  final int returnedCount;
  final int cutAmount;

  /// Tổng số khoản (mọi trang) — app đọc một trang 100 dòng.
  final int total;
}
