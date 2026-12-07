import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:omni_app/core/files/file_io.dart';
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/core/sheet/sheet_file.dart';
import 'package:omni_app/modules/inventory/application/kho_moi_providers.dart';
import 'package:omni_app/modules/inventory/domain/kho_out.dart';
import 'package:omni_app/modules/inventory/domain/kho_lot_models.dart';
import 'package:omni_app/modules/inventory/presentation/kho_lot_page.dart';
import 'package:omni_app/modules/inventory/presentation/kho_lots_page.dart';
import 'package:omni_app/modules/inventory/presentation/kho_out_page.dart';

/// Nhập khẩu trên app (rà soát Kho/NK/Bán hàng 01/12/2026, câu 25 + artifact
/// `nhap-khau.html` › App): Lô hàng / chi tiết lô / Hàng đã giao đọc `/kho/*`;
/// trả dư hiện "Trả trước"; chốt khi còn nợ phải ghi đè + lý do; thiếu
/// `kho.cost` không vỡ.
void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));

  late _Server server;
  late KhoMoiApi api;

  setUp(() {
    server = _Server();
    final dio = Dio(BaseOptions(baseUrl: 'http://api.test'))
      ..httpClientAdapter = server;
    api = KhoMoiApi(ApiClient(dio));
  });

  const allPerms = KhoMoiPerms(read: true, cost: true, close: true);
  const noCost = KhoMoiPerms(read: true);

  Future<void> pump(
    WidgetTester t,
    Widget home, {
    KhoMoiPerms perms = allPerms,
    bool money = true,
  }) async {
    server.money = money;
    t.view.physicalSize = const Size(390, 1800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          khoMoiApiProvider.overrideWithValue(api),
          khoMoiPermsProvider.overrideWithValue(perms),
          khoTodayProvider.overrideWithValue('2026-12-01'),
          khoCanWriteProvider.overrideWithValue(false),
        ],
        child: MaterialApp(home: home),
      ),
    );
    await t.pumpAndSettle();
  }

  group('API', () {
    test(
      'lô: chặng, trả trước (due âm), khoản chặn chốt, mở bán trước',
      () async {
        final lots = await api.lots();
        final ep64 = lots.firstWhere((l) => l.code == 'Ep 64');
        expect(ep64.stage, KhoLotStage.onBoard);
        expect(ep64.totals.dueYen, -50000);
        final ep63b = lots.firstWhere((l) => l.code == 'Ep 63B');
        expect(ep63b.lateDays('2026-12-01'), 3);
        final ep63 = await api.lot('l63');
        expect(ep63.waitingClose, isTrue);
        expect(ep63.closeBlocked, isTrue);
        expect(ep63.nextGoodsDue, '2026-12-10');
        expect(ep63.openCosts.map((c) => c.name), [
          'Tiền hàng đợt 2',
          'Vận chuyển nội địa',
        ]);
        expect(
          ep63.presaleItems,
          isEmpty,
          reason: 'lô đã về: hết mở bán trước',
        );
        expect(ep64.presaleItems.map((i) => i.iid), ['a2']);
      },
    );

    test('thiếu kho.cost: lô không có tiền vẫn đọc được', () async {
      server.money = false;
      final l = await api.lot('l63');
      expect(l.costs, isNull);
      expect(l.totals.dueYen, isNull);
      expect(l.rateInUse, isNull);
      expect(l.items.first.yen, isNull);
    });

    test('chốt giá vốn gửi rate + override_reason', () async {
      await api.closeLot('l63', rate: 206.67, overrideReason: ' NCC cho nợ ');
      expect(server.last('POST', '/kho/lots/l63/close'), {
        'rate': 206.67,
        'override_reason': 'NCC cho nợ',
      });
      await api.closeLot('l63', rate: 200, overrideReason: '  ');
      expect(server.last('POST', '/kho/lots/l63/close'), {'rate': 200.0});
    });

    test('hàng đã giao: phiếu XK + ô tổng đúng khoá web /kho/out', () async {
      const q = KhoOutQuery();
      final out = await api.outDocs(q, today: '2026-12-01');
      final summary = await api.outSummary(q, today: '2026-12-01');
      expect(server.queries['/kho/docs'], {
        'type': 'XK',
        'status': 'posted',
        'from': '2026-09-02',
        'page': 1,
        'per_page': 100,
        'with_returned': 1,
      });
      expect(server.queries['/kho/docs/summary'], {
        'type': 'XK',
        'status': 'posted',
        'from': '2026-09-02',
        'exclude_returned': 1,
      });
      expect(out.rows.map((r) => r.name), ['YAMAHA U1H', 'Ghế piano BC-1']);
      expect(out.rows.first.returned, isTrue);
      expect(out.rows.last.price, 3000000, reason: 'đơn giá × số lượng');
      expect(out.total, 1);
      expect(summary.units, 1);
    });
  });

  group('Lô hàng (màn chung Kho + Nhập khẩu, NK-2)', () {
    testWidgets('thẻ tổng: còn trả gồm lô đã về, trả trước tách riêng', (
      t,
    ) async {
      await pump(t, const KhoLotsPage());
      expect(find.text('Còn phải trả nhà cung cấp'), findsOneWidget);
      // 378.000 + 960.000 + 560.000 (Ep 63 đã về vẫn còn nợ).
      expect(find.text('1.898.000 ¥'), findsOneWidget);
      expect(find.text('3 lô'), findsOneWidget);
      expect(find.text('3 lô · 84 cây'), findsOneWidget);
      expect(find.text('Lô về gần nhất · trễ 3 ngày'), findsOneWidget);
      expect(find.text('Trả trước 50.000 ¥'), findsNWidgets(2));
      expect(find.text('Đã trả đủ'), findsNWidgets(2));
      expect(
        find.textContaining('28/11 · trễ 3 ngày', findRichText: true),
        findsOneWidget,
      );
      expect(
        find.textContaining(
          'Về 28/11 · 24 cây + 2 chiếc · Chờ chốt giá vốn',
          findRichText: true,
        ),
        findsOneWidget,
      );
      expect(
        find.textContaining('Đã chốt giá vốn', findRichText: true),
        findsOneWidget,
      );
      expect(find.text('Ep 63 · Tanaka Gakki'), findsOneWidget);
    });

    testWidgets('bốn tab như web: Đã chốt đơn · Đang về · Đã về kho', (
      t,
    ) async {
      await pump(t, const KhoLotsPage());
      final tab9 = find.descendant(
        of: find.byKey(const ValueKey('kho-lots-tabs')),
        matching: find.text('Đã về kho'),
      );
      await t.ensureVisible(tab9);
      await t.pumpAndSettle();
      await t.tap(tab9);
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('kho-lot-l63')), findsOneWidget);
      expect(find.byKey(const ValueKey('kho-lot-l62')), findsOneWidget);
      expect(find.byKey(const ValueKey('kho-lot-l64')), findsNothing);
      final tab11 = find.descendant(
        of: find.byKey(const ValueKey('kho-lots-tabs')),
        matching: find.text('Đã chốt đơn'),
      );
      await t.ensureVisible(tab11);
      await t.pumpAndSettle();
      await t.tap(tab11);
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('kho-lot-l66')), findsOneWidget);
      expect(find.byKey(const ValueKey('kho-lot-l63')), findsNothing);
    });

    testWidgets('Lọc: NCC + sắp xếp theo Lô; nút nêu số lô sẽ hiện', (t) async {
      await pump(t, const KhoLotsPage());
      await t.tap(find.byKey(const ValueKey('kho-lots-filter')));
      await t.pumpAndSettle();
      await t.tap(find.text('Osaka Piano Trade'));
      await t.pumpAndSettle();
      await t.tap(find.text('Lô'));
      await t.pumpAndSettle();
      await t.tap(find.text('Xem 2 lô'));
      await t.pumpAndSettle();
      final codes = [
        for (final e in t.widgetList<KhoLotListRow>(find.byType(KhoLotListRow)))
          e.lot.code,
      ];
      expect(codes, ['Ep 62', 'Ep 65']);
    });

    testWidgets('⇩ Excel hang-sap-ve: 11 cột, ¥ khi có kho.cost', (t) async {
      final saved = <(String, Uint8List)>[];
      server.money = true;
      t.view.physicalSize = const Size(390, 1800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            khoMoiApiProvider.overrideWithValue(api),
            khoMoiPermsProvider.overrideWithValue(allPerms),
            khoTodayProvider.overrideWithValue('2026-12-01'),
            khoCanWriteProvider.overrideWithValue(false),
            bytesFileSaverProvider.overrideWithValue(({
              required fileName,
              required bytes,
            }) async {
              saved.add((fileName, bytes));
              return true;
            }),
          ],
          child: const MaterialApp(home: KhoLotsPage()),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('kho-lots-export')));
      await t.pumpAndSettle();
      expect(saved.single.$1, 'hang-sap-ve.xlsx');
      final sheet = readSheetFile(saved.single.$1, saved.single.$2);
      expect(sheet.rows.first, [
        'Lô',
        'Nhà cung cấp',
        'Số invoice',
        'Trạng thái',
        'Ngày đặt',
        'Dự kiến về',
        'Ngày về kho',
        'Số cây',
        'Hàng mới (chiếc)',
        'Tổng giá nhập (yên)',
        'Tỉ lệ',
      ]);
      expect(sheet.rows.length, 7);
    });

    testWidgets('thiếu kho.cost: không tiền, số lô đang về làm số chính', (
      t,
    ) async {
      await pump(t, const KhoLotsPage(), perms: noCost, money: false);
      expect(find.text('Còn phải trả nhà cung cấp'), findsNothing);
      expect(find.text('Lô đang về'), findsOneWidget);
      expect(find.text('84 cây'), findsOneWidget);
      expect(find.textContaining('¥'), findsNothing);
    });
  });

  group('Chi tiết lô', () {
    testWidgets('tiền hàng ¥, mục lục, giá vốn, khoản chặn chốt, nút đáy', (
      t,
    ) async {
      await pump(t, const KhoLotPage(lotId: 'l63'));
      // Khối tiền ¥ (artifact app-0412 › Tệp lô): số chính là tiền hàng,
      // Đã trả + tỉ lệ ₫/¥ hàng dưới; tiền đủ số.
      final hero = find.byKey(const ValueKey('kho-lot-hero'));
      Finder inHero(String s) =>
          find.descendant(of: hero, matching: find.text(s));
      expect(inHero('Tiền hàng'), findsOneWidget);
      expect(inHero('800.000 ¥'), findsOneWidget);
      expect(inHero('240.000 ¥'), findsOneWidget);
      expect(inHero('Đã trả'), findsOneWidget);
      expect(inHero('206,67'), findsOneWidget);
      expect(inHero('Gợi ý ₫/¥'), findsOneWidget);
      expect(find.text('Còn trả Tanaka Gakki'), findsNothing);
      expect(find.text('206,67'), findsWidgets);
      expect(find.text('Chờ chốt giá vốn'), findsOneWidget);
      for (final s in ['Thông tin lô', 'Cây', 'Hàng mới', 'Chi phí']) {
        expect(find.text(s), findsOneWidget, reason: s);
      }
      expect(find.text('24 · đặt trước 3'), findsOneWidget);
      expect(find.text('190,00'), findsOneWidget);
      expect(find.text('VAT NK khấu trừ'), findsOneWidget);
      expect(find.text('CÒN CHẶN CHỐT'), findsOneWidget);
      expect(find.text('Còn 9 ngày'), findsOneWidget);
      expect(find.text('Dự kiến'), findsWidgets);
      expect(find.byKey(const ValueKey('kho-lot-close')), findsOneWidget);
    });

    testWidgets('chốt khi còn nợ: phải bật ghi đè + lý do rồi mới gửi', (
      t,
    ) async {
      await pump(t, const KhoLotPage(lotId: 'l63'));
      await t.tap(find.byKey(const ValueKey('kho-lot-close')));
      await t.pumpAndSettle();
      expect(
        find.textContaining('Chưa đủ điều kiện chốt', findRichText: true),
        findsOneWidget,
      );
      FilledButton save() =>
          t.widget<FilledButton>(find.byKey(const ValueKey('kho-close-save')));
      expect(save().onPressed, isNull);
      await t.tap(find.byKey(const ValueKey('kho-close-override')));
      await t.pumpAndSettle();
      expect(save().onPressed, isNull, reason: 'chưa có lý do');
      await t.enterText(
        find.byKey(const ValueKey('kho-close-reason')),
        'NCC cho nợ đợt 2',
      );
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('kho-close-save')));
      await t.pumpAndSettle();
      expect(server.last('POST', '/kho/lots/l63/close'), {
        'rate': 206.67,
        'override_reason': 'NCC cho nợ đợt 2',
      });
    });

    testWidgets('server báo 422 override_reason: hiện lỗi, mở ô ghi đè', (
      t,
    ) async {
      await pump(t, const KhoLotPage(lotId: 'l62b'));
      await t.tap(find.byKey(const ValueKey('kho-lot-close')));
      await t.pumpAndSettle();
      expect(
        find.textContaining('Chưa đủ điều kiện chốt', findRichText: true),
        findsNothing,
      );
      await t.tap(find.byKey(const ValueKey('kho-close-save')));
      await t.pumpAndSettle();
      expect(find.text('Cần lý do ghi đè.'), findsOneWidget);
      expect(find.byKey(const ValueKey('kho-close-reason')), findsOneWidget);
    });

    testWidgets('thiếu kho.cost: không tiền, không nút chốt', (t) async {
      await pump(
        t,
        const KhoLotPage(lotId: 'l63'),
        perms: const KhoMoiPerms(read: true, close: true),
        money: false,
      );
      expect(find.text('Hàng trong lô'), findsOneWidget);
      expect(find.text('GIÁ VỐN'), findsNothing);
      expect(find.text('Chi phí'), findsNothing);
      expect(find.byKey(const ValueKey('kho-lot-close')), findsNothing);
      expect(find.textContaining('¥'), findsNothing);
    });

    testWidgets('trang con Cây: trạng thái từng cây, đặt trước', (t) async {
      await pump(t, const KhoLotPartPage(lotId: 'l63', part: KhoLotPart.units));
      expect(find.text('YAMAHA U1H'), findsOneWidget);
      expect(find.text('Đã nhận'), findsWidgets);
      expect(find.text('Báo thiếu'), findsOneWidget);
      expect(find.textContaining('đặt trước'), findsOneWidget);
    });

    testWidgets('trang con Chi phí: khoản + trạng thái', (t) async {
      await pump(t, const KhoLotPartPage(lotId: 'l63', part: KhoLotPart.costs));
      expect(find.text('Tiền hàng đợt 1'), findsOneWidget);
      expect(find.text('Đã trả'), findsOneWidget);
      expect(find.text('Vận chuyển nội địa'), findsOneWidget);
    });
  });

  group('Hàng đã giao', () {
    testWidgets('ô tổng từ server, dòng phiếu XK, cây khách trả', (t) async {
      await pump(t, const KhoOutPage());
      // KHO-6 (artifact kho-out): số chính là giá bán gồm VAT đủ số; món ·
      // đơn lùi về chữ nhỏ bên phải; giá vốn, lãi gộp ở hàng số phụ.
      final total = find.byKey(const ValueKey('kho-out-total'));
      Finder inTotal(String s) =>
          find.descendant(of: total, matching: find.text(s));
      expect(inTotal('51.000.000đ'), findsOneWidget);
      expect(inTotal('3 món · 1 đơn'), findsOneWidget);
      expect(inTotal('Giá bán gồm VAT'), findsOneWidget);
      expect(find.text('Lãi gộp'), findsOneWidget);
      expect(find.text('YAMAHA U1H'), findsOneWidget);
      expect(find.text('Khách đã trả'), findsOneWidget);
      expect(find.text('Ghế piano BC-1 × 2'), findsOneWidget);
    });

    testWidgets('thiếu kho.cost: không tiền, số cây làm số chính', (t) async {
      await pump(t, const KhoOutPage(), perms: noCost, money: false);
      final total = find.byKey(const ValueKey('kho-out-total'));
      expect(
        find.descendant(of: total, matching: find.text('3 món')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: total, matching: find.textContaining('₫')),
        findsNothing,
      );
      expect(find.text('Lãi gộp'), findsNothing);
      expect(find.text('YAMAHA U1H'), findsOneWidget);
    });
  });
}

