import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/storage/preferences_store.dart';
import '../../../core/storage/storage_keys.dart';
import '../domain/chat_models.dart';
import 'chat_providers.dart';
import 'chat_realtime.dart';
import 'chat_rooms_controller.dart';

/// Hai tiếng của Nhắn tin (tệp tự tạo, ≤ 0,3 s — tool/chat_assets).
enum ChatSound {
  /// "vút": máy chủ đã nhận tin tôi gửi.
  sent('chat/sounds/vut.wav'),

  /// "ting": có tin tới.
  incoming('chat/sounds/ting.wav');

  const ChatSound(this.asset);

  /// Đường dẫn dưới `assets/` (tiền tố mặc định của audioplayers).
  final String asset;
}

/// Phát một tiếng. Bài kiểm thay bằng bản ghi lại, không đụng plugin.
abstract interface class ChatSoundPlayer {
  Future<void> play(ChatSound sound);
}

/// Phát bằng audioplayers với phiên âm thanh "nhẹ": iOS `ambient` (gạt Im
/// lặng là không kêu, trộn cùng nhạc đang mở chứ không ngắt), Android luồng
/// thông báo (theo âm lượng thông báo, không giành tiêu điểm âm thanh).
class AudioChatSoundPlayer implements ChatSoundPlayer {
  final _players = <ChatSound, AudioPlayer>{};

  static final _context = AudioContext(
    iOS: AudioContextIOS(category: AVAudioSessionCategory.ambient),
    android: const AudioContextAndroid(
      contentType: AndroidContentType.sonification,
      usageType: AndroidUsageType.notification,
      audioFocus: AndroidAudioFocus.none,
    ),
  );

  @override
  Future<void> play(ChatSound sound) async {
    try {
      final player = _players[sound] ??= await _create();
      await player.stop();
      await player.play(AssetSource(sound.asset));
    } on Object catch (e) {
      // Âm thanh là phụ: không có plugin (bài kiểm, máy lạ), máy chặn phát…
      // thì im, không bao giờ làm hỏng luồng tin.
      debugPrint('chat sound: $e');
    }
  }

  Future<AudioPlayer> _create() async {
    final p = AudioPlayer();
    await p.setAudioContext(_context);
    await p.setReleaseMode(ReleaseMode.stop);
    return p;
  }

  Future<void> dispose() async {
    for (final p in _players.values) {
      await p.dispose();
    }
    _players.clear();
  }
}

final chatSoundPlayerProvider = Provider<ChatSoundPlayer>((ref) {
  final player = AudioChatSoundPlayer();
  ref.onDispose(() => unawaited(player.dispose()));
  return player;
});

/// Công tắc "Âm thanh tin nhắn" (Cài đặt › Thông báo): mặc định BẬT, lưu theo
/// máy (không theo tài khoản, không xoá khi đăng xuất).
class ChatSoundSetting extends StateNotifier<bool> {
  ChatSoundSetting(this._prefs)
    : super(_prefs.getBool(StorageKeys.chatSound, fallback: true));

  final PreferencesStore _prefs;

  Future<void> set(bool on) async {
    state = on;
    await _prefs.setBool(StorageKeys.chatSound, on);
  }
}

final chatSoundEnabledProvider = StateNotifierProvider<ChatSoundSetting, bool>(
  (ref) => ChatSoundSetting(ref.watch(preferencesStoreProvider)),
);

/// Danh sách Nhắn tin đang hiện trước mắt (tab đang chọn, không bị màn khác
/// che, app ở tiền cảnh). Tin tới phòng khác lúc này kêu "ting" và push
/// tiền cảnh của Nhắn tin không hiện banner.
final chatListVisibleProvider = StateProvider<bool>((ref) => false);

