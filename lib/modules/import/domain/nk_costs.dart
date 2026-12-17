import '../../../core/search/omni_fold.dart';
import '../../../core/utils/fx_money.dart';
import '../../../core/utils/json.dart';
import '../../inventory/inventory_domain.dart';
import 'nk_pay_sources.dart';

/// Phép tính của Chi phí nhập hàng (NK-5, artifact nk-costs · nk-split ·
/// nk-splits, duyệt 07/12/2026) — chép web `omni-flow/src/modules/kho/ui/app/
/// costs-page.tsx` (`split`, `CostTiles`, xuất Excel), `cost-split-dialog.tsx`
/// và `domain/lot-money.ts` (`splitParts`); thẻ tổng như API
/// `KhoLots::costSummary`. Thuần dữ liệu để kiểm đơn vị.

/// Tiền hàng (khoản có ¥) và thuế phí (khoản chỉ ₫) của một lô, đồng; khoản
/// NCC hoàn tính âm (web `split`).
({int goods, int fees}) nkLotMoney(KhoLot l) {
  var goods = 0;
  var fees = 0;
  for (final c in l.costs ?? const <KhoLotCost>[]) {
    final v = (c.refund ? -c.vnd : c.vnd).round();
    if (c.jpy != 0) {
      goods += v;
    } else {
      fees += v;
    }
  }
  return (goods: goods, fees: fees);
}

/// Tổng chi lô (₫) = tiền hàng + thuế và phí.
int nkLotTotalVnd(KhoLot l) {
  final m = nkLotMoney(l);
  return m.goods + m.fees;
}

/// Số món của lô (cây + hàng mới) — web `lotUnits`, cột "Số SP".
int nkLotUnits(KhoLot l) => l.totals.units + l.totals.newsQty;

/// Tiền hàng ¥ của lô — nền chia "Theo tiền yên" (web `lotYen`). Đa ngành
/// Đợt 4: đơn vị nhỏ ngoại tệ của lô ([KhoLot.fxCurrency]).
int nkLotYen(KhoLot l) => (l.totals.goodsYen ?? 0).round();

/// Bốn thẻ của Chi phí nhập hàng trên tập lô đang lọc (API
/// `KhoLots::costSummary`): số lô theo trạng thái, còn phải trả NCC (chỉ phần
/// dương) + số lô chưa trả đủ, đã chi (₫), số lô chốt giá vốn được ngay.
class NkCostSummary {
  const NkCostSummary({
    this.lots = 0,
    this.ordered = 0,
    this.transit = 0,
    this.received = 0,
    this.dueYen = 0,
    this.dueLots = 0,
    this.paidVnd = 0,
    this.ready = 0,
    this.dueFx = const {},
  });

  factory NkCostSummary.of(Iterable<KhoLot> lots) {
    var n = 0, ordered = 0, transit = 0, received = 0;
    var due = 0, dueLots = 0, paid = 0, ready = 0;
    final dueFx = <String, int>{};
    for (final l in lots) {
      n++;
      switch (l.status) {
        case 'ordered':
          ordered++;
        case 'in_transit':
          transit++;
        case 'received':
          received++;
      }
      final d = (l.totals.dueYen ?? 0).round();
      if (d > 0) {
        // Không cộng lẫn hai ngoại tệ (06-NGOAI-TE §2): `dueYen` chỉ lô JPY
        // (như API `due_yen`), mỗi mã một tổng ở [dueFx].
        if (FxMoney.isLegacy(l.fxCurrency)) due += d;
        dueFx[l.fxCurrency] = (dueFx[l.fxCurrency] ?? 0) + d;
        dueLots++;
      }
      paid += (l.totals.paidVnd ?? 0).round();
      if (l.totals.readyToClose) ready++;
    }
    return NkCostSummary(
      lots: n,
      ordered: ordered,
      transit: transit,
      received: received,
      dueYen: due,
      dueLots: dueLots,
      paidVnd: paid,
      ready: ready,
      dueFx: dueFx,
    );
  }

  final int lots;
  final int ordered;
  final int transit;
  final int received;
  final int dueYen;
  final int dueLots;
  final int paidVnd;
  final int ready;

  /// Còn phải trả NCC theo từng ngoại tệ (mã → đơn vị nhỏ), chỉ mã có nợ.
  final Map<String, int> dueFx;
}

