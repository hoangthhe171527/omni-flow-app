part of 'finance_models.dart';

/// Dựng lại host cho đường dẫn media chứng từ `/api/v1/finance/media/...`
/// về API origin hiện tại, đồng thời bảo toàn URL S3/CDN công khai.
String resolveFinanceMediaUrl(String value) {
  final source = value.trim();
  if (source.isEmpty) return '';
  final cut = source.indexOf(RegExp(r'[?#]'));
  final rawPath = cut < 0 ? source : source.substring(0, cut);
  String decoded;
  try {
    decoded = Uri.decodeFull(rawPath);
  } catch (_) {
    decoded = rawPath;
  }
  if (RegExp(r'(^|/)\.\.($|/)').hasMatch(decoded.replaceAll(r'\', '/'))) {
    return '';
  }
  final parsed = Uri.tryParse(source);
  if (parsed == null) return source;
  final api = Uri.parse(AppConfig.apiBaseUrl);
  final query = parsed.hasQuery ? parsed.query : null;
  String rebind(String path) =>
      api.replace(path: path, query: query).toString();

  if (parsed.path.startsWith('/api/v1/finance/media/')) {
    return rebind(parsed.path);
  }
  if (!parsed.hasScheme && parsed.path.startsWith('/')) {
    return rebind(parsed.path);
  }
  return source;
}

/// Chứng từ / tệp đính kèm chứng minh khoản chi (ảnh phiếu chi, hoá đơn, PDF).
@immutable
class ExpenseAttachment {
  const ExpenseAttachment({
    required this.id,
    required this.name,
    this.url = '',
    this.localPath,
    this.mimeType,
    this.size,
    this.kind = 'image',
    this.sizeLabel = '',
    this.uploadedAt = '',
    this.rawUploadedAt,
  });

  factory ExpenseAttachment.fromJson(Map<String, dynamic> json) {
    final name = '${json['name'] ?? ''}';
    final mimeType = _asNullableString(json['mime_type'] ?? json['mimeType']);
    final size = json['size'] == null ? null : _asInt(json['size']);
    final rawUploaded = _asNullableString(
      json['uploaded_at'] ?? json['uploadedAt'],
    );
    final explicitKind = _asNullableString(json['kind']);
    final inferredKind =
        explicitKind ??
        ((mimeType?.toLowerCase() == 'application/pdf' ||
                name.toLowerCase().endsWith('.pdf'))
            ? 'pdf'
            : 'image');
    final explicitSizeLabel = _asNullableString(
      json['size_label'] ?? json['sizeLabel'],
    );

    return ExpenseAttachment(
      id: '${json['id'] ?? ''}',
      name: name,
      url: '${json['url'] ?? ''}',
      localPath: _asNullableString(json['local_path'] ?? json['localPath']),
      mimeType: mimeType,
      size: size,
      kind: inferredKind,
      sizeLabel: explicitSizeLabel ?? FinanceMonthUtils.formatByteSize(size),
      uploadedAt: FinanceMonthUtils.formatServerTimestamp(rawUploaded),
      rawUploadedAt: rawUploaded,
    );
  }

  final String id;
  final String name;
  final String url;
  final String? localPath;
  final String? mimeType;
  final int? size;

  /// `'image'` hoặc `'pdf'`.
  final String kind;
  final String sizeLabel;
  final String uploadedAt;
  final String? rawUploadedAt;

  String get resolvedUrl => resolveFinanceMediaUrl(url);

  ExpenseAttachment copyWith({
    String? id,
    String? name,
    String? url,
    String? localPath,
    String? mimeType,
    int? size,
    String? kind,
    String? sizeLabel,
    String? uploadedAt,
    String? rawUploadedAt,
  }) {
    return ExpenseAttachment(
      id: id ?? this.id,
      name: name ?? this.name,
      url: url ?? this.url,
      localPath: localPath ?? this.localPath,
      mimeType: mimeType ?? this.mimeType,
      size: size ?? this.size,
      kind: kind ?? this.kind,
      sizeLabel: sizeLabel ?? this.sizeLabel,
      uploadedAt: uploadedAt ?? this.uploadedAt,
      rawUploadedAt: rawUploadedAt ?? this.rawUploadedAt,
    );
  }

  bool get isPdf =>
      mimeType?.toLowerCase() == 'application/pdf' ||
      kind.toLowerCase() == 'pdf' ||
      name.toLowerCase().endsWith('.pdf');

  bool get isImage =>
      !isPdf &&
      ((mimeType?.toLowerCase().startsWith('image/') ?? false) ||
          kind.toLowerCase() == 'image' ||
          RegExp(
            r'\.(jpg|jpeg|png|webp|gif|heic)$',
            caseSensitive: false,
          ).hasMatch(name));

  Map<String, dynamic> toInputJson() => {
    if (id.isNotEmpty) 'id': id,
    'name': name,
    'url': url,
    if (mimeType != null && mimeType!.isNotEmpty) 'mime_type': mimeType,
    if (size != null) 'size': size,
    if (rawUploadedAt != null && rawUploadedAt!.isNotEmpty)
      'uploaded_at': rawUploadedAt,
  };

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'url': url,
    if (mimeType != null) 'mime_type': mimeType,
    if (size != null) 'size': size,
    'kind': kind,
    'size_label': sizeLabel,
    'uploaded_at': rawUploadedAt ?? uploadedAt,
  };
}

/// Mẫu khoản chi cố định trả về từ `meta.recurring_templates` của `GET /finance/expense-groups`.
@immutable
class RecurringTemplateMeta {
  const RecurringTemplateMeta({
    required this.key,
    required this.title,
    required this.seedKey,
    required this.groupName,
    this.groupId,
  });

  factory RecurringTemplateMeta.fromJson(Map<String, dynamic> json) {
    return RecurringTemplateMeta(
      key: '${json['key'] ?? ''}',
      title: '${json['title'] ?? ''}',
      seedKey: '${json['seed_key'] ?? ''}',
      groupName: '${json['group_name'] ?? ''}',
      groupId: _asNullableString(json['group_id']),
    );
  }

  final String key;
  final String title;
  final String seedKey;
  final String groupName;
  final String? groupId;
}
