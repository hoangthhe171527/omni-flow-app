import 'package:flutter/foundation.dart';

import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/search/omni_fold.dart';
import '../../../core/utils/json.dart';
import 'inventory_format.dart';
import 'kho_models.dart';

/// Danh mục hàng + Hàng mới đủ như web (KHO-3, artifact `kho/kho.src.html`
/// khối kho-catalog*, kho-new-goods, kho-ng-*). Hợp đồng: web
/// `src/core/api/contracts/kho.ts` (`khoCatalogSchema`, `khoStatsSchema`,
/// `khoLedgerRowSchema`), API `modules/Kho` (`KhoSetup`, `KhoItems`).

// ---------------------------------------------------------------- loại hàng

/// Mẫu xử lý (mã → nhãn ô chọn) theo gói ngành (`templates[].label`, Đợt 3b
/// `04-QUY-TRINH.md` §2.2), theo thứ tự API (chưa có bản khai báo → danh mục
/// piano đóng sẵn). Nhãn rỗng → chữ piano đóng sẵn, không có thì mã.
Map<String, String> get khoRefurbTpls => {
  for (final t in Vocab.catalogs.templates)
    t.key: t.label ?? IndustryCatalogs.piano.template(t.key)?.label ?? t.key,
};

/// Mẫu đã lưu nếu gói còn mẫu đó; mẫu lạ / chưa đặt (công ty đổi gói) coi như
/// chưa đặt → mẫu mặc định: `acoustic` (piano, như trước), không có thì
/// `none`.
String khoTplOrDefault(String? tpl) {
  final tpls = khoRefurbTpls;
  if (tpl != null && tpls.containsKey(tpl)) return tpl;
  if (tpls.containsKey('acoustic')) return 'acoustic';
  return tpls.containsKey('none') || tpls.isEmpty ? 'none' : tpls.keys.first;
}

/// Chữ ngắn của quy trình trên dòng loại hàng (artifact kho-catalog-kinds).
/// Ba mẫu piano giữ chữ cũ; mẫu khác của gói = `templates[].short` viết
/// thường đầu.
String khoTplShort(String? tpl) {
  final t = khoTplOrDefault(tpl);
  return switch (t) {
    'electric' => '3 khâu',
    'none' => 'không ${Vocab.refurb}',
    'acoustic' => '10 việc',
    final String key => switch (Vocab.catalogs.template(key)) {
      final IndustryTemplate tp => _lowerFirst(tp.short ?? tp.label ?? key),
      null => '10 việc',
    },
  };
}

String _lowerFirst(String s) =>
    s.isEmpty ? s : '${s.substring(0, 1).toLowerCase()}${s.substring(1)}';

/// Một loại trong cây loại hàng, kèm độ sâu (web `kindOptions`).
typedef KhoKindNode = ({KhoKind kind, int depth});

/// Cây loại hàng dàn phẳng: cha trước, con thụt vào sau ([byQty] khác null:
/// chỉ loại theo số lượng / theo cây — vẫn đi qua cha khác cách quản lý).
List<KhoKindNode> khoKindTree(List<KhoKind> kinds, {bool? byQty}) {
  final ids = {for (final k in kinds) k.id};
  final children = <String, List<KhoKind>>{};
  for (final k in kinds) {
    final p = k.parentId != null && ids.contains(k.parentId) ? k.parentId! : '';
    (children[p] ??= []).add(k);
  }
  final out = <KhoKindNode>[];
  final seen = <String>{};
  void walk(String parent, int depth) {
    for (final k in children[parent] ?? const <KhoKind>[]) {
      if (!seen.add(k.id)) continue;
      if (byQty == null || k.byQty == byQty) out.add((kind: k, depth: depth));
      walk(k.id, depth + 1);
    }
  }

  walk('', 0);
  return out;
}

/// Id loại [id] và mọi loại con cháu (lọc theo loại gồm cả nhánh con — API
/// `kindWithDescendants`).
Set<String> khoKindBranch(List<KhoKind> kinds, String id) {
  final out = <String>{};
  final queue = [id];
  while (queue.isNotEmpty) {
    final cur = queue.removeAt(0);
    if (!out.add(cur)) continue;
    for (final k in kinds) {
      if (k.parentId == cur) queue.add(k.id);
    }
  }
  return out;
}

