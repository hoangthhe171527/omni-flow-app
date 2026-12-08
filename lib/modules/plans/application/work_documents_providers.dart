import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/error/app_exception.dart';
import '../../../core/network/active_tenant.dart';
import '../../../core/network/api_client.dart';
import '../../../security/session/session_controller.dart';
import '../data/work_documents_api.dart';
import '../domain/work_documents.dart';

/// Quyền của Tài liệu + Tệp theo route API (web #274 gác đúng như vậy):
/// - Tài liệu: xem bất kỳ `crm.customers.read*`; tải lên / thay / chuyển nhóm
///   / ghi chú / xoá `crm.customers.update`; lịch sử cần quyền xem nhật ký.
/// - Quản lý tab: xem `system_options.read`, ghi `system_options.write`.
/// - Tệp: vào cần `drive.read`; nút ghi chỉ khi có `drive.write`.
class DocPerms {
  const DocPerms({
    this.read = false,
    this.manage = false,
    this.history = false,
    this.tabsRead = false,
    this.tabsWrite = false,
    this.driveRead = false,
    this.driveWrite = false,
  });

  final bool read;
  final bool manage;
  final bool history;
  final bool tabsRead;
  final bool tabsWrite;
  final bool driveRead;
  final bool driveWrite;
}

final docPermsProvider = Provider<DocPerms>((ref) {
  final p = ref.watch(sessionProvider).policy;
  final read = p.canAny(docReadPermissions);
  final tabsRead = p.can('system_options.read');
  final driveRead = p.can('drive.read');
  return DocPerms(
    read: read,
    manage: read && p.can('crm.customers.update'),
    history: read && p.canAny(auditReadPermissions),
    tabsRead: tabsRead,
    tabsWrite: tabsRead && p.can('system_options.write'),
    driveRead: driveRead,
    driveWrite: driveRead && p.can('drive.write'),
  );
});

// ------------------------------------------------------------ Tài liệu

/// Tab đang bật, theo thứ tự.
final docTabsProvider = FutureProvider.autoDispose<List<DocCategory>>(
  (ref) async =>
      activeDocTabs(await ref.watch(workDocumentsApiProvider).tabs()),
);

/// Số tệp mỗi tab (số cạnh tên tab).
final docCountsProvider = FutureProvider.autoDispose<Map<String, int>>((
  ref,
) async {
  final tabs = await ref.watch(docTabsProvider.future);
  return ref.watch(workDocumentsApiProvider).counts([
    for (final t in tabs) t.code,
  ]);
});

/// Tài liệu của một tab.
final businessDocsProvider = FutureProvider.autoDispose
    .family<List<BusinessDoc>, String>(
      (ref, category) =>
          ref.watch(workDocumentsApiProvider).documents(category),
    );

/// Thư mục tạo tay, chưa có tệp (theo mã tab). API chưa có danh sách thư mục
/// (web giữ ở localStorage — `kiem-dinh.md` mục 7): app giữ trong phiên, theo
/// công ty; thư mục thành "thật" khi có tệp chuyển vào.
final docExtraFoldersProvider = StateProvider<Map<String, List<String>>>((ref) {
  ref.watch(activeTenantIdProvider);
  return const {};
});

/// Mọi tab kể cả đã ẩn (Quản lý tab).
final docTabsManageProvider = FutureProvider.autoDispose<List<DocCategory>>(
  (ref) async =>
      sortedDocTabs(await ref.watch(workDocumentsApiProvider).manageTabs()),
);

/// Lịch sử: một tệp ([id]) hoặc mọi tài liệu (null).
final docHistoryProvider = FutureProvider.autoDispose
    .family<List<DocAuditEntry>, String?>(
      (ref, id) => ref.watch(workDocumentsApiProvider).history(id: id),
    );

/// Nội dung một tệp (xem trực tiếp).
final docBytesProvider = FutureProvider.autoDispose.family<Uint8List, String>(
  (ref, id) => ref.watch(workDocumentsApiProvider).download(id),
);

/// Kết quả một lượt tải nhiều tệp: số tệp gửi, tên tệp lỗi, lý do lỗi đầu.
typedef UploadOutcome = ({int total, List<String> failed, String reason});

/// Các lượt GHI của Tài liệu: ghi xong làm mới danh sách tab + số đếm.
class DocActions {
  const DocActions(this._ref, this._api);

  final Ref _ref;
  final WorkDocumentsApi _api;

  void _refresh(String category) {
    _ref.invalidate(businessDocsProvider(category));
    _ref.invalidate(docCountsProvider);
    _ref.invalidate(docHistoryProvider);
  }

  /// Gửi TUẦN TỰ từng tệp (như web `onPick`): tệp lỗi không kéo tệp khác.
  Future<UploadOutcome> upload(
    String category,
    List<UploadSource> files, {
    String? folder,
  }) async {
    final failed = <String>[];
    var reason = '';
    for (final f in files) {
      try {
        await _api.upload(category, f, folder: folder);
      } on Object catch (e) {
        failed.add(f.name);
        if (reason.isEmpty) reason = humanError(e);
      }
    }
    _refresh(category);
    return (total: files.length, failed: failed, reason: reason);
  }

