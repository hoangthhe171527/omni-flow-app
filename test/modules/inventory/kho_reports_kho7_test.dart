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
import 'package:omni_app/modules/inventory/application/inventory_providers.dart';
import 'package:omni_app/modules/inventory/application/kho_catalog_providers.dart';
import 'package:omni_app/modules/inventory/application/kho_providers.dart';
import 'package:omni_app/modules/inventory/application/kho_report_providers.dart';
import 'package:omni_app/modules/inventory/domain/inventory_permissions.dart';
import 'package:omni_app/modules/inventory/domain/kho_report_models.dart';
import 'package:omni_app/modules/inventory/presentation/kho_aged_page.dart';
import 'package:omni_app/modules/inventory/presentation/kho_card_report_page.dart';
import 'package:omni_app/modules/inventory/presentation/kho_flow_page.dart';
import 'package:omni_app/modules/inventory/presentation/kho_nxt_page.dart';
import 'package:omni_app/modules/inventory/presentation/kho_warehouses_page.dart';
import 'package:omni_app/modules/team/team.dart';

/// KHO-7 (artifact kho-nxt · kho-period · kho-nxt-docs · kho-card ·
/// kho-card-pick · kho-card-ledger · kho-aged · kho-flow · kho-warehouses ·
/// kho-wh-edit · kho-wh-more · kho-wh-sellers · kho-confirm-del2): báo cáo kho
/// + Danh sách kho đi qua đúng lớp API của app.
void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));

  late _Server server;
  late KhoApi api;
  late List<PickedBytes> saved;

  setUp(() {
    saved = [];
    server = _Server();
    final dio = Dio(BaseOptions(baseUrl: 'http://api.test'))
      ..httpClientAdapter = server;
    api = KhoApi(ApiClient(dio));
  });

  Widget app(Widget home, {bool cost = true, bool settings = true}) {
    server.noCost = !cost;
    return ProviderScope(
      overrides: [
        khoApiProvider.overrideWithValue(api),
        khoPermsProvider.overrideWithValue(KhoPerms(read: true, cost: cost)),
        inventoryPermsProvider.overrideWithValue(
          const InventoryPerms(read: true),
        ),
        khoTodayProvider.overrideWithValue('2026-12-07'),
        khoSettingsPermProvider.overrideWithValue(settings),
        teamMembersProvider.overrideWith(
          (_) async => const [
            TeamMember(membershipId: 'm-lan', userId: 'u-lan', name: 'Lan'),
            TeamMember(membershipId: 'm-minh', userId: 'u-minh', name: 'Minh'),
          ],
        ),
        bytesFileSaverProvider.overrideWithValue(({
          required String fileName,
          required Uint8List bytes,
        }) async {
          saved.add((name: fileName, bytes: bytes));
          return true;
        }),
      ],
      child: MaterialApp(home: home),
    );
  }

  Future<void> size(WidgetTester t) async {
    t.view.physicalSize = const Size(390, 1800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
  }

  Future<void> tapKey(WidgetTester t, String key) async {
    // Viên lọc cuộn ngang ở khổ 390: kéo vào tầm thấy trước khi chạm.
    await t.ensureVisible(find.byKey(ValueKey(key)));
    await t.pumpAndSettle();
    await t.tap(find.byKey(ValueKey(key)));
    await t.pumpAndSettle();
  }

  group('Kỳ báo cáo + bảng Excel (thuần)', () {
    test('kỳ chọn nhanh: tháng này tới hôm nay, tháng trước, năm', () {
      final p = khoPeriodPresets('2026-12-07');
      expect(p.map((x) => x.label), [
        'Tháng 12/2026',
        'Tháng 11/2026',
        'Năm 2026',
      ]);
      expect(p[0].period, const KhoPeriod('2026-12-01', '2026-12-07'));
      expect(p[1].period, const KhoPeriod('2026-11-01', '2026-11-30'));
      expect(p[2].period, const KhoPeriod('2026-01-01', '2026-12-07'));
      expect(
        khoPeriodShort(
          const KhoPeriod('2026-10-01', '2026-12-07'),
          '2026-12-07',
        ),
        '01/10 – 07/12',
      );
      expect(
        khoPeriodPresets('2027-01-05')[1].period,
        const KhoPeriod('2026-12-01', '2026-12-31'),
      );
    });

    test('NXT: cột như web, loại phiếu thụt lề; thiếu kho.cost không ₫', () {
      final d = KhoNxt.fromJson(_nxt);
      final rows = khoNxtExcelRows(d, money: true);
      expect(rows.first.keys, [
        'Loại hàng',
        'Đơn vị',
        'Tồn đầu kỳ SL',
        'Tồn đầu kỳ ₫',
        'Nhập SL',
        'Nhập ₫',
        'Xuất SL',
        'Xuất ₫',
        'Đánh giá lại ₫',
        'Tồn cuối kỳ SL',
        'Tồn cuối kỳ ₫',
        'Đánh giá lại hàng đã bán ₫',
      ]);
      expect(rows.map((r) => r['Loại hàng']), [
        'Piano Upright cũ',
        '   Nhận lô',
        '   Mua trong nước',
        '   Xuất bán',
        'Phụ kiện',
        '   Nhập hàng mới',
      ]);
      expect(rows.first['Tồn cuối kỳ ₫'], 869223643.0);
      expect(
        khoNxtExcelRows(
          d,
          money: false,
        ).first.keys.where((k) => k.contains('₫')),
        isEmpty,
      );
      expect(d.mix((s) => s.closing), '43 cây · 63 chiếc');
      expect(d.rows.first.typesFor(KhoNxtCol.inbound).map((x) => x.type), [
        'LO',
        'PM',
      ]);
    });

    test('thẻ kho Excel: Tồn đầu kỳ, diễn giải, huỷ đảo dấu', () {
      final c = KhoCard.fromJson(_unitCard);
      final rows = khoCardExcelRows(
        c,
        money: true,
        from: '2026-12-01',
        warehouseName: (id) => {'w1': 'Kho chính'}[id],
      );
      expect(rows.first['Chứng từ'], 'Tồn đầu kỳ');
      expect(rows.first['Ngày'], '01/12/2026');
      expect(rows[1]['Chứng từ'], 'Nhận lô · LO-0063');
      expect(rows[1]['Diễn giải'], 'Lô EP 63');
      expect(rows[1]['Kho'], 'Kho chính');
      expect(rows[1]['Nhập'], 1);
      expect(khoCardInOut(const KhoCardRow(qtyOut: 1, reversal: true)), (
        inbound: -1,
        outbound: 0,
      ));
    });
  });

  group('Nhập–xuất–tồn', () {
    testWidgets('khối tồn cuối, thẻ theo loại, số nhập chạm được', (t) async {
      await size(t);
      await t.pumpWidget(app(const KhoNxtPage()));
      await t.pumpAndSettle();
      expect(server.q('/kho/reports/nxt'), {
        'from': '2026-12-01',
        'to': '2026-12-07',
      });
      expect(find.text('1.242.523.643đ'), findsOneWidget);
      expect(find.text('Tháng 12'), findsOneWidget);
      expect(find.text('Piano Upright cũ'), findsOneWidget);
      expect(find.text('43 cây'), findsOneWidget);
      expect(find.text('869.223.643đ'), findsOneWidget);
      expect(find.text('63 chiếc'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('kho-nxt-pick-k-up-in')),
        findsOneWidget,
      );
      // Phụ kiện không xuất trong kỳ: số 0 không chạm được.
      expect(
        find.byKey(const ValueKey('kho-nxt-pick-k-acc-out')),
        findsNothing,
      );
      await tapKey(t, 'kho-nxt-by-item');
      expect(server.q('/kho/reports/nxt')['group'], 'item');
    });

    testWidgets('thiếu kho.cost: chỉ số lượng', (t) async {
      await size(t);
      await t.pumpWidget(app(const KhoNxtPage(), cost: false));
      await t.pumpAndSettle();
      expect(find.text('1.242.523.643đ'), findsNothing);
      expect(find.text('43 cây · 63 chiếc'), findsOneWidget);
    });

    testWidgets('Kỳ báo cáo: tháng trước gửi đủ tháng', (t) async {
      await size(t);
      await t.pumpWidget(app(const KhoNxtPage()));
      await t.pumpAndSettle();
      await tapKey(t, 'kho-report-period');
      expect(find.text('Tuỳ chọn khoảng ngày'), findsOneWidget);
      expect(
        find.text(
          'Tất cả kho: chuyển kho tự triệt tiêu, không tính nhập / xuất',
        ),
        findsOneWidget,
      );
      await t.tap(find.text('Tháng 11/2026'));
      await t.pumpAndSettle();
      await tapKey(t, 'kho-report-apply');
      expect(server.q('/kho/reports/nxt'), {
        'from': '2026-11-01',
        'to': '2026-11-30',
      });
      expect(find.text('Tháng 11'), findsOneWidget);
    });

    testWidgets('⋯ Xuất Excel', (t) async {
      await size(t);
      await t.pumpWidget(app(const KhoNxtPage()));
      await t.pumpAndSettle();
      await tapKey(t, 'kho-nxt-more');
      await tapKey(t, 'kho-menu-export');
      expect(saved.single.name, 'nhap-xuat-ton-2026-12-01-2026-12-07.xlsx');
      expect(readXlsx(saved.single.bytes).rows.length, 7);
    });

    testWidgets('phiếu của ô: tổng khớp ô, chip loại phiếu, Xem thêm', (
      t,
    ) async {
      await size(t);
      await t.pumpWidget(
        app(
          const KhoNxtDocsPage(
            params: {
              'from': '2026-12-01',
              'to': '2026-12-07',
              'row': 'k-up',
              'label': 'Piano Upright cũ',
              'col': 'in',
            },
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Nhập · Piano Upright cũ'), findsWidgets);
      expect(find.text('415.446.000đ'), findsOneWidget);
      expect(find.text('LO-0043 · Nhận lô · NK43819'), findsOneWidget);
      expect(server.q('/kho/reports/nxt/docs')['row'], 'k-up');
      expect(server.q('/kho/reports/nxt/docs')['col'], 'in');
      await tapKey(t, 'kho-nxt-docs-type-PM');
      expect(server.q('/kho/reports/nxt/docs')['doc_type'], 'PM');
      server.docsMore = true;
      await tapKey(t, 'kho-nxt-docs-type-all');
      await tapKey(t, 'kho-nxt-docs-more');
      expect(server.q('/kho/reports/nxt/docs')['page'], 2);
      expect(find.text('PM-02 · Mua trong nước'), findsOneWidget);
    });
  });

  group('Thẻ kho (báo cáo)', () {
    testWidgets('chưa chọn: hỏi chọn; hàng mới → sổ + Xuất Excel', (t) async {
      await size(t);
      await t.pumpWidget(app(const KhoCardReportPage()));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('kho-card-pick-empty')), findsOneWidget);
      await t.tap(find.text('Chọn hàng'));
      await t.pumpAndSettle();
      expect(find.text('Xem thẻ kho của'), findsOneWidget);
      await t.tap(find.text('Hàng mới'));
      await t.pumpAndSettle();
      await t.tap(find.text('Ghế piano Yamaha · Đen'));
      await t.pumpAndSettle();
      expect(server.q('/kho/reports/card')['item_id'], 'it-ghe');
      expect(server.q('/kho/reports/card')['from'], '2026-12-01');
      expect(find.text('14 chiếc'), findsOneWidget);
      expect(find.text('NK-0052 · Nhập hàng mới'), findsOneWidget);
      await tapKey(t, 'kho-card-more');
      expect(find.text('Đổi hàng'), findsOneWidget);
      await tapKey(t, 'kho-menu-export');
      expect(saved.single.name, 'the-kho-2026-12-01-2026-12-07.xlsx');
      expect(readXlsx(saved.single.bytes).rows[1].first, '01/12/2026');
    });

    testWidgets('mở sẵn một cây (?unit=)', (t) async {
      await size(t);
      await t.pumpWidget(app(const KhoCardReportPage(unitId: 'u1')));
      await t.pumpAndSettle();
      expect(server.q('/kho/reports/card')['unit_id'], 'u1');
      expect(find.text('YAMAHA U1H'), findsOneWidget);
      expect(find.text('1 cây'), findsOneWidget);
      expect(find.text('LO-0063 · Nhận lô'), findsOneWidget);
    });
  });

  group('Tồn lâu', () {
    testWidgets('Kho · Loại: lọc gửi lên API; ⋯ Xuất Excel', (t) async {
      await size(t);
      await t.pumpWidget(app(const KhoAgedPage()));
      await t.pumpAndSettle();
      await tapKey(t, 'kho-aged-scope');
      await tapKey(t, 'kho-report-wh');
      await t.tap(find.text('Kho Q7').last);
      await t.pumpAndSettle();
      await tapKey(t, 'kho-report-apply');
      expect(server.q('/kho/reports/aged'), {'warehouse_id': 'w2'});
      // Lọc gọn (09/12/2026): nút Lọc là icon có chấm, số đọc qua nhãn.
      expect(find.bySemanticsLabel('Kho · Loại, đang lọc 1'), findsOneWidget);
      await tapKey(t, 'kho-aged-more');
      await tapKey(t, 'kho-menu-export');
      expect(saved.single.name, 'ton-lau-2026-12-07.xlsx');
    });
  });

  group('Luồng hàng', () {
    testWidgets('5 bước, trong kỳ, theo lô; Hàng mới đổi phía', (t) async {
      await size(t);
      await t.pumpWidget(app(const KhoFlowPage()));
      await t.pumpAndSettle();
      expect(find.text('Mua hàng'), findsOneWidget);
      expect(find.text('1 lô đang về · 3 cây đã có khách đặt'), findsOneWidget);
      expect(find.text('22 nhận lô · 1 mua trong nước'), findsOneWidget);
      expect(find.text('10 cây'), findsOneWidget);
      expect(
        find.text('2 chờ làm · 9 đang làm · 1 lỗi · 30 xong, sẵn sàng bán'),
        findsOneWidget,
      );
      expect(find.text('còn bán · 3 đã giữ cho đơn'), findsOneWidget);
      expect(find.text('18 cây'), findsWidgets);
      expect(find.text('EP 63'), findsOneWidget);
      await tapKey(t, 'kho-flow-pieces');
      expect(find.text('Tân trang'), findsNothing);
      expect(find.text('2 chiếc'), findsOneWidget);
    });
  });

  group('Danh sách kho', () {
    testWidgets('dòng kho + người bán × kho', (t) async {
      await size(t);
      await t.pumpWidget(app(const KhoWarehousesPage()));
      await t.pumpAndSettle();
      expect(find.text('985.700.000đ'), findsOneWidget);
      expect(
        find.text('48 cây · 41 chiếc · 12 Nguyễn Văn Linh'),
        findsOneWidget,
      );
      expect(find.text('Mặc định'), findsOneWidget);
      expect(find.text('Đang dùng'), findsOneWidget);
      expect(find.text('Ngừng dùng'), findsOneWidget);
      expect(find.text('Kho chính, Kho Q7'), findsOneWidget);
      expect(find.text('Mọi kho'), findsOneWidget);
    });

    testWidgets('Thêm kho: 422 tên trùng dưới ô, rồi lưu được', (t) async {
      await size(t);
      await t.pumpWidget(app(const KhoWarehousesPage()));
      await t.pumpAndSettle();
      await tapKey(t, 'kho-wh-add');
      await t.enterText(find.byKey(const ValueKey('kho-wh-name')), 'Kho chính');
      await t.pump();
      await tapKey(t, 'kho-wh-save');
      expect(find.text('Đã có kho tên này.'), findsOneWidget);
      expect(server.idempotency.last, isNotEmpty);
      await t.enterText(
        find.byKey(const ValueKey('kho-wh-name')),
        'Kho Thủ Đức',
      );
      await t.pump();
      await tapKey(t, 'kho-wh-save');
      expect(server.bodies.last, {
        'name': 'Kho Thủ Đức',
        'addr': null,
        'warehouse_type': 'physical',
      });
      expect(find.text('Kho Thủ Đức'), findsOneWidget);
    });

    testWidgets('kho còn hàng: không xoá; kho trống: xoá có hỏi lại', (
      t,
    ) async {
      await size(t);
      await t.pumpWidget(app(const KhoWarehousesPage()));
      await t.pumpAndSettle();
      await tapKey(t, 'kho-wh-w2');
      expect(find.text('chỉ kho trống'), findsOneWidget);
      expect(
        find.text('Chuyển hết hàng sang kho khác trước khi ngừng dùng'),
        findsOneWidget,
      );
      await tapKey(t, 'kho-wh-more-delete');
      expect(find.textContaining('Xoá kho Kho Q7'), findsNothing);
      await t.tapAt(const Offset(195, 20));
      await t.pumpAndSettle();
      await tapKey(t, 'kho-wh-w3');
      await tapKey(t, 'kho-wh-more-delete');
      expect(find.text('Xoá kho Kho Bình Dương?'), findsOneWidget);
      expect(find.text('Kho trống, đang ngừng dùng.'), findsOneWidget);
      await t.tap(find.text('Xoá kho').last);
      await t.pumpAndSettle();
      expect(server.paths, contains('DELETE /kho/warehouses/w3'));
      expect(find.text('Kho Bình Dương'), findsNothing);
    });

    testWidgets('người bán × kho: tích kho rồi Lưu gửi cả bảng', (t) async {
      await size(t);
      await t.pumpWidget(app(const KhoWarehousesPage()));
      await t.pumpAndSettle();
      await tapKey(t, 'kho-wh-seller-m-minh');
      expect(find.text('Minh bán ở kho nào'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('kho-wh-pick-w2')));
      await t.pump();
      await tapKey(t, 'kho-wh-sellers-save');
      expect(server.bodies.last, {
        'seller_warehouses': {
          'm-lan': ['w1', 'w2'],
          'm-minh': ['w2'],
        },
      });
    });

    testWidgets('không kho.settings: không Thêm kho, không thao tác', (
      t,
    ) async {
      await size(t);
      await t.pumpWidget(app(const KhoWarehousesPage(), settings: false));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('kho-wh-add')), findsNothing);
      expect(find.text('Mọi kho'), findsNothing);
      await t.tap(find.byKey(const ValueKey('kho-wh-w2')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('kho-wh-more-edit')), findsNothing);
      expect(server.paths, isNot(contains('GET /kho/settings')));
    });
  });
}

