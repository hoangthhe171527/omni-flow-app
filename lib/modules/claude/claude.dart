/// Mặt công khai của module Kết nối Claude: tên route, cờ "dùng được không",
/// sheet duyệt đề xuất (mở từ thông báo) và dòng trạng thái cho Tài khoản.
library;

export 'application/mcp_providers.dart' show claudeAvailableProvider;
export 'domain/mcp_models.dart' show McpPermissions;
export 'presentation/claude_account_row.dart' show ClaudeAccountRow;
export 'presentation/mcp_proposal_sheet.dart' show showMcpProposalSheet;
export 'routes.dart';