/// Trạng thái lô của bộ lọc (web `lots.status`).
const nkCostStatuses = <String, String>{
  'ordered': 'Đã chốt đơn',
  'in_transit': 'Đang về',
  'received': 'Đã về kho',
};

String nkCostStatusLabel(KhoLot l) => nkCostStatuses[l.status] ?? l.status;

/// Lô theo bộ lọc của màn (web gửi `supplier_id`, `status`, `closed=0` cho
/// API; app lọc trên danh sách đủ, cùng luật `KhoLots::list`): NCC, trạng
/// thái, "Chưa chốt", chỉ lô chốt được ngay. Ô tìm lọc riêng ([nkCostsSearch])
/// — thẻ tổng không theo ô tìm (như web).
List<KhoLot> nkCostsFiltered(
  List<KhoLot> all, {
  String? supplierId,
  String? status,
  bool openOnly = false,
  bool readyOnly = false,
}) => [
  for (final l in all)
    if ((supplierId == null || l.supplierId == supplierId) &&
        (status == null || l.status == status) &&
        (!openOnly || !l.closed) &&
        (!readyOnly || l.totals.readyToClose))
      l,
];

/// Ô "Tìm lô…" (web `#lcq`): mã lô, NCC, invoice — không dấu, không phân
/// biệt hoa thường.
List<KhoLot> nkCostsSearch(List<KhoLot> rows, String q) {
  final t = q.trim();
  if (t.isEmpty) return rows;
  return [
    for (final l in rows)
      if (omniMatchesAny([l.code, l.supplierName, l.invoice], t)) l,
  ];
}

/// Tên tệp "Xuất Excel" (web `exportRowsToExcel(…, "chi-phi-nhap-hang")`).
const nkCostsExportFile = 'chi-phi-nhap-hang.xlsx';

/// Dòng "Xuất Excel" (web thiết kế part-8 `x-lc`): đủ 12 cột theo thứ tự,
/// nhãn `kho.json` `costs.xlsx.*`.
///
/// Đa ngành Đợt 4: còn lô không phải JPY thì hai cột tiền ngoại tệ đổi tên
/// "(ngoại tệ)", ghi theo đơn vị lớn, thêm cột "Ngoại tệ"; toàn lô JPY giữ y
/// cột và số cũ.
List<Map<String, Object?>> nkCostsExportRows(List<KhoLot> rows) {
  final mixed = rows.any((l) => !FxMoney.isLegacy(l.fxCurrency));
  return [for (final l in rows) _costsExportRow(l, mixed)];
}

/// Số đơn vị nhỏ → số theo đơn vị lớn cho ô Excel (JPY: số nguyên như cũ).
num nkFxCell(num minor, int exponent) =>
    FxMoney.cell(minor, exponent: exponent < 0 ? 0 : exponent);

Map<String, Object?> _costsExportRow(KhoLot l, bool mixed) {
  final m = nkLotMoney(l);
  final goods = (l.totals.goodsYen ?? 0).round();
  final due = (l.totals.dueYen ?? 0).round();
  return <String, Object?>{
    'Lô': l.code,
    'Nhà cung cấp': l.supplierName ?? '',
    'Trạng thái': nkCostStatusLabel(l),
    'Số SP': nkLotUnits(l),
    if (mixed) ...{
      'Ngoại tệ': l.fxCurrency,
      'Tổng giá nhập (ngoại tệ)': nkFxCell(goods, l.fxExponent),
      'Cần thanh toán (ngoại tệ)': nkFxCell(due, l.fxExponent),
    } else ...{
      'Tổng giá nhập (yên)': goods,
      'Cần thanh toán (yên)': due,
    },
    'Tiền hàng (đ)': m.goods,
    'Thuế và phí (đ)': m.fees,
    'Tổng chi lô (đ)': m.goods + m.fees,
    'Tỉ lệ gợi ý': l.totals.suggestedRate ?? '',
    'Tỉ lệ áp dụng': l.rateInUse ?? '',
    'Đã chốt': l.closed ? 'Có' : '',
  };
}

// ---------------- chia một khoản chi cho nhiều lô (nk-split) ----------------

/// Cách chia (API `KhoCostSplits::BY`, nhãn web `costSplit.byName`).
enum NkSplitBy {
  yen('yen', 'Theo tiền yên'),
  units('units', 'Theo số món'),
  manual('manual', 'Tự nhập');

