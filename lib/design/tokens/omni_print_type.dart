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

  // ---- Khổ A4 (phiếu điều chỉnh kho, theo web `AdjustPrintDialog`: trang
  // 794 px ≈ 595 pt, nên 1 px web = 0,75 pt).

  /// Tiêu đề phiếu A4 ("BIÊN BẢN THANH LÝ HÀNG HOÁ") — web 20 px.
  static const double a4Title = 15;

  /// Tên công ty đầu phiếu A4 — web 16 px.
  static const double a4Company = 12;

  /// Chữ thân phiếu A4: thông tin, ô bảng, tên người ký — web 14 px.
  static const double a4Body = 10.5;

  /// Địa chỉ công ty, dòng ngày · số — web 13 px.
  static const double a4Muted = 9.5;

  /// "(Ký, ghi rõ họ tên)", số trang — web 12 px.
  static const double a4Note = 9;
}
