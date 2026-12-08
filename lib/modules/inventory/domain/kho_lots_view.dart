import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/search/omni_fold.dart';
import '../../../core/utils/fx_money.dart';
import 'kho_lot_models.dart';

/// Danh sách Lô hàng — phần thuần, chung cho Kho và Nhập khẩu (web
/// `lots-page.tsx` dùng một trang cho cả hai; artifact nk-lots · nk-filter,
/// kho-lots duyệt 07/12/2026).

/// Bốn tab như web (NK-06): Chờ chốt / Đã chốt chỉ còn là nhãn của dòng.
enum KhoLotsTab {
  all('Tất cả'),
  ordered('Đã chốt đơn'),
  inTransit('Đang về'),
  received('Đã về kho');

  const KhoLotsTab(this.label);
  final String label;
}

/// Lô thuộc tab: Đã chốt đơn = chặng Đặt hàng; Đang về = đã gửi, chưa về
/// kho; Đã về kho (web `inTab`).
bool khoLotInTab(KhoLot l, KhoLotsTab tab) => switch (tab) {
  KhoLotsTab.all => true,
  KhoLotsTab.ordered => l.stage == KhoLotStage.ordered,
  KhoLotsTab.inTransit =>
    l.stage != KhoLotStage.ordered && l.stage != KhoLotStage.received,
  KhoLotsTab.received => l.stage == KhoLotStage.received,
};

/// Sắp xếp của sheet Lọc (artifact nk-filter). Không chọn = thứ tự mặc định
/// của web: lô chưa về trước theo ngày đặt mới nhất, lô đã về theo ngày về
/// kho mới nhất.
enum KhoLotsSort {
  arrive('Ngày về kho'),
  due('Còn phải trả (¥)'),
  code('Lô');

  const KhoLotsSort(this.label);

  /// Nhãn khi chưa biết ngoại tệ của lô (chữ cũ, ¥).
  final String label;

  /// Nhãn theo ngoại tệ của các lô đang có: một mã → "Còn phải trả (USD)"
  /// (JPY / API cũ giữ "(¥)"); nhiều mã → "Còn phải trả (ngoại tệ)".
  String labelFor(Iterable<KhoLot> lots) {
    if (this != KhoLotsSort.due) return label;
    final sym = FxMoney.commonSymbol(lots.map((l) => l.fxCurrency));
    return 'Còn phải trả (${sym ?? 'ngoại tệ'})';
  }
}

/// Mặc định của web (`defaultLotOrder`).
int khoLotDefaultOrder(KhoLot a, KhoLot b) {
  final ra = a.arrived ? 1 : 0;
  final rb = b.arrived ? 1 : 0;
  if (ra != rb) return ra - rb;
  final ka = (ra == 1 ? a.receivedAt : a.orderedAt) ?? '';
  final kb = (rb == 1 ? b.receivedAt : b.orderedAt) ?? '';
  return kb.compareTo(ka);
}

/// Ngày về kho của dòng: đã về → ngày về; chưa về → ETA (web cột `arrive`).
String? khoLotArriveDay(KhoLot l) => l.receivedAt ?? l.eta;

final _digits = RegExp(r'(\d+)|(\D+)');

/// So chữ tự nhiên ("NK 9" < "NK 10"), không phân biệt hoa thường / dấu.
int khoNaturalCompare(String a, String b) {
  final xa = _digits.allMatches(omniFold(a)).map((m) => m.group(0)!).toList();
  final xb = _digits.allMatches(omniFold(b)).map((m) => m.group(0)!).toList();
  for (var i = 0; i < xa.length && i < xb.length; i++) {
    final na = int.tryParse(xa[i]);
    final nb = int.tryParse(xb[i]);
    final c = na != null && nb != null
        ? na.compareTo(nb)
        : xa[i].compareTo(xb[i]);
    if (c != 0) return c;
  }
  return xa.length.compareTo(xb.length);
}

