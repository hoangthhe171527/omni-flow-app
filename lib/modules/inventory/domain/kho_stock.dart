import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/utils/fx_money.dart';
import 'inventory_format.dart';
import 'kho_models.dart';

/// Tồn kho (KHO-1, artifact `kho.src.html` › kho-stock…): phân đoạn, bộ lọc,
/// sắp xếp, cột hiển thị, gom theo mã, Xuất Excel — logic thuần, cùng quy tắc
/// web `omni-flow/src/modules/kho/ui/app/stock-page.tsx` + `domain/stock-*.ts`
/// và API `KhoStockController::units` (`tab`, `sort`, `dir`, lọc giá trị cột).

/// Phân đoạn Tồn kho (API `GET /kho/units?tab=`). Thứ tự = thứ tự viên trên
/// app (artifact: Còn bán đầu, Tất cả cuối). Nhãn `kho.json stock.tabs.*`.
enum KhoStockTab {
  available('available', 'Còn bán'),
  reserved('reserved', 'Đã giữ cho đơn'),
  retail('retail', 'Dành bán lẻ'),
  aged('aged', 'Tồn lâu'),
  all('all', 'Tất cả');

  const KhoStockTab(this.wire, this.label);
  final String wire;
  final String label;
}

/// Nguồn cây lọc được (web `UNIT_SOURCES`, nhãn `sourceName.*`).
enum KhoUnitSource {
  import('import', 'Nhập khẩu'),
  domestic('domestic', 'Mua trong nước'),
  buyback('buyback', 'Thu mua của khách'),
  manual('manual', 'Nhập lẻ');

  const KhoUnitSource(this.wire, this.label);
  final String wire;
  final String label;

  static KhoUnitSource? parse(String? raw) =>
      values.where((s) => s.wire == raw).firstOrNull;
}

/// Nhãn nguồn của một cây (gồm `return` = "Khách trả").
String khoSourceLabel(String source) =>
    KhoUnitSource.parse(source)?.label ??
    (source == 'return' ? 'Khách trả' : source);

/// Kênh bán (`?channel=`): `all` = Đại lý và bán lẻ, `retail` = Chỉ bán lẻ.
enum KhoStockChannel {
  all('all', 'Đại lý và bán lẻ'),
  retail('retail', 'Chỉ bán lẻ');

  const KhoStockChannel(this.wire, this.label);
  final String wire;
  final String label;
}

/// Kiểu giá trị của cột sắp xếp — quyết định chữ chiều sắp.
enum KhoSortKind { text, number, date }

/// Cột sắp được phía server (`KhoUnits::SORTS`, 17 khoá) + thuộc tính của
/// loại hàng (Đợt 3c, `sort=attr:<khoá>`). [needsCost]: chỉ người có
/// `kho.cost` (API 403 nếu thiếu). Bằng nhau theo [wire].
@immutable
final class KhoStockSort {
  const KhoStockSort._(
    this.wire,
    this.label, {
    this.kind = KhoSortKind.text,
    this.needsCost = false,
  });

  /// Sắp theo thuộc tính [d] (`sortable`): thuộc tính cũ của cây giữ khoá cũ
  /// (`color`… ≡ `attr:color`) và nhãn cũ; thuộc tính mới `attr:<khoá>`.
  factory KhoStockSort.attr(KhoAttrDef d) {
    if (_legacySorts[d.key] case final s?
        when khoAttrIsRoot(KhoAttrOn.unit, d.key)) {
      return KhoStockSort._(s.wire, khoAttrLabel(d, {d.key: s.label}));
    }
    return KhoStockSort._(
      'attr:${d.key}',
      khoAttrLabel(d),
      kind: d.isNumber ? KhoSortKind.number : KhoSortKind.text,
    );
  }

