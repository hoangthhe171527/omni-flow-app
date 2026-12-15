import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/formatters.dart';
import '../../../security/session/session_controller.dart';
import '../../inventory/inventory_domain.dart';
import '../domain/nk_lot_grid.dart';
import '../../inventory/inventory.dart' show watchInventoryUnits;
import '../data/nk_api.dart';
import '../domain/nk_format.dart';
import '../domain/nk_forwarders.dart';
import '../../team/team.dart' show teamMembersProvider;
import '../domain/nk_history.dart';
import '../domain/nk_lot_ops.dart';
import '../domain/nk_models.dart';
import '../domain/nk_pay.dart';
import '../domain/nk_reports.dart';

/// Quyền app Nhập khẩu của người đang đăng nhập. Đọc lô cần cả `nk.read` và
/// `kho.read` (lô nằm ở `/kho/lots`), cờ `kho_moi` + `nhap_khau` và khả năng
/// API `nhap_khau`.
class NkPerms {
  const NkPerms({
    required this.read,
    required this.write,
    this.money = false,
    this.createLot = false,
    this.payEdit = false,
    this.files = false,
    this.cost = false,
    this.audit = false,
    this.payGrid = false,
    this.fx = false,
    this.lotsRead = false,
    this.settings = false,
    this.invoiceYen = false,
    this.close = false,
    this.preEdit = false,
    this.lotFiles = false,
    this.fwdDelete = false,
    this.vin = false,
    this.deposit = false,
  });

  final bool read;
  final bool write;

  /// Ghi tiền của lô — cược, tờ khai, bảng kê (`nk.write` + `kho.cost`).
  final bool money;

  /// Tạo lô mới (`kho.write`).
  final bool createLot;

  /// Sửa khoản thanh toán của lô: `kho.cost` VÀ (`kho.write` HOẶC
  /// `finance.expenses`) — cùng cổng route `/kho/lots/{id}/costs`.
  final bool payEdit;

  /// Tải tệp kèm (`POST /kho/files`: `kho.write` | `kho.adjust` | `nk.write`).
  final bool files;

  /// Xem giá vốn / tiền của lô (`kho.cost`).
  final bool cost;

  /// Xem nhật ký hệ thống (`/audit/logs`: `authorization.permissions.read` |
  /// `analytics.executive.read`) — Lịch sử lô có thêm thao tác sửa lô.
  final bool audit;

  /// API có `PUT /kho/lots/{id}/costs` (khả năng `nk.pay-grid`): Giá trên
  /// invoice, đổi vị trí khoản.
  final bool payGrid;

  /// Đọc tỉ giá lần trả gần nhất (`/nk/reports/fx/payments`: `nk.read` +
  /// `kho.cost`, khả năng `nk.dot4`).
  final bool fx;

  /// Xem danh sách Lô hàng của Nhập khẩu (`GET /kho/lots`: `kho.read`, ứng
  /// dụng Nhập khẩu bật) — không cần `nk.read` (web dùng trang lô của Kho).
  final bool lotsRead;

  /// Xoá lô (`DELETE /kho/lots/{id}`: `kho.settings`).
  final bool settings;

  /// Ô "Giá trên invoice (¥)" của form lô (`nk.dot4` + `kho.cost`).
  final bool invoiceYen;

  /// Sửa ngày nhận, bỏ nhập kho, chốt / mở chốt (`kho.close`; chốt và mở
  /// chốt cần thêm `kho.cost` — xem [closeCost]).
  final bool close;

  /// Sửa giá / bỏ đặt trước của đơn (`orders.write` + `inventory.reserve`).
  final bool preEdit;

  /// Tệp đính kèm của lô (`PUT /kho/lots/{id}/files`: `kho.write` |
  /// `nk.write`; khả năng `nk.dot4`).
  final bool lotFiles;

  /// Xoá đại lý hải quan (`DELETE /nk/forwarders/{id}`: `nk.settings`).
  final bool fwdDelete;

  /// API có Hóa đơn đầu vào (khả năng `finance.input-invoices`, NK-14): VAT
  /// NK trên tờ khai tự vào Tài chính › Hóa đơn đầu vào.
  final bool vin;

