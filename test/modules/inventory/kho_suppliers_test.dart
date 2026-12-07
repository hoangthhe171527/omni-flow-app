import 'dart:async';
import 'dart:io';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:omni_app/core/files/file_io.dart';
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/design/theme/omni_theme.dart';
import 'package:omni_app/modules/import/routes.dart';
import 'package:omni_app/modules/inventory/application/kho_moi_providers.dart';
import 'package:omni_app/modules/inventory/domain/kho_lot_models.dart';
import 'package:omni_app/modules/inventory/domain/kho_suppliers.dart';
import 'package:omni_app/modules/inventory/presentation/supplier_form_page.dart';
import 'package:omni_app/modules/inventory/presentation/suppliers_page.dart';
import 'package:omni_app/security/permissions/access_policy.dart';
import 'package:omni_app/security/session/session.dart';
import 'package:omni_app/security/session/session_controller.dart';

/// Nhà cung cấp (NK-4, artifact nk-suppliers · nk-supplier ·
/// nk-supplier-form · nk-supplier-del, duyệt 07/12/2026): một màn cho Kho và
/// Nhập khẩu như web `suppliers-page.tsx`.
void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));

  group('Phép tính (web statOf)', () {
    test('còn phải trả chỉ cộng phần nợ dương; trả trước tách riêng', () {
      final st = KhoSupStat.of([
        KhoLot.fromJson(_lot('l1', 's1', 'in_transit', 24, 4800000, 1250000)),
        KhoLot.fromJson(_lot('l2', 's1', 'ordered', 30, 2000000, -120000)),
        KhoLot.fromJson({
          ..._lot('l3', 's1', 'received', 10, null, 0),
          'invoice_yen': 900000,
        }),
      ]);
      expect(st.lots, 3);
      expect(st.units, 64);
      expect(st.yen, 4800000 + 2000000 + 900000);
      expect(st.due, 1250000);
      expect(st.prepaid, 120000);
      expect(st.transit, 1);
      expect(st.ordered, 1);
      expect(st.openText, '1 đang về · 1 đã chốt đơn');
    });

    test('thân form như web: ô trống → null, tài khoản thiếu số bị bỏ', () {
      final d = KhoSupplierDraft.fresh().copyWith(
        name: '  Hamamatsu Gakki ',
        rate0: '205,5',
        inco0: () => 'FOB',
        email: 'sales@hm.jp',
        accts: const [
          KhoAcctDraft(no: ' 0123 ', bank: 'MUFG'),
          KhoAcctDraft(kind: 'personal', bank: 'Không số'),
        ],
      );
      expect(d.validate(), isEmpty);
      final body = d.body();
      expect(body['name'], 'Hamamatsu Gakki');
      expect(body['code'], isNull);
      expect(body['type'], 'import');
      expect(body['currency'], 'JPY');
      expect(body['country'], 'Nhật Bản');
      expect(body['rate0'], 205.5);
      expect(body['inco0'], 'FOB');
      expect(body['phone'], isNull);
      expect(body['accts'], [
        {
          'kind': 'company',
          'no': '0123',
          'owner': null,
          'bank': 'MUFG',
          'swift': null,
        },
      ]);
      expect(d.withType('domestic').currency, 'VND');
      expect(d.withType('import').currency, 'JPY');
    });

    test('kiểm như API: tên, mã, tỉ lệ, email', () {
      final e = const KhoSupplierDraft(
        code: 'NCC 01',
        rate0: '0',
        email: 'sai',
      ).validate();
      expect(e.keys, containsAll(['name', 'code', 'rate0', 'email']));
    });

    test('Xuất Excel: đủ 11 cột như web, tài khoản nối " · "', () {
      final rows = khoSuppliersExportRows([KhoSupplier.fromJson(_tanaka)]);
      expect(rows.single.keys, [
        'Mã NCC',
        'Tên',
        'Loại',
        'Quốc gia',
        'Tiền mua',
        'Người liên hệ',
        'Điện thoại',
        'Email',
        'Địa chỉ',
        'Tài khoản nhận tiền',
        'Ghi chú',
      ]);
      expect(
        rows.single['Tài khoản nhận tiền'],
        'MUFG 0123456 Tanaka Gakki KK · JP Bank 999',
      );
      expect(rows.single['Loại'], 'Nhập khẩu');
    });
  });

  group('Danh sách (nk-suppliers)', () {
    testWidgets('thẻ tổng, phân đoạn, dòng NCC; chạm mở hồ sơ', (t) async {
      await _pump(t, _Api(_routes()));
      expect(find.text('Còn phải trả'), findsOneWidget);
      expect(find.text('1.250.000 ¥'), findsWidgets);
      expect(find.text('Trả trước 120.000 ¥'), findsWidgets);
      expect(find.text('64 cây'), findsOneWidget);
      expect(
        find.textContaining('NCC001 · 3 lô · 64 cây · 1 đang về'),
        findsOneWidget,
      );
      // NCC chưa có lô: ghi loại; "—" thay số tiền.
      expect(
        find.text('NCC005 · Trong nước · mua bằng tiền Việt'),
        findsOneWidget,
      );
      expect(find.text('Nhạc cụ cũ'), findsNothing, reason: 'tab Ngừng');
      await t.tap(find.text('Ngừng giao dịch'));
      await t.pumpAndSettle();
      expect(find.text('Nhạc cụ cũ'), findsOneWidget);
      await t.tap(find.text('Đang giao dịch'));
      await t.pumpAndSettle();
      await t.tap(find.text('Tanaka Gakki'));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('kho-sup-detail')), findsOneWidget);
    });

    testWidgets('Xuất Excel lưu nha-cung-cap.xlsx', (t) async {
      final saved = <String>[];
      await _pump(t, _Api(_routes()), saver: saved.add);
      await t.tap(find.byKey(const ValueKey('kho-sup-export')));
      await t.pumpAndSettle();
      expect(saved, ['nha-cung-cap.xlsx']);
    });

    testWidgets('thiếu kho.write: không có nút +; thiếu kho.cost: không ¥', (
      t,
    ) async {
      await _pump(t, _Api(_routes()), perms: const {'kho.read'});
      expect(find.byKey(const ValueKey('kho-sup-new')), findsNothing);
      expect(find.text('Còn phải trả'), findsNothing);
      expect(find.text('1.250.000 ¥'), findsNothing);
    });
  });

  group('Thêm NCC (nk-supplier-form)', () {
    testWidgets('gửi đủ ô có Idempotency-Key; "Lưu và tạo đơn mua" mở form '
        'lô điền sẵn NCC', (t) async {
      final api = _Api(_routes());
      await _pump(t, api);
      await t.tap(find.byKey(const ValueKey('kho-sup-new')));
      await t.pumpAndSettle();
      expect(find.text('Thêm nhà cung cấp'), findsOneWidget);
      await t.enterText(
        find.byKey(const ValueKey('kho-sup-name-input')),
        'Hamamatsu Gakki',
      );
      await t.enterText(
        find.byKey(const ValueKey('kho-sup-contact-input')),
        'Suzuki Kenta',
      );
      await t.enterText(
        find.byKey(const ValueKey('kho-sup-accts.0.no-input')),
        '0123456',
      );
      await t.pump();
      await t.tap(find.byKey(const ValueKey('kho-sup-save-lot')));
      await t.pumpAndSettle();
      final post = api.writes.single;
      expect(post.key, 'POST /kho/suppliers');
      expect(post.headers['idempotency-key'], isNotEmpty);
      final body = post.body as Map;
      expect(body['name'], 'Hamamatsu Gakki');
      expect(body['contact'], 'Suzuki Kenta');
      expect(body['country'], 'Nhật Bản');
      expect((body['accts'] as List).single['no'], '0123456');
      // Hồ sơ NCC mới mở, rồi form lô với ?supplier=.
      expect(find.text('LOT FORM s-new'), findsOneWidget);
    });

    testWidgets('422 tên trùng: câu dưới ô, form ở lại', (t) async {
      final api = _Api({
        ..._routes(),
        'POST /kho/suppliers': (_) => const _Reply(422, {
          'message': 'Đã có nhà cung cấp trùng tên.',
          'errors': {
            'name': ['Đã có nhà cung cấp trùng tên.'],
          },
        }),
      });
      await _pump(t, api);
      await t.tap(find.byKey(const ValueKey('kho-sup-new')));
      await t.pumpAndSettle();
      await t.enterText(
        find.byKey(const ValueKey('kho-sup-name-input')),
        'Tanaka Gakki',
      );
      await t.pump();
      await t.tap(find.byKey(const ValueKey('kho-sup-save')));
      await t.pumpAndSettle();
      expect(find.text('Đã có nhà cung cấp trùng tên.'), findsOneWidget);
      expect(find.text('Thêm nhà cung cấp'), findsOneWidget);
    });

    testWidgets('loại Trong nước: tiền VND, không có "Lưu và tạo đơn mua"', (
      t,
    ) async {
      await _pump(t, _Api(_routes()));
      await t.tap(find.byKey(const ValueKey('kho-sup-new')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('kho-sup-save-lot')), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('kho-sup-type')));
      await t.pumpAndSettle();
      await t.tap(find.text('Trong nước').last);
      await t.pumpAndSettle();
      expect(find.text('VND'), findsOneWidget);
      expect(find.byKey(const ValueKey('kho-sup-save-lot')), findsNothing);
    });
  });

  group('Khay đáy khổ 390 (phông Be Vietnam Pro thật)', () {
    setUpAll(() async {
      final loader = FontLoader('Be Vietnam Pro');
      for (final f in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
        final bytes = File(
          'assets/fonts/BeVietnamPro-$f.ttf',
        ).readAsBytesSync();
        loader.addFont(Future.value(ByteData.view(bytes.buffer)));
      }
      await loader.load();
    });

    testWidgets('hai nút một dòng, không co, không cắt', (t) async {
      t.view.physicalSize = const Size(390, 1600);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            sessionProvider.overrideWithValue(
              Session(
                status: SessionStatus.authenticated,
                policy: AccessPolicy(_allPerms),
                apiCapabilities: const {'kho'},
              ),
            ),
          ],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: OmniTheme.light(),
            home: const KhoSupplierFormPage(),
          ),
        ),
      );
      await t.pumpAndSettle();
      for (final label in ['Lưu và tạo đơn mua', 'Lưu nhà cung cấp']) {
        final p = t.renderObject<RenderParagraph>(find.text(label));
        expect(
          p.getMaxIntrinsicWidth(double.infinity),
          lessThanOrEqualTo(p.size.width + 0.5),
          reason: label,
        );
      }
    });
  });

  group('Hồ sơ NCC (nk-supplier · nk-supplier-del)', () {
    testWidgets('hồ sơ đủ ô; ⋯ không có Xoá khi còn lô; Ngừng hỏi lại', (
      t,
    ) async {
      final api = _Api(_routes());
      await _pump(t, api, at: '/kho/suppliers/s1');
      expect(find.text('Tanaka Gakki'), findsWidgets);
      expect(find.text('Nhật Bản · JPY'), findsOneWidget);
      expect(find.text('FOB · Osaka'), findsOneWidget);
      expect(find.text('2 tài khoản'), findsOneWidget);
      expect(find.text('Các lô · 3'.toUpperCase()), findsOneWidget);
      expect(find.text('Tạo đơn mua từ Tanaka Gakki'), findsOneWidget);
      expect(find.text('209,80 chốt'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('kho-sup-more')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('kho-sup-more-edit')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('kho-sup-more-history')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('kho-sup-more-delete')), findsNothing);
      await t.tap(find.byKey(const ValueKey('kho-sup-more-stop')));
      await t.pumpAndSettle();
      expect(find.text('Ngừng giao dịch với Tanaka Gakki?'), findsOneWidget);
      await t.tap(find.text('Ngừng giao dịch').last);
      await t.pumpAndSettle();
      final put = api.writes.single;
      expect(put.key, 'PUT /kho/suppliers/s1');
      expect(put.body, {'off': true});
      expect(put.headers['idempotency-key'], isNotEmpty);
    });

    testWidgets('NCC chưa có lô: Xoá hỏi lại rồi DELETE', (t) async {
      final api = _Api(_routes());
      await _pump(t, api, at: '/kho/suppliers/s5');
      await t.tap(find.byKey(const ValueKey('kho-sup-more')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('kho-sup-more-delete')));
      await t.pumpAndSettle();
      expect(find.text('Xoá nhà cung cấp Piano Việt?'), findsOneWidget);
      await t.tap(find.text('Xoá').last);
      await t.pumpAndSettle();
      expect(api.writes.single.key, 'DELETE /kho/suppliers/s5');
      expect(find.text('Đã xoá nhà cung cấp'), findsOneWidget);
    });

    testWidgets('API chặn xoá (còn lô): hộp "Không xoá được" + Ngừng', (
      t,
    ) async {
      final api = _Api({
        ..._routes(),
        'DELETE /kho/suppliers/s5': (_) => const _Reply(422, {
          'message': 'Nhà cung cấp còn 2 lô hàng — không xoá được.',
          'errors': {
            'id': [
              'Nhà cung cấp còn 2 lô hàng — không xoá được. Chuyển sang '
                  'Ngừng giao dịch nếu không dùng nữa.',
            ],
          },
        }),
      });
      await _pump(t, api, at: '/kho/suppliers/s5');
      await t.tap(find.byKey(const ValueKey('kho-sup-more')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('kho-sup-more-delete')));
      await t.pumpAndSettle();
      await t.tap(find.text('Xoá').last);
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('kho-sup-del-blocked')), findsOneWidget);
      expect(find.text('Không xoá được Piano Việt'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('kho-sup-del-stop')));
      await t.pumpAndSettle();
      expect(api.writes.last.key, 'PUT /kho/suppliers/s5');
      expect(api.writes.last.body, {'off': true});
    });

    testWidgets('chỉ kho.read: không có ⋯; chạm lô mở lô', (t) async {
      final opened = <String>[];
      await _pump(
        t,
        _Api(_routes()),
        at: '/kho/suppliers/s1',
        perms: const {'kho.read', 'kho.cost'},
        opened: opened,
      );
      expect(find.byKey(const ValueKey('kho-sup-more')), findsNothing);
      expect(find.text('Tạo đơn mua từ Tanaka Gakki'), findsNothing);
      await t.tap(find.text('NK43827'));
      await t.pumpAndSettle();
      expect(opened, ['l1']);
    });

    testWidgets('Lịch sử: "Sửa Điện thoại, Ghi chú" từ nhật ký', (t) async {
      final api = _Api(_routes());
      await _pump(t, api, at: '/kho/suppliers/s1');
      await t.tap(find.byKey(const ValueKey('kho-sup-more')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('kho-sup-more-history')));
      await t.pumpAndSettle();
      expect(find.text('Sửa Điện thoại, Ghi chú'), findsOneWidget);
      final audit = api.gets.where((g) => g.$1 == '/audit/logs').single;
      expect(audit.$2['target_type'], 'kho_supplier');
      expect(audit.$2['target_id'], 's1');
    });
  });
}