  static const name = KhoStockSort._('name', 'Hàng');
  static const brand = KhoStockSort._('brand', 'Hãng');
  static const model = KhoStockSort._('model', 'Model');
  static const serial = KhoStockSort._('serial', 'Serial');
  static const color = KhoStockSort._('color', 'Màu sắc');
  static const size = KhoStockSort._('size', 'Size');
  static const pedal = KhoStockSort._('pedal', 'Pedal');
  static const lot = KhoStockSort._('lot', 'Lô / nguồn');
  static const source = KhoStockSort._('source', 'Nguồn hàng');
  static const received = KhoStockSort._(
    'received',
    'Ngày nhập',
    kind: KhoSortKind.date,
  );
  static const days = KhoStockSort._(
    'days',
    'Ngày tồn',
    kind: KhoSortKind.number,
  );
  static const yen = KhoStockSort._(
    'yen',
    'Giá Yên',
    kind: KhoSortKind.number,
    needsCost: true,
  );
  static const invYen = KhoStockSort._(
    'invYen',
    'Giá Invoice (JPY)',
    kind: KhoSortKind.number,
    needsCost: true,
  );
  static const cost = KhoStockSort._(
    'cost',
    'Giá vốn (₫)',
    kind: KhoSortKind.number,
    needsCost: true,
  );
  static const ws = KhoStockSort._(
    'ws',
    'Giá sỉ (₫)',
    kind: KhoSortKind.number,
  );
  static const rt = KhoStockSort._(
    'rt',
    'Giá lẻ (₫)',
    kind: KhoSortKind.number,
  );
  static const note = KhoStockSort._('note', 'Ghi chú');

  /// Bộ cột cố định (dự phòng khi API chưa có `attrs`): Màu sắc · Size ·
  /// Pedal đứng sau Serial.
  static const values = [
    name,
    brand,
    model,
    serial,
    color,
    size,
    pedal,
    lot,
    source,
    received,
    days,
    yen,
    invYen,
    cost,
    ws,
    rt,
    note,
  ];

  static const _legacySorts = {'color': color, 'size': size, 'pedal': pedal};

  final String wire;
  final String label;
  final KhoSortKind kind;

  /// Chỉ người có `kho.cost`.
  final bool needsCost;

  /// Chữ của chiều sắp (web `stockSort.textAsc`… — font app không có mũi
  /// tên nên viết "đến").
  String dirLabel({required bool desc}) => switch (kind) {
    KhoSortKind.text => desc ? 'Z đến A' : 'A đến Z',
    KhoSortKind.number => desc ? 'Lớn đến nhỏ' : 'Nhỏ đến lớn',
    KhoSortKind.date => desc ? 'Mới đến cũ' : 'Cũ đến mới',
  };

  /// Nhãn theo ngoại tệ của lô ([FxMoney.commonSymbol]): ¥ (JPY / API cũ)
  /// giữ "Giá Yên", "Giá Invoice (JPY)"; một mã khác → "Giá USD", "Giá
  /// Invoice (USD)"; nhiều mã → "ngoại tệ". Cột khác giữ nguyên.
  KhoStockSort forCurrency(String? symbol) {
    if (symbol == FxMoney.symbol(FxMoney.legacy)) return this;
    final cur = symbol ?? 'ngoại tệ';
    return switch (wire) {
      'yen' => KhoStockSort._(
        wire,
        'Giá $cur',
        kind: kind,
        needsCost: needsCost,
      ),
      'invYen' => KhoStockSort._(
        wire,
        'Giá Invoice ($cur)',
        kind: kind,
        needsCost: needsCost,
      ),
      _ => this,
    };
  }

  @override
  bool operator ==(Object other) => other is KhoStockSort && other.wire == wire;

  @override
  int get hashCode => wire.hashCode;

  @override
  String toString() => 'KhoStockSort($wire)';
}

/// Cột lọc được theo giá trị (`GET /kho/units/values?field=`, web
/// `VALUE_FIELDS`): thuộc tính `filterable` của loại hàng (Đợt 3c). Thuộc
/// tính cũ của cây giữ tham số cũ (`?color=`, `field=color`) và nhãn cũ;
/// thuộc tính mới gửi `?attr_<khoá>=` / `field=attr:<khoá>`. Bằng nhau theo
/// [wire].
@immutable
final class KhoValueField {
  const KhoValueField._(this.key, this.label, {this.root = true});

  factory KhoValueField.attr(KhoAttrDef d) {
    if (_legacy[d.key] case final f?
        when khoAttrIsRoot(KhoAttrOn.unit, d.key)) {
      return KhoValueField._(d.key, khoAttrLabel(d, {d.key: f.label}));
    }
    return KhoValueField._(d.key, khoAttrLabel(d), root: false);
  }

  static const color = KhoValueField._('color', 'Màu sắc');
  static const size = KhoValueField._('size', 'Size');
  static const pedal = KhoValueField._('pedal', 'Pedal');

  /// Dự phòng khi API chưa có `attrs` (Màu sắc · Size · Pedal).
  static const values = [color, size, pedal];

  static const _legacy = {'color': color, 'size': size, 'pedal': pedal};

  /// Khoá thuộc tính.
  final String key;
  final String label;

