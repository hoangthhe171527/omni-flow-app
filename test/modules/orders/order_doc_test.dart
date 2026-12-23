import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:omni_app/core/domain/item_specs.dart';
import 'package:omni_app/design/print/print_paper.dart';
import 'package:omni_app/modules/orders/domain/order_batches.dart';
import 'package:omni_app/modules/orders/domain/order_doc.dart';
import 'package:omni_app/modules/orders/domain/order_lines.dart';
import 'package:omni_app/modules/orders/domain/order_prints.dart';
import 'package:omni_app/modules/orders/domain/order_units.dart';
import 'package:omni_app/modules/orders/presentation/print/order_doc_pdf.dart';
import 'package:pdf/widgets.dart' as pw;

/// Ba chứng từ của đơn (Bản Chính đợt 3): hoá đơn bán hàng, phiếu xuất kho của
/// cả đơn hoặc một đợt, phiếu bảo hành.
final _done = DateTime(2026, 12, 10);

List<OrderLine> _lines({bool priced = true}) => [
  OrderLine(
    id: 'l1',
    name: 'YAMAHA U1H',
    kind: OrderLineKind.unit,
    serial: '3156821',
    unitId: 'U1',
    unitPrice: priced ? 38500000 : null,
    batchNo: 1,
    deliveredOn: _done,
    warrantyMonths: 12,
    warrantyUntil: DateTime(2027, 12, 10),
  ),
  OrderLine(
    id: 'l2',
    name: 'ROLAND FP-30X',
    kind: OrderLineKind.sku,
    quantity: 3,
    returnedQty: 1,
    unitPrice: priced ? 12500000 : null,
    batchNo: 2,
    warrantyMonths: 6,
  ),
  OrderLine(
    id: 'l3',
    name: 'Phí vận chuyển',
    kind: OrderLineKind.free,
    unitPrice: priced ? 500000 : null,
    batchNo: 2,
  ),
];

OrderUnits _order({bool priced = true, bool batches = true}) => OrderUnits(
  code: 'DH-0241',
  customerName: 'Trường nhạc Hoa Sen',
  customerPhone: '0912 345 678',
  ownerName: 'Trần Bảo',
  orderedOn: DateTime(2026, 12),
  value: 64000000,
  vat: 5120000,
  paid: 50000000,
  note: 'Giao giờ hành chính',
  deliverOn: DateTime(2026, 12, 20),
  lines: _lines(priced: priced),
  batches: batches
      ? [
          OrderBatch(
            no: 1,
            dueOn: _done,
            deliveredOn: _done,
            docCode: 'XK-0098',
          ),
          OrderBatch(no: 2, dueOn: DateTime(2026, 12, 20)),
        ]
      : const [],
  units: [
    OrderUnit.fromJson({
      'id': 'U1',
      'label': 'YAMAHA U1H',
      'serial': '3156821',
      'bucket': 'delivered',
      'work_request': {'value': 'tuning'},
    }),
  ],
);

const _customer = (address: '12 Lê Lợi, Q.1', taxCode: '0312345678');

