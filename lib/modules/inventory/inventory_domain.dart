/// Mặt tiền KHÔNG giao diện của module Kho: kiểu dữ liệu lô/NCC/tệp và
/// provider Kho.
///
/// Lớp `domain/`, `data/`, `application/` của Nhập khẩu mượn Kho qua đây thay
/// vì `inventory.dart` — barrel kia kéo theo cả widget, còn lớp không giao
/// diện thì không được phụ thuộc widget. Đổi cấu trúc `domain/`,
/// `application/` của Kho chỉ cần sửa file này.
library;

export 'application/kho_providers.dart';
export 'domain/kho_files.dart';
export 'domain/kho_lot_models.dart';
export 'domain/kho_models.dart';
export 'domain/kho_suppliers.dart';
