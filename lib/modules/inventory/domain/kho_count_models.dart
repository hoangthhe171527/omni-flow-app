part of 'kho_models.dart';

/// Một mã Hàng mới (`GET /kho/items`).
@immutable
class KhoItem {
  const KhoItem({
    required this.id,
    this.code = '',
    this.kindId = '',
    this.brand = '',
    this.model = '',
    this.color = '',
    this.ws,
    this.rt,
    this.qty = 0,
    this.held = 0,
    this.available = 0,
    this.minQty = 0,
    this.lowStock = false,
    this.incoming = 0,
    this.value,
    this.avgCost,
    this.retailQty = 0,
    this.stock = const [],
    this.heldOrders = const [],
    this.incomingLots = const [],
    this.photo,
    this.note,
    this.attrs = const {},
  });

  factory KhoItem.fromJson(Map<String, dynamic> j) => KhoItem(
    id: j.strOr('id', ''),
    code: j.strOr('code', ''),
    kindId: j.strOr('kind_id', ''),
    brand: j.strOr('brand', ''),
    model: j.strOr('model', ''),
    color: j.strOr('color', ''),
    ws: j.dbl('ws'),
    rt: j.dbl('rt'),
    qty: j.intOr('qty'),
    held: j.intOr('held'),
    available: j.intOr('available'),
    minQty: j.intOr('min_qty'),
    lowStock: j.flag('low_stock'),
    incoming: j.intOr('incoming'),
    value: j.dbl('value'),
    avgCost: j.dbl('avg_cost'),
    retailQty: j.intOr('retail_qty'),
    stock: [
      for (final s in j.mapList('stock'))
        (
          warehouseId: s.strOr('warehouse_id', ''),
          qty: s.intOr('qty'),
          held: s.intOr('held'),
          retailQty: s.intOr('retail_qty'),
        ),
    ],
    heldOrders: j.strList('held_orders'),
    incomingLots: j.strList('incoming_lots'),
    photo: j.str('photo'),
    note: j.str('note'),
    attrs: khoAttrValues(j['attrs']),
  );

  final String id;
  final String code;
  final String kindId;
  final String brand;
  final String model;
  final String color;
  final double? ws;
  final double? rt;
  final int qty;

  /// Đã giữ cho đơn (câu 3: giữ ngay khi tạo đơn).
  final int held;

  /// Còn bán = tồn − đã giữ.
  final int available;

  /// Định mức tối thiểu (0 = không cảnh báo).
  final int minQty;

  /// Tồn còn bán ≤ định mức tối thiểu (khi `minQty > 0`).
  final bool lowStock;
  final int incoming;
  final double? value;

  /// Vốn bình quân / chiếc; null khi thiếu `kho.cost`.
  final double? avgCost;

  /// Số chiếc dành bán lẻ (KH-11): không bán cho khách đại lý.
  final int retailQty;

  /// Tồn theo kho (kho người gọi được xem).
  final List<KhoItemStock> stock;

  /// Id đơn đang giữ mã này.
  final List<String> heldOrders;

  /// Mã lô đang về có mã này.
  final List<String> incomingLots;

  /// Ảnh (url từ `POST /kho/files`).
  final String? photo;
  final String? note;

  /// Giá trị thuộc tính (Đợt 3c; `color` phản chiếu trường gốc).
  final Map<String, Object> attrs;

  /// Giá trị thuộc tính [key] — chỉ đọc [attrs].
  Object? attr(String key) => khoAttrOf(key, attrs);

  /// Tên dòng: model (artifact "Ghế piano BC-1", "YAMAHA P-145").
  String get name => model.isNotEmpty ? model : code;

  /// Tên đủ như web `unitName`: hãng + model, màu sau dấu "·" (artifact
  /// "Ghế piano Yamaha · Đen").
  String get fullName {
    final head = [brand, model].where((s) => s.trim().isNotEmpty).join(' ');
    final n = head.isEmpty ? code : head;
    return color.trim().isEmpty ? n : '$n · $color';
  }

  bool get soldOut => available <= 0;
}

