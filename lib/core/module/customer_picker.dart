import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Khách chọn từ danh sách khách Bán hàng (14/12/2026: khách của việc không gõ
/// tay). `id` rỗng = người dùng chọn "Không chọn khách".
class PickedCustomer {
  const PickedCustomer({required this.id, required this.name});

  final String id;
  final String name;

  bool get cleared => id.isEmpty;
}

/// Mở ô chọn khách (tìm / chọn / tạo mới). null = người dùng đóng, không đổi.
typedef CustomerPicker =
    Future<PickedCustomer?> Function(
      BuildContext context, {
      String? selectedId,
    });

/// Ô chọn khách cho module không được import `customers` (Việc: `customers`
/// đã import `tasks`, import ngược sẽ đóng vòng). Tầng app cắm bản của
/// `customers` vào đây; null = chỉ đọc.
final customerPickerProvider = Provider<CustomerPicker?>((ref) => null);
