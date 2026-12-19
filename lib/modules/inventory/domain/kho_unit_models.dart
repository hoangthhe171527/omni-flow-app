part of 'kho_models.dart';

/// Một cây đàn (`GET /kho/units`, `/kho/units/{id}`).
@immutable
class KhoUnit {
  const KhoUnit({
    required this.id,
    this.serial = '',
    this.kindId = '',
    this.brand = '',
    this.model = '',
    this.color,
    this.size,
    this.pedal,
    this.source = '',
    this.lotId,
    this.lotText,
    this.receivedAt,
    this.warehouseId,
    this.sale = KhoSale.available,
    this.retailOnly = false,
    this.cost,
    this.costFinal = true,
    this.ws,
    this.rt,
    this.floor,
    this.orderId,
    this.customerId,
    this.days,
    this.returnedAt,
    this.agedDays = 90,
    this.work = KhoWork.none,
    this.note,
    this.faultNote,
    this.transitDocId,
    this.priceDocId,
    this.yen,
    this.invoiceYen,
    this.fxCurrency,
    this.refurbTpl,
    this.epDone,
    this.refurbCost,
    this.photos = const [],
    this.invoice = KhoUnitInvoice.none,
    this.costFull,
    this.materialsCost,
    this.looseCost,
    this.attrs = const {},
  });

  factory KhoUnit.fromJson(Map<String, dynamic> j) => KhoUnit(
    id: j.strOr('id', ''),
    serial: j.strOr('serial', ''),
    kindId: j.strOr('kind_id', ''),
    brand: j.strOr('brand', ''),
    model: j.strOr('model', ''),
    color: j.str('color'),
    size: j.str('size'),
    pedal: j.str('pedal'),
    source: j.strOr('source', ''),
    lotId: j.str('lot_id'),
    lotText: j.str('lot_text'),
    receivedAt: j.str('received_at'),
    warehouseId: j.str('warehouse_id'),
    sale: KhoSale.parse(j['sale']),
    retailOnly: j.flag('retail_only'),
    cost: j.dbl('cost'),
    costFinal: j.flag('cost_final', fallback: true),
    ws: j.dbl('ws'),
    rt: j.dbl('rt'),
    floor: j.dbl('floor'),
    orderId: j.str('order_id'),
    customerId: j.str('customer_id'),
    days: j['days'] is num ? (j['days'] as num).toInt() : null,
    returnedAt: j.str('returned_at'),
    agedDays: j.intOr('aged_days', 90),
    // Dòng danh sách: `work` là một việc; chi tiết cây: danh sách việc.
    work: j['work'] is Map
        ? KhoWork.of(j.child('work'))
        : KhoWork.of(j.mapList('work').firstOrNull),
    note: j.str('note'),
    faultNote: switch (j.str('fault_note')?.trim()) {
      final f? when f.isNotEmpty => f,
      _ => null,
    },
    transitDocId: j.str('transit_doc_id'),
    priceDocId: j.str('price_doc_id'),
    // Đa ngành Đợt 4: khoá chung thắng, thiếu thì khoá ¥ cũ (cùng số).
    yen: j.dbl('fx'),
    invoiceYen: j.dbl('invoice_fx'),
    fxCurrency: FxMoney.iso(j['fx_currency']),
    refurbTpl: j.str('refurb_tpl'),
    epDone: j['work'] is Map && j.child('work')['ep'] is Map
        ? j.child('work').child('ep').flag('done')
        : null,
    refurbCost: j.dbl('refurb_cost'),
    photos: khoFilesOf(j['photos']),
    invoice: j['invoice'] is Map
        ? KhoUnitInvoice.fromJson(j.child('invoice'))
        : KhoUnitInvoice.none,
    costFull: j['cost_full'] is Map
        ? KhoCostFull.fromJson(j.child('cost_full'))
        : null,
    materialsCost: j['materials'] is Map
        ? j.child('materials').dbl('total')
        : null,
    looseCost: j.dbl('loose_cost'),
    attrs: khoAttrValues(j['attrs']),
  );

  final String id;
  final String serial;
  final String kindId;
  final String brand;
  final String model;
  final String? color;
  final String? size;
  final String? pedal;

  /// `import` · `domestic` · `buyback` · `manual` · `return`.
  final String source;
  final String? lotId;

  /// Mã lô / chứng từ nguồn để hiện (vd "EP 63", "NL-0004").
  final String? lotText;
  final String? receivedAt;
  final String? warehouseId;
  final KhoSale sale;
  final bool retailOnly;
  final double? cost;

