import '../../../core/config/app_config.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/json.dart';
import '../../../core/utils/text_search.dart';

/// Tài liệu + Tệp của ứng dụng Công việc (VIEC-7, artifact viec-tai-lieu …
/// viec-tep-rac). Web: `crm/ui/app/documents-page.tsx` +
/// `components/app/AttachmentsPanel.tsx` (Tài liệu) và
/// `drive/ui/app/drive-page.tsx` (Tệp). API: `Crm/Interfaces/routes.php`
/// (`/business-documents*`, `/customers/catalogs`), `SystemOption` (Quản lý
/// tab), `Drive/Interfaces/routes.php` (`/drive/*`), `Audit` (`/audit/logs`).

/// Nhóm danh mục của tab tài liệu (System Option).
const docCategoryGroup = 'CRM_DOCUMENT_CATEGORY';

/// Nhóm mặc định của tệp không có `folder` (web `attachments.commonFolder`).
const docCommonFolder = 'Chung';

/// Trần tải lên của tài liệu (`BusinessDocumentController::MAX_UPLOAD_KILOBYTES`
/// = 100 MB).
const docMaxBytes = 100 * 1024 * 1024;

/// Trần tải lên của Tệp (`DriveController::upload` `max:51200` KB = 50 MB).
const driveMaxBytes = 50 * 1024 * 1024;

/// Ghi chú tệp tối đa (`note` `max:1000`).
const docNoteMax = 1000;

/// Tên thư mục tài liệu tối đa (`folder` `max:120`).
const docFolderMax = 120;

/// Tên thư mục Tệp tối đa (`name` `max:128`).
const driveFolderNameMax = 128;

/// Mã tab tối đa (`SystemOptionCatalog::CODE_MAX`).
const docTabCodeMax = 100;

/// Quyền đọc tài liệu: BẤT KỲ phạm vi đọc khách nào (route `$customerRead`).
const docReadPermissions = [
  'crm.customers.read',
  'crm.customers.read.own',
  'crm.customers.read.team',
  'crm.customers.read.all',
];

/// Quyền xem nhật ký (`/audit/logs`, web `AUDIT_VIEW_ANY`).
const auditReadPermissions = [
  'authorization.permissions.read',
  'analytics.executive.read',
];

DateTime? _date(Object? v) => v == null ? null : DateTime.tryParse('$v');

/// Đuôi tệp viết thường (`pdf`), rỗng khi tên không có đuôi.
String fileExtOf(String name) {
  final dot = name.lastIndexOf('.');
  return dot >= 0 && dot < name.length - 1
      ? name.substring(dot + 1).toLowerCase()
      : '';
}

/// `290 KB`, `1,2 MB`, `2,4 GB` (kiểu số Việt). 0 / âm → rỗng.
String formatBytes(int bytes) {
  if (bytes <= 0) return '';
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).round()} KB';
  String one(double v) =>
      (v >= 100 ? v.toStringAsFixed(0) : v.toStringAsFixed(1))
          .replaceAll('.0', '')
          .replaceAll('.', ',');
  if (bytes < 1024 * 1024 * 1024) return '${one(bytes / (1024 * 1024))} MB';
  return '${one(bytes / (1024 * 1024 * 1024))} GB';
}

/// `02/12` theo giờ VN; rỗng khi không có ngày.
String _day(DateTime? d) => d == null ? '' : Formatters.dayMonth(d);

// ---------------------------------------------------------------- tab

/// Một tab tài liệu = một mục danh mục `CRM_DOCUMENT_CATEGORY`.
class DocCategory {
  const DocCategory({
    required this.id,
    required this.code,
    required this.label,
    this.sortOrder,
    this.isSystem = false,
    this.isActive = true,
  });

  factory DocCategory.fromJson(Map<String, dynamic> j) => DocCategory(
    id: j.strOr('id', ''),
    code: j.strOr('code', ''),
    label: j.str('label') ?? j.strOr('code', ''),
    sortOrder: j['sort_order'] == null ? null : j.intOr('sort_order'),
    isSystem: j.flag('is_system'),
    isActive: j.flag('is_active', fallback: true),
  );

  final String id;
  final String code;
  final String label;
  final int? sortOrder;
  final bool isSystem;
  final bool isActive;

