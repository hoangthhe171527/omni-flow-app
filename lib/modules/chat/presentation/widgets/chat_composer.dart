import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../application/chat_thread_controller.dart';
import '../../domain/chat_format.dart';
import '../../domain/chat_models.dart';
import 'chat_emoji_panel.dart';

/// Nén ảnh của Nhắn tin: cạnh dài ≤ 2048px, JPEG 85. Trình chọn ảnh
/// (`ChatRoomPage`) và ảnh dán / bàn phím chèn dùng CHUNG hai số này.
const kChatImageMaxDimension = 2048;
const kChatImageQuality = 85;

/// Tối đa tệp mỗi tin (API `chat.max_attachments`).
const kChatMaxAttachments = 10;

/// Một lượt gửi từ ô soạn.
class ChatCompose {
  const ChatCompose({
    required this.body,
    required this.files,
    required this.mentions,
    this.replyTo,
  });

  final String body;
  final List<ChatLocalFile> files;
  final List<String> mentions;
  final ChatReplyRef? replyTo;
}

/// Ô soạn của Nhắn tin (`.th-comp`, như `MessageComposer` của Hộp thư):
/// ⊕ đính kèm · ô "Nhắn tin" nhiều dòng · nút ↑ tròn xanh (khoá khi trống, không
/// có mic). Gõ `@` → gợi ý người trong nhóm ngay trên ô (`@tất cả` chỉ ở nhóm).
/// Đang trả lời / đang sửa: dải trên ô có vạch `accent` + ✕.
///
/// ☺ cuối ô → bảng Emoji | Nhãn dán thay bàn phím (cao như bàn phím vừa
/// thấy); nút đổi thành ⌨ để quay lại bàn phím. Nút "Quay lại" của máy đóng
/// bảng trước.
class ChatComposer extends StatefulWidget {
  const ChatComposer({
    super.key,
    required this.onSend,
    required this.onEdit,
    required this.onPickFiles,
    this.initialText = '',
    this.onChanged,
    this.onTyping,
    this.replyTo,
    this.onCancelReply,
    this.editing,
    this.onCancelEdit,
    this.members = const [],
    this.isGroup = false,
    this.myId,
    this.onSendSticker,
    this.onTypingStop,
    this.clipboard = ClipboardImageSource.platform,
  });

  final ValueChanged<ChatCompose> onSend;
  final void Function(ChatMessage message, String body) onEdit;

  /// `image` true = ảnh, false = tệp. Trả tệp đã chọn (rỗng = huỷ).
  final Future<List<ChatLocalFile>> Function(bool image) onPickFiles;
  final String initialText;
  final ValueChanged<String>? onChanged;
  final VoidCallback? onTyping;
  final ChatReplyRef? replyTo;
  final VoidCallback? onCancelReply;
  final ChatMessage? editing;
  final VoidCallback? onCancelEdit;
  final List<ChatMember> members;
  final bool isGroup;
  final String? myId;

  /// Chạm một nhãn dán = gửi ngay (trả lời đang mở đi kèm).
  final ValueChanged<ChatStickerRef>? onSendSticker;

  /// Ô vừa trống (xoá hết / đã gửi) → `typing-stop`.
  final VoidCallback? onTypingStop;

  /// Bộ nhớ tạm cho "Dán ảnh" (test thay bằng bản giả).
  final ClipboardImageSource clipboard;

  @override
  State<ChatComposer> createState() => ChatComposerState();
}

