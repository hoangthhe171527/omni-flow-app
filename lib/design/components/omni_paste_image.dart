import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../core/device/clipboard_image.dart';

export '../../core/device/clipboard_image.dart' show ClipboardImageSource;

/// Dán ảnh vào ô soạn (Nhắn tin, Hộp thư) — hai đường vào, một đường ra:
///
/// * Menu ngữ cảnh của ô ([omniPasteImageMenu]): thêm "Dán ảnh" cạnh các mục
///   hệ thống khi bộ nhớ tạm có thể đang giữ ảnh.
/// * Bàn phím Android chèn ảnh ([omniKeyboardImageInsertion]): Gboard dán ảnh
///   từ khay nhớ tạm, GIF / nhãn của bàn phím.
///
/// Cả hai đi qua [omniSavePastedImage]: kiểm byte, cỡ, định dạng → tệp tạm.
/// Ô soạn nhận [OmniPastedImage] rồi đưa vào khay ảnh chờ gửi như ảnh chọn từ
/// thư viện.

/// Trần cỡ tệp mặc định — bằng trần tải lên của Nhắn tin và Hộp thư (25MB).
const omniPasteImageMaxBytes = 25 * 1024 * 1024;

/// Định dạng ảnh nhận (bàn phím được báo đúng danh sách này).
const omniPasteImageMimeTypes = <String>[
  'image/png',
  'image/jpeg',
  'image/gif',
  'image/webp',
];

/// Ảnh đã dán, đã ghi ra tệp tạm.
class OmniPastedImage {
  const OmniPastedImage({
    required this.path,
    required this.name,
    required this.size,
  });

  final String path;
  final String name;
  final int size;
}

