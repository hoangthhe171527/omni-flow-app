import 'dart:typed_data';

import '../../../core/utils/json.dart';

/// Thông tin công ty in trên phiếu (treo D #49): `GET /tenant/profile`. Nhập
/// trên web (Cài đặt › Công ty); app chỉ đọc để in. Mọi trường có thể trống.
class CompanyProfile {
  const CompanyProfile({
    this.name,
    this.address,
    this.phone,
    this.email,
    this.taxCode,
    this.logoUrl,
  });

  factory CompanyProfile.fromJson(Map<String, dynamic> j) => CompanyProfile(
    name: j.str('name'),
    address: j.str('address'),
    phone: j.str('phone'),
    email: j.str('email'),
    taxCode: j.str('tax_code'),
    logoUrl: j.str('logo_url'),
  );

  final String? name;
  final String? address;
  final String? phone;
  final String? email;
  final String? taxCode;
  final String? logoUrl;

  /// Dòng phụ dưới tên công ty: `địa chỉ · SĐT … · MST …` (bỏ phần trống).
  String? get slipLine {
    final parts = [
      ?address,
      if (phone case final p?) 'SĐT $p',
      if (taxCode case final t?) 'MST $t',
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }
}

/// Đầu phiếu đã tải: hồ sơ công ty (null = API cũ / lỗi) + byte logo (null =
/// chưa có logo hoặc tải hỏng → phiếu in ô chữ cái như cũ).
class CompanyBrand {
  const CompanyBrand({this.profile, this.logo});

  static const none = CompanyBrand();

  final CompanyProfile? profile;
  final Uint8List? logo;
}
