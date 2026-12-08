import 'package:flutter/material.dart';

import '../../../../core/error/app_exception.dart';
import '../../../../design/components/components.dart';

/// Màn "Gói ngành không có quy trình này" (Đợt 3b `04-QUY-TRINH.md` §3): mở
/// thẳng route của một quy trình mà gói ngành của công ty không khai (Đàn cơ,
/// Đàn điện, Việc lẻ). App biết trước qua `industry.catalogs.workflows`, hoặc
/// API trả 404 có envelope RFC 9457 ([isNoWorkflowError]).
class NoWorkflowPage extends StatelessWidget {
  const NoWorkflowPage({
    super.key,
    required this.title,
    this.stateKey = const ValueKey('no-workflow'),
    this.message = 'Gói ngành của công ty không có quy trình này.',
  });

  /// Tiêu đề màn (tên mục menu).
  final String title;

  /// Khoá của khối trống (test, kiểm live).
  final Key stateKey;

  final String message;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: OmniAppBar(title: title),
    body: OmniEmptyState(
      key: stateKey,
      title: 'Gói ngành không có quy trình này',
      message: message,
    ),
  );
}

/// 404 của API (có envelope, không phải route thiếu ở API cũ) khi đọc quy
/// trình = gói ngành không khai quy trình đó. 404 không envelope vẫn là lỗi.
bool isNoWorkflowError(Object? error) =>
    error is NotFoundException && !error.routeMissing;
