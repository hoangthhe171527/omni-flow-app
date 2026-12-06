/// Tên và đường dẫn màn Nhập khẩu. Tên route là khoá branch trong router và
/// được chép chuỗi ở `appItemSpecs` (app_shell_layout.dart).
abstract final class ImportRoutes {
  /// Theo dõi lô (docs/nhap-khau NK-2b). `?lot=` mở sẵn chi tiết lô đó.
  static const track = 'import.track';
  static const trackPath = '/import/track';

  /// Chi tiết lô (màn đẩy, artifact NK 05/12/2026) — con của Theo dõi lô.
  static const lot = 'import.lot';
  static const lotPath = ':lotId';

  /// Thanh toán lô (NK-B): danh sách khoản + khay sửa — con của Chi tiết lô.
  static const pay = 'import.lot.pay';
  static const payPath = 'pay';
}
