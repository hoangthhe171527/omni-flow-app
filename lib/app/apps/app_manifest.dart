import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/domain/industry_vocabulary.dart';
import '../../core/network/api_client.dart';
import '../../core/network/feature_disabled.dart';
import '../../security/session/session.dart';
import '../../security/session/session_controller.dart';

/// Tên khả năng API của bản khai báo ứng dụng (`GET /api/v1/apps`). API cũ
/// không có → app chạy như trước khi có khung ứng dụng.
const appsManifestCapability = 'apps.manifest';

/// Cờ tính năng bật khung ứng dụng cho một công ty (`tenant_features.php`).
const appShellFeature = 'app_shell';

/// Một mục trong ứng dụng của bản khai báo: chỉ là KHOÁ — app tự ánh xạ khoá
/// sang màn của mình (`app_shell_layout.dart`), khoá lạ thì bỏ qua.
class ManifestItem {
  const ManifestItem(this.key, {this.group, this.label});

  final String key;

  /// Nhãn mục theo Gói ngành (Đợt 2) — API chỉ gửi khi gói đổi nhãn mục này
  /// (gói `piano` không đổi mục nào). null = nhãn của app như cũ.
  final String? label;

  /// `reports` = mục báo cáo (vẽ dưới nhãn nhỏ trong "Thêm"); `settings` = cài
  /// đặt của ứng dụng — chỉ làm trên web (đề xuất bố cục 24/11), app bỏ qua.
  final String? group;

  bool get isReport => group == 'reports';

  bool get isSettings => group == 'settings';
}

class ManifestSection {
  const ManifestSection({
    required this.id,
    required this.label,
    required this.keys,
    this.catchReports = false,
  });

  final String id;
  final String label;
  final List<String> keys;
  final bool catchReports;
}

class ManifestApp {
  const ManifestApp({
    required this.key,
    required this.name,
    required this.order,
    required this.enabled,
    required this.items,
    this.sections,
  });

  final String key;
  final String name;
  final int order;

  /// Công ty bật ứng dụng này (cờ `app_*`).
  final bool enabled;
  final List<ManifestItem> items;

  /// Nhóm menu từ API (`sections`); `null` = API cũ chưa gửi, `[]` = phẳng.
  final List<ManifestSection>? sections;
}

/// Bản khai báo ứng dụng (`omni-flow-api` `AppManifest::forFeatures`):
/// `{shell, home: [keys], apps: [{key, name, order, enabled, items}]}`.
class AppManifest {
  const AppManifest({
    required this.shell,
    this.homeEnabled = true,
    this.home = const [],
    this.apps = const [],
    this.hiddenItems = const {},
    this.vocabulary = IndustryVocabulary.piano,
    this.tenantId,
  });

  /// Từ vựng ngành (`industry`, Gói ngành Đợt 1). API cũ không gửi → `piano`.
  final IndustryVocabulary vocabulary;

  /// Công ty của lượt tải (app tự ghi, không có trong JSON) — để từ vựng của
  /// công ty cũ không dùng cho công ty mới trong lúc bản khai báo tải lại.
  final String? tenantId;

  /// Vai trò của người dùng có cho dùng Bàn làm việc không (`home_enabled`). Không cho thì ô
  /// Bàn làm việc không hiện, kể cả mục chưa được xếp chỗ.
  final bool homeEnabled;

  factory AppManifest.fromJson(Map<String, dynamic> json, {String? tenantId}) {
    List<Map<String, dynamic>> maps(Object? v) => v is List
        ? [
            for (final e in v)
              if (e is Map) e.cast<String, dynamic>(),
          ]
        : const [];

    return AppManifest(
      tenantId: tenantId,
      vocabulary: IndustryVocabulary.fromJson(json['industry']),
      shell: json['shell'] == true,
      // API cũ không có khoá này: coi như được dùng Bàn làm việc.
      homeEnabled: json['home_enabled'] != false,
      home: [
        for (final k
            in (json['home'] is List ? json['home'] as List : const []))
          if (k is String) k,
      ],
      hiddenItems: {
        for (final k
            in (json['hidden_items'] is List
                ? json['hidden_items'] as List
                : const []))
          if (k is String && k.trim().isNotEmpty) k,
      },
      apps: [
        for (final (i, a) in maps(json['apps']).indexed)
          if (a['key'] is String)
            ManifestApp(
              key: a['key'] as String,
              name: a['name'] is String ? a['name'] as String : '',
              order: a['order'] is num ? (a['order'] as num).toInt() : i,
              enabled: a['enabled'] != false,
              sections: a['sections'] is List
                  ? [
                      for (final s in maps(a['sections']))
                        if (s['id'] is String && (s['id'] as String).isNotEmpty)
                          ManifestSection(
                            id: s['id'] as String,
                            label: s['label'] is String
                                ? s['label'] as String
                                : s['id'] as String,
                            keys: [
                              for (final k
                                  in (s['keys'] is List
                                      ? s['keys'] as List
                                      : const []))
                                if (k is String) k,
                            ],
                            catchReports: s['catch_reports'] == true,
                          ),
                    ]
                  : null,
              items: [
                for (final item in maps(a['items']))
                  if (item['key'] is String)
                    ManifestItem(
                      item['key'] as String,
                      group: item['group'] is String
                          ? item['group'] as String
                          : null,
                      label:
                          item['label'] is String &&
                              (item['label'] as String).trim().isNotEmpty
                          ? item['label'] as String
                          : null,
                    ),
              ],
            ),
      ],
    );
  }

