import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/storage/preferences_store.dart';
import '../../../core/storage/storage_keys.dart';
import '../domain/chat_models.dart';
import '../domain/chat_stickers.dart';

class ChatRecentsState {
  const ChatRecentsState({this.emojis = const [], this.stickers = const []});

  /// Emoji vừa dùng, mới nhất trước.
  final List<String> emojis;

  /// Nhãn dán vừa gửi (khoá `meo/meo-05`), mới nhất trước.
  final List<String> stickers;
}

/// "Gần đây" của bảng emoji / nhãn dán, lưu theo máy. Emoji giữ 16 (một hàng
/// 8 + dự phòng), nhãn dán giữ 8 (thiết kế).
class ChatRecents extends StateNotifier<ChatRecentsState> {
  ChatRecents(this._prefs)
    : super(
        ChatRecentsState(
          emojis: _read(_prefs, StorageKeys.chatRecentEmoji),
          stickers: _read(
            _prefs,
            StorageKeys.chatRecentStickers,
          ).where((k) => ChatStickers.fromKey(k) != null).toList(),
        ),
      );

  final PreferencesStore _prefs;

  static const emojiLimit = 16;
  static const stickerLimit = 8;

  static List<String> _read(PreferencesStore prefs, String key) {
    final raw = prefs.getString(key) ?? '';
    return raw.split('\n').where((s) => s.isNotEmpty).toList();
  }

  static List<String> _bump(List<String> list, String value, int limit) =>
      [value, ...list.where((s) => s != value)].take(limit).toList();

  void useEmoji(String emoji) {
    final next = _bump(state.emojis, emoji, emojiLimit);
    state = ChatRecentsState(emojis: next, stickers: state.stickers);
    unawaited(_prefs.setString(StorageKeys.chatRecentEmoji, next.join('\n')));
  }

  void useSticker(ChatStickerRef ref) {
    final next = _bump(state.stickers, ChatStickers.keyOf(ref), stickerLimit);
    state = ChatRecentsState(emojis: state.emojis, stickers: next);
    unawaited(
      _prefs.setString(StorageKeys.chatRecentStickers, next.join('\n')),
    );
  }
}

final chatRecentsProvider =
    StateNotifierProvider<ChatRecents, ChatRecentsState>(
      (ref) => ChatRecents(ref.watch(preferencesStoreProvider)),
    );
