import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/storage/preferences_store.dart';
import '../../core/storage/storage_keys.dart';
import '../../security/session/session_controller.dart';
import 'app_shell_layout.dart';

/// Một màn vừa mở trong khung ứng dụng: ứng dụng + tên route GỐC của mục.
typedef RecentScreen = ({String app, String route});

/// Số màn nhớ được; ngăn chức năng và sheet Chọn ứng dụng hiện tối đa
/// [recentShown] sau khi bỏ màn đang xem.
const recentCapacity = 5;
const recentShown = 3;

/// "Gần đây" của ngăn chức năng và sheet Chọn ứng dụng (duyệt 01/12/2026):
/// lưu TẠI MÁY, theo người dùng + công ty — không qua API. Màn mới nhất đứng
/// đầu, một màn chỉ một dòng, tối đa [recentCapacity].
class RecentScreens extends Notifier<List<RecentScreen>> {
  String? get _key {
    final s = ref.read(sessionProvider);
    final user = s.user?.id, tenant = s.tenant?.id;
    return user == null || tenant == null
        ? null
        : '${StorageKeys.recentScreens}.$user.$tenant';
  }

  PreferencesStore get _prefs => ref.read(preferencesStoreProvider);

  @override
  List<RecentScreen> build() {
    // Đổi người / công ty là đọc lại danh sách của người / công ty đó.
    ref.watch(sessionProvider.select((s) => (s.user?.id, s.tenant?.id)));
    final key = _key;
    if (key == null) return const [];
    try {
      final raw = _prefs.getString(key);
      if (raw == null) return const [];
      final list = jsonDecode(raw);
      if (list is! List) return const [];
      return [
        for (final e in list)
          if (e is List && e.length == 2 && e[0] is String && e[1] is String)
            (app: e[0] as String, route: e[1] as String),
      ].take(recentCapacity).toList();
    } on Object {
      // Kho hỏng hoặc test không giả lập kho: coi như chưa có gì.
      return const [];
    }
  }

  /// Ghi màn vừa mở lên đầu danh sách.
  Future<void> record(String app, String route) async {
    final entry = (app: app, route: route);
    if (state.isNotEmpty && state.first == entry) return;
    state = [
      entry,
      for (final e in state)
        if (e != entry) e,
    ].take(recentCapacity).toList();
    final key = _key;
    if (key == null) return;
    try {
      await _prefs.setString(
        key,
        jsonEncode([
          for (final e in state) [e.app, e.route],
        ]),
      );
    } on Object {
      // Không ghi được thì "Gần đây" chỉ sống tới khi đóng app.
    }
  }
}

final recentScreensProvider =
    NotifierProvider<RecentScreens, List<RecentScreen>>(RecentScreens.new);

/// Màn "Gần đây" còn mở được, bỏ màn đang xem: chỉ mục vẫn còn trong khung
/// của phiên (quyền / cờ có thể đã đổi từ lúc ghi), không mục web. Màn đang
/// xem bỏ theo route — cùng một màn mở từ hai ứng dụng vẫn là màn đang xem.
List<(ShellApp, ShellItem)> visibleRecents({
  required AppShellLayout layout,
  required List<RecentScreen> recents,
  required String? currentRoute,
  int limit = recentShown,
}) {
  final out = <(ShellApp, ShellItem)>[];
  for (final r in recents) {
    if (out.length >= limit) break;
    if (r.route == currentRoute) continue;
    final app = layout.byKey(r.app);
    if (app == null) continue;
    for (final item in app.all) {
      if (item.entry.routeName == r.route && !item.isWeb) {
        out.add((app, item));
        break;
      }
    }
  }
  return out;
}
