/// Cỡ chữ của phiếu in PDF (A5, đơn vị point của gói `pdf`).
///
/// Giấy đọc ở khoảng cách tay cầm, không theo cỡ chữ hệ thống, nên thang này
/// tách khỏi `OmniType` (đơn vị dp của màn hình). Chỉ là số: `pw.TextStyle`
/// không nhận `TextStyle` của Flutter.
abstract final class OmniPrintType {
  /// Tiêu đề phiếu ("PHIẾU ĐƠN HÀNG").
  static const double title = 13;

  /// Số tiền dòng "Còn lại" / tổng cuối bảng.
  static const double total = 11;

  /// Dải tiêu đề mục (chữ trắng trên nền đậm).
  static const double heading = 12;

  /// Tên công ty ở đầu phiếu.
  static const double company = 10;

  /// Giá trị thông tin khách.
  static const double value = 9;

  /// Ô bảng hàng, tên người ký.
  static const double cell = 8.5;

  /// Nhãn, ngày, mã đơn.
  static const double label = 8;

  /// Đầu cột bảng, dòng chi tiết dưới tên hàng.
  static const double detail = 7.5;

  /// Chú thích nhỏ nhất: số trang, địa chỉ, "(ký, ghi rõ họ tên)".
  static const double note = 7;
}
