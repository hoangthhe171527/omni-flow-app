import '../../../core/search/omni_fold.dart';
import '../../../core/utils/fx_money.dart';
import '../../../core/utils/json.dart';
import 'nk_format.dart';
import 'nk_models.dart';
import 'nk_pay.dart';

/// Tờ khai hải quan của một lô (`lot.customs`, API `KhoImport::CUSTOMS_FIELDS`
/// + `cost_added`). Thiếu `kho.cost` thì API bỏ `value`, `duty`, `vat`, `fee`,
/// `fx` (`KhoPresenter`).
class NkCustoms {
  const NkCustoms({
    this.no,
    this.date,
    this.rawStatus,
    this.value,
    this.duty,
    this.vat,
    this.fee,
    this.fx,
    this.dutyRate,
    this.vatRate,
    this.coForm,
    this.coNo,
    this.payNo,
    this.payDate,
    this.due,
    this.costAdded = false,
  });

  factory NkCustoms.fromJson(Map<String, dynamic> j) {
    int? n(String k) => j[k] is num ? (j[k] as num).round() : null;
    String? s(String k) {
      final v = j.str(k);
      return v == null || v.trim().isEmpty ? null : v;
    }

    return NkCustoms(
      no: s('no'),
      date: s('date'),
      rawStatus: s('status'),
      value: n('value'),
      duty: n('duty'),
      vat: n('vat'),
      fee: n('fee'),
      fx: j.dbl('fx'),
      dutyRate: j.dbl('duty_rate'),
      vatRate: j.dbl('vat_rate'),
      coForm: s('co_form'),
      coNo: s('co_no'),
      payNo: s('pay_no'),
      payDate: s('pay_date'),
      due: s('due'),
      costAdded: j.flag('cost_added'),
    );
  }

  final String? no;

  /// Ngày đăng ký `YYYY-MM-DD`.
  final String? date;

  /// `none` | `declared` | `cleared` như API lưu (null = chưa đặt).
  final String? rawStatus;

  /// Trị giá tính thuế, thuế NK, VAT NK, phí hải quan lưu bãi (₫).
  final int? value;
  final int? duty;
  final int? vat;
  final int? fee;

  /// Tỉ giá tính thuế (đ/¥), thuế suất NK / VAT (%).
  final double? fx;
  final double? dutyRate;
  final double? vatRate;

  /// Mẫu C/O (`VJ`, `AJ`, `CPTPP`, `RCEP`, `OTHER` hoặc giá trị cũ) + số.
  final String? coForm;
  final String? coNo;

  /// Số giấy nộp thuế, ngày nộp, hạn nộp.
  final String? payNo;
  final String? payDate;
  final String? due;

  /// Thuế, VAT, phí đã đưa vào khoản chi của lô.
  final bool costAdded;

  /// Tình trạng như web: chưa đặt thì có số tờ khai = Đã khai.
  String get status => rawStatus ?? (no != null ? 'declared' : 'none');

  bool get declared => no != null;
}

/// Nhãn tình trạng tờ khai (`import.json` `customs.status`).
const nkCustomsStatuses = {
  'none': 'Chưa khai',
  'declared': 'Đã khai',
  'cleared': 'Đã thông quan',
};

/// Mẫu C/O ưu đãi (web NK-12: danh sách đóng) — `OTHER` = "Khác".
const nkCoForms = ['VJ', 'AJ', 'CPTPP', 'RCEP'];
const nkCoOther = 'OTHER';

/// Nhãn mẫu C/O (giá trị cũ ngoài danh sách giữ nguyên chữ).
String nkCoLabel(String form) => form == nkCoOther ? 'Khác' : form;

/// Tình trạng tờ khai của lô (lô chưa có tờ khai = Chưa khai).
String nkCustomsStatusOf(NkLot l) =>
    l.customs?.status ?? l.customsStatus ?? 'none';

/// Lô của màn Hải quan (web `CustomsPage`): từ chặng "Đã xuất cảng" trở đi,
/// ETA mới nhất trước.
List<NkLot> nkCustomsRows(List<NkLot> lots) => [
  for (final l in lots)
    if (l.stage != NkStage.ordered) l,
]..sort((a, b) => (b.eta ?? '').compareTo(a.eta ?? ''));

/// Bộ lọc màn Hải quan (web: lọc từng cột của bảng). [status] tình trạng,
/// [costs] `added` | `notAdded` (cột Chi phí lô), [co] mẫu C/O (`none` = không
/// có), [supplierId] NCC.
typedef NkCustomsFilter = ({
  String? status,
  String? costs,
  String? co,
  String? supplierId,
});

const NkCustomsFilter nkNoCustomsFilter = (
  status: null,
  costs: null,
  co: null,
  supplierId: null,
);

