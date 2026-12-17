import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:omni_app/core/network/api_client.dart';
import 'package:omni_app/core/print/company_brand.dart';
import 'package:omni_app/design/print/print_paper.dart';
import 'package:omni_app/modules/orders/domain/order_doc.dart';
import 'package:omni_app/modules/orders/domain/order_lines.dart';
import 'package:omni_app/modules/orders/domain/order_prints.dart';
import 'package:omni_app/modules/orders/domain/order_units.dart';
import 'package:omni_app/modules/orders/presentation/print/order_doc_pdf.dart';
import 'package:pdf/widgets.dart' as pw;

/// Treo D #49 (app): phiếu in có logo + địa chỉ · SĐT · MST công ty; API cũ
/// (404) hay logo hỏng thì in tên + ô chữ cái như trước, không báo lỗi.
void main() {
  final png = Uint8List.fromList(
    img.encodePng(
      img.Image(width: 40, height: 20)..clear(img.ColorRgb8(29, 95, 209)),
    ),
  );

  PrintFonts fonts() {
    pw.Font font(String f) => pw.Font.ttf(
      ByteData.sublistView(File('assets/fonts/$f').readAsBytesSync()),
    );
    return PrintFonts(
      base: font('BeVietnamPro-Regular.ttf'),
      bold: font('BeVietnamPro-SemiBold.ttf'),
    );
  }

  final slip = OrderDoc.of(
    const OrderUnits(
      code: 'DH-0241',
      customerName: 'Anh Minh',
      units: [],
      value: 1000,
      lines: [
        OrderLine(
          id: 'l1',
          name: 'Yamaha U1',
          kind: OrderLineKind.unit,
          unitPrice: 1000,
        ),
      ],
    ),
    OrderDocType.invoice,
    company: 'Viomni Demo',
  );

  const profile = CompanyProfile(
    name: 'Công ty TNHH Đàn Việt',
    address: '12 Lê Lợi, Q.1, TP.HCM',
    phone: '028 3822 1234',
    taxCode: '0312345678',
    logoUrl: 'https://cdn.test/logo.png',
  );

  Future<String> pdf(OrderDoc s) async =>
      latin1.decode(await buildOrderDocPdf(s, fonts: fonts(), compress: false));

  group('Đầu phiếu', () {
    test('dòng phụ: địa chỉ · SĐT · MST, bỏ phần trống', () {
      expect(
        profile.slipLine,
        '12 Lê Lợi, Q.1, TP.HCM · SĐT 028 3822 1234 · MST 0312345678',
      );
      expect(const CompanyProfile(phone: '0909').slipLine, 'SĐT 0909');
      expect(const CompanyProfile().slipLine, isNull);
      expect(
        CompanyProfile.fromJson({
          'name': ' ',
          'address': null,
          'tax_code': '',
          'phone': '0909',
        }).slipLine,
        'SĐT 0909',
      );
    });

    test('gắn hồ sơ: tên hồ sơ thắng tên phiên; không hồ sơ giữ nguyên', () {
      final b = slip.branded(CompanyBrand(profile: profile, logo: png));
      expect(b.company, 'Công ty TNHH Đàn Việt');
      expect(b.companyLine, contains('MST 0312345678'));
      expect(b.logo, png);
      expect(b.rows.single.first, 'Yamaha U1');

      final none = slip.branded(CompanyBrand.none);
      expect(none.company, 'Viomni Demo');
      expect(none.companyLine, isNull);
      expect(none.logo, isNull);
      expect(none.initial, 'V');
    });

    test('PDF có logo (ảnh nhúng) + dòng địa chỉ', () async {
      final raw = await pdf(
        slip.branded(CompanyBrand(profile: profile, logo: png)),
      );
      expect(raw.startsWith('%PDF'), isTrue);
      expect(RegExp(r'/Subtype\s*/Image').hasMatch(raw), isTrue);
      expect(RegExp(r'/Count 1\b').hasMatch(raw), isTrue);
    });

    test('không logo → ô chữ cái, không ảnh nhúng', () async {
      final raw = await pdf(slip.branded(const CompanyBrand(profile: profile)));
      expect(raw.startsWith('%PDF'), isTrue);
      expect(RegExp(r'/Subtype\s*/Image').hasMatch(raw), isFalse);
    });

    test('logo hỏng (không phải ảnh) → vẫn in, rơi về chữ cái', () async {
      final bad = Uint8List.fromList(utf8.encode('<svg>không phải ảnh</svg>'));
      final raw = await pdf(
        slip.branded(CompanyBrand(profile: profile, logo: bad)),
      );
      expect(raw.startsWith('%PDF'), isTrue);
      expect(RegExp(r'/Subtype\s*/Image').hasMatch(raw), isFalse);
    });

    test('logo PNG cụt → vẫn in', () async {
      final cut = Uint8List.sublistView(png, 0, 40);
      final raw = await pdf(
        slip.branded(CompanyBrand(profile: profile, logo: cut)),
      );
      expect(raw.startsWith('%PDF'), isTrue);
    });
  });

  group('companyBrandProvider', () {
    Future<CompanyBrand> brand(_Adapter adapter) async {
      final api = Dio(BaseOptions(baseUrl: 'https://api.test'))
        ..httpClientAdapter = adapter;
      final c = ProviderContainer(
        overrides: [
          companyProfileApiProvider.overrideWithValue(
            CompanyProfileApi(
              ApiClient(api),
              CompanyProfileApi.filesDio(adapter),
            ),
          ),
        ],
      );
      addTearDown(c.dispose);
      final keep = c.listen(companyBrandProvider, (_, _) {});
      addTearDown(keep.close);
      return c.read(companyBrandProvider.future);
    }

    test('API cũ: /tenant/profile 404 → không hồ sơ, không lỗi', () async {
      final a = _Adapter({});
      final b = await brand(a);
      expect(b.profile, isNull);
      expect(b.logo, isNull);
      expect(a.paths, ['/api/v1/tenant/profile']);
      expect(slip.branded(b).initial, 'V');
    });

    test('có hồ sơ + logo → byte logo, logo đi KHÔNG kèm token', () async {
      final a = _Adapter({
        '/api/v1/tenant/profile': _json(profile),
        '/logo.png': ResponseBody.fromBytes(png, 200),
      });
      final b = await brand(a);
      expect(b.profile?.address, '12 Lê Lợi, Q.1, TP.HCM');
      expect(b.logo, png);
      expect(a.paths.last, '/logo.png');
      expect(a.logoHeaders?.containsKey('Authorization'), isFalse);
      expect(a.logoHeaders?.containsKey('X-Tenant-Id'), isFalse);
    });

    test('logo tải lỗi (500) → hồ sơ vẫn có, bỏ logo', () async {
      final a = _Adapter({
        '/api/v1/tenant/profile': _json(profile),
        '/logo.png': ResponseBody.fromString('lỗi', 500),
      });
      final b = await brand(a);
      expect(b.profile?.phone, '028 3822 1234');
      expect(b.logo, isNull);
    });

    test('logo_url không phải http(s) → không tải', () async {
      final a = _Adapter({
        '/api/v1/tenant/profile': _json(
          const CompanyProfile(name: 'X', logoUrl: 'file:///etc/passwd'),
        ),
      });
      final b = await brand(a);
      expect(b.profile?.name, 'X');
      expect(b.logo, isNull);
      expect(a.paths, ['/api/v1/tenant/profile']);
    });
  });
}

ResponseBody _json(CompanyProfile p) => ResponseBody.fromString(
  jsonEncode({
    'success': true,
    'data': {
      'name': p.name,
      'address': p.address,
      'phone': p.phone,
      'email': p.email,
      'tax_code': p.taxCode,
      'logo_url': p.logoUrl,
    },
  }),
  200,
  headers: {
    Headers.contentTypeHeader: [Headers.jsonContentType],
  },
);

class _Adapter implements HttpClientAdapter {
  _Adapter(this.routes);

  final Map<String, ResponseBody> routes;
  final paths = <String>[];
  Map<String, dynamic>? logoHeaders;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.uri.path;
    paths.add(path);
    if (path == '/logo.png') logoHeaders = options.headers;
    return routes[path] ??
        ResponseBody.fromString(
          jsonEncode({'success': false, 'message': 'Not found'}),
          404,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
  }

  @override
  void close({bool force = false}) {}
}
