import 'package:flutter/foundation.dart';

import '../../../core/config/app_config.dart';
import '../../../core/utils/json.dart';

/// Loại chứng từ của lô (Nhập khẩu Đợt 4, NK-14; API `Attachments::LOT_TYPES`).
/// Bốn loại đầu là bộ chứng từ bắt buộc của một lô nhập khẩu — thiếu thì
/// nhóm "Chứng từ" hiện dòng "Thiếu".
enum KhoLotFileType {
  // Nhãn theo web `kho.json lotFiles.types` (cả viên lẫn bộ chọn).
  contract('contract', 'Contract', 'Contract'),
  invoice('invoice', 'Invoice', 'Invoice'),
  packingList('packing_list', 'Packing List', 'Packing List'),
  billOfLading('bill_of_lading', 'Bill of Lading', 'Bill of Lading'),
  customs('customs', 'Tờ khai HQ', 'Tờ khai hải quan'),
  other('other', 'Khác', 'Khác');

  const KhoLotFileType(this.wire, this.label, this.longLabel);

  final String wire;

  /// Nhãn ngắn trên viên của dòng tệp.
  final String label;

  /// Tên đầy đủ cho dòng "Thiếu" và bộ chọn loại.
  final String longLabel;

  /// Bộ chứng từ bắt buộc (n/4 ở đầu nhóm).
  static const required = [contract, invoice, packingList, billOfLading];

  static KhoLotFileType parse(Object? raw) =>
      values.where((t) => t.wire == raw).firstOrNull ?? other;
}

/// Một tệp đính kèm của chứng từ Kho / Nhập khẩu (Đợt 4: phiếu điều chỉnh
/// `meta.files`, lô `files`) — cùng dạng `POST /kho/files` trả về:
/// `{id, name, url, mime_type, size, uploaded_at}` (+ `type` ở tệp của lô).
@immutable
class KhoFile {
  const KhoFile({
    required this.id,
    required this.name,
    required this.url,
    this.mimeType,
    this.size,
    this.uploadedAt,
    this.type,
  });

  factory KhoFile.fromJson(Map<String, dynamic> j) => KhoFile(
    id: j.strOr('id', ''),
    name: j.strOr('name', ''),
    url: j.strOr('url', ''),
    mimeType: j.str('mime_type'),
    size: j.dbl('size')?.round(),
    uploadedAt: j.str('uploaded_at'),
    type: j['type'] == null ? null : KhoLotFileType.parse(j['type']),
  );

  final String id;
  final String name;
  final String url;
  final String? mimeType;
  final int? size;

  /// ISO 8601 (giờ máy chủ).
  final String? uploadedAt;

  /// Chỉ tệp của lô.
  final KhoLotFileType? type;

  KhoFile withType(KhoLotFileType t) => KhoFile(
    id: id,
    name: name,
    url: url,
    mimeType: mimeType,
    size: size,
    uploadedAt: uploadedAt,
    type: t,
  );

  /// Thân gửi lại trong lượt thay cả danh sách (giữ `id`, `uploaded_at`).
  Map<String, Object?> toJson() => {
    if (id.isNotEmpty) 'id': id,
    'name': name,
    'url': url,
    'mime_type': ?mimeType,
    'size': ?size,
    'uploaded_at': ?uploadedAt,
    if (type case final t?) 'type': t.wire,
  };

  bool get isImage =>
      (mimeType ?? '').startsWith('image/') ||
      RegExp(
        r'\.(jpe?g|png|webp|heic|gif)$',
        caseSensitive: false,
      ).hasMatch(name);

  bool get isVideo =>
      (mimeType ?? '').startsWith('video/') ||
      RegExp(r'\.(mp4|mov|m4v|webm)$', caseSensitive: false).hasMatch(name);

  /// Đuôi viết hoa (`PDF`, `JPG`); không có đuôi → theo MIME.
  String get extLabel {
    final dot = name.lastIndexOf('.');
    if (dot > 0 && dot < name.length - 1) {
      return name.substring(dot + 1).toUpperCase();
    }
    final sub = (mimeType ?? '').split('/').last;
    return sub.isEmpty ? 'Tệp' : sub.toUpperCase();
  }

  /// `290 KB`, `1,2 MB` (kiểu số Việt).
  static String sizeLabel(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).round()} KB';
    final mb = bytes / (1024 * 1024);
    return '${mb.toStringAsFixed(1).replaceAll('.', ',')} MB';
  }

  /// Dòng phụ: `PDF · 210 KB` (+ ` · 12/11` khi [withDate]).
  String meta({bool withDate = false}) {
    final day = uploadedAt != null && uploadedAt!.length >= 10
        ? '${uploadedAt!.substring(8, 10)}/${uploadedAt!.substring(5, 7)}'
        : null;
    return [
      extLabel,
      if (size case final s?) sizeLabel(s),
      if (withDate && day != null) day,
    ].join(' · ');
  }

  /// URL mở được: đường tương đối `/api/v1/kho/media/…` gắn vào máy chủ API
  /// của app (như chứng từ Sổ chi phí).
  String get resolvedUrl {
    final source = url.trim();
    final parsed = Uri.tryParse(source);
    if (parsed == null) return source;
    if (parsed.path.startsWith('/api/v1/kho/media/') ||
        (!parsed.hasScheme && parsed.path.startsWith('/'))) {
      return Uri.parse(AppConfig.apiBaseUrl)
          .replace(
            path: parsed.path,
            query: parsed.hasQuery ? parsed.query : null,
          )
          .toString();
    }
    return source;
  }
}

/// Danh sách tệp từ JSON (bỏ dòng thiếu tên / đường dẫn).
List<KhoFile> khoFilesOf(Object? raw) => [
  if (raw is List)
    for (final f in raw)
      if (f is Map)
        if (KhoFile.fromJson(f.cast<String, dynamic>()) case final k
            when k.name.isNotEmpty && k.url.isNotEmpty)
          k,
];