/// Ngưỡng tồn lâu hiệu lực của loại [id]: ngưỡng riêng → loại cha gần nhất
/// có ngưỡng → 90 ngày (API `KhoSetup::agedThresholds`).
int khoAgedDaysOf(List<KhoKind> kinds, String id) {
  final byId = {for (final k in kinds) k.id: k};
  final seen = <String>{};
  String? cur = id;
  while (cur != null && byId.containsKey(cur) && seen.add(cur)) {
    final own = byId[cur]!.agedDays;
    if (own != null && own > 0) return own;
    cur = byId[cur]!.parentId;
  }
  return 90;
}

/// Chữ phụ của một loại (artifact kho-catalog-kinds): cách quản lý · quy
/// trình · tồn lâu · bảo hành.
String khoKindSummary(KhoKind k) => [
  if (k.byQty) 'theo số lượng' else 'theo từng ${Vocab.unit}',
  if (!k.byQty) khoTplShort(k.refurbTpl),
  if (!k.byQty && k.agedDays != null) 'tồn lâu ${k.agedDays} ngày',
  if (k.warrantyMonths != null && k.warrantyMonths! > 0)
    'BH ${k.warrantyMonths} tháng',
].join(' · ');

/// Nơi đang dùng một loại (`GET /kho/kinds/{id}/usage`, K-21).
@immutable
class KhoKindUsage {
  const KhoKindUsage({
    this.catalog = 0,
    this.units = 0,
    this.items = 0,
    this.lots = 0,
    this.children = 0,
    this.deletable = false,
  });

  factory KhoKindUsage.fromJson(Map<String, dynamic> j) => KhoKindUsage(
    catalog: j.intOr('catalog'),
    units: j.intOr('units'),
    items: j.intOr('items'),
    lots: j.intOr('lots'),
    children: j.intOr('children'),
    deletable: j.flag('deletable'),
  );

  final int catalog;
  final int units;
  final int items;
  final int lots;
  final int children;
  final bool deletable;

  bool get used => catalog + units + items + lots > 0;

  /// Câu web `catalog.kindUsage` / `catalog.kindUnused`.
  String get text => used
      ? 'Đang dùng ở $catalog mã hàng, $units ${Vocab.unitNoun}, $items model hàng mới, '
            '$lots lô. Đổi tên thì các mục này đổi theo; đơn hàng cũ giữ tên cũ.'
      : 'Chưa có mã hàng, ${Vocab.unitNoun} hay lô nào dùng loại này.';
}

// ---------------------------------------------------------------- mã hàng

/// Khoá so trùng `hãng|model` như API `Text::key` / web `modelKey`: bỏ dấu,
/// đ → d, chữ thường, bỏ mọi khoảng trắng.
String khoModelKey(String? brand, String? model) => [
  brand,
  model,
].map((p) => omniFold(p ?? '').replaceAll(RegExp(r'\s+'), '')).join('|');

/// Một mã của Danh mục hàng (`GET /kho/catalog`).
@immutable
class KhoCatalogEntry {
  const KhoCatalogEntry({
    required this.id,
    this.kindId = '',
    this.brand = '',
    this.model = '',
    this.name = '',
    this.size,
    this.keys,
    this.pedal,
    this.ws,
    this.rt,
    this.floor,
    this.refurbTpl,
    this.desc,
    this.note,
    this.photo,
    this.attrs = const {},
  });

  factory KhoCatalogEntry.fromJson(Map<String, dynamic> j) => KhoCatalogEntry(
    id: j.strOr('id', ''),
    kindId: j.strOr('kind_id', ''),
    brand: j.strOr('brand', ''),
    model: j.strOr('model', ''),
    name: j.strOr('name', ''),
    size: j.str('size'),
    keys: j.dbl('keys')?.round(),
    pedal: j.str('pedal'),
    ws: j.dbl('ws')?.round(),
    rt: j.dbl('rt')?.round(),
    floor: j.dbl('floor')?.round(),
    refurbTpl: j.str('refurb_tpl'),
    desc: j.str('desc'),
    note: j.str('note'),
    photo: j.str('photo'),
    attrs: khoAttrValues(j['attrs']),
  );