  /// Ghi / hoàn / xoá cược vỏ (API #326: `nk.write` HOẶC `finance.expenses`,
  /// cộng `kho.cost`) — Kế toán làm được.
  final bool deposit;

  /// Sửa tờ khai hải quan (`PUT /nk/lots/{id}/customs`: `nk.write` +
  /// `kho.cost`).
  bool get customsEdit => money;

  /// Sửa quy trình + VAT vào giá vốn (`PUT /nk/settings`: `nk.settings`) —
  /// cùng quyền với xoá đại lý.
  bool get processEdit => fwdDelete;

  /// Nhập / trả / xoá bảng kê phí đại lý (`nk.write` + `kho.cost`) — cùng cổng
  /// ghi tiền của lô.
  bool get bills => money;

  /// Báo cáo Vận chuyển · Tỉ giá yên · Phân tích NCC (`/nk/reports/*`:
  /// `nk.read` + `kho.cost`, NK-9).
  bool get reports => read && cost;

  /// Chốt / mở chốt giá vốn (`kho.close` + `kho.cost`).
  bool get closeCost => close && cost;

  /// Sửa danh sách hàng của lô: `kho.write` + `kho.cost` — API ghi lại `yen`
  /// của mọi cây gửi lên (thiếu quyền giá vốn thì app không có số ¥ để gửi).
  bool get editItems => lotWrite && cost;

  /// Tạo / sửa đầu lô (`POST|PUT /kho/lots`: `kho.write`).
  bool get lotWrite => createLot;
}

final nkPermsProvider = Provider<NkPerms>((ref) {
  final s = ref.watch(sessionProvider);
  final on =
      s.apiSupports(NkPermissions.capability) &&
      s.featureEnabled('kho_moi') &&
      s.featureEnabled(NkPermissions.feature);
  final lotsRead = on && s.policy.can('kho.read');
  final read = lotsRead && s.policy.can(NkPermissions.read);
  final write = read && s.policy.can(NkPermissions.write);
  return NkPerms(
    read: read,
    write: write,
    money: write && s.policy.can('kho.cost'),
    createLot: lotsRead && s.policy.can('kho.write'),
    payEdit:
        read &&
        s.policy.can('kho.cost') &&
        (s.policy.can('kho.write') || s.policy.can('finance.expenses')),
    files:
        read &&
        (write || s.policy.can('kho.write') || s.policy.can('kho.adjust')),
    cost: lotsRead && s.policy.can('kho.cost'),
    audit:
        s.policy.can('authorization.permissions.read') ||
        s.policy.can('analytics.executive.read'),
    payGrid: s.apiSupports('nk.pay-grid'),
    fx: read && s.policy.can('kho.cost') && s.apiSupports('nk.dot4'),
    lotsRead: lotsRead,
    settings: lotsRead && s.policy.can('kho.settings'),
    invoiceYen:
        lotsRead && s.policy.can('kho.cost') && s.apiSupports('nk.dot4'),
    close: lotsRead && s.policy.can('kho.close'),
    deposit:
        read &&
        s.policy.can('kho.cost') &&
        (write || s.policy.can('finance.expenses')),
    preEdit:
        lotsRead &&
        s.policy.can('orders.write') &&
        s.policy.can('inventory.reserve'),
    lotFiles:
        lotsRead &&
        s.apiSupports('nk.dot4') &&
        (s.policy.can('kho.write') || s.policy.can(NkPermissions.write)),
    fwdDelete: read && s.policy.can(NkPermissions.settings),
    vin: s.apiSupports('finance.input-invoices'),
  );
});

/// Đổi khi app Nhập khẩu ghi — các provider dưới đọc lại.
final nkRevisionProvider = StateProvider<int>((ref) => 0);

/// Hôm nay theo giờ Việt Nam, `YYYY-MM-DD` (test ghi đè để cố định ngày).
final nkTodayProvider = Provider<String>((ref) => NkFormat.ymd(VnTime.now()));