// ---------------- dữ liệu giả (artifact: Ep 63 thật, lô khác minh hoạ) ----

Map<String, dynamic> _lot({
  required String id,
  required String code,
  required String supplier,
  required String status,
  String? stage,
  String? eta,
  String? receivedAt,
  bool closed = false,
  int units = 1,
  int newsQty = 0,
  int pre = 0,
  int planned = 0,
  num due = 0,
  int presale = 0,
  List<Map<String, dynamic>> items = const [],
  List<Map<String, dynamic>> costs = const [],
  List<Map<String, dynamic>> news = const [],
}) => {
  'id': id,
  'code': code,
  'supplier_id': 's-$supplier',
  'supplier_name': supplier,
  'status': status,
  'stage': ?stage,
  'eta': ?eta,
  'received_at': ?receivedAt,
  'closed': closed,
  'closed_rate': closed ? 201.35 : null,
  'rate': 190,
  'applied_rate': 190,
  'inco': 'FOB',
  'inco_place': 'Yokohama',
  'presale': presale,
  'items': items,
  'news': news,
  'costs': costs,
  'totals': {
    'units': units,
    'received': status == 'received' ? units - 1 : 0,
    'missing': 0,
    'news_qty': newsQty,
    'pre': pre,
    'planned_costs': planned,
    'goods_yen': 800000,
    'paid_yen': 800000 - due,
    'due_yen': due,
    'prepaid_yen': due < 0 ? -due : 0,
    'cost_basis_vnd': 165336000,
    'vat_vnd': 16040000,
    'vat_deductible_vnd': 16040000,
    'suggested_rate': 206.67,
    'per_unit_vnd': 4578000,
    'planned_vnd': 4578000,
    'presale_open': 0,
  },
};

