import 'dart:typed_data';

import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/print/company_profile.dart';
import '../../../core/utils/formatters.dart';
import '../../inventory/inventory.dart';
import 'order_lines.dart';
import 'order_prints.dart';
import 'order_units.dart';

/// Khách trên chứng từ: địa chỉ, mã số thuế lấy từ hồ sơ khách (không đọc
/// được thì bỏ dòng đó).
typedef OrderDocCustomer = ({String? address, String? taxCode});

/// Một cột của bảng hàng: [width] null = chiếm phần còn lại.
typedef OrderDocColumn = ({String label, double? width, bool right});

/// Nội dung một chứng từ khổ A5 (Bản Chính đợt 3, mẫu chung với web
/// `order-voucher.tsx`): hoá đơn bán hàng, phiếu xuất kho (cả đơn hoặc một
/// đợt), phiếu bảo hành. Mọi chữ đã định dạng sẵn ở đây — lớp PDF chỉ xếp chỗ.
class OrderDoc {
  const OrderDoc({
    required this.type,
    required this.company,
    required this.code,
    required this.party,
    required this.columns,
    required this.rows,
    required this.empty,
    required this.signatures,
    this.sub,
    this.totals = const [],
    this.last,
    this.note,
    this.companyLine,
    this.logo,
  });

  factory OrderDoc.of(
    OrderUnits d,
    OrderDocType type, {
    required String company,
    OrderDocCustomer? customer,
    int? batchNo,
  }) {
    final name = d.customerName.isEmpty ? '—' : d.customerName;
    final phone = d.customerPhone;
    final base = company.trim().isEmpty ? 'Viomni' : company.trim();
    switch (type) {
      case OrderDocType.invoice:
        final lines = d.linesOf(null);
        // Người in không có giá từng dòng: bỏ hai cột tiền, tổng vẫn in.
        final priced = lines.every((l) => l.unitPrice != null);
        return OrderDoc(
          type: type,
          company: base,
          code: d.code,
          sub: d.orderedOn == null
              ? null
              : 'Ngày ${Formatters.date(d.orderedOn)}',
          party: [
            ('Khách hàng', name),
            if (phone != null) ('Điện thoại', phone),
            if (customer?.address case final a?) ('Địa chỉ', a),
            if (customer?.taxCode case final t?) ('Mã số thuế', t),
            if (d.ownerName case final s?) ('Người bán', s),
          ],
          columns: [
            (label: 'Hàng', width: null, right: false),
            (label: 'Serial', width: 58, right: false),
            (label: 'SL', width: 26, right: true),
            if (priced) ...[
              (label: 'Đơn giá', width: 62, right: true),
              (label: 'Thành tiền', width: 66, right: true),
            ],
          ],
          rows: [
            for (final l in lines)
              [
                l.printName,
                l.serial ?? '',
                qty(l.left),
                if (priced) ...[
                  number(l.unitPrice!),
                  number(l.amountOf(l.left)!),
                ],
              ],
          ],
          empty: 'Không có hàng',
          totals: [
            ('Tiền hàng', vnd(d.value)),
            if (d.vat > 0) ('VAT', vnd(d.vat)),
            ('Tổng tiền', vnd(d.grandTotal)),
            ('Đã thu', vnd(d.paid)),
          ],
          last: ('Còn phải thu', vnd(d.remaining)),
          signatures: const ['Khách hàng', 'Người bán'],
        );
      case OrderDocType.delivery:
        final b = d.batches.where((x) => x.no == batchNo).firstOrNull;
        final on = b == null
            ? d.deliveredOn ?? d.deliverOn
            : b.deliveredOn ?? b.dueOn;
        final requests = {for (final u in d.units) u.id: u.request};
        return OrderDoc(
          type: type,
          company: base,
          code: b?.docCode ?? d.code,
          sub: [if (b?.docCode != null) d.code, ?b?.name].join(' · '),
          party: [
            ('Người nhận', name),
            if (phone != null) ('Điện thoại', phone),
            if (customer?.address case final a?) ('Giao tới', a),
            ('Ngày giao', Formatters.date(on)),
          ],
          columns: const [
            (label: 'Hàng', width: null, right: false),
            (label: 'Serial', width: 62, right: false),
            (label: 'Yêu cầu', width: 80, right: false),
            (label: 'SL', width: 28, right: true),
          ],
          // Chỉ hàng trong kho: phí, dòng gõ tay không xuất kho.
          rows: [
            for (final l in d.linesOf(b?.no))
              if (l.kind != OrderLineKind.free)
                [
                  l.printName,
                  l.serial ?? '',
                  switch (requests[l.unitId]) {
                    final r? => orderEpRequestLabel(r),
                    _ => '',
                  },
                  qty(l.left),
                ],
          ],
          empty: 'Không có hàng',
          note: d.note,
          signatures: const ['Người nhận', 'Người giao', 'Thủ kho'],
        );
      case OrderDocType.warranty:
        return OrderDoc(
          type: type,
          company: base,
          code: d.code,
          party: [
            ('Khách hàng', name),
            if (phone != null) ('Điện thoại', phone),
          ],
          columns: [
            (label: Vocab.goodsCap, width: null, right: false),
            (label: 'Serial', width: 62, right: false),
            (label: 'Thời hạn', width: 46, right: false),
            (label: 'Từ ngày', width: 54, right: false),
            (label: 'Đến ngày', width: 54, right: false),
          ],
          rows: [
            for (final l in warrantyLines(d))
              [
                l.printName,
                l.serial ?? '',
                '${l.warrantyMonths} tháng',
                l.deliveredOn == null
                    ? 'Ngày giao'
                    : Formatters.date(l.deliveredOn),
                Formatters.date(l.warrantyUntil),
              ],
          ],
          empty: 'Đơn không có món nào được bảo hành',
          signatures: const ['Khách hàng', 'Đại diện công ty'],
        );
    }
  }

