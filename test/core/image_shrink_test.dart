import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:omni_app/core/utils/image_shrink.dart';

/// Ảnh dán / bàn phím chèn: thu nhỏ + nén JPEG như `image_picker`.
void main() {
  img.Image solid(int w, int h, {int channels = 3}) =>
      img.Image(width: w, height: h, numChannels: channels)
        ..clear(img.ColorRgba8(40, 120, 200, channels == 4 ? 0 : 255));

  test('ảnh lớn (PNG 3000×1200) → JPEG cạnh dài 2048, giữ tỉ lệ', () {
    final png = img.encodePng(solid(3000, 1200));
    final out = shrinkImageToJpeg(png, maxDimension: 2048, quality: 85)!;
    expect(out.extension, 'jpg');
    final back = img.decodeJpg(out.bytes)!;
    expect(back.width, 2048);
    expect(back.height, closeTo(819, 1));
  });

  test('ảnh dọc → cạnh dài là chiều cao', () {
    final png = img.encodePng(solid(800, 2400));
    final back = img.decodeJpg(
      shrinkImageToJpeg(png, maxDimension: 1600, quality: 75)!.bytes,
    )!;
    expect(back.height, 1600);
    expect(back.width, closeTo(533, 1));
  });

  test('ảnh nhỏ → không phóng to, vẫn nén JPEG', () {
    final png = img.encodePng(solid(120, 80));
    final back = img.decodeJpg(
      shrinkImageToJpeg(png, maxDimension: 2048, quality: 85)!.bytes,
    )!;
    expect((back.width, back.height), (120, 80));
  });

  test('nền trong suốt → lót trắng', () {
    final png = img.encodePng(solid(10, 10, channels: 4));
    final back = img.decodeJpg(
      shrinkImageToJpeg(png, maxDimension: 2048, quality: 85)!.bytes,
    )!;
    final p = back.getPixel(5, 5);
    expect(p.r, greaterThan(240));
    expect(p.g, greaterThan(240));
    expect(p.b, greaterThan(240));
  });

  test('GIF động → null (giữ nguyên tệp gốc)', () {
    final anim = solid(3000, 3000)
      ..addFrame(solid(3000, 3000)..clear(img.ColorRgb8(255, 0, 0)));
    final gif = img.encodeGif(anim);
    expect(shrinkImageToJpeg(gif, maxDimension: 2048, quality: 85), isNull);
  });

  test('GIF một khung → nén JPEG như ảnh thường', () {
    final gif = img.encodeGif(solid(50, 40));
    expect(
      shrinkImageToJpeg(gif, maxDimension: 2048, quality: 85)?.extension,
      'jpg',
    );
  });

  test('không giải mã được → null', () {
    final junk = img.encodePng(solid(4, 4)).sublist(0, 20);
    expect(shrinkImageToJpeg(junk, maxDimension: 2048, quality: 85), isNull);
  });
}
