import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../application/chat_recents.dart';
import '../../domain/chat_emoji.dart';
import '../../domain/chat_stickers.dart';

/// Thẻ đang mở của bảng thay bàn phím.
enum ChatPanelTab { emoji, sticker }

/// Bảng thay bàn phím (`.x-pan`, cao như bàn phím): hai thẻ Emoji | Nhãn dán.
///
/// Emoji chèn vào ô soạn tại con trỏ; nhãn dán chạm là gửi ngay. [onSticker]
/// null (đang sửa tin) thì chỉ có emoji.
class ChatEmojiPanel extends StatefulWidget {
  const ChatEmojiPanel({
    super.key,
    required this.height,
    required this.onEmoji,
    this.onBackspace,
    this.onSticker,
    this.onSearchFocus,
    this.initialTab = ChatPanelTab.emoji,
  });

  final double height;
  final ValueChanged<String> onEmoji;
  final VoidCallback? onBackspace;
  final ValueChanged<ChatSticker>? onSticker;

  /// Ô "Tìm biểu tượng" được / mất tiêu điểm (bàn phím hiện → bảng thu gọn).
  final ValueChanged<bool>? onSearchFocus;
  final ChatPanelTab initialTab;

  @override
  State<ChatEmojiPanel> createState() => _ChatEmojiPanelState();
}

class _ChatEmojiPanelState extends State<ChatEmojiPanel> {
  late ChatPanelTab _tab = widget.onSticker == null
      ? ChatPanelTab.emoji
      : widget.initialTab;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final canSticker = widget.onSticker != null;
    return Container(
      key: const Key('chat-emoji-panel'),
      height: widget.height,
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(
          top: BorderSide(color: scheme.outlineVariant, width: .5),
        ),
      ),
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (canSticker)
            OmniSegmented(
              key: const Key('chat-panel-tabs'),
              compact: true,
              labels: const ['Emoji', 'Nhãn dán'],
              index: _tab.index,
              onChanged: (i) => setState(() => _tab = ChatPanelTab.values[i]),
            ),
          Expanded(
            child: _tab == ChatPanelTab.emoji || !canSticker
                ? ChatEmojiPicker(
                    onPick: widget.onEmoji,
                    onBackspace: widget.onBackspace,
                    onSearchFocus: widget.onSearchFocus,
                  )
                : ChatStickerPicker(onPick: widget.onSticker!),
          ),
        ],
      ),
    );
  }
}

