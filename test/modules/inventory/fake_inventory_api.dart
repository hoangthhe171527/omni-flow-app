import 'package:dio/dio.dart';
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/modules/inventory/application/inventory_providers.dart';
import 'package:omni_app/modules/inventory/domain/inventory_models.dart';
import 'package:omni_app/modules/inventory/domain/sell_money.dart';

/// API bán của Kho giả cho widget test (`POST /orders/from-units`, đơn còn mở,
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

  final sells = <Map<String, Object?>>[];
  final created = <(String, String?)>[];

  /// Lỗi ném ra ở lần bán kế tiếp (422 theo ô, 409…); null = tạo được.
  Object? sellError;

  /// Cảnh báo giá trả kèm lần tạo đơn kế tiếp.
  List<PriceWarning> sellWarnings = const [];

  /// Công nợ + hạn mức của khách (Tạo đơn 9); null = không đọc được.
  ({int debt, int? limit})? credit;

  /// Báo giá đã lưu ("Lưu thành báo giá").
  final quotes = <Map<String, Object?>>[];

  @override
  Future<List<MoneyAccount>> orderMoneyAccounts() async => _accounts;

  @override
  Future<({String id, String code, List<PriceWarning> warnings})> sell({
    required String customerId,
    required List<String> unitIds,
    Map<String, num>? prices,
    String? orderId,
    num? deposit,
    List<SellItem> items = const [],
    List<Map<String, Object?>> lotLines = const [],
    String? depositPaidAt,
    String? depositMethod,
    String? depositAccountId,
    String? deliverOn,
    String? note,
    String? holdUntil,
    String? vatMode,
    num? vatAmount,
    List<SellExtra> freeLines = const [],
    List<String> intactUnits = const [],
  }) async {
    sells.add({
      if (freeLines.isNotEmpty)
        'free_lines': [for (final x in freeLines) x.toJson()],
      if (intactUnits.isNotEmpty) 'intact_units': intactUnits,
      'customer_id': customerId,
      'unit_ids': unitIds,
      'prices': prices,
      'order_id': orderId,
      if (items.isNotEmpty) 'items': [for (final i in items) i.toPayload()],
      if (lotLines.isNotEmpty) 'lot_lines': lotLines,
      'deposit': ?deposit,
      'deposit_paid_at': ?depositPaidAt,
      'deposit_method': ?depositMethod,
      'deposit_account_id': ?depositAccountId,
      'deliver_on': ?deliverOn,
      'note': ?note,
      'hold_until': ?holdUntil,
      'vat_mode': ?vatMode,
      'vat_amount': ?vatAmount,
    });
    if (sellError case final e?) throw e;
    return (id: 'o1', code: 'DH-1043', warnings: sellWarnings);
  }

  @override
  Future<List<OpenOrder>> openOrders(String customerId) async => _openOrders;

  @override
  Future<({int debt, int? limit})> customerCredit(String customerId) async =>
      credit ?? (throw StateError('không đọc được công nợ'));

  @override
  Future<String> createQuote({
    required String customerId,
    required String title,
    required int total,
    required List<({String description, int qty, int unitPrice})> lines,
    Map<String, Object?> metadata = const {},
    Object? random,
    DateTime? now,
  }) async {
    quotes.add({
      'customer_id': customerId,
      'title': title,
      'total_amount': total,
      'line_items': [
        for (final l in lines)
          {
            'description': l.description,
            'qty': l.qty,
            'unit_price': l.unitPrice,
          },
      ],
      'metadata': metadata,
    });
    return 'BG-2026-0001';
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
