import 'package:dio/dio.dart';
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/modules/inventory/data/inventory_api.dart';
import 'package:omni_app/modules/inventory/domain/inventory_models.dart';
import 'package:omni_app/modules/inventory/domain/presale.dart';
import 'package:omni_app/modules/inventory/domain/price_warning.dart';

/// API bán của Kho giả cho widget test: dữ liệu trong bộ nhớ, ghi lại mọi lần
/// ghi. Đơn mới đi qua giỏ — dùng `DemoOrderDraft` của bản demo.
class FakeInventoryApi extends InventoryApi {
  FakeInventoryApi({
    List<MoneyAccount> accounts = const [],
    this.lots = const [],
  }) : _accounts = accounts,
       super(ApiClient(Dio()));

  final List<MoneyAccount> _accounts;
  final List<PresaleLot> lots;

  /// Thân `POST /orders/from-units` đã gửi (thêm vào đơn đang mở).
  final appends = <Map<String, Object?>>[];

  /// Báo giá đã lưu.
  final quotes = <Map<String, Object?>>[];

  /// Lỗi ném ra ở lần thêm kế tiếp; null = thêm được.
  Object? sellError;

  /// Cảnh báo giá trả kèm lần thêm kế tiếp.
  List<PriceWarning> sellWarnings = const [];

  @override
  Future<List<MoneyAccount>> orderMoneyAccounts() async => _accounts;

  @override
  Future<List<PresaleLot>> presaleLots() async => lots;

  @override
  Future<List<PriceWarning>> addToOrder(Map<String, Object?> body) async {
    appends.add(body);
    if (sellError case final e?) throw e;
    return sellWarnings;
  }

  @override
  Future<({String id, String no})> createQuote(
    Map<String, Object?> body,
  ) async {
    quotes.add(body);
    return (id: 'q1', no: 'BG-0001');
  }
}