/// Tồn một mã hàng mới ở một kho (`items[].stock`).
typedef KhoItemStock = ({String warehouseId, int qty, int held, int retailQty});

/// Kết quả từng cây trong phiếu kiểm (`lines[].r`). `wrong` = Sai serial
/// (Bản Chính 5B): cây có trên kệ nhưng serial trên đàn khác sổ.
enum KhoCountMark { pending, seen, wrong, missing }

/// Một cây trong phiếu kiểm kê.
@immutable
class KhoCountLine {
  const KhoCountLine({
    required this.unitId,
    this.name = '',
    this.serial = '',
    this.mark = KhoCountMark.pending,
    this.lotText,
    this.serialWas,
    this.serialFound,
  });

  factory KhoCountLine.fromJson(Map<String, dynamic> j) => KhoCountLine(
    unitId: j.strOr('unit_id', ''),
    name: j.strOr('name', ''),
    serial: j.strOr('serial', ''),
    mark: switch (j['r']) {
      'ok' => KhoCountMark.seen,
      'miss' => KhoCountMark.missing,
      'wrong' => KhoCountMark.wrong,
      _ => KhoCountMark.pending,
    },
    lotText: j.str('lot_text'),
    serialWas: j['ser'] is Map ? j.child('ser').strOr('from', '') : null,
    serialFound: j.str('serial_found'),
  );

  final String unitId;
  final String name;
  final String serial;
  final KhoCountMark mark;

  /// Lô / nguồn của cây (`lot_text`, GET `/kho/docs/{id}`).
  final String? lotText;

  /// Serial sổ cũ khi đã "Sửa serial theo thực tế" (`ser.from`; rỗng = sổ cũ
  /// không có serial).
  final String? serialWas;

  /// Serial đọc trên đàn khi [mark] là Sai serial (`serial_found`); sổ chỉ đổi
  /// lúc hoàn tất có `fix_serials`.
  final String? serialFound;

  KhoCountLine copyWith({KhoCountMark? mark}) => KhoCountLine(
    unitId: unitId,
    name: name,
    serial: serial,
    mark: mark ?? this.mark,
    lotText: lotText,
    serialWas: serialWas,
    serialFound: serialFound,
  );
}

/// Một mã hàng mới trong phiếu kiểm: số theo sổ ([book]) và số đếm ([counted]).
@immutable
class KhoCountQty {
  const KhoCountQty({
    required this.itemId,
    this.name = '',
    this.book = 0,
    this.counted,
    this.posted,
  });

  factory KhoCountQty.fromJson(Map<String, dynamic> j) => KhoCountQty(
    itemId: j.strOr('item_id', ''),
    name: j.strOr('name', ''),
    book: j.intOr('sys'),
    counted: j['cnt'] is num ? (j['cnt'] as num).toInt() : null,
    posted: j['diff'] is num ? (j['diff'] as num).toInt() : null,
  );

  final String itemId;
  final String name;
  final int book;
  final int? counted;

  /// Chênh lệch máy chủ đã ghi lúc hoàn tất (`diff` = đếm − tồn lúc hoàn
  /// tất, `KhoCounts::complete`).
  final int? posted;

  int? get diff => posted ?? (counted == null ? null : counted! - book);
}

/// Phiếu kiểm kê `KK` (`/kho/docs?type=KK`, `/kho/counts/*`).
@immutable
class KhoCount {
  const KhoCount({
    required this.id,
    this.code = '',
    this.date = '',
    this.status = '',
    this.warehouseId,
    this.lines = const [],
    this.qtyLines = const [],
    this.byName,
    this.doneDate,
    this.adjustCode,
    this.adjustId,
    this.strangers = const [],
  });