  /// Trường gốc của cây (tham số cũ).
  final bool root;

  /// `field` của `/kho/units/values`.
  String get wire => root ? key : 'attr:$key';

  /// Tham số lọc của danh sách, ô số, cột giá trị.
  String get param => root ? key : 'attr_$key';

  /// Thứ tự tham số ổn định: cột cũ trước, rồi theo khoá.
  static int _compare(KhoValueField a, KhoValueField b) {
    int rank(KhoValueField f) =>
        f.root ? KhoValueField.values.indexWhere((v) => v.key == f.key) : 99;
    final r = rank(a).compareTo(rank(b));
    return r != 0 ? r : a.key.compareTo(b.key);
  }

  @override
  bool operator ==(Object other) =>
      other is KhoValueField && other.wire == wire;

  @override
  int get hashCode => wire.hashCode;

  @override
  String toString() => 'KhoValueField($wire)';
}

/// Loại theo cây đang xét: loại [kindId] và loại con của nó; không lọc
/// loại → mọi loại theo cây.
List<KhoKind> _unitKinds(List<KhoKind> kinds, String? kindId) {
  final units = [
    for (final k in kinds)
      if (!k.byQty) k,
  ];
  if (kindId == null) return units;
  final ids = {kindId};
  var grew = true;
  while (grew) {
    grew = false;
    for (final k in units) {
      if (k.parentId != null && ids.contains(k.parentId) && ids.add(k.id)) {
        grew = true;
      }
    }
  }
  return [
    for (final k in units)
      if (ids.contains(k.id)) k,
  ];
}

/// Thuộc tính cây của các loại đang xét thoả [test]; chưa có loại nào (meta
/// chưa tải, loại lọc không thấy) → null (dùng bộ cố định).
List<KhoAttrDef>? _unitAttrs(
  List<KhoKind> kinds,
  String? kindId,
  bool Function(KhoAttrDef d) test,
) {
  final pool = _unitKinds(kinds, kindId);
  if (pool.isEmpty) return null;
  return khoAttrsUnion([for (final k in pool) k.attrs], KhoAttrOn.unit, test);
}

/// Cột lọc giá trị của Tồn kho (Đợt 3c): thuộc tính `filterable` của cây ở
/// các loại đang xét; gói piano / API cũ → Màu sắc · Size · Pedal.
List<KhoValueField> khoValueFields(List<KhoKind> kinds, {String? kindId}) {
  final defs = _unitAttrs(kinds, kindId, (d) => d.filterable);
  return defs == null
      ? KhoValueField.values
      : [for (final d in defs) KhoValueField.attr(d)];
}

/// Cột sắp xếp của Tồn kho (Đợt 3c): cột cố định, thuộc tính `sortable` của
/// cây đứng sau Serial (chỗ của Màu sắc · Size · Pedal).
///
/// [currencies]: ngoại tệ của các lô — nhãn "Giá Yên" / "Giá Invoice (JPY)"
/// theo mã ([KhoStockSort.forCurrency]); rỗng = ¥ như cũ.
List<KhoStockSort> khoStockSorts(
  List<KhoKind> kinds, {
  String? kindId,
  Iterable<String?> currencies = const [],
}) {
  final sym = FxMoney.commonSymbol(currencies);
  return [for (final s in _khoStockSorts(kinds, kindId)) s.forCurrency(sym)];
}

List<KhoStockSort> _khoStockSorts(List<KhoKind> kinds, String? kindId) {
  final defs = _unitAttrs(kinds, kindId, (d) => d.sortable);
  if (defs == null) return KhoStockSort.values;
  final fixed = [
    for (final s in KhoStockSort.values)
      if (!KhoStockSort._legacySorts.containsKey(s.wire)) s,
  ];
  final at = fixed.indexOf(KhoStockSort.serial) + 1;
  return [
    ...fixed.take(at),
    for (final d in defs) KhoStockSort.attr(d),
    ...fixed.skip(at),
  ];
}

/// Giá trị đặc biệt "ô trống" của lọc cột (`__none`), nhãn `(Trống)`.
const khoValueNone = '__none';
const khoValueNoneLabel = '(Trống)';

/// NCC đặc biệt: cây chưa có nhà cung cấp (`supplier_id=__none`, K-08).
const khoNoSupplier = '__none';

/// Một giá trị của cột trong các cây khớp lọc (`/kho/units/values`).
typedef KhoUnitValue = ({String? value, int count});

const _keep = Object();