/// Nhãn nhóm nhỏ viết hoa (`.x-lbl`).
class _Label extends StatelessWidget {
  const _Label(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 8, 4, 2),
      child: Semantics(
        header: true,
        label: text,
        excludeSemantics: true,
        child: Text(
          text.toUpperCase(),
          style: OmniType.micro.copyWith(
            fontWeight: FontWeight.w600,
            letterSpacing: .6,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

/// Bảng emoji: ô tìm, hàng nhóm (Gần đây + 5 nhóm, ⌫ cuối hàng), lưới 8 cột.
/// Dùng chung cho bảng thay bàn phím và sheet "+" của thanh cảm xúc.
class ChatEmojiPicker extends ConsumerStatefulWidget {
  const ChatEmojiPicker({
    super.key,
    required this.onPick,
    this.onBackspace,
    this.onSearchFocus,
  });

  final ValueChanged<String> onPick;

  /// Null = không có nút ⌫ (sheet cảm xúc).
  final VoidCallback? onBackspace;
  final ValueChanged<bool>? onSearchFocus;

  @override
  ConsumerState<ChatEmojiPicker> createState() => _ChatEmojiPickerState();
}

class _ChatEmojiPickerState extends ConsumerState<ChatEmojiPicker> {
  final _scroll = ScrollController();
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  final _sections = <String, GlobalKey>{};
  String _active = 'recent';
  String _query = '';

  static const _icons = <String, (IconData, String)>{
    'recent': (LucideIcons.clock, 'Gần đây'),
    'smileys': (LucideIcons.smile, 'Mặt cười'),
    'gestures': (LucideIcons.hand, 'Cử chỉ'),
    'symbols': (LucideIcons.heart, 'Tim, ký hiệu'),
    'work': (LucideIcons.briefcase, 'Công việc'),
    'objects': (LucideIcons.lightbulb, 'Đồ vật'),
  };

  @override
  void initState() {
    super.initState();
    _searchFocus.addListener(
      () => widget.onSearchFocus?.call(_searchFocus.hasFocus),
    );
    _scroll.addListener(_syncActive);
  }

  @override
  void dispose() {
    _scroll.dispose();
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  GlobalKey _keyOf(String id) => _sections.putIfAbsent(id, GlobalKey.new);

  /// Nhóm đang đọc = nhóm cuối cùng có nhãn đã trôi qua mép trên vùng cuộn.
  void _syncActive() {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null) return;
    final top = box.localToGlobal(Offset.zero).dy + 96;
    String? current;
    for (final id in _icons.keys) {
      final ctx = _sections[id]?.currentContext;
      final r = ctx?.findRenderObject() as RenderBox?;
      if (r == null || !r.attached) continue;
      if (r.localToGlobal(Offset.zero).dy <= top) current = id;
    }
    if (current != null && current != _active) {
      setState(() => _active = current!);
    }
  }

  void _jump(String id) {
    HapticFeedback.selectionClick();
    setState(() => _active = id);
    final ctx = _sections[id]?.currentContext;
    if (ctx != null) Scrollable.ensureVisible(ctx);
  }

  void _pick(String emoji) {
    HapticFeedback.selectionClick();
    ref.read(chatRecentsProvider.notifier).useEmoji(emoji);
    widget.onPick(emoji);
  }

  Widget _grid(List<String> items) => GridView.builder(
    shrinkWrap: true,
    physics: const NeverScrollableScrollPhysics(),
    padding: EdgeInsets.zero,
    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: 8,
      mainAxisExtent: 44,
    ),
    itemCount: items.length,
    itemBuilder: (_, i) => _EmojiCell(emoji: items[i], onTap: _pick),
  );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final recent = ref.watch(chatRecentsProvider).emojis;
    final searching = _query.trim().isNotEmpty;
    final results = searching
        ? ChatEmojiTable.search(_query)
        : const <String>[];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 4),
        SizedBox(
          height: 36,
          child: TextField(
            key: const Key('chat-emoji-search'),
            controller: _search,
            focusNode: _searchFocus,
            onChanged: (v) => setState(() => _query = v),
            textInputAction: TextInputAction.search,
            style: OmniType.body.copyWith(color: scheme.onSurface),
            decoration: InputDecoration(
              hintText: 'Tìm biểu tượng',
              isDense: true,
              filled: true,
              fillColor: scheme.surfaceContainerHighest,
              prefixIcon: Icon(
                LucideIcons.search,
                size: 18,
                color: scheme.onSurfaceVariant,
              ),
              prefixIconConstraints: const BoxConstraints(minWidth: 36),
              suffixIcon: searching
                  ? IconButton(
                      tooltip: 'Xoá chữ tìm',
                      onPressed: () {
                        _search.clear();
                        setState(() => _query = '');
                      },
                      icon: Icon(
                        LucideIcons.x,
                        size: 16,
                        color: scheme.onSurfaceVariant,
                      ),
                    )
                  : null,
              contentPadding: const EdgeInsets.symmetric(vertical: 8),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide.none,
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide.none,
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide.none,
              ),
              hintStyle: OmniType.body.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
        ),
        if (!searching)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Row(
              children: [
                for (final e in _icons.entries)
                  Expanded(
                    child: _CategoryTab(
                      key: ValueKey('chat-emoji-cat-${e.key}'),
                      icon: e.value.$1,
                      label: e.value.$2,
                      selected: _active == e.key,
                      onTap: () => _jump(e.key),
                    ),
                  ),
                if (widget.onBackspace != null)
                  Expanded(
                    child: _CategoryTab(
                      key: const Key('chat-emoji-backspace'),
                      icon: LucideIcons.delete,
                      label: 'Xoá',
                      selected: false,
                      onTap: widget.onBackspace!,
                    ),
                  ),
              ],
            ),
          ),
        Expanded(
          child: searching
              ? (results.isEmpty
                    ? Center(
                        child: Text(
                          'Không có biểu tượng hợp',
                          style: OmniType.caption.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      )
                    : SingleChildScrollView(
                        padding: const EdgeInsets.only(top: 6),
                        child: _grid(results),
                      ))
              : SingleChildScrollView(
                  key: const Key('chat-emoji-scroll'),
                  controller: _scroll,
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      KeyedSubtree(
                        key: _keyOf('recent'),
                        child: const _Label('Gần đây'),
                      ),
                      if (recent.isEmpty)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
                          child: Text(
                            'Emoji bạn dùng sẽ hiện ở đây',
                            style: OmniType.caption.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        )
                      else
                        _grid(recent.take(8).toList()),
                      for (final g in ChatEmojiTable.groups) ...[
                        KeyedSubtree(key: _keyOf(g.id), child: _Label(g.label)),
                        _grid([for (final e in g.items) e.char]),
                      ],
                    ],
                  ),
                ),
        ),
      ],
    );
  }
}

class _EmojiCell extends StatelessWidget {
  const _EmojiCell({required this.emoji, required this.onTap});

  final String emoji;
  final ValueChanged<String> onTap;