  const NkSplitBy(this.wire, this.label);

  final String wire;
  final String label;

  static NkSplitBy parse(Object? v) =>
      values.where((b) => b.wire == v).firstOrNull ?? yen;
}

/// Gợi ý tên khoản (web `costSplit.suggest`).
const nkSplitSuggest = [
  'Dịch vụ hải quan',
  'Phí LCC',
  'Vận chuyển nội địa',
  'Chi ngoài hải quan',
];

/// Mỗi lô chỉ một lần phí dịch vụ hải quan (API `KhoForwarders::SERVICE_RE`).
final nkSplitServiceRe = RegExp(
  'dịch vụ hải quan',
  caseSensitive: false,
  unicode: true,
);

/// Lô đã có phí dịch vụ hải quan ngoài nhóm [sid] (bảng kê, hoặc khoản tên
/// "dịch vụ hải quan") — API `KhoCostSplits::hasService`. Nhóm mới ([sid]
/// null): mọi khoản đều tính.
bool nkLotHasService(KhoLot l, String? sid) =>
    (l.costs ?? const <KhoLotCost>[]).any(
      (c) =>
          (sid == null || c.splitId != sid) &&
          ((c.billId ?? '').isNotEmpty || nkSplitServiceRe.hasMatch(c.name)),
    );

/// Chia [amount] theo nền của từng lô như API `KhoCostSplits::parts` (web
/// `splitParts`): bỏ lô nền ≤ 0, làm tròn từng phần, lô cuối (trong các lô
/// còn lại, theo thứ tự gửi) nhận phần dư. Tổng nền 0 → mọi phần 0.
List<int> nkSplitParts(int amount, List<int> bases) {
  final out = List<int>.filled(bases.length, 0);
  final idx = [
    for (var i = 0; i < bases.length; i++)
      if (bases[i] > 0) i,
  ];
  final total = idx.fold<int>(0, (a, i) => a + bases[i]);
  if (total <= 0) return out;
  var used = 0;
  for (var k = 0; k < idx.length; k++) {
    final i = idx[k];
    final v = k == idx.length - 1
        ? amount - used
        : (amount * bases[i] / total).round();
    used += v;
    out[i] = v < 0 ? 0 : v;
  }
  return out;
}

/// Một lô trong nhóm chia (`lots[]` của `GET /kho/cost-splits`).
class NkSplitLot {
  const NkSplitLot({
    required this.lotId,
    this.code = '',
    this.closed = false,
    this.amount = 0,
  });

  factory NkSplitLot.fromJson(Map<String, dynamic> j) => NkSplitLot(
    lotId: j.strOr('lot_id', ''),
    code: j.strOr('code', ''),
    closed: j.flag('closed'),
    amount: j.dbl('amount')?.round() ?? 0,
  );

  final String lotId;
  final String code;
  final bool closed;
  final int amount;
}

/// Một khoản chia nhiều lô (`GET /kho/cost-splits`, nhóm đọc lại từ các lô).
class NkCostSplit {
  const NkCostSplit({
    required this.id,
    this.name = '',
    this.amount = 0,
    this.by = NkSplitBy.yen,
    this.paid = false,
    this.date,
    this.accountId,
    this.cat,
    this.lots = const [],
    this.pays = const [],
  });

  factory NkCostSplit.fromJson(Map<String, dynamic> j) => NkCostSplit(
    id: j.strOr('id', ''),
    name: j.strOr('name', ''),
    amount: j.dbl('amount')?.round() ?? 0,
    by: NkSplitBy.parse(j['by']),
    paid: j.str('status') == 'paid',
    date: j.str('date'),
    accountId: j.str('account_id'),
    cat: j.str('cat'),
    lots: j.mapList('lots').map(NkSplitLot.fromJson).toList(),
    pays: j.mapList('pays').map(NkPaySrc.fromJson).toList(),
  );

  final String id;
  final String name;
  final int amount;
  final NkSplitBy by;
  final bool paid;
  final String? date;
  final String? accountId;
  final String? cat;
  final List<NkSplitLot> lots;

  /// Các lần trả (Bản Chính đợt 5): > 1 = trả từ nhiều tài khoản.
  final List<NkPaySrc> pays;
}

