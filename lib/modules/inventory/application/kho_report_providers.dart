import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/kho_models.dart';
import '../domain/kho_report_models.dart';
import '../domain/kho_reports.dart';
import 'inventory_providers.dart';
import 'kho_catalog_providers.dart';
import 'kho_providers.dart';

export '../domain/kho_reports.dart';

/// Báo cáo Kho + Danh sách kho trên app (KHO-7). Lệnh ghi của Danh sách kho đi
/// qua [KhoWarehouseActions]; ghi xong tăng [inventoryRevisionProvider] và đọc
/// lại `/kho/meta` (tên kho, kho đang dùng) cho mọi màn Kho.

/// Nhập–xuất–tồn theo bộ lọc + cách gom.
typedef KhoNxtQuery = ({KhoReportFilter filter, bool byItem});

final khoNxtProvider = FutureProvider.autoDispose.family<KhoNxt, KhoNxtQuery>((
  ref,
  q,
) async {
  watchInventoryUnits(ref);
  return ref.watch(khoApiProvider).nxt(q.filter, byItem: q.byItem);
});

/// Một trang phiếu của ô NXT (trang đánh từ 1).
final khoNxtDocsProvider = FutureProvider.autoDispose
    .family<KhoNxtDocsResult, (KhoNxtDocsQuery, int)>((ref, arg) async {
      watchInventoryUnits(ref);
      return ref.watch(khoApiProvider).nxtDocs(arg.$1, page: arg.$2);
    });

final khoFlowProvider = FutureProvider.autoDispose
    .family<KhoFlow, KhoReportFilter>((ref, f) async {
      watchInventoryUnits(ref);
      return ref.watch(khoApiProvider).flow(f);
    });

/// Tình trạng tân trang của cây trong kho; lỗi → null (bước Tân trang ghi
/// "—", không chặn cả màn Luồng hàng).
final khoWorkSummaryProvider = FutureProvider.autoDispose<KhoWorkSummary?>((
  ref,
) async {
  watchInventoryUnits(ref);
  try {
    return await ref.watch(khoApiProvider).workSummary();
  } on Object {
    return null;
  }
});

/// Chủ thể của thẻ kho: một cây hoặc một mã hàng mới.
@immutable
class KhoCardSubject {
  const KhoCardSubject.unit(this.id) : isItem = false;
  const KhoCardSubject.item(this.id) : isItem = true;

  final String id;
  final bool isItem;

  @override
  bool operator ==(Object other) =>
      other is KhoCardSubject && other.id == id && other.isItem == isItem;

  @override
  int get hashCode => Object.hash(id, isItem);
}

/// Thẻ kho của báo cáo: chủ thể + kỳ + kho.
typedef KhoCardReportQuery = ({
  KhoCardSubject subject,
  KhoPeriod period,
  String? warehouseId,
});

final khoCardReportProvider = FutureProvider.autoDispose
    .family<KhoCard, KhoCardReportQuery>((ref, q) async {
      watchInventoryUnits(ref);
      return ref
          .watch(khoApiProvider)
          .card(
            unitId: q.subject.isItem ? null : q.subject.id,
            itemId: q.subject.isItem ? q.subject.id : null,
            period: q.period,
            warehouseId: q.warehouseId,
          );
    });

/// Ô tìm của sheet "Xem thẻ kho của" (kho-card-pick).
typedef KhoCardPickQuery = ({bool items, String q});

/// Kết quả một dòng của sheet chọn: cây hoặc mã hàng mới.
typedef KhoCardPickRow = ({
  KhoCardSubject subject,
  String title,
  String subtitle,
  String trailing,
});

final khoCardPickProvider = FutureProvider.autoDispose
    .family<List<KhoCardPickRow>, KhoCardPickQuery>((ref, q) async {
      final api = ref.watch(khoApiProvider);
      if (q.items) {
        final list = await api.items(q: q.q);
        return [
          for (final i in list)
            (
              subject: KhoCardSubject.item(i.id),
              title: i.fullName,
              subtitle: [
                if (i.code.isNotEmpty) i.code,
                if (i.held > 0) 'giữ ${i.held} cho đơn',
              ].join(' · '),
              trailing: 'tồn ${i.qty}',
            ),
        ];
      }
      // Web: `tab: all`, 20 cây khớp ô tìm.
      final page = await api.units(tab: 'all', q: q.q, perPage: 20);
      return [
        for (final u in page.items)
          (
            subject: KhoCardSubject.unit(u.id),
            title: u.name,
            subtitle: [
              if (u.serial.isNotEmpty) u.serial,
              ?u.lotText,
            ].join(' · '),
            trailing: u.sale.label,
          ),
      ];
    });

