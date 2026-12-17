import 'package:flutter/foundation.dart';

import '../../../core/utils/json.dart';

/// Loại khách (`price_tier`): Đại lý mua giá sỉ; chưa đặt thì tính như khách lẻ.
enum PriceTierOfCustomer {
  dealer('dealer', 'Đại lý'),
  retail('retail', 'Khách lẻ'),
  ctv('ctv', 'GV-CTV');

  const PriceTierOfCustomer(this.wire, this.label);
  final String wire;
  final String label;

  static PriceTierOfCustomer? parse(Object? raw) =>
      values.where((t) => t.wire == raw).firstOrNull;
}

/// Hạng của khách (`tier{}`, Bản Chính đợt 4): tự xếp theo doanh số 12 tháng
/// mỗi đêm, hoặc người duyệt xếp tay.
@immutable
class CustomerTier {
  const CustomerTier({
    required this.code,
    required this.name,
    this.manual = false,
    this.autoName = '',
    this.nextName,
    this.nextAmount,
  });

  static CustomerTier? maybe(Object? raw) {
    if (raw is! Map) return null;
    final j = raw.cast<String, dynamic>();
    final code = j.str('code');
    if (code == null) return null;
    return CustomerTier(
      code: code,
      name: j.strOr('name', code),
      manual: j.flag('manual'),
      autoName: j.strOr('auto_name', ''),
      nextName: j.str('next_name'),
      nextAmount: j.dbl('next_amount')?.round(),
    );
  }

  final String code;
  final String name;
  final bool manual;
  final String autoName;

  /// Hạng kế trên và số tiền còn thiếu; null = đã ở hạng cao nhất.
  final String? nextName;
  final int? nextAmount;
}