/// Lỗi dán ảnh, viết sẵn thành câu cho người dùng.
class OmniPasteImageError implements Exception {
  const OmniPasteImageError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Đuôi tệp theo byte đầu (đáng tin hơn MIME bàn phím khai), rồi theo
/// [mimeType]. Null = không phải png / jpg / gif / webp.
String? omniPastedImageExtension(Uint8List bytes, {String? mimeType}) {
  bool at(int offset, List<int> sig) {
    if (bytes.length < offset + sig.length) return false;
    for (var i = 0; i < sig.length; i++) {
      if (bytes[offset + i] != sig[i]) return false;
    }
    return true;
  }

  if (at(0, const [0x89, 0x50, 0x4E, 0x47])) return 'png';
  if (at(0, const [0xFF, 0xD8, 0xFF])) return 'jpg';
  if (at(0, const [0x47, 0x49, 0x46, 0x38])) return 'gif';
  if (at(0, const [0x52, 0x49, 0x46, 0x46]) &&
      at(8, const [0x57, 0x45, 0x42, 0x50])) {
    return 'webp';
  }
  return switch (mimeType?.toLowerCase()) {
    'image/png' => 'png',
    'image/jpeg' || 'image/jpg' => 'jpg',
    'image/gif' => 'gif',
    'image/webp' => 'webp',
    _ => null,
  };
}

/// Kiểm [bytes], thu nhỏ + nén JPEG như trình chọn ảnh ([maxDimension],
/// [quality] — truyền ĐÚNG tham số trình chọn của ô soạn đó; ảnh động giữ
/// nguyên), rồi ghi ra tệp tạm. Ném [OmniPasteImageError] khi không có ảnh,
/// sai định dạng, ảnh (sau nén) vượt [maxBytes] hoặc ghi tệp lỗi.
Future<OmniPastedImage> omniSavePastedImage(
  Uint8List? bytes, {
  required ClipboardImageSource source,
  required int maxDimension,
  required int quality,
  String? mimeType,
  int maxBytes = omniPasteImageMaxBytes,
}) async {
  if (bytes == null || bytes.isEmpty) {
    throw const OmniPasteImageError('Bộ nhớ tạm không có ảnh.');
  }
  var ext = omniPastedImageExtension(bytes, mimeType: mimeType);
  if (ext == null) {
    throw const OmniPasteImageError('Định dạng ảnh này không gửi được.');
  }
  final shrunk = await source.shrink(
    bytes,
    maxDimension: maxDimension,
    quality: quality,
  );
  if (shrunk != null) {
    bytes = shrunk.bytes;
    ext = shrunk.extension;
  }
  if (bytes.length > maxBytes) {
    throw OmniPasteImageError(
      'Ảnh vượt ${(maxBytes / (1024 * 1024)).round()}MB, không gửi được.',
    );
  }
  final String path;
  try {
    path = await source.writeTemp(bytes, ext);
  } catch (_) {
    throw const OmniPasteImageError('Không đọc được ảnh. Thử lại.');
  }
  final name = path.split(RegExp(r'[\\/]')).last;
  return OmniPastedImage(path: path, name: name, size: bytes.length);
}

/// `contextMenuBuilder` cho ô soạn: giữ nguyên mục hệ thống (Cắt / Chép / Dán /
/// Chọn hết) và thêm "Dán ảnh" khi [enabled] và [source] báo bộ nhớ tạm có
/// thể đang giữ ảnh. Dò lúc menu MỞ (builder đồng bộ nên mục hiện sau một
/// nhịp, như mục Dán của Flutter).
EditableTextContextMenuBuilder omniPasteImageMenu({
  required bool enabled,
  required ClipboardImageSource source,
  required VoidCallback onPaste,
}) {
  return (context, editable) => _PasteImageMenu(
    editable: editable,
    enabled: enabled,
    source: source,
    onPaste: onPaste,
  );
}

/// Cấu hình bàn phím chèn ảnh (Android). Null khi [enabled] tắt — bàn phím
/// không được mời gửi ảnh.
ContentInsertionConfiguration? omniKeyboardImageInsertion({
  required bool enabled,
  required ValueChanged<KeyboardInsertedContent> onContent,
}) {
  if (!enabled) return null;
  return ContentInsertionConfiguration(
    allowedMimeTypes: omniPasteImageMimeTypes,
    onContentInserted: onContent,
  );
}

class _PasteImageMenu extends StatefulWidget {
  const _PasteImageMenu({
    required this.editable,
    required this.enabled,
    required this.source,
    required this.onPaste,
  });

  final EditableTextState editable;
  final bool enabled;
  final ClipboardImageSource source;
  final VoidCallback onPaste;

  @override
  State<_PasteImageMenu> createState() => _PasteImageMenuState();
}

class _PasteImageMenuState extends State<_PasteImageMenu> {
  bool _hasImage = false;

  @override
  void initState() {
    super.initState();
    if (widget.enabled) _probe();
  }

  Future<void> _probe() async {
    final has = await widget.source.mayHaveImage();
    if (mounted && has != _hasImage) setState(() => _hasImage = has);
  }

  @override
  Widget build(BuildContext context) {
    final items = List.of(widget.editable.contextMenuButtonItems);
    if (widget.enabled && _hasImage) {
      // Ngay sau Cắt / Chép / Dán (cụm bộ nhớ tạm); không có thì đứng đầu.
      var at = 0;
      for (var i = 0; i < items.length; i++) {
        final type = items[i].type;
        if (type == ContextMenuButtonType.cut ||
            type == ContextMenuButtonType.copy ||
            type == ContextMenuButtonType.paste) {
          at = i + 1;
        }
      }
      items.insert(
        at,
        ContextMenuButtonItem(
          label: 'Dán ảnh',
          onPressed: () {
            widget.editable.hideToolbar();
            widget.onPaste();
          },
        ),
      );
    }
    return AdaptiveTextSelectionToolbar.buttonItems(
      anchors: widget.editable.contextMenuAnchors,
      buttonItems: items,
    );
  }
}
