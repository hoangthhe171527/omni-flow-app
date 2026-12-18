import 'package:flutter/foundation.dart';

import 'kho_models.dart' show KhoSale, KhoUnit;

/// Serial và tiền của Tạo đơn (Tạo đơn 9 bổ sung, artifact app
/// UtmaPq5rFSWZqMFMMxcipk đã duyệt 11/12/2026). Hàm thuần, cùng công thức với
/// web `kho/domain/sell-money.ts`; số tiền là đồng nguyên.
abstract final class SellMoney {
  /// Thuế suất "Đã gồm VAT" (cùng mức 8% của "Mặc định 8%").
  static const vatInclRate = 8;

  /// Số serial tối đa một lượt "Thêm nhiều cây" (trần API
  /// `GET /kho/units?serials=`).
  static const maxSerials = 100;

  /// Đơn giá chưa VAT từ giá khách trả đã gồm VAT, làm tròn đồng.
  static int netOfGross(int gross, [int rate = vatInclRate]) =>
      (gross * 100 / (100 + rate)).round();

  /// Serial dán vào (phẩy, chấm phẩy, khoảng trắng, xuống dòng) — bỏ trùng
  /// theo chữ hoa, giữ thứ tự.
  static List<String> parseSerials(String text) {
    final seen = <String>{};
    final out = <String>[];
    for (final s in text.split(RegExp(r'[\s,;]+'))) {
      final t = s.trim();
      if (t.isEmpty || !seen.add(t.toUpperCase())) continue;
      out.add(t);
    }
    return out;
  }

  /// Khoá so serial — cùng ý `serial_key` của API (bỏ khoảng trắng, không
  /// phân biệt hoa thường).
  static String serialKey(String s) =>
      s.replaceAll(RegExp(r'\s+'), '').toUpperCase();

  /// Chia kết quả tra serial thành cây thêm được và serial bỏ qua (kèm lý
  /// do).
  static PastedSerials sortPasted(
    List<String> serials,
    List<KhoUnit> found,
    Set<String> inCart,
  ) {
    final byKey = {for (final u in found) serialKey(u.serial): u};
    final add = <KhoUnit>[];
    final skip = <PasteSkip>[];
    for (final s in serials) {
      final u = byKey[serialKey(s)];
      if (u == null) {
        skip.add((serial: s, why: PasteSkipWhy.missing));
      } else if (inCart.contains(u.id)) {
        skip.add((serial: s, why: PasteSkipWhy.inCart));
      } else if (u.sale != KhoSale.available) {
        skip.add((serial: s, why: PasteSkipWhy.held));
      } else if (u.faultNote != null) {
        skip.add((serial: s, why: PasteSkipWhy.faulty));
      } else if (u.transitDocId != null) {
        skip.add((serial: s, why: PasteSkipWhy.transit));
      } else if (u.priceDocId != null) {
        skip.add((serial: s, why: PasteSkipWhy.awaitingPrice));
      } else {
        add.add(u);
      }
    }
    return (add: add, skip: skip);
  }
}

enum PasteSkipWhy {
  missing('không có trong kho'),
  held('đã giữ cho đơn khác'),
  faulty('đang có lỗi'),
  transit('đang chuyển kho'),
  awaitingPrice('chưa có giá nhập'),
  inCart('đã có trong đơn');

  const PasteSkipWhy(this.label);
  final String label;
}

typedef PasteSkip = ({String serial, PasteSkipWhy why});
typedef PastedSerials = ({List<KhoUnit> add, List<PasteSkip> skip});

/// Một "Dòng khác" (phí, phụ kiện gõ tay — không chạm kho): `free_lines[]`
/// của `POST /orders/from-units` và body `POST /orders/{id}/extra-lines`.
@immutable
class SellExtra {
  const SellExtra({
    required this.name,
    required this.qty,
    required this.unitPrice,
    this.unitCost,
  });

  factory SellExtra.fromJson(Map<String, dynamic> j) => SellExtra(
    name: '${j['name'] ?? ''}',
    qty: (j['qty'] as num?)?.toInt() ?? 1,
    unitPrice: (j['unit_price'] as num?)?.round() ?? 0,
    unitCost: (j['unit_cost'] as num?)?.round(),
  );

  final String name;
  final int qty;
  final int unitPrice;

  /// Giá vốn một đơn vị (tuỳ chọn, chỉ người xem được vốn nhập).
  final int? unitCost;

  int get amount => qty * unitPrice;

  SellExtra withPrice(int price) =>
      SellExtra(name: name, qty: qty, unitPrice: price, unitCost: unitCost);

  Map<String, Object?> toJson() => {
    'name': name.trim(),
    'qty': qty,
    'unit_price': unitPrice,
    'unit_cost': ?unitCost,
  };
}