  factory KhoCount.fromJson(Map<String, dynamic> j) => KhoCount(
    id: j.strOr('id', ''),
    code: j.strOr('code', ''),
    date: j.strOr('date', ''),
    status: j.strOr('status', ''),
    warehouseId: j.str('warehouse_id'),
    lines: j.mapList('lines').map(KhoCountLine.fromJson).toList(),
    qtyLines: j.mapList('qty_lines').map(KhoCountQty.fromJson).toList(),
    byName: j.str('by_name'),
    doneDate: j.child('meta').str('done_date'),
    adjustCode: j.child('meta').str('adjust_code'),
    adjustId: j.child('meta').str('adjust_doc_id'),
    strangers: [
      for (final s in j.child('meta').mapList('strangers'))
        (
          serial: s.strOr('serial', ''),
          elsewhere: s.str('kind') == 'elsewhere',
          model: s.str('model'),
        ),
    ],
  );

  final String id;
  final String code;
  final String date;

  /// `counting` (đang kiểm) · `posted` (đã hoàn tất) · `cancelled`.
  final String status;
  final String? warehouseId;
  final List<KhoCountLine> lines;
  final List<KhoCountQty> qtyLines;

  /// Người lập (`by_name`).
  final String? byName;

  /// Ngày hoàn tất (`meta.done_date`).
  final String? doneDate;

  /// Phiếu điều chỉnh chờ duyệt sinh khi hoàn tất (Bản Chính 5B,
  /// `meta.adjust_code` / `meta.adjust_doc_id`); null = không lệch.
  final String? adjustCode;
  final String? adjustId;

  /// Serial quét được mà không thuộc phiếu (`meta.strangers`): không có trong
  /// sổ, hoặc thuộc kho khác / đã rời kho ([KhoCountStranger.elsewhere]).
  final List<KhoCountStranger> strangers;

  bool get counting => status == 'counting';

  bool get done => status == 'posted';

  int count(KhoCountMark m) => lines.where((l) => l.mark == m).length;

  /// Dòng hàng mới lệch số (đã đếm, khác sổ).
  List<KhoCountQty> get qtyDiffs => [
    for (final q in qtyLines)
      if ((q.diff ?? 0) != 0) q,
  ];

  /// "1 model · 1 chiếc" / null khi không lệch (web `counts.itemsDiff`).
  String? get qtyDiffText {
    final d = qtyDiffs;
    if (d.isEmpty) return null;
    final n = d.fold<int>(0, (a, q) => a + q.diff!.abs());
    return '${d.length} model · $n chiếc';
  }
}

/// Một serial lạ đã quét trong phiếu kiểm (`meta.strangers[]`).
typedef KhoCountStranger = ({String serial, bool elsewhere, String? model});

/// `POST /kho/counts/{id}/scan`.
enum KhoScanResult { found, notInList, unknown }

/// Kết quả quét: tên cây (khi thấy) và kho đang giữ cây (khi không thuộc phiếu).
typedef KhoScan = ({KhoScanResult result, String? name, String? warehouseId});

/// Kết quả "Đưa vào tân trang" một cây (`POST /tasks/ep/from-units` →
/// `meta`): số việc đã tạo, hoặc lý do không đưa được.
@immutable
class KhoRefurbResult {
  const KhoRefurbResult({
    this.created = 0,
    this.confirmed = false,
    this.notInStock = false,
    this.noRefurb = false,
    this.notElectric = false,
  });

  final int created;
  final bool confirmed;
  final bool notInStock;
  final bool noRefurb;
  final bool notElectric;

  /// Câu báo khi không tạo được việc (web `kho.json unit.ep.not.*`).
  String get reason => confirmed
      ? '${Vocab.unitCap} này đã ${Vocab.refurb} xong. Bấm Mở lại ${Vocab.refurb} để làm lại.'
      : notInStock
      ? '${Vocab.unitCap} đã giao, không đưa vào ${Vocab.checklistWork} được.'
      : noRefurb
      ? 'Mẫu của ${Vocab.unit} đặt Không ${Vocab.refurb}.'
      : notElectric
      ? '${Vocab.unitCap} này ${Vocab.notChecklist}.'
      : '${Vocab.unitCap} này đã có việc ${Vocab.refurb}.';
}

/// Việc lẻ đã tạo nhưng chưa gắn được cây (`PUT /tasks/{id}/subject` lỗi).
class KhoTaskSubjectError implements Exception {
  const KhoTaskSubjectError(this.taskId, this.cause);
  final String taskId;
  final Object cause;
}
