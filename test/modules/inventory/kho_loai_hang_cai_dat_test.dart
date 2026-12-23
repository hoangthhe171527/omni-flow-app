import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/core/net/idempotency.dart';
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/modules/inventory/application/kho_providers.dart';
import 'package:omni_app/modules/inventory/domain/kho_models.dart';
import 'package:omni_app/modules/inventory/presentation/kho_catalog_forms.dart';
import 'package:omni_app/security/permissions/access_policy.dart';
import 'package:omni_app/security/session/session.dart';
import 'package:omni_app/security/session/session_controller.dart';

/// Gói ngành Đợt 2a + 3c trên app (artifact da-nganh-ui A, duyệt 08/12/2026):
/// khay Sửa loại hàng thêm nhóm Màu nhãn · Chọn sẵn khi nhập lô · Thuộc
/// tính. Loại không đụng tới gửi ĐÚNG thân cũ; mỗi điều đổi gửi đúng khoá.
void main() {
  group('KhoAttrDef ghi', () {
    test('toJson giữ đủ trường đã đọc (không rơi default / unit / on)', () {
      final defs = KhoAttrDef.parseList(_packAttrs)!;
      expect([for (final d in defs) d.toJson()], _packAttrs);
      final sel = KhoAttrDef.tryParse({
        'key': 'chat_lieu',
        'label': 'Chất liệu',
        'type': 'select',
        'options': ['Da', 'Nỉ'],
        'unit': 'lớp',
        'filterable': true,
        'sortable': false,
        'identity': true,
        'on': ['item', 'unit'],
      })!;
      expect(sel.toJson(), {
        'key': 'chat_lieu',
        'label': 'Chất liệu',
        'type': 'select',
        'options': ['Da', 'Nỉ'],
        'unit': 'lớp',
        'filterable': true,
        'sortable': false,
        'identity': true,
        'on': ['unit', 'item'],
      });
    });

    test('khoá mới: bỏ dấu, đúng mẫu, không trùng trường gốc / bộ cũ', () {
      final re = RegExp(r'^[a-z][a-z0-9_]{0,31}$');
      expect(khoAttrNewKey('Chất liệu', const []), 'chat_lieu');
      expect(khoAttrNewKey('Chất liệu', const ['chat_lieu']), 'chat_lieu_2');
      expect(khoAttrNewKey('Màu', const []), 'mau');
      expect(khoAttrNewKey('Model', const []), 'model_2');
      expect(khoAttrNewKey('Size', const []), 'size_2');
      expect(khoAttrNewKey('3 cửa', const []), 'tt_3_cua');
      for (final l in ['Chất liệu', '3 cửa', '!!!', 'Đường kính ống ' * 5]) {
        expect(re.hasMatch(khoAttrNewKey(l, const [])), isTrue, reason: l);
      }
    });
  });

  group('khay Sửa loại hàng', () {
    testWidgets('API cũ (chưa có trường mới): khay y như trước', (t) async {
      final s = await _pump(t, kinds: _oldKinds, open: 'k-up');
      expect(find.byKey(const ValueKey('kho-kind-settings')), findsNothing);
      await t.enterText(find.byKey(const ValueKey('kho-kind-aged')), '200');
      await _save(t);
      expect(s.writes.single.body, _oldBody(aged: 200));
    });

    testWidgets('gói piano, không mở cài đặt mới: thân lưu y như cũ', (
      t,
    ) async {
      final s = await _pump(t, open: 'k-up');
      expect(find.byKey(const ValueKey('kho-kind-settings')), findsOneWidget);
      expect(find.text('Màu nhãn'), findsOneWidget);
      expect(find.text('4 · theo loại cha'), findsOneWidget);
      final sw = t.widget<Switch>(
        find.byKey(const ValueKey('kho-kind-import-default-switch')),
      );
      expect(sw.value, isTrue);
      await t.enterText(find.byKey(const ValueKey('kho-kind-aged')), '200');
      await _save(t);
      expect(s.writes.single.key, 'PUT /kho/kinds/k-up');
      expect(s.writes.single.body, _oldBody(aged: 200));
    });

    testWidgets('chọn màu gửi tone; "Tự" gửi tone null', (t) async {
      var s = await _pump(t, open: 'k-up');
      await t.tap(find.byKey(const ValueKey('kho-kind-tone-3')));
      await t.pump();
      await _save(t);
      expect(s.writes.single.body, {..._oldBody(), 'tone': 3});

      s = await _pump(t, open: 'k-pc');
      await t.tap(find.byKey(const ValueKey('kho-kind-tone-0')));
      await t.pump();
      await _save(t);
      final body = s.writes.single.body! as Map;
      expect(body.containsKey('tone'), isTrue);
      expect(body['tone'], isNull);
      expect(body.containsKey('import_default'), isFalse);
      expect(body.containsKey('attrs'), isFalse);
    });

    testWidgets('chọn sẵn khi nhập lô: một loại, chỉ loại theo cây', (t) async {
      final s = await _pump(t, open: 'k-ep');
      expect(find.text('Thay cho Piano Upright cũ'), findsNothing);
      await t.tap(find.byKey(const ValueKey('kho-kind-import-default-switch')));
      await t.pump();
      expect(find.text('Thay cho Piano Upright cũ'), findsOneWidget);
      await _save(t);
      expect(s.writes.single.key, 'PUT /kho/kinds/k-ep');
      expect((s.writes.single.body! as Map)['import_default'], isTrue);
      // Máy chủ tắt cờ ở loại khác — đọc lại chỉ còn một loại bật.
      final kinds = (s.read('GET /kho/kinds')! as List)
          .map((e) => KhoKind.fromJson(e as Map<String, dynamic>))
          .where((k) => k.importDefault == true)
          .map((k) => k.id);
      expect(kinds, ['k-ep']);

      await _pump(t, open: 'k-pk');
      expect(
        find.byKey(const ValueKey('kho-kind-import-default-switch')),
        findsNothing,
      );
      expect(find.byKey(const ValueKey('kho-kind-tones')), findsOneWidget);
    });

    testWidgets('thuộc tính theo gói: chỉ đọc; Khai riêng + thêm → gửi attrs', (
      t,
    ) async {
      final s = await _pump(t, open: 'k-pc');
      expect(find.text('4 · theo gói'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('kho-kind-attrs')));
      await t.pumpAndSettle();
      expect(find.text('Theo gói ngành piano.'), findsOneWidget);
      expect(find.byKey(const ValueKey('kho-kind-attr-add')), findsNothing);
      // Chỉ đọc: chạm dòng không mở gì.
      await t.tap(find.byKey(const ValueKey('kho-kind-attr-color')));
      await t.pumpAndSettle();
      expect(find.text('Cho lọc'), findsNothing);

      await t.tap(find.text('Khai riêng'));
      await t.pumpAndSettle();
      expect(find.text('Theo gói ngành piano.'), findsNothing);
      await t.tap(find.byKey(const ValueKey('kho-kind-attr-add')));
      await t.pumpAndSettle();
      await t.enterText(
        find.byKey(const ValueKey('kho-attr-label')),
        'Chất liệu',
      );
      await t.tap(find.text('Lựa chọn'));
      await t.pumpAndSettle();
      for (final o in ['Da', 'Nỉ']) {
        await _tapKey(t, 'kho-attr-option-add');
        await t.enterText(
          find.byKey(const ValueKey('kho-attr-option-input')),
          o,
        );
        await t.pump();
        await t.tap(find.widgetWithText(TextButton, 'Xong'));
        await t.pumpAndSettle();
      }
      // Bỏ "Mã hàng", bật Khoá hàng.
      await _tapKey(t, 'kho-attr-on-catalog');
      await _tapKey(t, 'kho-attr-identity');
      await _tapKey(t, 'kho-attr-done');
      expect(find.text('Chất liệu'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('kho-kind-attrs-done')));
      await t.pumpAndSettle();
      expect(find.text('5 · khai riêng'), findsOneWidget);
      await _save(t);
      final body = s.writes.single.body! as Map;
      expect(body['attrs'], [
        ..._packAttrs,
        {
          'key': 'chat_lieu',
          'label': 'Chất liệu',
          'type': 'select',
          'options': ['Da', 'Nỉ'],
          'filterable': true,
          'sortable': false,
          'identity': true,
          'on': ['unit', 'item'],
        },
      ]);
      expect(body.containsKey('tone'), isFalse);
    });

    testWidgets('loại khai riêng: sửa một thuộc tính gửi lại cả bộ', (t) async {
      final s = await _pump(t, open: 'k-own');
      expect(find.text('2 · khai riêng'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('kho-kind-attrs')));
      await t.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('kho-kind-attrs-inherit')),
        findsNothing,
      );
      await t.tap(find.byKey(const ValueKey('kho-kind-attr-rong')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const ValueKey('kho-attr-unit')), 'mm');
      await _tapKey(t, 'kho-attr-sort');
      // Hiện ở: mặc định Chi tiết + Danh sách; bỏ Danh sách, thêm Phiếu in.
      await _tapKey(t, 'kho-attr-show-table');
      await _tapKey(t, 'kho-attr-show-print');
      await _tapKey(t, 'kho-attr-done');
      await t.tap(find.byKey(const ValueKey('kho-kind-back')));
      await t.pumpAndSettle();
      await _save(t);
      expect((s.writes.single.body! as Map)['attrs'], [
        _ownAttrs[0],
        {
          ..._ownAttrs[1],
          'unit': 'mm',
          'sortable': false,
          'show': ['detail', 'print'],
        },
      ]);
    });

    testWidgets('loại đã có hàng theo số lượng: Khoá hàng khoá, có lý do', (
      t,
    ) async {
      await _pump(t, open: 'k-own', items: 4);
      await t.tap(find.byKey(const ValueKey('kho-kind-attrs')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('kho-kind-attr-mau')));
      await t.pumpAndSettle();
      final sw = t.widget<Switch>(
        find.byKey(const ValueKey('kho-attr-identity')),
      );
      expect(sw.value, isTrue);
      expect(sw.onChanged, isNull);
      expect(
        find.text('Loại đã có hàng theo số lượng: không đổi được Khoá hàng.'),
        findsOneWidget,
      );
      // Thuộc tính khoá hàng không xoá được khi đã có hàng.
      expect(find.byKey(const ValueKey('kho-attr-delete')), findsNothing);
    });
  });
}