  @override
  Widget build(BuildContext context) {
    return InkResponse(
      key: ValueKey('chat-emoji-$emoji'),
      onTap: () => onTap(emoji),
      radius: 22,
      child: Center(
        // Chữ emoji không theo cỡ chữ hệ thống: lưới cố định 8 cột.
        child: Text(
          emoji,
          textScaler: TextScaler.noScaling,
          style: const TextStyle(fontSize: 28, height: 1.1),
        ),
      ),
    );
  }
}

class _CategoryTab extends StatelessWidget {
  const _CategoryTab({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: SizedBox(
          height: 44,
          child: Center(
            child: Container(
              width: 40,
              height: 32,
              decoration: BoxDecoration(
                color: selected ? scheme.surfaceContainerHighest : null,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(
                icon,
                size: 20,
                color: selected ? scheme.onSurface : scheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Bảng nhãn dán: hàng gói (Gần đây · Mèo · Xưởng · Chữ), lưới 4 cột. Chạm là
/// gửi ngay.
class ChatStickerPicker extends ConsumerStatefulWidget {
  const ChatStickerPicker({super.key, required this.onPick});

  final ValueChanged<ChatSticker> onPick;

  @override
  ConsumerState<ChatStickerPicker> createState() => _ChatStickerPickerState();
}

class _ChatStickerPickerState extends ConsumerState<ChatStickerPicker> {
  String _pack = ChatStickers.packs.first.id;

  void _pick(ChatSticker s) {
    HapticFeedback.selectionClick();
    ref.read(chatRecentsProvider.notifier).useSticker(s.ref);
    widget.onPick(s);
  }

  Widget _grid(List<ChatSticker> items) => GridView.builder(
    shrinkWrap: true,
    physics: const NeverScrollableScrollPhysics(),
    padding: EdgeInsets.zero,
    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: 4,
      mainAxisExtent: 84,
      crossAxisSpacing: 2,
    ),
    itemCount: items.length,
    itemBuilder: (_, i) => _StickerCell(sticker: items[i], onTap: _pick),
  );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final recent = [
      for (final k in ref.watch(chatRecentsProvider).stickers)
        ?ChatStickers.fromKey(k),
    ];
    final pack = ChatStickers.packs.where((p) => p.id == _pack).firstOrNull;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Row(
            children: [
              _PackTab(
                key: const Key('chat-pack-recent'),
                label: 'Gần đây',
                selected: _pack == 'recent',
                onTap: () => setState(() => _pack = 'recent'),
                child: Icon(
                  LucideIcons.clock,
                  size: 20,
                  color: _pack == 'recent'
                      ? scheme.onSurface
                      : scheme.onSurfaceVariant,
                ),
              ),
              for (final p in ChatStickers.packs) ...[
                const SizedBox(width: 4),
                _PackTab(
                  key: ValueKey('chat-pack-${p.id}'),
                  label: p.name,
                  selected: _pack == p.id,
                  onTap: () => setState(() => _pack = p.id),
                  child: Image.asset(
                    p.stickers.first.asset,
                    width: 32,
                    height: 32,
                  ),
                ),
              ],
            ],
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.only(bottom: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (pack == null || recent.isNotEmpty) ...[
                  const _Label('Gần đây'),
                  if (recent.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(4),
                      child: Text(
                        'Nhãn dán bạn gửi sẽ hiện ở đây',
                        style: OmniType.caption.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    )
                  else
                    _grid(recent),
                ],
                if (pack != null) ...[_Label(pack.name), _grid(pack.stickers)],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _PackTab extends StatelessWidget {
  const _PackTab({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    required this.child,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          width: 48,
          height: 44,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? scheme.surfaceContainerHighest : null,
            borderRadius: BorderRadius.circular(10),
          ),
          child: child,
        ),
      ),
    );
  }
}

class _StickerCell extends StatelessWidget {
  const _StickerCell({required this.sticker, required this.onTap});

  final ChatSticker sticker;
  final ValueChanged<ChatSticker> onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Gửi nhãn dán: ${sticker.label}',
      onTap: () => onTap(sticker),
      excludeSemantics: true,
      child: InkWell(
        key: ValueKey('chat-sticker-${sticker.id}'),
        onTap: () => onTap(sticker),
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Image.asset(sticker.asset, fit: BoxFit.contain),
        ),
      ),
    );
  }
}

/// Sheet "+" của thanh cảm xúc: chọn một emoji bất kỳ để thả. Trả emoji, null
/// khi đóng.
Future<String?> showChatReactionPicker(BuildContext context) {
  return showOmniSheet<String>(
    context: context,
    builder: (sheet) => OmniSheetBody(
      header: const OmniSheetHeader(title: 'Thả cảm xúc'),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: SizedBox(
            height: 380,
            child: ChatEmojiPicker(
              onPick: (emoji) => Navigator.of(sheet).pop(emoji),
            ),
          ),
        ),
      ],
    ),
  );
}
