import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:omni_app/core/files/file_io.dart';
import 'package:omni_app/core/net/idempotency.dart';
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/design/print/print_paper.dart';
import 'package:omni_app/modules/inventory/application/inventory_providers.dart';
import 'package:omni_app/modules/inventory/application/kho_inbound_providers.dart';
import 'package:omni_app/modules/inventory/application/kho_providers.dart';
import 'package:omni_app/modules/inventory/domain/order_draft.dart';
import 'package:omni_app/modules/inventory/domain/sell_item.dart';
import 'package:omni_app/modules/inventory/presentation/kho_in_page.dart';
import 'package:omni_app/modules/inventory/presentation/kho_purchase_forms.dart';
import 'package:omni_app/modules/inventory/presentation/kho_purchases_page.dart';
import 'package:omni_app/modules/inventory/presentation/kho_stock_import_page.dart';
import 'package:omni_app/modules/inventory/presentation/kho_stock_page.dart';
import 'package:omni_app/modules/inventory/presentation/print/kho_purchase_pdf.dart';
import 'package:omni_app/security/permissions/access_policy.dart';
import 'package:omni_app/security/session/session.dart';
import 'package:omni_app/security/session/session_controller.dart';
import 'package:pdf/widgets.dart' as pw;

/// KHO-4 — Nhập hàng (artifact `kho/kho.src.html` khối kho-in, kho-manual,
/// kho-purchases, kho-purchase-new/-dom, kho-purchase, kho-purchase-pay,
/// kho-purchase-paper, kho-tradein, kho-import*, kho-confirm-del2).
void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));

  // ------------------------------------------------------------ phép tính

  group('phiếu mua (web PurchaseDialog)', () {
    const line = KhoPurchaseDraftLine(
      brand: 'YAMAHA',
      model: 'UX3',
      serial: '4870215',
      price: 22000000,
    );

    test('thu mua: người bán, trả ngay + tài khoản, loại mặc định', () {
      final b = khoPurchaseBody(
        buyback: true,
        date: '2026-12-07',
        lines: const [line],
        defaultKind: 'k-up',
        seller: const KhoSeller(name: ' Nguyễn Văn Hùng ', idNo: '0790'),
        fee: 800000,
        payNow: 10000000,
        method: 'cash',
        accountId: 'ma-cash',
      );
      expect(b['source'], 'buyback');
      expect(b['supplier_id'], isNull);
      expect((b['seller'] as Map)['name'], 'Nguyễn Văn Hùng');
      expect((b['seller'] as Map)['id_place'], isNull);
      expect(b['invoice_no'], isNull);
      expect((b['lines'] as List).single, {
        'kind_id': 'k-up',
        'brand': 'YAMAHA',
        'model': 'UX3',
        'serial': '4870215',
        'price': 22000000,
      });
      expect(b['pays'], [
        {
          'date': '2026-12-07',
          'amount': 10000000,
          'method': 'cash',
          'account_id': 'ma-cash',
        },
      ]);
      expect(b.containsKey('order_id'), isFalse);
    });

    test('NCC: số hoá đơn, không trả ngay → không khoản trả', () {
      final b = khoPurchaseBody(
        buyback: false,
        date: '2026-12-07',
        lines: const [line],
        defaultKind: 'k-up',
        supplierId: 'sp-sg',
        invoiceNo: ' 0004512 ',
      );
      expect(b['seller'], isNull);
      expect(b['supplier_id'], 'sp-sg');
      expect(b['invoice_no'], '0004512');
      expect(b['pays'], isEmpty);
    });

    test('thu cũ đổi mới: tiền hàng (không gồm phí) trừ vào đơn', () {
      final b = khoPurchaseBody(
        buyback: true,
        date: '2026-12-07',
        lines: const [line],
        defaultKind: 'k-up',
        seller: const KhoSeller(name: 'Phạm Minh Đức'),
        fee: 500000,
        payNow: 999,
        orderId: 'dh-143',
      );
      expect(b['order_id'], 'dh-143');
      expect(b['pays'], [
        {'date': '2026-12-07', 'amount': 22000000, 'method': 'order'},
      ]);
    });

    test('cảnh báo tiền mặt chỉ thu mua, từ 5.000.000đ', () {
      expect(
        khoCashOver(buyback: true, method: 'cash', amount: 5000000),
        isTrue,
      );
      expect(
        khoCashOver(buyback: true, method: 'cash', amount: 4999999),
        isFalse,
      );
      expect(
        khoCashOver(buyback: false, method: 'cash', amount: 9000000),
        isFalse,
      );
      expect(
        khoCashOver(buyback: true, method: 'bank', amount: 9000000),
        isFalse,
      );
    });

    test('QR căn cước → số, họ tên, địa chỉ, ngày cấp', () {
      final s = khoParseCccdQr(
        '079088001234|273456789|Nguyễn Văn Hùng|01011988|Nam|25 Lê Văn Sỹ, '
        'Q3, TP.HCM|12032021',
        base: const KhoSeller(phone: '0912334556', idPlace: 'Cục CS QLHC'),
      )!;
      expect(s.idNo, '079088001234');
      expect(s.name, 'Nguyễn Văn Hùng');
      expect(s.addr, '25 Lê Văn Sỹ, Q3, TP.HCM');
      expect(s.idDate, '2021-03-12');
      expect(s.phone, '0912334556');
      expect(s.idLine, '079088001234 · cấp 12/03/2021 · Cục CS QLHC');
      expect(khoParseCccdQr('4870215'), isNull);
    });

    test('phiếu mua từ API: tổng, còn nợ, cảnh báo, bên bán', () {
      final p = KhoPurchase.fromJson(_pm118);
      expect(p.buyback, isTrue);
      expect(p.sellerName, 'Nguyễn Văn Hùng');
      expect(p.totals!.due, 12800000);
      expect(p.pays!.single.methodLabel, 'Chuyển khoản');
      expect(p.lines.single.sale, 'available');
      final noCost = KhoPurchase.fromJson({
        ..._pm118,
        'totals': null,
        'meta': {'source': 'domestic', 'supplier_name': 'Nhạc cụ Sài Gòn'},
      });
      expect(noCost.totals, isNull);
      expect(noCost.pays, isNull);
      expect(noCost.sellerName, 'Nhạc cụ Sài Gòn');
    });
  });

  group('sổ Nhập kho', () {
    test('nguồn theo loại + meta.source; giá trị như web docValue', () {
      final docs = [for (final d in _docs) KhoInDoc.fromJson(d)];
      expect(docs.map((d) => d.source), [
        KhoInSource.lot,
        KhoInSource.buyback,
        KhoInSource.newGoods,
        KhoInSource.manual,
      ]);
      expect(docs[0].units, 2);
      expect(docs[0].value, 25000000);
      // Hàng mới: số lượng × đơn giá (giá nhập, không có thì giá vốn).
      expect(docs[2].qty, 10);
      expect(docs[2].value, 6500000);
      expect(
        KhoInDoc.fromJson({
          ..._docs[3],
          'lines': [
            {'name': 'YAMAHA U2H'},
          ],
        }).value,
        isNull,
      );
    });

    test('lọc PM theo nguồn ở máy chủ (source, API #278); tháng; tuần', () {
      const q = KhoInQuery(source: KhoInSource.domestic);
      expect(q.type, 'PM');
      expect(q.params['source'], 'domestic');
      expect(
        const KhoInQuery(source: KhoInSource.buyback).params['source'],
        'buyback',
      );
      expect(const KhoInQuery(source: KhoInSource.lot).params['source'], null);
      expect(const KhoInQuery().type, 'LO,PM,NL,NK,TH');
      expect(const KhoInQuery().params['source'], isNull);
      expect(khoMonthRange('2026-12-07'), (
        from: '2026-12-01',
        to: '2026-12-31',
      ));
      expect(khoShiftMonth('2026-01-15', -1), '2025-12-01');
      final g = khoInWeekGroups([
        for (final d in _docs) KhoInDoc.fromJson(d),
      ], '2026-12-07');
      // 07/12/2026 là thứ Hai: 04–06/12 thuộc tuần trước, 28/11 tuần 23–29/11.
      expect(g.map((x) => (x.label, x.docs.length)), [
        ('Tuần trước', 3),
        ('Tuần 23/11 – 29/11', 1),
      ]);
    });
  });

  group('nhập tồn từ Excel (web stock-import*.ts)', () {
    final cols = [
      for (final c in _templateJson['columns'] as List)
        KhoImportColumn.fromJson(c as Map<String, dynamic>),
    ];

    test('tìm tiêu đề theo nhãn / tên khác, bỏ dòng trống, tiền thành số', () {
      final table = <List<Object?>>[
        ['Tồn kho 12/2026'],
        ['Loại hàng*', 'Hãng', 'Ma model', 'Số serial', 'Giá vốn'],
        ['Piano Upright cũ', 'Yamaha', 'U3H', '5310288', '26.800.000'],
        [null, null, null, null, null],
        ['Phụ kiện', 'Yamaha', 'GPY-01', null, 650000],
      ];
      final m = khoMatchColumns(table, cols);
      expect(m.headerIndex, 1);
      expect(m.missing, isEmpty);
      final rows = khoRowsFromTable(table, m);
      expect(rows.map((r) => r['line']), [3, 5]);
      expect(rows.first['cost'], 26800000);
      expect(rows.first['serial'], '5310288');
      expect(rows.last['serial'], isNull);
    });

    test('thiếu cột bắt buộc → báo cột thiếu; không thấy tiêu đề', () {
      final m = khoMatchColumns([
        ['Hãng', 'Model', 'Serial'],
      ], cols);
      expect(m.headerIndex, 0);
      expect(m.missing.map((c) => c.label), ['Loại hàng']);
      expect(
        khoMatchColumns([
          ['a', 'b'],
        ], cols).headerIndex,
        isNull,
      );
    });

    test('kiểm tại máy + máy chủ: thiếu cột, trùng dòng, đã có trong kho', () {
      final rows = <KhoImportRow>[
        {'line': 2, 'kind': 'Piano', 'model': 'U3H', 'serial': '531 0288'},
        {'line': 3, 'kind': 'Piano', 'model': null, 'serial': 'K1'},
        {'line': 4, 'kind': 'Piano', 'model': 'U3H', 'serial': '5310288'},
        {'line': 5, 'kind': 'Piano', 'model': 'U1H', 'serial': '4410023'},
        {'line': 6},
      ];
      final local = khoLocalIssues(rows, cols);
      expect(local[3], isA<KhoRowMissing>());
      expect((local[3]! as KhoRowMissing).fields, ['Model']);
      expect((local[4]! as KhoRowDupFile).line, 2);
      expect(khoRowsToVerify(rows, local).map((r) => r['line']), [2, 5]);
      final check = khoCheckGrid(rows, cols, {
        5: (
          status: 'skip_serial_exists',
          message: null,
          sig: khoRowSig(rows[3]),
        ),
        // Dòng đã sửa sau lượt kiểm → kết quả cũ không dùng.
        2: (status: 'error', message: 'x', sig: 'cũ'),
      });
      expect(check.valid.map((r) => r['line']), [2]);
      expect(check.issues[5], isA<KhoRowExists>());
      expect(check.skipped, 3);
      expect(khoRowIssueText(check.issues[5]!), 'Đã có trong kho');
      expect(khoRowIssueText(local[4]!, (l) => l - 1), 'Trùng dòng 1');
    });

    test('dán theo ô từ cột chọn, tràn thêm dòng', () {
      final r = khoPasteCells(
        [
          {'line': 2, 'kind': 'Piano'},
        ],
        [
          ['Yamaha', 'U1H', '4410023'],
          ['Kawai', 'K-300', 'K129'],
        ],
        0,
        1,
      );
      expect(r.added, 1);
      expect(r.rows.first, {
        'line': 2,
        'kind': 'Piano',
        'brand': 'Yamaha',
        'model': 'U1H',
        'serial': '4410023',
      });
      expect(r.rows.last['line'], 3);
      expect(khoLooksTabular('a\tb'), isTrue);
      expect(khoLooksTabular('abc\n'), isFalse);
    });

    test('số sẽ nhập theo lựa chọn tạo Loại / Kho mới', () {
      final p = KhoImportPreview.fromJson(_previewJson());
      var c = KhoCreateChoices.of(p);
      var t = khoImportTally(p, c);
      expect((t.ready, t.units, t.itemQty, t.docs), (3, 2, 4, 2));
      expect((t.errors, t.skipped, t.dropped, t.notImported), (1, 1, 0, 2));
      expect(t.cost, 26800000 + 9000000 + 4 * 650000);
      expect(c.bodies(p), {
        'create_kinds': [
          {'name': 'Đàn organ', 'tracking': 'unit'},
        ],
        'create_warehouses': ['Kho Thủ Đức'],
      });
      c = KhoCreateChoices.of(
        p,
        userKinds: {'Đàn organ': (create: false, tracking: null)},
      );
      t = khoImportTally(p, c);
      expect((t.ready, t.dropped), (2, 1));
      expect(khoPreviewRowReason(p.rows[3], c).text, 'Chưa chọn tạo mới');
      // Không có quyền cài đặt Kho: không tạo gì, dòng dùng mục mới không nhập.
      final locked = KhoImportPreview.fromJson({
        ..._previewJson(),
        'can': {'settings': false, 'cost': false},
      });
      final lc = KhoCreateChoices.of(locked);
      expect(lc.bodies(locked), {
        'create_kinds': const <Object>[],
        'create_warehouses': const <Object>[],
      });
      expect(khoImportTally(locked, lc).cost, isNull);
    });

    test('tệp mẫu: tiêu đề có * ở cột bắt buộc + hai dòng ví dụ', () {
      final t = KhoImportTemplate.fromJson(_templateJson);
      final table = t.table();
      expect(table.first.take(3), ['Loại hàng*', 'Hãng', 'Model*']);
      expect(table, hasLength(3));
      expect(table[1][2], 'MD-01');
      final rows = khoNotImportedRows(
        [(line: 4, model: 'U1H', serial: '4410023', message: 'Đã có')],
        {
          4: {'line': 4, 'kind': 'Piano', 'model': 'U1H'},
        },
        t.columns,
      );
      expect(rows.single['Dòng'], 4);
      expect(rows.single['Loại hàng'], 'Piano');
      expect(rows.single['Lý do'], 'Đã có');
    });
  });

  test('giấy mua bán: PDF dựng được có phông tiếng Việt', () async {
    pw.Font font(String f) => pw.Font.ttf(
      ByteData.sublistView(File('assets/fonts/$f').readAsBytesSync()),
    );
    final bytes = await buildKhoPurchasePaperPdf(
      KhoPurchase.fromJson(_pm118),
      buyer: (
        name: 'Viomni Piano',
        address: '12 Nguyễn Văn Linh, Q7',
        phone: '',
      ),
      fonts: PrintFonts(
        base: font('BeVietnamPro-Regular.ttf'),
        bold: font('BeVietnamPro-SemiBold.ttf'),
      ),
      compress: false,
    );
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
  });

  test(
    'Thêm hàng vào đơn: gửi Idempotency-Key, giữ khoá khi mất mạng',
    () async {
      final seen = <String?>[];
      var fail = true;
      final dio = Dio(BaseOptions(baseUrl: 'http://api.test'))
        ..httpClientAdapter = _Fn((o) {
          seen.add(o.headers[idempotencyHeader] as String?);
          if (fail) {
            fail = false;
            throw DioException.connectionError(
              requestOptions: o,
              reason: 'mất mạng',
            );
          }
          return (
            200,
            {
              'success': true,
              'data': {'id': 'o1', 'code': 'DH-2026-0150'},
            },
          );
        });
      final api = InventoryApi(ApiClient(dio), IdempotencyKeys());
      final body = appendOrderBody(
        customerId: 'c1',
        orderId: 'o1',
        lines: [DraftLine.unit('u1').copyWith(unitPrice: () => 1)],
      );
      await expectLater(api.addToOrder(body), throwsA(anything));
      expect(await api.addToOrder(body), isEmpty);
      expect(seen, hasLength(2));
      expect(seen.first, matches(RegExp(r'^[0-9a-f-]{36}$')));
      // Lượt trước chưa có câu trả lời → bấm lại dùng chung khoá.
      expect(seen.last, seen.first);
    },
  );

  // ------------------------------------------------------------ màn

  group('Nhập kho (kho-in)', () {
    testWidgets('khối tổng từ /kho/docs/summary, chứng từ theo tuần', (
      t,
    ) async {
      final server = await _pump(t, home: const KhoInPage());
      expect(find.text('412.300.000đ'), findsOneWidget);
      expect(find.text('9 lần nhập'), findsOneWidget);
      expect(find.text('27 cây'), findsOneWidget);
      expect(find.text('18 chiếc'), findsOneWidget);
      expect(find.text('TUẦN TRƯỚC'), findsOneWidget);
      expect(find.text('LO-0043 · Nhận lô NK43819'), findsOneWidget);
      final q = server.gets.where((g) => g.$1 == '/kho/docs').last.$2;
      expect(q['type'], 'LO,PM,NL,NK,TH');
      expect((q['from'], q['to']), ('2026-12-01', '2026-12-31'));
      final s = server.gets.where((g) => g.$1 == '/kho/docs/summary').last;
      expect(s.$2['status'], 'posted');
    });

    testWidgets(
      'lọc Thu mua: gửi source lên cả sổ lẫn tổng, tổng của máy chủ',
      (t) async {
        final server = await _pump(t, home: const KhoInPage());
        await t.tap(find.byKey(const ValueKey('kho-in-source')));
        await t.pumpAndSettle();
        // Sheet nằm trên sổ (sổ cũng có một phiếu thu mua).
        await t.tap(find.text('Thu mua của khách').last);
        await t.pumpAndSettle();
        final q = server.gets.where((g) => g.$1 == '/kho/docs').last.$2;
        expect((q['type'], q['source']), ('PM', 'buyback'));
        final s = server.gets.where((g) => g.$1 == '/kho/docs/summary').last.$2;
        expect((s['type'], s['source']), ('PM', 'buyback'));
        // Không cộng lại trên máy: khối tổng vẫn là số của /kho/docs/summary.
        expect(find.text('412.300.000đ'), findsOneWidget);
        expect(find.text('9 lần nhập'), findsOneWidget);
      },
    );

    testWidgets('kỳ ở đầu thẻ tổng: ‹ lùi tháng, › khoá ở tháng này', (
      t,
    ) async {
      final server = await _pump(t, home: const KhoInPage());
      // Lọc gọn (09/12/2026): không còn hàng chip Tháng 12 / Tháng 11.
      expect(find.text('Tháng 12/2026'), findsOneWidget);
      expect(find.text('Tháng 11'), findsNothing);
      await t.tap(find.byKey(const ValueKey('kho-in-next')));
      await t.pumpAndSettle();
      var q = server.gets.where((g) => g.$1 == '/kho/docs').last.$2;
      expect((q['from'], q['to']), ('2026-12-01', '2026-12-31'));
      await t.tap(find.byKey(const ValueKey('kho-in-prev')));
      await t.pumpAndSettle();
      expect(find.text('Tháng 11/2026'), findsOneWidget);
      q = server.gets.where((g) => g.$1 == '/kho/docs').last.$2;
      expect((q['from'], q['to']), ('2026-11-01', '2026-11-30'));
      final s = server.gets.where((g) => g.$1 == '/kho/docs/summary').last.$2;
      expect((s['from'], s['to']), ('2026-11-01', '2026-11-30'));
    });

    testWidgets('Nhập hàng: chỉ kho.adjust → chỉ Nhập lẻ 1 cây', (t) async {
      await _pump(
        t,
        home: const KhoInPage(),
        perms: const {'kho.read', 'kho.adjust'},
      );
      await t.tap(find.byKey(const ValueKey('kho-in-add')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('kho-menu-manual')), findsOneWidget);
      expect(find.byKey(const ValueKey('kho-menu-domestic')), findsNothing);
      expect(find.byKey(const ValueKey('kho-menu-lot')), findsNothing);
    });

    testWidgets('chỉ đọc: không có khay Nhập hàng', (t) async {
      await _pump(t, home: const KhoInPage(), perms: const {'kho.read'});
      expect(find.byKey(const ValueKey('kho-in-add')), findsNothing);
      // Không kho.cost: khối tổng không có tiền.
      expect(find.text('412.300.000đ'), findsNothing);
    });
  });

  group('Mua trong nước (kho-purchases, kho-purchase)', () {
    testWidgets('danh sách: còn phải trả trên mọi phiếu, nhãn trạng thái', (
      t,
    ) async {
      await _pump(t, home: const KhoPurchasesPage());
      expect(find.byKey(const ValueKey('kho-pm-hero')), findsOneWidget);
      expect(find.text('12.800.000đ'), findsWidgets);
      expect(find.text('Chưa trả hết'), findsOneWidget);
      expect(find.text('Tiền mặt ≥ 5.000.000đ'), findsOneWidget);
      expect(find.text('THÁNG 12'), findsOneWidget);
      expect(find.text('THÁNG 11'), findsOneWidget);
    });

    testWidgets('chi tiết: Ghi trả, ⋯ Giấy mua bán + Huỷ phiếu (ghi lý do)', (
      t,
    ) async {
      final server = await _pump(
        t,
        home: _open(const KhoPurchasePage(purchaseId: 'pm-118')),
      );
      await t.tap(find.text('Mở'));
      await t.pumpAndSettle();
      expect(find.text('Ghi trả tiền · 12.800.000đ'), findsOneWidget);
      expect(find.text('Tổng phiếu'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('kho-purchase-more')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('kho-menu-paper')), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('kho-menu-delete')));
      await t.pumpAndSettle();
      // Bản Chính 5B-2: huỷ chung qua `void-request`, bắt buộc lý do.
      expect(find.text('Huỷ phiếu PM-0118?'), findsOneWidget);
      expect(find.textContaining('YAMAHA UX3 · 4870215'), findsOneWidget);
      await t.enterText(
        find.byKey(const ValueKey('kho-void-reason')),
        'Mua nhầm',
      );
      await t.pump();
      await t.tap(find.byKey(const ValueKey('kho-void-save')));
      await t.pumpAndSettle();
      final del = server.writes.singleWhere(
        (w) => w.key == 'POST /kho/docs/pm-118/void-request',
      );
      expect(del.headers[idempotencyHeader], isNotNull);
      expect(find.text('Mở'), findsOneWidget);
    });

    testWidgets('không kho.close / kho.write / kho.cost: không ⋯, không khay', (
      t,
    ) async {
      await _pump(
        t,
        home: const KhoPurchasePage(purchaseId: 'pm-118'),
        perms: const {'kho.read'},
      );
      expect(find.byKey(const ValueKey('kho-purchase-more')), findsNothing);
      expect(find.byKey(const ValueKey('kho-purchase-dock')), findsNothing);
    });
  });

  group('Ghi trả tiền (kho-purchase-pay)', () {
    testWidgets('mặc định còn nợ, tiền mặt cảnh báo, gửi kèm khoá', (t) async {
      final server = await _pump(t, home: _sheet(KhoPurchase.fromJson(_pm118)));
      await t.tap(find.text('Mở'));
      await t.pumpAndSettle();
      expect(find.text('Ghi trả 12.800.000đ'), findsOneWidget);
      await t.tap(find.text('Tiền mặt'));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('kho-pay-cash')), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('kho-pay-save')));
      await t.pumpAndSettle();
      final w = server.writes.single;
      expect(w.key, 'POST /kho/purchases/pm-118/pays');
      expect(w.body, {
        'amount': 12800000,
        'method': 'cash',
        'date': '2026-12-07',
        'account_id': 'ma-cash',
      });
      expect(w.headers[idempotencyHeader], isNotNull);
    });

    testWidgets('tháng đã khoá sổ: nút khoá, nói lý do', (t) async {
      final server = await _pump(
        t,
        home: _sheet(KhoPurchase.fromJson(_pm118)),
        locked: '2026-12',
      );
      await t.tap(find.text('Mở'));
      await t.pumpAndSettle();
      expect(
        find.textContaining('Sổ đã khóa đến hết tháng 12/2026'),
        findsOneWidget,
      );
      await t.tap(find.byKey(const ValueKey('kho-pay-save')));
      await t.pumpAndSettle();
      expect(server.writes, isEmpty);
    });
  });

  group('Phiếu mua mới (kho-purchase-new, kho-purchase-dom, kho-tradein)', () {
    testWidgets('thu mua: người bán + một cây → POST kèm khoá', (t) async {
      final server = await _pump(
        t,
        home: _open(const KhoPurchaseFormPage(buyback: true)),
      );
      await t.tap(find.text('Mở'));
      await t.pumpAndSettle();
      expect(find.text('Phiếu thu mua của khách'), findsOneWidget);
      await t.enterText(
        find.byKey(const ValueKey('kho-pf-name')),
        'Nguyễn Văn Hùng',
      );
      await _addLine(t, model: 'UX3', price: '22000000');
      expect(find.text('Lưu phiếu · 22.000.000đ'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('kho-pf-save')));
      await t.pumpAndSettle();
      final w = server.writes.single;
      expect(w.key, 'POST /kho/purchases');
      final b = w.body! as Map;
      expect(b['source'], 'buyback');
      expect((b['seller'] as Map)['name'], 'Nguyễn Văn Hùng');
      expect((b['lines'] as List).single, {
        'kind_id': 'k-up',
        'brand': '',
        'model': 'UX3',
        'serial': '',
        'price': 22000000,
      });
      expect(b['pays'], isEmpty);
      expect(w.headers[idempotencyHeader], isNotNull);
      expect(find.text('Mở'), findsOneWidget);
    });

    testWidgets('NCC ngừng giao dịch: 422 supplier_id dưới ô NCC', (t) async {
      await _pump(
        t,
        home: _open(const KhoPurchaseFormPage()),
        extra: {
          'POST /kho/purchases': (_) => const _Reply(422, {
            'message': 'Nhà cung cấp đã ngừng giao dịch',
            'errors': {
              'supplier_id': [
                'Nhà cung cấp đã ngừng giao dịch, không tạo đơn mua mới được.',
              ],
            },
          }),
        },
      );
      await t.tap(find.text('Mở'));
      await t.pumpAndSettle();
      expect(find.text('Phiếu mua của nhà cung cấp'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('kho-pf-supplier')));
      await t.pumpAndSettle();
      // Chỉ NCC trong nước đang giao dịch.
      expect(find.text('Nhạc cụ Cũ'), findsNothing);
      await t.tap(find.text('Nhạc cụ Sài Gòn'));
      await t.pumpAndSettle();
      await _addLine(t, model: 'U3H', price: '33000000');
      await t.tap(find.byKey(const ValueKey('kho-pf-save')));
      await t.pumpAndSettle();
      expect(
        find.text(
          'Nhà cung cấp đã ngừng giao dịch, không tạo đơn mua mới được.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('thu cũ đổi mới: trần còn phải thu, trừ vào đơn', (t) async {
      final server = await _pump(
        t,
        home: _open(
          const KhoPurchaseFormPage(
            order: (id: 'dh-143', code: 'DH-2026-0143', due: 21212000),
            sellerName: 'Phạm Minh Đức',
          ),
        ),
      );
      await t.tap(find.text('Mở'));
      await t.pumpAndSettle();
      expect(
        find.text('Thu đàn cũ đổi mới · đơn DH-2026-0143'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('kho-pf-paynow')), findsNothing);
      await _addLine(t, model: 'KU-1', price: '25000000');
      expect(
        find.textContaining('Trừ vào đơn tối đa 21.212.000đ'),
        findsOneWidget,
      );
      final save = t.widget<FilledButton>(
        find.byKey(const ValueKey('kho-pf-save')),
      );
      expect(save.onPressed, isNull);
      await t.tap(find.byKey(const ValueKey('kho-pf-line-0')));
      await t.pumpAndSettle();
      await t.enterText(
        find.byKey(const ValueKey('kho-pf-line-price')),
        '12000000',
      );
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('kho-pf-line-save')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('kho-pf-save')));
      await t.pumpAndSettle();
      final b = server.writes.single.body! as Map;
      expect(b['order_id'], 'dh-143');
      expect(b['pays'], [
        {'date': '2026-12-07', 'amount': 12000000, 'method': 'order'},
      ]);
    });
  });

  group('Bản Chính 5B-3: phiếu chờ giá (A4-3 a4-gia-nhap)', () {
    const noCost = {'kho.read', 'kho.write', 'kho.adjust', 'kho.close'};

    testWidgets('chi tiết phiếu mua chờ giá: Điền giá nhập → PUT prices', (
      t,
    ) async {
      final server = await _pump(
        t,
        home: _open(const KhoPurchasePage(purchaseId: 'pm-120')),
        extra: {
          'GET /kho/purchases/pm-120': (_) => _pm120,
          'PUT /kho/docs/pm-120/prices': (_) => {..._pm120, 'status': 'posted'},
        },
      );
      await t.tap(find.text('Mở'));
      await t.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('kho-purchase-awaiting')),
        findsOneWidget,
      );
      // Chưa có tiền: không thẻ Còn nợ, không giá vốn, cây "Chờ giá".
      expect(find.text('Tổng phiếu'), findsNothing);
      expect(find.textContaining('vốn'), findsNothing);
      expect(find.text('Chờ giá'), findsNWidgets(2));
      await t.tap(find.byKey(const ValueKey('kho-purchase-price')));
      await t.pumpAndSettle();
      expect(find.text('Giá nhập'), findsOneWidget);
      final save = find.byKey(const ValueKey('kho-prices-save'));
      expect(t.widget<FilledButton>(save).onPressed, isNull);
      await t.enterText(find.byKey(const ValueKey('kho-prices-0')), '450000');
      await t.pump();
      expect(t.widget<FilledButton>(save).onPressed, isNull);
      await t.enterText(find.byKey(const ValueKey('kho-prices-1')), '20000');
      await t.pump();
      expect(find.text('Lưu · 470.000đ'), findsOneWidget);
      await t.tap(save);
      await t.pumpAndSettle();
      final w = server.writes.single;
      expect(w.key, 'PUT /kho/docs/pm-120/prices');
      expect(w.body, {
        'prices': [450000, 20000],
      });
      expect(w.headers[idempotencyHeader], isNotNull);
      expect(find.text('Đã lưu giá nhập PM-0120.'), findsOneWidget);
    });

    testWidgets('API từ chối: lỗi trong sheet, sheet ở lại', (t) async {
      await _pump(
        t,
        home: _open(const KhoPurchasePage(purchaseId: 'pm-120')),
        extra: {
          'GET /kho/purchases/pm-120': (_) => _pm120,
          'PUT /kho/docs/pm-120/prices': (_) => const _Reply(422, {
            'message': 'Không hợp lệ',
            'errors': {
              'id': ['Phiếu này không còn chờ giá.'],
            },
          }),
        },
      );
      await t.tap(find.text('Mở'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('kho-purchase-price')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const ValueKey('kho-prices-0')), '450000');
      await t.enterText(find.byKey(const ValueKey('kho-prices-1')), '20000');
      await t.pump();
      await t.tap(find.byKey(const ValueKey('kho-prices-save')));
      await t.pumpAndSettle();
      expect(
        find.textContaining('Phiếu này không còn chờ giá.', findRichText: true),
        findsOneWidget,
      );
      expect(find.text('Giá nhập'), findsOneWidget);
    });

    testWidgets('không kho.cost: thấy phiếu chờ giá, không nút Điền giá', (
      t,
    ) async {
      await _pump(
        t,
        home: const KhoPurchasePage(purchaseId: 'pm-120'),
        perms: noCost,
        extra: {'GET /kho/purchases/pm-120': (_) => _pm120},
      );
      expect(
        find.byKey(const ValueKey('kho-purchase-awaiting')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('kho-purchase-price')), findsNothing);
    });

    testWidgets('Nhập kho: NK chờ giá có nhãn, chạm → sheet theo số lượng', (
      t,
    ) async {
      final server = await _pump(
        t,
        home: const KhoInPage(),
        extra: {
          'GET /kho/docs': (_) => _Meta([_nk53, ..._docs], const {'total': 5}),
          'PUT /kho/docs/nk-53/prices': (_) => {..._nk53, 'status': 'posted'},
        },
      );
      expect(find.text('Chờ giá'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('kho-in-doc-nk-53')));
      await t.pumpAndSettle();
      expect(find.text('Giá nhập'), findsOneWidget);
      await t.enterText(find.byKey(const ValueKey('kho-prices-0')), '650000');
      await t.pump();
      expect(find.text('Lưu · 1.300.000đ'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('kho-prices-save')));
      await t.pumpAndSettle();
      expect(server.writes.single.body, {
        'prices': [650000],
      });
    });

    testWidgets('Nhập kho không kho.cost: NK chờ giá không mở sheet', (
      t,
    ) async {
      await _pump(
        t,
        home: const KhoInPage(),
        perms: noCost,
        extra: {
          'GET /kho/docs': (_) => _Meta([_nk53, ..._docs], const {'total': 5}),
        },
      );
      await t.tap(find.byKey(const ValueKey('kho-in-doc-nk-53')));
      await t.pumpAndSettle();
      expect(find.text('Giá nhập'), findsNothing);
    });

    testWidgets('phiếu mua không kho.cost: không giá, phí, trả tiền', (
      t,
    ) async {
      final server = await _pump(
        t,
        home: _open(const KhoPurchaseFormPage(buyback: true)),
        perms: noCost,
      );
      await t.tap(find.text('Mở'));
      await t.pumpAndSettle();
      await t.enterText(
        find.byKey(const ValueKey('kho-pf-name')),
        'Nguyễn Văn Hùng',
      );
      await t.tap(find.byKey(const ValueKey('kho-pf-line-first')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('kho-pf-line-price')), findsNothing);
      await t.enterText(find.byKey(const ValueKey('kho-pf-line-model')), 'UX3');
      await t.pump();
      await t.tap(find.byKey(const ValueKey('kho-pf-line-save')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('kho-pf-fee')), findsNothing);
      expect(find.byKey(const ValueKey('kho-pf-paynow')), findsNothing);
      expect(find.text('Lưu phiếu, chờ giá'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('kho-pf-save')));
      await t.pumpAndSettle();
      final b = server.writes.single.body! as Map;
      expect((b['lines'] as List).single, {
        'kind_id': 'k-up',
        'brand': '',
        'model': 'UX3',
        'serial': '',
      });
      expect(b['fee'], 0);
      expect(b['pays'], isEmpty);
    });
  });

  group('Nhập lẻ 1 cây (kho-manual)', () {
    testWidgets('không kho.cost: không ô giá vốn, không gửi cost; 422 ngày', (
      t,
    ) async {
      final server = await _pump(
        t,
        home: _open(const KhoManualUnitPage()),
        perms: const {'kho.read', 'kho.adjust'},
        extra: {
          'POST /kho/units': (_) => const _Reply(422, {
            'message': 'Ngày phiếu không được sau hôm nay.',
            'errors': {
              'received_at': ['Ngày phiếu không được sau hôm nay.'],
            },
          }),
        },
      );
      await t.tap(find.text('Mở'));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('kho-manual-cost')), findsNothing);
      await t.enterText(find.byKey(const ValueKey('kho-manual-model')), 'U2H');
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('kho-manual-save')));
      await t.pumpAndSettle();
      final w = server.writes.single;
      expect(w.key, 'POST /kho/units');
      expect((w.body! as Map).containsKey('cost'), isFalse);
      expect((w.body! as Map)['received_at'], '2026-12-07');
      expect(w.headers[idempotencyHeader], isNotNull);
      expect(find.text('Ngày phiếu không được sau hôm nay.'), findsOneWidget);
    });

    testWidgets('chỉ kho.write (không kho.adjust): màn không quyền', (t) async {
      await _pump(
        t,
        home: const KhoManualUnitPage(),
        perms: const {'kho.read', 'kho.write'},
      );
      expect(find.byKey(const ValueKey('kho-manual-denied')), findsOneWidget);
    });
  });

  group('Nhập tồn từ Excel (kho-import*)', () {
    testWidgets('dán → dòng bỏ qua / hợp lệ → kiểm tra → nhập → xong', (
      t,
    ) async {
      _clipboard(
        t,
        'Loại hàng\tHãng\tModel\tSerial\tGiá vốn\n'
        'Piano Upright cũ\tYamaha\tU3H\t5310288\t26.800.000\n'
        'Piano Upright cũ\tYamaha\tU1H\t4410023\t21.400.000\n'
        'Piano Upright cũ\tKawai\t\tK880102\t12.600.000\n'
        'Đàn organ\tRoland\tE-A7\t\t9.000.000\n',
      );
      final server = await _pump(t, home: const KhoStockImportPage());
      expect(find.text('Lịch sử nhập'.toUpperCase()), findsOneWidget);
      expect(find.text('ton-kho-12-2026.xlsx'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('kho-import-paste')));
      await t.pumpAndSettle();
      // Chờ lượt kiểm của máy chủ (nửa giây) và toast "Đã thêm" khuất khỏi khay.
      await t.pump(const Duration(seconds: 6));
      await t.pumpAndSettle();
      // Dòng 3 thiếu Model (máy), dòng U1H đã có trong kho (máy chủ).
      expect(find.text('Thiếu Model'), findsOneWidget);
      expect(find.text('Đã có trong kho'), findsOneWidget);
      expect(find.text('Kiểm tra 2 dòng'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('kho-import-to-check')));
      await t.pumpAndSettle();
      expect(find.text('2 phiếu Tồn đầu kỳ'), findsOneWidget);
      expect(find.text('Đàn organ'), findsOneWidget);
      expect(find.text('Nhập 2 dòng'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('kho-import-commit')));
      await t.pumpAndSettle();
      final w = server.writes.singleWhere((x) => x.key == 'POST /kho/imports');
      final body = w.body! as Map;
      expect(body['client_batch_id'], matches(RegExp(r'^[0-9a-f-]{36}$')));
      expect(body['file_name'], 'Dán từ Excel');
      expect((body['rows'] as List).map((r) => (r as Map)['line']), [2, 5]);
      expect(body['create_kinds'], [
        {'name': 'Đàn organ', 'tracking': 'unit'},
      ]);
      expect(w.headers[idempotencyHeader], isNotNull);
      expect(find.text('Đã nhập 2 dòng'), findsOneWidget);
      expect(find.text('TD-0003 · TD-0004'), findsOneWidget);
    });

    testWidgets('hoàn tác bị chặn: liệt kê cây đã có giao dịch', (t) async {
      final server = await _pump(
        t,
        home: const KhoStockImportPage(),
        extra: {
          'POST /kho/imports/imp-1/undo': (_) => const _Reply(422, {
            'message': 'Chưa hoàn tác được',
            'errors': {
              'import': ['Có cây của lượt này đã qua giao dịch khác.'],
            },
            'blocked': [
              {
                'type': 'unit',
                'id': 'u1',
                'serial': '4410023',
                'model': 'YAMAHA U1H',
                'reason': 'sold',
                'message': 'Đã bán',
              },
            ],
          }),
        },
      );
      await t.tap(find.byKey(const ValueKey('kho-import-run-imp-1')));
      await t.pumpAndSettle();
      expect(find.text('Hoàn tác lượt nhập?'), findsOneWidget);
      expect(find.text('142 cây'), findsWidgets);
      await t.tap(find.byKey(const ValueKey('kho-import-undo')));
      await t.pumpAndSettle();
      expect(server.writes.single.headers[idempotencyHeader], isNotNull);
      expect(find.text('YAMAHA U1H · 4410023'), findsOneWidget);
      expect(find.text('Đã bán'), findsOneWidget);
    });

    testWidgets('thiếu kho.nhap-ton: màn không quyền, không gọi API', (
      t,
    ) async {
      final server = await _pump(
        t,
        home: const KhoStockImportPage(),
        caps: const {'kho', 'kho.dot3a'},
      );
      expect(find.byKey(const ValueKey('kho-import-denied')), findsOneWidget);
      expect(
        server.gets.where((g) => g.$1.startsWith('/kho/imports')),
        isEmpty,
      );
    });
  });

  group('Tồn kho: lối vào Nhập hàng (KHO-4)', () {
    testWidgets('nút + Nhập hàng và ⋯ › Nhập từ Excel', (t) async {
      await _pump(t, home: const KhoStockPage());
      expect(find.byKey(const ValueKey('kho-stock-inbound')), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('kho-stock-more')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('kho-menu-import')), findsOneWidget);
    });

    testWidgets('không kho.nhap-ton: ⋯ không có Nhập từ Excel', (t) async {
      await _pump(
        t,
        home: const KhoStockPage(),
        caps: const {'kho', 'kho.dot3a'},
      );
      await t.tap(find.byKey(const ValueKey('kho-stock-more')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('kho-menu-import')), findsNothing);
    });
  });
}