  final String id;
  final String kindId;
  final String brand;
  final String model;
  final String name;
  final String? size;
  final int? keys;
  final String? pedal;
  final int? ws;
  final int? rt;
  final int? floor;

  /// Quy trình tân trang mẫu; null = theo loại hàng.
  final String? refurbTpl;
  final String? desc;
  final String? note;
  final String? photo;

  /// Giá trị thuộc tính (Đợt 3c; `size` · `keys` · `pedal` phản chiếu trường
  /// gốc).
  final Map<String, Object> attrs;

  /// Giá trị thuộc tính [key] — chỉ đọc [attrs].
  Object? attr(String key) => khoAttrOf(key, attrs);

  /// Tên hiện: tên hàng, không có thì hãng + mã.
  String get label {
    if (name.trim().isNotEmpty) return name;
    final n = [brand, model].where((s) => s.trim().isNotEmpty).join(' ');
    return n.isEmpty ? model : n;
  }

  String get key => khoModelKey(brand, model);
}

/// Số liệu một kho (`/kho/stats` → `warehouses.<id>`).
typedef KhoWarehouseStat = ({int units, int items, double? value});

/// Số liệu theo kho / loại / mã (`GET /kho/stats`).
@immutable
class KhoStats {
  const KhoStats({
    this.models = const {},
    this.refurb = const {},
    this.kindUnits = const {},
    this.kindItems = const {},
    this.warehouses = const {},
  });

  factory KhoStats.fromJson(Map<String, dynamic> j) {
    final kinds = j['kinds'];
    final units = <String, int>{};
    final items = <String, int>{};
    if (kinds is Map) {
      for (final MapEntry(:key, :value) in kinds.entries) {
        if (value is Map) {
          final v = Map<String, dynamic>.from(value);
          units['$key'] = v.intOr('units');
          items['$key'] = v.intOr('items');
        }
      }
    }
    final whs = j['warehouses'];
    return KhoStats(
      models: j.countMap('models'),
      // PHP trả `[]` khi rỗng → countMap đọc được (không phải Map → rỗng).
      refurb: j.countMap('refurb'),
      kindUnits: units,
      kindItems: items,
      warehouses: {
        if (whs is Map)
          for (final MapEntry(:key, :value) in whs.entries)
            if (value is Map)
              '$key': (
                units: Map<String, dynamic>.from(value).intOr('units'),
                items: Map<String, dynamic>.from(value).intOr('items'),
                value: Map<String, dynamic>.from(value).dbl('value'),
              ),
      },
    );
  }

  /// Kho → số cây, số chiếc hàng mới, giá vốn tồn (cây + hàng mới; null khi
  /// thiếu `kho.cost`) — Danh sách kho (KHO-7).
  final Map<String, KhoWarehouseStat> warehouses;

  KhoWarehouseStat statOf(String warehouseId) =>
      warehouses[warehouseId] ?? (units: 0, items: 0, value: null);

  /// Khoá `hãng|model` ([khoModelKey]) → số cây còn tồn.
  final Map<String, int> models;

  /// Khoá `hãng|model` → số cây còn tồn đang tân trang (K-19).
  final Map<String, int> refurb;
  final Map<String, int> kindUnits;
  final Map<String, int> kindItems;

  int stockOf(KhoCatalogEntry c) => models[c.key] ?? 0;
  int refurbOf(KhoCatalogEntry c) => refurb[c.key] ?? 0;
}

/// Model có cây trong kho mà danh mục chưa có (`GET /kho/catalog-pull`).
@immutable
class KhoPullCandidate {
  const KhoPullCandidate({
    required this.key,
    this.brand = '',
    this.model = '',
    this.kindId = '',
    this.size,
    this.pedal,
    this.rt,
    this.units = 0,
  });

  factory KhoPullCandidate.fromJson(Map<String, dynamic> j) => KhoPullCandidate(
    key: j.strOr('key', ''),
    brand: j.strOr('brand', ''),
    model: j.strOr('model', ''),
    kindId: j.strOr('kind_id', ''),
    size: j.str('size'),
    pedal: j.str('pedal'),
    rt: j.dbl('rt')?.round(),
    units: j.intOr('units'),
  );

