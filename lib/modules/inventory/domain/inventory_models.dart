import 'package:flutter/foundation.dart';

import '../../../core/utils/json.dart';

/// Tình trạng cây. `null` trên dây = "Chưa kiểm".
enum UnitCondition {
  sealed('sealed', 'Nguyên thùng'),
  refurbishing('refurbishing', 'Đang làm'),
  ready('ready', 'Sẵn sàng'),
  defective('defective', 'Lỗi'),
  missing('missing', 'Không thấy');

  const UnitCondition(this.wire, this.label);

  final String wire;
  final String label;

  static const noneLabel = 'Chưa kiểm';

  static UnitCondition? parse(String? raw) {
    for (final c in values) {
      if (c.wire == raw) return c;
    }
    return null;
  }

  static String labelOf(UnitCondition? c) => c?.label ?? noneLabel;
}

@immutable
class MoneyAccount {
  const MoneyAccount({required this.id, required this.name, this.cash = false});

  factory MoneyAccount.fromJson(Map<String, dynamic> j) => MoneyAccount(
    id: j.strOr('id', ''),
    name: j.strOr('name', ''),
    cash: j['kind'] == 'cash',
  );

  final String id;
  final String name;

  /// Quỹ tiền mặt (`kind: cash`).
  final bool cash;
}