/// Bộ lọc + phân đoạn + sắp xếp của màn Tồn kho — giá trị bất biến, so sánh
/// bằng nhau theo tham số gửi API (dùng làm khoá provider).
@immutable
class KhoStockQuery {
  const KhoStockQuery({
    this.tab = KhoStockTab.available,
    this.q = '',
    this.kindId,
    this.warehouseId,
    this.lotId,
    this.source,
    this.supplierId,
    this.work,
    this.channel,
    this.values = const {},
    this.sort,
    this.desc = false,
  });

  final KhoStockTab tab;
  final String q;
  final String? kindId;
  final String? warehouseId;
  final String? lotId;
  final KhoUnitSource? source;

  /// Có thể là [khoNoSupplier].
  final String? supplierId;
  final KhoWork? work;
  final KhoStockChannel? channel;

  /// Lọc theo giá trị cột: cột → giá trị (có thể gồm [khoValueNone]).
  final Map<KhoValueField, List<String>> values;
  final KhoStockSort? sort;
  final bool desc;

  KhoStockQuery copyWith({
    KhoStockTab? tab,
    String? q,
    Object? kindId = _keep,
    Object? warehouseId = _keep,
    Object? lotId = _keep,
    Object? source = _keep,
    Object? supplierId = _keep,
    Object? work = _keep,
    Object? channel = _keep,
    Map<KhoValueField, List<String>>? values,
    Object? sort = _keep,
    bool? desc,
  }) => KhoStockQuery(
    tab: tab ?? this.tab,
    q: q ?? this.q,
    kindId: identical(kindId, _keep) ? this.kindId : kindId as String?,
    warehouseId: identical(warehouseId, _keep)
        ? this.warehouseId
        : warehouseId as String?,
    lotId: identical(lotId, _keep) ? this.lotId : lotId as String?,
    source: identical(source, _keep) ? this.source : source as KhoUnitSource?,
    supplierId: identical(supplierId, _keep)
        ? this.supplierId
        : supplierId as String?,
    work: identical(work, _keep) ? this.work : work as KhoWork?,
    channel: identical(channel, _keep)
        ? this.channel
        : channel as KhoStockChannel?,
    values: values ?? this.values,
    sort: identical(sort, _keep) ? this.sort : sort as KhoStockSort?,
    desc: desc ?? this.desc,
  );

  /// Đặt / bỏ lọc một cột giá trị (danh sách rỗng = bỏ lọc cột).
  KhoStockQuery withValues(KhoValueField f, List<String> picked) => copyWith(
    values: {
      for (final e in values.entries)
        if (e.key != f) e.key: e.value,
      if (picked.isNotEmpty) f: List.unmodifiable(picked),
    },
  );

  /// Bỏ mọi lọc của sheet (giữ phân đoạn, ô tìm, sắp xếp).
  KhoStockQuery clearFilters() =>
      KhoStockQuery(tab: tab, q: q, sort: sort, desc: desc);

  /// Số điều kiện lọc đang bật (viên "Lọc · N"; không tính ô tìm, sắp xếp).
  int get filterCount => [
    kindId,
    warehouseId,
    lotId,
    source,
    supplierId,
    work,
    channel,
    for (final v in values.values) v.isEmpty ? null : v,
  ].where((v) => v != null).length;

  /// Có điều kiện nào thu hẹp danh sách (câu trống "Không có cây nào khớp").
  bool get filtered =>
      q.trim().isNotEmpty || filterCount > 0 || tab != KhoStockTab.all;

  /// Tham số lọc chung cho danh sách, ô số và giá trị cột (API `FILTER_KEYS`
  /// + `work`).
  Map<String, Object?> filterParams() {
    final t = q.trim();
    return {
      if (t.isNotEmpty) 'q': t,
      'kind_id': ?kindId,
      'warehouse_id': ?warehouseId,
      'lot_id': ?lotId,
      'source': ?source?.wire,
      'supplier_id': ?supplierId,
      'work': ?work?.name,
      'channel': ?channel?.wire,
      for (final f in valueFields) f.param: ?khoJoinValues(values[f]),
    };
  }

  /// Cột đang lọc theo giá trị, thứ tự ổn định (Màu sắc · Size · Pedal
  /// trước, rồi thuộc tính mới theo khoá) — cho tham số, viên lọc, chữ tóm
  /// tắt.
  List<KhoValueField> get valueFields => [
    for (final e in values.entries)
      if (e.value.isNotEmpty) e.key,
  ]..sort(KhoValueField._compare);

