import 'package:flutter/foundation.dart';

import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/utils/fx_money.dart';
import '../../../core/utils/json.dart';
import 'kho_attrs.dart';
import 'kho_files.dart';

export 'kho_attrs.dart';

part 'kho_unit_models.dart';
part 'kho_count_models.dart';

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
    this.warehouseType = 'physical',
  });

  factory KhoWarehouse.fromJson(Map<String, dynamic> j) => KhoWarehouse(
    id: j.strOr('id', ''),
    name: j.strOr('name', ''),
    isDefault: j.flag('is_default'),
    addr: j.str('addr'),
    off: j.flag('off'),
    warehouseType: normalizeWarehouseType(j.str('warehouse_type')),
  );

  final String id;
  final String name;
  final bool isDefault;

  /// Địa chỉ kho (web `addr`) — dòng phụ của khay Chuyển kho.
  final String? addr;

  /// Kho đã ngừng dùng: không chọn làm kho đích.
  final bool off;

  /// Loại kho (`physical` | `showroom` | `workshop` | `consignment`).
  final String warehouseType;

  String get warehouseTypeLabel => khoWarehouseTypeLabel(warehouseType);
}

const khoWarehouseTypes = <({String value, String label})>[
  (value: 'physical', label: 'Kho thường'),
  (value: 'showroom', label: 'Showroom'),
  (value: 'workshop', label: 'Xưởng'),
  (value: 'consignment', label: 'Ký gửi'),
];

String normalizeWarehouseType(String? raw) => switch (raw) {
  'showroom' || 'workshop' || 'consignment' => raw!,
  _ => 'physical',
};

String khoWarehouseTypeLabel(String? raw) => switch (raw) {
  'showroom' => 'Showroom',
  'workshop' => 'Xưởng',
  'consignment' => 'Ký gửi',
  _ => 'Kho thường',
};

/// Cài đặt Kho (`GET/PUT /kho/settings`, quyền `kho.settings`).
@immutable
class KhoSettings {
  const KhoSettings({
    this.transferConfirm = false,
    this.periodLockMode = 'standard',
    this.qcGateBeforeShip = 'off',
    this.vatDeductibleImport = false,
    this.holdExpiryDays = 0,
    this.sellerWarehouses = const {},
  });

  factory KhoSettings.fromJson(Map<String, dynamic> j) {
    final raw = j['seller_warehouses'];
    return KhoSettings(
      transferConfirm: j['transfer_confirm'] == true,
      periodLockMode: j.str('period_lock_mode') == 'strict_all_stock'
          ? 'strict_all_stock'
          : 'standard',
      qcGateBeforeShip: switch (j.str('qc_gate_before_ship')) {
        'warn' => 'warn',
        'block' => 'block',
        _ => 'off',
      },
      vatDeductibleImport: j['vat_deductible_import'] == true,
      holdExpiryDays: (j.intOr('hold_expiry_days')).clamp(0, 90),
      sellerWarehouses: {
        if (raw is Map)
          for (final MapEntry(:key, :value) in raw.entries)
            '$key': [
              if (value is List)
                for (final v in value) '$v',
            ],
      },
    );
  }

  final bool transferConfirm;
  final String periodLockMode;
  final String qcGateBeforeShip;
  final bool vatDeductibleImport;
  final int holdExpiryDays;
  final Map<String, List<String>> sellerWarehouses;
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

  /// Dòng phụ của một món ở [place]: "Đen · 121 cm". Bỏ [skip] (vd màu đã
  /// nằm trong tên mã hàng).
  String attrLine(
    String? kindId,
    String entity,
    KhoAttrPlace place,
    Object? Function(String key) valueOf, {
    Set<String> skip = const {},
  }) => khoAttrSpec([
    for (final d in khoAttrsAt(attrsOf(kindId, entity), place))
      if (!skip.contains(d.key)) d,
  ], valueOf);

  String? warehouseName(String? id) =>
      warehouses.where((w) => w.id == id).firstOrNull?.name;
}

/// Tình trạng tân trang của cây (việc mới nhất bên Công việc) — 6 trạng thái
/// đồng nhất với web `WorkBadge` / `kho.json work.*`.
enum KhoWork {
  none('Chưa tạo'),
  todo('Chờ làm'),
  doing('Đang làm'),
  ready('Chờ xác nhận'),
  done('Sẵn sàng'),
  issue('Lỗi');

  const KhoWork(this.label);
  final String label;

  /// `work` của dòng Tồn kho (`{state, issue, ep}`) hoặc của chi tiết cây.
  static KhoWork of(Map<String, dynamic>? w) {
    if (w == null || w.isEmpty) return none;
    if (w['issue'] == true || (w['issue'] != null && w['issue'] is! bool)) {
      return issue;
    }
    final state = w.str('state');
    if (state == 'done') return done;
    final ep = w.child('ep');
    final epMark = ep.child('mark').str('st') ?? ep.str('mark');
    if (state == 'ready' ||
        state == 'waiting_confirm' ||
        w['ready'] == true ||
        (epMark == 'ready' && ep['done'] != true)) {
      return ready;
    }
    return switch (state) {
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