// ------------------------------------------------------------------ dữ liệu

const _perms = {'kho.read', 'kho.write', 'kho.adjust', 'kho.cost', 'kho.close'};

final _pm118 = <String, dynamic>{
  'id': 'pm-118',
  'type': 'PM',
  'code': 'PM-0118',
  'date': '2026-12-05',
  'status': 'posted',
  'lines': [
    {
      'unit_id': 'u-ux3',
      'name': 'YAMAHA UX3',
      'serial': '4870215',
      'price': 22000000,
      'cost': 22800000,
      'current': {'sale': 'available'},
    },
  ],
  'ref': <String, Object>{},
  'meta': {
    'source': 'buyback',
    'seller': {'name': 'Nguyễn Văn Hùng', 'phone': '0912334556'},
    'fee': 800000,
    'pays': [
      {
        'id': 'p1',
        'date': '2026-12-05',
        'amount': 10000000,
        'method': 'bank',
        'account_id': 'ma-cash',
      },
    ],
  },
  'totals': {
    'total': 22800000,
    'paid': 10000000,
    'due': 12800000,
    'cash': 0,
    'units': 1,
  },
  'warnings': <String>[],
};

final _pm115 = <String, dynamic>{
  ..._pm118,
  'id': 'pm-115',
  'code': 'PM-0115',
  'date': '2026-11-25',
  'meta': {
    'source': 'buyback',
    'seller': {'name': 'Trần Thị Mai'},
    'pays': <Object>[],
  },
  'totals': {
    'total': 15000000,
    'paid': 15000000,
    'due': 0,
    'cash': 15000000,
    'units': 1,
  },
  'warnings': ['cash_over_limit'],
};

