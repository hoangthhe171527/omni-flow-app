part of 'omni_search.dart';

/// Bọc CẢ màn gốc (Scaffold có [OmniTopBar] với ô tìm). Chạm ô là vào chế độ
/// tìm kiểu Messenger; danh sách gốc giữ nguyên trong cây nên "Huỷ" trả về
/// đúng chỗ cuộn.
///
/// - [local]: lọc tại chỗ mỗi phím trên dữ liệu đã tải, trả nhóm kết quả.
/// - [remote]: tuỳ chọn; gọi sau 300 ms ngừng gõ, từ 2 ký tự; gõ tiếp thì bỏ
///   lượt cũ. Kết quả trùng [OmniSearchItem.id] với [local] bị bỏ.
/// - Không có cả hai: màn tự lọc danh sách của mình (qua `onChanged` của ô),
///   lớp tìm chỉ hiện khi chưa gõ (Tìm gần đây + Gợi ý); mở một mục từ danh
///   sách đã lọc thì gọi [remember] để nó vào "Tìm gần đây".
/// - [suggestions]: gợi ý theo màn khi chưa gõ (≤ 5).
/// - [browse]: nhóm duyệt khi chưa gõ, hiện đủ dòng ("Đang hoạt động" /
///   "Không hoạt động" của Nhắn tin — Messenger: chạm ô tìm = danh bạ). Có
///   nhóm nào không rỗng thì thay [suggestions].
/// - [onOpen]: mở một mục (kết quả, gợi ý, gần đây) — theo [OmniSearchItem.id].
class OmniSearchScreen<T> extends StatefulWidget {
  const OmniSearchScreen({
    super.key,
    required this.id,
    required this.child,
    required this.onOpen,
    this.local,
    this.remote,
    this.suggestions,
    this.browse,
    this.recentCards = false,
    this.remoteDelay = const Duration(milliseconds: 300),
  });

  /// Khoá "Tìm gần đây" của màn (`search.recent.<công ty>.<người>.<id>`).
  final String id;
  final Widget child;
  final void Function(OmniSearchItem<T> item) onOpen;
  final List<OmniSearchGroup<T>> Function(String query)? local;
  final Future<List<OmniSearchGroup<T>>> Function(String query)? remote;
  final List<OmniSearchItem<T>> Function()? suggestions;
  final List<OmniSearchGroup<T>> Function()? browse;

  /// "Tìm gần đây" dạng thẻ 156 (đơn hàng, lô) thay avatar 56.
  final bool recentCards;
  final Duration remoteDelay;

  /// Ghi [item] vào "Tìm gần đây" của màn đang bọc [context] — dùng ở màn lọc
  /// tại chỗ khi người dùng mở một dòng lúc đang tìm. Không ở chế độ tìm thì
  /// thôi (chỉ lưu thứ mở TỪ kết quả tìm).
  static void remember(BuildContext context, OmniSearchItem<Object?> item) {
    final host = OmniSearchHost.maybeOf(context);
    if (host is _OmniSearchScreenState && host._active) {
      host._remember(item.entry);
    }
  }

  @override
  State<OmniSearchScreen<T>> createState() => _OmniSearchScreenState<T>();
}

