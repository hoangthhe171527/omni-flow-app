import 'package:flutter/material.dart';

import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../domain/inventory_format.dart';
import '../../domain/kho_moi_models.dart';

/// Mẩu chữ dùng chung của các màn Kho mới (artifact `kho.html` › App).
abstract final class KhoUi {
  /// Tiền đủ số, ký hiệu "₫" sau số (câu 20): `38.500.000 ₫`.
  static String vnd(num? n) =>
      n == null ? '—' : '${InventoryFormat.number(n)} ₫';

  static String units(int n) => '${InventoryFormat.number(n)} cây';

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