final _pm120 = <String, dynamic>{
  ..._pm118,
  'id': 'pm-120',
  'code': 'PM-0120',
  'status': 'awaiting_price',
  'lines': [
    for (final (id, name, serial) in const [
      ('u-w1', 'YAMAHA U1H', '5B3-W1'),
      ('u-w2', 'KAWAI BL-71', '5B3-W2'),
    ])
      {
        'unit_id': id,
        'name': name,
        'serial': serial,
        'price': null,
        'cost': 0,
        'current': {'sale': 'available'},
      },
  ],
  'meta': {
    'source': 'domestic',
    'supplier_name': 'Nhạc cụ Sài Gòn',
    'pays': <Object>[],
  },
  'totals': {'total': 0, 'paid': 0, 'due': 0, 'cash': 0, 'units': 2},
  'warnings': <String>[],
};

final _nk53 = <String, dynamic>{
  'id': 'nk-53',
  'type': 'NK',
  'code': 'NK-0053',
  'date': '2026-12-06',
  'status': 'awaiting_price',
  'lines': <Object>[],
  'qty_lines': [
    {'item_id': 'it', 'name': 'Ghế piano', 'qty': 2},
  ],
  'meta': <String, Object>{},
};

final _docs = <Map<String, dynamic>>[
  {
    'id': 'lo-43',
    'type': 'LO',
    'code': 'LO-0043',
    'date': '2026-12-06',
    'status': 'posted',
    'lines': [
      {'unit_id': 'a', 'name': 'U1H', 'cost': 12500000},
      {'unit_id': 'b', 'name': 'U3H', 'cost': 12500000},
    ],
    'qty_lines': <Object>[],
    'ref': {'lot_id': 'nk-63', 'lot_code': 'NK43819'},
  },
  {
    'id': 'pm-118',
    'type': 'PM',
    'code': 'PM-0118',
    'date': '2026-12-05',
    'status': 'posted',
    'lines': [
      {'unit_id': 'u-ux3', 'name': 'YAMAHA UX3', 'cost': 22800000},
    ],
    'qty_lines': <Object>[],
    'meta': {
      'source': 'buyback',
      'seller': {'name': 'Nguyễn Văn Hùng'},
    },
  },
  {
    'id': 'nk-52',
    'type': 'NK',
    'code': 'NK-0052',
    'date': '2026-12-04',
    'status': 'posted',
    'lines': <Object>[],
    'qty_lines': [
      {'item_id': 'it', 'name': 'Ghế piano', 'qty': 10, 'price': 650000},
    ],
    'meta': {'supplier_name': 'Nhạc cụ Sài Gòn'},
  },
  {
    'id': 'nl-7',
    'type': 'NL',
    'code': 'NL-0007',
    'date': '2026-11-28',
    'status': 'posted',
    'lines': [
      {'unit_id': 'u9', 'name': 'YAMAHA U2H', 'cost': 18300000},
    ],
    'qty_lines': <Object>[],
  },
];

