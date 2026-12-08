import 'package:flutter/material.dart';

import '../../../../core/domain/industry_vocabulary.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/utils/fx_money.dart';
import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../domain/inventory_format.dart';
import '../../domain/kho_moi_models.dart';

/// Mẩu chữ dùng chung của các màn Kho mới (artifact `kho.html` › App).
abstract final class KhoUi {
  /// Tiền đủ số như mọi màn app (`Formatters.vnd`, KHO-2 thống nhất):
  /// `38.500.000đ`.
  static String vnd(num? n) => Formatters.money(n);

  static String units(int n) => '${InventoryFormat.number(n)} ${Vocab.unit}';

  /// Tiền Yên đủ số: `560.000 ¥`.
  static String yen(num? n) =>
      n == null ? '—' : '${InventoryFormat.number(n)} ¥';

  /// Tiền ngoại tệ của lô / cây đủ số (đa ngành Đợt 4): JPY y hệt [yen],
  /// mã khác `1.234,56 USD` ([n] là đơn vị nhỏ); thiếu mã = JPY.
  static String fx(num? n, String? currency) {
    if (FxMoney.isLegacy(currency)) return yen(n);
    return n == null ? '—' : FxMoney.format(n, currency);
  }

  /// Tổng theo từng ngoại tệ (không cộng lẫn mã — đa ngành Đợt 4): JPY trước,
  /// mã khác theo ABC, nối ` · `; bỏ mã có số 0 khi còn mã khác. Rỗng → `0 ¥`
  /// (như bản cũ).
  static String fxTotals(Map<String, num> byCurrency) {
    final keys = [
      for (final e in byCurrency.entries)
        if (e.value != 0 || byCurrency.length == 1) e.key,
    ];
    if (keys.isEmpty) return yen(0);
    keys.sort((a, b) {
      if (a == b) return 0;
      if (FxMoney.isLegacy(a)) return -1;
      if (FxMoney.isLegacy(b)) return 1;
      return a.compareTo(b);
    });
    return [for (final k in keys) fx(byCurrency[k], k)].join(' · ');
  }

  /// Tỉ lệ ₫/¥ luôn hai số lẻ (câu 20): `190,00`, `206,67`.
  static String rate(num? n) {
    if (n == null || !n.isFinite) return '—';
    final s = n.toStringAsFixed(2).split('.');
    return '${InventoryFormat.number(int.parse(s[0]))},${s[1]}';
  }

  /// Còn trả NCC của một lô (quyết định #10): `378.000 ¥` · `Trả trước
  /// 50.000 ¥` · `Đã trả đủ`; null khi không có quyền giá vốn.
  static String? due(num? due, [String? currency]) {
    if (due == null) return null;
    if (due > 0) return fx(due, currency);
    if (due < 0) return 'Trả trước ${fx(-due, currency)}';
    return 'Đã trả đủ';
  }

  /// Màu của [due]: trả trước xanh lá (tiền đã ra trước), đã trả đủ xám, còn
  /// nợ mực.
  static Color? dueColor(BuildContext context, num? due) {
    if (due == null || due > 0) return null;
    return due < 0
        ? OmniColors.successTextOf(context)
        : Theme.of(context).colorScheme.onSurfaceVariant;
  }

  static String pieces(int n) => '${InventoryFormat.number(n)} chiếc';

  /// `2026-11-25` → `25/11`.
  static String dayMonth(String? iso) {
    if (iso == null || iso.length < 10) return '';
    return '${iso.substring(8, 10)}/${iso.substring(5, 7)}';
  }

  /// Nhãn tân trang: Chờ làm / Chưa tạo xám, Đang làm xanh, Sẵn sàng xanh lá,
  /// Lỗi đỏ (artifact `.pill gray|blue|grn|red`).
  static OmniTone workTone(KhoWork w) => switch (w) {
    KhoWork.none || KhoWork.todo => OmniTone.neutral,
    KhoWork.doing => OmniTone.info,
    KhoWork.done => OmniTone.success,
    KhoWork.issue => OmniTone.danger,
  };

  /// Dòng phụ của cây: `serial · lô · N ngày` — cây khách trả ghi
  /// `khách trả 25/11` (ngày tồn tính từ ngày trả, câu 2); quá ngưỡng tồn lâu
  /// của loại thì số ngày màu cảnh báo.
  static Widget unitSubtitle(BuildContext context, KhoUnit u) {
    final head = [
      if (u.serial.isEmpty) 'Chưa có serial' else u.serial,
      if (u.returned)
        'khách trả ${dayMonth(u.returnedAt)}'
      else if (u.lotText != null)
        u.lotText!,
      '',
    ].join(' · ');
    final days = u.days == null ? 'chưa có ngày' : '${u.days} ngày';
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(text: head),
          TextSpan(
            text: days,
            style: u.aged
                ? TextStyle(
                    color: OmniColors.warningTextOf(context),
                    fontWeight: FontWeight.w600,
                  )
                : null,
          ),
        ],
      ),
      style: TextStyle(fontFeatures: OmniType.tabular),
      // Lô dài thì xuống dòng — không cắt mất số ngày tồn.
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
    );
  }
}