  final String key;
  final String brand;
  final String model;
  final String kindId;
  final String? size;
  final String? pedal;
  final int? rt;
  final int units;

  String get name => [brand, model].where((s) => s.isNotEmpty).join(' ');
}

// ---------------------------------------------------------- sổ hàng mới

/// Một dòng sổ chuyển động của hàng mới (`GET /kho/items-ledger`, `ledger`
/// của `GET /kho/items/{id}`).
@immutable
class KhoItemLedgerRow {
  const KhoItemLedgerRow({
    this.id = '',
    this.date = '',
    this.docId = '',
    this.docType = '',
    this.docCode = '',
    this.kind = '',
    this.itemId,
    this.warehouseId = '',
    this.qtyIn = 0,
    this.qtyOut = 0,
    this.valueIn,
    this.valueOut,
    this.reversal = false,
    this.name,
  });

  factory KhoItemLedgerRow.fromJson(Map<String, dynamic> j) => KhoItemLedgerRow(
    id: j.strOr('id', ''),
    date: j.strOr('date', ''),
    docId: j.strOr('doc_id', ''),
    docType: j.strOr('doc_type', ''),
    docCode: j.strOr('doc_code', ''),
    kind: j.strOr('kind', ''),
    itemId: j.str('item_id'),
    warehouseId: j.strOr('warehouse_id', ''),
    qtyIn: j.intOr('qty_in'),
    qtyOut: j.intOr('qty_out'),
    valueIn: j.dbl('value_in'),
    valueOut: j.dbl('value_out'),
    reversal: (j.str('reversal_of') ?? '').isNotEmpty,
    name: j.str('name'),
  );

  final String id;
  final String date;
  final String docId;
  final String docType;
  final String docCode;

  /// `in` | `out` | `transfer_in` | `transfer_out` | `revalue`…
  final String kind;
  final String? itemId;
  final String warehouseId;
  final int qtyIn;
  final int qtyOut;
  final double? valueIn;
  final double? valueOut;
  final bool reversal;

  /// Hãng model màu (chỉ `items-ledger`); null = model đã xoá.
  final String? name;

  int get net => qtyIn - qtyOut;
  bool get transfer => kind == 'transfer_in' || kind == 'transfer_out';
}

/// Một dòng lịch sử nhập xuất đã gộp (hai vế chuyển kho thành một dòng).
typedef KhoHistoryLine = ({
  String date,
  String docType,
  String docCode,
  bool reversal,

  /// Chênh số chiếc (+ nhập, − xuất); chuyển kho = số chiếc đã chuyển.
  int qty,
  bool transfer,
  String? fromWarehouseId,
  String? toWarehouseId,
  String? warehouseId,

  /// Giá trị dòng (vào − ra); null khi thiếu `kho.cost`.
  double? value,
});

/// Gộp sổ của một mã: mới nhất trước, hai vế chuyển kho thành một dòng; tối
/// đa [limit] dòng (artifact kho-ng-item: 10 dòng).
List<KhoHistoryLine> khoItemHistory(
  List<KhoItemLedgerRow> rows, {
  int limit = 10,
}) {
  final out = <KhoHistoryLine>[];
  final transfers = <String, int>{};
  final sorted = [...rows]..sort((a, b) => b.date.compareTo(a.date));
  for (final r in sorted) {
    if (r.transfer) {
      final at = transfers[r.docId];
      final out0 = r.kind == 'transfer_out';
      if (at != null) {
        final l = out[at];
        out[at] = (
          date: l.date,
          docType: l.docType,
          docCode: l.docCode,
          reversal: l.reversal,
          qty: out0 ? r.qtyOut - r.qtyIn : l.qty,
          transfer: true,
          fromWarehouseId: out0 ? r.warehouseId : l.fromWarehouseId,
          toWarehouseId: out0 ? l.toWarehouseId : r.warehouseId,
          warehouseId: null,
          value: null,
        );
        continue;
      }
      transfers[r.docId] = out.length;
      out.add((
        date: r.date,
        docType: r.docType,
        docCode: r.docCode,
        reversal: r.reversal,
        qty: out0 ? r.qtyOut - r.qtyIn : r.qtyIn - r.qtyOut,
        transfer: true,
        fromWarehouseId: out0 ? r.warehouseId : null,
        toWarehouseId: out0 ? null : r.warehouseId,
        warehouseId: null,
        value: null,
      ));
      continue;
    }
    final v = r.valueIn == null && r.valueOut == null
        ? null
        : (r.valueIn ?? 0) - (r.valueOut ?? 0);
    out.add((
      date: r.date,
      docType: r.docType,
      docCode: r.docCode,
      reversal: r.reversal,
      qty: r.net,
      transfer: false,
      fromWarehouseId: null,
      toWarehouseId: null,
      warehouseId: r.warehouseId,
      value: v,
    ));
  }
  return out.length > limit ? out.sublist(0, limit) : out;
}

