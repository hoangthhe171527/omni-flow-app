import '../../../core/utils/fx_money.dart';
import '../../../core/utils/json.dart';
import 'nk_models.dart';

/// Phép tính của Thanh toán lô — chép web `omni-flow/src/modules/import/domain/
/// pay-grid.ts`, `kho/domain/cost-cat.ts`, `kho/domain/lot-money.ts`
/// (`lastYenPayRate`). Thuần dữ liệu để kiểm đơn vị.

/// Chín nhóm khoản chi (API `ImportRules::COST_CATS`), nhãn web `kho.json`
/// `cost.cats`.
const nkCostCats = <String, String>{
  'goods': 'Tiền hàng',
  'sea': 'Cước biển',
  'truck': 'Vận chuyển nội địa',
  'port': 'Phí cảng, lưu bãi',
  'customs_fee': 'Phí hải quan',
  'duty': 'Thuế NK',
  'vat': 'VAT NK',
  'service': 'Phí dịch vụ',
  'other': 'Khác',
};

final _duty = RegExp(r'thuế nhập khẩu|thuế nk|import duty');
final _vatStart = RegExp(
  r'^(thuế\s+)?(vat|gtgt|giá trị gia tăng)(?![\p{L}\p{N}])',
  unicode: true,
);
final _rules = <(String, RegExp)>[
  ('duty', _duty),
  ('sea', RegExp(r'cước biển|ocean|freight|sea|cước tàu|o/f')),
  (
    'truck',
    RegExp(r'trucking|xe tải|nội địa|vận chuyển về kho|kéo cont|vận chuyển'),
  ),
  (
    'port',
    RegExp(
      r'cảng|lưu kho|lưu bãi|nâng hạ|thc|cược|vỏ container|cont rỗng|dem|det',
    ),
  ),
  ('service', RegExp(r'dịch vụ hải quan|đại lý hải quan')),
  ('customs_fee', RegExp(r'hải quan|thông quan|kiểm hoá|kiểm dịch|c/o')),
  ('service', RegExp(r'dịch vụ|đại lý|phí làm hàng|handling')),
  ('goods', RegExp(r'tiền hàng|invoice|hàng hoá|thanh toán ncc')),
];

/// Nhóm gợi ý từ tên (web `guessCat` = API `ImportRules::guessCat`). Thứ tự
/// luật là một phần của luật: "Thuế nhập khẩu và VAT" là thuế NK.
String nkGuessCat(String name, [int jpy = 0]) {
  final n = name.trim().toLowerCase();
  if (_duty.hasMatch(n)) return 'duty';
  if (jpy <= 0 && _vatStart.hasMatch(n)) return 'vat';
  for (final (cat, re) in _rules.skip(1)) {
    if (re.hasMatch(n)) return cat;
  }
  return jpy > 0 ? 'goods' : 'other';
}

/// Nhóm của một khoản: nhóm đã lưu, không thì đoán theo tên (web `catOf`).
String nkCatOf(NkCost c) =>
    nkCostCats.containsKey(c.cat) ? c.cat! : nkGuessCat(c.name, c.jpy);

/// Một dòng mẫu (`GET /nk/settings` → `pay_template`).
class NkTplRow {
  const NkTplRow({required this.name, required this.yen, required this.cat});

  factory NkTplRow.fromJson(Map<String, dynamic> j) => NkTplRow(
    name: j.strOr('name', ''),
    yen: j.flag('yen'),
    cat: j.str('cat') ?? nkGuessCat(j.strOr('name', ''), j.flag('yen') ? 1 : 0),
  );

  final String name;
  final bool yen;
  final String cat;
}

/// Mẫu dòng Thanh toán lô (API `ImportRules::payTemplate`).
class NkPayTemplate {
  const NkPayTemplate({
    this.rows = const [],
    this.incoRows = const {},
    this.incoRowsNeutral,
    this.insertBefore = 'Thuế nhập khẩu',
  });

  factory NkPayTemplate.fromJson(Map<String, dynamic> j) {
    Map<String, List<NkTplRow>> byInco(Map<String, dynamic> inco) => {
      for (final e in inco.entries)
        if (e.value is List)
          e.key.toUpperCase(): [
            for (final r in (e.value as List).whereType<Map>())
              NkTplRow.fromJson(Map<String, dynamic>.from(r)),
          ],
    };
    return NkPayTemplate(
      rows: j.mapList('rows').map(NkTplRow.fromJson).toList(),
      incoRows: byInco(j.child('inco_rows')),
      incoRowsNeutral: j['inco_rows_neutral'] is Map
          ? byInco(j.child('inco_rows_neutral'))
          : null,
      insertBefore: j.strOr('insert_before', 'Thuế nhập khẩu'),
    );
  }

  final List<NkTplRow> rows;
  final Map<String, List<NkTplRow>> incoRows;

