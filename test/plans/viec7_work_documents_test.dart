import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:omni_app/app/apps/app_rail.dart';
import 'package:omni_app/app/apps/app_shell_layout.dart';
import 'package:omni_app/core/error/app_exception.dart';
import 'package:omni_app/core/module/nav_destination.dart';
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/design/theme/omni_theme.dart';
import 'package:omni_app/modules/plans/data/work_documents_api.dart';
import 'package:omni_app/modules/plans/domain/work_documents.dart';
import 'package:omni_app/modules/plans/presentation/document_history_page.dart';
import 'package:omni_app/modules/plans/presentation/document_tabs_page.dart';
import 'package:omni_app/modules/plans/presentation/document_viewer_page.dart';
import 'package:omni_app/modules/plans/presentation/drive_trash_page.dart';
import 'package:omni_app/modules/plans/presentation/widgets/doc_file_picking.dart';
import 'package:omni_app/modules/plans/presentation/work_documents_page.dart';
import 'package:omni_app/modules/plans/routes.dart';
import 'package:omni_app/modules/team/application/team_providers.dart';
import 'package:omni_app/security/permissions/access_policy.dart';
import 'package:omni_app/security/session/session.dart';
import 'package:omni_app/security/session/session_controller.dart';

/// VIEC-7 — Tài liệu + Tệp: tab theo danh mục (số tệp), nhóm, xem trực tiếp,
/// ⋯ tệp (chuyển nhóm, ghi chú 422 dưới ô, xoá hỏi lại), tải lên (trần 100 MB),
/// quyền (`crm.customers.update`, `drive.read` / `.write`), Tệp (409 xoá thư
/// mục còn tệp, thùng rác + khôi phục), Quản lý tab, Lịch sử, mục menu.
void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));

  const all = {
    'crm.customers.read',
    'crm.customers.update',
    'authorization.permissions.read',
    'system_options.read',
    'system_options.write',
    'drive.read',
    'drive.write',
  };
  late _FakeDocs docs;
  late _FakeDrive drive;
  late List<PickedUpload> picked;

  Future<void> pump(
    WidgetTester tester,
    String start, {
    Set<String> perms = all,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final router = GoRouter(
      initialLocation: start,
      routes: [
        GoRoute(
          path: '/work/documents',
          builder: (_, s) => WorkDocumentsPage(
            initialDrive: s.uri.queryParameters['tab'] == 'tep',
          ),
          routes: [
            GoRoute(
              path: PlanRoutes.docViewPath,
              builder: (_, s) => DocumentViewerPage(
                docId: s.uri.queryParameters['id'] ?? '',
                category: s.uri.queryParameters['tab'] ?? '',
              ),
            ),
            GoRoute(
              path: PlanRoutes.docHistoryPath,
              builder: (_, s) =>
                  DocumentHistoryPage(docId: s.uri.queryParameters['id']),
            ),
            GoRoute(
              path: PlanRoutes.docTabsPath,
              builder: (_, _) => const DocumentTabsPage(),
            ),
            GoRoute(
              path: PlanRoutes.driveTrashPath,
              builder: (_, _) => const DriveTrashPage(),
            ),
          ],
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          workDocumentsApiProvider.overrideWithValue(docs),
          driveApiProvider.overrideWithValue(drive),
          docFilePickerProvider.overrideWithValue(
            (source, {bool multiple = true}) async => picked,
          ),
          teamUserNameProvider.overrideWith((ref, id) async => 'Hằng Ni'),
          pdfPageRendererProvider.overrideWithValue(
            (_) => Stream.value(Uint8List(0)),
          ),
          sessionProvider.overrideWithValue(
            Session(
              status: SessionStatus.authenticated,
              user: const SessionUser(
                id: 'u-me',
                fullName: 'Tôi',
                email: 'a@b',
              ),
              policy: AccessPolicy(perms),
            ),
          ),
        ],
        child: MaterialApp.router(
          theme: OmniTheme.light(TargetPlatform.iOS),
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  setUp(() {
    docs = _FakeDocs();
    drive = _FakeDrive();
    picked = const [];
  });

  group('tính toán', () {
    test('cỡ tệp, kiểu xem, nhóm (Chung đầu), mã tab, câu báo', () {
      expect(formatBytes(296960), '290 KB');
      expect(formatBytes(1258291), '1,2 MB');
      expect(formatBytes((2.4 * 1024 * 1024 * 1024).round()), '2,4 GB');
      expect(formatBytes(10 * 1024 * 1024 * 1024), '10 GB');
      expect(docPreviewKind(null, 'a.PDF'), DocPreviewKind.pdf);
      expect(docPreviewKind('image/jpeg', 'a.jpg'), DocPreviewKind.image);
      expect(docPreviewKind(null, 'a.svg'), DocPreviewKind.other);
      expect(docPreviewKind(null, 'a.xlsx'), DocPreviewKind.sheet);
      expect(docPreviewKind(null, 'a.docx'), DocPreviewKind.other);
      final list = _docs().map(BusinessDoc.fromJson).toList();
      final folders = docFolders(list, const ['Bản nháp']);
      expect(folders.map((f) => '${f.name} ${f.count}'), [
        'Chung 2',
        'Bản nháp 0',
        'Đã ký 1',
      ]);
      expect(docFolderNameError(' Đã ký ', folders), 'Thư mục đã tồn tại');
      expect(docMoveBody('Chung'), {'folder': null});
      expect(docTabCodeError('Hồ_sơ'), 'Chỉ chữ thường, số, gạch dưới');
      expect(docTabCodeError('2026_ho_so'), isNull);
      expect(
        docUploadSummary(total: 3, failed: ['b.zip'], reason: 'Quá lớn'),
        'Tải được 2/3 tệp — lỗi: b.zip (Quá lớn)',
      );
      expect(docUploadSummary(total: 1, failed: const []), 'Đã tải tệp lên');
      expect(
        driveUploadSummary(total: 2, failed: const []),
        'Đã tải lên 2 tệp',
      );
    });

    test('nhật ký, đường dẫn thư mục, sắp xếp tệp', () {
      final e = DocAuditEntry.fromJson({
        'id': 'a1',
        'action': 'updated',
        'payload': {
          'target_label': 'HĐ.pdf',
          'fields': {
            'folder': {'from': null, 'to': 'Đã ký'},
          },
        },
      });
      expect(e.text, 'Chuyển HĐ.pdf vào nhóm Đã ký');
      expect(docAuditDetail(e, (_) => null), 'Đã ký');
      const f = [
        DriveFolder(id: 'a', name: 'Hợp đồng'),
        DriveFolder(id: 'b', name: '2026', parentId: 'a'),
      ];
      expect(driveBreadcrumb(f, 'b').map((x) => x.name), ['Hợp đồng', '2026']);
      final files = [
        DriveFile(id: '1', name: 'b', size: 5, createdAt: DateTime(2026, 1)),
        DriveFile(id: '2', name: 'a', size: 9, createdAt: DateTime(2026, 2)),
      ];
      expect(sortDriveFiles(files, DriveSort.date).first.id, '2');
      expect(sortDriveFiles(files, DriveSort.name).first.id, '2');
      expect(sortDriveFiles(files, DriveSort.size).first.id, '2');
    });
  });

  testWidgets('Tài liệu: tab có số, nhóm, dòng tệp, khay Chụp · Tải lên', (
    t,
  ) async {
    await pump(t, '/work/documents');
    expect(find.byKey(const ValueKey('docs-seg')), findsOneWidget);
    // Lọc gọn (duyệt 09/12/2026): nhóm tài liệu + thư mục là hai chip ⌄.
    expect(find.text('Hợp đồng 3'), findsOneWidget);
    expect(find.text('Chung 2'), findsOneWidget);
    expect(find.text('Hợp đồng DH-2026-0156 Lê Thu Hà.pdf'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('docs-tabs')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('docs-tab-quote')), findsOneWidget);
    expect(find.text('Báo giá 0'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('docs-tab-contract')));
    await t.pumpAndSettle();
    // Thư mục "Đã ký".
    await openDocFolder(t, 'Đã ký');
    expect(find.text('HĐ ký.pdf'), findsOneWidget);
    expect(find.byKey(const ValueKey('docs-camera')), findsOneWidget);
    expect(find.byKey(const ValueKey('docs-upload')), findsOneWidget);
    // Lịch sử + Nhóm tài liệu: trong ⋮ cuối hàng dưới thanh trên.
    await t.tap(find.byKey(const ValueKey('docs-more')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('docs-history')), findsOneWidget);
    expect(find.byKey(const ValueKey('docs-manage-tabs')), findsOneWidget);
  });

  testWidgets('chỉ xem: không khay, ⋯ không có Thay / Chuyển / Xoá', (t) async {
    await pump(t, '/work/documents', perms: {'crm.customers.read.own'});
    expect(find.byKey(const ValueKey('docs-dock')), findsNothing);
    // Không có `drive.read` → không có phân đoạn Tệp.
    expect(find.byKey(const ValueKey('docs-seg')), findsNothing);
    await t.tap(find.byKey(const ValueKey('doc-more-bd-1')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('doc-act-save')), findsOneWidget);
    expect(find.byKey(const ValueKey('doc-act-replace')), findsNothing);
    expect(find.byKey(const ValueKey('doc-act-move')), findsNothing);
    expect(find.byKey(const ValueKey('doc-act-delete')), findsNothing);
    expect(find.byKey(const ValueKey('doc-act-history')), findsNothing);
  });

  testWidgets('⋯ Xoá hỏi lại rồi mới xoá hẳn', (t) async {
    await pump(t, '/work/documents');
    await t.tap(find.byKey(const ValueKey('doc-more-bd-1')));
    await t.pumpAndSettle();
    expect(find.textContaining('Hằng Ni'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('doc-act-delete')));
    await t.pumpAndSettle();
    expect(
      find.text('Xoá tệp “Hợp đồng DH-2026-0156 Lê Thu Hà.pdf”?'),
      findsOneWidget,
    );
    expect(
      find.text('Tệp bị xoá hẳn khỏi máy chủ, không khôi phục được.'),
      findsOneWidget,
    );
    expect(docs.calls, isEmpty);
    await t.tap(find.text('Xoá').last);
    await t.pumpAndSettle();
    expect(docs.calls, ['delete bd-1']);
  });

  testWidgets('Chuyển vào nhóm: tạo thư mục mới rồi chuyển', (t) async {
    await pump(t, '/work/documents');
    await t.tap(find.byKey(const ValueKey('doc-more-bd-1')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('doc-act-move')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('doc-move-sheet')), findsOneWidget);
    await t.enterText(find.byKey(const ValueKey('doc-folder-new')), 'Bản nháp');
    await t.tap(find.byKey(const ValueKey('doc-folder-create')));
    await t.pumpAndSettle();
    expect(find.text('Chuyển vào Bản nháp'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('doc-move-save')));
    await t.pumpAndSettle();
    expect(docs.calls, ['update bd-1 {folder: Bản nháp}']);
  });

  testWidgets('Ghi chú: 422 hiện dưới ô, không đóng sheet', (t) async {
    docs.updateError = const ValidationException(
      'Dữ liệu không hợp lệ.',
      errors: {
        'note': ['Ghi chú tối đa 1000 ký tự.'],
      },
    );
    await pump(t, '/work/documents');
    await t.tap(find.byKey(const ValueKey('doc-more-bd-1')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('doc-act-note')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('doc-note')), 'Ghi chú mới');
    await t.tap(find.byKey(const ValueKey('doc-note-save')));
    await t.pumpAndSettle();
    expect(find.text('Ghi chú tối đa 1000 ký tự.'), findsOneWidget);
    expect(find.byKey(const ValueKey('doc-note-sheet')), findsOneWidget);
  });

  testWidgets('Tải lên: bỏ tệp quá 100 MB, gửi vào nhóm đang chọn', (t) async {
    picked = [
      (file: (name: 'to.zip', path: 'x', bytes: null), size: docMaxBytes + 1),
      (file: (name: 'nho.pdf', path: 'y', bytes: null), size: 1000),
    ];
    await pump(t, '/work/documents');
    await openDocFolder(t, 'Đã ký');
    await t.tap(find.byKey(const ValueKey('docs-upload')));
    await t.pumpAndSettle();
    expect(docs.calls, ['upload contract nho.pdf Đã ký']);
  });

  testWidgets('Xem trực tiếp: Word không xem được, có Tải về', (t) async {
    await pump(t, '/work/documents');
    await t.tap(find.text('Phụ lục.docx'));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('doc-view-unsupported')), findsOneWidget);
    expect(find.byKey(const ValueKey('doc-view-save')), findsOneWidget);
    expect(find.byKey(const ValueKey('doc-view-share')), findsNothing);
  });

  testWidgets('Tệp: thư mục, xoá thư mục còn tệp báo lý do 409', (t) async {
    await pump(t, '/work/documents?tab=tep');
    expect(find.text('Hợp đồng'), findsOneWidget);
    expect(find.text('Sổ tay.pdf'), findsOneWidget);
    expect(find.text('2,4 GB / 10 GB'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('drive-folder-more-df-1')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('drive-folder-delete')));
    await t.pumpAndSettle();
    await t.tap(find.text('Xoá').last);
    await t.pumpAndSettle();
    expect(find.text('Chưa xoá được thư mục “Hợp đồng”'), findsOneWidget);
    expect(
      find.text('Thư mục không rỗng — hãy xoá/di chuyển nội dung trước.'),
      findsOneWidget,
    );
    // Vào thư mục: đường dẫn Workspace › Hợp đồng.
    await t.tap(find.text('Đã hiểu'));
    await t.pumpAndSettle();
    await t.tap(find.text('Hợp đồng'));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('drive-crumb-df-1')), findsOneWidget);
    expect(find.text('HĐ Tanaka.pdf'), findsOneWidget);
  });

  testWidgets('Tệp chỉ đọc: không khay, ⋯ tệp không có Xoá', (t) async {
    await pump(t, '/work/documents?tab=tep', perms: {'drive.read'});
    expect(find.byKey(const ValueKey('drive-dock')), findsNothing);
    expect(find.byKey(const ValueKey('drive-folder-more-df-1')), findsNothing);
    await t.tap(find.byKey(const ValueKey('drive-file-more-fl-6')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('drive-file-delete')), findsNothing);
  });

  testWidgets('Thư mục mới: 422 dưới ô tên', (t) async {
    drive.createError = const ValidationException(
      'Dữ liệu không hợp lệ.',
      errors: {
        'name': ['Tên thư mục tối đa 128 ký tự.'],
      },
    );
    await pump(t, '/work/documents?tab=tep');
    await t.tap(find.byKey(const ValueKey('drive-new-folder')));
    await t.pumpAndSettle();
    expect(find.text('trong Workspace'), findsOneWidget);
    await t.enterText(find.byKey(const ValueKey('drive-folder-name')), 'X');
    await t.tap(find.byKey(const ValueKey('drive-folder-save')));
    await t.pumpAndSettle();
    expect(find.text('Tên thư mục tối đa 128 ký tự.'), findsOneWidget);
  });

  testWidgets('Thùng rác tệp: Khôi phục', (t) async {
    await pump(t, '/work/documents/rac');
    expect(find.text('Báo giá cũ.xlsx'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('drive-restore-fl-7')));
    await t.pumpAndSettle();
    expect(drive.calls, ['restore fl-7']);
  });

  testWidgets('Quản lý tab: mã sai mờ Lưu, 422 mã trùng dưới ô', (t) async {
    docs.createError = const ValidationException(
      'Dữ liệu không hợp lệ.',
      errors: {
        'code': ['Mã này đã có trong danh mục.'],
      },
    );
    await pump(t, '/work/documents/tab');
    expect(find.text('Hồ sơ cũ'), findsOneWidget);
    expect(find.text('Hiện lại'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('doc-tabs-add')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('doc-tab-code')), 'Hồ_sơ');
    await t.enterText(find.byKey(const ValueKey('doc-tab-label')), 'Hồ sơ');
    await t.pump();
    expect(find.text('Chỉ chữ thường, số, gạch dưới'), findsOneWidget);
    final save = find.byKey(const ValueKey('doc-tab-save'));
    expect(t.widget<FilledButton>(save).onPressed, isNull);
    await t.enterText(find.byKey(const ValueKey('doc-tab-code')), 'contract');
    await t.pump();
    await t.tap(save);
    await t.pumpAndSettle();
    expect(find.text('Mã này đã có trong danh mục.'), findsOneWidget);
  });

  testWidgets('Lịch sử tài liệu: nhóm theo ngày, câu việc', (t) async {
    await pump(t, '/work/documents/lich-su');
    // Đầu nhóm viết HOA (OmniGroupHeader).
    expect(find.text('HÔM NAY'), findsOneWidget);
    expect(find.text('Tải lên HĐ.pdf'), findsOneWidget);
    expect(find.textContaining('Tab Hợp đồng'), findsOneWidget);
  });

  testWidgets('Lịch sử: thiếu quyền nhật ký → không quyền', (t) async {
    await pump(t, '/work/documents/lich-su', perms: {'crm.customers.read'});
    expect(find.byKey(const ValueKey('doc-history-denied')), findsOneWidget);
  });

  test('menu Công việc: Tài liệu bật, Tệp là phân đoạn (không dòng riêng)', () {
    expect(appItemSpecs['documents']?.routeName, PlanRoutes.documents);
    expect(appItemSpecs['documents']?.label, 'Tài liệu');
    expect(appItemSpecs.containsKey('drive'), isFalse);
    expect(tabLabels['plans.documents'], 'Tài liệu');
    ShellItem item(String key) => ShellItem(
      key: key,
      entry: ModuleNavEntry(
        moduleId: 't',
        label: appItemSpecs[key]!.label ?? key,
        icon: LucideIcons.circle,
        selectedIcon: LucideIcons.circle,
        routeName: appItemSpecs[key]!.routeName,
        area: NavArea.work,
      ),
    );
    final workRail = railEntriesOf(
      ShellApp(
        key: 'work',
        name: 'Công việc',
        icon: LucideIcons.circle,
        items: [item('archived_tasks')],
      ),
    );
    final salesRail = railEntriesOf(
      ShellApp(
        key: 'sales',
        name: 'Bán hàng',
        icon: LucideIcons.circle,
        items: [item('documents')],
      ),
    );
    expect(workRail.single.heading, 'Lưu trữ');
    expect(workRail.single.single.key, 'archived_tasks');
    expect(salesRail.single.heading, 'Tài liệu');
    expect(salesRail.single.single.key, 'documents');
  });
}

