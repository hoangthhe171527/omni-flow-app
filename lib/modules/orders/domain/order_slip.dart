import 'dart:typed_data';

import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/print/company_profile.dart';
import '../../../core/utils/formatters.dart';
import '../../inventory/inventory.dart';
import 'order_lines.dart';
import 'order_units.dart';

/// Một dòng hàng trên phiếu: tên, dòng nhỏ (serial / loại hàng), số lượng,
/// thành tiền (null = người in không có quyền giá dòng).
class OrderSlipLine {
  const OrderSlipLine({
    required this.name,
    this.detail,
    this.qty = 1,
    this.amount,
  });

  final String name;
  final String? detail;
  final double qty;
  final double? amount;
}

/// Nội dung PHIẾU ĐƠN HÀNG (treo D #47–#49, mẫu theo web
/// `voucher-print-sheet.tsx`, sửa dòng thật): đầu phiếu logo (chưa có thì ô
/// chữ cái) + tên công ty + dòng địa chỉ · SĐT · MST (#49), mã đơn, ngày in · bước đơn, khách + SĐT, từng dòng có
/// serial, tổng, đã thu, còn phải thu, ba chữ ký. Mọi chữ đã định dạng sẵn ở
/// đây — lớp PDF chỉ xếp chỗ.
class OrderSlip {
  const OrderSlip({
    required this.company,
    required this.code,
    required this.date,
    required this.stage,
    required this.customerName,
    required this.lines,
    required this.total,
    required this.paid,
    this.customerPhone,
    this.companyLine,
    this.logo,
  });

  /// Dựng phiếu từ chi tiết đơn. Có `lines[]` (API treo D) thì in từng dòng
  /// đơn; API cũ thì in cây + dòng chờ.
  factory OrderSlip.of(
    OrderUnits d, {
    required String company,
    required DateTime date,
  }) {
    final lines = d.lines.isNotEmpty
        ? [for (final l in d.lines) _ofLine(l)]
        : [
            for (final u in d.units)
              OrderSlipLine(
                name: u.label.isEmpty ? '—' : u.label,
                detail: u.serial == null ? null : 'Serial ${u.serial}',
                amount: u.price,
              ),
            for (final p in d.pending)
              OrderSlipLine(
                name: p.name.isEmpty ? '—' : p.name,
                detail: p.kind.label,
                qty: p.qty.toDouble(),
                amount: p.amount,
              ),
          ];
    return OrderSlip(
      company: company.trim().isEmpty ? 'Viomni' : company.trim(),
      code: d.code,
      date: date,
      stage: d.stage.label,
      customerName: d.customerName.isEmpty ? '—' : d.customerName,
      customerPhone: d.customerPhone,
      lines: lines,
      total: d.value,
      paid: d.paid,
    );
  }

  static OrderSlipLine _ofLine(OrderLine l) {
    final each = l.unitPrice != null && l.quantity != 1
        ? '${InventoryFormat.number(l.unitPrice!.round())}/chiếc'
        : null;
    final String? detail = switch (l.kind) {
      OrderLineKind.unit => l.serial == null ? null : 'Serial ${l.serial}',
      OrderLineKind.lot => 'Đặt trước theo lô',
      OrderLineKind.lotItem => ['Hàng mới chờ lô', ?each].join(' · '),
      OrderLineKind.sku => ['Hàng mới', ?each].join(' · '),
      OrderLineKind.pick => 'Chưa chọn ${Vocab.unit}',
      OrderLineKind.free => each,
    };
    return OrderSlipLine(
      name: l.name.isEmpty ? '—' : l.name,
      detail: detail,
      qty: l.quantity,
      amount: l.amount,
    );
  }

  final String company;

  /// Dòng phụ dưới tên: `địa chỉ · SĐT … · MST …` (null = chưa nhập trên web).
  final String? companyLine;

  /// Byte ảnh logo công ty (null = in ô chữ cái [initial]).
  final Uint8List? logo;
  final String code;
  final DateTime date;

  /// Bước đơn ("Đã xác nhận").
  final String stage;
  final String customerName;
  final String? customerPhone;
  final List<OrderSlipLine> lines;
  final double total;
  final double paid;

  double get remaining => total - paid < 0 ? 0 : total - paid;

  /// Có cột Thành tiền: mọi dòng có giá.
  bool get priced => lines.isNotEmpty && lines.every((l) => l.amount != null);

  /// Gắn thông tin công ty (`/tenant/profile`) vào phiếu: tên trên hồ sơ
  /// thắng tên phiên; thiếu hồ sơ thì giữ nguyên.
  OrderSlip branded(CompanyBrand brand) {
    final p = brand.profile;
    return OrderSlip(
      company: p?.name ?? company,
      code: code,
      date: date,
      stage: stage,
      customerName: customerName,
      customerPhone: customerPhone,
      lines: lines,
      total: total,
      paid: paid,
      companyLine: p?.slipLine,
      logo: brand.logo,
    );
  }

  /// Bản không logo — ảnh hỏng không dựng được PDF thì in lại bằng chữ cái.
  OrderSlip withoutLogo() => OrderSlip(
    company: company,
    code: code,
    date: date,
    stage: stage,
    customerName: customerName,
    customerPhone: customerPhone,
    lines: lines,
    total: total,
    paid: paid,
    companyLine: companyLine,
  );

  /// Ô chữ cái đầu phiếu khi công ty chưa có logo (#49).
  String get initial {
    final t = company.trim();
    return t.isEmpty ? 'V' : t.substring(0, 1).toUpperCase();
  }

  /// Tên tệp chia sẻ: `DH-0241.pdf`.
  String get fileName =>
      '${code.replaceAll(RegExp(r'[^A-Za-z0-9_-]+'), '_')}.pdf';

  /// `12.500.000` (không ký hiệu — trong bảng); [vnd] thêm " ₫".
  static String number(num n) => InventoryFormat.number(n.round());

  static String vnd(num n) => Formatters.money(n, suffix: ' ₫');

  /// Số lượng: số nguyên không phần lẻ; lẻ thì dấu phẩy.
  static String qty(double q) => q == q.roundToDouble()
      ? '${q.round()}'
      : q.toString().replaceAll('.', ',');

  static String dmy(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/'
      '${d.month.toString().padLeft(2, '0')}/${d.year}';
}