final _templateJson = <String, dynamic>{
  'columns': [
    for (final (k, l, r, a) in const [
      ('kind', 'Loại hàng', true, ['loai hang', 'loai']),
      ('brand', 'Hãng', false, ['hang', 'brand']),
      ('model', 'Model', true, ['model', 'ma model']),
      ('serial', 'Serial', false, ['serial', 'so serial']),
      ('warehouse', 'Kho', false, ['kho']),
      ('qty', 'Số lượng', false, ['so luong', 'sl']),
      ('cost', 'Giá vốn', false, ['gia von']),
      ('rt', 'Giá lẻ', false, ['gia le']),
    ])
      {'key': k, 'label': l, 'required': r, 'aliases': a},
  ],
  'max_rows': 5000,
  'file_name': 'mau-nhap-ton-kho.xlsx',
};

Map<String, dynamic> _row(
  int line,
  String status, {
  String kind = 'Piano Upright cũ',
  bool kindNew = false,
  String wh = 'Kho chính',
  bool whNew = false,
  String model = 'U3H',
  String serial = '',
  int qty = 1,
  int? cost,
  String? message,
}) => {
  'line': line,
  'status': status,
  'message': message,
  'kind_name': kind,
  'kind_new': kindNew,
  'tracking': 'unit',
  'warehouse_name': wh,
  'warehouse_new': whNew,
  'brand': 'Yamaha',
  'model': model,
  'serial': serial,
  'qty': qty,
  'received_at': '2026-12-07',
  'cost': cost,
};