List<Map<String, dynamic>> _docs() {
  final now = DateTime.now().toUtc().toIso8601String();
  Map<String, dynamic> d(String id, String name, {String? folder}) => {
    'id': id,
    'category': 'contract',
    'folder': folder,
    'file_name': name,
    'size': 296960,
    'uploaded_by': 'u-1',
    'created_at': now,
    'updated_at': now,
  };
  return [
    d('bd-1', 'Hợp đồng DH-2026-0156 Lê Thu Hà.pdf'),
    d('bd-2', 'Phụ lục.docx'),
    d('bd-3', 'HĐ ký.pdf', folder: 'Đã ký'),
  ];
}

class _FakeDocs extends WorkDocumentsApi {
  _FakeDocs() : super(ApiClient(Dio()));

  final calls = <String>[];
  Object? updateError;
  Object? createError;

  @override
  Future<List<DocCategory>> tabs() async => const [
    DocCategory(id: 'c1', code: 'contract', label: 'Hợp đồng', sortOrder: 1),
    DocCategory(id: 'c2', code: 'quote', label: 'Báo giá', sortOrder: 2),
  ];

  @override
  Future<List<DocCategory>> manageTabs() async => const [
    DocCategory(
      id: 'c1',
      code: 'contract',
      label: 'Hợp đồng',
      sortOrder: 1,
      isSystem: true,
    ),
    DocCategory(
      id: 'c9',
      code: 'ho_so_cu',
      label: 'Hồ sơ cũ',
      sortOrder: 9,
      isSystem: true,
      isActive: false,
    ),
  ];

