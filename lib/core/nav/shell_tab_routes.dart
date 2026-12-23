import 'package:flutter/widgets.dart';

/// Tên bản sao route làm gốc thanh dưới (router dựng cho màn chưa là branch):
/// mở theo tên này thì màn nằm trong khung, có thanh tab / ngăn menu.
String appTabCloneName(String routeName) => 'apps.tab.$routeName';

/// Tên route mà khung ứng dụng đang mở sẵn ở thanh dưới hoặc sheet "Thêm".
///
/// Module không được import `app/`, nên màn của module hỏi qua đây để KHÔNG
/// vẽ thêm lối vào trùng trên header (rà soát 12/11/2026: Nhà cung cấp vừa là
/// tab vừa là nút trên header Hàng sắp về). Không có khung ứng dụng (cờ
/// `app_shell` tắt, thanh bên, bài kiểm một màn lẻ) → tập rỗng: màn giữ đủ lối
/// vào như cũ.
class ShellTabRoutes extends InheritedWidget {
  const ShellTabRoutes({
    super.key,
    required this.routes,
    this.pageTabs = const {},
    this.openTab,
    required super.child,
  });

  final Set<String> routes;

  /// Màn có thẻ (Bản Chính đợt 6D): route → các thẻ của nhóm nó (mục chủ đứng
  /// đầu). Màn không có ở đây = không thẻ.
  final Map<String, List<ShellPageTab>> pageTabs;

  /// Mở một thẻ (đổi màn trong khung ứng dụng, không đẩy thêm lớp).
  final void Function(String routeName)? openTab;

  /// Thẻ của màn [routeName] trong ứng dụng đang mở; rỗng = không thẻ.
  static List<ShellPageTab> tabsOf(BuildContext context, String routeName) =>
      context
          .dependOnInheritedWidgetOfExactType<ShellTabRoutes>()
          ?.pageTabs[routeName] ??
      const [];

  static void open(BuildContext context, String routeName) => context
      .getInheritedWidgetOfExactType<ShellTabRoutes>()
      ?.openTab
      ?.call(routeName);

  static Set<String> of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ShellTabRoutes>()?.routes ??
      const {};

  /// Màn [routeName] đã có lối vào ở thanh dưới / "Thêm" của ứng dụng đang mở.
  static bool reachable(BuildContext context, String routeName) =>
      of(context).contains(routeName);

  @override
  bool updateShouldNotify(ShellTabRoutes oldWidget) =>
      !_sameSet(routes, oldWidget.routes) ||
      !_sameTabs(pageTabs, oldWidget.pageTabs);

  static bool _sameTabs(
    Map<String, List<ShellPageTab>> a,
    Map<String, List<ShellPageTab>> b,
  ) {
    if (a.length != b.length) return false;
    for (final e in a.entries) {
      final o = b[e.key];
      if (o == null || o.length != e.value.length) return false;
      for (var i = 0; i < o.length; i++) {
        if (o[i] != e.value[i]) return false;
      }
    }
    return true;
  }

  static bool _sameSet(Set<String> a, Set<String> b) =>
      a.length == b.length && a.containsAll(b);
}

/// Một thẻ ở đầu màn có thẻ: route của màn + nhãn ngắn.
@immutable
class ShellPageTab {
  const ShellPageTab(this.routeName, this.label);

  final String routeName;
  final String label;

  @override
  bool operator ==(Object other) =>
      other is ShellPageTab &&
      other.routeName == routeName &&
      other.label == label;

  @override
  int get hashCode => Object.hash(routeName, label);
}
