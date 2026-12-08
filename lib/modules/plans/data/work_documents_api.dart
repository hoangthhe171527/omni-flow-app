import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/error/app_exception.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_path.dart';
import '../../../core/utils/json.dart';
import '../domain/work_documents.dart';

/// Lời gọi API của Tài liệu (VIEC-7).
///
/// Nguồn: `omni-flow-api/modules/Crm/Interfaces/routes.php` —
/// `/business-documents*` (đọc: bất kỳ `crm.customers.read*`; ghi:
/// `crm.customers.update`), `GET /customers/catalogs?group=` (tab đang bật,
/// quyền đọc khách); `SystemOption/Interfaces/routes.php` — `/system-options*`
/// (Quản lý tab: `system_options.read` / `.write`); `Audit` — `GET
/// /audit/logs` (lịch sử). Không route nào có middleware `idempotency` nên
/// không gửi `Idempotency-Key`.
class WorkDocumentsApi {
  WorkDocumentsApi(this._client);

  final ApiClient _client;

  /// Tab đang bật (`GET /customers/catalogs`). API cũ chưa có endpoint
  /// (404) → `/system-options` đang bật như web `listCrmCatalog`.
  Future<List<DocCategory>> tabs() async {
    try {
      final res = await _client.get(
        '/customers/catalogs',
        query: {'group': docCategoryGroup},
      );
      return res.list.map(DocCategory.fromJson).toList();
    } on NotFoundException {
      final res = await _client.get(
        '/system-options',
        query: {'group_key': docCategoryGroup, 'active_only': 'true'},
      );
      return res.list.map(DocCategory.fromJson).toList();
    }
  }

  /// Mọi tab kể cả đã ẩn (Quản lý tab, `system_options.read`).
  Future<List<DocCategory>> manageTabs() async {
    final res = await _client.get(
      '/system-options',
      query: {'group_key': docCategoryGroup, 'active_only': 'false'},
    );
    return res.list.map(DocCategory.fromJson).toList();
  }

  /// Thêm tab (thân [docTabCreateBody]); 422 `code` (trùng, sai mẫu),
  /// `label`, `sort_order`.
  Future<DocCategory> createTab(Map<String, Object?> body) async =>
      DocCategory.fromJson(
        (await _client.post('/system-options', body: body)).object,
      );

  /// Sửa tab (thân [docTabUpdateBody]) hoặc ẩn / hiện lại (`is_active`).
  Future<DocCategory> updateTab(String id, Map<String, Object?> body) async =>
      DocCategory.fromJson(
        (await _client.put(
          '/system-options/${pathSegment(id)}',
          body: body,
        )).object,
      );

  /// Xoá tab riêng; tab hệ thống → 422 `system_level` (màn ẩn thay vì xoá).
  Future<void> deleteTab(String id) =>
      _client.delete('/system-options/${pathSegment(id)}');

  /// Số tệp mỗi tab (`POST /business-documents/counts`, quyền đọc).
  Future<Map<String, int>> counts(List<String> categories) async {
    if (categories.isEmpty) return const {};
    final res = await _client.post(
      '/business-documents/counts',
      body: {'categories': categories},
    );
    return {
      for (final e in res.object.entries)
        e.key: e.value is Map
            ? (e.value as Map).cast<String, dynamic>().intOr('total')
            : 0,
    };
  }

  /// Tài liệu của một tab, mới nhất trước.
  Future<List<BusinessDoc>> documents(String category) async {
    final res = await _client.get(
      '/business-documents',
      query: {'category': category},
    );
    return res.list.map(BusinessDoc.fromJson).toList();
  }

  /// Tải một tệp lên tab [category] (nhóm [folder], "Chung" → không gửi).
  Future<BusinessDoc> upload(
    String category,
    UploadSource file, {
    String? folder,
  }) async => BusinessDoc.fromJson(
    (await _client.uploadSource(
      '/business-documents',
      field: 'file',
      file: file,
      fields: {
        'category': category,
        'title': file.name,
        if (folder != null && folder != docCommonFolder) 'folder': folder,
      },
    )).object,
  );

  /// Thay file mới, giữ ghi chú + nhóm (`POST /{id}/file`).
  Future<BusinessDoc> replace(String id, UploadSource file) async =>
      BusinessDoc.fromJson(
        (await _client.uploadSource(
          '/business-documents/${pathSegment(id)}/file',
          field: 'file',
          file: file,
        )).object,
      );