void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));

  OrderDoc doc(
    OrderDocType t, {
    OrderUnits? order,
    int? batch,
    OrderDocCustomer? customer = _customer,
  }) => OrderDoc.of(
    order ?? _order(),
    t,
    company: 'Viomni Demo',
    customer: customer,
    batchNo: batch,
  );
  List<String> heads(OrderDoc d) => [for (final c in d.columns) c.label];

  test('thuộc tính bật Phiếu in lên tên hàng ở cả ba chứng từ', () {
    final order = OrderUnits(
      code: 'DH-1',
      customerName: 'Anh Nam',
      units: const [],
      lines: [
        OrderLine(
          id: 'l',
          name: 'Sofa S1',
          kind: OrderLineKind.unit,
          warrantyMonths: 12,
          specs: ItemSpec.parseList(const [
            {
              'key': 'mau',
              'label': 'Màu sắc',
              'value': 'Nâu',
              'show': ['print'],
            },
            {
              'key': 'rong',
              'label': 'Rộng',
              'value': 210,
              'show': ['order'],
            },
          ]),
        ),
      ],
    );
    for (final t in OrderDocType.values) {
      expect(doc(t, order: order).rows.single.first, 'Sofa S1, màu sắc Nâu');
    }
  });

  group('Hoá đơn bán hàng', () {
    test('số lượng trừ hàng khách trả, VAT và còn phải thu gồm VAT', () {
      final d = doc(OrderDocType.invoice);
      expect(d.code, 'DH-0241');
      expect(d.sub, 'Ngày 01/12/2026');
      expect(d.party, [
        ('Khách hàng', 'Trường nhạc Hoa Sen'),
        ('Điện thoại', '0912 345 678'),
        ('Địa chỉ', '12 Lê Lợi, Q.1'),
        ('Mã số thuế', '0312345678'),
        ('Người bán', 'Trần Bảo'),
      ]);
      expect(d.rows, [
        ['YAMAHA U1H', '3156821', '1', '38.500.000', '38.500.000'],
        ['ROLAND FP-30X', '', '2', '12.500.000', '25.000.000'],
        ['Phí vận chuyển', '', '1', '500.000', '500.000'],
      ]);
      expect(d.totals, [
        ('Tiền hàng', '64.000.000 ₫'),
        ('VAT', '5.120.000 ₫'),
        ('Tổng tiền', '69.120.000 ₫'),
        ('Đã thu', '50.000.000 ₫'),
      ]);
      expect(d.last, ('Còn phải thu', '19.120.000 ₫'));
      expect(d.signatures, ['Khách hàng', 'Người bán']);
    });

    test('người in không có giá từng dòng: bỏ hai cột tiền, vẫn có tổng', () {
      final d = doc(OrderDocType.invoice, order: _order(priced: false));
      expect(heads(d), ['Hàng', 'Serial', 'SL']);
      expect(d.rows.every((r) => r.length == 3), isTrue);
      expect(d.last, ('Còn phải thu', '19.120.000 ₫'));
    });

    test('không đọc được khách, công ty chưa có tên: bỏ dòng, in Viomni', () {
      final d = OrderDoc.of(_order(), OrderDocType.invoice, company: ' ');
      expect(d.company, 'Viomni');
      expect(d.party.map((p) => p.$1), [
        'Khách hàng',
        'Điện thoại',
        'Người bán',
      ]);
    });
  });

  group('Phiếu xuất kho', () {
    test('một đợt đã giao: mã XK, chỉ hàng của đợt, không có tiền', () {
      final d = doc(OrderDocType.delivery, batch: 1);
      expect(d.code, 'XK-0098');
      expect(d.sub, 'DH-0241 · Đợt 1');
      expect(d.party.last, ('Ngày giao', '10/12/2026'));
      expect(d.rows.single.first, 'YAMAHA U1H');
      expect(d.totals, isEmpty);
      expect(d.note, 'Giao giờ hành chính');
      expect(d.signatures, ['Người nhận', 'Người giao', 'Thủ kho']);
    });

    test('đợt chưa giao: mã đơn, ngày hẹn, phí không nằm trên phiếu', () {
      final d = doc(OrderDocType.delivery, batch: 2);
      expect(d.code, 'DH-0241');
      expect(d.sub, 'Đợt 2');
      expect(d.party.last, ('Ngày giao', '20/12/2026'));
      expect(d.rows, [
        ['ROLAND FP-30X', '', '', '2'],
      ]);
    });

    test('đơn giao một lần: mọi món trong kho', () {
      final d = doc(OrderDocType.delivery, order: _order(batches: false));
      expect(d.rows.map((r) => r.first), ['YAMAHA U1H', 'ROLAND FP-30X']);
    });
  });

  test('Phiếu bảo hành: chỉ món có thời hạn, món chưa giao ghi Ngày giao', () {
    final d = doc(OrderDocType.warranty);
    expect(d.rows, [
      ['YAMAHA U1H', '3156821', '12 tháng', '10/12/2026', '10/12/2027'],
      ['ROLAND FP-30X', '', '6 tháng', 'Ngày giao', '—'],
    ]);
    expect(OrderDoc.warrantyLines(_order()), hasLength(2));
  });

  test('số lần in: chưa in / đã in kèm giờ và người in', () {
    expect(const OrderPrintStat().text, 'Chưa in');
    expect(const OrderPrintStat(count: 2).text, 'Đã in 2 lần');
    expect(
      OrderPrintStat(
        count: 2,
        lastAt: DateTime(2026, 12, 12, 10, 30),
        lastByName: 'Anh Minh',
      ).text,
      'Đã in 2 lần · 12/12 10:30, Anh Minh',
    );
  });

  group('PDF', () {
    PrintFonts fonts() {
      pw.Font font(String f) => pw.Font.ttf(
        ByteData.sublistView(File('assets/fonts/$f').readAsBytesSync()),
      );
      return PrintFonts(
        base: font('BeVietnamPro-Regular.ttf'),
        bold: font('BeVietnamPro-SemiBold.ttf'),
      );
    }

    for (final t in OrderDocType.values) {
      test('${t.label}: A5 dọc một trang, phông tiếng Việt nhúng', () async {
        final raw = latin1.decode(
          await buildOrderDocPdf(doc(t), fonts: fonts(), compress: false),
        );
        expect(raw.startsWith('%PDF'), isTrue);
        expect(RegExp(r'/Count 1\b').hasMatch(raw), isTrue);
        // Không dùng Helvetica — thiếu dấu tiếng Việt.
        expect(raw.contains('/FontFile2'), isTrue);
        expect(raw.contains('/Helvetica'), isFalse);
        // A5 dọc: 420 × 595 pt.
        expect(
          RegExp(r'/MediaBox\s*\[0 0 419\.5\d* 595\.2\d*\]').hasMatch(raw),
          isTrue,
        );
      });
    }

    test('đơn dài tự sang trang', () async {
      final o = OrderUnits(
        code: 'DH-9',
        customerName: 'A',
        units: const [],
        lines: [
          for (var i = 0; i < 60; i++)
            OrderLine(
              id: '$i',
              name: 'Món $i',
              kind: OrderLineKind.sku,
              unitPrice: 1000,
            ),
        ],
      );
      final raw = latin1.decode(
        await buildOrderDocPdf(
          doc(OrderDocType.invoice, order: o),
          fonts: fonts(),
          compress: false,
        ),
      );
      expect(RegExp(r'/Count 1\b').hasMatch(raw), isFalse);
    });
  });
}