  Future<BusinessDoc> replace(BusinessDoc doc, UploadSource file) async {
    final d = await _api.replace(doc.id, file);
    _ref.invalidate(docBytesProvider(doc.id));
    _refresh(doc.category);
    return d;
  }

  Future<BusinessDoc> move(BusinessDoc doc, String folder) async {
    final d = await _api.update(doc.id, docMoveBody(folder));
    _refresh(doc.category);
    return d;
  }

  Future<BusinessDoc> saveNote(BusinessDoc doc, String note) async {
    final d = await _api.update(doc.id, docNoteBody(note));
    _refresh(doc.category);
    return d;
  }

  Future<void> delete(BusinessDoc doc) async {
    await _api.delete(doc.id);
    _refresh(doc.category);
  }

  void addFolder(String category, String name) {
    final n = _ref.read(docExtraFoldersProvider.notifier);
    n.state = {
      ...n.state,
      category: [...?n.state[category], name.trim()],
    };
  }

  void removeFolder(String category, String name) {
    final n = _ref.read(docExtraFoldersProvider.notifier);
    n.state = {
      ...n.state,
      category: [
        for (final f in n.state[category] ?? const <String>[])
          if (f != name) f,
      ],
    };
  }

  void _refreshTabs() {
    _ref.invalidate(docTabsManageProvider);
    _ref.invalidate(docTabsProvider);
  }

  Future<DocCategory> createTab(Map<String, Object?> body) async {
    final c = await _api.createTab(body);
    _refreshTabs();
    return c;
  }

  Future<DocCategory> updateTab(String id, Map<String, Object?> body) async {
    final c = await _api.updateTab(id, body);
    _refreshTabs();
    return c;
  }

  /// Tab hệ thống không xoá được: ẩn cho công ty này (`is_active: false`,
  /// web `handleDelete`). Tab riêng: xoá thật.
  Future<void> removeTab(DocCategory tab) async {
    if (tab.isSystem) {
      await _api.updateTab(tab.id, {'is_active': false});
    } else {
      await _api.deleteTab(tab.id);
    }
    _refreshTabs();
  }

  Future<void> unhideTab(DocCategory tab) async {
    await _api.updateTab(tab.id, {'is_active': true});
    _refreshTabs();
  }
}

final docActionsProvider = Provider<DocActions>(
  (ref) => DocActions(ref, ref.watch(workDocumentsApiProvider)),
);

// ------------------------------------------------------------ Tệp

/// Thư mục đang xem + chữ tìm (khoá của [driveFilesProvider]).
typedef DriveQuery = ({String? folder, String search});

final driveFoldersProvider = FutureProvider.autoDispose<List<DriveFolder>>(
  (ref) => ref.watch(driveApiProvider).folders(),
);

final driveFilesProvider = FutureProvider.autoDispose
    .family<List<DriveFile>, DriveQuery>(
      (ref, q) => ref
          .watch(driveApiProvider)
          .files(q.folder, search: q.search.isEmpty ? null : q.search),
    );

final driveStorageProvider = FutureProvider.autoDispose<DriveStorage>(
  (ref) => ref.watch(driveApiProvider).storage(),
);

final driveTrashProvider = FutureProvider.autoDispose<List<DriveFile>>(
  (ref) => ref.watch(driveApiProvider).trashed(),
);

class DriveActions {
  const DriveActions(this._ref, this._api);

  final Ref _ref;
  final DriveApi _api;

  void _refresh() {
    _ref.invalidate(driveFoldersProvider);
    _ref.invalidate(driveFilesProvider);
    _ref.invalidate(driveStorageProvider);
    _ref.invalidate(driveTrashProvider);
  }

  /// Tuần tự từng tệp; trả kết quả như [DocActions.upload].
  Future<UploadOutcome> upload(List<UploadSource> files, String? folder) async {
    final failed = <String>[];
    var reason = '';
    for (final f in files) {
      try {
        await _api.upload(f, folder);
      } on Object catch (e) {
        failed.add(f.name);
        if (reason.isEmpty) reason = humanError(e);
      }
    }
    _refresh();
    return (total: files.length, failed: failed, reason: reason);
  }

  Future<DriveFolder> createFolder(String name, String? parent) async {
    final f = await _api.createFolder(name, parent);
    _refresh();
    return f;
  }

  Future<DriveFolder> renameFolder(String id, String name) async {
    final f = await _api.renameFolder(id, name);
    _refresh();
    return f;
  }

  Future<void> deleteFolder(String id) async {
    await _api.deleteFolder(id);
    _refresh();
  }

  Future<void> deleteFile(String id) async {
    await _api.deleteFile(id);
    _refresh();
  }

  Future<bool> restoreFile(String id) async {
    final r = await _api.restoreFile(id);
    _refresh();
    return r.toRoot;
  }
}

final driveActionsProvider = Provider<DriveActions>(
  (ref) => DriveActions(ref, ref.watch(driveApiProvider)),
);
