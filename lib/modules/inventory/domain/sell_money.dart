import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'kho_models.dart' show KhoSale, KhoUnit;

/// Tiền của tấm Bán / Đặt trước (Tạo đơn 9 bổ sung, artifact app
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

  /// "Đã gồm VAT": giá gõ là giá khách trả; máy tách mỗi đơn giá về giá
  /// chưa VAT lúc lưu, phần chênh là VAT (`vat_mode: custom`) — tổng thanh
  /// toán đúng bằng tổng giá đã gõ.
  static VatSplit splitVatIncluded(
    List<({int price, int qty})> lines, [
    int rate = vatInclRate,
  ]) {
    final nets = [for (final l in lines) netOfGross(l.price, rate)];
    var gross = 0;
    var goods = 0;
    for (final (i, l) in lines.indexed) {
      gross += l.price * l.qty;
      goods += nets[i] * l.qty;
    }
    return VatSplit(nets: nets, goods: goods, vat: gross - goods, gross: gross);
  }

  /// Cảnh báo giá một dòng: dưới giá vốn (khi xem được vốn) nặng hơn dưới
  /// giá sàn.
  static PriceFlag? priceFlag(int? price, num? floor, num? cost) {
    if (price == null || price <= 0) return null;
    if (cost != null && cost > 0 && price < cost) return PriceFlag.belowCost;
    if (floor != null && floor > 0 && price < floor) {
      return PriceFlag.belowFloor;
    }
    return null;
  }

  /// Công nợ sau đơn so với hạn mức; hạn mức trống / 0 = không giới hạn.
  static ({bool over, int after}) creditCheck(int? debt, int? limit, int add) {
    final after = math.max<int>(0, debt ?? 0) + math.max<int>(0, add);
    return (over: limit != null && limit > 0 && after > limit, after: after);
  }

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
      } else {
        add.add(u);
      }
    }
    return (add: add, skip: skip);
  }
}

@immutable
class VatSplit {
  const VatSplit({
    required this.nets,
    required this.goods,
    required this.vat,
    required this.gross,
  });

  /// Đơn giá chưa VAT theo thứ tự dòng.
  final List<int> nets;

  /// Tiền hàng chưa VAT (= giá trị đơn).
  final int goods;
  final int vat;

  /// Tổng giá đã gõ (= tổng thanh toán).
  final int gross;
}

enum PriceFlag {
  belowCost('Dưới giá vốn'),
  belowFloor('Dưới giá sàn');

  const PriceFlag(this.label);
  final String label;
}

enum PasteSkipWhy {
  missing('không có trong kho'),
  held('đã giữ cho đơn khác'),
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