Map<String, dynamic> _qv(int q, int v) => {'qty': q, 'value': v};

final _nxt = {
  'from': '2026-12-01',
  'to': '2026-12-07',
  'group': 'kind',
  'transfers_netted': true,
  'rows': [
    {
      'key': 'k-up',
      'tracking': 'unit',
      'label': 'Piano Upright cũ',
      'opening': _qv(38, 780000000),
      'in': _qv(23, 415446000),
      'out': _qv(18, 326222357),
      'revalue': {'value': 0},
      'closing': _qv(43, 869223643),
      'docs': [
        {
          'type': 'LO',
          'label': 'Nhận lô',
          'in': _qv(22, 392646000),
          'out': _qv(0, 0),
        },
        {
          'type': 'PM',
          'label': 'Mua trong nước',
          'in': _qv(1, 22800000),
          'out': _qv(0, 0),
        },
        {
          'type': 'XK',
          'label': 'Xuất bán',
          'in': _qv(0, 0),
          'out': _qv(18, 326222357),
        },
      ],
    },
    {
      'key': 'k-acc',
      'tracking': 'qty',
      'label': 'Phụ kiện',
      'opening': _qv(55, 160000000),
      'in': _qv(8, 26400000),
      'out': _qv(0, 0),
      'closing': _qv(63, 186400000),
      'docs': [
        {
          'type': 'NK',
          'label': 'Nhập hàng mới',
          'in': _qv(8, 26400000),
          'out': _qv(0, 0),
        },
      ],
    },
  ],
  'totals': {
    'unit': {'opening': 38, 'in': 23, 'out': 18, 'closing': 43},
    'qty': {'opening': 55, 'in': 8, 'out': 0, 'closing': 63},
    'value': {
      'opening': 940000000,
      'in': 441846000,
      'out': 326222357,
      'revalue': 0,
      'closing': 1242523643,
      'revalue_on_sold': 0,
    },
  },
};

