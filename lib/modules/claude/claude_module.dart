import '../../core/module/module_route.dart';
import '../../core/module/omni_module.dart';
import 'presentation/claude_connection_page.dart';
import 'routes.dart';

/// Kết nối Claude trên app (MCP Đợt 4, artifact "Kết nối Claude" § 7 đã
/// duyệt 09/12/2026): báo đề xuất, duyệt một chạm, một dòng trạng thái ở Tài
/// khoản. Không có cài đặt quản trị trên app — khoá, giới hạn cho AI, nhật ký,
/// tắt khẩn cấp mở trên web.
///
/// Màn trạng thái không khoá theo quyền `mcp.*`: người chỉ có quyền tuyến
/// (được báo đề xuất) vẫn mở được danh sách chờ duyệt từ thông báo khoá.
class ClaudeModule extends OmniModule {
  const ClaudeModule();

  @override
  String get id => 'claude';

  @override
  String get title => 'Kết nối Claude';

  @override
  List<ModuleRoute> routes() => [
    ModuleRoute(
      path: ClaudeRoutes.connectionPath,
      name: ClaudeRoutes.connection,
      rootNavigator: true,
      builder: (_, state) => ClaudeConnectionPage(
        openProposalId: state.uri.queryParameters[ClaudeRoutes.proposalQuery],
      ),
    ),
  ];
}
