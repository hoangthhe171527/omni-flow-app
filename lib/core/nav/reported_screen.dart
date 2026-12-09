import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Màn người dùng đang xem ngay trước khi mở Tài khoản — để "Báo lỗi màn
/// này" (Góp ý và báo lỗi, `08-GOP-Y.md` §4) điền sẵn đúng màn chứ không phải
/// chính màn Tài khoản.
///
/// Nút tài khoản (avatar trên thanh trên) ghi lại lúc bấm; module Góp ý đọc.
/// Nằm ở `core` vì người ghi (settings) và người đọc (feedback) là hai module.
class ReportedScreen {
  const ReportedScreen({required this.label, required this.url, this.title});

  /// "Kho › Nhận hàng" — tên ứng dụng / module › tiêu đề thanh trên. Là nhãn
  /// lưu khi màn không thuộc menu (phiếu kiểu cũ).
  final String label;

  /// Đường dẫn của router lúc đó (`/kho/lots/…`).
  final String url;

  /// Tiêu đề thanh trên — mã bản ghi khi đang xem một bản ghi ("NK2611-07").
  final String? title;

  /// Ghép nhãn từ [section] (tên module) và [title] (tiêu đề thanh trên);
  /// trùng nhau hoặc thiếu một bên thì chỉ một phần.
  static String labelOf({String? section, String? title, required String url}) {
    final s = section?.trim() ?? '';
    final t = title?.trim() ?? '';
    if (s.isNotEmpty && t.isNotEmpty && s != t) return '$s › $t';
    if (t.isNotEmpty) return t;
    if (s.isNotEmpty) return s;
    return url;
  }
}

final reportedScreenProvider = StateProvider<ReportedScreen?>((_) => null);
