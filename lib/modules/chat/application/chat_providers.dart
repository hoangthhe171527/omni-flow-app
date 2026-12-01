import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/error/app_exception.dart';
import '../../../security/session/session_controller.dart';
import '../data/chat_api.dart';
import '../domain/chat_models.dart';
import 'chat_presence.dart';
import 'chat_realtime.dart';

/// Lối vào Nhắn tin của người đang đăng nhập.
///
/// [available]: API có tính năng + cờ công ty `chat` bật. [canUse]: thêm quyền
/// `chat.use`. Lối vào (tab, biểu tượng ở màn Ứng dụng, chấm đỏ) chỉ hiện khi
/// [canUse]; liên kết cũ mở khi cờ tắt thì màn báo "Nhắn tin chưa bật".
class ChatPerms {
  const ChatPerms({required this.available, required this.canUse});

  final bool available;
  final bool canUse;
}

final chatPermsProvider = Provider<ChatPerms>((ref) {
  final s = ref.watch(sessionProvider);
  final available =
      s.apiSupports(ChatPermissions.capability) &&
      // Cờ `chat` mặc định TẮT ở API: khoá thiếu (API cũ) cũng coi là tắt.
      s.features[ChatPermissions.feature] == true;
  return ChatPerms(
    available: available,
    canUse: available && s.policy.can(ChatPermissions.use),
  );
});

final chatMeProvider = Provider<({String? id, String? name})>((ref) {
  final user = ref.watch(sessionProvider.select((s) => s.user));
  return (id: user?.id, name: user?.fullName);
});

/// Tổng tin chưa đọc (không tính phòng tắt tiếng — `GET /chat/unread-count`).
/// Đọc lại (gộp 600ms) mỗi khi có `room.bumped` / `member.removed` / nối lại,
/// và theo nhịp hỏi lại đầy đủ khi không có socket.
class UnreadChatController extends StateNotifier<int> {
  UnreadChatController(this._api, ChatRealtimeHub? hub, {this.debounce})
    : super(0) {
    _sub = hub?.events.listen((e) {
      if (e.name == 'room.bumped' ||
          e.name == 'member.removed' ||
          e.name == ChatEvent.reconnected ||
          (e.name == ChatEvent.poll && e.data['full'] == true)) {
        schedule();
      }
    });
    if (_api != null) unawaited(refresh());
  }

  /// Null khi không dùng được Nhắn tin: huy hiệu đứng ở 0, không gọi mạng.
  final ChatApi? _api;
  final Duration? debounce;
  StreamSubscription<ChatEvent>? _sub;
  Timer? _timer;

  void schedule() {
    _timer?.cancel();
    _timer = Timer(
      debounce ?? const Duration(milliseconds: 600),
      () => unawaited(refresh()),
    );
  }

  Future<void> refresh() async {
    final api = _api;
    if (api == null) return;
    try {
      final total = await api.unreadCount();
      if (mounted) state = total;
    } on AppException {
      // Huy hiệu là gợi ý: lỗi thì giữ số cũ, lượt sau đọc lại.
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    unawaited(_sub?.cancel());
    super.dispose();
  }
}

final unreadChatProvider = StateNotifierProvider<UnreadChatController, int>((
  ref,
) {
  if (!ref.watch(chatPermsProvider).canUse) {
    return UnreadChatController(null, null);
  }
  // "Ai đang hoạt động" sống cùng huy hiệu (lối vào Nhắn tin luôn được vẽ khi
  // dùng được): tôi có mặt với đồng nghiệp ở MỌI màn, không chỉ khi mở tab.
  ref.listen(chatPresenceProvider, (_, _) {});
  return UnreadChatController(
    ref.watch(chatApiProvider),
    ref.watch(chatRealtimeHubProvider),
  );
});

/// Huy hiệu của tab / biểu tượng: chỉ cần có / không (chấm đỏ, không số).
final unreadChatBadgeProvider = Provider<int>(
  (ref) => ref.watch(unreadChatProvider) > 0 ? 1 : 0,
);

/// Chọn một ảnh từ thư viện cho ảnh nhóm, nén ở client (cùng tham số ảnh đại
/// diện ở Tài khoản: 85%, cạnh ≤ 1024) — dưới trần 5 MB của API. Trả đường
/// dẫn tệp, null khi huỷ. Bài kiểm ghi đè để khỏi mở thư viện thật.
final chatPickGroupPhotoProvider = Provider<Future<String?> Function()>(
  (ref) => () async {
    final picked = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      imageQuality: 85,
      maxWidth: 1024,
      maxHeight: 1024,
    );
    return picked?.path;
  },
);

/// Phòng đang mở trên màn (null = không phòng nào): thông báo đẩy tiền cảnh
/// của đúng phòng này bị bỏ (người dùng đang đọc nó).
final openChatRoomProvider = StateProvider<String?>((ref) => null);

/// Nháp theo phòng (V1 "nháp mất khi rời hội thoại"): sống hết phiên app,
/// dòng danh sách hiện "Nháp: …".
final chatDraftsProvider = StateProvider<Map<String, String>>((ref) => {});

/// Người trong công ty để nhắn / thêm vào nhóm, lọc ở server (`?q=`).
final chatPeopleProvider = FutureProvider.autoDispose
    .family<List<ChatPerson>, String>((ref, q) async {
      if (!ref.watch(chatPermsProvider).canUse) return const [];
      return ref.watch(chatApiProvider).people(q: q.trim());
    });