  /// Mục hệ thống đã ẩn cho công ty này (web `hidden`).
  bool get hidden => isSystem && !isActive;

  /// `contract · thứ tự 1` (dòng phụ ở Quản lý tab).
  String get detail => [
    code,
    if (sortOrder != null) 'thứ tự $sortOrder',
    if (!isActive) 'Đã ẩn',
  ].join(' · ');
}

/// Tab đang bật theo `sort_order` (như web `useEffectiveCrmCatalog`).
List<DocCategory> activeDocTabs(List<DocCategory> all) => [
  for (final c in all)
    if (c.isActive && c.code.isNotEmpty) c,
]..sort((a, b) => (a.sortOrder ?? 0).compareTo(b.sortOrder ?? 0));

/// Danh sách ở Quản lý tab: mọi mục theo `sort_order`.
List<DocCategory> sortedDocTabs(List<DocCategory> all) =>
    [...all]..sort((a, b) => (a.sortOrder ?? 0).compareTo(b.sortOrder ?? 0));

/// Lỗi của ô Mã tab như API (`required`, `regex:/^[a-z0-9_]+$/`, `max:100`).
/// Web chặn thêm chữ số đầu (`[a-z][a-z0-9_]*`) — theo API.
String? docTabCodeError(String code) {
  final c = code.trim();
  if (c.isEmpty) return 'Ghi mã tab.';
  if (c.length > docTabCodeMax) return 'Mã tối đa $docTabCodeMax ký tự.';
  if (!RegExp(r'^[a-z0-9_]+$').hasMatch(c)) {
    return 'Chỉ chữ thường, số, gạch dưới';
  }
  return null;
}

/// Thân `POST /system-options` của "Thêm tab" (web `useCreateCrmCatalogItem`).
Map<String, Object?> docTabCreateBody({
  required String code,
  required String label,
  int? order,
}) => {
  'group_key': docCategoryGroup,
  'code': code.trim(),
  'label': label.trim(),
  'sort_order': ?order,
  'is_active': true,
};

/// Thân `PUT /system-options/{id}` của "Sửa tab" (web
/// `useUpdateCrmCatalogItem`: tên + thứ tự).
Map<String, Object?> docTabUpdateBody({required String label, int? order}) => {
  'label': label.trim(),
  'sort_order': ?order,
};

// ---------------------------------------------------------------- tài liệu

/// Kiểu xem trực tiếp (web `planPreview`, `src/lib/safe-preview.ts`).
enum DocPreviewKind { image, pdf, sheet, text, other }

const _activeExt = {
  'html',
  'htm',
  'xhtml',
  'shtml',
  'svg',
  'svgz',
  'xml',
  'xsl',
  'xslt',
};
const _rasterExt = {'png', 'jpg', 'jpeg', 'gif', 'webp', 'bmp'};
const _textExt = {'txt', 'md', 'json', 'log'};
const _sheetExt = {'xlsx', 'xls', 'csv', 'tsv'};

DocPreviewKind docPreviewKind(String? mime, String fileName) {
  final ext = fileExtOf(fileName);
  final m = (mime ?? '').toLowerCase().split(';').first.trim();
  if (_activeExt.contains(ext) ||
      RegExp('html|svg|xml|javascript|ecmascript').hasMatch(m)) {
    return DocPreviewKind.other;
  }
  if (_rasterExt.contains(ext)) return DocPreviewKind.image;
  if (ext.isEmpty && m.startsWith('image/') && !m.contains('heic')) {
    return DocPreviewKind.image;
  }
  if (ext == 'pdf' || (ext.isEmpty && m == 'application/pdf')) {
    return DocPreviewKind.pdf;
  }
  if (_sheetExt.contains(ext) ||
      m.contains('spreadsheet') ||
      m.contains('excel') ||
      m == 'text/csv') {
    return DocPreviewKind.sheet;
  }
  if (_textExt.contains(ext) || (ext.isEmpty && m == 'text/plain')) {
    return DocPreviewKind.text;
  }
  return DocPreviewKind.other;
}

/// Một tài liệu (`/business-documents`).
class BusinessDoc {
  const BusinessDoc({
    required this.id,
    required this.category,
    required this.fileName,
    this.folder,
    this.title,
    this.note,
    this.mimeType,
    this.size = 0,
    this.uploadedBy,
    this.createdAt,
    this.updatedAt,
  });