/// Lọc + sắp xếp danh sách: [q] tìm mã lô · invoice · NCC (bỏ dấu);
/// [supplierId] lọc một NCC; [sort] null = mặc định web.
List<KhoLot> khoLotsShown(
  List<KhoLot> all, {
  String q = '',
  String? supplierId,
  KhoLotsTab tab = KhoLotsTab.all,
  KhoLotsSort? sort,
}) {
  final term = q.trim();
  final out = [
    for (final l in all)
      if ((supplierId == null || l.supplierId == supplierId) &&
          khoLotInTab(l, tab) &&
          (term.isEmpty ||
              omniMatchesAny([l.code, l.invoice, l.supplierName], term)))
        l,
  ];
  switch (sort) {
    case null:
      out.sort(khoLotDefaultOrder);
    case KhoLotsSort.arrive:
      // Sớm về trước; lô chưa có ngày xuống cuối.
      out.sort((a, b) {
        final da = khoLotArriveDay(a);
        final db = khoLotArriveDay(b);
        if ((da == null) != (db == null)) return da == null ? 1 : -1;
        return (da ?? '').compareTo(db ?? '');
      });
    case KhoLotsSort.due:
      // Nợ nhiều trước; lô không có số (thiếu quyền giá vốn) xuống cuối.
      out.sort((a, b) {
        final da = a.totals.dueYen;
        final db = b.totals.dueYen;
        if ((da == null) != (db == null)) return da == null ? 1 : -1;
        return (db ?? 0).compareTo(da ?? 0);
      });
    case KhoLotsSort.code:
      out.sort((a, b) => khoNaturalCompare(a.code, b.code));
  }
  return out;
}

/// Nhà cung cấp có trong các lô (ô lọc NCC của web: chỉ NCC đã có lô).
List<({String id, String name})> khoLotSuppliers(List<KhoLot> lots) {
  final seen = <String, String>{};
  for (final l in lots) {
    final id = l.supplierId;
    if (id == null || id.isEmpty) continue;
    seen.putIfAbsent(id, () => l.supplierName ?? id);
  }
  return [for (final e in seen.entries) (id: e.key, name: e.value)];
}

/// Số tổng của danh sách (artifact nk-lots, nhãn web `lots.kpi.*`).
class KhoLotsKpi {
  const KhoLotsKpi({
    required this.transitLots,
    required this.transitUnits,
    required this.orderedLots,
    required this.dueYen,
    required this.owingLots,
    required this.prepaidYen,
    required this.prepaidCodes,
    this.soon,
    this.soonLate = 0,
    this.dueFx = const {},
    this.prepaidFx = const {},
  });

  factory KhoLotsKpi.of(List<KhoLot> lots, String today) {
    final transit = [
      for (final l in lots)
        if (khoLotInTab(l, KhoLotsTab.inTransit)) l,
    ];
    final soon = [
      for (final l in transit)
        if (l.eta != null) l,
    ]..sort((a, b) => a.eta!.compareTo(b.eta!));
    final owing = [
      for (final l in lots)
        if ((l.totals.dueYen ?? 0) > 0) l,
    ];
    final prepaid = [
      for (final l in lots)
        if ((l.totals.dueYen ?? 0) < 0) l,
    ];
    // Đa ngành Đợt 4: tổng theo từng ngoại tệ, không cộng lẫn mã.
    final dueFx = <String, double>{};
    for (final l in owing) {
      dueFx[l.fxCurrency] = (dueFx[l.fxCurrency] ?? 0.0) + l.totals.dueYen!;
    }
    final prepaidFx = <String, double>{};
    for (final l in prepaid) {
      prepaidFx[l.fxCurrency] =
          (prepaidFx[l.fxCurrency] ?? 0.0) - l.totals.dueYen!;
    }
    return KhoLotsKpi(
      dueFx: dueFx,
      prepaidFx: prepaidFx,
      transitLots: transit.length,
      transitUnits: transit.fold(0, (s, l) => s + l.totals.units),
      orderedLots: lots.where((l) => khoLotInTab(l, KhoLotsTab.ordered)).length,
      dueYen: owing.fold(0, (s, l) => s + l.totals.dueYen!),
      owingLots: owing.length,
      prepaidYen: prepaid.fold(0, (s, l) => s - l.totals.dueYen!),
      prepaidCodes: [for (final l in prepaid) l.code],
      soon: soon.firstOrNull,
      soonLate: soon.firstOrNull?.lateDays(today) ?? 0,
    );
  }

