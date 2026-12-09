import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Cây màn theo menu ứng dụng người dùng đang thấy — để Góp ý chọn màn ("chọn
/// màn theo menu", duyệt 09/12/2026).
///
/// Module không được import `app/`, nên tầng app dựng cây từ chính khung ứng
/// dụng (bản khai báo `GET /apps` + `railEntriesOf`, không danh sách màn thứ
/// hai) rồi cắm vào [screenMenuProvider] ở gốc. Không cắm (bài kiểm một màn
/// lẻ, cờ `app_shell` tắt) → cây rỗng: chỉ còn "Khác / không rõ màn".
class ScreenMenuItem {
  const ScreenMenuItem({
    required this.app,
    required this.key,
    required this.label,
    this.to,
    this.section,
  });

  /// Khoá ứng dụng (`home` = Bàn làm việc).
  final String app;

  /// Khoá mục của bản khai báo — đúng khoá API kiểm ở `screen.item`.
  final String key;

  /// Nhãn hiện tại trong menu (nhãn Gói ngành thắng nhãn app).
  final String label;

  /// Đường dẫn router của màn (`/kho/lots`); null = mục chỉ có trên web.
  final String? to;

  /// Tiêu đề nhóm menu chứa mục; null = nhóm không tiêu đề.
  final String? section;
}

class ScreenMenuSection {
  const ScreenMenuSection({required this.key, required this.items, this.label});

  final String key;
  final String? label;
  final List<ScreenMenuItem> items;
}

class ScreenMenuApp {
  const ScreenMenuApp({
    required this.key,
    required this.name,
    required this.sections,
  });

  final String key;
  final String name;
  final List<ScreenMenuSection> sections;

  List<ScreenMenuItem> get items => [for (final s in sections) ...s.items];
}

/// Trạng thái tải bản khai báo: đang tải, lỗi, hoặc đã có (không có bản khai
/// báo = có, rỗng).
enum ScreenMenuStatus { loading, error, ready }

/// Một màn vừa mở ("Gần đây" của ngăn chức năng).
typedef ScreenMenuRef = ({String app, String item});

class ScreenMenu {
  const ScreenMenu({
    this.apps = const [],
    this.status = ScreenMenuStatus.ready,
    this.recent = const [],
    this.appIcon,
    this.canonicalPath,
    this.retry,
  });

  final List<ScreenMenuApp> apps;
  final ScreenMenuStatus status;

  /// Màn vừa mở, mới nhất trước — chỉ màn còn trong [apps].
  final List<ScreenMenuRef> recent;

  /// Ô màu của ứng dụng (cùng ô của ngăn chức năng) cỡ [size]; null = không vẽ.
  final Widget Function(String appKey, double size)? appIcon;

  /// Đường dẫn router → đường dẫn gốc của màn (bỏ tiền tố bản sao tab).
  final String Function(String path)? canonicalPath;

  /// Tải lại bản khai báo (sau 422 màn không còn, hoặc tải lỗi).
  final VoidCallback? retry;

  ScreenMenuApp? app(String? key) {
    if (key == null) return null;
    for (final a in apps) {
      if (a.key == key) return a;
    }
    return null;
  }

  ScreenMenuItem? item(String? app, String? item) {
    if (item == null) return null;
    for (final i in this.app(app)?.items ?? const <ScreenMenuItem>[]) {
      if (i.key == item) return i;
    }
    return null;
  }
}

final screenMenuProvider = Provider<ScreenMenu>((_) => const ScreenMenu());