// ---------------- Danh sách kho ----------------

final khoWarehousesProvider = FutureProvider.autoDispose<List<KhoWarehouse>>((
  ref,
) async {
  watchInventoryUnits(ref);
  if (!ref.watch(khoPermsProvider).read) return const [];
  return ref.watch(khoApiProvider).warehouses();
});

/// Kho người bán được bán (membership → kho); chỉ người có `kho.settings`.
final khoSellerWarehousesProvider =
    FutureProvider.autoDispose<Map<String, List<String>>>((ref) async {
      watchInventoryUnits(ref);
      if (!ref.watch(khoSettingsPermProvider)) return const {};
      return ref.watch(khoApiProvider).sellerWarehouses();
    });

/// Cài đặt Kho đầy đủ (`GET /kho/settings`); chỉ người có `kho.settings`.
final khoSettingsProvider = FutureProvider.autoDispose<KhoSettings>((
  ref,
) async {
  watchInventoryUnits(ref);
  if (!ref.watch(khoSettingsPermProvider)) return const KhoSettings();
  return ref.watch(khoApiProvider).settings();
});

/// Cài đặt "Chuyển kho cần kho đến xác nhận" (Bản Chính 5B-2); chỉ người có
/// `kho.settings`.
final khoTransferConfirmProvider = FutureProvider.autoDispose<bool>((
  ref,
) async {
  watchInventoryUnits(ref);
  if (!ref.watch(khoSettingsPermProvider)) return false;
  return (await ref.watch(khoSettingsProvider.future)).transferConfirm;
});

class KhoWarehouseActions {
  KhoWarehouseActions(this._ref);
  final Ref _ref;

  Future<T> _bump<T>(Future<T> f) async {
    final out = await f;
    _ref.read(inventoryRevisionProvider.notifier).state++;
    _ref.invalidate(khoMetaProvider);
    return out;
  }

  Future<KhoWarehouse> create({
    required String name,
    String? addr,
    String warehouseType = 'physical',
  }) => _bump(
    _ref
        .read(khoApiProvider)
        .createWarehouse(name: name, addr: addr, warehouseType: warehouseType),
  );

  Future<KhoWarehouse> rename(
    String id, {
    required String name,
    String? addr,
    String? warehouseType,
  }) => _bump(
    _ref.read(khoApiProvider).updateWarehouse(id, {
      'name': name,
      'addr': addr,
      'warehouse_type': ?warehouseType,
    }),
  );

  Future<void> saveSettings(Map<String, Object?> changes) async {
    await _ref.read(khoApiProvider).saveSettings(changes);
    _ref.invalidate(khoSettingsProvider);
    _ref.invalidate(khoTransferConfirmProvider);
  }

  Future<KhoWarehouse> setOff(String id, {required bool off}) =>
      _bump(_ref.read(khoApiProvider).updateWarehouse(id, {'off': off}));

  Future<void> delete(String id) =>
      _bump(_ref.read(khoApiProvider).deleteWarehouse(id));

  /// Lưu cả bảng người bán × kho (như web: gửi cả map sau mỗi lần đổi).
  Future<void> saveSellers(Map<String, List<String>> map) =>
      _bump(_ref.read(khoApiProvider).saveSellerWarehouses(map));

  /// Bật / tắt "Chuyển kho chờ kho nhận xác nhận" (Bản Chính 5B-2).
  Future<void> setTransferConfirm(bool on) async {
    await _ref.read(khoApiProvider).saveTransferConfirm(on);
    _ref.invalidate(khoTransferConfirmProvider);
  }
}

final khoWarehouseActionsProvider = Provider<KhoWarehouseActions>(
  KhoWarehouseActions.new,
);