Map<String, dynamic> _doc(
  String id,
  String code,
  String type,
  String label,
  int qty,
  int value, {
  String? lot,
}) => {
  'doc_id': id,
  'code': code,
  'type': type,
  'type_label': label,
  'date': '2026-12-06',
  'note': {'lot_id': ?lot, 'lot_code': ?lot},
  'qty': qty,
  'value': value,
};

final _flow = {
  'from': '2026-12-01',
  'to': '2026-12-07',
  'unit': {
    'opening': _qv(38, 780000000),
    'closing': _qv(43, 869223643),
    'in': [
      {'type': 'LO', 'label': 'Nhận lô', 'qty': 22, 'value': 392646000},
      {'type': 'PM', 'label': 'Mua trong nước', 'qty': 1, 'value': 22800000},
    ],
    'out': [
      {'type': 'XK', 'label': 'Xuất bán', 'qty': 18, 'value': 326222357},
    ],
  },
  'qty': {
    'opening': _qv(55, 160000000),
    'closing': _qv(63, 186400000),
    'in': [
      {'type': 'NK', 'label': 'Nhập hàng mới', 'qty': 8, 'value': 26400000},
    ],
    'out': [],
  },
  'incoming': {
    'units': 24,
    'pre': 3,
    'news': 2,
    'lots': [
      {'id': 'l64', 'code': 'EP 64', 'units': 24, 'pre': 3, 'news': 2},
    ],
  },
  'lots': [
    {
      'id': 'l63',
      'code': 'EP 63',
      'status': 'received',
      'received_at': '2026-12-06',
      'units': 24,
      'in_stock': 21,
      'held': 3,
      'delivered': 0,
    },
  ],
};