  factory BusinessDoc.fromJson(Map<String, dynamic> j) => BusinessDoc(
    id: j.strOr('id', ''),
    category: j.strOr('category', ''),
    fileName: j.str('file_name') ?? j.strOr('title', 'tệp'),
    folder: j.str('folder'),
    title: j.str('title'),
    note: j.str('note'),
    mimeType: j.str('mime_type'),
    size: j.intOr('size'),
    uploadedBy: j.str('uploaded_by'),
    createdAt: _date(j['created_at']),
    updatedAt: _date(j['updated_at']),
  );

  final String id;
  final String category;
  final String fileName;
  final String? folder;
  final String? title;
  final String? note;
  final String? mimeType;
  final int size;
  final String? uploadedBy;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  /// Nhóm hiển thị: `folder` rỗng → "Chung".
  String get folderName {
    final f = folder?.trim() ?? '';
    return f.isEmpty ? docCommonFolder : f;
  }

  String get ext => fileExtOf(fileName);

  DocPreviewKind get previewKind => docPreviewKind(mimeType, fileName);

  bool get isImage => previewKind == DocPreviewKind.image;

  /// `PDF · 290 KB · 06/12` (ngày cập nhật, như web "Cập nhật …").
  String get meta => [
    if (ext.isNotEmpty) ext.toUpperCase(),
    formatBytes(size),
    _day(updatedAt ?? createdAt),
  ].where((s) => s.isNotEmpty).join(' · ');
}

/// Một nhóm (thư mục) của tab tài liệu và số tệp trong đó.
typedef DocFolder = ({String name, int count});

/// Nhóm của tab = nhóm có tệp ∪ nhóm tạo tay ([extra], kể cả rỗng). "Chung"
/// luôn đứng đầu (artifact viec-tai-lieu), còn lại theo tên bỏ dấu.
List<DocFolder> docFolders(List<BusinessDoc> docs, Iterable<String> extra) {
  final counts = <String, int>{docCommonFolder: 0};
  for (final d in docs) {
    counts[d.folderName] = (counts[d.folderName] ?? 0) + 1;
  }
  for (final f in extra) {
    final n = f.trim();
    if (n.isNotEmpty) counts.putIfAbsent(n, () => 0);
  }
  final names = counts.keys.where((n) => n != docCommonFolder).toList()
    ..sort((a, b) => foldDiacritics(a).compareTo(foldDiacritics(b)));
  return [
    (name: docCommonFolder, count: counts[docCommonFolder]!),
    for (final n in names) (name: n, count: counts[n]!),
  ];
}

/// Tệp của một nhóm, mới nhất trước (API đã xếp `created_at desc`).
List<BusinessDoc> docsInFolder(List<BusinessDoc> docs, String folder) => [
  for (final d in docs)
    if (d.folderName == folder) d,
];

/// Lỗi của ô "Tên thư mục mới" (web `addFolder`): trống, trùng, quá dài.
String? docFolderNameError(String name, List<DocFolder> existing) {
  final n = name.trim();
  if (n.isEmpty) return 'Ghi tên thư mục.';
  if (n.length > docFolderMax) return 'Tên tối đa $docFolderMax ký tự.';
  if (existing.any((f) => f.name == n)) return 'Thư mục đã tồn tại';
  return null;
}

/// Thân `PUT /business-documents/{id}` chuyển nhóm: "Chung" → `null` (web
/// `moveTo(d, null)`).
Map<String, Object?> docMoveBody(String folder) => {
  'folder': folder == docCommonFolder ? null : folder,
};

/// Thân `PUT /business-documents/{id}` ghi chú: rỗng = xoá ghi chú.
Map<String, Object?> docNoteBody(String note) => {'note': note.trim()};

/// Câu báo sau một lượt tải nhiều tệp (web `attachments.toasts.*`).
String docUploadSummary({
  required int total,
  required List<String> failed,
  String reason = '',
}) {
  final ok = total - failed.length;
  if (failed.isEmpty) {
    return total == 1 ? 'Đã tải tệp lên' : 'Đã tải $ok tệp lên';
  }
  // Một tệp: chỉ lời của API (413, 422…), như web.
  if (total == 1) return reason.isEmpty ? 'Lỗi tải tệp' : reason;
  return 'Tải được $ok/$total tệp — lỗi: ${failed.join(', ')}'
      '${reason.isEmpty ? '' : ' ($reason)'}';
}

