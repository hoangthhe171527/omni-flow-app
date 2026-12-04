import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/design/components/components.dart';
import 'package:omni_app/modules/inventory/application/kho_moi_providers.dart';
import 'package:omni_app/modules/inventory/presentation/kho_adjust_page.dart';
import 'package:omni_app/modules/inventory/presentation/kho_lot_page.dart';
import 'package:omni_app/modules/inventory/presentation/kho_out_page.dart';
import 'package:omni_app/modules/inventory/presentation/kho_stock_page.dart';
import 'package:omni_app/modules/inventory/presentation/kho_unit_page.dart';
import 'package:omni_app/modules/inventory/presentation/suppliers_page.dart';
import 'package:omni_app/modules/inventory/presentation/widgets/kho_files_ui.dart';
import 'package:omni_app/security/permissions/access_policy.dart';
import 'package:omni_app/security/session/session.dart';
import 'package:omni_app/security/session/session_controller.dart';

/// Kho / Nhập khẩu Đợt 4 trên app (duyệt 04/12/2026, artifact app-0412):
/// Sửa NCC bản gọn, sheet Thanh lý, chi tiết phiếu (người mua, tệp, sửa phiếu
/// Đã ghi), lọc NCC ở Tồn kho, lọc Lô / Loại ở Hàng đã giao, chứng từ lô.
/// Thiếu khả năng `kho.dot4` / `nk.dot4` → ẩn phần mới.
void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));

  const allCaps = {'kho', 'kho.dot4', 'nk.dot4'};

  Future<_Api> pump(
    WidgetTester t,
    Widget home,
    _Api api, {
    Set<String> caps = allCaps,
    Set<String> perms = const {'kho.read', 'kho.write', 'kho.adjust'},
    double height = 1600,
  }) async {
    t.view.physicalSize = Size(390, height);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final dio = Dio(BaseOptions(baseUrl: 'http://api.test'))
      ..httpClientAdapter = api;
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          khoMoiApiProvider.overrideWithValue(KhoMoiApi(ApiClient(dio))),
          khoTodayProvider.overrideWithValue('2026-12-04'),
          khoFilePickerProvider.overrideWithValue(
            (source) async => source == KhoPickSource.camera
                ? (path: 'C:/khong-co/bien-ban.jpg', name: 'bien-ban.jpg')
                : (path: 'C:/khong-co/SC-2611.pdf', name: 'SC-2611.pdf'),
          ),
          // Tải tệp thật cần tệp trên đĩa: lượt tải trả tham chiếu giả, mọi
          // lượt ghi khác đi qua máy chủ giả.
          khoDot4ActionsProvider.overrideWith(
            (ref) => _FakeUpload(ref, ref.watch(khoMoiApiProvider), api),
          ),
          sessionProvider.overrideWithValue(
            Session(
              status: SessionStatus.authenticated,
              policy: AccessPolicy(perms),
              apiCapabilities: caps,
            ),
          ),
        ],
        child: MaterialApp(home: home),
      ),
    );
    await t.pumpAndSettle();
    return api;
  }

  group('Sửa NCC bản gọn', () {
    _Api api({Object? putReply}) => _Api({
      'GET /kho/suppliers/s1': (_) => _supplier,
      'GET /kho/lots': (_) => <Object>[],
      'PUT /kho/suppliers/s1': (o) => putReply ?? _supplier,
    });

    testWidgets('chỉ gửi trường đổi; tài khoản đầu sửa, tài khoản sau giữ', (
      t,
    ) async {
      final server = await pump(
        t,
        const SupplierDetailPage(supplierId: 's1'),
        api(),
      );
      expect(find.text('NCC007'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('inv-sup-edit')));
      await t.pumpAndSettle();
      expect(find.text('Sửa nhà cung cấp'), findsOneWidget);
      await t.enterText(
        find.byKey(const ValueKey('sup-edit-contact-input')),
        'Sato Yui',
      );
      await t.enterText(
        find.byKey(const ValueKey('sup-edit-bank-input')),
        'SMBC',
      );
      await t.ensureVisible(find.byKey(const ValueKey('sup-edit-off-switch')));
      await t.tap(find.byKey(const ValueKey('sup-edit-off-switch')));
      await t.pump();
      await t.tap(find.byKey(const ValueKey('sup-edit-save')));
      await t.pumpAndSettle();
      final put = server.writes.single;
      expect(put.$1, 'PUT /kho/suppliers/s1');
      expect(put.$2, {
        'contact': 'Sato Yui',
        'off': true,
        'accts': [
          {
            'kind': 'company',
            'no': '0123456',
            'owner': 'Tanaka Gakki KK',
            'bank': 'SMBC',
            'swift': 'BOTKJPJT',
          },
          {
            'kind': 'personal',
            'no': '999',
            'owner': null,
            'bank': 'JP Bank',
            'swift': null,
          },
        ],
      });
      expect(find.text('Sửa nhà cung cấp'), findsNothing);
      expect(find.text('Đã lưu Tanaka Gakki.'), findsOneWidget);
    });

    testWidgets('422 tên trùng: câu hiện dưới ô, sheet ở lại', (t) async {
      await pump(
        t,
        const SupplierDetailPage(supplierId: 's1'),
        api(
          putReply: const _Reply(422, {
            'message': 'Tên nhà cung cấp đã có.',
            'errors': {
              'name': ['Tên nhà cung cấp đã có.'],
            },
          }),
        ),
      );
      await t.tap(find.byKey(const ValueKey('inv-sup-edit')));
      await t.pumpAndSettle();
      await t.enterText(
        find.byKey(const ValueKey('sup-edit-name-input')),
        'Kawai Shop',
      );
      await t.tap(find.byKey(const ValueKey('sup-edit-save')));
      await t.pumpAndSettle();
      expect(find.text('Tên nhà cung cấp đã có.'), findsOneWidget);
      expect(find.text('Sửa nhà cung cấp'), findsOneWidget);
    });

    testWidgets('bấm Lưu hai lần khi lượt đầu chưa xong: một lượt ghi', (
      t,
    ) async {
      final server = api()..hold = Completer<void>();
      await pump(t, const SupplierDetailPage(supplierId: 's1'), server);
      await t.tap(find.byKey(const ValueKey('inv-sup-edit')));
      await t.pumpAndSettle();
      await t.enterText(
        find.byKey(const ValueKey('sup-edit-phone-input')),
        '090',
      );
      final save = find.byKey(const ValueKey('sup-edit-save'));
      await t.tap(save);
      await t.pump();
      await t.tap(save, warnIfMissed: false);
      await t.pump();
      server.hold!.complete();
      await t.pumpAndSettle();
      expect(server.writes.length, 1);
    });

    testWidgets('không có kho.write: không có nút Sửa', (t) async {
      await pump(
        t,
        const SupplierDetailPage(supplierId: 's1'),
        api(),
        perms: const {'kho.read'},
      );
      expect(find.byKey(const ValueKey('inv-sup-edit')), findsNothing);
    });
  });

  group('Sheet Thanh lý', () {
    _Api api({Object? postReply}) => _Api({
      'GET /kho/meta': (_) => _meta(approve: true),
      'GET /kho/units/u2': (_) => _unit,
      'GET /kho/reports/card': (_) => {'rows': [], 'closing_qty': 1},
      'GET /kho/money-accounts': (_) => [
        {'id': 'tm', 'name': 'Tiền mặt quầy'},
      ],
      'POST /kho/adjustments': (_) =>
          postReply ?? {'id': 'd9', 'status': 'posted'},
    });

    Future<void> openSheet(WidgetTester t) async {
      await t.tap(find.byKey(const ValueKey('kho-unit-more')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('kho-unit-adjust')));
      await t.pumpAndSettle();
      await t.tap(find.text('Thanh lý'));
      await t.pumpAndSettle();
    }

    Future<void> fill(WidgetTester t) async {
      await t.tap(find.byKey(const ValueKey('kho-liq-amount')));
      await t.pumpAndSettle();
      for (final d in '15000000'.split('')) {
        await t.tap(find.byKey(ValueKey('inv-key-$d')));
      }
      await t.pump();
      await t.tap(find.byKey(const ValueKey('inv-keypad-done')));
      await t.pumpAndSettle();
    }

    testWidgets('đủ tiền, tài khoản, ngày, người mua, tệp → một phiếu', (
      t,
    ) async {
      final server = await pump(t, const KhoUnitPage(unitId: 'u2'), api());
      await openSheet(t);
      expect(find.text('YAMAHA U1H · 3156821'), findsOneWidget);
      expect(find.text('Hôm nay, 04/12'), findsOneWidget);
      final save = find.byKey(const ValueKey('kho-liq-save'));
      expect(t.widget<FilledButton>(save).onPressed, isNull);
      await fill(t);
      // Một tài khoản: chọn sẵn.
      expect(find.text('Tiền mặt quầy'), findsOneWidget);
      expect(find.text('Thanh lý · 15.000.000 ₫'), findsOneWidget);
      await t.enterText(
        find.byKey(const ValueKey('kho-liq-buyer-input')),
        'Anh Phong',
      );
      await t.tap(find.byKey(const ValueKey('kho-liq-camera')));
      await t.pumpAndSettle();
      expect(find.text('bien-ban.jpg'), findsOneWidget);
      await t.tap(save);
      await t.tap(save, warnIfMissed: false);
      await t.pumpAndSettle();
      final post = server.writes.single;
      expect(post.$1, 'POST /kho/adjustments');
      expect(post.$2, {
        'reason': 'liquidated',
        'unit_ids': ['u2'],
        'amount': 15000000,
        'account_id': 'tm',
        'date': '2026-12-04',
        'buyer': 'Anh Phong',
        'files': [
          {
            'id': 'f-bien-ban.jpg',
            'name': 'bien-ban.jpg',
            'url': '/api/v1/kho/media/kho/t1/bien-ban.jpg',
            'mime_type': 'image/jpeg',
            'size': 1200000,
            'uploaded_at': '2026-12-04T09:00:00+07:00',
          },
        ],
      });
      expect(find.text('Đã thanh lý YAMAHA U1H.'), findsOneWidget);
    });

    testWidgets('422 kỳ khoá sổ: câu của server trong sheet, sheet ở lại', (
      t,
    ) async {
      await pump(
        t,
        const KhoUnitPage(unitId: 'u2'),
        api(
          postReply: const _Reply(422, {
            'message': 'Tháng 12/2026 đã khoá sổ.',
            'errors': {
              'date': ['Tháng 12/2026 đã khoá sổ.'],
            },
          }),
        ),
      );
      await openSheet(t);
      await fill(t);
      await t.tap(find.byKey(const ValueKey('kho-liq-save')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('kho-liq-error')), findsOneWidget);
      expect(find.text('Tháng 12/2026 đã khoá sổ.'), findsOneWidget);
      expect(find.byKey(const ValueKey('kho-liq-save')), findsOneWidget);
    });

    testWidgets('thiếu kho.dot4: thanh lý như cũ (bàn phím rồi hỏi lại)', (
      t,
    ) async {
      await pump(
        t,
        const KhoUnitPage(unitId: 'u2'),
        api(),
        caps: const {'kho'},
      );
      await openSheet(t);
      expect(find.byKey(const ValueKey('kho-liq-amount')), findsNothing);
      expect(find.text('Tiền thanh lý'), findsOneWidget);
    });
  });

  group('Chi tiết phiếu điều chỉnh', () {
    _Api api({bool approve = true, Object? putReply}) => _Api({
      'GET /kho/meta': (_) => _meta(approve: approve),
      'GET /kho/docs/d1': (_) => _adjDoc,
      'PUT /kho/adjustments/d1': (_) => putReply ?? _adjDoc,
      'PUT /kho/adjustments/d1/files': (_) => _adjDoc,
    });

    testWidgets('người mua, tệp; người duyệt sửa người mua', (t) async {
      final server = await pump(t, const KhoAdjustDocPage(docId: 'd1'), api());
      expect(find.text('Anh Phong · Đống Đa'), findsOneWidget);
      expect(find.byKey(const ValueKey('kho-adjust-files')), findsOneWidget);
      expect(find.text('hop-dong-mua-ban.pdf'), findsOneWidget);
      expect(find.text('PDF · 290 KB'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('kho-adjust-buyer')));
      await t.pumpAndSettle();
      await t.enterText(
        find.byKey(const ValueKey('kho-adjust-buyer-input')),
        'Chị Hoa',
      );
      await t.tap(find.text('Lưu'));
      await t.pumpAndSettle();
      expect(server.writes.single.$1, 'PUT /kho/adjustments/d1');
      expect(server.writes.single.$2, {'buyer': 'Chị Hoa'});
    });

    testWidgets('422 kỳ khoá sổ khi sửa: báo câu của server', (t) async {
      await pump(
        t,
        const KhoAdjustDocPage(docId: 'd1'),
        api(
          putReply: const _Reply(422, {
            'message': 'Tháng 11/2026 đã khoá sổ.',
            'errors': {
              'date': ['Tháng 11/2026 đã khoá sổ.'],
            },
          }),
        ),
      );
      await t.tap(find.byKey(const ValueKey('kho-adjust-note')));
      await t.pumpAndSettle();
      await t.enterText(
        find.byKey(const ValueKey('kho-adjust-note-input')),
        'Khách lấy tại kho',
      );
      await t.tap(find.text('Lưu'));
      await t.pumpAndSettle();
      expect(find.text('Tháng 11/2026 đã khoá sổ.'), findsOneWidget);
    });

    testWidgets('Thêm tệp: tải rồi thay cả danh sách', (t) async {
      final server = await pump(t, const KhoAdjustDocPage(docId: 'd1'), api());
      await t.tap(find.byKey(const ValueKey('kho-adjust-file-add')));
      await t.pumpAndSettle();
      await t.tap(find.text('Chọn tệp'));
      await t.pumpAndSettle();
      final put = server.writes.single;
      expect(put.$1, 'PUT /kho/adjustments/d1/files');
      final files = (put.$2! as Map)['files'] as List;
      expect(files.map((f) => (f as Map)['name']), [
        'hop-dong-mua-ban.pdf',
        'SC-2611.pdf',
      ]);
    });

    testWidgets('không quyền duyệt: không sửa được dòng phiếu', (t) async {
      final server = await pump(
        t,
        const KhoAdjustDocPage(docId: 'd1'),
        api(approve: false),
      );
      await t.tap(find.byKey(const ValueKey('kho-adjust-buyer')));
      await t.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('kho-adjust-buyer-input')),
        findsNothing,
      );
      expect(server.writes, isEmpty);
      // Không sửa được: không mũi tên ở dòng nào.
      for (final k in ['date', 'buyer', 'amount']) {
        final row = t.widget<OmniGroupRow>(
          find.byKey(ValueKey('kho-adjust-$k')),
        );
        expect(row.chevron, isFalse, reason: k);
      }
    });

    testWidgets('thiếu kho.dot4: không người mua, không nhóm tệp', (t) async {
      await pump(
        t,
        const KhoAdjustDocPage(docId: 'd1'),
        api(),
        caps: const {'kho'},
      );
      expect(find.byKey(const ValueKey('kho-adjust-files')), findsNothing);
      expect(find.byKey(const ValueKey('kho-adjust-buyer')), findsNothing);
    });
  });

  group('Tồn kho lọc NCC', () {
    _Api api() => _Api({
      'GET /kho/meta': (_) => _meta(approve: true),
      'GET /kho/units/summary': (_) => {'available': 1, 'reserved': 0},
      'GET /kho/units': (_) => [_unit],
      'GET /kho/items': (_) => <Object>[],
      'GET /kho/suppliers': (_) => [_supplier],
    });

    testWidgets('chọn NCC trong sheet → supplier_id + viên NCC: tên', (
      t,
    ) async {
      final server = await pump(t, const KhoStockPage(), api());
      await t.tap(find.byKey(const ValueKey('kho-stock-filter')));
      await t.pumpAndSettle();
      expect(find.text('NHÀ CUNG CẤP'), findsOneWidget);
      await t.tap(find.text('Tanaka Gakki'));
      await t.pump();
      await t.tap(find.text('Áp dụng'));
      await t.pumpAndSettle();
      expect(find.text('NCC: Tanaka Gakki'), findsOneWidget);
      final units = server.gets.where((g) => g.$1 == '/kho/units').last;
      expect(units.$2['supplier_id'], 's1');
      final sum = server.gets.where((g) => g.$1 == '/kho/units/summary').last;
      expect(sum.$2['supplier_id'], 's1');
    });

    testWidgets('thiếu kho.dot4: sheet không có nhóm NCC', (t) async {
      await pump(t, const KhoStockPage(), api(), caps: const {'kho'});
      await t.tap(find.byKey(const ValueKey('kho-stock-filter')));
      await t.pumpAndSettle();
      expect(find.text('NHÀ CUNG CẤP'), findsNothing);
    });
  });

  group('Hàng đã giao lọc Lô / Loại', () {
    _Api api() => _Api({
      'GET /kho/meta': (_) => _meta(approve: true),
      'GET /kho/lots': (_) => [
        {'id': 'l9', 'code': 'JP-2609', 'status': 'received'},
      ],
      'GET /kho/docs': (_) => [_outDoc],
      'GET /kho/docs/summary': (_) => {'units': 2, 'orders': 2},
    });

    testWidgets('dòng phụ Loại · Lô; chọn lô → lot_id + viên ✕', (t) async {
      final server = await pump(t, const KhoOutPage(), api());
      expect(
        find.textContaining('Piano Upright cũ · JP-2609'),
        findsNWidgets(2),
      );
      await t.tap(find.byKey(const ValueKey('kho-out-filter')));
      await t.pumpAndSettle();
      await t.tap(find.text('JP-2609'));
      await t.pump();
      await t.tap(find.text('Áp dụng'));
      await t.pumpAndSettle();
      expect(find.text('Lô JP-2609'), findsOneWidget);
      final docs = server.gets.where((g) => g.$1 == '/kho/docs').last;
      expect(docs.$2['lot_id'], 'l9');
      final sum = server.gets.where((g) => g.$1 == '/kho/docs/summary').last;
      expect(sum.$2['lot_id'], 'l9');
      // Dòng khác lô trong cùng phiếu bị bỏ.
      expect(find.text('ROLAND HP704'), findsNothing);
      await t.tap(find.byKey(const ValueKey('kho-out-active-lot')));
      await t.pumpAndSettle();
      expect(find.text('ROLAND HP704'), findsOneWidget);
    });

    testWidgets('thiếu kho.dot4: không viên Lọc, không dòng Loại · Lô', (
      t,
    ) async {
      await pump(t, const KhoOutPage(), api(), caps: const {'kho'});
      expect(find.byKey(const ValueKey('kho-out-filter')), findsNothing);
      expect(find.textContaining('JP-2609'), findsNothing);
    });
  });

  group('Chứng từ lô', () {
    _Api api() => _Api({
      'GET /kho/lots/l1': (_) => _lotJson,
      'PUT /kho/lots/l1/files': (_) => _lotJson,
    });

    testWidgets('n/4, dòng Thiếu; Thêm → chọn loại → thay cả danh sách', (
      t,
    ) async {
      final server = await pump(
        t,
        const KhoLotPage(lotId: 'l1'),
        api(),
        perms: const {'kho.read', 'nk.write'},
      );
      expect(find.text('CHỨNG TỪ · 1/4'), findsOneWidget);
      expect(find.text('Thiếu'), findsNWidgets(3));
      expect(find.text('Vận đơn B/L'), findsOneWidget);
      expect(find.text('PDF · 210 KB · 12/11'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('kho-lot-file-add')));
      await t.pumpAndSettle();
      await t.tap(find.text('Chọn tệp'));
      await t.pumpAndSettle();
      expect(find.text('Loại chứng từ'), findsOneWidget);
      await t.tap(find.text('Vận đơn B/L').last);
      await t.pumpAndSettle();
      final put = server.writes.single;
      expect(put.$1, 'PUT /kho/lots/l1/files');
      final files = (put.$2! as Map)['files'] as List;
      expect(files.map((f) => (f as Map)['type']), [
        'contract',
        'bill_of_lading',
      ]);
    });

    testWidgets('không quyền ghi: không có Thêm', (t) async {
      await pump(
        t,
        const KhoLotPage(lotId: 'l1'),
        api(),
        perms: const {'kho.read'},
      );
      expect(find.byKey(const ValueKey('kho-lot-files')), findsOneWidget);
      expect(find.byKey(const ValueKey('kho-lot-file-add')), findsNothing);
    });

    testWidgets('thiếu nk.dot4: không có nhóm Chứng từ', (t) async {
      await pump(
        t,
        const KhoLotPage(lotId: 'l1'),
        api(),
        caps: const {'kho', 'kho.dot4'},
      );
      expect(find.byKey(const ValueKey('kho-lot-files')), findsNothing);
    });
  });

  test('KhoMoiApi.uploadFile: multipart `file` lên /kho/files', () async {
    final dir = Directory.systemTemp.createTempSync('kho-dot4');
    final f = File('${dir.path}/bien-ban.jpg')..writeAsBytesSync([1, 2, 3]);
    final api = _Api({'POST /kho/files': (_) => _file('bien-ban.jpg')});
    final dio = Dio(BaseOptions(baseUrl: 'http://api.test'))
      ..httpClientAdapter = api;
    final out = await KhoMoiApi(
      ApiClient(dio),
    ).uploadFile(f.path, filename: 'bien-ban.jpg');
    expect(out.name, 'bien-ban.jpg');
    expect(out.meta(), 'JPG · 1,1 MB');
    final form = api.writes.single.$2! as FormData;
    expect(form.files.single.key, 'file');
  });

  test('KhoFile: URL tương đối gắn vào máy chủ API, nhãn cỡ tệp', () {
    final f = KhoFile.fromJson(_file('a.pdf'));
    expect(f.resolvedUrl, endsWith('/api/v1/kho/media/kho/t1/a.pdf'));
    expect(f.resolvedUrl, startsWith('http'));
    expect(KhoFile.sizeLabel(296960), '290 KB');
    expect(f.meta(withDate: true), 'PDF · 1,1 MB · 04/12');
  });
}

