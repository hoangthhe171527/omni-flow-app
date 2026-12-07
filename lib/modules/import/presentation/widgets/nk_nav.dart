import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

/// Mở màn con theo ĐƯỜNG DẪN TƯƠNG ĐỐI với màn đang đứng (NK-3): cây Chi
/// tiết lô nằm cả dưới Theo dõi (`/import/track/:lotId`) lẫn Lô hàng
/// (`/import/lots/:lotId`, bản sao tab `/a/import/lots/:lotId`) — đẩy theo tên
/// route cố định thì luôn rơi về nhánh Theo dõi và thanh tab nhảy mục.
///
/// [context] phải là context của MÀN (không phải của khay / hộp thoại): đường
/// dẫn gốc đọc từ route của màn đó.
Future<T?> nkPushSub<T extends Object?>(
  BuildContext context,
  String sub, {
  Map<String, String> query = const {},
}) {
  final base = GoRouterState.of(context).matchedLocation;
  final path = base.endsWith('/') ? '$base$sub' : '$base/$sub';
  final uri = Uri(path: path, queryParameters: query.isEmpty ? null : query);
  return GoRouter.of(context).push<T>(uri.toString());
}
