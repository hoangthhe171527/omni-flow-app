import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/error/app_exception.dart';
import '../../../security/session/session_controller.dart';
import '../data/mcp_api.dart';
import '../domain/mcp_models.dart';

/// Dòng "Kết nối Claude" ở Tài khoản: người có `mcp.use` hoặc `mcp.manage`.
///
/// API chưa khai `api_capabilities` riêng cho MCP (PR API #297 không thêm):
/// API cũ không có `/mcp/ket-noi` → [mcpStatusProvider] trả null và dòng ẩn.
/// Người chỉ có quyền tuyến (không `mcp.*`) vẫn duyệt được qua chuông / đẩy.
final claudeAvailableProvider = Provider<bool>((ref) {
  final s = ref.watch(sessionProvider);
  return s.isAuthenticated && s.policy.canAny(McpPermissions.any);
});

/// Đồng hồ của màn duyệt (test ghi đè để kiểm hết hạn).
final mcpClockProvider = Provider<DateTime Function()>((_) => DateTime.now);

/// Trạng thái gộp: cờ công ty + khoá của tôi + đề xuất đang chờ. Null = API
/// chưa có tuyến (bản cũ) — ẩn dòng thay vì báo lỗi.
final mcpStatusProvider = FutureProvider.autoDispose<McpStatus?>((ref) async {
  final api = ref.watch(mcpApiProvider);
  final McpConnectionInfo info;
  try {
    info = await api.connection();
  } on NotFoundException catch (e) {
    if (e.routeMissing) return null;
    rethrow;
  }
  final keysFuture = info.mayUse || info.mayManage
      ? api.myKeys().catchError((Object _) => const <McpKey>[])
      : Future.value(const <McpKey>[]);
  final pendingFuture = api.proposals();
  final keys = await keysFuture;
  final pending = await pendingFuture;
  return McpStatus(
    info: info,
    keys: [
      for (final k in keys)
        if (k.active) k,
    ],
    pending: pending,
  );
});

final mcpProposalProvider = FutureProvider.autoDispose
    .family<McpProposal, String>(
      (ref, id) => ref.watch(mcpApiProvider).proposal(id),
    );

/// Duyệt / từ chối — màn chỉ đi qua đây (không gọi thẳng API).
class McpProposalActions {
  McpProposalActions(this._ref);

  final Ref _ref;

  Future<McpProposal> approve(String id) async {
    try {
      return await _ref.read(mcpApiProvider).approve(id);
    } finally {
      _refresh(id);
    }
  }

  Future<McpProposal> reject(String id, {String? reason}) async {
    try {
      return await _ref.read(mcpApiProvider).reject(id, reason: reason);
    } finally {
      _refresh(id);
    }
  }

  void _refresh(String id) {
    _ref.invalidate(mcpProposalProvider(id));
    _ref.invalidate(mcpStatusProvider);
  }
}

final mcpProposalActionsProvider = Provider<McpProposalActions>(
  McpProposalActions.new,
);