/// Tải tệp giả (không cần tệp trên đĩa); ghi lại như một lượt POST.
class _FakeUpload extends KhoDot4Actions {
  _FakeUpload(super.ref, super.api, this.server);
  final _Api server;

  @override
  Future<KhoFile> upload(String path, {String? filename}) async {
    server.uploads.add(filename ?? path);
    return KhoFile.fromJson(_file(filename ?? 'tep'));
  }
}

Map<String, dynamic> _file(String name) => {
  'id': 'f-$name',
  'name': name,
  'url': '/api/v1/kho/media/kho/t1/$name',
  'mime_type': name.endsWith('.pdf') ? 'application/pdf' : 'image/jpeg',
  'size': 1200000,
  'uploaded_at': '2026-12-04T09:00:00+07:00',
};

Map<String, dynamic> _meta({required bool approve}) => {
  'warehouses': [
    {'id': 'w1', 'name': 'Kho chính'},
  ],
  'kinds': [
    {'id': 'k-up', 'name': 'Piano Upright cũ', 'tracking': 'unit'},
    {'id': 'k-dd', 'name': 'Piano điện cũ', 'tracking': 'unit'},
  ],
  'can': {'write': true, 'adjust': true, 'adjust.approve': approve},
  'doc_types': [],
};

const _supplier = {
  'id': 's1',
  'code': 'NCC007',
  'name': 'Tanaka Gakki',
  'type': 'import',
  'currency': 'JPY',
  'contact': 'Tanaka Ken',
  'phone': '+81 90 1234 5678',
  'accts': [
    {
      'kind': 'company',
      'no': '0123456',
      'bank': 'MUFG',
      'owner': 'Tanaka Gakki KK',
      'swift': 'BOTKJPJT',
    },
    {'kind': 'personal', 'no': '999', 'bank': 'JP Bank'},
  ],
  'off': false,
};