/// Lô hàng của Nhập khẩu (`GET /kho/lots`, dạng lô Kho) — màn danh sách
/// dùng chung `KhoLotsView`. Đọc lại khi Nhập khẩu hoặc Kho ghi.
final nkKhoLotsProvider = FutureProvider.autoDispose<List<KhoLot>>((ref) async {
  ref.watch(nkRevisionProvider);
  watchInventoryUnits(ref);
  if (!ref.watch(nkPermsProvider).lotsRead) return const [];
  return ref.watch(khoApiProvider).lots();
});

/// Một lô dạng Kho đủ cây + hàng mới (form lô, Hàng của lô).
final nkKhoLotProvider = FutureProvider.autoDispose.family<KhoLot, String>((
  ref,
  id,
) async {
  ref.watch(nkRevisionProvider);
  watchInventoryUnits(ref);
  return ref.watch(khoApiProvider).lot(id);
});

/// Loại hàng của công ty (`GET /kho/meta` → `kinds`) cho lưới cây của lô.
/// Gác theo quyền Nhập khẩu (không theo khả năng `kho` của màn Kho).
final nkKhoMetaProvider = FutureProvider.autoDispose<KhoMeta>((ref) async {
  if (!ref.watch(nkPermsProvider).lotsRead) return const KhoMeta();
  return ref.watch(khoApiProvider).meta();
});

/// Loại theo từng cây / theo số lượng (thứ tự của API) + loại mặc định: loại
/// có `import_default` (Gói ngành Đợt 2), không loại nào bật thì loại đầu.
/// API trước Đợt 2 (mọi loại thiếu trường) → như cũ: "Piano Upright cũ" nếu
/// có, không thì loại đầu.
typedef NkKinds = ({
  List<NkKindRef> unit,
  List<NkKindRef> qty,
  String unitDefault,
  String qtyDefault,
});

/// Tên loại chọn sẵn của API trước Đợt 2 (không có `import_default`).
const _legacyImportDefault = 'Piano Upright cũ';

NkKinds nkKindsOf(KhoMeta meta) {
  final unit = [
    for (final k in meta.kinds)
      if (!k.byQty) (id: k.id, label: k.name),
  ];
  final qty = [
    for (final k in meta.kinds)
      if (k.byQty) (id: k.id, label: k.name),
  ];
  final legacy = meta.kinds.every((k) => k.importDefault == null);
  final flagged = legacy
      ? unit.where((k) => k.label == _legacyImportDefault).firstOrNull?.id
      : meta.kinds
            .where((k) => !k.byQty && k.importDefault == true)
            .firstOrNull
            ?.id;
  return (
    unit: unit,
    qty: qty,
    unitDefault: flagged ?? unit.firstOrNull?.id ?? '',
    qtyDefault: qty.firstOrNull?.id ?? '',
  );
}

/// Nhà cung cấp cho ô NCC của form lô (`GET /kho/suppliers`, cả NCC ngừng —
/// form chỉ cho chọn NCC đang giao dịch).
final nkSuppliersProvider = FutureProvider.autoDispose<List<KhoSupplier>>((
  ref,
) async {
  if (!ref.watch(nkPermsProvider).lotsRead) return const [];
  return ref.watch(khoApiProvider).suppliers();
});

/// Cược vỏ của mọi lô (tab Chi phí lô › Cược đang giữ): `nk.read` + `kho.cost`.
final nkDepositsProvider = FutureProvider.autoDispose<NkDepositsPage>((
  ref,
) async {
  ref.watch(nkRevisionProvider);
  final perms = ref.watch(nkPermsProvider);
  if (!perms.read || !perms.cost) return const NkDepositsPage();
  return ref.watch(nkApiProvider).listDeposits();
});

final nkLotsProvider = FutureProvider.autoDispose<List<NkLot>>((ref) async {
  ref.watch(nkRevisionProvider);
  if (!ref.watch(nkPermsProvider).read) return const [];
  return ref.watch(nkApiProvider).listLots();
});

/// Một lô đủ dữ liệu cho màn Chi tiết lô.
final nkLotProvider = FutureProvider.autoDispose.family<NkLot, String>((
  ref,
  id,
) async {
  ref.watch(nkRevisionProvider);
  return ref.watch(nkApiProvider).lot(id);
});

