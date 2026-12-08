import 'package:flutter/foundation.dart';

/// Tên hệ điều hành đang chạy app ("iOS", "Android", "Web"…) — chỉ để ghi
/// vào dữ liệu gửi máy chủ (ngữ cảnh góp ý), không để phân nhánh giao diện:
/// module không được tự hỏi nền tảng (`platform_boundary_test.dart`).
String runtimePlatformLabel() {
  if (kIsWeb) return 'Web';
  return switch (defaultTargetPlatform) {
    TargetPlatform.iOS => 'iOS',
    TargetPlatform.android => 'Android',
    TargetPlatform.macOS => 'macOS',
    TargetPlatform.windows => 'Windows',
    TargetPlatform.linux => 'Linux',
    TargetPlatform.fuchsia => 'Fuchsia',
  };
}