const _unit = {
  'id': 'u2',
  'serial': '3156821',
  'kind_id': 'k-up',
  'brand': 'YAMAHA',
  'model': 'U1H',
  'warehouse_id': 'w1',
  'received_at': '2026-11-28',
  'sale': 'available',
  'rt': 38500000,
  'work': [],
  'ledger': [],
};

final _adjDoc = {
  'id': 'd1',
  'code': 'DC-0042',
  'type': 'DC',
  'status': 'posted',
  'date': '2026-12-03',
  'reason': 'liquidated',
  'lines': [
    {
      'unit_id': 'u2',
      'name': 'YAMAHA U1H',
      'serial': '3156821',
      'cost': 21400000,
    },
  ],
  'qty_lines': [],
  'meta': {
    'amount': 15000000,
    'account_id': 'tm',
    'buyer': 'Anh Phong · Đống Đa',
    'files': [
      {
        'id': 'f1',
        'name': 'hop-dong-mua-ban.pdf',
        'url': '/api/v1/kho/media/kho/t1/hd.pdf',
        'mime_type': 'application/pdf',
        'size': 296960,
        'uploaded_at': '2026-12-03T10:00:00+07:00',
      },
    ],
  },
};

final _outDoc = {
  'id': 'x1',
  'code': 'XK-0101',
  'date': '2026-12-01',
  'lines': [
    {
      'unit_id': 'u1',
      'name': 'YAMAHA U3H',
      'serial': '2076942',
      'price': 35500000,
      'lot_id': 'l9',
      'lot_code': 'JP-2609',
      'kind_id': 'k-up',
    },
    {
      'unit_id': 'u3',
      'name': 'YAMAHA U1H',
      'serial': '5523109',
      'price': 35500000,
      'lot_id': 'l9',
      'lot_code': 'JP-2609',
      'kind_id': 'k-up',
    },
    {
      'unit_id': 'u4',
      'name': 'ROLAND HP704',
      'serial': 'R2230981',
      'price': 21000000,
      'kind_id': 'k-dd',
    },
  ],
  'qty_lines': [],
};