Map<String, dynamic> _previewJson() => {
  'date': '2026-12-07',
  'period_locked': null,
  'can': {'settings': true, 'cost': true},
  'rows': [
    _row(2, 'unit_new', serial: '5310288', cost: 26800000),
    _row(3, 'skip_serial_exists', serial: '4410023', message: 'Đã có'),
    _row(4, 'error', message: 'Giá vốn không đọc được'),
    _row(5, 'unit_new', kind: 'Đàn organ', kindNew: true, cost: 9000000),
    _row(
      6,
      'qty_in',
      kind: 'Phụ kiện',
      wh: 'Kho Thủ Đức',
      whNew: true,
      model: 'GPY-01',
      qty: 4,
      cost: 650000,
    ),
  ],
  'new_kinds': [
    {'name': 'Đàn organ', 'guess': 'unit', 'tracking': 'unit', 'rows': 1},
  ],
  'new_warehouses': [
    {'name': 'Kho Thủ Đức', 'rows': 1},
  ],
  'summary': <String, Object>{},
};

Map<String, Object? Function(RequestOptions o)> _routes({String? locked}) => {
  'GET /kho/meta': (_) => {
    'kinds': [
      {'id': 'k-up', 'name': 'Piano Upright cũ', 'tracking': 'unit'},
      {'id': 'k-acc', 'name': 'Phụ kiện', 'tracking': 'qty'},
    ],
    'warehouses': [
      {'id': 'w1', 'name': 'Kho chính', 'is_default': true},
    ],
    'multi_warehouse': false,
    'can': {'read': true, 'cost': true, 'write': true, 'adjust': true},
    'locked_through': ?locked,
  },
  'GET /kho/money-accounts': (_) => [
    {'id': 'ma-cash', 'name': 'Quỹ tiền mặt'},
  ],
  'GET /kho/suppliers': (_) => [
    {
      'id': 'sp-sg',
      'code': 'NCC004',
      'name': 'Nhạc cụ Sài Gòn',
      'type': 'domestic',
    },
    {
      'id': 'sp-old',
      'code': 'NCC009',
      'name': 'Nhạc cụ Cũ',
      'type': 'domestic',
      'off': true,
    },
    {'id': 'sp-jp', 'code': 'NCC001', 'name': 'Tanaka Gakki', 'type': 'import'},
  ],
  'GET /kho/docs': (_) => _Meta(_docs, const {'total': 4}),
  'GET /kho/docs/summary': (_) => {
    'docs': 9,
    'units': 27,
    'qty': 18,
    'cost': 412300000,
  },
  'GET /kho/purchases': (_) => _Meta(
    [_pm118, _pm115],
    const {
      'total': 2,
      'summary': {
        'month': '2026-12',
        'month_total': 22800000,
        'month_docs': 1,
        'month_units': 1,
        'due': 12800000,
        'due_docs': 1,
        'buyback_units': 1,
        'buyback_total': 22800000,
      },
    },
  ),
  'GET /kho/purchases/pm-118': (_) => _pm118,
  'POST /kho/purchases': (_) => {..._pm118, 'id': 'pm-119', 'code': 'PM-0119'},
  'POST /kho/purchases/pm-118/pays': (_) => _pm118,
  'POST /kho/docs/pm-118/void-request': (_) => {
    'doc': _pm118,
    'requested': false,
  },
  'POST /kho/units': (_) => {'id': 'u-new', 'model': 'U2H'},
  'GET /kho/imports/template': (_) => _templateJson,
  'GET /kho/imports': (_) => [
    {
      'id': 'imp-1',
      'file_name': 'ton-kho-12-2026.xlsx',
      'status': 'done',
      'summary': {'ready': 160, 'units': 142, 'item_qty': 18},
      'units': 142,
      'doc_codes': ['TD-0001', 'TD-0002'],
      'not_imported_count': 0,
      'created_at': '2026-12-01T07:20:00Z',
    },
  ],
  'POST /kho/imports/preview': (o) {
    final rows = ((o.data as Map)['rows'] as List).cast<Map>();
    return {
      'date': '2026-12-07',
      'period_locked': null,
      'can': {'settings': true, 'cost': true},
      'rows': [
        for (final r in rows)
          _row(
            r['line'] as int,
            r['serial'] == '4410023' ? 'skip_serial_exists' : 'unit_new',
            kind: '${r['kind']}',
            kindNew: r['kind'] == 'Đàn organ',
            wh: r['kind'] == 'Đàn organ' ? 'Kho Q7' : 'Kho chính',
            model: '${r['model']}',
            serial: '${r['serial'] ?? ''}',
            cost: r['cost'] as int?,
          ),
      ],
      'new_kinds': [
        if (rows.any((r) => r['kind'] == 'Đàn organ'))
          {'name': 'Đàn organ', 'guess': 'unit', 'tracking': 'unit', 'rows': 1},
      ],
      'new_warehouses': <Object>[],
      'summary': <String, Object>{},
    };
  },
  'POST /kho/imports': (_) => {
    'import': {
      'id': 'imp-2',
      'file_name': 'Dán từ Excel',
      'status': 'done',
      'summary': {
        'ready': 2,
        'units': 2,
        'item_qty': 0,
        'cost_total': 35800000,
      },
      'units': 2,
      'doc_codes': ['TD-0003', 'TD-0004'],
      'kinds_created': 1,
    },
    'not_imported': <Object>[],
    'replayed': false,
  },
  // Tồn kho (lối vào Nhập hàng).
  'GET /kho/units': (_) => const _Meta([], {'total': 0}),
  'GET /kho/units/summary': (_) => {
    'tabs': {'available': 0},
  },
};

