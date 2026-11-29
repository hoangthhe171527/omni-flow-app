/// Tên và đường dẫn màn Nhập khẩu. Tên route là khoá branch trong router và
/// được chép chuỗi ở `appItemSpecs` (app_shell_layout.dart).
abstract final class ImportRoutes {
  /// Theo dõi lô (docs/nhap-khau NK-2b). `?lot=` mở sẵn khay lô đó.
  static const track = 'import.track';
  static const trackPath = '/import/track';
}