  @override
  Future<DocCategory> createTab(Map<String, Object?> body) async {
    calls.add('createTab ${body['code']}');
    if (createError != null) throw createError!;
    return DocCategory.fromJson({...body, 'id': 'new'});
  }

  @override
  Future<Map<String, int>> counts(List<String> categories) async => {
    'contract': 3,
    'quote': 0,
  };

  @override
  Future<List<BusinessDoc>> documents(String category) async =>
      category == 'contract'
      ? _docs().map(BusinessDoc.fromJson).toList()
      : const [];

  @override
  Future<BusinessDoc> upload(
    String category,
    UploadSource file, {
    String? folder,
  }) async {
    calls.add('upload $category ${file.name} $folder');
    return BusinessDoc(id: 'n', category: category, fileName: file.name);
  }

  @override
  Future<BusinessDoc> update(String id, Map<String, Object?> body) async {
    if (updateError != null) throw updateError!;
    calls.add('update $id $body');
    return BusinessDoc(id: id, category: 'contract', fileName: 'x');
  }

  @override
  Future<void> delete(String id) async => calls.add('delete $id');

  @override
  Future<Uint8List> download(String id) async => Uint8List.fromList([1, 2]);

  @override
  Future<List<DocAuditEntry>> history({String? id}) async => [
    DocAuditEntry.fromJson({
      'id': 'a1',
      'action': 'created',
      'actor_id': 'u-1',
      'created_at': DateTime.now().toUtc().toIso8601String(),
      'payload': {
        'target_label': 'HĐ.pdf',
        'fields': {
          'category': {'from': null, 'to': 'contract'},
        },
      },
    }),
  ];
}

