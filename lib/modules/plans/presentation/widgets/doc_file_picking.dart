import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../../../core/network/api_client.dart';
import '../../../../design/components/components.dart';
import '../../application/work_documents_providers.dart';
import '../../domain/work_documents.dart';

/// Nguồn tệp tải lên của Tài liệu / Tệp: chụp ảnh (nút "Chụp") hoặc chọn tệp
/// (nút "Tải lên", nhiều tệp một lần như web).
enum DocPickSource { camera, files }

/// Một tệp vừa chọn (chưa gửi) và cỡ của nó.
typedef PickedUpload = ({UploadSource file, int size});

/// Trình chọn tệp của máy; test ghi đè [docFilePickerProvider]. [multiple]
/// chỉ áp cho [DocPickSource.files].
typedef DocFilePicker =
    Future<List<PickedUpload>> Function(DocPickSource source, {bool multiple});

/// Không mở được trình chọn (từ chối quyền, máy ảnh bận…).
class DocPickError implements Exception {
  const DocPickError(this.message);
  final String message;
}

final docFilePickerProvider = Provider<DocFilePicker>((_) => _pickOnDevice);

Future<List<PickedUpload>> _pickOnDevice(
  DocPickSource source, {
  bool multiple = true,
}) async {
  try {
    if (source == DocPickSource.camera) {
      final x = await ImagePicker().pickImage(
        source: ImageSource.camera,
        imageQuality: 85,
        maxWidth: 2400,
        maxHeight: 2400,
      );
      if (x == null) return const [];
      // Web không có đường dẫn tệp: đọc byte.
      final bytes = kIsWeb ? await x.readAsBytes() : null;
      return [
        (
          file: (name: x.name, path: kIsWeb ? null : x.path, bytes: bytes),
          size: bytes?.length ?? await x.length(),
        ),
      ];
    }
    final res = await FilePicker.pickFiles(
      allowMultiple: multiple,
      withData: kIsWeb,
    );
    return [
      for (final f in res?.files ?? const <PlatformFile>[])
        if (f.bytes != null || (f.path ?? '').trim().isNotEmpty)
          (
            file: (
              name: f.name,
              path: kIsWeb ? null : f.path,
              bytes: kIsWeb ? f.bytes : null,
            ),
            size: f.size,
          ),
    ];
  } on PlatformException {
    throw DocPickError(
      source == DocPickSource.camera
          ? 'Không mở được máy ảnh — kiểm tra quyền máy ảnh trong Cài đặt.'
          : 'Không mở được trình chọn tệp — kiểm tra quyền trong Cài đặt.',
    );
  }
}

/// Chọn tệp từ [source]; bỏ (và báo) tệp vượt [maxBytes] như web
/// ("Tệp vượt quá 100 MB, không tải lên: …"). Rỗng = không còn tệp gửi.
Future<List<UploadSource>> pickUploads(
  BuildContext context,
  WidgetRef ref,
  DocPickSource source, {
  required int maxBytes,
  bool multiple = true,
}) async {
  final List<PickedUpload> picked;
  try {
    picked = await ref.read(docFilePickerProvider)(source, multiple: multiple);
  } on DocPickError catch (e) {
    if (context.mounted) showOmniToast(context, e.message);
    return const [];
  }
  if (picked.isEmpty || !context.mounted) return const [];
  final tooLarge = [
    for (final p in picked)
      if (p.size > maxBytes) p.file.name,
  ];
  if (tooLarge.isNotEmpty) {
    showOmniToast(
      context,
      'Tệp vượt quá ${maxBytes ~/ (1024 * 1024)} MB, không tải lên: '
      '${tooLarge.join(', ')}',
    );
  }
  return [
    for (final p in picked)
      if (p.size <= maxBytes) p.file,
  ];
}

/// Câu báo của một lượt tải lên Tài liệu.
String docOutcomeText(UploadOutcome o) =>
    docUploadSummary(total: o.total, failed: o.failed, reason: o.reason);

/// Câu báo của một lượt tải lên Tệp.
String driveOutcomeText(UploadOutcome o) =>
    driveUploadSummary(total: o.total, failed: o.failed, reason: o.reason);