  /// Như [incoRows] nhưng tên bỏ chữ "Nhật" ("Phí nội địa nước xuất…") — cho
  /// lô `origin_jp == false` (API PR #294). null = API cũ không gửi.
  final Map<String, List<NkTplRow>>? incoRowsNeutral;

  final String insertBefore;

  /// Dòng theo điều kiện giao của lô: lô không nhập từ Nhật ([originJp]
  /// false) dùng [incoRowsNeutral] (thiếu thì [incoRows]); còn lại như cũ.
  Map<String, List<NkTplRow>> incoRowsFor(bool? originJp) =>
      originJp == false ? incoRowsNeutral ?? incoRows : incoRows;
}

/// Một dòng của Thanh toán lô: khoản đã lưu ([cost]) hoặc dòng mẫu chưa nhập
/// số ([cost] null).
class NkPayRow {
  const NkPayRow({
    required this.name,
    required this.yen,
    required this.cat,
    this.cost,
    this.tpl = false,
    this.inco,
  });

  final String name;
  final bool yen;
  final String cat;
  final NkCost? cost;

  /// Dòng đến từ mẫu chung / `pay_rows` của lô.
  final bool tpl;

  /// Điều kiện giao làm dòng xuất hiện ("thêm vì mua theo FOB").
  final String? inco;

  bool get filled => cost != null;

  /// Khoản có số (đi vào tổng) — web `hasAmount`.
  bool get hasAmount => (cost?.jpy ?? 0) > 0 || (cost?.vnd ?? 0) > 0;

  /// Dòng nhận số ¥: dòng mẫu ¥ hoặc khoản đã có ¥.
  bool get yenRow => yen || (cost?.jpy ?? 0) > 0;
}

final _outside = RegExp(r'^tiền hàng thanh toán ngoài');
final _goodsName = RegExp(r'^tiền hàng');

String _ci(String s) => s.trim().toLowerCase();

/// Dựng dòng (web `buildRows`): thứ tự `pay_rows` của lô (chưa có → mẫu),
/// chèn dòng theo điều kiện giao trước "Thuế nhập khẩu"; khớp khoản theo tên
/// (không phân biệt hoa thường); khoản bảng kê / tờ khai chưa khớp chiếm dòng
/// mẫu cùng nhóm; khoản còn lại: "thanh toán ngoài" sau dòng tiền hàng cuối,
/// khác xếp cuối.
List<NkPayRow> buildPayRows(NkLot lot, NkPayTemplate? tpl) {
  final costs = lot.costs;
  final base = <({String name, bool yen, String cat, String? inco})>[
    if (lot.payRows.isNotEmpty)
      for (final r in lot.payRows)
        (
          name: r.name,
          yen: r.yen,
          cat: r.yen ? 'goods' : nkGuessCat(r.name),
          inco: null,
        )
    else
      for (final r in tpl?.rows ?? const <NkTplRow>[])
        (name: r.name, yen: r.yen, cat: r.cat, inco: null),
  ];
  final inco = (lot.inco ?? '').trim().toUpperCase();
  for (final r in tpl?.incoRowsFor(lot.originJp)[inco] ?? const <NkTplRow>[]) {
    final have = base.indexWhere((b) => _ci(b.name) == _ci(r.name));
    if (have >= 0) {
      final b = base[have];
      base[have] = (name: b.name, yen: b.yen, cat: b.cat, inco: inco);
      continue;
    }
    final before = tpl == null
        ? -1
        : base.indexWhere((b) => _ci(b.name).startsWith(_ci(tpl.insertBefore)));
    base.insert(before < 0 ? base.length : before, (
      name: r.name,
      yen: r.yen,
      cat: r.cat,
      inco: inco,
    ));
  }

  final used = <String>{};
  final matched = <NkCost?>[
    for (final b in base)
      () {
        final c = costs
            .where((x) => !used.contains(x.cid) && _ci(x.name) == _ci(b.name))
            .firstOrNull;
        if (c != null) used.add(c.cid);
        return c;
      }(),
  ];
  for (var i = 0; i < base.length; i++) {
    if (matched[i] != null) continue;
    final b = base[i];
    final c = costs
        .where(
          (x) =>
              !used.contains(x.cid) &&
              (x.lock == NkCostLock.bill || x.src != null) &&
              nkCatOf(x) == b.cat &&
              !base.any((o) => _ci(o.name) == _ci(x.name)),
        )
        .firstOrNull;
    if (c != null) {
      used.add(c.cid);
      matched[i] = c;
    }
  }
  final rows = <NkPayRow>[
    for (var i = 0; i < base.length; i++)
      NkPayRow(
        name: matched[i]?.name ?? base[i].name,
        yen: base[i].yen || (matched[i]?.jpy ?? 0) > 0,
        cat: matched[i] == null ? base[i].cat : nkCatOf(matched[i]!),
        cost: matched[i],
        tpl: true,
        inco: base[i].inco,
      ),
  ];
  for (final c in costs) {
    if (used.contains(c.cid)) continue;
    final out = _outside.hasMatch(_ci(c.name));
    final row = NkPayRow(
      name: c.name,
      yen: out || c.jpy > 0,
      cat: nkCatOf(c),
      cost: c,
    );
    if (out) {
      rows.insert(outsideAt(rows), row);
    } else {
      rows.add(row);
    }
  }
  return rows;
}