  /// Tham số của `GET /kho/units` (chưa có trang).
  Map<String, Object?> listParams() => {
    'tab': tab.wire,
    ...filterParams(),
    if (sort case final s?) 'sort': s.wire,
    if (sort != null && desc) 'dir': 'desc',
  };

  /// Khoá của ô số (`/kho/units/summary` không theo phân đoạn, không theo
  /// sắp xếp): đổi phân đoạn không tải lại ô số.
  KhoStockQuery get summaryKey =>
      KhoStockQuery(q: q.trim(), tab: KhoStockTab.all).copyWith(
        kindId: kindId,
        warehouseId: warehouseId,
        lotId: lotId,
        source: source,
        supplierId: supplierId,
        work: work,
        channel: channel,
        values: values,
      );

  String get _key => jsonEncode(listParams());

  @override
  bool operator ==(Object other) =>
      other is KhoStockQuery && other._key == _key;

  @override
  int get hashCode => _key.hashCode;

  @override
  String toString() => 'KhoStockQuery($_key)';
}

/// `["Đen", "Trắng"]` → `"Đen,Trắng"` (dấu phẩy trong giá trị thành khoảng
/// trắng — web `joinValues`); rỗng → null.
String? khoJoinValues(List<String>? v) => v == null || v.isEmpty
    ? null
    : v.map((x) => x.replaceAll(',', ' ')).join(',');

// ---------------------------------------------------------------- cột

/// Thông tin hiện trên dòng phụ của cây (artifact kho-stock-view "Cột hiển
/// thị": bật / tắt + ↑↓, thay kéo cột của bảng web).
enum KhoStockCol {
  serial('Serial', on: true),
  lot('Lô / nguồn', on: true),
  days('Ngày tồn', on: true),
  warehouse('Kho', on: true, needsMulti: true),
  cost('Giá vốn', needsCost: true),
  spec('Màu · size · pedal'),
  yen('Giá Yên · Invoice', needsCost: true);

  const KhoStockCol(
    this.label, {
    this.on = false,
    this.needsCost = false,
    this.needsMulti = false,
  });

  final String label;

  /// Nhãn theo ngoại tệ của lô: cột giá ngoại tệ của mã khác ¥ thành "Giá
  /// USD · Invoice" (nhiều mã: "Giá ngoại tệ · Invoice"); còn lại [label].
  String labelFor(Iterable<String?> currencies) {
    if (this != KhoStockCol.yen) return label;
    final sym = FxMoney.commonSymbol(currencies);
    if (sym == FxMoney.symbol(FxMoney.legacy)) return label;
    return 'Giá ${sym ?? 'ngoại tệ'} · Invoice';
  }

  /// Mặc định bật.
  final bool on;

  /// Chỉ người có `kho.cost` (API bỏ trường tiền nếu thiếu).
  final bool needsCost;

  /// Chỉ khi công ty dùng nhiều kho.
  final bool needsMulti;
}

/// Thứ tự + cột đang bật của dòng phụ. Lưu tại máy ([encode] / [decode]).
@immutable
class KhoStockView {
  const KhoStockView({required this.order, required this.shown});

  static final standard = KhoStockView(
    order: KhoStockCol.values,
    shown: {
      for (final c in KhoStockCol.values)
        if (c.on) c,
    },
  );

  final List<KhoStockCol> order;
  final Set<KhoStockCol> shown;

  bool get isStandard =>
      listEquals(order, standard.order) && setEquals(shown, standard.shown);

  KhoStockView toggle(KhoStockCol c) => KhoStockView(
    order: order,
    shown: shown.contains(c) ? ({...shown}..remove(c)) : {...shown, c},
  );

  /// Đổi chỗ [c] với cột kề trên ([delta] = -1) / dưới (+1) trong [among]
  /// (các cột người xem thấy được trong sheet); ngoài biên thì giữ nguyên.
  KhoStockView move(KhoStockCol c, int delta, List<KhoStockCol> among) {
    final i = among.indexOf(c);
    final j = i + delta;
    if (i < 0 || j < 0 || j >= among.length) return this;
    final other = among[j];
    final next = [...order];
    final a = next.indexOf(c);
    final b = next.indexOf(other);
    next[a] = other;
    next[b] = c;
    return KhoStockView(order: next, shown: shown);
  }

