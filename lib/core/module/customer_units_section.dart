import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Phần "Đàn đã mua" của hồ sơ khách do module Bảo hành cắm vào (cùng cách với
/// `CustomerOpportunitiesSection`: bảo hành đã import khách hàng).
class CustomerUnitsSection {
  const CustomerUnitsSection({
    required this.label,
    required this.visible,
    required this.count,
    required this.body,
    required this.invalidate,
  });

  final String Function() label;

  /// Gọi trong `build`; mọi thứ khác chỉ được gọi khi đây là true.
  final bool Function(WidgetRef ref) visible;

  /// Số cây đã giao; null khi chưa tải xong hoặc lỗi. Gọi trong `build`.
  final int? Function(WidgetRef ref, String customerId) count;
  final Widget Function(String customerId) body;
  final void Function(ProviderContainer container, String customerId)
  invalidate;
}

/// null = không module nào đóng góp.
final customerUnitsSectionProvider = Provider<CustomerUnitsSection?>(
  (ref) => null,
);