const _allPerms = {
  'kho.read',
  'kho.write',
  'kho.settings',
  'kho.cost',
  'authorization.permissions.read',
};

Future<void> _pump(
  WidgetTester t,
  _Api api, {
  String at = '/kho/suppliers',
  Set<String> perms = _allPerms,
  void Function(String name)? saver,
  List<String>? opened,
}) async {
  t.view.physicalSize = const Size(390, 1600);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final dio = Dio(BaseOptions(baseUrl: 'http://api.test'))
    ..httpClientAdapter = api;
  final router = GoRouter(
    initialLocation: at,
    routes: [
      GoRoute(
        path: '/kho/suppliers',
        builder: (_, _) => const SuppliersPage(),
        routes: [
          GoRoute(
            path: ':supplierId',
            builder: (_, s) => SupplierDetailPage(
              supplierId: s.pathParameters['supplierId']!,
              startNewLot: s.uri.queryParameters['newLot'] == '1',
              onOpenLot: (_, l) => opened?.add(l.id),
            ),
          ),
        ],
      ),
      GoRoute(
        path: '/import/lots/new',
        name: ImportRoutes.lotNew,
        builder: (_, s) => Scaffold(
          body: Text(
            'LOT FORM ${s.uri.queryParameters[ImportRoutes.lotNewSupplier]}',
          ),
        ),
      ),
    ],
  );
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        khoMoiApiProvider.overrideWithValue(KhoMoiApi(ApiClient(dio))),
        bytesFileSaverProvider.overrideWithValue(({
          required String fileName,
          required Uint8List bytes,
        }) async {
          saver?.call(fileName);
          return true;
        }),
        sessionProvider.overrideWithValue(
          Session(
            status: SessionStatus.authenticated,
            policy: AccessPolicy(perms),
            apiCapabilities: const {'kho'},
          ),
        ),
      ],
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  await t.pumpAndSettle();
}