/// Lô hiện trong form chia (web: lô có tiền hàng ¥, mới đặt trước; lô đang
/// trong nhóm luôn có mặt).
List<KhoLot> nkSplitCandidates(List<KhoLot> all, NkCostSplit? group) {
  final inGroup = {
    for (final x in group?.lots ?? const <NkSplitLot>[]) x.lotId,
  };
  return [
    for (final l in all)
      if (nkLotYen(l) > 0 || inGroup.contains(l.id)) l,
  ]..sort((a, b) => (b.orderedAt ?? '').compareTo(a.orderedAt ?? ''));
}

/// Phép chia đang xem trên form — số trên màn = số API ghi (cùng
/// `nkSplitParts`).
class NkSplitPlan {
  NkSplitPlan({
    required this.rows,
    required this.picked,
    required this.by,
    required this.manual,
    required this.amount,
    required this.name,
    this.sid,
  }) {
    final service = nkSplitServiceRe.hasMatch(name);
    _blocked = {
      for (final l in rows)
        if (service && nkLotHasService(l, sid)) l.id,
    };
    on = [
      for (final l in rows)
        if (!_blocked.contains(l.id) &&
            (picked != null
                ? picked!.contains(l.id)
                : !(l.closed && l.status == 'received')))
          l,
    ];
    _auto = by == NkSplitBy.manual
        ? const []
        : nkSplitParts(amount, [
            for (final l in on)
              by == NkSplitBy.units ? nkLotUnits(l) : nkLotYen(l),
          ]);
  }

  /// Lô ứng viên (thứ tự của form).
  final List<KhoLot> rows;

  /// Lô đã chọn; null = chưa đụng: mọi lô chưa chốt.
  final Set<String>? picked;
  final NkSplitBy by;
  final Map<String, int> manual;
  final int amount;
  final String name;
  final String? sid;

  late final Set<String> _blocked;
  late final List<KhoLot> on;
  late final List<int> _auto;

  /// Lô bị chặn vì đã có phí dịch vụ hải quan (khoản tên "dịch vụ hải quan").
  bool blocked(KhoLot l) => _blocked.contains(l.id);

  int partOf(KhoLot l) {
    final i = on.indexWhere((x) => x.id == l.id);
    if (i < 0) return 0;
    return by == NkSplitBy.manual ? (manual[l.id] ?? 0) : _auto[i];
  }

  int get used => on.fold(0, (a, l) => a + partOf(l));

  /// Đã chia − số tiền (> 0 chia thừa, < 0 còn thiếu).
  int get diff => used - amount;

  /// Lô nhận phần > 0 (API bỏ lô phần 0).
  int get count => on.where((l) => partOf(l) > 0).length;

  /// Chia "Theo tiền yên" mà các lô đã chọn khác ngoại tệ (đa ngành Đợt 4):
  /// API từ chối (`errors.by`) — chọn Theo số món / Tự nhập.
  bool get mixedFx =>
      by == NkSplitBy.yen && on.map((l) => l.fxCurrency).toSet().length > 1;

  /// Các lô đã chọn không có nền để chia (web `noBase`).
  bool get noBase =>
      by != NkSplitBy.manual &&
      on.isNotEmpty &&
      amount > 0 &&
      _auto.every((v) => v == 0);

  bool get valid =>
      name.trim().isNotEmpty &&
      amount > 0 &&
      on.isNotEmpty &&
      diff == 0 &&
      !noBase &&
      !mixedFx;

  /// Thân `POST|PUT /kho/cost-splits` (`SaveCostSplitRequest`).
  Map<String, Object?> body({
    required String date,
    required bool paid,
    String? accountId,
  }) => {
    'name': name.trim(),
    'amount': amount,
    'date': date,
    'status': paid ? 'paid' : 'planned',
    'account_id': accountId,
    'by': by.wire,
    'lots': [
      for (final l in on)
        by == NkSplitBy.manual
            ? {'lot_id': l.id, 'amount': partOf(l)}
            : {'lot_id': l.id},
    ],
  };
}

/// `YYYY-MM` của ngày nằm trong tháng đã khoá sổ ([lockedThrough]).
bool nkMonthLocked(String? date, String? lockedThrough) =>
    lockedThrough != null &&
    date != null &&
    date.length >= 7 &&
    date.substring(0, 7).compareTo(lockedThrough) <= 0;