  /// Lô chưa chốt giá vốn: giá vốn là "tạm tính".
  final bool costFinal;
  final double? ws;
  final double? rt;
  final double? floor;
  final String? orderId;
  final String? customerId;

  /// Ngày tồn (server tính; cây khách trả tính từ ngày trả — câu 2).
  final int? days;
  final String? returnedAt;

  /// Ngưỡng tồn lâu hiệu lực của loại (riêng → loại cha → 90 — câu 5, 23).
  final int agedDays;
  final KhoWork work;

  /// Ghi chú cây (form Sửa thông tin, treo D #50).
  final String? note;

  /// Lỗi đang chờ sửa (Bản Chính W4-c, `fault_note`); có lỗi thì không bán.
  final String? faultNote;

  /// Phiếu chuyển kho đang chở cây này (Bản Chính 5B-2, `transit_doc_id`):
  /// chưa tới kho đến thì không bán, không chuyển tiếp.
  final String? transitDocId;

  /// Phiếu nhập / mua đang chờ giá của cây (Bản Chính 5B-3,
  /// `price_doc_id`): cây đã vào tồn nhưng chưa bán được tới khi kế toán
  /// điền giá.
  final String? priceDocId;

  /// Giá Yên và giá Invoice (JPY) — vắng khi thiếu `kho.cost`. Đa ngành
  /// Đợt 4: đơn vị nhỏ của [fxCurrency].
  final double? yen;
  final double? invoiceYen;

  /// Ngoại tệ của giá (`fx_currency`, của lô); null = API cũ / cây không có
  /// giá ngoại tệ → hiện như ¥.
  final String? fxCurrency;

  /// Mẫu tân trang của mã (`none` = không tân trang — coi như sẵn sàng).
  final String? refurbTpl;

  /// Việc Đàn điện của cây đã được duyệt (`work.ep.done`); null = không phải
  /// việc Đàn điện.
  final bool? epDone;

  /// Chi phí tân trang nhập tay (đồng, K-10) — vắng khi thiếu `kho.cost`.
  final double? refurbCost;

  /// Ảnh đàn (≤ [maxPhotos], web `unit-photos.tsx`): lưu bằng `PUT
  /// /kho/units/{id} {photos}`.
  final List<KhoFile> photos;

  /// Mỗi cây tối đa 20 ảnh (web `KHO_FILE_MAX`).
  static const maxPhotos = 20;

  /// Hóa đơn bán ra lưu ở cây (K-23/K-31).
  final KhoUnitInvoice invoice;

  /// Giá vốn đủ (TC-2, chỉ chi tiết cây + `kho.cost`).
  final KhoCostFull? costFull;

  /// Vật tư xưởng đã xuất cho cây (`materials.total`, chi tiết + `kho.cost`).
  final double? materialsCost;

  /// Việc lẻ đã xong gắn cây (`loose_cost`, chi tiết + `kho.cost`).
  final double? looseCost;

  /// Giá trị thuộc tính (Đợt 3c): thuộc tính cũ phản chiếu trường gốc, thuộc
  /// tính mới chỉ có ở đây.
  final Map<String, Object> attrs;

  /// Giá trị thuộc tính [key] — chỉ đọc [attrs].
  Object? attr(String key) => khoAttrOf(key, attrs);

  /// Tân trang xong (web `isRefurbDone`): mã không tân trang, hoặc việc mới
  /// nhất xong và không có vấn đề (Đàn điện theo cờ duyệt).
  bool get refurbDone {
    if (refurbTpl == 'none') return true;
    if (work == KhoWork.issue || work == KhoWork.none) return false;
    return epDone ?? work == KhoWork.done;
  }

  /// Cây đã giao: hãng, model, serial khoá tuyệt đối (API 422
  /// `kho.unit_identity_locked`, treo D #52).
  bool get identityLocked => sale == KhoSale.delivered;

  /// Cây nhập từ lô chưa giao (`lockL`, Wave 2): mặc định khoá hãng / model /
  /// serial; chỉ người có `kho.close` mới mở khoá kèm `force_identity_edit: true`.
  bool get lotIdentityLocked => lotId != null && sale != KhoSale.delivered;

  /// Giá vốn tính theo lô chưa chốt: không sửa tay (API `kho.cost_from_lot`).
  bool get costFromLot => lotId != null && !costFinal;

  String get name => [brand, model].where((s) => s.isNotEmpty).join(' ');