Map<String, Object? Function(RequestOptions o)> _routes() => {
  'GET /kho/suppliers': (_) => [_tanaka, _off, _pianoViet],
  'GET /kho/suppliers/s1': (_) => _tanaka,
  'GET /kho/suppliers/s5': (_) => _pianoViet,
  'GET /kho/suppliers/s-new': (_) => {..._pianoViet, 'id': 's-new'},
  'GET /kho/lots': (o) {
    final all = [
      _lot('l1', 's1', 'in_transit', 24, 4800000, 1250000),
      {
        ..._lot('l2', 's1', 'received', 30, 3200000, 0),
        'closed': true,
        'closed_rate': 209.8,
        'code': 'NK43788',
      },
      _lot('l3', 's1', 'ordered', 10, 1000000, -120000),
    ];
    final sid = o.queryParameters['supplier_id'];
    return [
      for (final l in all)
        if (sid == null || l['supplier_id'] == sid) l,
    ];
  },
  'POST /kho/suppliers': (o) => {
    ...(o.data as Map).cast<String, Object?>(),
    'id': 's-new',
    'code': 'NCC006',
    'accts': <Object>[],
  },
  'PUT /kho/suppliers/s1': (_) => {..._tanaka, 'off': true},
  'PUT /kho/suppliers/s5': (_) => {..._pianoViet, 'off': true},
  'DELETE /kho/suppliers/s5': (_) => {'deleted': true},
  'GET /audit/logs': (_) => [
    {
      'id': 'a1',
      'action': 'updated',
      'payload': {
        'fields': {'phone': 1, 'note': 1},
      },
      'created_at': '2026-12-01T02:05:00Z',
    },
  ],
};

