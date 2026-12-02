import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:pasteboard/pasteboard.dart';
import 'package:path_provider/path_provider.dart';

import '../utils/image_shrink.dart';

export '../utils/image_shrink.dart' show ShrunkImage;

/// Cửa vào bộ nhớ tạm cho ẢNH — tách sau một giao diện để test thay được (test
/// không gọi plugin thật).
///
/// [mayHaveImage] phải RẺ và KHÔNG đọc nội dung: đọc nội dung bộ nhớ tạm trên
/// iOS 16+ bật hộp "Cho phép dán?", trên Android 12+ bật thông báo "đã dán từ
/// bộ nhớ tạm". Vì vậy chỉ hỏi "có chữ không" (`Clipboard.hasStrings` — iOS
/// `hasStrings`, Android `getPrimaryClipDescription`, đều không đọc nội dung):
/// không có chữ thì CÓ THỂ là ảnh. Nội dung chỉ được đọc ở [readImage], khi
/// người dùng đã chạm "Dán ảnh".
abstract interface class ClipboardImageSource {
  /// Bộ nhớ tạm có thể đang giữ ảnh (không có chữ).
  Future<bool> mayHaveImage();

  /// Byte ảnh trong bộ nhớ tạm; null khi không có ảnh hoặc đọc lỗi.
  Future<Uint8List?> readImage();

  /// Ghi [bytes] ra một tệp tạm đuôi [extension] → đường dẫn tệp.
  Future<String> writeTemp(Uint8List bytes, String extension);

  /// Thu nhỏ + nén JPEG như trình chọn ảnh ([shrinkImageToJpeg]); null = giữ
  /// nguyên (ảnh động, không giải mã được). Bản thật chạy ngoài luồng giao
  /// diện (`compute`): giải mã ảnh 12MP mất cả giây.
  Future<ShrunkImage?> shrink(
    Uint8List bytes, {
    required int maxDimension,
    required int quality,
  });

  /// Bản chạy thật: gói `pasteboard` + thư mục tạm của máy.
  static const ClipboardImageSource platform = _PasteboardImageSource();
}

class _PasteboardImageSource implements ClipboardImageSource {
  const _PasteboardImageSource();

  @override
  Future<bool> mayHaveImage() async {
    try {
      return !await Clipboard.hasStrings();
    } catch (_) {
      return false;
    }
  }

  @override
  Future<Uint8List?> readImage() async {
    try {
      final bytes = await Pasteboard.image;
      return bytes == null || bytes.isEmpty ? null : bytes;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<String> writeTemp(Uint8List bytes, String extension) async {
    Directory dir;
    try {
      dir = await getTemporaryDirectory();
    } catch (_) {
      dir = Directory.systemTemp;
    }
    final name = 'dan-anh-${DateTime.now().microsecondsSinceEpoch}.$extension';
    final file = File('${dir.path}${Platform.pathSeparator}$name');
    await file.writeAsBytes(bytes, flush: true);
    return file.path;
  }

  @override
  Future<ShrunkImage?> shrink(
    Uint8List bytes, {
    required int maxDimension,
    required int quality,
  }) async {
    try {
      return await compute(_shrink, (
        bytes: bytes,
        maxDimension: maxDimension,
        quality: quality,
      ));
    } catch (_) {
      return null;
    }
  }
}

ShrunkImage? _shrink(({Uint8List bytes, int maxDimension, int quality}) job) =>
    shrinkImageToJpeg(
      job.bytes,
      maxDimension: job.maxDimension,
      quality: job.quality,
    );