class _FakeDrive extends DriveApi {
  _FakeDrive() : super(ApiClient(Dio()));

  final calls = <String>[];
  Object? createError;

  @override
  Future<List<DriveFolder>> folders() async => const [
    DriveFolder(id: 'df-1', name: 'Hợp đồng'),
    DriveFolder(id: 'df-2', name: '2026', parentId: 'df-1'),
  ];

  @override
  Future<List<DriveFile>> files(String? folderId, {String? search}) async =>
      folderId == 'df-1'
      ? const [DriveFile(id: 'fl-1', name: 'HĐ Tanaka.pdf', folderId: 'df-1')]
      : const [DriveFile(id: 'fl-6', name: 'Sổ tay.pdf', size: 5400000)];

  @override
  Future<List<DriveFile>> trashed() async => const [
    DriveFile(id: 'fl-7', name: 'Báo giá cũ.xlsx', size: 49152),
  ];

  @override
  Future<DriveStorage> storage() async => DriveStorage(
    used: (2.4 * 1024 * 1024 * 1024).round(),
    quota: 10 * 1024 * 1024 * 1024,
  );

  @override
  Future<void> deleteFolder(String id) async {
    calls.add('deleteFolder $id');
    throw const RequestRejectedException(
      'Thư mục không rỗng — hãy xoá/di chuyển nội dung trước.',
      code: '409',
    );
  }

  @override
  Future<DriveFolder> createFolder(String name, String? parentId) async {
    if (createError != null) throw createError!;
    return DriveFolder(id: 'n', name: name, parentId: parentId);
  }

  @override
  Future<({DriveFile file, bool toRoot})> restoreFile(String id) async {
    calls.add('restore $id');
    return (file: DriveFile(id: id, name: 'x'), toRoot: false);
  }
}

/// Mở chip thư mục rồi chọn [name] trong menu.
Future<void> openDocFolder(WidgetTester t, String name) async {
  await t.tap(find.byKey(const ValueKey('docs-folders')));
  await t.pumpAndSettle();
  await t.tap(find.byKey(ValueKey('docs-folder-$name')));
  await t.pumpAndSettle();
}
