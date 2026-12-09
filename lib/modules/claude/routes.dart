/// Tên route của module Kết nối Claude. Không import gì, để tầng app (mở từ
/// thông báo) và Tài khoản mở màn mà không kéo theo presentation.
library;

abstract final class ClaudeRoutes {
  static const connection = 'claude.connection';

  static const connectionPath = '/claude';

  /// Query mở sẵn sheet duyệt một đề xuất trên màn trạng thái.
  static const proposalQuery = 'de_xuat';
}