/// Câu báo sau một lượt tải lên Tệp (web `drive.json` `uploaded`,
/// `uploadedCount`); lỗi như [docUploadSummary].
String driveUploadSummary({
  required int total,
  required List<String> failed,
  String reason = '',
}) {
  if (failed.isNotEmpty) {
    return docUploadSummary(total: total, failed: failed, reason: reason);
  }
  return total == 1 ? 'Đã tải lên' : 'Đã tải lên $total tệp';
}

// ---------------------------------------------------------------- lịch sử

/// Một dòng nhật ký của tài liệu (`GET /audit/logs?target_type=
/// business_document`).
class DocAuditEntry {
  const DocAuditEntry({
    required this.id,
    required this.action,
    required this.label,
    this.actorId,
    this.at,
    this.fields = const {},
  });

  factory DocAuditEntry.fromJson(Map<String, dynamic> j) {
    final p = j.child('payload');
    final raw = p.child('fields');
    return DocAuditEntry(
      id: j.strOr('id', ''),
      action: j.strOr('action', ''),
      label: p.str('target_label') ?? j.str('description') ?? '',
      actorId: j.str('actor_id'),
      at: _date(j['created_at']),
      fields: {
        for (final e in raw.entries)
          e.key: e.value is Map
              ? (e.value as Map).cast<String, dynamic>()
              : const <String, dynamic>{},
      },
    );
  }

  final String id;
  final String action;
  final String label;
  final String? actorId;
  final DateTime? at;

  /// `{field: {from, to}}`.
  final Map<String, Map<String, dynamic>> fields;

  String? _to(String f) => fields[f]?.str('to');
  String? _from(String f) => fields[f]?.str('from');

  /// "Tải lên …", "Thay file …", "Chuyển … vào nhóm …", "Xoá …".
  String get text {
    final name = label.isEmpty ? 'tài liệu' : label;
    switch (action) {
      case 'created':
        return 'Tải lên $name';
      case 'deleted':
        return 'Xoá $name';
      case 'updated':
        if (fields.containsKey('file_name') || fields.containsKey('size')) {
          return 'Thay file $name';
        }
        if (fields.containsKey('folder')) {
          return 'Chuyển $name vào nhóm ${_to('folder') ?? docCommonFolder}';
        }
        if (fields.containsKey('note')) {
          return _to('note') == null
              ? 'Xoá ghi chú $name'
              : 'Sửa ghi chú $name';
        }
        if (fields.containsKey('title')) return 'Đổi tiêu đề $name';
        return 'Cập nhật $name';
      default:
        return '$action $name';
    }
  }

  /// Mã tab (`category`) trong nhật ký, nếu có.
  String? get categoryCode => _to('category') ?? _from('category');

  /// Nhóm trong nhật ký tạo / chuyển nhóm.
  String? get folder => action == 'created' || fields.containsKey('folder')
      ? (_to('folder') ?? docCommonFolder)
      : null;
}

/// Dòng phụ "Tab Hợp đồng · Chung" của một dòng nhật ký; [tabLabel] tra từ
/// mã tab.
String docAuditDetail(DocAuditEntry e, String? Function(String code) tabLabel) {
  final code = e.categoryCode;
  final tab = code == null ? null : (tabLabel(code) ?? code);
  return [if (tab != null) 'Tab $tab', ?e.folder].join(' · ');
}

/// Nhóm nhật ký theo ngày VN: "Hôm nay", "Hôm qua", `02/12`. Giữ thứ tự API
/// (mới nhất trước).
List<({String title, List<DocAuditEntry> rows})> groupDocAudit(
  List<DocAuditEntry> rows, {
  DateTime? clock,
}) {
  final today = VnTime.today(clock);
  String head(DateTime? at) {
    if (at == null) return '—';
    final diff = today.difference(VnTime.day(at)).inDays;
    if (diff == 0) return 'Hôm nay';
    if (diff == 1) return 'Hôm qua';
    return Formatters.dayMonth(at);
  }

  final out = <({String title, List<DocAuditEntry> rows})>[];
  for (final r in rows) {
    final h = head(r.at);
    if (out.isNotEmpty && out.last.title == h) {
      out.last.rows.add(r);
    } else {
      out.add((title: h, rows: [r]));
    }
  }
  return out;
}

