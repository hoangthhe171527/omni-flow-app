import 'package:flutter/foundation.dart';

import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/utils/fx_money.dart';
import '../../../core/utils/json.dart';
import 'kho_attrs.dart';
import 'kho_files.dart';

export 'kho_attrs.dart';

/// Kho mới trên app (rà soát Kho/NK/Bán hàng 01/12/2026, câu 1): đọc `/kho/*`
/// như web khi công ty bật cờ `kho_moi`. Hợp đồng: web
/// `src/core/api/contracts/kho.ts`, API `modules/Kho` (`KhoPresenter`).
///
/// Trường tiền (`cost`, `avg_cost`, `value`) VẮNG khi người gọi thiếu
/// `kho.cost` — nên đều nullable.

/// Loại hàng (`GET /kho/meta` → `kinds`).
@immutable
class KhoKind {
  const KhoKind({
    required this.id,
    required this.name,
    this.parentId,
    this.byQty = false,
    this.refurbTpl,
    this.warrantyMonths,
    this.agedDays,
    this.tone,
    this.importDefault,
    this.attrs,
    this.attrsSource,
  });

  factory KhoKind.fromJson(Map<String, dynamic> j) => KhoKind(
    id: j.strOr('id', ''),
    name: j.strOr('name', ''),
    parentId: j.str('parent_id'),
    byQty: j.str('tracking') == 'qty',
    refurbTpl: j.str('refurb_tpl'),
    warrantyMonths: j.dbl('warranty_months')?.round(),
    agedDays: j.dbl('aged_days')?.round(),
    tone: _toneOf(j['tone']),
    importDefault: j['import_default'] is bool
        ? j['import_default'] as bool
        : null,
    attrs: KhoAttrDef.parseList(j['attrs']),
    attrsSource: j.str('attrs_source'),
  );

  /// `tone` hợp lệ là số nguyên 1..6; khác đi (null, sai kiểu, ngoài khoảng)
  /// → null (client tự xếp màu).
  static int? _toneOf(Object? v) {
    if (v is! num || !v.isFinite || v != v.roundToDouble()) return null;
    final t = v.toInt();
    return t >= 1 && t <= khoKindToneCount ? t : null;
  }

  final String id;
  final String name;
  final String? parentId;

  /// Hàng theo số lượng (Hàng mới), không theo từng cây.
  final bool byQty;

  /// Tân trang mặc định: `acoustic` | `electric` | `none` (KHO-3, Danh mục
  /// hàng › Loại hàng).
  final String? refurbTpl;

  /// Bảo hành mặc định (tháng).
  final int? warrantyMonths;

  /// Tồn lâu sau N ngày (chỉ loại theo cây); null = theo loại cha, rồi 90.
  final int? agedDays;

  /// Màu loại hàng 1..6 (web `--kind-1..6`, Gói ngành Đợt 2); null = tự xếp
  /// theo [khoKindTone].
  final int? tone;

  /// Loại theo cây chọn sẵn cho dòng cây của lô nhập (tối đa một loại mỗi
  /// công ty). null = API trước Đợt 2 không gửi trường này.
  final bool? importDefault;

  /// Bộ thuộc tính hiệu lực (Đợt 3c, `05-THUOC-TINH.md` §1); null = API
  /// trước Đợt 3c → dùng [khoLegacyAttrs].
  final List<KhoAttrDef>? attrs;

  /// `own` · `parent` · `pack` (loại khai riêng hay kế thừa); null = API cũ.
  final String? attrsSource;

  /// Thuộc tính của [entity] ([KhoAttrOn]) theo thứ tự ô của app.
  List<KhoAttrDef> attrsOn(String entity) => khoAttrsFor(attrs, entity);
}

/// Số màu loại hàng (web `--kind-1..6`).
const khoKindToneCount = 6;

/// Màu (1..6) của [kind] trong danh sách [kinds] — chép đúng web
/// `kind-pill.tsx` (02-DANH-MUC.md §4): có `tone` thì dùng; không thì xếp
/// các TÊN khác nhau chưa có `tone` theo mã ký tự, vị trí `i` (không thấy →
/// 0) ứng với `[4, 5, 6, 1, 2, 3][i % 6]`.
int khoKindTone(KhoKind kind, List<KhoKind> kinds) {
  if (kind.tone case final t?) return t;
  final rest = {
    for (final k in kinds)
      if (k.tone == null) k.name,
  }.toList()..sort();
  final i = rest.indexOf(kind.name);
  return _autoTones[(i < 0 ? 0 : i) % _autoTones.length];
}

const _autoTones = [4, 5, 6, 1, 2, 3];

/// Kho (`GET /kho/meta` → `warehouses`).
@immutable
class KhoWarehouse {
  const KhoWarehouse({
    required this.id,
    required this.name,
    this.isDefault = false,
    this.addr,
    this.off = false,
  });

