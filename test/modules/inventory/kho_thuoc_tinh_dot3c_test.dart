import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/modules/inventory/application/inventory_providers.dart';
import 'package:omni_app/modules/inventory/application/kho_providers.dart';
import 'package:omni_app/modules/inventory/domain/kho_catalog.dart';
import 'package:omni_app/modules/inventory/domain/kho_models.dart';
import 'package:omni_app/modules/inventory/domain/kho_stock_import.dart';
import 'package:omni_app/modules/inventory/presentation/kho_unit_edit_page.dart';

/// Đa ngành Đợt 3c — app dùng thuộc tính hàng theo loại
/// (`omni-flow-docs/api/da-nganh/05-THUOC-TINH.md` §8): gói piano và API cũ
/// (không `attrs`) giữ nguyên ô, nhãn, thứ tự, tham số; loại tự khai thì ô,
/// lọc, sắp, cột Excel, nhập tồn theo `attrs`; ghi `attrs` chỉ cho thuộc
/// tính mới, thuộc tính cũ vẫn ở trường gốc.
void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));

  /// Bộ gói piano đúng như API trả (§1).
  const pianoAttrs = [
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

  /// Loại tự khai (gói chung + thuộc tính mới).
  const sofaAttrs = [
    {
      'key': 'color',
      'label': 'Màu sắc',
      'type': 'text',
      'filterable': true,
      'sortable': true,
      'identity': true,
      'on': ['unit', 'item', 'catalog'],
    },
    {
      'key': 'size',
      'label': 'Kích thước',
      'type': 'text',
      'filterable': true,
      'sortable': true,
      'on': ['unit', 'item', 'catalog'],
    },
    {
      'key': 'chat_lieu',
      'label': 'Chất liệu',
      'type': 'select',
      'options': ['Da', 'Nỉ'],
      'filterable': true,
      'sortable': false,
      'on': ['unit', 'catalog'],
    },
    {
      'key': 'rong',
      'label': 'Rộng',
      'type': 'number',
      'unit': 'cm',
      'filterable': true,
      'sortable': true,
      'on': ['unit', 'catalog'],
    },
  ];

  final legacyKind = KhoKind.fromJson(const {
    'id': 'k-up',
    'name': 'Piano Upright cũ',
    'tracking': 'unit',
  });
  final pianoKind = KhoKind.fromJson(const {
    'id': 'k-up',
    'name': 'Piano Upright cũ',
    'tracking': 'unit',
    'attrs': pianoAttrs,
    'attrs_source': 'own',
  });
  final sofaKind = KhoKind.fromJson(const {
    'id': 'k-sofa',
    'name': 'Sofa',
    'tracking': 'unit',
    'attrs': sofaAttrs,
    'attrs_source': 'pack',
  });

  List<String> keysOf(List<KhoAttrDef> d) => [for (final x in d) x.key];

  group('định nghĩa thuộc tính', () {
    test('API cũ (không attrs) → dự phòng = trường cũ', () {
      expect(legacyKind.attrs, isNull);
      expect(legacyKind.attrsSource, isNull);
      expect(keysOf(legacyKind.attrsOn(KhoAttrOn.unit)), [
        'color',
        'size',
        'pedal',
      ]);
      // Thứ tự ô Danh mục của app: cao · số phím · số pedal.
      expect(keysOf(legacyKind.attrsOn(KhoAttrOn.catalog)), [
        'size',
        'keys',
        'pedal',
      ]);
      expect(keysOf(legacyKind.attrsOn(KhoAttrOn.item)), ['color']);
    });

    test('gói piano từ API = đúng bộ dự phòng', () {
      expect(pianoKind.attrsSource, 'own');
      for (final on in [KhoAttrOn.unit, KhoAttrOn.catalog, KhoAttrOn.item]) {
        final a = pianoKind.attrsOn(on);
        final b = legacyKind.attrsOn(on);
        expect(keysOf(a), keysOf(b), reason: on);
        expect([for (final d in a) d.label], [for (final d in b) d.label]);
      }
      final pedal = pianoKind.attrsOn(KhoAttrOn.unit).last;
      expect(pedal.defaultValue, '3');
    });

    test('loại tự khai: trường gốc trước, thuộc tính mới theo thứ tự khai', () {
      expect(sofaKind.attrsSource, 'pack');
      expect(keysOf(sofaKind.attrsOn(KhoAttrOn.unit)), [
        'color',
        'size',
        'chat_lieu',
        'rong',
      ]);
      expect(keysOf(sofaKind.attrsOn(KhoAttrOn.catalog)), [
        'size',
        'color',
        'chat_lieu',
        'rong',
      ]);
      final chat = sofaKind.attrsOn(KhoAttrOn.unit)[2];
      expect(chat.isSelect, isTrue);
      expect(chat.options, ['Da', 'Nỉ']);
      expect(sofaKind.attrsOn(KhoAttrOn.unit)[3].fullLabel, 'Rộng (cm)');
    });

    test('mục sai bị bỏ, không hỏng cả loại', () {
      expect(KhoAttrDef.parseList(null), isNull);
      expect(KhoAttrDef.parseList({'color': 1}), isNull);
      final list = KhoAttrDef.parseList([
        'color',
        {'key': 'Bad', 'label': 'x'},
        {'key': 'ngay', 'type': 'date'},
        {'key': 'rong', 'label': 'Rộng', 'type': 'number', 'on': 'unit'},
        {'key': 'rong', 'label': 'Trùng'},
        {
          'key': 'kieu',
          'type': 'select',
          'options': 'Da',
          'on': ['unit'],
        },
      ])!;
      expect(keysOf(list), ['rong', 'kieu']);
      expect(list.first.on, isEmpty);
      // select thiếu lựa chọn → ô gõ.
      expect(list.last.isSelect, isFalse);
    });
  });

  group('nơi hiện (`show`)', () {
    KhoAttrDef def(String key, [Object? show]) => KhoAttrDef.tryParse({
      'key': key,
      'label': key,
      'on': const ['unit'],
      'show': ?show,
    })!;

    test(
      'chưa khai: chi tiết + danh sách, màu thêm dòng đơn; không tự ghi',
      () {
        expect(def('rong').places, {KhoAttrPlace.detail, KhoAttrPlace.table});
        expect(def('color').places, {
          KhoAttrPlace.detail,
          KhoAttrPlace.table,
          KhoAttrPlace.order,
        });
        expect(def('rong').toJson().containsKey('show'), isFalse);
      },
    );

    test('đã khai: ghi lại đúng lựa chọn, kể cả không hiện ở đâu', () {
      final d = def('rong', ['print', 'order', 'la']);
      expect(d.places, {KhoAttrPlace.order, KhoAttrPlace.print});
      expect(d.copyWith(label: 'X').toJson()['show'], ['order', 'print']);
      final none = def('color', const <String>[]);
      expect(none.places, isEmpty);
      expect(none.toJson()['show'], isEmpty);
    });

    test('attrLine chỉ lấy thuộc tính của nơi đang hiện', () {
      final meta = KhoMeta(
        kinds: [
          KhoKind.fromJson(const {
            'id': 'k',
            'name': 'Loa',
            'attrs': [
              {
                'key': 'color',
                'label': 'Màu',
                'on': ['unit'],
                'show': ['table'],
              },
              {
                'key': 'cong_suat',
                'label': 'Công suất',
                'type': 'number',
                'unit': 'W',
                'on': ['unit'],
                'show': ['order'],
              },
            ],
          }),
        ],
      );
      Object? of(String k) => const {'color': 'Đen', 'cong_suat': 120}[k];
      String at(KhoAttrPlace p, [Set<String> skip = const {}]) =>
          meta.attrLine('k', KhoAttrOn.unit, p, of, skip: skip);
      expect(at(KhoAttrPlace.table), 'Đen');
      expect(at(KhoAttrPlace.table, {'color'}), '');
      expect(at(KhoAttrPlace.order), '120 W');
      expect(at(KhoAttrPlace.print), '');
    });
  });

  group('giá trị thuộc tính', () {
    test('cây chỉ đọc attrs (cả thuộc tính cũ); giá trị lạ bỏ', () {
      final u = KhoUnit.fromJson(const {
        'id': 'u9',
        'kind_id': 'k-sofa',
        'color': 'Xám',
        'pedal': null,
        'attrs': {
          'chat_lieu': 'Da',
          'rong': 210,
          'color': 'Xám',
          'bad': [1],
          'empty': ' ',
        },
      });
      expect(u.attrs, {'chat_lieu': 'Da', 'rong': 210, 'color': 'Xám'});
      expect(u.attr('rong'), 210);
      expect(u.attr('pedal'), isNull);
      expect(
        khoAttrSpec(sofaKind.attrsOn(KhoAttrOn.unit), u.attr),
        'Xám · Da · 210 cm',
      );
      // Thuộc tính cũ đọc ở `attrs` (API phản chiếu trường gốc), không đọc
      // trường gốc nữa.
      final piano = KhoUnit.fromJson(const {
        'id': 'u1',
        'color': 'Đen',
        'size': '121',
        'pedal': '3',
        'attrs': {'color': 'Đen', 'size': '121', 'pedal': '3'},
      });
      expect(
        khoAttrSpec(legacyKind.attrsOn(KhoAttrOn.unit), piano.attr),
        'Đen · 121 cm · 3 pedal',
      );
      final rootOnly = KhoUnit.fromJson(const {
        'id': 'u1',
        'color': 'Đen',
        'size': '121',
        'pedal': '3',
      });
      expect(rootOnly.attrs, isEmpty);
      expect(
        khoAttrSpec(legacyKind.attrsOn(KhoAttrOn.unit), rootOnly.attr),
        '',
      );
      expect(
        KhoUnit.fromJson(const {
          'id': 'u2',
          'attrs': ['Đen'],
        }).attrs,
        isEmpty,
      );
    });

    test('mã hàng + hàng theo số lượng đọc attrs', () {
      final c = KhoCatalogEntry.fromJson(const {
        'id': 'c1',
        'size': '121',
        'keys': 88,
        'pedal': '3',
        'attrs': {'size': '121', 'pedal': '3', 'keys': 88},
      });
      expect(c.attr('keys'), 88);
      expect(c.attr('size'), '121');
      final i = KhoItem.fromJson(const {
        'id': 'i1',
        'color': 'Đỏ',
        'attrs': {'color': 'Đỏ', 'size': 'M'},
      });
      expect(i.attr('color'), 'Đỏ');
      expect(i.attr('size'), 'M');
      expect(KhoItem.fromJson(const {'id': 'i2'}).attrs, isEmpty);
    });

    test('vá attrs: mọi thuộc tính đã đổi (cả màu); số đọc thành số', () {
      final u = KhoUnit.fromJson(const {
        'id': 'u9',
        'color': 'Xám',
        'attrs': {'color': 'Xám', 'chat_lieu': 'Da', 'rong': 210},
      });
      final defs = sofaKind.attrsOn(KhoAttrOn.unit);
      expect(
        khoAttrPatch(defs, {
          'color': 'Đen',
          'size': '',
          'chat_lieu': 'Nỉ',
          'rong': '210',
        }, u.attr),
        {'color': 'Đen', 'chat_lieu': 'Nỉ'},
      );
      expect(khoAttrPatch(defs, {'chat_lieu': '', 'rong': '175,5'}, u.attr), {
        'chat_lieu': null,
        'rong': 175.5,
      });
    });
  });

  group('Tồn kho: lọc, sắp, Excel', () {
    test('piano / API cũ → Màu sắc · Size · Pedal như trước', () {
      for (final kinds in [
        <KhoKind>[],
        [legacyKind],
        [pianoKind],
      ]) {
        final f = khoValueFields(kinds);
        expect(f, KhoValueField.values);
        expect([for (final x in f) x.label], ['Màu sắc', 'Size', 'Pedal']);
        expect([for (final x in f) x.wire], ['color', 'size', 'pedal']);
        expect([for (final x in f) x.param], ['color', 'size', 'pedal']);
        final s = khoStockSorts(kinds);
        expect(s, KhoStockSort.values);
        expect(
          [for (final x in s) x.label],
          [for (final x in KhoStockSort.values) x.label],
        );
      }
    });

    test('loại tự khai → cột theo attrs, tham số attr_ / attr:', () {
      final f = khoValueFields([pianoKind, sofaKind], kindId: 'k-sofa');
      expect(
        [for (final x in f) x.label],
        ['Màu sắc', 'Kích thước', 'Chất liệu', 'Rộng (cm)'],
      );
      expect(
        [for (final x in f) x.wire],
        ['color', 'size', 'attr:chat_lieu', 'attr:rong'],
      );
      final rong = f.last;
      // Thứ tự thêm khác nhau → cùng tham số, cùng khoá provider.
      final a = const KhoStockQuery()
          .withValues(rong, ['180', '210'])
          .withValues(KhoValueField.color, ['Đen']);
      final b = const KhoStockQuery()
          .withValues(KhoValueField.color, ['Đen'])
          .withValues(KhoValueField.attr(sofaAttrsDef('rong')), ['180', '210']);
      expect(a.filterParams(), {'color': 'Đen', 'attr_rong': '180,210'});
      expect(a, b);
      expect(a.filterCount, 2);

      final s = khoStockSorts([sofaKind]);
      expect(
        [for (final x in s.take(7)) x.wire],
        ['name', 'brand', 'model', 'serial', 'color', 'size', 'attr:rong'],
      );
      expect(s[6].kind, KhoSortKind.number);
      expect(s[5].label, 'Kích thước');
      expect(s.where((x) => x.wire == 'pedal'), isEmpty);
      expect(
        KhoStockQuery(sort: s[6], desc: true).listParams(),
        containsPair('sort', 'attr:rong'),
      );
    });

    test('Excel: piano giữ cột cũ; loại tự khai thêm cột thuộc tính', () {
      final u = KhoUnit.fromJson(const {
        'id': 'u1',
        'kind_id': 'k-up',
        'color': 'Đen',
        'size': '121',
        'pedal': '3',
        'attrs': {'color': 'Đen', 'size': '121', 'pedal': '3'},
      });
      final old = khoStockExcelRows([u], kindName: (_) => null, cost: false);
      final piano = khoStockExcelRows(
        [u],
        kindName: (_) => null,
        cost: false,
        kinds: [pianoKind],
      );
      expect(piano, old);
      expect(old.single['Số pedal'], '3');

      final sofa = KhoUnit.fromJson(const {
        'id': 'u9',
        'kind_id': 'k-sofa',
        'color': 'Xám',
        'attrs': {'color': 'Xám', 'chat_lieu': 'Da', 'rong': 210},
      });
      final row = khoStockExcelRows(
        [sofa],
        kindName: (_) => 'Sofa',
        cost: false,
        kinds: [sofaKind],
      ).single;
      expect(row['Màu sắc'], 'Xám');
      expect(row['Kích thước'], '');
      expect(row['Chất liệu'], 'Da');
      expect(row['Rộng (cm)'], 210);
      expect(row.containsKey('Số pedal'), isFalse);
    });
  });

  group('Danh mục ↔ Excel', () {
    const header = ['Loại hàng', 'Hãng', 'Mã hàng', 'Cao (cm)', 'Chất liệu'];

    test('piano: không cột thêm, cột cũ gửi qua attrs', () {
      final r = khoParseCatalogSheet(
        [
          header,
          ['Piano Upright cũ', 'Yamaha', 'U3H', '131', 'Da'],
        ],
        kinds: [pianoKind],
        existing: const [],
      );
      expect(r.rows.single.body, {
        'kind_id': 'k-up',
        'brand': 'Yamaha',
        'model': 'U3H',
        'attrs': {'size': '131'},
      });
      expect(khoCatalogExtraAttrs([pianoKind]), isEmpty);
      expect(khoCatalogExtraAttrs([legacyKind]), isEmpty);
    });

    test('loại tự khai: cột theo nhãn → attrs', () {
      final r = khoParseCatalogSheet(
        [
          [...header, 'Rộng (cm)'],
          ['Sofa', 'Hòa Phát', 'S1', '80', 'Da', 210],
        ],
        kinds: [pianoKind, sofaKind],
        existing: const [],
      );
      expect(r.rows.single.body, {
        'kind_id': 'k-sofa',
        'brand': 'Hòa Phát',
        'model': 'S1',
        'attrs': {'size': '80', 'chat_lieu': 'Da', 'rong': 210},
      });
      final c = KhoCatalogEntry.fromJson(const {
        'id': 'c1',
        'kind_id': 'k-sofa',
        'model': 'S1',
        'attrs': {'chat_lieu': 'Da', 'rong': 210},
      });
      final row = khoCatalogExcelRows(
        [c],
        (_) => 'Sofa',
        kinds: [sofaKind],
      ).single;
      expect(row['Chất liệu'], 'Da');
      expect(row['Rộng'], 210);
      expect(
        khoCatalogExcelRows([c], (_) => 'Sofa').single.containsKey('Rộng'),
        isFalse,
      );
    });
  });

  group('Nhập tồn', () {
    const template = KhoImportTemplate(
      columns: [
        KhoImportColumn(key: 'kind', label: 'Loại hàng', required: true),
        KhoImportColumn(key: 'model', label: 'Model', required: true),
        KhoImportColumn(key: 'serial', label: 'Serial'),
        KhoImportColumn(key: 'color', label: 'Màu sắc'),
        KhoImportColumn(key: 'size', label: 'Size'),
        KhoImportColumn(key: 'pedal', label: 'Số pedal'),
        KhoImportColumn(key: 'qty', label: 'Số lượng'),
      ],
    );

    test('piano / API cũ: mẫu, lưới, dòng gửi giữ nguyên', () {
      expect(identical(template.withAttrs([pianoKind]), template), isTrue);
      expect(identical(template.withAttrs([legacyKind]), template), isTrue);
      expect(identical(template.withAttrs(const []), template), isTrue);
      expect(template.gridKeys, khoStockGridKeys);
      const row = <String, Object?>{'line': 2, 'model': 'U3H', 'pedal': '3'};
      expect(identical(khoImportWireRow(row), row), isTrue);
    });

    test('loại tự khai: cột thuộc tính sau Số pedal, dòng gửi attrs', () {
      final t = template.withAttrs([pianoKind, sofaKind]);
      expect(
        [for (final c in t.columns) c.key],
        [
          'kind',
          'model',
          'serial',
          'color',
          'size',
          'pedal',
          'attr:chat_lieu',
          'attr:rong',
          'qty',
        ],
      );
      expect(t.labelOf('attr:rong'), 'Rộng (cm)');
      expect(t.gridKeys.indexOf('attr:chat_lieu'), 7);
      expect(t.gridKeys.indexOf('lot'), 9);

      final m = khoMatchColumns([
        ['Loại hàng', 'Model', 'Chất liệu', 'Rộng'],
      ], t.columns);
      expect(m.mapping, ['kind', 'model', 'attr:chat_lieu', 'attr:rong']);
      final rows = khoRowsFromTable([
        ['Loại hàng', 'Model', 'Chất liệu', 'Rộng'],
        ['Sofa', 'S1', ' Da ', 210],
        ['Sofa', 'S2', null, null],
      ], m);
      expect(khoImportWireRow(rows.first), {
        'line': 2,
        'kind': 'Sofa',
        'model': 'S1',
        'attrs': {'chat_lieu': 'Da', 'rong': 210},
      });
      // Ô thuộc tính trống: không gửi attrs.
      expect(khoImportWireRow(rows.last), {
        'line': 3,
        'kind': 'Sofa',
        'model': 'S2',
      });
      expect(
        khoImportWireBody({
          'rows': rows,
          'options': {'date': '2026-12-08'},
        })['rows'],
        [khoImportWireRow(rows.first), khoImportWireRow(rows.last)],
      );

      // Dán theo ô từ cột Chất liệu.
      final pasted = khoPasteCells(
        const [],
        [
          ['Nỉ', '180'],
        ],
        0,
        t.gridKeys.indexOf('attr:chat_lieu'),
        keys: t.gridKeys,
      );
      expect(pasted.rows.single['attr:chat_lieu'], 'Nỉ');
      expect(pasted.rows.single['attr:rong'], '180');
    });
  });

  group('Sửa thông tin cây', () {
    Future<_Server> pump(WidgetTester t, KhoUnit u) async {
      t.view.physicalSize = const Size(390, 2400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final s = _Server(kinds: [pianoKindJson, sofaKindJson]);
      final dio = Dio(BaseOptions(baseUrl: 'http://api.test'))
        ..httpClientAdapter = s;
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            khoApiProvider.overrideWithValue(KhoApi(ApiClient(dio))),
            khoPermsProvider.overrideWithValue(
              const KhoPerms(read: true, adjust: true, cost: false),
            ),
            inventoryTodayProvider.overrideWithValue(DateTime(2026, 12, 8)),
          ],
          child: MaterialApp(home: KhoUnitEditPage(unit: u)),
        ),
      );
      await t.pumpAndSettle();
      return s;
    }

    testWidgets('piano: ô, nhãn cũ; thuộc tính cũ gửi qua attrs', (t) async {
      final s = await pump(
        t,
        KhoUnit.fromJson(const {
          'id': 'u2',
          'kind_id': 'k-up',
          'brand': 'YAMAHA',
          'model': 'U1H',
          'color': 'Đen bóng',
          'size': '121',
          'pedal': '3',
          'attrs': {'color': 'Đen bóng', 'size': '121', 'pedal': '3'},
        }),
      );
      for (final l in ['Màu', 'Cao (cm)', 'Số pedal']) {
        expect(find.text(l), findsOneWidget, reason: l);
      }
      expect(find.byKey(const ValueKey('kho-edit-pedal-input')), findsOne);
      await t.enterText(
        find.byKey(const ValueKey('kho-edit-color-input')),
        'Trắng',
      );
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('kho-edit-save')));
      await t.pumpAndSettle();
      expect(s.puts.single.$2, {
        'attrs': {'color': 'Trắng'},
      });
    });

    testWidgets('loại tự khai: ô theo attrs; thuộc tính mới gửi attrs', (
      t,
    ) async {
      final s = await pump(
        t,
        KhoUnit.fromJson(const {
          'id': 'u9',
          'kind_id': 'k-sofa',
          'brand': 'Hòa Phát',
          'model': 'S1',
          'color': 'Xám',
          'attrs': {'color': 'Xám', 'chat_lieu': 'Da', 'rong': 210},
        }),
      );
      expect(find.byKey(const ValueKey('kho-edit-pedal')), findsNothing);
      expect(find.text('Kích thước'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('kho-edit-attrs.chat_lieu')),
        findsOneWidget,
      );
      expect(find.text('Da'), findsOneWidget);
      final rong = t.widget<TextField>(
        find.byKey(const ValueKey('kho-edit-attrs.rong-input')),
      );
      expect(rong.controller!.text, '210');

      await t.enterText(
        find.byKey(const ValueKey('kho-edit-color-input')),
        'Đen',
      );
      await t.enterText(
        find.byKey(const ValueKey('kho-edit-attrs.rong-input')),
        '215',
      );
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('kho-edit-save')));
      await t.pumpAndSettle();
      expect(s.puts.single.$1, '/kho/units/u9');
      expect(s.puts.single.$2, {
        'attrs': {'color': 'Đen', 'rong': 215},
      });
    });
  });
}