  /// Món còn trên đơn và loại hàng có thời hạn bảo hành.
  static List<OrderLine> warrantyLines(OrderUnits d) => [
    for (final l in d.linesOf(null))
      if (l.warrantyMonths > 0) l,
  ];

  final OrderDocType type;
  final String company;

  /// Dòng phụ dưới tên: `địa chỉ · SĐT … · MST …` (null = chưa nhập trên web).
  final String? companyLine;

  /// Byte ảnh logo công ty (null = in ô chữ cái [initial]).
  final Uint8List? logo;

  /// Mã phiếu: mã đơn, riêng phiếu xuất kho của đợt đã giao là `XK-…`.
  final String code;
  final String? sub;
  final List<(String, String)> party;
  final List<OrderDocColumn> columns;
  final List<List<String>> rows;

  /// Câu thay cho bảng không có dòng nào.
  final String empty;
  final List<(String, String)> totals;

  /// Số cần đọc nhất của khối tổng.
  final (String, String)? last;
  final String? note;
  final List<String> signatures;

  OrderDoc _with({
    required String company,
    required String? companyLine,
    required Uint8List? logo,
  }) => OrderDoc(
    type: type,
    company: company,
    code: code,
    sub: sub,
    party: party,
    columns: columns,
    rows: rows,
    empty: empty,
    totals: totals,
    last: last,
    note: note,
    signatures: signatures,
    companyLine: companyLine,
    logo: logo,
  );

  /// Gắn thông tin công ty (`/tenant/profile`): tên trên hồ sơ thắng tên
  /// phiên; thiếu hồ sơ thì giữ nguyên.
  OrderDoc branded(CompanyBrand brand) => _with(
    company: brand.profile?.name ?? company,
    companyLine: brand.profile?.slipLine,
    logo: brand.logo,
  );

  /// Bản không logo — ảnh hỏng không dựng được PDF thì in lại bằng chữ cái.
  OrderDoc withoutLogo() =>
      _with(company: company, companyLine: companyLine, logo: null);

  /// Ô chữ cái đầu phiếu khi công ty chưa có logo (#49).
  String get initial {
    final t = company.trim();
    return t.isEmpty ? 'V' : t.substring(0, 1).toUpperCase();
  }

  /// `12.500.000` (không ký hiệu — trong bảng); [vnd] thêm " ₫".
  static String number(num n) => InventoryFormat.number(n.round());

  static String vnd(num n) => Formatters.money(n, suffix: ' ₫');

  /// Số lượng: số nguyên không phần lẻ; lẻ thì dấu phẩy.
  static String qty(double q) => q == q.roundToDouble()
      ? '${q.round()}'
      : q.toString().replaceAll('.', ',');
}