// ---------------------------------------------------------------- tệp

class DriveFolder {
  const DriveFolder({required this.id, required this.name, this.parentId});

  factory DriveFolder.fromJson(Map<String, dynamic> j) => DriveFolder(
    id: j.strOr('id', ''),
    name: j.strOr('name', ''),
    parentId: j.str('parent_id'),
  );

  final String id;
  final String name;
  final String? parentId;
}

class DriveFile {
  const DriveFile({
    required this.id,
    required this.name,
    this.folderId,
    this.url = '',
    this.isImage = false,
    this.mime = '',
    this.size = 0,
    this.createdAt,
  });

  factory DriveFile.fromJson(Map<String, dynamic> j) => DriveFile(
    id: j.strOr('id', ''),
    name: j.strOr('name', 'tệp'),
    folderId: j.str('folder_id'),
    url: j.strOr('url', ''),
    isImage: j.str('type') == 'image',
    mime: j.strOr('mime', ''),
    size: j.intOr('size'),
    createdAt: _date(j['created_at']),
  );

  final String id;
  final String name;
  final String? folderId;
  final String url;
  final bool isImage;
  final String mime;
  final int size;
  final DateTime? createdAt;

  /// `1,2 MB · 02/12`.
  String get meta => [
    formatBytes(size),
    _day(createdAt),
  ].where((s) => s.isNotEmpty).join(' · ');

  /// URL mở được: đường tương đối (`/api/v1/drive/media/…`) gắn vào máy chủ
  /// API của app; URL đầy đủ giữ nguyên.
  String get resolvedUrl {
    final source = url.trim();
    final parsed = Uri.tryParse(source);
    if (parsed == null || parsed.hasScheme || !source.startsWith('/')) {
      return source;
    }
    return Uri.parse(AppConfig.apiBaseUrl)
        .replace(
          path: parsed.path,
          query: parsed.hasQuery ? parsed.query : null,
        )
        .toString();
  }
}

class DriveStorage {
  const DriveStorage({this.used = 0, this.quota = 0});

  factory DriveStorage.fromJson(Map<String, dynamic> j) =>
      DriveStorage(used: j.intOr('used_bytes'), quota: j.intOr('quota_bytes'));

  final int used;
  final int quota;

  /// 0…1 cho thanh dung lượng.
  double get ratio => quota <= 0 ? 0 : (used / quota).clamp(0, 1).toDouble();

  /// `2,4 GB / 10 GB`.
  String get label =>
      '${used <= 0 ? '0 B' : formatBytes(used)} / ${formatBytes(quota)}';
}

/// Đường dẫn từ gốc tới thư mục [current] (web `breadcrumb`); chống vòng.
List<DriveFolder> driveBreadcrumb(List<DriveFolder> all, String? current) {
  final byId = {for (final f in all) f.id: f};
  final chain = <DriveFolder>[];
  final seen = <String>{};
  var cur = current == null ? null : byId[current];
  while (cur != null && seen.add(cur.id)) {
    chain.insert(0, cur);
    cur = cur.parentId == null ? null : byId[cur.parentId];
  }
  return chain;
}

/// Thư mục con trực tiếp của [parent], theo tên.
List<DriveFolder> driveChildren(List<DriveFolder> all, String? parent) => [
  for (final f in all)
    if (f.parentId == parent) f,
]..sort((a, b) => foldDiacritics(a.name).compareTo(foldDiacritics(b.name)));

/// Sắp xếp tệp (web: Mới nhất · Tên · Dung lượng).
enum DriveSort {
  date('Mới nhất'),
  name('Tên'),
  size('Dung lượng');

  const DriveSort(this.label);
  final String label;
}

List<DriveFile> sortDriveFiles(List<DriveFile> files, DriveSort sort) {
  final out = [...files];
  out.sort(
    (a, b) => switch (sort) {
      DriveSort.name => foldDiacritics(
        a.name,
      ).compareTo(foldDiacritics(b.name)),
      DriveSort.size => b.size.compareTo(a.size),
      DriveSort.date => (b.createdAt ?? DateTime(0)).compareTo(
        a.createdAt ?? DateTime(0),
      ),
    },
  );
  return out;
}