  final bool shell;
  final List<String> home;
  final List<ManifestApp> apps;
  /// Mục người này không được thấy (gói ngành bỏ + bảng xưởng của đội khác).
  final Set<String> hiddenItems;
}

/// Phiên có thể dùng khung ứng dụng không — biết ngay từ `/auth/context`, không
/// chờ mạng: cờ `app_shell` BẬT (khoá thiếu = tắt, ngược với cờ module) và API
/// có [appsManifestCapability]. Sai thì app y như cũ.
bool sessionWantsAppShell(Session s) =>
    s.isAuthenticated &&
    s.features[appShellFeature] == true &&
    s.apiSupports(appsManifestCapability);

/// Bản khai báo của công ty đang chọn. `null` = không dùng khung ứng dụng
/// (cờ tắt, API cũ, hoặc tải lỗi — lỗi thì app chạy như cũ chứ không chặn).
final appManifestProvider = FutureProvider<AppManifest?>((ref) async {
  // Tải lại khi đổi công ty / cờ / bản API hoặc khi quyền/đội vừa được làm mới.
  final (wants, tenantId) = ref.watch(
    sessionProvider.select((s) => (sessionWantsAppShell(s), s.tenant?.id)),
  );
  ref.watch(authzRevisionProvider);
  if (!wants) return null;
  try {
    final response = await ref.watch(apiClientProvider).get('/apps');
    return AppManifest.fromJson(response.object, tenantId: tenantId);
  } on Object {
    return null;
  }
});

/// Từ vựng ngành của công ty đang chọn. Không có bản khai báo (cờ tắt, API cũ,
/// tải lỗi, đăng xuất) hoặc bản khai báo còn của công ty trước (đang tải lại
/// sau khi đổi công ty) → [IndustryVocabulary.piano].
final industryVocabularyProvider = Provider<IndustryVocabulary>((ref) {
  final tenantId = ref.watch(sessionProvider.select((s) => s.tenant?.id));
  final manifest = ref.watch(appManifestProvider).valueOrNull;
  if (tenantId == null || manifest == null) return IndustryVocabulary.piano;
  if (manifest.tenantId != null && manifest.tenantId != tenantId) {
    return IndustryVocabulary.piano;
  }
  return manifest.vocabulary;
});

/// Giữ [Vocab.current] (chuỗi giao diện không có `ref`) theo
/// [industryVocabularyProvider]. Gọi một lần ở gốc app; từ vựng đổi thì dựng
/// lại mọi màn đang mở để chữ mới hiện ngay, kể cả màn đã đẩy lên trên khung.
ProviderSubscription<IndustryVocabulary> listenIndustryVocabulary(
  WidgetRef ref,
) => ref.listenManual<IndustryVocabulary>(industryVocabularyProvider, (
  previous,
  next,
) {
  if (next == Vocab.current) return;
  Vocab.current = next;
  if (previous != null) _rebuildAllElements();
}, fireImmediately: true);

void _rebuildAllElements() {
  final binding = WidgetsBinding.instance;
  if (binding.schedulerPhase == SchedulerPhase.persistentCallbacks) {
    // Đang dựng khung hình: đánh dấu sau khung này.
    binding.addPostFrameCallback((_) => _rebuildAllElements());
    return;
  }
  void mark(Element e) {
    e.markNeedsBuild();
    e.visitChildren(mark);
  }

  binding.rootElement?.visitChildren(mark);
}
