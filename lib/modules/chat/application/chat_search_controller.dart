import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/error/app_exception.dart';
import '../data/chat_api.dart';
import '../domain/chat_models.dart';

/// Lọc loại tin khi tìm (`kind` của API).
enum ChatSearchKind {
  image('image', 'Ảnh', 'ảnh'),
  file('file', 'Tệp', 'tệp'),
  link('link', 'Liên kết', 'liên kết');

  const ChatSearchKind(this.key, this.label, this.noun);

  final String key;
  final String label;

  /// Danh từ trong câu "Không có ảnh khớp …".
  final String noun;
}

class ChatSearchState {
  const ChatSearchState({
    this.query = '',
    this.sender,
    this.kind,
    this.results = const [],
    this.loading = false,
    this.loadingMore = false,
    this.error,
    this.hasMore = false,
    this.nextBeforeSeq,
  });

  /// Câu tìm đã gửi (≥ 2 ký tự) — rỗng khi chỉ lọc / chưa gõ.
  final String query;
  final String? sender;
  final ChatSearchKind? kind;

  /// Mới nhất trước (như API).
  final List<ChatMessage> results;
  final bool loading;
  final bool loadingMore;
  final Object? error;
  final bool hasMore;
  final int? nextBeforeSeq;

  bool get filtered => sender != null || kind != null;

  /// Chưa gõ đủ 2 chữ và chưa lọc: chưa tìm gì.
  bool get idle => query.isEmpty && !filtered;

  ChatSearchState _with({
    List<ChatMessage>? results,
    bool loading = false,
    bool loadingMore = false,
    Object? error,
    bool? hasMore,
    int? nextBeforeSeq,
  }) => ChatSearchState(
    query: query,
    sender: sender,
    kind: kind,
    results: results ?? this.results,
    loading: loading,
    loadingMore: loadingMore,
    error: error,
    hasMore: hasMore ?? this.hasMore,
    nextBeforeSeq: nextBeforeSeq ?? this.nextBeforeSeq,
  );
}

/// Tìm tin trong một phòng (`GET /chat/rooms/{id}/search`, tuong-tac-api §4).
/// Từ 2 ký tự (ít hơn = chưa tìm, trừ khi đang lọc người gửi / loại); khớp
/// không dấu ở máy chủ. Lượt mới bỏ kết quả của lượt cũ (so theo khoá tìm,
/// không để trả lời trễ đè lên). Chờ gõ (300 ms) là việc của màn.
class ChatSearchController extends StateNotifier<ChatSearchState> {
  ChatSearchController(this._api, this.roomId) : super(const ChatSearchState());

  final ChatApi _api;
  final String roomId;

  static const minChars = 2;

  static String _norm(String q) {
    final t = q.trim();
    return t.length < minChars ? '' : t;
  }

  static bool _same(ChatSearchState a, ChatSearchState b) =>
      a.query == b.query && a.sender == b.sender && a.kind == b.kind;

  /// Tìm [q], giữ bộ lọc đang có.
  Future<void> search(String q) => _run(
    ChatSearchState(query: _norm(q), sender: state.sender, kind: state.kind),
  );

  /// Đổi bộ lọc (null = bỏ), giữ câu tìm.
  Future<void> filter({
    required String? sender,
    required ChatSearchKind? kind,
  }) => _run(ChatSearchState(query: state.query, sender: sender, kind: kind));

  void clear() => state = const ChatSearchState();

  Future<void> _run(ChatSearchState next) async {
    if (next.idle) {
      state = next;
      return;
    }
    state = next._with(results: const [], loading: true, hasMore: false);
    try {
      final page = await _api.search(
        roomId,
        next.query,
        sender: next.sender,
        kind: next.kind?.key,
      );
      if (!mounted || !_same(state, next)) return;
      state = next._with(
        results: page.messages,
        hasMore: page.hasMore,
        nextBeforeSeq: page.nextBeforeSeq,
      );
    } on AppException catch (e) {
      if (mounted && _same(state, next)) {
        state = next._with(results: const [], error: e, hasMore: false);
      }
    }
  }

  Future<void> loadMore() async {
    final s = state;
    if (!s.hasMore || s.loadingMore || s.nextBeforeSeq == null) return;
    state = s._with(loadingMore: true);
    try {
      final page = await _api.search(
        roomId,
        s.query,
        beforeSeq: s.nextBeforeSeq,
        sender: s.sender,
        kind: s.kind?.key,
      );
      if (!mounted || !_same(state, s)) return;
      final known = {for (final m in s.results) m.id};
      state = s._with(
        results: [
          ...s.results,
          ...page.messages.where((m) => !known.contains(m.id)),
        ],
        hasMore: page.hasMore,
        nextBeforeSeq: page.nextBeforeSeq,
      );
    } on AppException {
      if (mounted && _same(state, s)) state = s._with();
    }
  }
}

final chatSearchProvider = StateNotifierProvider.autoDispose
    .family<ChatSearchController, ChatSearchState, String>(
      (ref, roomId) => ChatSearchController(ref.watch(chatApiProvider), roomId),
    );