class ChatComposerState extends State<ChatComposer>
    with WidgetsBindingObserver {
  late final TextEditingController _text = TextEditingController(
    text: widget.initialText,
  );
  final _focus = FocusNode();
  final _files = <ChatLocalFile>[];
  final _mentions = <String, String>{};
  String? _mentionQuery;

  /// Bảng thay bàn phím đang mở (null = không).
  ChatPanelTab? _panel;

  /// Cao bàn phím lần cuối thấy (px logic) — bảng cao bằng nó.
  double _keyboard = 0;
  bool _searchFocused = false;
  late bool _hadText = widget.initialText.trim().isNotEmpty;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeMetrics() {
    // Đọc thẳng từ View: MediaQuery của thân Scaffold có thể đã trừ bàn phím.
    final view = View.maybeOf(context);
    if (view == null) return;
    final h = view.viewInsets.bottom / view.devicePixelRatio;
    if (h > 160 && !_searchFocused && h != _keyboard) {
      setState(() => _keyboard = h);
    }
  }

  bool get panelOpen => _panel != null;

  void _togglePanel() {
    HapticFeedback.selectionClick();
    if (_panel == null) {
      _focus.unfocus();
      setState(() => _panel = ChatPanelTab.emoji);
    } else {
      setState(() {
        _panel = null;
        _searchFocused = false;
      });
      _focus.requestFocus();
      SystemChannels.textInput.invokeMethod<void>('TextInput.show');
    }
  }

  void _closePanel() {
    if (_panel == null) return;
    setState(() {
      _panel = null;
      _searchFocused = false;
    });
  }

  /// Chèn emoji tại con trỏ (cuối ô nếu chưa có con trỏ).
  void _insert(String emoji) {
    final v = _text.value;
    final sel = v.selection.isValid
        ? v.selection
        : TextSelection.collapsed(offset: v.text.length);
    final next = v.text.replaceRange(sel.start, sel.end, emoji);
    _text.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: sel.start + emoji.length),
    );
    _changed(next);
  }

  /// ⌫ của bảng emoji: xoá một cụm ký tự trước con trỏ (một emoji ghép là
  /// một cụm).
  void _backspace() {
    final v = _text.value;
    final sel = v.selection.isValid
        ? v.selection
        : TextSelection.collapsed(offset: v.text.length);
    String next;
    int at;
    if (!sel.isCollapsed) {
      next = v.text.replaceRange(sel.start, sel.end, '');
      at = sel.start;
    } else {
      final before = v.text.substring(0, sel.start);
      if (before.isEmpty) return;
      final kept = before.characters.skipLast(1).string;
      next = kept + v.text.substring(sel.start);
      at = kept.length;
    }
    _text.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: at),
    );
    _changed(next);
  }

  @override
  void didUpdateWidget(covariant ChatComposer oldWidget) {
    super.didUpdateWidget(oldWidget);
    final editing = widget.editing;
    if (editing != null && editing.key != oldWidget.editing?.key) {
      _text.text = editing.body;
      _text.selection = TextSelection.collapsed(offset: _text.text.length);
      _focus.requestFocus();
    } else if (editing == null && oldWidget.editing != null) {
      _text.clear();
    }
    if (widget.replyTo != null && widget.replyTo?.id != oldWidget.replyTo?.id) {
      _focus.requestFocus();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  bool get _canSend =>
      _text.text.trim().isNotEmpty ||
      (_files.isNotEmpty && widget.editing == null);

  void _changed(String value) {
    widget.onChanged?.call(value);
    final has = value.trim().isNotEmpty;
    if (has) {
      widget.onTyping?.call();
    } else if (_hadText) {
      widget.onTypingStop?.call();
    }
    _hadText = has;
    _updateMention();
    setState(() {});
  }

  /// Từ ngay trước con trỏ bắt đầu bằng `@` → đang gõ tên để nhắc.
  void _updateMention() {
    final sel = _text.selection;
    final text = _text.text;
    final end = sel.isValid ? sel.baseOffset : text.length;
    final before = text.substring(0, end.clamp(0, text.length));
    final match = RegExp(r'(^|\s)@([^\s@]*)$').firstMatch(before);
    _mentionQuery = match?.group(2);
  }

  List<({String id, String name, String hint})> _suggestions() {
    final q = _mentionQuery;
    if (q == null) return const [];
    final lower = q.toLowerCase();
    final out = <({String id, String name, String hint})>[];
    if (widget.isGroup && 'tất cả'.startsWith(lower)) {
      out.add((
        id: 'all',
        name: 'tất cả',
        hint: 'Nhắc cả nhóm · ${widget.members.length} người',
      ));
    }
    for (final m in widget.members) {
      if (m.userId == widget.myId) continue;
      if (lower.isEmpty || m.name.toLowerCase().contains(lower)) {
        out.add((id: m.userId, name: m.name, hint: ''));
      }
      if (out.length >= 5) break;
    }
    return out;
  }

  void _pickMention(({String id, String name, String hint}) s) {
    final sel = _text.selection;
    final text = _text.text;
    final end = sel.isValid ? sel.baseOffset : text.length;
    final start = text.lastIndexOf('@', end - 1);
    if (start < 0) return;
    final label = s.id == 'all'
        ? '@tất cả'
        : '@${ChatFormat.shortName(s.name)}';
    final next = '${text.substring(0, start)}$label ${text.substring(end)}';
    _text.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: start + label.length + 1),
    );
    _mentions[s.id] = label;
    _mentionQuery = null;
    // Chạm gợi ý lấy mất tiêu điểm: trả lại ô soạn để gõ tiếp.
    _focus.requestFocus();
    widget.onChanged?.call(next);
    setState(() {});
  }

  void _send() {
    if (!_canSend) return;
    HapticFeedback.selectionClick();
    final body = _text.text.trim();
    final editing = widget.editing;
    if (editing != null) {
      widget.onEdit(editing, body);
    } else {
      // Chỉ giữ người còn được nhắc trong chữ cuối cùng.
      final mentions = [
        for (final e in _mentions.entries)
          if (body.contains(e.value)) e.key,
      ];
      widget.onSend(
        ChatCompose(
          body: body,
          // Album trên, thẻ tệp dưới (vẫn một tin).
          files: [
            ..._files.where((f) => f.image),
            ..._files.where((f) => !f.image),
          ],
          mentions: mentions,
          replyTo: widget.replyTo,
        ),
      );
    }
    // Xoá NGAY (đồng bộ): chạm đúp vào ↑ không gửi lần hai.
    _text.clear();
    _files.clear();
    _mentions.clear();
    _mentionQuery = null;
    _hadText = false;
    widget.onTypingStop?.call();
    widget.onChanged?.call('');
    setState(() {});
  }

  Future<void> _attach() async {
    final pick = await showOmniSheet<bool>(
      context: context,
      builder: (sheet) => OmniSheetBody(
        header: const OmniSheetHeader(title: 'Đính kèm'),
        children: [
          OmniGroupSection(
            children: [
              OmniGroupRow(
                icon: LucideIcons.image,
                title: 'Ảnh',
                onTap: () => Navigator.of(sheet).pop(true),
              ),
              OmniGroupRow(
                icon: LucideIcons.paperclip,
                title: 'Tệp',
                onTap: () => Navigator.of(sheet).pop(false),
              ),
            ],
          ),
        ],
      ),
    );
    if (pick == null) return;
    await _pickInto(pick);
  }

  Future<void> _pickInto(bool image) async {
    final files = await widget.onPickFiles(image);
    if (!mounted || files.isEmpty) return;
    addFiles(files);
  }

  /// Thêm tệp vào khay. Quá [kChatMaxAttachments]: nhận các tệp đầu, báo số
  /// đã bỏ, giữ nguyên những gì đã chọn.
  @visibleForTesting
  void addFiles(List<ChatLocalFile> files) {
    final room = (kChatMaxAttachments - _files.length).clamp(0, files.length);
    final dropped = files.length - room;
    setState(() => _files.addAll(files.take(room)));
    if (dropped > 0) {
      final noun = files.every((f) => f.image) ? 'ảnh' : 'tệp';
      showOmniToast(
        null,
        'Tối đa $kChatMaxAttachments $noun mỗi tin · Đã bỏ $dropped $noun',
        messenger: ScaffoldMessenger.maybeOf(context),
      );
    }
  }

  /// Ảnh trong khay đổi thứ tự (kéo giữ). Ảnh luôn đứng trước tệp khác.
  void _reorderImages(int from, int to) {
    final images = _files.where((f) => f.image).toList();
    final others = _files.where((f) => !f.image).toList();
    images.insert(to, images.removeAt(from));
    setState(() {
      _files
        ..clear()
        ..addAll([...images, ...others]);
    });
  }

  /// Dán / bàn phím chèn ảnh: chỉ khi soạn tin mới (sửa tin không kèm tệp).
  bool get _canPasteImage => widget.editing == null;

  Future<void> _pasteImage() => _acceptPasted(widget.clipboard.readImage);

  void _keyboardImage(KeyboardInsertedContent content) => unawaited(
    _acceptPasted(() async => content.data, mimeType: content.mimeType),
  );

  /// Ảnh dán → tệp tạm → khay chờ gửi như ảnh chọn từ thư viện. Lỗi (không có
  /// ảnh, vượt 25MB, sai định dạng) → toast, không thêm gì.
  Future<void> _acceptPasted(
    Future<Uint8List?> Function() read, {
    String? mimeType,
  }) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (_files.length >= kChatMaxAttachments) {
      showOmniToast(null, 'Mỗi tin tối đa 10 tệp.', messenger: messenger);
      return;
    }
    try {
      final image = await omniSavePastedImage(
        await read(),
        source: widget.clipboard,
        maxDimension: kChatImageMaxDimension,
        quality: kChatImageQuality,
        mimeType: mimeType,
      );
      if (!mounted || !_canPasteImage || _files.length >= kChatMaxAttachments) {
        return;
      }
      setState(
        () => _files.add(
          ChatLocalFile(path: image.path, name: image.name, image: true),
        ),
      );
    } on OmniPasteImageError catch (e) {
      showOmniToast(null, e.message, messenger: messenger);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final suggestions = _suggestions();
    final reply = widget.replyTo;
    final editing = widget.editing;
    final safeBottom = MediaQuery.viewPaddingOf(context).bottom;
    final panelHeight = _searchFocused
        ? 156.0
        : (_keyboard > 0 ? _keyboard - safeBottom : 300.0).clamp(240.0, 420.0);

    return PopScope(
      canPop: _panel == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _closePanel();
      },
      child: Material(
        color: scheme.surface,
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border(
              top: BorderSide(color: scheme.outlineVariant, width: .5),
            ),
          ),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (suggestions.isNotEmpty)
                  _MentionList(items: suggestions, onPick: _pickMention),
                if (editing != null)
                  _Strip(
                    title: 'Sửa tin',
                    body: editing.body,
                    onClose: widget.onCancelEdit,
                  )
                else if (reply != null)
                  _Strip(
                    title: 'Trả lời ${reply.senderName}',
                    body: reply.preview,
                    onClose: widget.onCancelReply,
                  ),
                if (_files.any((f) => f.image))
                  ChatMediaTray(
                    images: [..._files.where((f) => f.image)],
                    total: _files.length,
                    onRemove: (f) => setState(() => _files.remove(f)),
                    onReorder: _reorderImages,
                    onAdd: _files.length < kChatMaxAttachments
                        ? () => unawaited(_pickInto(true))
                        : null,
                  ),
                if (_files.any((f) => !f.image))
                  SizedBox(
                    height: 44,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
                      children: [
                        for (final f in _files.where((f) => !f.image))
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: InputChipLike(
                              label: f.name,
                              icon: f.image
                                  ? LucideIcons.image
                                  : LucideIcons.fileText,
                              onRemove: () => setState(() => _files.remove(f)),
                            ),
                          ),
                      ],
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(6, 6, 8, 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      if (editing == null)
                        IconButton(
                          key: const Key('chat-attach'),
                          tooltip: 'Đính kèm',
                          onPressed: _attach,
                          icon: Icon(
                            LucideIcons.circlePlus,
                            color: scheme.onSurfaceVariant,
                          ),
                        )
                      else
                        const SizedBox(width: 8),
                      Expanded(
                        child: Container(
                          constraints: const BoxConstraints(minHeight: 40),
                          padding: const EdgeInsets.only(left: 14),
                          decoration: BoxDecoration(
                            color: scheme.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          alignment: Alignment.centerLeft,
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Expanded(child: _field(scheme)),
                              _PanelToggle(
                                open: _panel != null,
                                onTap: _togglePanel,
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      _SendButton(
                        enabled: _canSend,
                        editing: editing != null,
                        onTap: _send,
                      ),
                    ],
                  ),
                ),
                if (_panel != null)
                  ChatEmojiPanel(
                    height: panelHeight,
                    initialTab: _panel!,
                    onEmoji: _insert,
                    onBackspace: _backspace,
                    onSearchFocus: (f) => setState(() => _searchFocused = f),
                    onSticker: editing != null || widget.onSendSticker == null
                        ? null
                        : (s) => widget.onSendSticker!(s.ref),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _field(ColorScheme scheme) => TextField(
    key: const Key('chat-input'),
    controller: _text,
    focusNode: _focus,
    minLines: 1,
    maxLines: 5,
    maxLength: 4000,
    onChanged: _changed,
    onTap: _closePanel,
    contextMenuBuilder: omniPasteImageMenu(
      enabled: _canPasteImage,
      source: widget.clipboard,
      onPaste: () => unawaited(_pasteImage()),
    ),
    contentInsertionConfiguration: omniKeyboardImageInsertion(
      enabled: _canPasteImage,
      onContent: _keyboardImage,
    ),
    textCapitalization: TextCapitalization.sentences,
    style: OmniChatType.message.copyWith(color: scheme.onSurface),
    decoration: InputDecoration(
      hintText: 'Nhắn tin',
      counterText: '',
      isDense: true,
      filled: false,
      border: InputBorder.none,
      enabledBorder: InputBorder.none,
      focusedBorder: InputBorder.none,
      contentPadding: const EdgeInsets.symmetric(vertical: 9),
      hintStyle: OmniChatType.message.copyWith(color: scheme.onSurfaceVariant),
    ),
  );
}

/// ☺ / ⌨ cuối ô soạn: mở bảng emoji + nhãn dán, hoặc quay lại bàn phím.
class _PanelToggle extends StatelessWidget {
  const _PanelToggle({required this.open, required this.onTap});

  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return IconButton(
      key: const Key('chat-emoji-toggle'),
      tooltip: open ? 'Bàn phím' : 'Biểu tượng cảm xúc, nhãn dán',
      onPressed: onTap,
      constraints: const BoxConstraints(minWidth: 44, minHeight: 40),
      padding: EdgeInsets.zero,
      icon: Icon(
        open ? LucideIcons.keyboard : LucideIcons.smile,
        size: 22,
        color: scheme.onSurfaceVariant,
      ),
    );
  }
}

class _SendButton extends StatelessWidget {
  const _SendButton({
    required this.enabled,
    required this.editing,
    required this.onTap,
  });

  final bool enabled;
  final bool editing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fill = enabled
        ? OmniColors.primaryFillOf(context)
        : scheme.surfaceContainerHighest;
    return Semantics(
      button: true,
      enabled: enabled,
      label: editing ? 'Lưu tin đã sửa' : 'Gửi',
      excludeSemantics: true,
      child: SizedBox.square(
        dimension: 44,
        child: Center(
          child: Material(
            key: const Key('chat-send'),
            color: fill,
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: enabled ? onTap : null,
              child: SizedBox.square(
                dimension: 34,
                child: Icon(
                  editing ? LucideIcons.check : LucideIcons.arrowUp,
                  size: 20,
                  color: enabled ? Colors.white : scheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Dải "Trả lời …" / "Sửa tin" trên ô soạn: vạch trái `accent` (không
/// `chatPrimary` — sửa C4 của Hộp thư) + ✕.
class _Strip extends StatelessWidget {
  const _Strip({required this.title, required this.body, this.onClose});

  final String title;
  final String body;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 4, 0),
      child: Row(
        children: [
          Container(width: 3, height: 34, color: scheme.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: OmniChatType.meta.copyWith(
                    color: scheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  body,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: OmniChatType.meta.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Bỏ',
            onPressed: onClose,
            icon: Icon(LucideIcons.x, size: 18, color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

/// Lớp gợi ý @nhắc tên ngay trên ô soạn (`.cn-mention`): dòng 52, avatar 32.
class _MentionList extends StatelessWidget {
  const _MentionList({required this.items, required this.onPick});

  final List<({String id, String name, String hint})> items;
  final ValueChanged<({String id, String name, String hint})> onPick;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
      child: Material(
        color: scheme.surface,
        elevation: 0,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: scheme.outlineVariant, width: .5),
        ),
        child: Semantics(
          label: 'Gợi ý nhắc tên',
          container: true,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final s in items)
                InkWell(
                  key: ValueKey('chat-mention-${s.id}'),
                  onTap: () => onPick(s),
                  child: SizedBox(
                    height: 52,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: Row(
                        children: [
                          if (s.id == 'all')
                            Container(
                              width: 32,
                              height: 32,
                              decoration: BoxDecoration(
                                color: scheme.surfaceContainerHighest,
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                LucideIcons.atSign,
                                size: 18,
                                color: scheme.onSurfaceVariant,
                              ),
                            )
                          else
                            OmniAvatar(
                              name: s.name,
                              size: 32,
                              borderRadius: 999,
                            ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  s.id == 'all' ? '@tất cả' : s.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: OmniType.bodyStrong.copyWith(
                                    color: scheme.onSurface,
                                  ),
                                ),
                                if (s.hint.isNotEmpty)
                                  Text(
                                    s.hint,
                                    style: OmniType.caption.copyWith(
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Viên tệp đang chờ gửi: icon + tên 1 dòng + ✕ (chạm cả viên để bỏ).
class InputChipLike extends StatelessWidget {
  const InputChipLike({
    super.key,
    required this.label,
    required this.icon,
    required this.onRemove,
  });

  final String label;
  final IconData icon;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: 'Bỏ tệp $label',
      excludeSemantics: true,
      child: Material(
        color: scheme.surfaceContainerHighest,
        shape: const StadiumBorder(),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onRemove,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  icon,
                  size: OmniIconSize.sm,
                  color: scheme.onSurfaceVariant,
                ),
                const SizedBox(width: 6),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 160),
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: OmniType.caption.copyWith(color: scheme.onSurface),
                  ),
                ),
                const SizedBox(width: 4),
                Icon(LucideIcons.x, size: 14, color: scheme.onSurfaceVariant),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Khay ảnh chờ gửi (duyệt 02/12/2026, `nhieu-anh.html` mục 2): ô 64 bo 10
/// cuộn ngang, ✕ góc (vùng chạm 44), giữ một ô để kéo đổi thứ tự, ô "+" thêm
/// ảnh, đếm "x/10".
class ChatMediaTray extends StatelessWidget {
  const ChatMediaTray({
    super.key,
    required this.images,
    required this.total,
    required this.onRemove,
    required this.onReorder,
    this.onAdd,
  });

  final List<ChatLocalFile> images;

  /// Số tệp cả tin (ảnh + tệp khác) — đếm theo giới hạn mỗi tin.
  final int total;
  final ValueChanged<ChatLocalFile> onRemove;
  final void Function(int from, int to) onReorder;
  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      key: const Key('chat-tray'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 80,
          child: ReorderableListView.builder(
            scrollDirection: Axis.horizontal,
            buildDefaultDragHandles: false,
            padding: const EdgeInsets.fromLTRB(12, 2, 12, 0),
            itemCount: images.length,
            onReorderItem: onReorder,
            proxyDecorator: (child, _, animation) => AnimatedBuilder(
              animation: animation,
              child: child,
              builder: (context, child) {
                final t = Curves.easeOut.transform(animation.value);
                return Transform.rotate(
                  angle: -0.05 * t,
                  child: Transform.scale(
                    scale: 1 + .06 * t,
                    child: Material(color: Colors.transparent, child: child),
                  ),
                );
              },
            ),
            itemBuilder: (context, i) => ReorderableDelayedDragStartListener(
              key: ObjectKey(images[i]),
              index: i,
              child: _TrayTile(
                file: images[i],
                index: i,
                onRemove: () => onRemove(images[i]),
              ),
            ),
            footer: onAdd == null
                ? null
                : Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Semantics(
                      button: true,
                      label: 'Thêm ảnh',
                      excludeSemantics: true,
                      child: InkWell(
                        key: const Key('chat-tray-add'),
                        onTap: onAdd,
                        borderRadius: BorderRadius.circular(10),
                        child: SizedBox(
                          width: 64,
                          child: OmniDashedBox(
                            height: 64,
                            radius: 10,
                            strokeWidth: 1,
                            color: scheme.onSurfaceVariant,
                            fill: Colors.transparent,
                            child: Center(
                              child: Icon(
                                LucideIcons.plus,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  images.length > 1 ? 'Giữ ảnh để đổi thứ tự' : '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: OmniType.caption.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
              Text(
                '$total/$kChatMaxAttachments',
                key: const Key('chat-tray-count'),
                style: OmniType.caption.copyWith(
                  color: scheme.onSurface,
                  fontWeight: FontWeight.w600,
                  fontFeatures: OmniType.tabular,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _TrayTile extends StatelessWidget {
  const _TrayTile({
    required this.file,
    required this.index,
    required this.onRemove,
  });

  final ChatLocalFile file;
  final int index;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: 72,
      height: 76,
      child: Stack(
        children: [
          Positioned(
            left: 0,
            top: 10,
            width: 64,
            height: 64,
            child: Semantics(
              image: true,
              label: 'Ảnh ${index + 1}: ${file.name}',
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Image.file(
                  File(file.path),
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => ColoredBox(
                    color: scheme.surfaceContainerHighest,
                    child: Icon(
                      LucideIcons.image,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            ),
          ),
          // ✕ nhìn 24 ở góc, vùng chạm 44.
          Positioned(
            left: 28,
            top: 0,
            width: 44,
            height: 44,
            child: Semantics(
              button: true,
              label: 'Bỏ ảnh ${index + 1}',
              excludeSemantics: true,
              child: GestureDetector(
                key: ValueKey('chat-tray-remove-$index'),
                behavior: HitTestBehavior.opaque,
                onTap: onRemove,
                child: Padding(
                  padding: const EdgeInsets.only(left: 18, top: 4),
                  child: Align(
                    alignment: Alignment.topLeft,
                    child: Container(
                      width: 24,
                      height: 24,
                      decoration: BoxDecoration(
                        color: const Color(0xB3000000),
                        shape: BoxShape.circle,
                        border: Border.all(color: scheme.surface, width: 2),
                      ),
                      child: const Icon(
                        LucideIcons.x,
                        size: 12,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