final _unitCard = {
  'subject': {'type': 'unit', 'id': 'u1', 'label': 'YAMAHA U1H'},
  'from': '2026-12-01',
  'to': '2026-12-07',
  'opening': _qv(0, 0),
  'rows': [
    {
      'date': '2026-12-02',
      'doc_type': 'LO',
      'doc_label': 'Nhận lô',
      'doc_code': 'LO-0063',
      'kind': 'in',
      'warehouse_id': 'w1',
      'qty_in': 1,
      'qty_out': 0,
      'value': 24300000,
      'balance': _qv(1, 24300000),
      'note': {'lot_id': 'l63', 'lot_code': 'EP 63'},
    },
  ],
  'totals': {'in': _qv(1, 24300000), 'out': _qv(0, 0)},
  'closing': _qv(1, 24300000),
};

final _itemCard = {
  'subject': {'type': 'item', 'id': 'it-ghe', 'label': 'Ghế piano Yamaha'},
  'from': '2026-12-01',
  'to': '2026-12-07',
  'opening': _qv(6, 3900000),
  'rows': [
    {
      'date': '2026-12-04',
      'doc_type': 'NK',
      'doc_label': 'Nhập hàng mới',
      'doc_code': 'NK-0052',
      'kind': 'in',
      'warehouse_id': 'w1',
      'qty_in': 10,
      'qty_out': 0,
      'value': 6500000,
      'balance': _qv(16, 10400000),
    },
    {
      'date': '2026-12-05',
      'doc_type': 'XK',
      'doc_label': 'Xuất bán',
      'doc_code': 'XK-0204',
      'kind': 'out',
      'warehouse_id': 'w1',
      'qty_in': 0,
      'qty_out': 2,
      'value': -1300000,
      'balance': _qv(14, 9100000),
    },
  ],
  'totals': {'in': _qv(10, 6500000), 'out': _qv(2, 1300000)},
  'closing': _qv(14, 9100000),
};

