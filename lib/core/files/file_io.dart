import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Tệp người dùng vừa chọn, đã đọc vào bộ nhớ (bảng tính nhỏ: danh sách cây
/// của lô). Đọc cả nội dung nên chạy được cả trên bản web demo (không có
/// đường dẫn tệp).
typedef PickedBytes = ({String name, Uint8List bytes});

/// Mở trình chọn tệp của hệ điều hành, chỉ nhận [extensions]; null = người
/// dùng huỷ. Test ghi đè [bytesFilePickerProvider].
typedef BytesFilePicker =
    Future<PickedBytes?> Function({required List<String> extensions});

/// Lưu [bytes] thành tệp [fileName] (Android / iOS: hộp "Lưu vào…" của hệ
/// điều hành; web: tải xuống). Trả `false` khi người dùng huỷ.
typedef BytesFileSaver =
    Future<bool> Function({required String fileName, required Uint8List bytes});

/// Không mở được trình chọn / lưu tệp (từ chối quyền…); [message] là câu cho
/// người dùng.
class FileAccessError implements Exception {
  const FileAccessError(this.message);
  final String message;
}

final bytesFilePickerProvider = Provider<BytesFilePicker>((_) => _pickOnDevice);

final bytesFileSaverProvider = Provider<BytesFileSaver>((_) => _saveOnDevice);

Future<PickedBytes?> _pickOnDevice({required List<String> extensions}) async {
  try {
    final res = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: extensions,
      withData: true,
    );
    final f = res?.files.firstOrNull;
    final bytes = f?.bytes;
    if (f == null || bytes == null) return null;
    return (name: f.name, bytes: bytes);
  } on PlatformException {
    throw const FileAccessError(
      'Không mở được trình chọn tệp — kiểm tra quyền trong Cài đặt.',
    );
  }
}

Future<bool> _saveOnDevice({
  required String fileName,
  required Uint8List bytes,
}) async {
  try {
    final ext = fileName.contains('.') ? fileName.split('.').last : null;
    final path = await FilePicker.saveFile(
      fileName: fileName,
      bytes: bytes,
      type: ext == null ? FileType.any : FileType.custom,
      allowedExtensions: ext == null ? null : [ext],
    );
    // Web tải xuống thẳng, không trả đường dẫn.
    return kIsWeb || path != null;
  } on PlatformException {
    throw const FileAccessError(
      'Không lưu được tệp — kiểm tra quyền trong Cài đặt.',
    );
  }
}