  /// Cột người xem chỉnh được (bỏ cột tiền khi thiếu `kho.cost`, Kho khi một
  /// kho), theo thứ tự đang dùng.
  List<KhoStockCol> available({required bool cost, required bool multi}) => [
    for (final c in order)
      if ((!c.needsCost || cost) && (!c.needsMulti || multi)) c,
  ];

  /// Cột hiện trên dòng phụ.
  List<KhoStockCol> visible({required bool cost, required bool multi}) => [
    for (final c in available(cost: cost, multi: multi))
      if (shown.contains(c)) c,
  ];

  /// `serial,lot,days|serial,days` (thứ tự | đang bật).
  String encode() =>
      '${order.map((c) => c.name).join(',')}|'
      '${order.where(shown.contains).map((c) => c.name).join(',')}';

  /// Đọc bản lưu; hỏng / thiếu cột (bản app cũ) → mặc định, cột mới nối cuối.
  static KhoStockView decode(String? raw) {
    if (raw == null || !raw.contains('|')) return standard;
    final parts = raw.split('|');
    KhoStockCol? byName(String n) =>
        KhoStockCol.values.where((c) => c.name == n).firstOrNull;
    final order = <KhoStockCol>[
      for (final n in parts[0].split(',')) ?byName(n),
    ];
    if (order.isEmpty) return standard;
    for (final c in KhoStockCol.values) {
      if (!order.contains(c)) order.add(c);
    }
    final shown = <KhoStockCol>{
      for (final n in parts[1].split(',')) ?byName(n),
    };
    return KhoStockView(order: order.toSet().toList(), shown: shown);
  }

  @override
  bool operator ==(Object other) =>
      other is KhoStockView && other.encode() == encode();

  @override
  int get hashCode => encode().hashCode;
}

// ---------------------------------------------------------------- gom theo mã

/// Một dòng "Gom theo mã" (web `StockGroup`): các cây cùng hãng + model.
@immutable
class KhoStockGroup {
  const KhoStockGroup({
    required this.key,
    required this.kindId,
    required this.brand,
    required this.model,
    required this.units,
    required this.available,
    required this.reserved,
    required this.ready,
    required this.costSum,
    required this.costed,
    required this.oldest,
  });

  final String key;
  final String kindId;
  final String brand;
  final String model;
  final int units;
  final int available;
  final int reserved;

  /// Tân trang xong ([KhoUnit.refurbDone]).
  final int ready;
  final double costSum;

  /// Số cây có giá vốn — giá vốn trung bình = [costSum] / [costed].
  final int costed;

  /// Tồn lâu nhất (ngày).
  final int? oldest;

  String get name => [brand, model].where((s) => s.isNotEmpty).join(' ');

  double? get avgCost => costed == 0 ? null : costSum / costed;

  /// Đọc dòng gom từ `GET /kho/units/grouped` (Wave 2, G-K11).
  /// Khớp payload server: `total`, `available`, `reserved`, `total_cost`, `avg_days`
  /// (và giữ tương thích ngược với `count`/`units`, `cost_sum`/`avg_cost`, `oldest`/`max_days`).
  factory KhoStockGroup.fromServerJson(Map<String, dynamic> j) {
    final brand = (j['brand'] ?? '').toString();
    final model = (j['model'] ?? '').toString();
    final kindId = (j['kind_id'] ?? '').toString();
    final units =
        (j['total'] as num?)?.toInt() ??
        (j['count'] as num?)?.toInt() ??
        (j['units'] as num?)?.toInt() ??
        0;
    final avgCost = (j['avg_cost'] as num?)?.toDouble();
    final totalCost = (j['total_cost'] as num?)?.toDouble();
    final costSum =
        totalCost ??
        (j['cost_sum'] as num?)?.toDouble() ??
        (avgCost != null ? avgCost * units : 0);
    final costed =
        (j['costed'] as num?)?.toInt() ??
        ((totalCost != null && totalCost > 0) || avgCost != null ? units : 0);
    return KhoStockGroup(
      key: (j['key'] ?? '$brand|$model').toString().toLowerCase().replaceAll(
        RegExp(r'\s+'),
        '',
      ),
      kindId: kindId,
      brand: brand,
      model: model,
      units: units,
      available: (j['available'] as num?)?.toInt() ?? 0,
      reserved: (j['reserved'] as num?)?.toInt() ?? 0,
      ready: (j['ready'] as num?)?.toInt() ?? 0,
      costSum: costSum,
      costed: costed,
      oldest:
          (j['oldest'] as num?)?.toInt() ??
          (j['max_days'] as num?)?.toInt() ??
          (j['avg_days'] as num?)?.toInt(),
    );
  }
}