/// `+10`, `−2`, `0` (dấu trừ U+2212 như artifact).
String khoSignedQty(int n) => n > 0
    ? '+${InventoryFormat.number(n)}'
    : n < 0
    ? '−${InventoryFormat.number(-n)}'
    : '0';

/// Một mã hàng mới kèm sổ (`GET /kho/items/{id}`).
typedef KhoItemDetail = ({KhoItem item, List<KhoItemLedgerRow> ledger});

// ------------------------------------------------------------ Hàng mới

/// Phân đoạn của Hàng mới (artifact kho-new-goods).
enum KhoItemTab {
  all('Tất cả'),
  available('Còn bán'),
  held('Đã giữ cho đơn'),
  soldOut('Hết'),
  incoming('Sắp về');

  const KhoItemTab(this.label);
  final String label;

  bool matches(KhoItem i) => switch (this) {
    all => true,
    available => i.available > 0,
    held => i.held > 0,
    soldOut => i.available <= 0,
    incoming => i.incoming > 0,
  };
}

/// Tổng của danh sách Hàng mới (web cộng trên các dòng đang lọc).
typedef KhoItemTotals = ({
  int models,
  int qty,
  int held,
  int available,
  int incoming,
  double? value,
});

KhoItemTotals khoItemTotals(List<KhoItem> items) {
  var qty = 0, held = 0, available = 0, incoming = 0;
  double? value;
  for (final i in items) {
    qty += i.qty;
    held += i.held;
    available += i.available;
    incoming += i.incoming;
    if (i.value != null) value = (value ?? 0) + i.value!;
  }
  return (
    models: items.length,
    qty: qty,
    held: held,
    available: available,
    incoming: incoming,
    value: value,
  );
}

// -------------------------------------------------- Danh mục ↔ Excel

/// Cột Excel của Danh mục (web `CATALOG_COLS`): cùng bộ cho Xuất, Tệp mẫu và
/// Nhập — nhập lại tệp vừa xuất được ngay.
enum KhoCatalogCol {
  kind('Loại hàng', ['loai hang', 'loai']),
  brand('Hãng', ['hang', 'brand']),
  model('Mã hàng', ['ma hang', 'model']),
  name('Tên hàng', ['ten hang', 'ten']),
  rt('Giá lẻ', ['gia le']),
  ws('Giá sỉ', ['gia si']),
  floor('Giá sàn', ['gia san']),
  size('Cao (cm)', ['cao', 'size']),
  keys('Số phím', ['so phim']),
  pedal('Số pedal', ['so pedal', 'pedal']),
  tpl('Quy trình tân trang', ['quy trinh tan trang', 'tan trang']),
  desc('Mô tả', ['mo ta']),
  note('Ghi chú', ['ghi chu']);

  const KhoCatalogCol(this.label, this.aliases);
  final String label;
  final List<String> aliases;

  /// Bắt buộc khi nhập.
  bool get required => this == model || this == kind;
}

/// Mẫu một dòng trung lập theo gói ngành (không ghim tên sản phẩm ngành cụ thể).
const _sample = <KhoCatalogCol, String>{
  KhoCatalogCol.kind: 'Hàng theo mã',
  KhoCatalogCol.brand: 'Hãng mẫu',
  KhoCatalogCol.model: 'MD-01',
  KhoCatalogCol.name: 'Sản phẩm mẫu MD-01',
  KhoCatalogCol.rt: '41000000',
  KhoCatalogCol.ws: '35000000',
  KhoCatalogCol.floor: '33000000',
  KhoCatalogCol.size: '',
  KhoCatalogCol.keys: '',
  KhoCatalogCol.pedal: '',
  KhoCatalogCol.tpl: '',
};

