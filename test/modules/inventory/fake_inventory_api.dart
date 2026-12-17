import 'package:dio/dio.dart';
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/modules/inventory/domain/inventory_models.dart';
import 'package:omni_app/modules/inventory/domain/sell_lines.dart';
import 'package:omni_app/modules/inventory/data/inventory_api.dart';

/// API bán của Kho giả cho widget test (`POST /orders`, thêm vào đơn còn mở,
/// tìm / tạo khách, tài khoản nhận cọc): dữ liệu trong bộ nhớ, ghi lại mọi lần
/// ghi. Kho cũ (`/inventory/*`) đã gỡ ngày 03/12/2026 nên fake không còn lô,
/// cây, kiểm kê của sổ cũ.
class FakeInventoryApi extends InventoryApi {
  FakeInventoryApi({
    List<InventoryCustomer> customers = const [],
    List<OpenOrder> openOrders = const [],
    List<MoneyAccount> accounts = const [],
  }) : customers = [...customers],
       _openOrders = openOrders,
       _accounts = accounts,
       super(ApiClient(Dio()));

  final List<InventoryCustomer> customers;
  final List<OpenOrder> _openOrders;
  final List<MoneyAccount> _accounts;

  /// Thân `POST /orders` đã gửi.
  final sells = <Map<String, Object?>>[];

  /// Thân `POST /orders/from-units` đã gửi (thêm vào đơn đang mở).
  final appends = <Map<String, Object?>>[];
  final created = <(String, String?)>[];

  /// Lỗi ném ra ở lần bán kế tiếp (422 theo ô, 409…); null = tạo được.
  Object? sellError;

  /// Đơn tạo ra phải chờ duyệt (người bán không có `orders.approve`).
  bool sellWaiting = false;

  /// Cảnh báo giá trả kèm lần tạo đơn kế tiếp.
  List<PriceWarning> sellWarnings = const [];

  /// Công nợ + hạn mức của khách (Tạo đơn 9); null = không đọc được.
  ({int debt, int? limit})? credit;

  /// Báo giá đã lưu ("Lưu thành báo giá").
  final quotes = <Map<String, Object?>>[];

  @override
  Future<List<MoneyAccount>> orderMoneyAccounts() async => _accounts;

  @override
  Future<PlacedOrders> placeOrder(PlaceOrderDraft draft) async {
    sells.add(draft.toJson());
    if (sellError case final e?) throw e;
    return (
      orders: [(id: 'o1', code: 'DH-1043', waiting: sellWaiting)],
      warnings: sellWarnings,
    );
  }

  @override
  Future<List<PriceWarning>> addToOrder(AppendOrderDraft draft) async {
    appends.add(draft.toJson());
    if (sellError case final e?) throw e;
    return sellWarnings;
  }

  @override
  Future<List<OpenOrder>> openOrders(String customerId) async => _openOrders;

  @override
  Future<({int debt, int? limit})> customerCredit(String customerId) async =>
      credit ?? (throw StateError('không đọc được công nợ'));

  @override
  Future<({String id, String no})> createQuote(QuoteDraft draft) async {
    quotes.add(draft.toJson());
    return (id: 'q1', no: 'BG-0001');
  }

  @override
  Future<List<InventoryCustomer>> searchCustomers(String search) async {
    final q = search.trim().toLowerCase();
    return [
      for (final c in customers)
        if (q.isEmpty || c.name.toLowerCase().contains(q)) c,
    ];
  }

  @override
  Future<InventoryCustomer?> customerByPhone(String phone) async => null;

  @override
  Future<InventoryCustomer> createCustomer({
    required String name,
    String? phone,
  }) async {
    created.add((name, phone));
    final c = InventoryCustomer(id: 'new1', name: name, phone: phone ?? '');
    customers.add(c);
    return c;
  }
}

/// Cây đã gửi trong một lượt tạo đơn: id cây → đơn giá.
Map<Object?, Object?> sentUnits(Map<String, Object?> sent) => {
  for (final l in (sent['lines']! as List).cast<Map<String, Object?>>())
    ?l['unit_id']: l['unit_price'],
};
