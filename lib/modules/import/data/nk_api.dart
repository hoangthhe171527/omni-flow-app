import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/net/idempotency.dart';
import '../../../core/network/api_client.dart';
import '../../../core/utils/json.dart';
import '../../inventory/domain/kho_lot_models.dart';
import '../domain/nk_history.dart';
import '../domain/nk_lot_grid.dart';
import '../domain/nk_models.dart';
import '../domain/nk_pay.dart';

final nkApiProvider = Provider<NkApi>((ref) {
  return NkApi(
    ref.watch(apiClientProvider),
    ref.watch(idempotencyKeysProvider),
  );
});

/// Cài đặt Nhập khẩu (`GET /nk/settings`): các bước quy trình + mẫu dòng
/// Thanh toán lô.
class NkSettings {
  const NkSettings({this.steps = const [], this.payTemplate});

  final List<NkStep> steps;
  final NkPayTemplate? payTemplate;
}

/// Client app Nhập khẩu: lô đọc từ `GET /kho/lots` (cùng lô với Kho), sửa hành
/// trình + đánh dấu việc qua `/nk/lots/{id}/*`. Đường dẫn tương đối với
/// `/api/v1`; tên khoá đúng `NkShipRequest` / `NkProcRequest`.
///
/// MỌI lệnh ghi gửi `Idempotency-Key` ([IdempotencyKeys]): route tiền / chứng
/// từ của API có middleware `idempotency` (`Kho/Interfaces/routes.php`); route
/// không có thì máy chủ bỏ qua header.
class NkApi {
  NkApi(this._api, [IdempotencyKeys? keys]) : _keys = keys ?? IdempotencyKeys();

  final ApiClient _api;
  final IdempotencyKeys _keys;

  static String _e(String id) => Uri.encodeComponent(id);

  /// Một lệnh ghi có khoá chống gửi lặp.
  Future<NkLot> _write(String method, String path, [Object? body]) =>
      _keys.run(IdempotencyKeys.signature(method, path, body), (headers) async {
        final res = await _api.send(method, path, body: body, headers: headers);
        return NkLot.fromJson(res.object);
      });

  Future<List<NkLot>> listLots() async {
    final res = await _api.get('/kho/lots');
    return res.list.map(NkLot.fromJson).toList();
  }

  /// Một lô đủ dữ liệu (cược, tờ khai, khoản chi) — `GET /kho/lots/{id}`.
  Future<NkLot> lot(String id) async {
    final res = await _api.get('/kho/lots/${_e(id)}');
    return NkLot.fromJson(res.object);
  }

  /// Lô mới đủ ô (`POST /kho/lots`, `kho.write`, middleware `idempotency`) —
  /// thân dựng bởi `nkLotBody`. Trả lô Kho đủ cây.
  Future<KhoLot> createLotFull(Map<String, Object?> body) => _keys.run(
    IdempotencyKeys.signature('POST', '/kho/lots', body),
    (headers) async {
      final res = await _api.send(
        'POST',
        '/kho/lots',
        body: body,
        headers: headers,
      );
      return KhoLot.fromJson(res.object);
    },
  );

  /// Sửa lô (`PUT /kho/lots/{id}`, `kho.write`, `idempotency`): đầu lô và /
  /// hoặc `items` + `news` (lô đã về kho → 422 `items`).
  Future<KhoLot> updateLot(String id, Map<String, Object?> body) {
    final path = '/kho/lots/${_e(id)}';
    return _keys.run(IdempotencyKeys.signature('PUT', path, body), (
      headers,
    ) async {
      final res = await _api.send('PUT', path, body: body, headers: headers);
      return KhoLot.fromJson(res.object);
    });
  }

  /// Xoá lô (`DELETE /kho/lots/{id}`, `kho.settings`, `idempotency`). Còn lý
  /// do chặn → 422 `errors.id` là danh sách lý do.
  Future<void> deleteLot(String id) {
    final path = '/kho/lots/${_e(id)}';
    return _keys.run(IdempotencyKeys.signature('DELETE', path), (
      headers,
    ) async {
      await _api.send('DELETE', path, headers: headers);
    });
  }

  /// Danh mục hàng (`GET /kho/catalog`, `kho.read`) — "Điền theo danh mục".
  Future<List<NkCatalogRef>> catalog() async {
    final res = await _api.get('/kho/catalog');
    int? n(Object? v) => v is num ? v.round() : null;
    return [
      for (final c in res.list)
        (
          kindId: c.str('kind_id'),
          brand: c.str('brand'),
          model: c.str('model'),
          size: c['size']?.toString(),
          pedal: c['pedal']?.toString(),
          ws: n(c['ws']),
          rt: n(c['rt']),
        ),
    ];
  }