/// Cài đặt Nhập khẩu: bước quy trình + mẫu dòng Thanh toán lô.
final nkSettingsProvider = FutureProvider.autoDispose<NkSettings>((ref) async {
  if (!ref.watch(nkPermsProvider).read) return const NkSettings();
  return ref.watch(nkApiProvider).settings();
});

/// Màn Quy trình (NK-8): các bước + lô (đọc cùng lúc, lỗi bên nào cũng báo).
final nkProcessViewProvider =
    FutureProvider.autoDispose<({NkSettings settings, List<NkLot> lots})>((
      ref,
    ) async {
      final settings = ref.watch(nkSettingsProvider.future);
      final lots = ref.watch(nkLotsProvider.future);
      return (settings: await settings, lots: await lots);
    });

final nkStepsProvider = FutureProvider.autoDispose<List<NkStep>>((ref) async {
  return (await ref.watch(nkSettingsProvider.future)).steps;
});

/// Mẫu dòng Thanh toán lô; null = API cũ / chưa tải được (chỉ hiện khoản có).
final nkPayTemplateProvider = FutureProvider.autoDispose<NkPayTemplate?>((
  ref,
) async {
  return (await ref.watch(nkSettingsProvider.future)).payTemplate;
});

/// Tháng đã khoá sổ (`/kho/meta` `locked_through`, `YYYY-MM`); null = chưa
/// khoá / chưa tải.
final nkLockedThroughProvider = Provider.autoDispose<String?>(
  (ref) => ref.watch(khoMetaProvider).valueOrNull?.lockedThrough,
);

/// D4: tỉ giá lần trả ¥ gần nhất của MỌI lô — ước ₫ cho khoản ¥ Dự kiến. Lỗi
/// / không quyền → null (màn rơi về lần trả gần nhất của chính lô).
/// Đa ngành Đợt 4: theo ngoại tệ của lô (khoá = mã ISO, `?currency=`), không
/// lấy tỉ giá của mã khác.
final nkFxRateProvider = FutureProvider.autoDispose.family<double?, String>((
  ref,
  currency,
) async {
  if (!ref.watch(nkPermsProvider).fx) return null;
  try {
    return await ref.watch(nkApiProvider).lastFxRate(currency: currency);
  } on Object {
    return null;
  }
});

/// Vận chuyển (NK-9): so sánh công ty + chi phí từng lô. Đọc lại khi Nhập
/// khẩu ghi (khoản chi lô, bảng kê đổi số).
final nkShippingProvider = FutureProvider.autoDispose<NkShipping>((ref) async {
  ref.watch(nkRevisionProvider);
  if (!ref.watch(nkPermsProvider).reports) return const NkShipping();
  return ref.watch(nkApiProvider).shipping();
});

/// Tỉ giá yên (NK-9): theo tháng; API có `nk.dot4` thì thêm từng lần trả +
/// tên nguồn tiền (lỗi đọc tài khoản → không tên, như web). Đa ngành Đợt 4:
/// theo ngoại tệ [currency] (`?currency=`; null = ngoại tệ của gói, piano ¥
/// như trước) + danh sách mã `currencies` khi API trả.
final nkFxViewProvider = FutureProvider.autoDispose.family<NkFxView, String?>((
  ref,
  currency,
) async {
  ref.watch(nkRevisionProvider);
  final perms = ref.watch(nkPermsProvider);
  if (!perms.reports) {
    return (
      months: const <NkFxMonth>[],
      pays: null,
      accounts: const <String, String>{},
      currencies: null,
    );
  }
  final api = ref.watch(nkApiProvider);
  // Hai lệnh đọc cùng lúc; lỗi bên nào cũng báo (không bỏ lỗi trôi).
  final got = await Future.wait<Object>([
    api.fxMonths(currency: currency),
    if (perms.fx) api.fxPayments(currency: currency),
  ]);
  final page = got.first as NkFxMonthsPage;
  final pays = got.length > 1 ? got[1] as NkFxPayments : null;
  var accounts = const <String, String>{};
  if (perms.fx) {
    try {
      final all = await ref.watch(khoApiProvider).moneyAccounts();
      accounts = {for (final a in all) a.id: a.name};
    } on Object {
      accounts = const {};
    }
  }
  return (
    months: page.months,
    pays: pays,
    accounts: accounts,
    currencies: page.currencies ?? pays?.currencies,
  );
});