  bool get aged => days != null && days! > agedDays;

  /// Cây khách trả: ngày tồn tính từ ngày trả.
  bool get returned => returnedAt != null;

  /// Cây còn trong kho (còn bán hoặc đang giữ cho đơn).
  bool get inStock => sale == KhoSale.available || sale == KhoSale.reserved;

  /// Chọn vào đơn được: còn bán, không đang ghi lỗi, không đang chở, đã có
  /// giá nhập (Bản Chính 5B; API 422 `kho.unit_faulty` /
  /// `kho.unit_in_transit` / `kho.unit_awaiting_price`).
  bool get sellable =>
      sale == KhoSale.available &&
      faultNote == null &&
      transitDocId == null &&
      priceDocId == null;

  /// Cây đàn điện (web `UnitRefurb`): mẫu tân trang của mã trước, trống mới
  /// đoán theo tên loại (`isElectricCategory`: không "cơ" / upright / grand).
  ///
  /// Đợt 3b (`04-QUY-TRINH.md` §3): cây vào quy trình checklist = mẫu trỏ
  /// tới quy trình đó; mẫu lạ coi như chưa đặt; chỉ gói piano (checklist
  /// `ep_refurb`) còn đoán theo tên.
  bool isElectric(String? kindName) => isChecklistUnit(refurbTpl, kindName);
}

/// Cây có mẫu tân trang [tpl], loại hàng [kindName] có vào quy trình checklist
/// không (xem [KhoUnit.isElectric]).
bool isChecklistUnit(String? tpl, String? kindName) {
  final cat = Vocab.catalogs;
  final checklist = cat.workflowOf(IndustryFlow.checklist);
  final t = tpl == null || tpl.isEmpty ? null : cat.template(tpl);
  if (t != null) return checklist != null && t.workflow == checklist.key;
  if (checklist?.key != 'ep_refurb') return false;
  final c = (kindName ?? '').trim().toLowerCase();
  if (c.isEmpty) return true;
  return !RegExp(r'(^|\s)cơ(\s|$)|upright|grand').hasMatch(c);
}

/// Tình trạng hóa đơn bán ra của cây (`invoice`, web `InvoicePill`). Giá
/// xuất, thuế suất, ghi chú, tỉ giá chỉ có khi người xem có `kho.cost` (API
/// `KhoPresenter::unit` bỏ `price`, `rate` khi thiếu) — KHO-6 sheet kho-vat.
@immutable
class KhoUnitInvoice {
  const KhoUnitInvoice({
    this.status = 'none',
    this.no,
    this.date,
    this.price,
    this.vr,
    this.note,
    this.rate,
  });

  factory KhoUnitInvoice.fromJson(Map<String, dynamic> j) => KhoUnitInvoice(
    status: switch (j.str('status')) {
      'created' => 'created',
      'issued' => 'issued',
      'not_required' => 'not_required',
      _ => 'none',
    },
    no: j.str('no'),
    date: j.str('date'),
    price: j.dbl('price')?.round(),
    vr: j.str('vr'),
    note: j.str('note'),
    rate: j.dbl('rate'),
  );

  static const none = KhoUnitInvoice();

  /// `none` · `created` · `issued` · `not_required`.
  final String status;
  final String? no;
  final String? date;

  /// Giá xuất hóa đơn (đồng), thuế suất (`10` · `8` · `5` · `0` · `kct`),
  /// ghi chú, tỉ giá xuất hóa đơn đã điền (null = theo tỉ lệ lô).
  final int? price;
  final String? vr;
  final String? note;
  final double? rate;

  /// Nhãn như web `kho.json vat.status`.
  String get label => switch (status) {
    'created' => 'Đã tạo',
    'issued' => 'Đã xuất',
    'not_required' => 'Không xuất',
    _ => 'Chưa xuất',
  };
}

/// Giá vốn đủ của cây (TC-2, API `cost_full`): MỘT công thức cho trang cây,
/// xem nhanh, Năng suất xưởng, Lãi lỗ.
@immutable
class KhoCostFull {
  const KhoCostFull({
    this.base = 0,
    this.refurb = 0,
    this.materials = 0,
    this.loose = 0,
    this.alloc = 0,
    this.refurbTotal = 0,
    this.full = 0,
  });

