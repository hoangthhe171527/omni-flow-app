import '../../core/module/module_route.dart';
import '../../core/module/omni_module.dart';
import '../../security/guard/access_requirement.dart';
import 'domain/feedback_models.dart';
import 'presentation/feedback_detail_page.dart';
import 'presentation/feedback_list_page.dart';
import 'routes.dart';

/// Góp ý và báo lỗi (`omni-flow-docs/api/da-nganh/08-GOP-Y.md` §2).
///
/// Không có mục điều hướng riêng: khung ứng dụng đặt mục `feedback` vào ứng
/// dụng Hệ thống theo bản khai báo (`app_shell_layout.dart`), còn màn Tài
/// khoản luôn có lối "Góp ý và báo lỗi" + "Báo lỗi màn này" — vai không có
/// ứng dụng Hệ thống (Nhân viên thực thi) vẫn vào được (quyết định 4 + 5 của
/// artifact, 08/12/2026).
class FeedbackModule extends OmniModule {
  const FeedbackModule();

  static const list = FeedbackRoutes.list;
  static const detail = FeedbackRoutes.detail;

  @override
  String get id => 'feedback';

  @override
  String get title => 'Góp ý';

  @override
  List<String> get permissions => FeedbackPermissions.any;

  @override
  List<ModuleRoute> routes() => [
    ModuleRoute(
      path: FeedbackRoutes.listPath,
      name: list,
      rootNavigator: true,
      access: const AccessRequirement.any(FeedbackPermissions.any),
      builder: (_, _) => const FeedbackListPage(),
    ),
    ModuleRoute(
      path: '${FeedbackRoutes.listPath}/:id',
      name: detail,
      rootNavigator: true,
      access: const AccessRequirement.any(FeedbackPermissions.any),
      builder: (_, state) =>
          FeedbackDetailPage(id: state.pathParameters['id'] ?? ''),
    ),
  ];
}