Map<String, dynamic> _aged() => {
  'as_of': '2026-12-07',
  'kinds': [],
  'totals': {
    'qty': 10,
    'counts': [5, 3, 1, 1, 0],
    'over': _qv(1, 17493000),
    'avg_days': 74,
  },
  'units': [
    {
      'id': 'u1',
      'serial': '4410023',
      'kind_id': 'k-up',
      'brand': 'YAMAHA',
      'model': 'U1H',
      'cost': 17493000,
      'days': 193,
      'aged_days': 180,
      'over_days': 13,
      'sale': 'reserved',
    },
  ],
  'units_total': 1,
};

/// Bỏ khoá giá trị như API khi thiếu `kho.cost`.
Object? _noCost(Object? v) {
  if (v is Map) {
    return {
      for (final e in v.entries)
        if (!const {'value', 'values', 'cost'}.contains(e.key))
          e.key: _noCost(e.value),
    };
  }
  if (v is List) return [for (final x in v) _noCost(x)];
  return v;
}

class _Err {
  const _Err(this.field, this.message);
  final String field;
  final String message;
}

class _Server implements HttpClientAdapter {
  final paths = <String>[];
  final queries = <String, Map<String, dynamic>>{};
  final bodies = <Map<String, Object?>>[];
  final idempotency = <String>[];
  bool noCost = false;
  bool docsMore = false;

