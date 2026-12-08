import 'package:flutter/material.dart';

/// Màu nhãn loại hàng (Gói ngành Đợt 2a, `02-DANH-MUC.md` §4) — đúng 6 màu
/// web `--kind-1..6` (`omni-flow/src/styles.css`), dùng làm nền ĐẶC chữ trắng
/// (đã đo tương phản chữ trắng ≥ 4.5:1). Giống nhau ở Sáng và Tối như web.
///
/// `tone` của API là 1..6; null = client tự xếp (`khoKindTone`).
abstract final class OmniKindTones {
  static const count = 6;

  static const _colors = <Color>[
    Color(0xFFB45309),
    Color(0xFF2563EB),
    Color(0xFF7C3AED),
    Color(0xFF047857),
    Color(0xFFBE185D),
    Color(0xFF475569),
  ];

  /// Nền của màu [tone] (1..6; ngoài khoảng → màu 1).
  static Color of(int tone) =>
      _colors[(tone < 1 || tone > count ? 1 : tone) - 1];

  /// Chữ trên nền [of].
  static const foreground = Color(0xFFFFFFFF);
}
