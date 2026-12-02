import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/error/app_exception.dart';
import '../data/chat_api.dart';
import '../domain/chat_media.dart';

class ChatMediaState {
  const ChatMediaState({
    this.query = '',
    this.items = const [],
    this.loading = true,
    this.loadingMore = false,
    this.error,
    this.moreError = false,
    this.nextBefore,
  });

  /// Câu tìm đã gửi (đã cắt khoảng trắng); rỗng = không tìm.
  final String query;

  /// Mới nhất trước (như API).
  final List<ChatMediaItem> items;
  final bool loading;
  final bool loadingMore;

  /// Lỗi của lượt đầu (cả màn hiện "Thử lại").
  final AppException? error;

  /// Trang sau lỗi: dòng cuối hiện "Thử lại", giữ danh sách đang có.
  final bool moreError;

  /// `meta.next_before`; null = đã hết.
  final int? nextBefore;

  bool get hasMore => nextBefore != null;
}

/// Một mục (ảnh và video / tệp / liên kết) của một phòng: trang đầu, cuộn vô
/// hạn theo `next_before`, tìm [ChatMediaState.query] (chờ gõ là việc của
/// màn). Lượt mới bỏ trả lời trễ của lượt cũ (so theo câu tìm).
class ChatMediaController extends StateNotifier<ChatMediaState> {
  ChatMediaController(this._api, this.roomId, this.kind)
    : super(const ChatMediaState()) {
    load();
  }

  final ChatApi _api;
  final String roomId;
  final ChatMediaKind kind;

  /// Trang API đếm theo TIN: một trang có thể ra 0 phần tử (lọc `q` loại hết)
  /// mà vẫn còn trang sau — nạp tiếp tối đa chừng này lượt cho đủ một màn.
  static const _maxEmptyHops = 4;

  Future<void> load() => _first(state.query);

  /// Tìm [q] (tab Ảnh và video bỏ qua câu tìm).
  Future<void> search(String q) {
    final t = kind == ChatMediaKind.image ? '' : q.trim();
    if (t == state.query && !state.loading && state.error == null) {
      return Future.value();
    }
    return _first(t);
  }

  Future<void> _first(String q) async {
    state = ChatMediaState(query: q);
    try {
      final (items, next) = await _collect(q, null, const []);
      if (!mounted || state.query != q) return;
      state = ChatMediaState(
        query: q,
        items: items,
        loading: false,
        nextBefore: next,
      );
    } on AppException catch (e) {
      if (mounted && state.query == q) {
        state = ChatMediaState(query: q, loading: false, error: e);
      }
    }
  }

  Future<void> loadMore() async {
    final s = state;
    if (s.loading || s.loadingMore || s.nextBefore == null) return;
    state = ChatMediaState(
      query: s.query,
      items: s.items,
      loading: false,
      loadingMore: true,
      nextBefore: s.nextBefore,
    );
    try {
      final (items, next) = await _collect(s.query, s.nextBefore, s.items);
      if (!mounted || state.query != s.query) return;
      state = ChatMediaState(
        query: s.query,
        items: items,
        loading: false,
        nextBefore: next,
      );
    } on AppException {
      if (mounted && state.query == s.query) {
        state = ChatMediaState(
          query: s.query,
          items: s.items,
          loading: false,
          moreError: true,
          nextBefore: s.nextBefore,
        );
      }
    }
  }

  /// Nạp từ [before], gộp vào [have] (bỏ trùng id); trang rỗng mà còn trang
  /// sau thì nạp tiếp (tối đa [_maxEmptyHops]).
  Future<(List<ChatMediaItem>, int?)> _collect(
    String q,
    int? before,
    List<ChatMediaItem> have,
  ) async {
    final known = {for (final i in have) i.id};
    final out = [...have];
    var cursor = before;
    var hops = 0;
    while (true) {
      final page = await _api.media(roomId, kind: kind, before: cursor, q: q);
      for (final i in page.items) {
        if (known.add(i.id)) out.add(i);
      }
      cursor = page.nextBefore;
      final added = out.length - have.length;
      if (cursor == null || added > 0 || ++hops > _maxEmptyHops) break;
    }
    return (out, cursor);
  }
}

final chatMediaProvider = StateNotifierProvider.autoDispose
    .family<ChatMediaController, ChatMediaState, (String, ChatMediaKind)>(
      (ref, key) =>
          ChatMediaController(ref.watch(chatApiProvider), key.$1, key.$2),
    );

/// Lối vào ở Thông tin phòng: 4 ảnh / 2 tệp / 2 liên kết gần nhất. Lỗi hay
/// API cũ (chưa có `/media`) → nhóm đó rỗng (ẩn), không chặn màn Thông tin.
class ChatMediaPreview {
  const ChatMediaPreview({
    this.images = const [],
    this.files = const [],
    this.links = const [],
  });

  final List<ChatMediaItem> images;
  final List<ChatMediaItem> files;
  final List<ChatMediaItem> links;

  bool get isEmpty => images.isEmpty && files.isEmpty && links.isEmpty;
}

final chatMediaPreviewProvider = FutureProvider.autoDispose
    .family<ChatMediaPreview, String>((ref, roomId) async {
      final api = ref.watch(chatApiProvider);
      Future<List<ChatMediaItem>> take(ChatMediaKind kind, int n) async {
        try {
          final page = await api.media(roomId, kind: kind, limit: n);
          return page.items.take(n).toList();
        } on AppException {
          return const [];
        }
      }

      final r = await Future.wait([
        take(ChatMediaKind.image, 4),
        take(ChatMediaKind.file, 2),
        take(ChatMediaKind.link, 2),
      ]);
      return ChatMediaPreview(images: r[0], files: r[1], links: r[2]);
    });