Map<String, Object?> _lot(
  String id,
  String supplier,
  String status,
  int units,
  int? goodsYen,
  int dueYen,
) => {
  'id': id,
  'code': id == 'l1' ? 'NK43827' : 'NK-$id',
  'supplier_id': supplier,
  'supplier_name': 'Tanaka Gakki',
  'status': status,
  'rate': 210.0,
  'totals': {'units': units, 'goods_yen': ?goodsYen, 'due_yen': dueYen},
};

const _tanaka = {
  'id': 's1',
  'code': 'NCC001',
  'name': 'Tanaka Gakki',
  'type': 'import',
  'currency': 'JPY',
  'country': 'Nhật Bản',
  'rate0': 210.0,
  'inco0': 'FOB',
  'iplace0': 'Osaka',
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

const _off = {
  'id': 's4',
  'code': 'NCC004',
  'name': 'Nhạc cụ cũ',
  'type': 'domestic',
  'currency': 'VND',
  'off': true,
};

const _pianoViet = {
  'id': 's5',
  'code': 'NCC005',
  'name': 'Piano Việt',
  'type': 'domestic',
  'currency': 'VND',
  'off': false,
};

/// Trả lời lỗi (mã + thân JSON).
class _Reply {
  const _Reply(this.code, this.body);
  final int code;
  final Map<String, Object?> body;
}

typedef _Write = ({String key, Object? body, Map<String, dynamic> headers});

/// Máy chủ giả theo "METHOD /path"; ghi lại lượt đọc và lượt ghi (+ header).
class _Api implements HttpClientAdapter {
  _Api(this.routes);

  final Map<String, Object? Function(RequestOptions o)> routes;
  final gets = <(String, Map<String, dynamic>)>[];
  final writes = <_Write>[];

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
      writes.add((
        key: key,
        body: options.data,
        headers: {
          for (final e in options.headers.entries) e.key.toLowerCase(): e.value,
        },
      ));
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
