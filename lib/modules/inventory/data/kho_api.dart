import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/net/idempotency.dart';
import '../../../core/network/api_client.dart';
import '../../../core/utils/json.dart';
import '../domain/inventory_models.dart' show MoneyAccount;
import '../domain/kho_adjust_models.dart';
import '../domain/kho_catalog.dart';
import '../domain/kho_docs.dart';
import '../domain/kho_files.dart';
import '../domain/kho_inbound.dart';
import '../domain/kho_lot_models.dart';
import '../domain/kho_models.dart';
import '../domain/kho_out.dart';
import '../domain/kho_report_models.dart';
import '../domain/kho_reports.dart';
import '../domain/kho_stock.dart';
import '../domain/kho_stock_import.dart';
import '../domain/kho_suppliers.dart';
import '../domain/kho_transfer.dart';

part 'kho_api_stock.dart';
part 'kho_api_reports.dart';
part 'kho_api_units.dart';
part 'kho_api_docs.dart';

final khoApiProvider = Provider<KhoApi>((ref) {
  return KhoApi(
    ref.watch(apiClientProvider),
    ref.watch(idempotencyKeysProvider),
  );
});

/// Một trang cây của `GET /kho/units` (`meta: {total, page, per_page}`).
typedef KhoUnitPage = ({List<KhoUnit> items, int total, int page});

/// Client `/kho/*` của app (capability `kho`, quyền `kho.*`) —
/// cùng đường dẫn và tên khoá với web `src/modules/kho/application/kho-api.ts`.
/// Thêm hàng vào đơn qua `POST /orders/from-units` (`InventoryApi`), như
/// web `sales-stock.ts`.
class KhoApi extends _KhoApiBase
    with _KhoStockCalls, _KhoReportCalls, _KhoUnitCalls, _KhoDocCalls {
  KhoApi(super.api, [super.keys]);

  /// Trần `per_page` của API (`KhoStockController::units`).
  static const maxPerPage = 100;

  Future<KhoMeta> meta() async =>
      KhoMeta.fromJson((await _api.get('/kho/meta')).object);
}

/// Phần chung của các nhóm lệnh [KhoApi] (mỗi nhóm là một mixin ở file part
/// `kho_api_*.dart`): client, khoá chống gửi lặp và lệnh ghi có khoá.
abstract class _KhoApiBase {
  _KhoApiBase(this._api, [IdempotencyKeys? keys])
    : _keys = keys ?? IdempotencyKeys();

  final ApiClient _api;

  /// Khoá chống gửi lặp cho route có middleware `idempotency` (NCC, chuyển
  /// kho, chốt giá vốn).
  final IdempotencyKeys _keys;

  /// Lệnh ghi chứng từ có `Idempotency-Key` (KHO-5: mọi lệnh ghi của Chuyển
  /// kho, Kiểm kê, Điều chỉnh — một khoá cho một lượt gửi).
  Future<Map<String, dynamic>> _write(
    String method,
    String path, [
    Map<String, Object?>? body,
  ]) =>
      _keys.run(IdempotencyKeys.signature(method, path, body), (headers) async {
        final res = await _api.send(method, path, body: body, headers: headers);
        return res.raw['data'] is Map ? res.object : const <String, dynamic>{};
      });
}

String _e(String id) => Uri.encodeComponent(id);

String? _q(String? q) {
  final t = q?.trim();
  return t == null || t.isEmpty ? null : t;
}

int _total(Map<String, dynamic> raw, int fallback) {
  final meta = raw['meta'] is Map
      ? (raw['meta'] as Map).cast<String, dynamic>()
      : const <String, dynamic>{};
  return meta.intOr('total', fallback);
}

Map<String, dynamic> _metaOf(Map<String, dynamic> raw) => raw['meta'] is Map
    ? (raw['meta'] as Map).cast<String, dynamic>()
    : const <String, dynamic>{};