final _ep63 = _lot(
  id: 'l63',
  code: 'Ep 63',
  supplier: 'Tanaka Gakki',
  status: 'received',
  receivedAt: '2026-11-28',
  units: 24,
  newsQty: 2,
  pre: 3,
  planned: 2,
  due: 560000,
  items: [
    {
      'iid': 'i1',
      'kind_id': 'k',
      'brand': 'YAMAHA',
      'model': 'U1H',
      'serial': '3156821',
      'yen': 50000,
      'status': 'received',
      'unit_id': 'u1',
      'pre': {'order_id': 'o1', 'price': 48000000},
    },
    {
      'iid': 'i2',
      'kind_id': 'k',
      'brand': 'KAWAI',
      'model': 'KU2',
      'serial': '8812',
      'yen': 40000,
      'status': 'missing',
    },
  ],
  news: [
    {
      'nid': 'n1',
      'kind_id': 'k',
      'brand': 'YAMAHA',
      'model': 'Ghế đàn',
      'color': 'Đen',
      'qty': 2,
      'received_qty': 2,
      'yen': 20000,
    },
  ],
  costs: [
    {
      'cid': 'c1',
      'name': 'Tiền hàng đợt 1',
      'jpy': 240000,
      'vnd': 45600000,
      'date': '2026-11-01',
      'status': 'paid',
      'refund': false,
    },
    {
      'cid': 'c3',
      'name': 'Vận chuyển nội địa',
      'jpy': 0,
      'vnd': 4578000,
      'status': 'planned',
      'refund': false,
      'alloc': 'per_unit',
    },
    {
      'cid': 'c2',
      'name': 'Tiền hàng đợt 2',
      'jpy': 560000,
      'vnd': 106400000,
      'status': 'planned',
      'refund': false,
      'due_date': '2026-12-10',
    },
  ],
);