// ------------------------------------------------------------------ dữ liệu

const _packAttrs = <Map<String, Object?>>[
  {
    'key': 'color',
    'label': 'Màu sắc',
    'type': 'text',
    'filterable': true,
    'sortable': true,
    'identity': true,
    'on': ['unit', 'item'],
  },
  {
    'key': 'size',
    'label': 'Size',
    'type': 'text',
    'filterable': true,
    'sortable': true,
    'identity': false,
    'on': ['unit', 'catalog'],
  },
  {
    'key': 'pedal',
    'label': 'Số pedal',
    'type': 'text',
    'filterable': true,
    'sortable': true,
    'identity': false,
    'on': ['unit', 'catalog'],
    'default': '3',
  },
  {
    'key': 'keys',
    'label': 'Số phím',
    'type': 'number',
    'filterable': false,
    'sortable': false,
    'identity': false,
    'on': ['catalog'],
  },
];

const _ownAttrs = <Map<String, Object?>>[
  {
    'key': 'mau',
    'label': 'Màu',
    'type': 'text',
    'filterable': true,
    'sortable': true,
    'identity': true,
    'on': ['unit', 'catalog', 'item'],
  },
  {
    'key': 'rong',
    'label': 'Rộng',
    'type': 'number',
    'unit': 'cm',
    'filterable': true,
    'sortable': true,
    'identity': false,
    'on': ['catalog'],
  },
];

