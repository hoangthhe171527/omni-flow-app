import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/error/app_exception.dart';
import '../data/chat_api.dart';
import '../domain/chat_models.dart';

class ChatSearchState {
  const ChatSearchState({
    this.query = '',
    this.results = const [],
    this.loading = false,
    this.loadingMore = false,
    this.error,
    this.hasMore = false,
    this.nextBeforeSeq,
  });

  final String query;

  /// Mới nhất trước (như API).
  final List<ChatMessage> results;
  final bool loading;
  final bool loadingMore;
  final Object? error;
  final bool hasMore;
  final int? nextBeforeSeq;
}

/// Tìm tin trong một phòng (`GET /chat/rooms/{id}/search`). Lượt gõ mới bỏ
/// kết quả của lượt cũ (so theo câu tìm, không để trả lời trễ đè lên).
class ChatSearchController extends StateNotifier<ChatSearchState> {
  ChatSearchController(this._api, this.roomId) : super(const ChatSearchState());

  final ChatApi _api;
  final String roomId;

  Future<void> search(String q) async {
    final query = q.trim();
    if (query.isEmpty) {
      state = const ChatSearchState();
      return;
    }
    state = ChatSearchState(query: query, loading: true);
    try {
      final page = await _api.search(roomId, query);
      if (!mounted || state.query != query) return;
      state = ChatSearchState(
        query: query,
        results: page.messages,
        hasMore: page.hasMore,
        nextBeforeSeq: page.nextBeforeSeq,
      );
    } on AppException catch (e) {
      if (mounted && state.query == query) {
        state = ChatSearchState(query: query, error: e);
      }
    }
  }

  Future<void> loadMore() async {
    final s = state;
    if (!s.hasMore || s.loadingMore || s.nextBeforeSeq == null) return;
    state = ChatSearchState(
      query: s.query,
      results: s.results,
      hasMore: s.hasMore,
      nextBeforeSeq: s.nextBeforeSeq,
      loadingMore: true,
    );
    try {
      final page = await _api.search(
        roomId,
        s.query,
        beforeSeq: s.nextBeforeSeq,
      );
      if (!mounted || state.query != s.query) return;
      final known = {for (final m in s.results) m.id};
      state = ChatSearchState(
        query: s.query,
        results: [
          ...s.results,
          ...page.messages.where((m) => !known.contains(m.id)),
        ],
        hasMore: page.hasMore,
        nextBeforeSeq: page.nextBeforeSeq,
      );
    } on AppException {
      if (mounted) {
        state = ChatSearchState(
          query: s.query,
          results: s.results,
          hasMore: s.hasMore,
          nextBeforeSeq: s.nextBeforeSeq,
        );
      }
    }
  }
}

final chatSearchProvider = StateNotifierProvider.autoDispose
    .family<ChatSearchController, ChatSearchState, String>(
      (ref, roomId) => ChatSearchController(ref.watch(chatApiProvider), roomId),
    );