  /// Chuyển nhóm / ghi chú ([docMoveBody], [docNoteBody]).
  Future<BusinessDoc> update(String id, Map<String, Object?> body) async =>
      BusinessDoc.fromJson(
        (await _client.put(
          '/business-documents/${pathSegment(id)}',
          body: body,
        )).object,
      );

  /// Xoá HẲN tệp trên máy chủ (không thùng rác).
  Future<void> delete(String id) =>
      _client.delete('/business-documents/${pathSegment(id)}');

  /// Nội dung tệp (có xác thực) để xem trực tiếp / tải về.
  Future<Uint8List> download(String id) =>
      _client.getBytes('/business-documents/${pathSegment(id)}/download');

  /// Lịch sử tài liệu (mọi tệp khi [id] null), mới nhất trước.
  Future<List<DocAuditEntry>> history({String? id}) async {
    final res = await _client.get(
      '/audit/logs',
      query: {
        'target_type': 'business_document',
        'target_id': ?id,
        'per_page': 50,
      },
    );
    return res.list.map(DocAuditEntry.fromJson).toList();
  }
}

/// Lời gọi API của Tệp (`omni-flow-api/modules/Drive/Interfaces/routes.php`):
/// đọc `drive.read`, ghi `drive.write`. Không có `idempotency`.
class DriveApi {
  DriveApi(this._client);

  final ApiClient _client;

  /// Số trang tối đa đọc một lượt (100 tệp / trang) — như web
  /// `fetchAllPages` có trần.
  static const maxPages = 20;

  Future<List<DriveFolder>> folders() async => (await _client.get(
    '/drive/folders',
  )).list.map(DriveFolder.fromJson).toList();

  Future<List<DriveFile>> _all(String path, Map<String, dynamic> query) async {
    final out = <DriveFile>[];
    for (var page = 1; page <= maxPages; page++) {
      final res = await _client.get(
        path,
        query: {...query, 'page': page, 'per_page': 100},
      );
      out.addAll(res.list.map(DriveFile.fromJson));
      if (!(res.pagination?.hasMore ?? false)) break;
    }
    return out;
  }

  /// Tệp trong thư mục [folderId] (null = gốc), lọc [search] ở máy chủ.
  Future<List<DriveFile>> files(String? folderId, {String? search}) =>
      _all('/drive/files', {'folder_id': folderId, 'search': search});

  Future<List<DriveFile>> trashed() => _all('/drive/files/trashed', const {});

  Future<DriveFolder> createFolder(String name, String? parentId) async =>
      DriveFolder.fromJson(
        (await _client.post(
          '/drive/folders',
          body: {'name': name.trim(), 'parent_id': parentId},
        )).object,
      );

  Future<DriveFolder> renameFolder(String id, String name) async =>
      DriveFolder.fromJson(
        (await _client.put(
          '/drive/folders/${pathSegment(id)}',
          body: {'name': name.trim()},
        )).object,
      );

  /// 409 khi thư mục còn tệp / thư mục con ("Thư mục không rỗng…").
  Future<void> deleteFolder(String id) =>
      _client.delete('/drive/folders/${pathSegment(id)}');

  Future<DriveFile> upload(UploadSource file, String? folderId) async =>
      DriveFile.fromJson(
        (await _client.uploadSource(
          '/drive/files',
          field: 'file',
          file: file,
          fields: {'folder_id': ?folderId},
        )).object,
      );

  /// Vào thùng rác.
  Future<void> deleteFile(String id) =>
      _client.delete('/drive/files/${pathSegment(id)}');

  /// Khôi phục; `restored_to_root` = thư mục cũ đã xoá, tệp về gốc.
  Future<({DriveFile file, bool toRoot})> restoreFile(String id) async {
    final o = (await _client.post(
      '/drive/files/${pathSegment(id)}/restore',
    )).object;
    return (file: DriveFile.fromJson(o), toRoot: o.flag('restored_to_root'));
  }

  Future<DriveStorage> storage() async =>
      DriveStorage.fromJson((await _client.get('/drive/storage')).object);
}

final workDocumentsApiProvider = Provider<WorkDocumentsApi>(
  (ref) => WorkDocumentsApi(ref.watch(apiClientProvider)),
);

final driveApiProvider = Provider<DriveApi>(
  (ref) => DriveApi(ref.watch(apiClientProvider)),
);