/// Cây sắp tới hạn giao hàng nhưng chưa tân trang xong (`GET /kho/units/urgent`, Wave 2).
@immutable
class KhoUrgentUnit {
  const KhoUrgentUnit({
    required this.id,
    this.brand = '',
    this.model = '',
    this.serial = '',
    this.orderId,
    this.orderCode,
    this.customerName,
    this.deliverOn,
    this.daysLeft,
  });

  factory KhoUrgentUnit.fromJson(Map<String, dynamic> j) => KhoUrgentUnit(
    id: (j['id'] ?? j['unit_id'] ?? '').toString(),
    brand: (j['brand'] ?? '').toString(),
    model: (j['model'] ?? '').toString(),
    serial: (j['serial'] ?? '').toString(),
    orderId: j['order_id']?.toString(),
    orderCode: j['order_code']?.toString(),
    customerName: j['customer_name']?.toString(),
    deliverOn: j['deliver_on']?.toString(),
    daysLeft: (j['days_left'] as num?)?.toInt(),
  );

  final String id;
  final String brand;
  final String model;
  final String serial;
  final String? orderId;
  final String? orderCode;
  final String? customerName;
  final String? deliverOn;
  final int? daysLeft;

  String get name => [brand, model].where((s) => s.isNotEmpty).join(' ');
}

/// Khoá gom (web `groupKey`): hãng + model, bỏ hoa thường và khoảng trắng.
String khoGroupKey(KhoUnit u) =>
    '${u.brand}|${u.model}'.toLowerCase().replaceAll(RegExp(r'\s+'), '');

/// Gom cây thành dòng theo mã, giữ thứ tự gặp đầu tiên (web `groupUnits`).
List<KhoStockGroup> khoGroupUnits(List<KhoUnit> units) {
  final order = <String>[];
  final acc = <String, List<KhoUnit>>{};
  for (final u in units) {
    final k = khoGroupKey(u);
    if (!acc.containsKey(k)) order.add(k);
    (acc[k] ??= []).add(u);
  }
  return [
    for (final k in order)
      () {
        final list = acc[k]!;
        final first = list.first;
        final costs = [
          for (final u in list)
            if (u.cost != null) u.cost!,
        ];
        final days = [
          for (final u in list)
            if (u.days != null) u.days!,
        ];
        return KhoStockGroup(
          key: k,
          kindId: first.kindId,
          brand: first.brand,
          model: first.model,
          units: list.length,
          available: list.where((u) => u.sale == KhoSale.available).length,
          reserved: list.where((u) => u.sale == KhoSale.reserved).length,
          ready: list.where((u) => u.refurbDone).length,
          costSum: costs.fold(0, (a, b) => a + b),
          costed: costs.length,
          oldest: days.isEmpty ? null : days.reduce((a, b) => a > b ? a : b),
        );
      }(),
  ];
}

// ---------------------------------------------------------------- chọn nhiều

/// Trần một lượt Dành bán lẻ (`POST /kho/units-retail`, `ids` ≤ 500).
const khoRetailMax = 500;

/// Cây đang giữ cho đơn trong các cây đã chọn: API bỏ qua khi bật / tắt
/// Dành bán lẻ hàng loạt (KH-22).
int khoHeldCount(Iterable<KhoUnit> picked) =>
    picked.where((u) => u.sale == KhoSale.reserved).length;

/// Câu kết quả Dành bán lẻ (web `stock.retailDone` / `retailSkipped`).
String khoRetailDoneText(int changed, int skipped) => skipped > 0
    ? 'Đã đổi $changed ${Vocab.unit} · bỏ qua $skipped ${Vocab.unit} đang giữ cho đơn'
    : 'Đã đổi $changed ${Vocab.unit}';

/// Cây sẽ gửi đi khi chuyển sang [toWarehouseId]: bỏ cây đã ở kho đó (web
/// `StockTransferDialog`).
List<KhoUnit> khoTransferMoving(List<KhoUnit> units, String? toWarehouseId) =>
    toWarehouseId == null
    ? units
    : [
        for (final u in units)
          if (u.warehouseId != toWarehouseId) u,
      ];

// ---------------------------------------------------------------- Excel

/// Tên tệp Excel của Tồn kho (web `ton-kho-<ngày>.xlsx`).
String khoStockExcelFile(String isoDay) => 'ton-kho-$isoDay.xlsx';

