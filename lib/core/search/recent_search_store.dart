import 'dart:convert';

import 'package:flutter/widgets.dart';

import '../storage/preferences_store.dart';
import '../storage/storage_keys.dart';

/// Một mục "Tìm gần đây": thứ người dùng đã MỞ từ kết quả tìm (không lưu chữ
/// đã gõ — câu chốt 3, duyệt 01/12/2026). Đủ để vẽ lại ô và mở lại mục.
@immutable
class RecentSearchEntry {
  const RecentSearchEntry({
    required this.id,
    required this.title,
    this.subtitle,
    this.avatarUrl,
  });

  factory RecentSearchEntry.fromJson(Map<String, dynamic> json) =>
      RecentSearchEntry(
        id: json['id'] as String,
        title: json['title'] as String? ?? '',
        subtitle: json['subtitle'] as String?,
        avatarUrl: json['avatar'] as String?,
      );

  final String id;
  final String title;
  final String? subtitle;
  final String? avatarUrl;

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    if (subtitle != null) 'subtitle': subtitle,
    if (avatarUrl != null) 'avatar': avatarUrl,
  };

  @override
  bool operator ==(Object other) =>
      other is RecentSearchEntry &&
      other.id == id &&
      other.title == title &&
      other.subtitle == subtitle &&
      other.avatarUrl == avatarUrl;

  @override
  int get hashCode => Object.hash(id, title, subtitle, avatarUrl);
}

/// "Tìm gần đây" của từng màn: tối đa [max] mục, mới nhất trước, lưu THEO MÁY
/// với khoá `search.recent.<công ty>.<người>.<màn>`; xoá hết khi đăng xuất
/// (`SessionController` gỡ theo tiền tố [StorageKeys.searchRecent]).
///
/// Không có [PreferencesStore] (bài kiểm, màn lẻ) thì giữ trong bộ nhớ.
class RecentSearchStore extends ChangeNotifier {
  RecentSearchStore({PreferencesStore? prefs, this.scope = 'local'})
    : _prefs = prefs;

  /// Bản trong bộ nhớ, không lưu xuống máy.
  RecentSearchStore.memory() : _prefs = null, scope = 'local';

  static const int max = 8;

  final PreferencesStore? _prefs;

  /// `<id công ty>.<id người dùng>` — người khác trên cùng máy không thấy.
  final String scope;

  final Map<String, List<RecentSearchEntry>> _memory = {};

  String keyFor(String screen) => '${StorageKeys.searchRecent}.$scope.$screen';

  List<RecentSearchEntry> list(String screen) {
    final cached = _memory[screen];
    if (cached != null) return List.unmodifiable(cached);
    final raw = _prefs?.getString(keyFor(screen));
    var entries = <RecentSearchEntry>[];
    if (raw != null && raw.isNotEmpty) {
      try {
        entries = [
          for (final e in jsonDecode(raw) as List)
            RecentSearchEntry.fromJson((e as Map).cast<String, dynamic>()),
        ];
      } on Object {
        entries = []; // Bản lưu hỏng: coi như chưa có, lần ghi sau đè lên.
      }
    }
    _memory[screen] = entries.take(max).toList();
    return List.unmodifiable(_memory[screen]!);
  }

  /// Đưa [entry] lên đầu (trùng id thì dời lên, không thêm bản thứ hai).
  Future<void> add(String screen, RecentSearchEntry entry) async {
    final next = [entry, ...list(screen).where((e) => e.id != entry.id)];
    await _save(screen, next.take(max).toList());
  }

  Future<void> remove(String screen, String id) =>
      _save(screen, list(screen).where((e) => e.id != id).toList());

  Future<void> clear(String screen) => _save(screen, const []);

  Future<void> _save(String screen, List<RecentSearchEntry> entries) async {
    _memory[screen] = entries;
    notifyListeners();
    await _prefs?.setString(
      keyFor(screen),
      entries.isEmpty
          ? null
          : jsonEncode([for (final e in entries) e.toJson()]),
    );
  }
}

/// Cắm [RecentSearchStore] của phiên đang đăng nhập một lần ở gốc app; ô tìm
/// của mọi màn đọc từ đây. Không cắm (bài kiểm một màn lẻ) thì mỗi màn dùng
/// một kho trong bộ nhớ.
class RecentSearchScope extends InheritedWidget {
  const RecentSearchScope({
    super.key,
    required this.store,
    required super.child,
  });

  final RecentSearchStore store;

  static RecentSearchStore? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<RecentSearchScope>()?.store;

  @override
  bool updateShouldNotify(RecentSearchScope oldWidget) =>
      store != oldWidget.store;
}