/// Phân tích nhà cung cấp (NK-9) theo năm (null = mọi lô).
final nkSupplierReportProvider = FutureProvider.autoDispose
    .family<List<NkSupplierStat>, int?>((ref, year) async {
      ref.watch(nkRevisionProvider);
      if (!ref.watch(nkPermsProvider).reports) return const [];
      return ref.watch(nkApiProvider).supplierReport(year);
    });

/// Lịch sử lô: mốc của lô + nhật ký hệ thống (khi có quyền xem nhật ký).
final nkLotHistoryProvider = FutureProvider.autoDispose
    .family<List<NkHistoryRow>, String>((ref, id) async {
      final lot = await ref.watch(nkLotProvider(id).future);
      final audit = ref.watch(nkPermsProvider).audit
          ? await ref.watch(nkApiProvider).lotAudit(id)
          : const <NkAuditEntry>[];
      return nkLotHistory(lot, audit);
    });

final nkForwardersProvider = FutureProvider.autoDispose<List<NkForwarder>>((
  ref,
) async {
  return (await ref.watch(nkFwdPageProvider.future)).rows;
});

/// Danh bạ đại lý hải quan + 4 thẻ (NK-6). Đọc lại khi Nhập khẩu ghi (bảng
/// kê đổi phí dịch vụ hải quan của lô).
final nkFwdPageProvider = FutureProvider.autoDispose<NkFwdPage>((ref) async {
  ref.watch(nkRevisionProvider);
  if (!ref.watch(nkPermsProvider).read) {
    return (rows: const <NkForwarder>[], summary: const NkFwdSummary());
  }
  return ref.watch(nkApiProvider).forwardersPage();
});

/// Một đại lý trong danh bạ (hồ sơ, form); null = không có / đã xoá.
final nkForwarderProvider = FutureProvider.autoDispose
    .family<NkForwarder?, String>((ref, id) async {
      final page = await ref.watch(nkFwdPageProvider.future);
      return page.rows.where((f) => f.id == id).firstOrNull;
    });

/// Lưu thay đổi của khay lô: hành trình trước, rồi từng việc quy trình. Trả lô
/// sau lần ghi cuối. Lỗi giữa chừng ném ra; phần đã ghi vẫn giữ (màn tải lại).
class NkLotSaver {
  const NkLotSaver(this._api);

  final NkApi _api;

  Future<NkLot> save(
    NkLot lot, {
    required Map<String, Object?> ship,
    required Map<String, bool> proc,
  }) async {
    var next = lot;
    if (ship.isNotEmpty) next = await _api.updateShip(next.id, Map.of(ship));
    for (final e in proc.entries) {
      next = await _api.markProc(next.id, e.key, e.value);
    }
    return next;
  }
}

final nkLotSaverProvider = Provider<NkLotSaver>(
  (ref) => NkLotSaver(ref.watch(nkApiProvider)),
);

/// Đơn của một cây đặt trước (hộp Sửa đặt trước). Lỗi (đơn xoá, không quyền
/// xem đơn) → màn vẫn cho Bỏ đặt trước mồ côi như web.
final nkPreOrderProvider = FutureProvider.autoDispose
    .family<NkPreOrder, String>((ref, orderId) async {
      ref.watch(nkRevisionProvider);
      return ref.watch(nkApiProvider).preOrder(orderId);
    });

/// Người được tích ở "Sale được bán lô này" (membership id + tên, theo tên):
/// thành viên đang làm của công ty (`GET /memberships`).
final nkPresaleSalesProvider =
    FutureProvider.autoDispose<List<({String id, String name})>>((ref) async {
      final all = await ref.watch(teamMembersProvider.future);
      final out = [
        for (final m in all)
          if (m.membershipId.isNotEmpty) (id: m.membershipId, name: m.name),
      ]..sort((a, b) => a.name.compareTo(b.name));
      return out;
    });