String _saleText(KhoSale s) => switch (s) {
  KhoSale.available => 'Còn bán',
  KhoSale.reserved => 'Đã giữ',
  KhoSale.delivered => 'Đã giao',
  KhoSale.writtenOff => 'Đã xuất điều chỉnh',
};

/// Dòng Excel của Tồn kho (web `stockExcelRows`, cột theo thiết kế
/// `x-stock`): Kho khi nhiều kho ([warehouseName] khác null); Giá Yên + Giá
/// vốn khi có `kho.cost`.
///
/// Cột thuộc tính (Đợt 3c) = thuộc tính cây của mọi loại trong [kinds]; không
/// có loại (API cũ, meta chưa tải) → Màu sắc · Size · Số pedal như trước.
List<Map<String, Object?>> khoStockExcelRows(
  List<KhoUnit> units, {
  required String? Function(String kindId) kindName,
  String? Function(String? warehouseId)? warehouseName,
  required bool cost,
  List<KhoKind> kinds = const [],
}) {
  final attrs = kinds.isEmpty
      ? khoAttrsFor(null, KhoAttrOn.unit)
      : khoAttrsUnion([for (final k in kinds) k.attrs], KhoAttrOn.unit);
  // Đa ngành Đợt 4: có cây giá ngoại tệ khác ¥ → cột "Giá ngoại tệ" theo đơn
  // vị lớn + "Ngoại tệ"; toàn ¥ (hoặc API cũ) giữ "Giá Yên" như trước.
  final mixed = units.any(
    (u) => u.fxCurrency != null && !FxMoney.isLegacy(u.fxCurrency),
  );
  return [
    for (final u in units)
      _excelRow(u, attrs, kindName, warehouseName, cost, mixed: mixed),
  ];
}

const _excelAttrLabels = {
  'color': 'Màu sắc',
  'size': 'Size',
  'pedal': 'Số pedal',
};

Map<String, Object?> _excelRow(
  KhoUnit u,
  List<KhoAttrDef> attrs,
  String? Function(String kindId) kindName,
  String? Function(String? warehouseId)? warehouseName,
  bool cost, {
  bool mixed = false,
}) => {
  'Loại hàng': kindName(u.kindId) ?? '',
  'Hãng': u.brand,
  'Model': u.model,
  'Serial': u.serial,
  for (final d in attrs)
    khoAttrLabel(d, _excelAttrLabels): switch (u.attr(d.key)) {
      final num n => n,
      final v => khoAttrText(v),
    },
  'Lô': u.lotText ?? khoSourceLabel(u.source),
  if (warehouseName != null) 'Kho': warehouseName(u.warehouseId) ?? '',
  'Ngày nhập kho': u.receivedAt == null
      ? ''
      : InventoryFormat.dmy(u.receivedAt),
  'Ngày tồn': u.days ?? '',
  if (cost && mixed) ...{
    'Ngoại tệ': u.yen == null ? '' : (u.fxCurrency ?? FxMoney.legacy),
    'Giá ngoại tệ': FxMoney.cell(u.yen ?? 0, code: u.fxCurrency),
    'Giá vốn': u.cost ?? 0,
  } else if (cost) ...{
    'Giá Yên': u.yen ?? 0,
    'Giá vốn': u.cost ?? 0,
  },
  'Giá sỉ': u.ws ?? 0,
  'Giá lẻ': u.rt ?? 0,
  Vocab.refurbCap: u.work == KhoWork.none ? '' : u.work.label,
  'Bán': _saleText(u.sale),
  'Dành bán lẻ': u.retailOnly ? 'Có' : '',
  'Ghi chú': u.note ?? '',
};

// ---------------------------------------------------------------- khoá sổ

/// Ngày [ymd] (`YYYY-MM-DD`) thuộc tháng đã khoá sổ ([lockedThrough]
/// `YYYY-MM`, `/kho/meta`).
bool khoMonthLocked(String ymd, String? lockedThrough) =>
    lockedThrough != null &&
    ymd.length >= 7 &&
    ymd.substring(0, 7).compareTo(lockedThrough) <= 0;

/// Câu khoá sổ như API (`lang/vi/kho.php` `period_locked`).
String khoPeriodLockedText(String lockedThrough) {
  final p = lockedThrough.split('-');
  final month = p.length == 2 ? '${p[1]}/${p[0]}' : lockedThrough;
  return 'Sổ đã khóa đến hết tháng $month. Nhờ admin mở khóa ở Tài chính '
      '› Khóa sổ nếu cần sửa.';
}