const khoCatalogTemplateFile = 'mau-danh-muc-hang.xlsx';
const khoCatalogSheet = 'Danh mục hàng';

String khoCatalogExportFile(String isoDay) => 'danh-muc-hang-$isoDay.xlsx';

/// Tệp mẫu: dòng tiêu đề + một dòng mẫu (tự điền tên loại của công ty khi có [kinds]).
List<List<Object?>> khoCatalogTemplateTable({
  List<KhoKind> kinds = const [],
}) {
  final firstKind = kinds.firstOrNull?.name;
  return [
    [for (final c in KhoCatalogCol.values) c.label],
    [
      for (final c in KhoCatalogCol.values)
        c == KhoCatalogCol.kind && firstKind != null
            ? firstKind
            : (_sample[c] ?? ''),
    ],
  ];
}

/// Cột Excel cũ của thuộc tính mã hàng (Cao · Số phím · Số pedal) theo khoá.
const _rootCol = {
  'size': KhoCatalogCol.size,
  'keys': KhoCatalogCol.keys,
  'pedal': KhoCatalogCol.pedal,
};

/// Thuộc tính mã hàng MỚI (không phải cột cũ Cao · Số phím · Số pedal) của
/// các loại [kinds] — thêm cột Excel theo nhãn (Đợt 3c). API cũ / gói piano
/// → rỗng (đúng các cột cũ).
List<KhoAttrDef> khoCatalogExtraAttrs(List<KhoKind> kinds) => [
  for (final d in khoAttrsUnion([
    for (final k in kinds) k.attrs,
  ], KhoAttrOn.catalog))
    if (!khoAttrIsRoot(KhoAttrOn.catalog, d.key)) d,
];

/// Hàng Excel của mọi mã (Xuất Excel); [kinds] (Đợt 3c) thêm cột thuộc tính
/// mới sau Số pedal.
List<Map<String, Object?>> khoCatalogExcelRows(
  List<KhoCatalogEntry> list,
  String? Function(String id) kindName, {
  List<KhoKind> kinds = const [],
}) {
  final extra = khoCatalogExtraAttrs(kinds);
  return [for (final c in list) _catalogRow(c, kindName, extra)];
}

Map<String, Object?> _catalogRow(
  KhoCatalogEntry c,
  String? Function(String id) kindName,
  List<KhoAttrDef> extra,
) => {
  KhoCatalogCol.kind.label: kindName(c.kindId) ?? '',
  KhoCatalogCol.brand.label: c.brand,
  KhoCatalogCol.model.label: c.model,
  KhoCatalogCol.name.label: c.name,
  KhoCatalogCol.rt.label: c.rt ?? '',
  KhoCatalogCol.ws.label: c.ws ?? '',
  KhoCatalogCol.floor.label: c.floor ?? '',
  KhoCatalogCol.size.label: c.size ?? '',
  KhoCatalogCol.keys.label: c.keys ?? '',
  KhoCatalogCol.pedal.label: c.pedal ?? '',
  for (final d in extra)
    d.label: switch (c.attr(d.key)) {
      final num n => n,
      final v => khoAttrText(v),
    },
  KhoCatalogCol.tpl.label: khoRefurbTpls[c.refurbTpl] ?? '',
  KhoCatalogCol.desc.label: c.desc ?? '',
  KhoCatalogCol.note.label: c.note ?? '',
};

/// Chữ thường, bỏ dấu, bỏ phần trong ngoặc và ký tự thừa (web `norm`).
String khoCatalogNorm(Object? v) => omniFold('${v ?? ''}')
    .replaceAll(RegExp(r'\(.*?\)'), '')
    .replaceAll(RegExp('[^a-z0-9]+'), ' ')
    .trim();