  /// Ghi cược vỏ (`POST /nk/lots/{id}/deposits`, `nk.write` + `kho.cost`).
  Future<NkLot> addDeposit(
    String lotId, {
    required int amount,
    required String date,
    String? holder,
    String? accountId,
    String? note,
  }) => _write('POST', '/nk/lots/${_e(lotId)}/deposits', {
    'amount': amount,
    'date': date,
    'holder': ?holder,
    'account_id': ?accountId,
    'note': ?note,
  });

  /// Hoàn cược: [returned] ≤ số cược, phần trừ thành khoản chi của lô.
  Future<NkLot> returnDeposit(
    String lotId,
    String depositId, {
    required int returned,
    required String date,
    String? accountId,
    String? reason,
  }) =>
      _write('POST', '/nk/lots/${_e(lotId)}/deposits/${_e(depositId)}/return', {
        'returned': returned,
        'date': date,
        'account_id': ?accountId,
        'reason': ?reason,
      });

  Future<NkLot> deleteDeposit(String lotId, String depositId) =>
      _write('DELETE', '/nk/lots/${_e(lotId)}/deposits/${_e(depositId)}');

  /// Thêm khoản của lô (`POST /kho/lots/{id}/costs`; `kho.cost` + `kho.write`
  /// hoặc `finance.expenses`).
  Future<NkLot> addCost(String lotId, Map<String, Object?> body) =>
      _write('POST', '/kho/lots/${_e(lotId)}/costs', body);

  /// Sửa một khoản: chỉ gửi trường đổi; `files` thay cả danh sách.
  Future<NkLot> updateCost(
    String lotId,
    String cid,
    Map<String, Object?> changes,
  ) => _write('PUT', '/kho/lots/${_e(lotId)}/costs/${_e(cid)}', changes);

  Future<NkLot> deleteCost(String lotId, String cid) =>
      _write('DELETE', '/kho/lots/${_e(lotId)}/costs/${_e(cid)}');

  /// Lưu cả lưới (`PUT /kho/lots/{id}/costs`, NK-16) KHÔNG đổi khoản nào:
  /// [cids] là MỌI khoản của lô theo thứ tự (chỉ `cid` = giữ nguyên — API
  /// `costEdited`), kèm thứ tự dòng [payRows] và / hoặc Giá trên invoice.
  Future<NkLot> saveCostGrid(
    String lotId, {
    required List<String> cids,
    List<({String name, bool yen})>? payRows,
    bool setInvoice = false,
    int? invoiceYen,
  }) => _write('PUT', '/kho/lots/${_e(lotId)}/costs', {
    'costs': [
      for (final c in cids) {'cid': c},
    ],
    if (payRows != null)
      'pay_rows': [
        for (final r in payRows) {'name': r.name, 'yen': r.yen},
      ],
    if (setInvoice) 'invoice_yen': invoiceYen,
  });

  Future<NkSettings> settings() async {
    final res = await _api.get('/nk/settings');
    final o = res.object;
    return NkSettings(
      steps: o.mapList('process').map(NkStep.fromJson).toList(),
      payTemplate: o['pay_template'] is Map
          ? NkPayTemplate.fromJson(
              Map<String, dynamic>.from(o['pay_template'] as Map),
            )
          : null,
    );
  }

  Future<List<NkStep>> process() async => (await settings()).steps;

  Future<List<NkForwarder>> forwarders() async {
    final res = await _api.get('/nk/forwarders');
    return res.list.map(NkForwarder.fromJson).toList();
  }

  /// Tỉ giá lần trả ¥ gần nhất của mọi lô (`GET /nk/reports/fx/payments` →
  /// `summary.last.rate`, D4). Null khi chưa có lần trả nào.
  Future<double?> lastFxRate() async {
    final res = await _api.get('/nk/reports/fx/payments');
    return res.object.child('summary').child('last').dbl('rate');
  }

  /// Nhật ký hệ thống của một lô (`GET /audit/logs`, quyền xem nhật ký).
  Future<List<NkAuditEntry>> lotAudit(String lotId) async {
    final res = await _api.get(
      '/audit/logs',
      query: {'target_type': 'kho_lot', 'target_id': lotId, 'per_page': 50},
    );
    return res.list.map(NkAuditEntry.fromJson).toList();
  }

  /// `PUT /nk/lots/{id}/ship` — chỉ gửi khoá đã đổi; null = xoá giá trị.
  Future<NkLot> updateShip(String id, Map<String, Object?> changes) =>
      _write('PUT', '/nk/lots/${_e(id)}/ship', changes);

  /// `PUT /nk/lots/{id}/proc` `{key, done}` — đánh dấu / bỏ một việc tay.
  Future<NkLot> markProc(String id, String key, bool done) =>
      _write('PUT', '/nk/lots/${_e(id)}/proc', {'key': key, 'done': done});
}