final _lots = [
  _lot(
    id: 'l63b',
    code: 'Ep 63B',
    supplier: 'Kyushu Musical',
    status: 'in_transit',
    stage: 'at_port',
    eta: '2026-11-28',
    units: 12,
  ),
  _lot(
    id: 'l64',
    code: 'Ep 64',
    supplier: 'Tanaka Gakki',
    status: 'in_transit',
    stage: 'on_board',
    eta: '2026-12-06',
    units: 54,
    pre: 5,
    due: -50000,
    presale: 2,
    items: [
      {
        'iid': 'a1',
        'kind_id': 'k',
        'brand': 'YAMAHA',
        'model': 'U3H',
        'serial': '1',
        'status': 'pending',
        'presale': false,
      },
      {
        'iid': 'a2',
        'kind_id': 'k',
        'brand': 'YAMAHA',
        'model': 'U3H',
        'serial': '2',
        'status': 'pending',
        'presale': true,
      },
    ],
  ),
  _lot(
    id: 'l65',
    code: 'Ep 65',
    supplier: 'Osaka Piano Trade',
    status: 'in_transit',
    stage: 'departed',
    eta: '2026-12-18',
    units: 18,
    due: 378000,
  ),
  _lot(
    id: 'l66',
    code: 'Ep 66',
    supplier: 'Tanaka Gakki',
    status: 'ordered',
    stage: 'ordered',
    units: 32,
    due: 960000,
  ),
  _ep63,
  _lot(
    id: 'l62',
    code: 'Ep 62',
    supplier: 'Osaka Piano Trade',
    status: 'received',
    receivedAt: '2026-11-18',
    closed: true,
    units: 54,
  ),
];