final _lotJson = {
  'id': 'l1',
  'code': 'JP-2611',
  'supplier_name': 'Tanaka Gakki',
  'status': 'in_transit',
  'items': [],
  'news': [],
  'totals': {'units': 14},
  'files': [
    {
      'id': 'lf1',
      'name': 'SC-2611.pdf',
      'url': '/api/v1/kho/media/kho/t1/sc.pdf',
      'mime_type': 'application/pdf',
      'size': 215040,
      'uploaded_at': '2026-11-12T08:00:00+07:00',
      'type': 'contract',
    },
  ],
};

/// Trả lời lỗi (mã + thân JSON nguyên vẹn).
class _Reply {
  const _Reply(this.code, this.body);
  final int code;
  final Map<String, Object?> body;
}

/// Máy chủ giả theo "METHOD /path"; ghi lại mọi lượt đọc (đường + query) và
/// lượt ghi (đường + thân). [hold] giữ lượt ghi tới khi hoàn tất.
class _Api implements HttpClientAdapter {
  _Api(this.routes);

  final Map<String, Object? Function(RequestOptions o)> routes;
  final gets = <(String, Map<String, dynamic>)>[];
  final writes = <(String, Object?)>[];
  final uploads = <String>[];
  Completer<void>? hold;

  ResponseBody _json(Object? body, [int code = 200]) => ResponseBody.fromString(
    jsonEncode(body),
    code,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.path.replaceFirst('/api/v1', '');
    final key = '${options.method} $path';
    if (options.method == 'GET') {
      gets.add((path, options.queryParameters));
    } else {
      writes.add((key, options.data));
      if (hold case final h?) await h.future;
    }
    final route = routes[key];
    if (route == null) throw StateError('Chưa giả lập: $key');
    final out = route(options);
    if (out is _Reply) {
      return _json({'success': false, ...out.body}, out.code);
    }
    return _json({'success': true, 'data': out});
  }

  @override
  void close({bool force = false}) {}
}