  final warehouses = <Map<String, Object?>>[
    {
      'id': 'w1',
      'name': 'Kho chính',
      'addr': '12 Nguyễn Văn Linh',
      'is_default': true,
      'off': false,
    },
    {
      'id': 'w2',
      'name': 'Kho Q7',
      'addr': 'Phú Mỹ Hưng',
      'is_default': false,
      'off': false,
    },
    {'id': 'w3', 'name': 'Kho Bình Dương', 'is_default': false, 'off': true},
  ];

  Map<String, dynamic> q(String path) => queries[path] ?? const {};

  Object? _handle(String m, String path, Map<String, Object?> body) {
    switch ((m, path)) {
      case ('GET', '/kho/meta'):
        return {
          'warehouses': warehouses,
          'multi_warehouse': true,
          'kinds': [
            {'id': 'k-up', 'name': 'Piano Upright cũ', 'tracking': 'unit'},
            {'id': 'k-acc', 'name': 'Phụ kiện', 'tracking': 'qty'},
          ],
          'doc_types': [],
        };
      case ('GET', '/kho/kinds'):
        return [];
      case ('GET', '/kho/reports/nxt'):
        return _nxt;
      case ('GET', '/kho/reports/flow'):
        return _flow;
      case ('GET', '/kho/reports/aged'):
        return _aged();
      case ('GET', '/kho/reports/card'):
        return q(path)['item_id'] == 'it-ghe' ? _itemCard : _unitCard;
      case ('GET', '/kho/units/work-summary'):
        return {'none': 18, 'todo': 2, 'doing': 9, 'done': 12, 'issue': 1};
      case ('GET', '/kho/units/summary'):
        return {
          'tabs': {'all': 43, 'available': 40, 'reserved': 3},
          'items': {'qty': 63, 'held': 2, 'available': 61},
        };
      case ('GET', '/kho/units'):
        return [];
      case ('GET', '/kho/units/u1'):
        return {
          'id': 'u1',
          'serial': '4410023',
          'kind_id': 'k-up',
          'brand': 'YAMAHA',
          'model': 'U1H',
          'warehouse_id': 'w1',
          'sale': 'reserved',
          'work': [],
          'ledger': [],
        };
      case ('GET', '/kho/items'):
        return [
          {
            'id': 'it-ghe',
            'code': 'GPY-01',
            'brand': 'Ghế piano Yamaha',
            'model': '',
            'color': 'Đen',
            'qty': 14,
            'held': 2,
          },
        ];
      case ('GET', '/kho/items/it-ghe'):
        return {
          'id': 'it-ghe',
          'code': 'GPY-01',
          'brand': 'Ghế piano Yamaha',
          'model': '',
          'color': 'Đen',
          'qty': 14,
          'ledger': [],
        };
      case ('GET', '/kho/warehouses'):
        return warehouses;
      case ('POST', '/kho/warehouses'):
        if (body['name'] == 'Kho chính') {
          return const _Err('name', 'Đã có kho tên này.');
        }
        final w = {
          'id': 'w9',
          'name': body['name'],
          'addr': body['addr'],
          'is_default': false,
          'off': false,
        };
        warehouses.add(w);
        return w;
      case ('DELETE', '/kho/warehouses/w3'):
        warehouses.removeWhere((w) => w['id'] == 'w3');
        return {'deleted': true};
      case ('GET', '/kho/stats'):
        return {
          'warehouses': {
            'w1': {'units': 48, 'items': 41, 'value': 985700000},
            'w2': {'units': 16, 'items': 22, 'value': 256823643},
          },
          'kinds': {},
          'models': {},
        };
      case ('GET', '/kho/settings'):
        return {
          'prefixes': {},
          'seller_warehouses': {
            'm-lan': ['w1', 'w2'],
          },
        };
      case ('PUT', '/kho/settings'):
        return {'prefixes': {}, 'seller_warehouses': body['seller_warehouses']};
    }
    throw StateError('Chưa giả lập: $m $path');
  }

