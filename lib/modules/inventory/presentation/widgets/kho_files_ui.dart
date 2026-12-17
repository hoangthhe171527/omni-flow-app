import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/utils/web_url.dart';
import '../../../../design/components/components.dart';
import '../../application/kho_providers.dart';
import 'inventory_ui.dart';

/// Nguồn tệp đính kèm (Kho Đợt 4): chụp ảnh (biên bản), thư viện ảnh, ảnh hoặc
/// video trong thư viện (bảo hành), tệp.
enum KhoPickSource { camera, gallery, media, file }

/// Tệp vừa chọn trên máy (chưa tải lên).
typedef KhoPickedFile = ({String path, String name});

/// Trình chọn tệp của hệ điều hành; test ghi đè [khoFilePickerProvider].
typedef KhoFilePicker = Future<KhoPickedFile?> Function(KhoPickSource source);

/// Trình chọn không mở được (từ chối quyền, máy ảnh bận…); [message] là câu
/// cho người dùng.
class KhoPickError implements Exception {
  const KhoPickError(this.message);
  final String message;
}

final khoFilePickerProvider = Provider<KhoFilePicker>((_) => _pickOnDevice);

/// Trần `POST /kho/files` (`max:10240` KB).
const khoFileMaxBytes = 10 * 1024 * 1024;

Future<KhoPickedFile?> _pickOnDevice(KhoPickSource source) async {
  try {
    if (source == KhoPickSource.file) {
      final res = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const [
          'pdf',
          'jpg',
          'jpeg',
          'png',
          'webp',
          'heic',
          'doc',
          'docx',
          'xls',
          'xlsx',
        ],
      );
      final f = res?.files.firstOrNull;
      final path = f?.path;
      if (f == null || path == null || path.trim().isEmpty) return null;
      return (path: path, name: f.name);
    }
    final x = source == KhoPickSource.media
        ? await ImagePicker().pickMedia(
            imageQuality: 85,
            maxWidth: 2400,
            maxHeight: 2400,
          )
        : await ImagePicker().pickImage(
            source: source == KhoPickSource.camera
                ? ImageSource.camera
                : ImageSource.gallery,
            imageQuality: 85,
            maxWidth: 2400,
            maxHeight: 2400,
          );
    return x == null ? null : (path: x.path, name: x.name);
  } on PlatformException {
    throw KhoPickError(
      source == KhoPickSource.camera
          ? 'Không mở được máy ảnh — kiểm tra quyền máy ảnh trong Cài đặt.'
          : 'Không mở được trình chọn tệp — kiểm tra quyền trong Cài đặt.',
    );
  }
}

/// Hỏi nguồn tệp ("Thêm" của nhóm tệp): Chụp ảnh · Chọn ảnh · Chọn tệp.
/// [media]: chỉ ảnh và video.
Future<KhoPickSource?> showKhoFileSource(
  BuildContext context, {
  bool media = false,
}) async => (await showInvOptions<KhoPickSource>(
  context: context,
  title: media ? 'Thêm ảnh, video' : 'Thêm tệp',
  options: [
    (KhoPickSource.camera, 'Chụp ảnh'),
    if (media)
      (KhoPickSource.media, 'Chọn ảnh, video')
    else ...[
      (KhoPickSource.gallery, 'Chọn ảnh'),
      (KhoPickSource.file, 'Chọn tệp'),
    ],
  ],
))?.value;

/// Chọn một tệp từ [source] (chưa tải). Bỏ chọn → null; trình chọn lỗi hoặc
/// tệp quá 10 MB → toast rồi null.
Future<KhoPickedFile?> pickKhoFile(
  BuildContext context,
  WidgetRef ref,
  KhoPickSource source,
) async {
  final KhoPickedFile? picked;
  try {
    picked = await ref.read(khoFilePickerProvider)(source);
  } on KhoPickError catch (e) {
    if (context.mounted) InvUi.toast(context, e.message);
    return null;
  }
  if (picked == null || !context.mounted) return null;
  final size = _sizeOf(picked.path);
  if (size != null && size > khoFileMaxBytes) {
    InvUi.toast(context, 'Tệp lớn hơn 10 MB, chọn tệp nhỏ hơn.');
    return null;
  }
  return picked;
}

/// Tải tệp đã chọn lên `/kho/files`; lỗi (mất mạng, 422, không quyền) báo
/// bằng toast rồi trả null.
Future<KhoFile?> uploadKhoFile(
  BuildContext context,
  WidgetRef ref,
  KhoPickedFile picked,
) async {
  try {
    return await ref
        .read(khoDot4ActionsProvider)
        .upload(picked.path, filename: picked.name);
  } catch (e) {
    if (context.mounted) InvUi.toast(context, InvUi.error(e));
    return null;
  }
}

/// [pickKhoFile] rồi [uploadKhoFile].
Future<KhoFile?> pickAndUploadKhoFile(
  BuildContext context,
  WidgetRef ref,
  KhoPickSource source,
) async {
  final picked = await pickKhoFile(context, ref, source);
  if (picked == null || !context.mounted) return null;
  return uploadKhoFile(context, ref, picked);
}

int? _sizeOf(String path) {
  try {
    return File(path).lengthSync();
  } on Object {
    return null;
  }
}

/// Mở tệp bằng trình xem của máy (trình duyệt / ứng dụng PDF).
Future<void> openKhoFile(BuildContext context, KhoFile f) async {
  final uri = webUriOrNull(f.resolvedUrl);
  var ok = false;
  if (uri != null) {
    try {
      ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } on Object {
      ok = false;
    }
  }
  if (!ok && context.mounted) InvUi.toast(context, 'Không mở được tệp.');
}

/// Một dòng tệp (artifact app-0412 › Phiếu ĐC, Tệp lô): ô icon, tên (≤ 2
/// dòng), "PDF · 210 KB" (+ ngày tải ở tệp lô), nhãn loại bên phải.
class KhoFileRow extends StatelessWidget {
  const KhoFileRow({
    super.key,
    required this.file,
    this.withDate = false,
    this.typeLabel,
    this.onTap,
  });

  final KhoFile file;
  final bool withDate;
  final String? typeLabel;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => OmniGroupRow(
    icon: file.isImage
        ? LucideIcons.image
        : file.isVideo
        ? LucideIcons.video
        : LucideIcons.fileText,
    title: file.name,
    subtitle: file.meta(withDate: withDate),
    trailing: typeLabel == null ? null : OmniStatusLabel(label: typeLabel!),
    chevron: false,
    onTap: onTap,
  );
}

/// Dòng "Thiếu" của chứng từ bắt buộc chưa có (ô icon + viên tông cảnh báo).
class KhoMissingFileRow extends StatelessWidget {
  const KhoMissingFileRow({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final (fg, bg) = OmniTone.warning.of(context);
    return OmniGroupRow(
      leading: OmniIconTile(LucideIcons.fileWarning, color: fg, background: bg),
      title: label,
      subtitle: 'Chưa có',
      trailing: const OmniStatusLabel(label: 'Thiếu', tone: OmniTone.warning),
      chevron: false,
    );
  }
}

/// Nút chữ "Thêm" ở đầu nhóm tệp (vùng chạm 44).
class KhoGroupAction extends StatelessWidget {
  const KhoGroupAction({
    super.key,
    required this.label,
    required this.onPressed,
  });

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => TextButton(
    style: TextButton.styleFrom(
      minimumSize: const Size(44, 44),
      padding: const EdgeInsets.symmetric(horizontal: 8),
    ),
    onPressed: onPressed,
    child: Text(label),
  );
}