final _oldKinds = <Map<String, dynamic>>[
  {
    'id': 'k-pc',
    'name': 'Piano cơ',
    'tracking': 'unit',
    'refurb_tpl': 'acoustic',
    'aged_days': 90,
  },
  {
    'id': 'k-up',
    'name': 'Piano Upright cũ',
    'parent_id': 'k-pc',
    'tracking': 'unit',
    'refurb_tpl': 'acoustic',
    'aged_days': 180,
    'warranty_months': 12,
  },
];

List<Map<String, dynamic>> _newKinds() => [
  {
    ..._oldKinds[0],
    'tone': 1,
    'import_default': false,
    'attrs': _packAttrs,
    'attrs_source': 'pack',
  },
  {
    ..._oldKinds[1],
    'tone': null,
    'import_default': true,
    'attrs': _packAttrs,
    'attrs_source': 'parent',
  },
  {
    'id': 'k-ep',
    'name': 'Piano điện cũ',
    'tracking': 'unit',
    'refurb_tpl': 'electric',
    'tone': null,
    'import_default': false,
    'attrs': _packAttrs,
    'attrs_source': 'pack',
  },
  {
    'id': 'k-pk',
    'name': 'Phụ kiện',
    'tracking': 'qty',
    'refurb_tpl': 'none',
    'tone': null,
    'import_default': false,
    'attrs': _packAttrs,
    'attrs_source': 'pack',
  },
  {
    'id': 'k-own',
    'name': 'Sofa',
    'tracking': 'unit',
    'refurb_tpl': 'none',
    'tone': 5,
    'import_default': false,
    'attrs': _ownAttrs,
    'attrs_source': 'own',
  },
];