/// Khi nào kêu (thiết kế "Tương tác Nhắn tin", mục Âm thanh):
/// - "vút" khi máy chủ nhận tin tôi gửi;
/// - "ting" khi tin của người khác tới phòng đang mở, hoặc tới phòng khác lúc
///   danh sách Nhắn tin đang hiện;
/// - phòng tắt thông báo không kêu, trừ tin @nhắc tôi (hoặc @tất cả);
/// - công tắc tắt, app ở nền: không kêu; tối đa một tiếng mỗi [gap].
class ChatSounds {
  ChatSounds({
    required ChatSoundPlayer player,
    required this.myId,
    required bool Function() enabled,
    required String? Function() openRoom,
    required bool Function() listVisible,
    required ChatRoom? Function(String roomId) roomOf,
    ChatRealtimeHub? hub,
    bool Function()? foreground,
    DateTime Function()? clock,
    this.gap = const Duration(seconds: 2),
  }) : _player = player,
       _enabled = enabled,
       _openRoom = openRoom,
       _listVisible = listVisible,
       _roomOf = roomOf,
       _foreground = foreground ?? _appInForeground,
       _clock = clock ?? DateTime.now {
    _sub = hub?.events.listen(_onEvent);
  }

  final ChatSoundPlayer _player;
  final String? myId;
  final bool Function() _enabled;
  final String? Function() _openRoom;
  final bool Function() _listVisible;
  final ChatRoom? Function(String roomId) _roomOf;
  final bool Function() _foreground;
  final DateTime Function() _clock;
  final Duration gap;

  StreamSubscription<ChatEvent>? _sub;
  DateTime? _last;
  final _rooms = <String, ChatRoom>{};
  final _heard = <String>{};

  static bool _appInForeground() {
    final s = WidgetsBinding.instance.lifecycleState;
    return s == null || s == AppLifecycleState.resumed;
  }

  /// Phòng đang mở báo thông tin mới nhất của nó (tắt thông báo hay không)
  /// — phòng mở từ push có thể chưa nằm trong danh sách đã tải.
  void noteRoom(ChatRoom room) => _rooms[room.id] = room;

  void _onEvent(ChatEvent e) {
    if (e.name != 'message.created') return;
    final raw = e.data['message'];
    if (raw is! Map) return;
    incoming(ChatMessage.fromJson(raw.cast<String, dynamic>()));
  }

  /// Máy chủ vừa nhận tin tôi gửi.
  void sent() => _play(ChatSound.sent);

  /// Một tin vừa tới (realtime, hoặc lượt bù hụt của phòng đang mở).
  void incoming(ChatMessage m) {
    if (m.senderId.isEmpty || m.senderId == myId || m.isSystem) return;
    // Echo + lượt bù hụt có thể đưa cùng một tin hai lần.
    if (m.id.isNotEmpty && !_heard.add(m.id)) return;
    if (_heard.length > 200) _heard.remove(_heard.first);
    final roomId = m.roomId;
    final open = _openRoom() == roomId;
    if (!open && !_listVisible()) return;
    final room = _rooms[roomId] ?? _roomOf(roomId);
    if (room != null && _mutedNow(room)) {
      final mentioned =
          m.mentions.contains(myId) || (m.mentionAll && room.isGroup);
      if (!mentioned) return;
    }
    _play(ChatSound.incoming);
  }

  bool _mutedNow(ChatRoom room) {
    if (!room.muted) return false;
    final until = room.mutedUntil;
    return until == null || until.isAfter(_clock());
  }

  void _play(ChatSound sound) {
    try {
      if (!_enabled() || !_foreground()) return;
    } on Object {
      return;
    }
    final now = _clock();
    final last = _last;
    if (last != null && now.difference(last) < gap) return;
    _last = now;
    unawaited(_player.play(sound));
  }

  void dispose() => unawaited(_sub?.cancel());
}

final chatSoundsProvider = Provider<ChatSounds>((ref) {
  final sounds = ChatSounds(
    player: ref.watch(chatSoundPlayerProvider),
    myId: ref.watch(chatMeProvider).id,
    hub: ref.watch(chatRealtimeHubProvider),
    enabled: () => ref.read(chatSoundEnabledProvider),
    openRoom: () => ref.read(openChatRoomProvider),
    listVisible: () => ref.read(chatListVisibleProvider),
    roomOf: (id) {
      for (final r in ref.read(chatRoomsProvider).rooms) {
        if (r.id == id) return r;
      }
      return null;
    },
  );
  ref.onDispose(sounds.dispose);
  return sounds;
});
