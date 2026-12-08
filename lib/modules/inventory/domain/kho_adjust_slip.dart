import 'package:flutter/foundation.dart';

import '../../../core/print/company_profile.dart';
import '../../../core/utils/formatters.dart';
import 'inventory_format.dart';
import 'kho_adjust_models.dart';

/// Một dòng của phiếu in: tên, serial, loại, SL, giá vốn dòng (null = người
/// in thiếu `kho.cost` — bỏ cả cột).
@immutable
class KhoAdjustSlipLine {
  const KhoAdjustSlipLine({
    required this.name,
    this.serial = '',
    this.kind = '',
    this.qty = 1,
    this.cost,
  });

  final String name;
  final String serial;
  final String kind;
  final int qty;
  final double? cost;
}

/// Nội dung PHIẾU ĐIỀU CHỈNH khổ A4, theo web `AdjustPrintDialog`
/// (`adjust-doc.tsx`, thiết kế `adjSheet` + `adjDoc`, PR web #209): đầu là
/// tên + địa chỉ công ty; tiêu đề "Biên bản thanh lý hàng hoá" (thanh lý)
/// hoặc "Phiếu xuất kho điều chỉnh"; dòng ngày + số; Lý do, Kho (nhiều kho),
/// Người mua + Số tiền thu về (thanh lý), Ghi chú; bảng STT · Tên hàng ·
/// Serial · Loại · SL · Giá vốn (khi có `kho.cost`) + dòng Cộng; ô ký (thanh lý
/// có Người mua). Mọi chữ định dạng sẵn ở đây — lớp PDF chỉ xếp chỗ.
@immutable
class KhoAdjustSlip {
  const KhoAdjustSlip({
    required this.company,
    required this.code,
    required this.date,
    required this.liquidated,
    required this.info,
    required this.lines,
    this.address,
    this.logo,
  });

  /// Dựng phiếu từ chi tiết phiếu điều chỉnh. [kindName] tra tên loại theo id
  /// (`/kho/meta` → kinds); [warehouse] = tên kho khi công ty nhiều kho.
  factory KhoAdjustSlip.of(
    KhoAdjustDoc d, {
    required String company,
    required String Function(String kindId) kindName,
    String? warehouse,
    String today = '',
  }) {
    final lines = [
      for (final l in d.lines)
        KhoAdjustSlipLine(
          name: l.name,
          serial: l.serial,
          // Cây: tên loại; hàng mới (qty_lines, không unit_id): "Hàng mới".
          kind: l.unitId == null ? 'Hàng mới' : kindName(l.kindId),
          qty: l.qty,
          cost: l.total,
        ),
    ];
    final priced = lines.isNotEmpty && lines.every((l) => l.cost != null);
    return KhoAdjustSlip(
      company: company.trim().isEmpty ? 'Viomni' : company.trim(),
      code: d.code,
      date: d.date.isEmpty ? today : d.date,
      liquidated: d.liquidated,
      info: [
        ('Lý do', d.reasonLabel),
        if ((warehouse ?? '').trim().isNotEmpty) ('Kho', warehouse!.trim()),
        if (d.liquidated) ...[
          ('Người mua', (d.buyer ?? '').trim()),
          ('Số tiền thu về', d.amount > 0 ? vnd(d.amount) : ''),
        ],
        ('Ghi chú', (d.note ?? '').trim()),
      ],
      lines: priced
          ? lines
          : [
              for (final l in lines)
                KhoAdjustSlipLine(
                  name: l.name,
                  serial: l.serial,
                  kind: l.kind,
                  qty: l.qty,
                ),
            ],
    );
  }

  final String company;

  /// Địa chỉ công ty dưới tên (null = chưa nhập trên web).
  final String? address;

  /// Byte ảnh logo công ty (null = ô chữ cái).
  final Uint8List? logo;
  final String code;

  /// Ngày phiếu `Y-m-d`.
  final String date;
  final bool liquidated;

  /// Bảng thông tin (nhãn, giá trị) — giá trị trống vẫn in dòng để viết tay.
  final List<(String, String)> info;
  final List<KhoAdjustSlipLine> lines;

  String get title =>
      liquidated ? 'Biên bản thanh lý hàng hoá' : 'Phiếu xuất kho điều chỉnh';

  /// "Ngày 03 tháng 12 năm 2026 · Số: DC-0042".
  String get dateLine {
    final p = date.length >= 10 ? date.substring(0, 10).split('-') : null;
    final (y, m, dd) = p != null && p.length == 3
        ? (p[0], p[1], p[2])
        : ('', '', '');
    return 'Ngày $dd tháng $m năm $y · Số: $code';
  }

  /// Có cột Giá vốn: mọi dòng có giá (người in có `kho.cost`).
  bool get priced => lines.isNotEmpty && lines.every((l) => l.cost != null);

  int get totalQty => lines.fold(0, (s, l) => s + l.qty);

  double get totalCost => lines.fold(0, (s, l) => s + (l.cost ?? 0));

  List<String> get signatures => liquidated
      ? const ['Người lập', 'Thủ kho', 'Người mua', 'Giám đốc']
      : const ['Người lập', 'Thủ kho', 'Giám đốc'];

  /// Tên tệp chia sẻ: `bien-ban-thanh-ly-DC-0042.pdf` /
  /// `phieu-dieu-chinh-DC-0042.pdf` (như web).
  String get fileName {
    final safe = code.replaceAll(RegExp(r'[^A-Za-z0-9_-]+'), '_');
    return '${liquidated ? 'bien-ban-thanh-ly' : 'phieu-dieu-chinh'}-$safe.pdf';
  }

  String get initial {
    final t = company.trim();
    return t.isEmpty ? 'V' : t.substring(0, 1).toUpperCase();
  }

  /// Gắn thông tin công ty (`/tenant/profile`): tên hồ sơ thắng tên phiên,
  /// địa chỉ + logo nếu có.
  KhoAdjustSlip branded(CompanyBrand brand) {
    final p = brand.profile;
    return KhoAdjustSlip(
      company: p?.name ?? company,
      address: p?.address,
      logo: brand.logo,
      code: code,
      date: date,
      liquidated: liquidated,
      info: info,
      lines: lines,
    );
  }

  KhoAdjustSlip withoutLogo() => KhoAdjustSlip(
    company: company,
    address: address,
    code: code,
    date: date,
    liquidated: liquidated,
    info: info,
    lines: lines,
  );

  /// `12.500.000` (trong bảng); [vnd] thêm " ₫".
  static String number(num n) => InventoryFormat.number(n.round());

  static String vnd(num n) => Formatters.money(n, suffix: ' ₫');
}
