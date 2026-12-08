import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/core/error/app_exception.dart';
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/demo/demo_app.dart';
import 'package:omni_app/demo/demo_backend.dart';
import 'package:omni_app/modules/plans/data/work_documents_api.dart';
import 'package:omni_app/modules/plans/domain/work_documents.dart';
import 'package:omni_app/modules/tasks/data/tasks_api.dart';

/// Máy chủ demo VIEC-7: Tài liệu + Tệp mở được qua đúng lớp API của app; ghi
/// hiện lại ở lượt đọc sau; lỗi như API (409 xoá thư mục còn nội dung, 422
/// mã tab, tab hệ thống không xoá được); nhãn việc (`TASK_LABEL`) vẫn đi
/// đường cũ.
void main() {
  late WorkDocumentsApi docs;
  late DriveApi drive;
  late ApiClient client;

  setUp(() {
    final dio = Dio(BaseOptions(baseUrl: 'http://demo.local'))
      ..httpClientAdapter = DemoApiAdapter(
        buildDemoRoutes(),
        latency: Duration.zero,
      );
    client = ApiClient(dio);
    docs = WorkDocumentsApi(client);
    drive = DriveApi(client);
  });

  test('tab, số tệp, tài liệu, nội dung tệp, lịch sử', () async {
    final tabs = activeDocTabs(await docs.tabs());
    expect(tabs.map((t) => t.label), [
      'Hợp đồng',
      'Báo giá',
      'Hướng dẫn',
      'Bảo hành',
    ]);
    final counts = await docs.counts([for (final t in tabs) t.code]);
    expect(counts['contract'], 5);
    final list = await docs.documents('contract');
    expect(list, hasLength(5));
    expect(docFolders(list, const []).map((f) => f.name), ['Chung', 'Đã ký']);
    final pdf = list.firstWhere((d) => d.ext == 'pdf');
    final Uint8List bytes = await docs.download(pdf.id);
    // `%PDF` — byte thật, không bọc JSON.
    expect(bytes.sublist(0, 4), [0x25, 0x50, 0x44, 0x46]);
    final history = await docs.history();
    expect(history.any((e) => e.action == 'deleted'), isTrue);
    expect((await docs.history(id: pdf.id)).single.text, startsWith('Tải lên'));
  });

  test('chuyển nhóm, ghi chú, xoá ghi lại nhật ký', () async {
    final list = await docs.documents('contract');
    final d = list.firstWhere((x) => x.folder == null);
    final moved = await docs.update(d.id, docMoveBody('Đã ký'));
    expect(moved.folderName, 'Đã ký');
    final noted = await docs.update(d.id, docNoteBody('Bản gốc ở tủ 3'));
    expect(noted.note, 'Bản gốc ở tủ 3');
    final h = await docs.history(id: d.id);
    expect(h.first.text, startsWith('Sửa ghi chú'));
    await docs.delete(d.id);
    expect(
      (await docs.documents('contract')).any((x) => x.id == d.id),
      isFalse,
    );
  });

  test('Quản lý tab: thêm, mã sai 422, ẩn tab hệ thống, nhãn việc', () async {
    final all = await docs.manageTabs();
    expect(all.where((t) => t.hidden).map((t) => t.label), ['Hồ sơ cũ']);
    await expectLater(
      docs.createTab(docTabCreateBody(code: 'Hồ_sơ', label: 'Hồ sơ')),
      throwsA(
        isA<ValidationException>().having(
          (e) => e.firstFor('code'),
          'code',
          isNotNull,
        ),
      ),
    );
    final c = await docs.createTab(
      docTabCreateBody(code: 'ho_so', label: 'Hồ sơ khách', order: 5),
    );
    expect(
      activeDocTabs(await docs.tabs()).map((t) => t.code),
      contains('ho_so'),
    );
    await docs.deleteTab(c.id);
    final system = all.firstWhere((t) => t.isSystem && t.isActive);
    await expectLater(
      docs.deleteTab(system.id),
      throwsA(isA<ValidationException>()),
    );
    await docs.updateTab(system.id, {'is_active': false});
    expect(
      activeDocTabs(await docs.tabs()).any((t) => t.id == system.id),
      isFalse,
    );
    // Nhãn việc vẫn ở `work_demo`.
    expect(await TasksApi(client).taskLabels(), isNotEmpty);
  });

  test('Tệp: thư mục lồng, 409 thư mục còn tệp, thùng rác', () async {
    final folders = await drive.folders();
    final root = driveChildren(folders, null);
    expect(root.map((f) => f.name), containsAll(['Hợp đồng', 'Ảnh kiện hàng']));
    final hd = root.firstWhere((f) => f.name == 'Hợp đồng');
    expect(driveChildren(folders, hd.id).map((f) => f.name), contains('2026'));
    final files = await drive.files(hd.id);
    expect(files, isNotEmpty);
    await expectLater(
      drive.deleteFolder(hd.id),
      throwsA(
        isA<AppException>().having(
          (e) => e.message,
          'message',
          contains('không rỗng'),
        ),
      ),
    );
    final trashed = await drive.trashed();
    expect(trashed, hasLength(2));
    // Thư mục cũ đã mất → khôi phục về Workspace.
    final orphan = trashed.firstWhere((f) => f.folderId == 'df-9');
    expect((await drive.restoreFile(orphan.id)).toRoot, isTrue);
    await drive.deleteFile(files.first.id);
    expect(await drive.trashed(), hasLength(2));
    final storage = await drive.storage();
    expect(storage.label, '2,4 GB / 10 GB');
  });
}
