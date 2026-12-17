/// Tên và đường dẫn route của Bảo hành — file hằng số, không import gì (Đơn
/// hàng, Khách hàng và chuông mở yêu cầu qua tên này).
abstract final class WarrantyRoutes {
  static const list = 'sales.warranty';
  static const listPath = '/sales/warranty';

  static const claim = 'sales.warranty.claim';
  static const claimPath = '/sales/warranty/claims/:claimId';
}
