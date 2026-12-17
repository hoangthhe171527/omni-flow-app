/// Tên và đường dẫn route của Báo giá — file hằng số, không import gì (Kho và
/// Cơ hội mở báo giá qua tên này).
abstract final class QuotesRoutes {
  static const list = 'quotes.list';
  static const listPath = '/quotes';

  static const detail = 'quotes.detail';
  static const detailPath = '/quotes/:quoteId';
}
