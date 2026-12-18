import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/module/module_registry.dart';
import '../../core/module/module_route.dart';
import '../../core/nav/screen_menu.dart';
import '../../security/session/session_controller.dart';
import 'app_manifest.dart';
import 'app_rail.dart';
import 'app_shell_layout.dart';
import 'app_visuals.dart';
import 'recent_screens.dart';

/// Cây màn cho Góp ý = đúng menu ứng dụng người dùng đang thấy (cùng luật web
/// `screen-tree.ts`): dựng bằng [buildAppShellLayout] + [railEntriesOf] (hàm
/// của ngăn chức năng, không danh sách màn thứ hai), CHỈ giữ mục mà bản khai
/// báo `GET /apps` xếp vào ứng dụng đó — API kiểm `screen.app`/`screen.item`
/// theo bản khai báo; mục app đi trước API (rơi về Bàn làm việc) gửi lên sẽ
/// bị 422. Ứng dụng không còn mục nào thì bỏ.
///
/// Bảng route → mục: [ShellItem.entry] mang tên route gốc của mục, đường dẫn
/// lấy từ [ModuleRoute.path] của route đó ([routes]); mục chỉ có trên web
/// không có đường dẫn.
List<ScreenMenuApp> buildScreenMenuApps({
  required AppManifest manifest,
  required AppShellLayout layout,
  required Map<String, ModuleRoute> routes,
}) {
  final declared = <String, Set<String>>{
    if (manifest.homeEnabled) homeAppKey: manifest.home.toSet(),
    for (final a in manifest.apps)
      if (a.enabled) a.key: {for (final i in a.items) i.key},
  };
  final out = <ScreenMenuApp>[];
  for (final app in layout.entries) {
    final keys = declared[app.key] ?? const <String>{};
    final sections = <ScreenMenuSection>[];
    // Gom như ngăn một cột: ô lẻ không thuộc nhóm nào dồn vào thẻ không tiêu
    // đề đứng trước (`_sectionsOf` của ngăn chức năng).
    for (final e in railEntriesOf(app)) {
      final title = e.heading;
      // Mục thẻ (Bản Chính đợt 6D) đứng ngay sau mục chủ, như một màn riêng
      // (web `shellTabsOf` trong `screen-tree.ts`).
      final items = [
        for (final i in e.items.expand(
          (i) => [i, ...app.tabsOf(i.entry.routeName)],
        ))
          if (keys.contains(i.key))
            ScreenMenuItem(
              app: app.key,
              key: i.key,
              label: i.entry.label,
              to: i.isWeb ? null : _pathOf(routes[i.entry.routeName]),
              section: title,
            ),
      ];
      if (items.isEmpty) continue;
      if (title == null &&
          !e.divider &&
          sections.isNotEmpty &&
          sections.last.label == null) {
        sections.last.items.addAll(items);
        continue;
      }
      sections.add(ScreenMenuSection(key: e.key, label: title, items: items));
    }
    if (sections.isEmpty) continue;
    out.add(ScreenMenuApp(key: app.key, name: app.name, sections: sections));
  }
  return out;
}

/// Đường dẫn khớp được theo tiền tố: route có tham số (`:id`) không bao giờ là
/// tiền tố của đường dẫn thật nên bỏ.
String? _pathOf(ModuleRoute? route) {
  final p = route?.path;
  if (p == null || p.isEmpty || p.contains(':')) return null;
  return p;
}

/// Bản sao route làm gốc thanh dưới mang tiền tố [appTabPathPrefix]: bỏ đi để
/// khớp với đường dẫn gốc của mục.
String canonicalScreenPath(String path) {
  if (path == appTabPathPrefix) return '/';
  if (path.startsWith('$appTabPathPrefix/')) {
    return path.substring(appTabPathPrefix.length);
  }
  return path;
}

/// "Gần đây" của ngăn chức năng → khoá mục trong cây (bỏ màn không còn).
List<ScreenMenuRef> screenMenuRecents({
  required List<ScreenMenuApp> apps,
  required AppShellLayout layout,
  required List<RecentScreen> recents,
  int limit = recentShown,
}) {
  final out = <ScreenMenuRef>[];
  for (final r in recents) {
    if (out.length >= limit) break;
    final shell = layout.byKey(r.app);
    final app = apps.where((a) => a.key == r.app).firstOrNull;
    if (shell == null || app == null) continue;
    final keys = {for (final i in app.items) i.key};
    for (final i in shell.all) {
      if (i.entry.routeName == r.route && keys.contains(i.key)) {
        out.add((app: r.app, item: i.key));
        break;
      }
    }
  }
  return out;
}

/// Cây màn của phiên — cắm vào [screenMenuProvider] ở gốc (`bootstrap.dart`).
/// Dựng từ bản khai báo kể cả khi cờ `app_shell` của công ty đang tắt khung.
final appScreenMenuProvider = Provider<ScreenMenu>((ref) {
  final async = ref.watch(appManifestProvider);
  void retry() => ref.invalidate(appManifestProvider);
  final manifest = async.valueOrNull;
  if (manifest == null) {
    return ScreenMenu(
      status: async.isLoading
          ? ScreenMenuStatus.loading
          : async.hasError
          ? ScreenMenuStatus.error
          : ScreenMenuStatus.ready,
      retry: retry,
    );
  }
  final session = ref.watch(sessionProvider);
  final routes = {for (final r in ref.watch(moduleRoutesProvider)) r.name: r};
  final layout = buildAppShellLayout(
    manifest: manifest,
    declared: ref.watch(declaredNavEntriesProvider),
    visible: ref.watch(visibleNavEntriesProvider),
    routes: routes,
    allowed: (route) => route.access.isSatisfiedBy(session.policy),
    supports: session.apiSupports,
  );
  final apps = buildScreenMenuApps(
    manifest: manifest,
    layout: layout,
    routes: routes,
  );
  return ScreenMenu(
    apps: apps,
    recent: screenMenuRecents(
      apps: apps,
      layout: layout,
      recents: ref.watch(recentScreensProvider),
    ),
    appIcon: (key, size) => AppSolidIcon(appKey: key, size: size),
    canonicalPath: canonicalScreenPath,
    retry: retry,
  );
});
