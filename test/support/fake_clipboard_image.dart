import 'dart:typed_data';

import 'package:omni_app/core/device/clipboard_image.dart';

/// Bộ nhớ tạm giả cho "Dán ảnh": không gọi plugin, không ghi đĩa.
class FakeClipboardImage implements ClipboardImageSource {
  FakeClipboardImage({this.hasImage = true, this.bytes});

  bool hasImage;
  Uint8List? bytes;
  int probes = 0;
  final written = <String>[];

  @override
  Future<bool> mayHaveImage() async {
    probes++;
    return hasImage;
  }

  @override
  Future<Uint8List?> readImage() async => bytes;

  /// Kết quả [shrink] trả (null = giữ nguyên) và các lượt gọi đã ghi.
  ShrunkImage? shrunk;
  final shrinkCalls = <({int length, int maxDimension, int quality})>[];

  @override
  Future<ShrunkImage?> shrink(
    Uint8List bytes, {
    required int maxDimension,
    required int quality,
  }) async {
    shrinkCalls.add((
      length: bytes.length,
      maxDimension: maxDimension,
      quality: quality,
    ));
    return shrunk;
  }

  @override
  Future<String> writeTemp(Uint8List bytes, String extension) async {
    final path = '/tmp/dan-anh-${written.length + 1}.$extension';
    written.add(path);
    return path;
  }
}

/// Đầu tệp PNG hợp lệ (đủ để nhận định dạng) + [extra] byte đệm.
Uint8List fakePng([int extra = 16]) => Uint8List.fromList([
  0x89,
  0x50,
  0x4E,
  0x47,
  0x0D,
  0x0A,
  0x1A,
  0x0A,
  ...List.filled(extra, 0),
]);