  factory KhoCostFull.fromJson(Map<String, dynamic> j) => KhoCostFull(
    base: j.dbl('base') ?? 0,
    refurb: j.dbl('refurb') ?? 0,
    materials: j.dbl('materials') ?? 0,
    loose: j.dbl('loose') ?? 0,
    alloc: j.dbl('alloc') ?? 0,
    refurbTotal: j.dbl('refurb_total') ?? 0,
    full: j.dbl('full') ?? 0,
  );

  /// Giá vốn (theo lô / nhập tay).
  final double base;

  /// Chi phí tân trang nhập tay.
  final double refurb;

  /// Vật tư xưởng đã dùng.
  final double materials;

  /// Việc lẻ (vật tư, thuê ngoài) đã xong.
  final double loose;

  /// Phân bổ tân trang (tháng đã chốt).
  final double alloc;
  final double refurbTotal;

  /// Giá vốn đủ = giá vốn + tân trang + vật tư + việc lẻ + phân bổ.
  final double full;
}

/// Lô của cây (chi tiết cây, `lot`): mã, đã chốt chưa, tỉ lệ ₫/¥ (chỉ khi có
/// `kho.cost`).
typedef KhoUnitLot = ({String id, String code, bool closed, double? rate});

/// Một việc tân trang của cây (`GET /kho/units/{id}` → `work[]`).
@immutable
class KhoUnitTask {
  const KhoUnitTask({
    required this.taskId,
    required this.title,
    this.state = KhoWork.todo,
    this.done = 0,
    this.total = 0,
    this.projectName,
    this.dueDate,
    this.electric = false,
    this.electricDone = false,
  });

  factory KhoUnitTask.fromJson(Map<String, dynamic> j) => KhoUnitTask(
    taskId: j.strOr('task_id', ''),
    title: j.strOr('title', ''),
    state: KhoWork.of(j),
    done: j.intOr('done'),
    total: j.intOr('total'),
    projectName: j.str('project_name'),
    dueDate: j.str('due_date'),
    electric: j['ep'] is Map,
    electricDone: j['ep'] is Map && j.child('ep')['done'] == true,
  );

  final String taskId;
  final String title;
  final KhoWork state;
  final int done;
  final int total;
  final String? projectName;

  /// Hạn tân trang (`due_date` của việc, ISO) — API #194.
  final String? dueDate;

  /// Việc Tân trang đàn điện (`work[].ep`, Đợt 3b).
  final bool electric;

  /// Việc Đàn điện đã được duyệt (`ep.done`).
  final bool electricDone;
}

/// Một dòng thẻ kho (sổ chuyển động, `ledger[]`).
@immutable
class KhoLedgerRow {
  const KhoLedgerRow({
    required this.id,
    this.date = '',
    this.docCode = '',
    this.docType = '',
    this.docId = '',
    this.qtyIn = 0,
    this.qtyOut = 0,
    this.warehouseId,
    this.reversal = false,
  });

  factory KhoLedgerRow.fromJson(Map<String, dynamic> j) => KhoLedgerRow(
    id: j.strOr('id', ''),
    date: j.strOr('date', ''),
    docCode: j.strOr('doc_code', ''),
    docType: j.strOr('doc_type', ''),
    docId: j.strOr('doc_id', ''),
    qtyIn: j.intOr('qty_in'),
    qtyOut: j.intOr('qty_out'),
    warehouseId: j.str('warehouse_id'),
    reversal: j.str('reversal_of') != null,
  );

  final String id;
  final String date;
  final String docCode;
  final String docType;

  /// Id chứng từ (`doc_id`): nhiều dòng cùng một phiếu thì cùng id.
  final String docId;
  final int qtyIn;
  final int qtyOut;
  final String? warehouseId;

  /// Dòng đảo (huỷ phiếu).
  final bool reversal;

  int get delta => qtyIn - qtyOut;
}

/// Chi tiết cây: cây + thẻ kho + việc tân trang.
@immutable
class KhoUnitDetail {
  const KhoUnitDetail({
    required this.unit,
    this.ledger = const [],
    this.tasks = const [],
    this.lot,
    this.catalogCode,
    this.supplierName,
  });

  factory KhoUnitDetail.fromJson(Map<String, dynamic> j) {
    final lot = j['lot'] is Map ? j.child('lot') : null;
    final supplier = j['supplier'] is Map ? j.child('supplier') : null;
    return KhoUnitDetail(
      unit: KhoUnit.fromJson(j),
      ledger: j.mapList('ledger').map(KhoLedgerRow.fromJson).toList(),
      tasks: j.mapList('work').map(KhoUnitTask.fromJson).toList(),
      lot: lot == null
          ? null
          : (
              id: lot.strOr('id', ''),
              code: lot.strOr('code', ''),
              closed: lot.flag('closed'),
              rate: lot.dbl('rate'),
            ),
      catalogCode: j.str('catalog_code'),
      supplierName: supplier?.str('name'),
    );
  }