/// Lô về kho, không nợ theo số liệu màn — server vẫn chặn (số liệu đổi).
final _ep62b = _lot(
  id: 'l62b',
  code: 'Ep 62B',
  supplier: 'Osaka Piano Trade',
  status: 'received',
  receivedAt: '2026-11-20',
  units: 3,
);

/// Bỏ tiền như `KhoPresenter::lot` khi thiếu `kho.cost`.
Map<String, dynamic> _strip(Map<String, dynamic> l) {
  const money = {
    'goods_yen',
    'paid_yen',
    'due_yen',
    'prepaid_yen',
    'costs_vnd',
    'cost_basis_vnd',
    'vat_vnd',
    'vat_deductible_vnd',
    'suggested_rate',
    'per_unit_vnd',
    'per_unit_share',
    'paid_vnd',
    'planned_vnd',
    'planned_yen',
  };
  return {
    for (final e in l.entries)
      if (!{
        'costs',
        'rate',
        'applied_rate',
        'closed_rate',
        'close_override',
      }.contains(e.key))
        e.key: switch (e.key) {
          'totals' => {
            for (final t in (e.value as Map<String, dynamic>).entries)
              if (!money.contains(t.key)) t.key: t.value,
          },
          'items' => [
            for (final i in e.value as List)
              {
                for (final f in (i as Map<String, dynamic>).entries)
                  if (!{'yen', 'invoice_yen', 'pre'}.contains(f.key))
                    f.key: f.value,
              },
          ],
          'news' => [
            for (final i in e.value as List)
              {
                for (final f in (i as Map<String, dynamic>).entries)
                  if (f.key != 'yen') f.key: f.value,
              },
          ],
          _ => e.value,
        },
  };
}

