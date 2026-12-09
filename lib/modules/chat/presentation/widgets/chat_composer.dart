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

part 'chat_composer_widgets.dart';
part 'chat_media_tray.dart';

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