class _OmniSearchScreenState<T> extends State<OmniSearchScreen<T>>
    implements OmniSearchHost {
  final _bar = ValueNotifier<Animation<double>?>(null);
  final Object _tapGroup = Object();
  double _restBottom = 0;
  double _slide = OmniSearchMotion.slide;

  bool _active = false;
  String _query = '';
  bool _editingRecents = false;
  final Set<String> _expanded = {};

  Timer? _remoteTimer;
  int _remoteToken = 0;
  bool _remoteLoading = false;
  List<OmniSearchGroup<T>> _remoteGroups = const [];

  RecentSearchStore? _store;
  RecentSearchStore? _fallback;

  @override
  Object get tapGroup => _tapGroup;

  @override
  ValueListenable<Animation<double>?> get bar => _bar;

  @override
  double get slide => _slide;

  @override
  bool get inPlace => widget.local == null && widget.remote == null;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final store =
        RecentSearchScope.maybeOf(context) ??
        (_fallback ??= RecentSearchStore.memory());
    if (store != _store) {
      _store?.removeListener(_onStore);
      _store = store..addListener(_onStore);
    }
    _slide = OmniMotion.enabled(context) ? OmniSearchMotion.slide : 0;
  }

  @override
  void dispose() {
    _remoteTimer?.cancel();
    _store?.removeListener(_onStore);
    _fallback?.dispose();
    _bar.dispose();
    super.dispose();
  }

  void _onStore() {
    if (mounted) setState(() {});
  }

  @override
  void bindBar(Animation<double>? animation, {required double restBottom}) {
    _restBottom = restBottom;
    if (_bar.value != animation) {
      // Gắn trong lúc thanh trên đang dựng: báo sau khung hình.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _bar.value = animation;
      });
    }
  }

  @override
  void searchActive(bool active) {
    if (!mounted || active == _active) return;
    setState(() {
      _active = active;
      if (!active) {
        _editingRecents = false;
        _expanded.clear();
      }
    });
  }

  @override
  void searchQuery(String query) {
    if (!mounted || query == _query) return;
    setState(() {
      _query = query;
      _expanded.clear();
    });
    _scheduleRemote(query);
  }

  void _scheduleRemote(String query) {
    _remoteTimer?.cancel();
    final remote = widget.remote;
    final token = ++_remoteToken;
    if (remote == null || omniFoldQuery(query).length < 2) {
      if (_remoteLoading || _remoteGroups.isNotEmpty) {
        setState(() {
          _remoteLoading = false;
          _remoteGroups = const [];
        });
      }
      return;
    }
    setState(() => _remoteLoading = true);
    _remoteTimer = Timer(widget.remoteDelay, () async {
      List<OmniSearchGroup<T>> groups;
      try {
        groups = await remote(query);
      } on Object {
        groups = const []; // Lỗi máy chủ: vẫn còn kết quả tại chỗ.
      }
      if (!mounted || token != _remoteToken) return;
      setState(() {
        _remoteLoading = false;
        _remoteGroups = groups;
      });
    });
  }

  void _remember(RecentSearchEntry entry) {
    unawaited(_store?.add(widget.id, entry));
  }

  void _open(OmniSearchItem<T> item) {
    HapticFeedback.selectionClick();
    _remember(item.entry);
    widget.onOpen(item);
  }

  List<OmniSearchGroup<T>> _groups() {
    final local = widget.local?.call(_query) ?? const [];
    if (_remoteGroups.isEmpty) {
      return [
        for (final g in local)
          if (g.items.isNotEmpty) g,
      ];
    }
    final seen = {
      for (final g in local)
        for (final i in g.items) i.id,
    };
    return [
      for (final g in local)
        if (g.items.isNotEmpty) g,
      for (final g in _remoteGroups)
        if (g.items.where((i) => !seen.contains(i.id)).toList() case final items
            when items.isNotEmpty)
          OmniSearchGroup<T>(g.title, items),
    ];
  }

  bool get _typing => omniFoldQuery(_query).isNotEmpty;

  @override
  Widget build(BuildContext context) {
    final scoped = _OmniSearchHostScope(host: this, child: widget.child);
    return Stack(
      children: [
        scoped,
        ValueListenableBuilder<Animation<double>?>(
          valueListenable: _bar,
          builder: (context, animation, _) {
            if (animation == null) return const SizedBox.shrink();
            return AnimatedBuilder(
              animation: animation,
              builder: (context, _) => _layer(context, animation.value),
            );
          },
        ),
      ],
    );
  }

  Widget _layer(BuildContext context, double t) {
    if (t == 0 && !_active) return const SizedBox.shrink();
    final recents = _store?.list(widget.id) ?? const <RecentSearchEntry>[];
    final browse = [
      for (final g in widget.browse?.call() ?? <OmniSearchGroup<T>>[])
        if (g.items.isNotEmpty) g,
    ];
    final suggestions = browse.isNotEmpty
        ? <OmniSearchItem<T>>[]
        : (widget.suggestions?.call() ?? const []).take(5).toList();
    final showLayer = inPlace
        ? !_typing &&
              (recents.isNotEmpty ||
                  suggestions.isNotEmpty ||
                  browse.isNotEmpty)
        : true;
    if (!showLayer) return const SizedBox.shrink();

    final top = _restBottom - _slide * OmniSearchMotion.strip.transform(t) + 8;
    final veil = OmniSearchMotion.veil.transform(t);
    final reveal = OmniSearchMotion.layer.transform(t);
    final base = Theme.of(context).scaffoldBackgroundColor;

    final content = _typing
        ? _results(context)
        : _idle(context, recents, suggestions, browse);

    return Positioned(
      top: top,
      left: 0,
      right: 0,
      bottom: 0,
      child: TapRegion(
        groupId: _tapGroup,
        child: IgnorePointer(
          ignoring: !_active,
          // Lớp tìm nằm ngoài Scaffold: cần Material cho chữ / gợn chạm.
          child: Material(
            type: MaterialType.transparency,
            child: ColoredBox(
              key: const ValueKey('omni-search-layer'),
              color: base.withValues(alpha: veil),
              child: Opacity(
                opacity: reveal,
                child: Transform.translate(
                  offset: Offset(0, 8 * (1 - reveal)),
                  child: content,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  EdgeInsets _listPadding(BuildContext context) => EdgeInsets.only(
    top: 4,
    bottom: MediaQuery.viewInsetsOf(context).bottom + 24,
  );

  Widget _idle(
    BuildContext context,
    List<RecentSearchEntry> recents,
    List<OmniSearchItem<T>> suggestions, [
    List<OmniSearchGroup<T>> browse = const [],
  ]) {
    return ListView(
      key: const ValueKey('omni-search-idle'),
      padding: _listPadding(context),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      children: [
        if (recents.isNotEmpty) ...[
          _SectionHeader(
            title: 'Tìm gần đây',
            actions: [
              if (_editingRecents)
                _HeaderAction(
                  key: const ValueKey('omni-search-recent-clear'),
                  label: 'Xoá hết',
                  onTap: () {
                    setState(() => _editingRecents = false);
                    unawaited(_store?.clear(widget.id));
                  },
                ),
              _HeaderAction(
                key: const ValueKey('omni-search-recent-edit'),
                label: _editingRecents ? 'Xong' : 'Chỉnh sửa',
                onTap: () => setState(() => _editingRecents = !_editingRecents),
              ),
            ],
          ),
          _RecentStrip(
            entries: recents,
            cards: widget.recentCards,
            editing: _editingRecents,
            onOpen: (e) => _open(
              OmniSearchItem<T>(
                id: e.id,
                title: e.title,
                subtitle: e.subtitle,
                avatarUrl: e.avatarUrl,
              ),
            ),
            onRemove: (e) => unawaited(_store?.remove(widget.id, e.id)),
          ),
        ],
        if (suggestions.isNotEmpty) ...[
          const _SectionHeader(title: 'Gợi ý'),
          _ResultCard<T>(items: suggestions, query: '', onOpen: _open),
        ],
        for (final g in browse) ...[
          _SectionHeader(title: g.title),
          _ResultCard<T>(items: g.items, query: '', onOpen: _open),
        ],
      ],
    );
  }

  Widget _results(BuildContext context) {
    final groups = _groups();
    final none = groups.isEmpty && !_remoteLoading;
    return ListView(
      key: const ValueKey('omni-search-results'),
      padding: _listPadding(context),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      children: [
        for (final (i, g) in groups.indexed) ...[
          _SectionHeader(
            title: g.title,
            actions: [
              if (i > 0 && g.items.length > 3 && !_expanded.contains(g.title))
                _HeaderAction(
                  key: ValueKey('omni-search-more-${g.title}'),
                  label: 'Xem tất cả',
                  onTap: () => setState(() => _expanded.add(g.title)),
                ),
            ],
          ),
          _ResultCard<T>(
            items: i == 0 || _expanded.contains(g.title)
                ? g.items
                : g.items.take(3).toList(),
            query: _query,
            onOpen: _open,
          ),
        ],
        if (_remoteLoading) const _ResultSkeleton(),
        if (none)
          Padding(
            key: const ValueKey('omni-search-none'),
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
            child: Text(
              'Không thấy kết quả cho “${_query.trim()}”.',
              textAlign: TextAlign.center,
              style: OmniType.body.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
      ],
    );
  }
}
