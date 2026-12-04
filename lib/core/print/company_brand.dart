import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'company_profile.dart';
import 'company_profile_api.dart';

export 'company_profile.dart';
export 'company_profile_api.dart'
    show CompanyProfileApi, companyProfileApiProvider;

/// Đầu phiếu in (treo D #49): thông tin công ty + logo đã tải. Dùng chung cho
/// mọi phiếu in của app (đơn hàng, phiếu điều chỉnh kho). Không bao giờ lỗi —
/// API cũ (404), mất mạng hay logo hỏng đều rơi về [CompanyBrand.none] / không
/// logo, phiếu in tên công ty + ô chữ cái như trước.
final companyBrandProvider = FutureProvider.autoDispose<CompanyBrand>((
  ref,
) async {
  final api = ref.watch(companyProfileApiProvider);
  final CompanyProfile profile;
  try {
    profile = await api.profile();
  } catch (_) {
    return CompanyBrand.none;
  }
  final url = profile.logoUrl;
  final logo = url == null ? null : await api.logo(url);
  return CompanyBrand(profile: profile, logo: logo);
});

/// Thông tin công ty chậm quá thì in luôn bằng tên + chữ cái.
const companyBrandWait = Duration(seconds: 10);

/// Đọc đầu phiếu một lần cho màn in: giữ provider sống tới khi tải xong,
/// quá [companyBrandWait] hoặc lỗi thì trả [CompanyBrand.none].
Future<CompanyBrand> readCompanyBrand(WidgetRef ref) async {
  final keep = ref.listenManual(companyBrandProvider, (_, _) {});
  try {
    return await ref
        .read(companyBrandProvider.future)
        .timeout(companyBrandWait, onTimeout: () => CompanyBrand.none);
  } catch (_) {
    return CompanyBrand.none;
  } finally {
    keep.close();
  }
}