  ResponseBody _json(Object body, [int status = 200]) =>
      ResponseBody.fromString(
        jsonEncode(body),
        status,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );

  ResponseBody _docs(Map<String, dynamic> query) {
    final page = query['page'] as int? ?? 1;
    final type = query['doc_type'];
    final all = [
      _doc('lo43', 'LO-0043', 'LO', 'Nhận lô', 22, 392646000, lot: 'NK43819'),
      _doc('pm118', 'PM-0118', 'PM', 'Mua trong nước', 1, 22800000),
    ].where((d) => type == null || d['type'] == type).toList();
    return _json({
      'success': true,
      'data': page == 1
          ? all
          : [_doc('pm$page', 'PM-0$page', 'PM', 'Mua trong nước', 1, 1)],
      'meta': {
        'total': docsMore ? 60 : all.length,
        'page': page,
        'per_page': 50,
        'sum': {'qty': 23, 'value': 415446000},
      },
    });
  }

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.path.replaceFirst('/api/v1', '');
    paths.add('${options.method} $path');
    queries[path] = {...options.queryParameters};
    var body = const <String, Object?>{};
    if (options.method != 'GET') {
      idempotency.add('${options.headers['Idempotency-Key'] ?? ''}');
      if (options.data is Map) {
        body = Map<String, Object?>.from(options.data as Map);
      }
      bodies.add(body);
    }
    if (path == '/kho/reports/nxt/docs') {
      return _docs(options.queryParameters);
    }
    final out = _handle(options.method, path, body);
    if (out is _Err) {
      return _json({
        'success': false,
        'message': out.message,
        'errors': {
          out.field: [out.message],
        },
      }, 422);
    }
    return _json({'success': true, 'data': noCost ? _noCost(out) : out});
  }

  @override
  void close({bool force = false}) {}
}