// ------------------------------------------------------------------ dựng

Widget _open(Widget page) => Builder(
  builder: (context) => TextButton(
    onPressed: () => Navigator.of(
      context,
    ).push<void>(MaterialPageRoute(builder: (_) => page)),
    child: const Text('Mở'),
  ),
);

Widget _sheet(KhoPurchase p) => Builder(
  builder: (context) => TextButton(
    onPressed: () => showKhoPurchasePaySheet(context, purchase: p),
    child: const Text('Mở'),
  ),
);

Future<void> _addLine(
  WidgetTester t, {
  required String model,
  required String price,
}) async {
  await t.tap(find.byKey(const ValueKey('kho-pf-line-first')));
  await t.pumpAndSettle();
  await t.enterText(find.byKey(const ValueKey('kho-pf-line-model')), model);
  await t.enterText(find.byKey(const ValueKey('kho-pf-line-price')), price);
  await t.pumpAndSettle();
  await t.tap(find.byKey(const ValueKey('kho-pf-line-save')));
  await t.pumpAndSettle();
}

void _clipboard(WidgetTester t, String text) {
  t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async => call.method == 'Clipboard.getData' ? {'text': text} : null,
  );
  addTearDown(
    () => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    ),
  );
}

Future<_Server> _pump(
  WidgetTester t, {
  required Widget home,
  Set<String> perms = _perms,
  Set<String> caps = const {'kho', 'kho.dot3a', 'kho.nhap-ton'},
  String? locked,
  Map<String, Object? Function(RequestOptions o)> extra = const {},
}) async {
  t.view.physicalSize = const Size(390, 2400);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final server = _Server({..._routes(locked: locked), ...extra});
  final dio = Dio(BaseOptions(baseUrl: 'http://api.test'))
    ..httpClientAdapter = server;
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        khoApiProvider.overrideWithValue(
          KhoApi(ApiClient(dio), IdempotencyKeys()),
        ),
        khoTodayProvider.overrideWithValue('2026-12-07'),
        inventoryTodayProvider.overrideWithValue(DateTime(2026, 12, 7, 10)),
        bytesFileSaverProvider.overrideWithValue(
          ({required fileName, required bytes}) async => true,
        ),
        sessionProvider.overrideWithValue(
          Session(
            status: SessionStatus.authenticated,
            policy: AccessPolicy(perms),
            apiCapabilities: caps,
          ),
        ),
      ],
      child: MaterialApp(home: Scaffold(body: home)),
    ),
  );
  await t.pumpAndSettle();
  return server;
}