/// Định nghĩa `rong` của loại tự khai (tạo lại để kiểm so bằng theo khoá).
KhoAttrDef sofaAttrsDef(String key) => KhoAttrDef(
  key: key,
  label: 'Rộng',
  type: KhoAttrType.number,
  unit: 'cm',
  filterable: true,
  on: const {KhoAttrOn.unit},
);

const pianoKindJson = {
  'id': 'k-up',
  'name': 'Piano Upright cũ',
  'tracking': 'unit',
  'attrs': [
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
      'on': ['unit', 'catalog'],
    },
    {
      'key': 'pedal',
      'label': 'Số pedal',
      'type': 'text',
      'filterable': true,
      'sortable': true,
      'on': ['unit', 'catalog'],
      'default': '3',
    },
    {
      'key': 'keys',
      'label': 'Số phím',
      'type': 'number',
      'on': ['catalog'],
    },
  ],
  'attrs_source': 'own',
};

const sofaKindJson = {
  'id': 'k-sofa',
  'name': 'Sofa',
  'tracking': 'unit',
  'attrs': [
    {
      'key': 'color',
      'label': 'Màu sắc',
      'type': 'text',
      'filterable': true,
      'sortable': true,
      'identity': true,
      'on': ['unit', 'item', 'catalog'],
    },
    {
      'key': 'size',
      'label': 'Kích thước',
      'type': 'text',
      'filterable': true,
      'sortable': true,
      'on': ['unit', 'item', 'catalog'],
    },
    {
      'key': 'chat_lieu',
      'label': 'Chất liệu',
      'type': 'select',
      'options': ['Da', 'Nỉ'],
      'filterable': true,
      'on': ['unit', 'catalog'],
    },
    {
      'key': 'rong',
      'label': 'Rộng',
      'type': 'number',
      'unit': 'cm',
      'filterable': true,
      'sortable': true,
      'on': ['unit', 'catalog'],
    },
  ],
  'attrs_source': 'pack',
};

/// Máy chủ giả: `GET /kho/meta` trả loại hàng; `PUT` ghi lại thân.
class _Server implements HttpClientAdapter {
  _Server({required this.kinds});

  final List<Map<String, Object?>> kinds;
  final puts = <(String, Object?)>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.path.replaceFirst('/api/v1', '');
    if (options.method == 'PUT') puts.add((path, options.data));
    final data = path == '/kho/meta'
        ? {
            'kinds': kinds,
            'warehouses': const <Object>[],
            'can': {'write': true, 'adjust': true},
          }
        : {'id': 'u2'};
    return ResponseBody.fromString(
      jsonEncode({'success': true, 'data': data}),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