final _xk = [
  {
    'id': 'd1',
    'type': 'XK',
    'code': 'XK-0008',
    'date': '2026-12-01',
    'status': 'posted',
    'lines': [
      {
        'unit_id': 'u1',
        'name': 'YAMAHA U1H',
        'serial': '3156821',
        'price': 48000000,
        'cost': 24180000,
        'returned': true,
      },
    ],
    'qty_lines': [
      {
        'item_id': 'i-ghe',
        'name': 'Ghế piano BC-1',
        'qty': 2,
        'price': 1500000,
        'cost': 900000,
      },
    ],
  },
];

class _Server implements HttpClientAdapter {
  final _bodies = <String, Object?>{};
  final queries = <String, Map<String, dynamic>>{};
  bool money = true;

  Map<String, dynamic>? last(String method, String path) =>
      _bodies['$method $path'] as Map<String, dynamic>?;

  Map<String, dynamic> _m(Map<String, dynamic> l) => money ? l : _strip(l);

  (int, Object?) _handle(String method, String path) {
    switch ((method, path)) {
      case ('GET', '/kho/lots'):
        return (200, {'data': _lots.map(_m).toList()});
      case ('GET', '/kho/lots/l63'):
        return (200, {'data': _m(_ep63)});
      case ('GET', '/kho/lots/l62b'):
        return (200, {'data': _m(_ep62b)});
      case ('POST', '/kho/lots/l63/close'):
        return (
          200,
          {
            'data': {'lot': _ep63, 'doc': null},
          },
        );
      case ('POST', '/kho/lots/l62b/close'):
        return (
          422,
          {
            'success': false,
            'message': 'Cần lý do ghi đè.',
            'errors': {
              'override_reason': ['Cần lý do ghi đè.'],
            },
          },
        );
      case ('GET', '/kho/docs'):
        return (
          200,
          {
            'data': money
                ? _xk
                : [
                    for (final d in _xk)
                      {
                        ...d,
                        'lines': [
                          for (final l in d['lines'] as List)
                            {
                              for (final f
                                  in (l as Map<String, dynamic>).entries)
                                if (f.key != 'cost' && f.key != 'price')
                                  f.key: f.value,
                            },
                        ],
                      },
                  ],
            'meta': {'total': 1, 'page': 1, 'per_page': 100},
          },
        );
      case ('GET', '/kho/docs/summary'):
        return (
          200,
          {
            'data': {
              'orders': 1,
              'docs': 1,
              'units': 1,
              'returned_units': 1,
              'qty': 2,
              if (money) ...{
                'price': 51000000,
                'cost': 25980000,
                'profit': 25020000,
              },
            },
          },
        );
    }
    throw StateError('Chưa giả lập: $method $path');
  }

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.path.replaceFirst('/api/v1', '');
    if (options.method == 'GET') {
      queries[path] = {...options.queryParameters};
    } else {
      _bodies['${options.method} $path'] = options.data is Map
          ? jsonDecode(jsonEncode(options.data)) as Map<String, dynamic>
          : <String, dynamic>{};
    }
    final (status, body) = _handle(options.method, path);
    return ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