  factory KhoWarehouse.fromJson(Map<String, dynamic> j) => KhoWarehouse(
    id: j.strOr('id', ''),
    name: j.strOr('name', ''),
    isDefault: j.flag('is_default'),
    addr: j.str('addr'),
    off: j.flag('off'),
  );

  final String id;
  final String name;
  final bool isDefault;

  /// Địa chỉ kho (web `addr`) — dòng phụ của khay Chuyển kho.
  final String? addr;

  /// Kho đã ngừng dùng: không chọn làm kho đích.
  final bool off;
}

/// `GET /kho/meta`: kho, loại hàng, quyền của người gọi.
@immutable
class KhoMeta {
  const KhoMeta({
    this.kinds = const [],
    this.warehouses = const [],
    this.multiWarehouse = false,
    this.canCost = false,
    this.canAdjust = false,
    this.canWrite = false,
    this.canApproveAdjust,
    this.docTypes = const {},
    this.lockedThrough,
  });

  factory KhoMeta.fromJson(Map<String, dynamic> j) {
    final can = j.child('can');
    return KhoMeta(
      kinds: j.mapList('kinds').map(KhoKind.fromJson).toList(),
      warehouses: j.mapList('warehouses').map(KhoWarehouse.fromJson).toList(),
      multiWarehouse: j.flag('multi_warehouse'),
      canCost: can.flag('cost'),
      canAdjust: can.flag('adjust'),
      canWrite: can.flag('write'),
      canApproveAdjust: can['adjust.approve'] is bool
          ? can['adjust.approve'] as bool
          : null,
      docTypes: {
        for (final t in j.mapList('doc_types'))
          t.strOr('type', ''): t.strOr('label', t.strOr('type', '')),
      }..remove(''),
      lockedThrough: j.str('locked_through'),
    );
  }

  /// Sổ đã khoá đến hết tháng này (`YYYY-MM`); null = chưa khoá. Chứng từ
  /// tiền ngày trong tháng đã khoá chỉ xem (API `period_locked`).
  final String? lockedThrough;

  /// Tên loại chứng từ (`NL` → "Nhập lẻ"…) cho thẻ kho.
  final Map<String, String> docTypes;

  final List<KhoKind> kinds;
  final List<KhoWarehouse> warehouses;
  final bool multiWarehouse;
  final bool canCost;

  /// Kiểm kê, điều chỉnh (`kho.adjust`).
  final bool canAdjust;

  /// Nhập, chuyển kho (`kho.write`).
  final bool canWrite;

  /// Duyệt phiếu điều chỉnh (`can['adjust.approve']`, Kho Đợt 3a KH-16).
  /// null = API trước Đợt 3a. false = phiếu điều chỉnh mình lập thành Chờ
  /// duyệt, chưa đổi tồn.
  final bool? canApproveAdjust;

  /// Lập điều chỉnh chỉ là đề xuất (chờ quản trị duyệt).
  bool get adjustNeedsApproval => canApproveAdjust == false;

  String? kindName(String? id) => kind(id)?.name;

  KhoKind? kind(String? id) => kinds.where((k) => k.id == id).firstOrNull;

  /// Thuộc tính [entity] của loại [kindId]; loại chưa tải / không thấy → dự
  /// phòng [khoLegacyAttrs].
  List<KhoAttrDef> attrsOf(String? kindId, String entity) =>
      khoAttrsFor(kind(kindId)?.attrs, entity);

  String? warehouseName(String? id) =>
      warehouses.where((w) => w.id == id).firstOrNull?.name;
}

/// Tình trạng tân trang của cây (việc mới nhất bên Công việc) — nhãn khớp web
/// `WorkBadge` / `kho.json work.*`.
enum KhoWork {
  none('Chưa tạo'),
  todo('Chờ làm'),
  doing('Đang làm'),
  done('Sẵn sàng'),
  issue('Lỗi');

  const KhoWork(this.label);
  final String label;

  /// `work` của dòng Tồn kho (`{state, issue}`) hoặc của chi tiết cây.
  static KhoWork of(Map<String, dynamic>? w) {
    if (w == null || w.isEmpty) return none;
    if (w['issue'] == true || (w['issue'] != null && w['issue'] is! bool)) {
      return issue;
    }
    return switch (w.str('state')) {
      'done' => done,
      'doing' => doing,
      _ => todo,
    };
  }
}

/// Trạng thái bán của cây (`sale`).
enum KhoSale {
  available('Còn bán'),
  reserved('Đã giữ'),
  delivered('Đã giao'),
  writtenOff('Đã xuất huỷ');

  const KhoSale(this.label);
  final String label;