  final KhoUnit unit;
  final List<KhoLedgerRow> ledger;
  final List<KhoUnitTask> tasks;

  /// Lô của cây (null = nhập tồn, nhập lẻ, thu mua, khách trả).
  final KhoUnitLot? lot;

  /// Mã hàng (model của mã Danh mục); null = cây chưa có mã.
  final String? catalogCode;

  /// Nhà cung cấp qua lô / phiếu mua trong nước.
  final String? supplierName;

  /// Việc Đàn điện của cây (web `epWorkOf`): việc đang mở trước, không có
  /// thì việc đã duyệt gần nhất.
  KhoUnitTask? get epTask {
    final ep = tasks.where((t) => t.electric).toList();
    return ep.where((t) => !t.electricDone).firstOrNull ?? ep.firstOrNull;
  }

  /// Việc để mở từ dòng Tân trang (web `unitTaskCard`): việc còn mở trước,
  /// không có thì việc gần nhất.
  KhoUnitTask? get mainTask =>
      tasks.where((t) => t.state != KhoWork.done).firstOrNull ??
      tasks.lastOrNull;

  /// Xoá được cây (khớp `KhoUnits::delete` của API, như web `canDeleteUnit`):
  /// còn bán, cả sổ chỉ có một chứng từ và đó là phiếu nhập lẻ (NL). Cây đã
  /// qua phiếu khác thì lập phiếu điều chỉnh; API vẫn trả 422 nếu lệch.
  bool get deletable {
    if (unit.sale != KhoSale.available || ledger.isEmpty) return false;
    final docs = {for (final r in ledger) r.docId};
    return docs.length == 1 && ledger.first.docType == 'NL';
  }
}

/// `GET /kho/units/summary`: số trên phân đoạn + ô tổng.
@immutable
class KhoUnitSummary {
  const KhoUnitSummary({
    this.available = 0,
    this.reserved = 0,
    this.aged = 0,
    this.costAvailable,
    this.costReserved,
    this.itemModels = 0,
    this.itemQty = 0,
    this.itemHeld = 0,
    this.itemAvailable = 0,
    this.itemValue,
    this.tabs = const {},
    this.costs,
    this.reservedOrders = 0,
    this.noSupplier = 0,
  });

  factory KhoUnitSummary.fromJson(Map<String, dynamic> j) {
    final tabs = j.child('tabs');
    final cost = j['cost'] is Map ? j.child('cost') : null;
    final items = j.child('items');
    return KhoUnitSummary(
      available: tabs.intOr('available'),
      reserved: tabs.intOr('reserved'),
      aged: tabs.intOr('aged'),
      costAvailable: cost?.dbl('available'),
      costReserved: cost?.dbl('reserved'),
      itemModels: items.intOr('models'),
      itemQty: items.intOr('qty'),
      itemHeld: items.intOr('held'),
      itemAvailable: items.intOr('available'),
      itemValue: items.dbl('value'),
      tabs: j.countMap('tabs'),
      costs: cost == null
          ? null
          : {
              for (final e in cost.entries)
                if (e.value is num) e.key: (e.value as num).toDouble(),
            },
      reservedOrders: j.intOr('reserved_orders'),
      noSupplier: j.intOr('no_supplier'),
    );
  }

  /// Số cây theo phân đoạn (`all` · `available` · `reserved` · `retail` ·
  /// `aged`).
  final Map<String, int> tabs;

  /// Tổng giá vốn theo phân đoạn — null khi thiếu `kho.cost`.
  final Map<String, double>? costs;

  /// Số đơn chưa giao đang giữ cây.
  final int reservedOrders;

  /// Cây còn trong kho chưa có nhà cung cấp (mục "Chưa có nhà cung cấp (N)").
  final int noSupplier;

  final int available;
  final int reserved;

  /// Cây còn trong kho quá ngưỡng tồn lâu của loại.
  final int aged;

  /// Vốn — null khi thiếu `kho.cost`.
  final double? costAvailable;
  final double? costReserved;
  final int itemModels;
  final int itemQty;
  final int itemHeld;
  final int itemAvailable;
  final double? itemValue;
}
