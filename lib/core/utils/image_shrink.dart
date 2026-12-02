import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// Ảnh đã nén lại: byte JPEG + đuôi.
typedef ShrunkImage = ({Uint8List bytes, String extension});

/// Thu nhỏ cạnh dài còn ≤ [maxDimension] rồi nén JPEG chất lượng [quality] —
/// cùng kết quả với `image_picker` (`maxWidth`/`maxHeight` + `imageQuality`)
/// cho ảnh không đi qua trình chọn (ảnh dán, ảnh bàn phím chèn).
///
/// Trả null = GIỮ NGUYÊN tệp gốc: ảnh động (GIF/WebP nhiều khung — nén thành
/// JPEG thì mất chuyển động, như `image_picker` giữ nguyên GIF) hoặc không
/// giải mã được (server tự kiểm). Nền trong suốt được lót trắng (JPEG không có
/// kênh alpha). Đồng bộ và nặng: gọi trong isolate (xem `ClipboardImageSource`).
ShrunkImage? shrinkImageToJpeg(
  Uint8List bytes, {
  required int maxDimension,
  required int quality,
}) {
  try {
    final decoder = img.findDecoderForData(bytes);
    if (decoder == null) return null;
    final info = decoder.startDecode(bytes);
    if (info != null && info.numFrames > 1) return null;
    var image = info != null
        ? decoder.decodeFrame(0)
        : decoder.decode(bytes, frame: 0);
    if (image == null) return null;
    image = img.bakeOrientation(image);

    final longest = image.width > image.height ? image.width : image.height;
    if (longest > maxDimension) {
      image = image.width >= image.height
          ? img.copyResize(
              image,
              width: maxDimension,
              interpolation: img.Interpolation.average,
            )
          : img.copyResize(
              image,
              height: maxDimension,
              interpolation: img.Interpolation.average,
            );
    }
    if (image.hasAlpha) {
      final flat = img.Image(width: image.width, height: image.height)
        ..clear(img.ColorRgb8(255, 255, 255));
      image = img.compositeImage(flat, image);
    }
    return (bytes: img.encodeJpg(image, quality: quality), extension: 'jpg');
  } catch (_) {
    return null;
  }
}
