import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/core/print/company_brand.dart';
import 'package:omni_app/design/print/print_paper.dart';
import 'package:omni_app/modules/inventory/application/kho_providers.dart';
import 'package:omni_app/modules/inventory/domain/kho_adjust_slip.dart';
import 'package:omni_app/modules/inventory/presentation/kho_adjust_page.dart';
import 'package:omni_app/modules/inventory/presentation/print/kho_adjust_pdf.dart';
import 'package:omni_app/modules/inventory/presentation/print/kho_adjust_print_page.dart';
import 'package:omni_app/security/permissions/access_policy.dart';
import 'package:omni_app/security/session/session.dart';
import 'package:omni_app/security/session/session_controller.dart';
import 'package:pdf/widgets.dart' as pw;

/// In phiếu điều chỉnh trên app (Đợt 4 KH-33, theo web `AdjustPrintDialog`
/// PR web #209): nội dung phiếu A4, PDF dựng được có phông tiếng Việt, nút
/// "In phiếu" chỉ ở phiếu Đã ghi khi API có `kho.dot4`.
void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));

  PrintFonts fonts() {
    pw.Font font(String f) => pw.Font.ttf(
      ByteData.sublistView(File('assets/fonts/$f').readAsBytesSync()),
    );
    return PrintFonts(
      base: font('BeVietnamPro-Regular.ttf'),
      bold: font('BeVietnamPro-SemiBold.ttf'),
    );
  }

  Map<String, dynamic> doc({
    String reason = 'liquidated',
    String status = 'posted',
    bool cost = true,
  }) => {
    'id': 'd1',
    'code': 'DC-0042',
    'type': 'DC',
    'status': status,
    'date': '2026-12-03',
    'reason': reason,
    'warehouse_id': 'w2',
    'note': 'Khách lấy tại kho',
    'lines': [
      {
        'unit_id': 'u2',
        'name': 'YAMAHA U1H',
        'serial': '3156821',
        'kind_id': 'k-up',
        if (cost) 'cost': 21400000,
      },
    ],
    'qty_lines': [
      {'name': 'Ghế đàn', 'qty': 2, if (cost) 'cost': 500000},
    ],
    'meta': {'amount': 15000000, 'buyer': 'Anh Phong'},
  };

  String kindName(String id) => id == 'k-up' ? 'Piano Upright cũ' : '';

  group('Nội dung phiếu', () {
    test('thanh lý: tiêu đề, ngày · số, thông tin, ô ký có Người mua', () {
      final s = KhoAdjustSlip.of(
        KhoAdjustDoc.fromJson(doc()),
        company: 'Viomni Demo',
        kindName: kindName,
        warehouse: 'Kho Hà Đông',
      );
      expect(s.title, 'Biên bản thanh lý hàng hoá');
      expect(s.dateLine, 'Ngày 03 tháng 12 năm 2026 · Số: DC-0042');
      expect(s.info, [
        ('Lý do', 'Thanh lý'),
        ('Kho', 'Kho Hà Đông'),
        ('Người mua', 'Anh Phong'),
        ('Số tiền thu về', '15.000.000 ₫'),
        ('Ghi chú', 'Khách lấy tại kho'),
      ]);
      expect(s.signatures, ['Người lập', 'Thủ kho', 'Người mua', 'Giám đốc']);
      expect(s.lines.map((l) => (l.serial, l.kind, l.qty, l.cost)), [
        ('3156821', 'Piano Upright cũ', 1, 21400000),
        ('', 'Hàng mới', 2, 1000000),
      ]);
      expect(s.priced, isTrue);
      expect(s.totalQty, 3);
      expect(KhoAdjustSlip.number(s.totalCost), '22.400.000');
      expect(s.fileName, 'bien-ban-thanh-ly-DC-0042.pdf');
    });

    test('hỏng: phiếu xuất kho điều chỉnh, không người mua, 3 ô ký', () {
      final s = KhoAdjustSlip.of(
        KhoAdjustDoc.fromJson(doc(reason: 'damaged')),
        company: ' ',
        kindName: kindName,
      );
      expect(s.title, 'Phiếu xuất kho điều chỉnh');
      expect(s.info.map((e) => e.$1), ['Lý do', 'Ghi chú']);
      expect(s.signatures, ['Người lập', 'Thủ kho', 'Giám đốc']);
      expect(s.company, 'Viomni');
      expect(s.fileName, 'phieu-dieu-chinh-DC-0042.pdf');
    });

    test('thiếu kho.cost: không cột Giá vốn', () {
      final s = KhoAdjustSlip.of(
        KhoAdjustDoc.fromJson(doc(cost: false)),
        company: 'Viomni Demo',
        kindName: kindName,
      );
      expect(s.priced, isFalse);
      expect(s.lines.every((l) => l.cost == null), isTrue);
    });

    test('gắn hồ sơ công ty: tên + địa chỉ + logo', () {
      final s =
          KhoAdjustSlip.of(
            KhoAdjustDoc.fromJson(doc()),
            company: 'Viomni Demo',
            kindName: kindName,
          ).branded(
            const CompanyBrand(
              profile: CompanyProfile(name: 'Đàn Việt', address: '12 Lê Lợi'),
            ),
          );
      expect(s.company, 'Đàn Việt');
      expect(s.address, '12 Lê Lợi');
      expect(s.initial, 'Đ');
    });
  });

  group('PDF', () {
    Future<String> raw(KhoAdjustSlip s) async => latin1.decode(
      await buildKhoAdjustPdf(s, fonts: fonts(), compress: false),
    );

    test('A4 dọc một trang, phông nhúng tiếng Việt', () async {
      final r = await raw(
        KhoAdjustSlip.of(
          KhoAdjustDoc.fromJson(doc()),
          company: 'Viomni Demo',
          kindName: kindName,
        ),
      );
      expect(r.startsWith('%PDF'), isTrue);
      expect(RegExp(r'/Count 1\b').hasMatch(r), isTrue);
      expect(r.contains('/FontFile2'), isTrue);
      expect(r.contains('/Helvetica'), isFalse);
      // A4 dọc: 595 × 842 pt.
      expect(
        RegExp(r'/MediaBox\s*\[\s*0\s+0\s+595\.\d+\s+841\.\d+').hasMatch(r),
        isTrue,
      );
    });

    test('logo hỏng → vẫn in, rơi về ô chữ cái', () async {
      final bad = Uint8List.fromList(utf8.encode('<svg>không phải ảnh</svg>'));
      final r = await raw(
        KhoAdjustSlip.of(
          KhoAdjustDoc.fromJson(doc()),
          company: 'Viomni Demo',
          kindName: kindName,
        ).branded(CompanyBrand(logo: bad)),
      );
      expect(r.startsWith('%PDF'), isTrue);
      expect(RegExp(r'/Subtype\s*/Image').hasMatch(r), isFalse);
    });
  });

  group('Nút In phiếu', () {
    Future<void> pump(
      WidgetTester t, {
      String status = 'posted',
      Set<String> caps = const {'kho', 'kho.dot4'},
    }) async {
      t.view.physicalSize = const Size(390, 1200);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final dio = Dio(BaseOptions(baseUrl: 'http://api.test'))
        ..httpClientAdapter = _Api({
          'GET /kho/meta': {
            'multi_warehouse': true,
            'warehouses': [
              {'id': 'w1', 'name': 'Kho chính'},
              {'id': 'w2', 'name': 'Kho Hà Đông'},
            ],
            'kinds': [
              {'id': 'k-up', 'name': 'Piano Upright cũ', 'tracking': 'unit'},
            ],
            'can': {'adjust': true, 'adjust.approve': true},
            'doc_types': [],
          },
          'GET /kho/docs/d1': doc(status: status),
        });
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            khoApiProvider.overrideWithValue(KhoApi(ApiClient(dio))),
            companyBrandProvider.overrideWith((ref) async => CompanyBrand.none),
            sessionProvider.overrideWithValue(
              Session(
                status: SessionStatus.authenticated,
                policy: AccessPolicy(const {
                  'kho.read',
                  'kho.adjust',
                  'kho.adjust.approve',
                  'kho.cost',
                }),
                apiCapabilities: caps,
              ),
            ),
          ],
          child: const MaterialApp(home: KhoAdjustDocPage(docId: 'd1')),
        ),
      );
      await t.pumpAndSettle();
    }

    const print = ValueKey('kho-adjust-print');

    testWidgets('phiếu Đã ghi: có nút, chạm mở màn in A4 đúng phiếu', (
      t,
    ) async {
      await pump(t);
      // Header sạch (09/12/2026): In phiếu nằm trong ⋮ ở thẻ đầu phiếu.
      await t.tap(find.byKey(const ValueKey('kho-adjust-more')));
      await t.pumpAndSettle();
      expect(find.byKey(print), findsOneWidget);
      expect(find.text('In phiếu'), findsOneWidget);
      await t.tap(find.byKey(print));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      final page = t.widget<KhoAdjustPrintPage>(
        find.byType(KhoAdjustPrintPage),
      );
      expect(page.slip.code, 'DC-0042');
      expect(page.slip.info, contains(('Kho', 'Kho Hà Đông')));
      expect(page.slip.lines.first.kind, 'Piano Upright cũ');
      expect(find.text('Biên bản thanh lý'), findsOneWidget);
      expect(find.text('DC-0042 · A4'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('kho-adjust-print-print')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('kho-adjust-print-share')),
        findsOneWidget,
      );
    });

    testWidgets('phiếu Chờ duyệt: không có nút', (t) async {
      await pump(t, status: 'pending');
      expect(find.byKey(print), findsNothing);
    });

    testWidgets('thiếu kho.dot4: không có nút', (t) async {
      await pump(t, caps: const {'kho'});
      expect(find.byKey(print), findsNothing);
    });
  });
}

/// Máy chủ giả: trả JSON theo "METHOD /path".
class _Api implements HttpClientAdapter {
  _Api(this.routes);

  final Map<String, Object> routes;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.path.replaceFirst('/api/v1', '');
    final key = '${options.method} $path';
    final body = routes[key];
    if (body == null) {
      return ResponseBody.fromString(
        jsonEncode({'success': false, 'message': 'không có $key'}),
        404,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }
    return ResponseBody.fromString(
      jsonEncode({'success': true, 'data': body}),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