List<NkLot> nkCustomsFiltered(
  List<NkLot> rows,
  NkCustomsFilter f, {
  bool notDeclaredOnly = false,
}) => [
  for (final l in rows)
    if ((!notDeclaredOnly || !(l.customs?.declared ?? false)) &&
        (f.status == null || nkCustomsStatusOf(l) == f.status) &&
        (f.costs == null ||
            ((l.customs?.declared ?? false) &&
                (l.customs!.costAdded == (f.costs == 'added')))) &&
        (f.co == null ||
            (f.co == 'none'
                ? l.customs?.coForm == null
                : l.customs?.coForm == f.co)) &&
        (f.supplierId == null || l.supplierId == f.supplierId))
      l,
];

/// Tìm (không dấu) theo mã lô, NCC, số tờ khai, số C/O, số giấy nộp thuế.
List<NkLot> nkCustomsSearch(List<NkLot> rows, String q) {
  final t = q.trim();
  if (t.isEmpty) return rows;
  return [
    for (final l in rows)
      if (omniMatchesAny([
        l.code,
        l.supplierName,
        l.customs?.no,
        l.customs?.coNo,
        l.customs?.payNo,
      ], t))
        l,
  ];
}

/// Bốn số đầu màn (web `StatGrid`): tổng thuế NK, VAT NK, phí hải quan lưu bãi
/// của các lô + lô chưa có số tờ khai.
class NkCustomsSummary {
  const NkCustomsSummary({
    required this.lots,
    required this.duty,
    required this.vat,
    required this.fee,
    required this.notDeclared,
  });

  factory NkCustomsSummary.of(List<NkLot> rows) {
    var duty = 0, vat = 0, fee = 0;
    for (final l in rows) {
      duty += l.customs?.duty ?? 0;
      vat += l.customs?.vat ?? 0;
      fee += l.customs?.fee ?? 0;
    }
    return NkCustomsSummary(
      lots: rows.length,
      duty: duty,
      vat: vat,
      fee: fee,
      notDeclared: [
        for (final l in rows)
          if (!(l.customs?.declared ?? false)) l,
      ],
    );
  }

  final int lots;
  final int duty;
  final int vat;
  final int fee;
  final List<NkLot> notDeclared;
}

// ------------------------------------------------ kiểm tra số trên tờ khai

/// Điều kiện giao mà trị giá hải quan phải cộng cước biển / bảo hiểm người
/// mua tự trả (Incoterms 2020; web `ADD_FREIGHT` / `ADD_INSURANCE`).
const _addFreight = {'EXW', 'FCA', 'FOB'};
const _addInsurance = {'EXW', 'FCA', 'FOB', 'CFR'};
final _insurance = RegExp('bảo hiểm|insurance', caseSensitive: false);

/// Invoice ¥ của lô (web `invoiceYen`): ô "Giá trên invoice" cả lô nếu đã
/// nhập; không thì giá invoice từng cây (không có thì giá ¥) + hàng mới; không
/// có nữa thì tiền hàng ¥.
int nkCustomsInvoiceYen(NkLot l) {
  final inv = l.invoiceYen ?? 0;
  if (inv != 0) return inv;
  if (l.itemsYen != 0) return l.itemsYen;
  return (l.goodsYen ?? 0).round();
}

int _costVnd(NkLot l, bool Function(NkCost c) pick) =>
    l.costs.where(pick).fold(0, (a, c) => a + (c.refund ? -c.vnd : c.vnd));

/// Sai số cho phép khi so số trên tờ khai: max(1.000đ; 0,5%).
bool nkCustomsOk(int exp, int got) =>
    (got - exp).abs() <= (exp.abs() * 0.005 > 1000 ? exp.abs() * 0.005 : 1000);

/// Một dòng "Kiểm tra số trên tờ khai": [text] phép tính, [ok] khớp / lệch,
/// [diff] số lệch (₫).
typedef NkCustomsCheckLine = ({String text, bool ok, int diff});