/// Thân PUT của bản trước Đợt 2a cho Piano Upright cũ.
Map<String, Object?> _oldBody({int aged = 180}) => {
  'name': 'Piano Upright cũ',
  'parent_id': 'k-pc',
  'tracking': 'unit',
  'refurb_tpl': 'acoustic',
  'warranty_months': 12,
  'aged_days': aged,
};

// ------------------------------------------------------------------ dựng

Future<void> _tapKey(WidgetTester t, String key) async {
  final f = find.byKey(ValueKey(key));
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

Future<void> _save(WidgetTester t) async {
  await t.ensureVisible(find.byKey(const ValueKey('kho-kind-save')));
  await t.tap(find.byKey(const ValueKey('kho-kind-save')));
  await t.pumpAndSettle();
}

Future<_Server> _pump(
  WidgetTester t, {
  List<Map<String, dynamic>>? kinds,
  required String open,
  int items = 0,
}) async {
  t.view.physicalSize = const Size(390, 2400);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final list = [
    for (final k in kinds ?? _newKinds()) {...k},
  ];
  final server = _Server(list, items);
  final dio = Dio(BaseOptions(baseUrl: 'http://api.test'))
    ..httpClientAdapter = server;
  await t.pumpWidget(const SizedBox());
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        khoApiProvider.overrideWithValue(
          KhoApi(ApiClient(dio), IdempotencyKeys()),
        ),
        sessionProvider.overrideWithValue(
          Session(
            status: SessionStatus.authenticated,
            policy: AccessPolicy(const {'kho.read', 'kho.settings'}),
            apiCapabilities: const {'kho', 'kho.dot3a', 'kho.dot4'},
          ),
        ),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showKhoKindSheet(
                context,
                kind: KhoKind.fromJson(list.firstWhere((k) => k['id'] == open)),
              ),
              child: const Text('Mở'),
            ),
          ),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
  await t.tap(find.text('Mở'));
  await t.pumpAndSettle();
  return server;
}

typedef _Write = ({String key, Object? body});

/// Máy chủ giả: loại hàng trong bộ nhớ; PUT áp `tone` / `import_default`
/// (bật ở một loại thì tắt ở mọi loại khác) như API.
class _Server implements HttpClientAdapter {
  _Server(this.kinds, this.items);

  final List<Map<String, dynamic>> kinds;
  final int items;
  final writes = <_Write>[];

  Object? read(String key) => switch (key) {
    'GET /kho/kinds' => kinds,
    'GET /kho/meta' => {'kinds': kinds},
    _ when key.endsWith('/usage') => {
      'catalog': 0,
      'units': 0,
      'items': items,
      'lots': 0,
      'children': 0,
      'deletable': false,
    },
    _ => null,
  };

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.path.replaceFirst('/api/v1', '');
    final key = '${options.method} $path';
    Object? out;
    if (options.method == 'GET') {
      out = read(key);
    } else {
      final body = jsonDecode(jsonEncode(options.data)) as Map;
      writes.add((key: key, body: body));
      final id = path.split('/').last;
      final k = kinds.firstWhere((x) => x['id'] == id);
      if (body['import_default'] == true) {
        for (final x in kinds) {
          x['import_default'] = false;
        }
      }
      k.addAll(body.cast<String, dynamic>());
      out = k;
    }
    return ResponseBody.fromString(
      jsonEncode({'success': out != null, 'data': out}),
      out == null ? 404 : 200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