/// Số tiền / số nguyên từ ô: "12.500.000", "12,500,000 đ", 12500000 →
/// 12500000; trống → null (web `toInt`).
int? khoCatalogInt(Object? v) {
  if (v is num) return v.isFinite ? v.round() : null;
  final d = '${v ?? ''}'.replaceAll(RegExp(r'[^\d]'), '');
  return d.isEmpty ? null : int.parse(d);
}

/// Lý do bỏ qua một dòng (artifact kho-catalog-import).
enum KhoCatalogSkip { noModel, noKind, duplicate }

/// Một dòng đọc được của tệp danh mục.
@immutable
class KhoCatalogImportRow {
  const KhoCatalogImportRow({
    required this.line,
    required this.model,
    this.brand = '',
    this.kindText = '',
    this.id,
    this.body,
    this.skip,
    this.dupLine,
  });

  /// Số dòng trong tệp (đánh số từ 1).
  final int line;
  final String model;
  final String brand;

  /// Chữ ô Loại hàng như trong tệp.
  final String kindText;

  /// Có khi cập nhật mã đã có.
  final String? id;

  /// Thân `POST` / `PUT /kho/catalog` (chỉ cột có trong tệp).
  final Map<String, Object?>? body;
  final KhoCatalogSkip? skip;

  /// Dòng đầu tiên có cùng mã (lý do [KhoCatalogSkip.duplicate]).
  final int? dupLine;

  bool get isUpdate => skip == null && id != null;
  bool get isCreate => skip == null && id == null;

  String get name => [brand, model].where((s) => s.isNotEmpty).join(' ');

  String get skipLabel => switch (skip) {
    KhoCatalogSkip.noModel => 'Thiếu Mã hàng',
    KhoCatalogSkip.noKind => 'Loại không có',
    KhoCatalogSkip.duplicate => 'Trùng mã dòng ${dupLine ?? ''}'.trim(),
    null => '',
  };
}

/// Kết quả đọc tệp: [headerFound] false = không thấy dòng tiêu đề có cột Mã
/// hàng trong 10 dòng đầu.
typedef KhoCatalogImport = ({List<KhoCatalogImportRow> rows, bool headerFound});