/// Chỗ chèn khoản "Tiền hàng thanh toán ngoài" mới: sau dòng tiền hàng cuối.
int outsideAt(List<NkPayRow> rows) {
  var at = -1;
  for (var i = 0; i < rows.length; i++) {
    final n = _ci(rows[i].name);
    if (_outside.hasMatch(n) || _goodsName.hasMatch(n)) at = i;
  }
  return at + 1;
}

/// Tên khoản "Thanh toán ngoài" tiếp theo (web `pay.add.outName`).
String nextOutsideName(List<NkPayRow> rows) {
  final n = rows.where((r) => _outside.hasMatch(_ci(r.name))).length;
  return 'Tiền hàng thanh toán ngoài · lần ${n + 1}';
}

/// Tổng của các dòng có số (web `payTotals`): ₫ (NCC hoàn âm), đã trả, dự
/// kiến, ¥ đã trả NCC.
class NkPayTotals {
  const NkPayTotals({
    this.count = 0,
    this.jpy = 0,
    this.vnd = 0,
    this.paidVnd = 0,
    this.openVnd = 0,
    this.openCount = 0,
    this.paidYen = 0,
  });

  factory NkPayTotals.of(List<NkPayRow> rows) {
    var count = 0, jpy = 0, vnd = 0, paidVnd = 0, openVnd = 0;
    var openCount = 0, paidYen = 0;
    for (final r in rows) {
      final c = r.cost;
      if (c == null || !r.hasAmount) continue;
      final signed = c.refund ? -c.vnd : c.vnd;
      count++;
      if (r.yenRow) jpy += c.jpy;
      vnd += signed;
      if (c.paid) {
        paidVnd += signed;
        if (r.yenRow) paidYen += c.jpy;
      } else {
        openVnd += signed;
        openCount++;
      }
    }
    return NkPayTotals(
      count: count,
      jpy: jpy,
      vnd: vnd,
      paidVnd: paidVnd,
      openVnd: openVnd,
      openCount: openCount,
      paidYen: paidYen,
    );
  }

  final int count;
  final int jpy;
  final int vnd;
  final int paidVnd;
  final int openVnd;
  final int openCount;
  final int paidYen;
}

/// D4 (web `lastYenPayRate`): tỉ giá ₫/¥ của LẦN TRẢ ¥ GẦN NHẤT trong các khoản
/// của lô (Đã trả, có cả ¥ và ₫, không phải NCC giảm / hoàn). Cùng ngày: dòng
/// đứng sau là lần trả sau. Không có → null. Đa ngành Đợt 4: ₫ / 1 đơn vị lớn
/// ngoại tệ của lô (₫ × 10^exponent ÷ fx; JPY y như cũ).
double? lastYenPayRate(List<NkCost> costs) {
  String? bestDate;
  double? rate;
  for (final c in costs) {
    if (!c.paid || c.refund || c.jpy <= 0 || c.vnd <= 0) continue;
    final d = c.date ?? '';
    if (bestDate == null || d.compareTo(bestDate) >= 0) {
      bestDate = d;
      rate = FxMoney.perMajor(c.vnd, c.jpy, exponent: c.fxExponent);
    }
  }
  return rate;
}

/// Ước ₫ của khoản ¥ còn Dự kiến chưa ghi số ₫ (web `estVnd`, D4): ¥ × tỉ
/// giá lần trả gần nhất. Đã trả, NCC giảm / hoàn, đã có số ₫ → null.
/// [exponent] = exponent ngoại tệ của lô (đa ngành Đợt 4): ₫ = round(fx ×
/// rate ÷ 10^exponent); 0 (JPY) = biểu thức cũ.
int? estVnd({
  required int jpy,
  required int vnd,
  required bool paid,
  required bool refund,
  required double? rate,
  int exponent = 0,
}) {
  if (paid || refund || rate == null || rate <= 0 || jpy <= 0 || vnd > 0) {
    return null;
  }
  return FxMoney.toVnd(jpy, rate, exponent: exponent);
}

/// `YYYY-MM` → "10/2026".
String nkMonthOf(String ym) {
  final p = ym.split('-');
  if (p.length < 2) return ym;
  return '${int.tryParse(p[1]) ?? p[1]}/${p[0]}';
}