typedef _Write = ({String key, Object? body, Map<String, dynamic> headers});

class _Reply {
  const _Reply(this.code, this.body);
  final int code;
  final Map<String, Object?> body;
}

/// Danh sách kèm `meta` (phân trang + summary).
class _Meta {
  const _Meta(this.data, this.meta);
  final List<Object?> data;
  final Map<String, Object?> meta;
}

/// Máy chủ giả theo "METHOD /path": ghi lượt đọc và lượt ghi.
class _Server implements HttpClientAdapter {
  _Server(this.routes);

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
      gets.add((path, {...options.queryParameters}));
    } else {
      writes.add((
        key: key,
        body: options.data is Map
            ? jsonDecode(jsonEncode(options.data))
            : options.data,
        headers: {...options.headers},
      ));
    }
    final route = routes[key];
    if (route == null) return _json({'success': false, 'message': key}, 404);
    final out = route(options);
    if (out is _Reply) return _json({'success': false, ...out.body}, out.code);
    if (out is _Meta) {
      return _json({'success': true, 'data': out.data, 'meta': out.meta});
    }
    return _json({'success': true, 'data': out});
  }

  @override
  void close({bool force = false}) {}
}

/// Bộ chuyển giả một hàm (lỗi mạng ném `DioException`).
class _Fn implements HttpClientAdapter {
  _Fn(this.handle);

  final (int, Object?) Function(RequestOptions o) handle;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final (int code, Object? body) = handle(options);
    return ResponseBody.fromString(
      jsonEncode(body),
      code,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
