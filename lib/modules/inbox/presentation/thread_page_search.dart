part of 'thread_page.dart';

extension _ThreadSearch on _ThreadPageState {
  void _openSearch() {
    _setState(() => _searchMode = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _searchFocusNode.requestFocus();
    });
  }

  void _closeSearch() {
    // Đã nhảy tới một khúc giữa (`around`): quay về tin mới nhất.
    unawaited(
      ref
          .read(threadProvider(widget.conversationId).notifier)
          .backToLatest()
          .catchError((Object _) {}),
    );
    _searchDebounce?.cancel();
    _searchController.clear();
    _searchFocusNode.unfocus();
    _setState(() {
      _searchMode = false;
      _searchResults = const [];
      _searchIndex = 0;
    });
  }

  void _search(String value) {
    _searchDebounce?.cancel();
    final query = value.trim();
    if (query.length < 2) {
      _setState(() {
        _searchResults = const [];
        _searchIndex = 0;
      });
      return;
    }
    _searchDebounce = Timer(const Duration(milliseconds: 280), () async {
      try {
        final all = await ref
            .read(inboxApiProvider)
            .searchMessages(widget.conversationId, query);
        // Ghi chú nội bộ ẩn khỏi danh sách tin nên không có đích để cuộn tới.
        final found = all.where((m) => !m.isNote).toList();
        if (!mounted || _searchController.text.trim() != query) return;
        final focus = _pendingFocusId;
        _pendingFocusId = null;
        final focusIndex = focus == null
            ? -1
            : found.indexWhere((m) => m.id == focus);
        _setState(() {
          _searchResults = found;
          _searchIndex = focusIndex < 0 ? 0 : focusIndex;
        });
        _ensureSearchVisible();
      } on AppException catch (error) {
        if (mounted) _toast(error.message);
      }
    });
  }

  void _moveSearch(int delta) {
    if (_searchResults.isEmpty) return;
    _setState(() {
      _searchIndex = (_searchIndex + delta) % _searchResults.length;
      if (_searchIndex < 0) _searchIndex = _searchResults.length - 1;
    });
    _ensureSearchVisible();
  }

  void _ensureSearchVisible() {
    if (_searchResults.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final hit = _searchResults[_searchIndex];
      final targetId = hit.id;
      if (_messageKeys.lookup(targetId)?.currentContext == null) {
        // Tin chưa có trên màn: tải đúng trang quanh nó (`around=`), không
        // đoán vị trí. API cũ / 404 → gộp tin đó vào rồi ước lượng như cũ.
        final controller = ref.read(
          threadProvider(widget.conversationId).notifier,
        );
        bool landed;
        try {
          landed = await controller.jumpTo(targetId);
        } on AppException {
          landed = false;
        }
        if (!mounted) return;
        if (!landed) controller.mergeMessages([hit]);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _jumpToOffscreenSearchTarget(targetId);
        });
        return;
      }
      final key = _messageKeys.lookup(_searchResults[_searchIndex].id);
      final target = key?.currentContext;
      if (target != null) {
        Scrollable.ensureVisible(
          target,
          duration: OmniMotion.of(context).base,
          curve: Curves.easeOut,
          alignment: 0.35,
        );
      }
    });
  }

  void _jumpToOffscreenSearchTarget(String targetId) {
    if (!_scrollController.hasClients) return;
    final visible =
        ref
            .read(threadProvider(widget.conversationId))
            .valueOrNull
            ?.visible
            .where((m) => !m.isNote)
            .toList(growable: false) ??
        const <Message>[];
    final idx = visible.indexWhere((m) => m.id == targetId);
    if (idx < 0 || visible.isEmpty) return;
    final reversedIndex = visible.length - 1 - idx;
    final pos = _scrollController.position;
    final ratio = visible.length <= 1
        ? 0.0
        : reversedIndex / (visible.length - 1);
    final estimatedOffset = (ratio * pos.maxScrollExtent).clamp(
      pos.minScrollExtent,
      pos.maxScrollExtent,
    );
    _scrollController.jumpTo(estimatedOffset);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final mountedTarget = _messageKeys.lookup(targetId)?.currentContext;
      if (mountedTarget != null) {
        Scrollable.ensureVisible(
          mountedTarget,
          duration: OmniMotion.of(context).base,
          curve: Curves.easeOut,
          alignment: 0.35,
        );
      }
    });
  }

  void _scrollToBottom() {
    if (!_scrollController.hasClients) return;
    _scrollController.animateTo(
      0,
      duration: OmniMotion.of(context).base,
      curve: Curves.easeOut,
    );
  }
}