/// Đọc bảng (web `parseCatalogSheet`): tìm dòng tiêu đề trong 10 dòng đầu
/// (cần cột Mã hàng / Model), mỗi dòng sau thành một mã — trùng Hãng + Mã
/// hàng với danh mục thì cập nhật, chưa có thì thêm; thiếu mã, loại hàng
/// không có hoặc trùng dòng trên thì bỏ qua. Loại chưa có KHÔNG tự tạo.
KhoCatalogImport khoParseCatalogSheet(
  List<List<Object?>> rows, {
  required List<KhoKind> kinds,
  required List<KhoCatalogEntry> existing,
  int firstLine = 1,
}) {
  final want = {
    for (final c in KhoCatalogCol.values)
      c: {
        for (final a in [c.label, ...c.aliases]) khoCatalogNorm(a),
      },
  };
  // Cột thuộc tính mới (Đợt 3c): khớp nhãn hoặc khoá của thuộc tính.
  final extra = khoCatalogExtraAttrs(kinds);
  final attrWant = <String, String>{
    for (final d in extra) ...{
      khoCatalogNorm(d.label): d.key,
      khoCatalogNorm(d.key): d.key,
    },
  }..remove('');
  var headerAt = -1;
  var colOf = <KhoCatalogCol, int>{};
  var attrCol = <String, int>{};
  for (var r = 0; r < rows.length && r < 10; r++) {
    final found = <KhoCatalogCol, int>{};
    final attrs = <String, int>{};
    final row = rows[r];
    for (var i = 0; i < row.length; i++) {
      final n = khoCatalogNorm(row[i]);
      if (n.isEmpty) continue;
      var hit = false;
      for (final c in KhoCatalogCol.values) {
        if (want[c]!.contains(n) && !found.containsKey(c)) {
          found[c] = i;
          hit = true;
          break;
        }
      }
      if (hit) continue;
      if (attrWant[n] case final k?) attrs.putIfAbsent(k, () => i);
    }
    if (found.containsKey(KhoCatalogCol.model)) {
      headerAt = r;
      colOf = found;
      attrCol = attrs;
      break;
    }
  }
  if (headerAt < 0) return (rows: const [], headerFound: false);

  final kindByName = {for (final k in kinds) khoCatalogNorm(k.name): k.id};
  final kindById = {for (final k in kinds) k.id: k};
  final tplByName = <String, String>{
    for (final MapEntry(:key, :value) in khoRefurbTpls.entries) ...{
      khoCatalogNorm(key): key,
      khoCatalogNorm(value): key,
    },
  };
  final have = {for (final c in existing) c.key: c.id};
  final seen = <String, int>{};
  final out = <KhoCatalogImportRow>[];
  String str(Object? v) => '${v ?? ''}'.trim();
  for (var r = headerAt + 1; r < rows.length; r++) {
    final row = rows[r];
    Object? get(KhoCatalogCol c) {
      final i = colOf[c];
      return i == null || i >= row.length ? null : row[i];
    }

    if (row.every((c) => str(c).isEmpty)) continue;
    final line = firstLine + r;
    final model = str(get(KhoCatalogCol.model));
    final brand = str(get(KhoCatalogCol.brand));
    final kindText = str(get(KhoCatalogCol.kind));
    if (model.isEmpty) {
      out.add(
        KhoCatalogImportRow(
          line: line,
          model: model,
          brand: brand,
          kindText: kindText,
          skip: KhoCatalogSkip.noModel,
        ),
      );
      continue;
    }
    final kindId = kindByName[khoCatalogNorm(kindText)];
    if (kindId == null) {
      out.add(
        KhoCatalogImportRow(
          line: line,
          model: model,
          brand: brand,
          kindText: kindText,
          skip: KhoCatalogSkip.noKind,
        ),
      );
      continue;
    }
    final key = khoModelKey(brand, model);
    if (seen[key] case final first?) {
      out.add(
        KhoCatalogImportRow(
          line: line,
          model: model,
          brand: brand,
          kindText: kindText,
          skip: KhoCatalogSkip.duplicate,
          dupLine: first,
        ),
      );
      continue;
    }
    seen[key] = line;
    // Thuộc tính có cột trong tệp và loại của dòng có khai — cả cột cũ (Cao
    // · Số phím · Số pedal) cũng gửi qua `attrs` (Đợt 3c §3).
    final attrs = <String, Object?>{
      for (final d in khoAttrsFor(kindById[kindId]?.attrs, KhoAttrOn.catalog))
        if (attrCol[d.key] case final i?)
          d.key: khoAttrInput(d, str(i < row.length ? row[i] : null))
        else if (_rootCol[d.key] case final c? when colOf.containsKey(c))
          d.key: d.key == 'keys'
              ? khoCatalogInt(get(c))
              : khoAttrInput(d, str(get(c))),
    };
    // Chỉ ghi cột có trong tệp — cập nhật không xoá trường của cột vắng.
    final body = <String, Object?>{
      'kind_id': kindId,
      'brand': brand.isEmpty ? null : brand,
      'model': model,
      if (colOf.containsKey(KhoCatalogCol.name))
        'name': str(get(KhoCatalogCol.name)).isEmpty
            ? null
            : str(get(KhoCatalogCol.name)),
      for (final (c, k) in const [
        (KhoCatalogCol.rt, 'rt'),
        (KhoCatalogCol.ws, 'ws'),
        (KhoCatalogCol.floor, 'floor'),
      ])
        if (colOf.containsKey(c)) k: khoCatalogInt(get(c)),
      for (final (c, k) in const [
        (KhoCatalogCol.desc, 'desc'),
        (KhoCatalogCol.note, 'note'),
      ])
        if (colOf.containsKey(c)) k: str(get(c)).isEmpty ? null : str(get(c)),
      if (colOf.containsKey(KhoCatalogCol.tpl))
        'refurb_tpl': tplByName[khoCatalogNorm(get(KhoCatalogCol.tpl))],
      if (attrs.isNotEmpty) 'attrs': attrs,
    };
    out.add(
      KhoCatalogImportRow(
        line: line,
        model: model,
        brand: brand,
        kindText: kindText,
        id: have[key],
        body: body,
      ),
    );
  }
  return (rows: out, headerFound: true);
}