  final int transitLots;
  final int transitUnits;
  final int orderedLots;

  /// Còn phải trả NCC: tổng phần dương của `due_yen` (web `owedYen`). Tổng
  /// mọi lô — chỉ để so > 0; hiện số dùng [dueFx] / [prepaidFx].
  final double dueYen;
  final int owingLots;
  final double prepaidYen;

  /// Còn phải trả / trả trước theo từng ngoại tệ (mã → đơn vị nhỏ).
  final Map<String, double> dueFx;
  final Map<String, double> prepaidFx;
  final List<String> prepaidCodes;

  /// Lô đang về có ETA sớm nhất ("Lô về gần nhất").
  final KhoLot? soon;
  final int soonLate;
}

/// Nhãn trạng thái của lô (web `lots.status`): Đã chốt đơn · Đang về · Đã về
/// kho.
String khoLotStatusLabel(KhoLot l) => switch (l.stage) {
  KhoLotStage.ordered => KhoLotsTab.ordered.label,
  KhoLotStage.received => KhoLotsTab.received.label,
  _ => KhoLotsTab.inTransit.label,
};

String _date(String? ymd) {
  if (ymd == null || ymd.length < 10) return '';
  return '${ymd.substring(8, 10)}/${ymd.substring(5, 7)}/${ymd.substring(0, 4)}';
}

/// Tỉ lệ ₫/¥ của lô: đã chốt → tỉ lệ chốt; chưa → áp dụng / tạm tính (web
/// `lotRateOf`).
double? khoLotRate(KhoLot l) =>
    l.closed && l.closedRate != null ? l.closedRate : (l.appliedRate ?? l.rate);

/// Tên tệp "Xuất Excel" của Lô hàng (web `exportRowsToExcel(…, "hang-sap-ve")`).
const khoLotsExportFile = 'hang-sap-ve.xlsx';

/// Dòng "Xuất Excel" (web thiết kế part-8 `x-lots`): đủ 11 cột theo thứ tự;
/// tiền / tỉ lệ chỉ khi có quyền giá vốn ([cost]). Đa ngành Đợt 4: còn lô
/// không phải JPY thì cột tiền đổi "(ngoại tệ)" theo đơn vị lớn + cột "Ngoại
/// tệ"; toàn lô ¥ giữ y như cũ.
List<Map<String, Object?>> khoLotsExportRows(
  List<KhoLot> lots, {
  required bool cost,
}) {
  final mixed = lots.any((l) => !FxMoney.isLegacy(l.fxCurrency));
  return [
    for (final l in lots)
      {
        'Lô': l.code,
        'Nhà cung cấp': l.supplierName ?? '',
        'Số invoice': l.invoice ?? '',
        'Trạng thái': khoLotStatusLabel(l),
        'Ngày đặt': _date(l.orderedAt),
        'Dự kiến về': _date(l.eta),
        'Ngày về kho': _date(l.receivedAt),
        'Số ${Vocab.unit}': l.totals.units,
        'Hàng mới (chiếc)': l.totals.newsQty,
        if (cost && mixed) ...{
          'Ngoại tệ': l.fxCurrency,
          'Tổng giá nhập (ngoại tệ)': FxMoney.cell(
            l.totals.goodsYen ?? 0,
            exponent: l.fxExponent,
          ),
          'Tỉ lệ': khoLotRate(l) ?? '',
        } else if (cost) ...{
          'Tổng giá nhập (yên)': l.totals.goodsYen ?? 0,
          'Tỉ lệ': khoLotRate(l) ?? '',
        },
      },
  ];
}