/// "Kiểm tra số trên tờ khai" (web `CustomsDialog`): trị giá = invoice ¥ × tỉ
/// giá (+ cước, bảo hiểm theo điều kiện giao); VAT = (trị giá + thuế NK) ×
/// thuế suất VAT. Dòng chỉ có khi đủ số để tính và đã nhập số để so.
List<NkCustomsCheckLine> nkCustomsCheck(
  NkLot lot, {
  required double? fx,
  required int? value,
  required int? duty,
  required int? vat,
  required double? vatRate,
}) {
  final yen = nkCustomsInvoiceYen(lot);
  final inco = lot.inco ?? '';
  final freight = _addFreight.contains(inco)
      ? _costVnd(lot, (c) => nkCatOf(c) == 'sea')
      : 0;
  final insurance = _addInsurance.contains(inco)
      ? _costVnd(lot, (c) => _insurance.hasMatch(c.name))
      : 0;
  // Đa ngành Đợt 4: invoice là đơn vị nhỏ ngoại tệ của lô, tỉ giá ₫ / đơn vị
  // lớn → ₫ = round(fx × tỉ giá ÷ 10^exponent); JPY đúng biểu thức cũ.
  final expValue = fx != null && fx != 0 && yen != 0
      ? FxMoney.toVnd(yen, fx, exponent: lot.fxExponent) + freight + insurance
      : null;
  final inv = NkFormat.fx(yen, lot.fxCurrency);
  final expVat = value != null && vatRate != null
      ? ((value + (duty ?? 0)) * vatRate / 100).round()
      : null;
  String n(num v) => NkFormat.number(v);
  NkCustomsCheckLine line(String text, int exp, int got) =>
      (text: text, ok: nkCustomsOk(exp, got), diff: (got - exp).abs());
  return [
    if (expValue != null && value != null)
      line(
        freight + insurance != 0
            ? 'Trị giá = $inv × ${NkFormat.rate(fx!)} + '
                  '${n(freight + insurance)} ₫ cước, bảo hiểm ($inco) = '
                  '${n(expValue)} ₫'
            : 'Trị giá = $inv × ${NkFormat.rate(fx!)} = '
                  '${n(expValue)} ₫',
        expValue,
        value,
      ),
    if (expVat != null && vat != null)
      line(
        'VAT = (${n(value!)} + ${n(duty ?? 0)}) × ${nkPercent(vatRate!)}% = '
        '${n(expVat)} ₫',
        expVat,
        vat,
      ),
  ];
}

/// Phần trăm / tỉ giá gọn kiểu Việt: `10`, `7,5`.
String nkPercent(double v) {
  if (v == v.roundToDouble()) return NkFormat.number(v);
  final s = v.toStringAsFixed(2).replaceAll(RegExp(r'0+$'), '');
  final p = s.split('.');
  return '${NkFormat.number(int.parse(p[0]))},${p[1]}';
}

// ------------------------------------------------------------ thân gửi lưu

/// Ô của form tờ khai (đúng tập ô web gửi, `NkCustomsRequest`).
class NkCustomsDraft {
  const NkCustomsDraft({
    this.no,
    this.date,
    this.status = 'none',
    this.fx,
    this.dutyRate,
    this.vatRate,
    this.value,
    this.duty,
    this.vat,
    this.fee,
    this.coForm,
    this.coNo,
    this.payNo,
    this.payDate,
    this.due,
  });

  factory NkCustomsDraft.of(NkCustoms? c) => NkCustomsDraft(
    no: c?.no,
    date: c?.date,
    status: c?.status ?? 'none',
    fx: c?.fx,
    dutyRate: c?.dutyRate,
    vatRate: c?.vatRate,
    value: c?.value,
    duty: c?.duty,
    vat: c?.vat,
    fee: c?.fee,
    coForm: c?.coForm,
    coNo: c?.coNo,
    payNo: c?.payNo,
    payDate: c?.payDate,
    due: c?.due,
  );

  final String? no;
  final String? date;
  final String status;
  final double? fx;
  final double? dutyRate;
  final double? vatRate;
  final int? value;
  final int? duty;
  final int? vat;
  final int? fee;
  final String? coForm;
  final String? coNo;
  final String? payNo;
  final String? payDate;
  final String? due;

  /// Thân `PUT /nk/lots/{id}/customs` (như web `submit`): chữ trống = null;
  /// số C/O chỉ khi có mẫu C/O; [addToCosts] chỉ khi tờ khai chưa vào chi phí.
  Map<String, Object?> body({required bool addToCosts}) {
    String? s(String? v) => v == null || v.trim().isEmpty ? null : v.trim();
    return {
      'no': s(no),
      'date': s(date),
      'status': status,
      'fx': fx,
      'duty_rate': dutyRate,
      'vat_rate': vatRate,
      'value': value,
      'duty': duty,
      'vat': vat,
      'fee': fee,
      'co_form': s(coForm),
      'co_no': s(coForm) == null ? null : s(coNo),
      'pay_no': s(payNo),
      'pay_date': s(payDate),
      'due': s(due),
      'add_to_costs': addToCosts,
    };
  }

  /// Số thuế / VAT / phí khác tờ khai đang lưu (API sửa khoản chi theo).
  bool moneyChanged(NkCustoms? c) =>
      (duty ?? 0) != (c?.duty ?? 0) ||
      (vat ?? 0) != (c?.vat ?? 0) ||
      (fee ?? 0) != (c?.fee ?? 0);
}

/// Khoản thuế, phí sinh từ tờ khai đã trả trong tháng khoá sổ: API chặn sửa
/// số (`period_locked`, khoản đã trả không đổi được).
bool nkCustomsLockedMonth(NkLot l, String? lockedThrough) =>
    (l.customs?.costAdded ?? false) &&
    l.costs.any((c) => c.fromCustoms && c.lockedBy(lockedThrough));