  static KhoSale parse(Object? raw) => switch (raw) {
    'reserved' => reserved,
    'delivered' => delivered,
    'written_off' => writtenOff,
    _ => available,
  };
}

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
    // Đa ngành Đợt 4: khoá chung thắng, thiếu thì khoá ¥ cũ (cùng số).
    yen: j.dbl('fx') ?? j.dbl('yen'),
    invoiceYen: j.dbl('invoice_fx') ?? j.dbl('invoice_yen'),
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
  /// tính mới chỉ có ở đây. Rỗng khi API cũ.
  final Map<String, Object> attrs;

  /// Giá trị thuộc tính [key]: trường gốc (`color` · `size` · `pedal`) rồi
  /// [attrs].
  Object? attr(String key) =>
      khoAttrOf(key, attrs, {'color': color, 'size': size, 'pedal': pedal});

  /// Tân trang xong (web `isRefurbDone`): mã không tân trang, hoặc việc mới
  /// nhất xong và không có vấn đề (Đàn điện theo cờ duyệt).
  bool get refurbDone {
    if (refurbTpl == 'none') return true;
    if (work == KhoWork.issue || work == KhoWork.none) return false;
    return epDone ?? work == KhoWork.done;
  }

  /// Cây đã giao: hãng, model, serial khoá (API 422
  /// `kho.unit_identity_locked`, treo D #52).
  bool get identityLocked => sale == KhoSale.delivered;

  /// Giá vốn tính theo lô chưa chốt: không sửa tay (API `kho.cost_from_lot`).
  bool get costFromLot => lotId != null && !costFinal;

  String get name => [brand, model].where((s) => s.isNotEmpty).join(' ');

  bool get aged => days != null && days! > agedDays;

  /// Cây khách trả: ngày tồn tính từ ngày trả.
  bool get returned => returnedAt != null;

  /// Cây còn trong kho (còn bán hoặc đang giữ cho đơn).
  bool get inStock => sale == KhoSale.available || sale == KhoSale.reserved;

  /// Cây đàn điện (web `UnitRefurb`): mẫu tân trang của mã trước, trống mới
  /// đoán theo tên loại (`isElectricCategory`: không "cơ" / upright / grand).
  ///
  /// Đợt 3b (`04-QUY-TRINH.md` §3): có `templates` + `workflows` thì cây vào
  /// quy trình checklist = mẫu trỏ tới quy trình đó; mẫu lạ coi như chưa đặt;
  /// chỉ gói piano (checklist `ep_refurb`) còn đoán theo tên.
  bool isElectric(String? kindName) {
    final tpl = refurbTpl;
    final cat = Vocab.catalogs;
    if (cat.templates != null && cat.workflows != null) {
      final checklist = cat.workflowOf(IndustryFlow.checklist);
      final t = tpl == null || tpl.isEmpty ? null : cat.template(tpl);
      if (t != null) return checklist != null && t.workflow == checklist.key;
      if (checklist?.key != 'ep_refurb') return false;
    } else if (tpl != null && tpl.isNotEmpty) {
      return tpl == 'electric';
    }
    final c = (kindName ?? '').trim().toLowerCase();
    if (c.isEmpty) return true;
    return !RegExp(r'(^|\s)cơ(\s|$)|upright|grand').hasMatch(c);
  }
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

  /// `none` · `created` · `issued`.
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

  /// Giá trị thuộc tính (Đợt 3c; `color` phản chiếu trường gốc). Rỗng khi
  /// API cũ.
  final Map<String, Object> attrs;

  /// Giá trị thuộc tính [key]: trường gốc `color` rồi [attrs].
  Object? attr(String key) => khoAttrOf(key, attrs, {'color': color});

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

/// Kết quả từng cây trong phiếu kiểm (`lines[].r`).
enum KhoCountMark { pending, seen, missing }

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
  });

  factory KhoCountLine.fromJson(Map<String, dynamic> j) => KhoCountLine(
    unitId: j.strOr('unit_id', ''),
    name: j.strOr('name', ''),
    serial: j.strOr('serial', ''),
    mark: switch (j['r']) {
      'ok' => KhoCountMark.seen,
      'miss' => KhoCountMark.missing,
      _ => KhoCountMark.pending,
    },
    lotText: j.str('lot_text'),
    serialWas: j['ser'] is Map ? j.child('ser').strOr('from', '') : null,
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

  KhoCountLine copyWith({KhoCountMark? mark}) => KhoCountLine(
    unitId: unitId,
    name: name,
    serial: serial,
    mark: mark ?? this.mark,
    lotText: lotText,
    serialWas: serialWas,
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
      ? '${Vocab.unitCap} đã giao, không đưa vào ${Vocab.refurb} đàn điện được.'
      : noRefurb
      ? 'Mẫu của ${Vocab.unit} đặt Không ${Vocab.refurb}.'
      : notElectric
      ? '${Vocab.unitCap} này không phải đàn điện.'
      : '${Vocab.unitCap} này đã có việc ${Vocab.refurb}.';
}

/// Việc lẻ đã tạo nhưng chưa gắn được cây (`PUT /tasks/{id}/subject` lỗi).
class KhoTaskSubjectError implements Exception {
  const KhoTaskSubjectError(this.taskId, this.cause);
  final String taskId;
  final Object cause;
}
