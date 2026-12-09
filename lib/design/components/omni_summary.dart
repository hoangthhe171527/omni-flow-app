import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../tokens/tokens.dart';
import 'omni_row_actions.dart';
import 'omni_top_bar.dart' show OmniBesideSearch;

/// Một số phụ dưới khối tổng: giá trị đậm 15 trên, nhãn 12 xám dưới.
class OmniTotalStat {
  const OmniTotalStat({
    required this.value,
    required this.label,
    this.warning = false,
    this.positive = false,
    this.active = false,
    this.onTap,
    this.flex = 1,
    this.key,
  });

  final String value;
  final String label;

  /// Tô giá trị màu cảnh báo (vd tồn lâu > 0).
  final bool warning;

  /// Tô giá trị màu thành công (vd lãi gộp dương) — chữ, không nền.
  final bool positive;

  /// Đang là bộ lọc của màn: giá trị màu chính.
  final bool active;
  final VoidCallback? onTap;
  final int flex;
  final Key? key;
}

/// Khối tổng (spec phong cách iOS §3.4): thẻ trắng bo 16, nhãn 13 xám, số tiền
/// 30/800 — số lớn nhất màn, không bao giờ cắt (co lại thay vì `…`). Số phụ
/// ở dưới, cách bằng một đường kẻ.
class OmniTotalCard extends StatelessWidget {
  const OmniTotalCard({
    super.key,
    required this.label,
    required this.amount,
    this.trailingLabel,
    this.child,
    this.aside,
    this.stats = const [],
    this.amountKey,
    this.onTap,
    this.semanticsLabel,
    this.header,
    this.more,
  });

  /// Hàng đầu thẻ, trên nhãn — thường [OmniPeriodBar] "Tháng 12/2026 ⌄ ‹ ›"
  /// (Lọc gọn, duyệt 09/12/2026: tháng nằm ở đầu thẻ tổng, không thành hàng
  /// chip riêng).
  final Widget? header;

  /// Nút thao tác của đối tượng (thường ⋮ 44×44) ở cuối hàng nhãn — thẻ đầu
  /// màn chi tiết (Header sạch, duyệt 09/12/2026: thao tác của một khối nằm ở
  /// đầu khối đó, không trên thanh trên).
  final Widget? more;

  /// Chạm cả khối (vd mở Ghi thu — "tiền chạm để sửa"). Có [stats] chạm được
  /// riêng thì để null.
  final VoidCallback? onTap;
  final String? semanticsLabel;

  final String label;

  /// Chữ nhỏ bên phải hàng nhãn (vd "4 đơn", "2/5 cây xong").
  final String? trailingLabel;
  final String amount;
  final Key? amountKey;

  /// Thứ nằm ngay dưới số tiền (vd vạch tiến độ).
  final Widget? child;

  /// Hình nhỏ đặt CẠNH số chính (vd [OmniSplitRing] 44) — không thêm chiều
  /// cao thẻ; dùng khi màn có nút + (khối tổng thấp thì không đè dòng cuối).
  final Widget? aside;
  final List<OmniTotalStat> stats;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final muted = TextStyle(
      fontSize: 13,
      height: 1.4,
      fontWeight: FontWeight.w500,
      color: scheme.onSurfaceVariant,
    );
    final card = DecoratedBox(
      // `shadow-card` — cùng bóng với `OmniGroupSection`.
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        boxShadow: OmniShadows.groupOf(context),
      ),
      child: Material(
        color: scheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: MediaQuery.highContrastOf(context)
              ? BorderSide(color: scheme.outlineVariant)
              : BorderSide.none,
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(onTap: onTap, child: _body(context, scheme, muted)),
      ),
    );
    if (onTap == null && semanticsLabel == null) return card;
    return Semantics(button: onTap != null, label: semanticsLabel, child: card);
  }

  Widget _body(BuildContext context, ColorScheme scheme, TextStyle muted) =>
      Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          header != null ? 6 : (more != null ? 4 : 14),
          16,
          16,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (header case final h?) ...[h, const SizedBox(height: 2)],
            Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: muted,
                  ),
                ),
                if (trailingLabel case final t?) ...[
                  const SizedBox(width: 12),
                  Text(t, maxLines: 1, style: muted),
                ],
                if (more case final m?) ...[
                  const SizedBox(width: OmniSpacing.xs),
                  Transform.translate(
                    offset: const Offset(OmniRowActions.slack, 0),
                    child: OmniBesideSearch(child: m),
                  ),
                ],
              ],
            ),
            // `money-hero` 32/700, KHÔNG thu nhỏ (Chuẩn Mobile UI: số đủ, không
            // cắt, không FittedBox). Vừa một dòng thì một dòng; không vừa (chữ
            // hệ thống phóng to) thì xuống dòng ở dấu ngăn nghìn — số vẫn đủ.
            Row(
              children: [
                Expanded(
                  child: _HeroAmount(
                    amount: amount,
                    amountKey: amountKey,
                    style: OmniType.moneyHero.copyWith(
                      height: 1.25,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
                if (aside case final a?) ...[const SizedBox(width: 12), a],
              ],
            ),
            if (child case final c?) ...[const SizedBox(height: 12), c],
            if (stats.isNotEmpty) ...[
              const SizedBox(height: 12),
              Divider(
                height: 1,
                thickness: 1,
                color: scheme.outlineVariant.withValues(alpha: .7),
              ),
              const SizedBox(height: 10),
              // ≤ 3 số: một hàng. Từ 4 số: lưới 2 cột — bốn cột trên 390
              // cắt nhãn ("Đã chốt đ…"), mà nhãn và số không được cắt.
              for (final (r, row) in _rows(stats).indexed) ...[
                if (r > 0) const SizedBox(height: 10),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (var i = 0; i < row.length; i++) ...[
                      if (i > 0) const SizedBox(width: 12),
                      Expanded(
                        flex: _grid(stats) ? 1 : row[i]!.flex,
                        child: row[i] == null
                            ? const SizedBox.shrink()
                            : _Stat(stat: row[i]!),
                      ),
                    ],
                  ],
                ),
              ],
            ],
          ],
        ),
      );
}

/// Số của [OmniTotalCard] (số chính và số phụ): giữ nguyên cỡ, không giới hạn
/// dòng — thay `FittedBox` từng thu số nhỏ lại. Thường vừa một dòng; chỉ khi
/// không vừa (chữ hệ thống phóng to) Flutter tự ngắt số dài sang dòng sau —
/// số vẫn đủ, vẫn là MỘT chuỗi (trình đọc màn hình, tìm kiếm, test đọc nguyên).
class _HeroAmount extends StatelessWidget {
  const _HeroAmount({
    required this.amount,
    required this.style,
    this.amountKey,
  });

  final String amount;
  final TextStyle style;
  final Key? amountKey;

  @override
  Widget build(BuildContext context) => omniMoneyText(
    amount,
    style: style,
    key: amountKey,
    unitColor: Theme.of(context).colorScheme.onSurfaceVariant,
  );
}

/// Hàng số của [OmniTotalCard]: ≤ 3 số một hàng; nhiều hơn thì lưới 2 cột
/// (ô trống cuối giữ cột thẳng).
List<List<OmniTotalStat?>> _rows(List<OmniTotalStat> stats) {
  if (!_grid(stats)) return [stats];
  return [
    for (var i = 0; i < stats.length; i += 2)
      [stats[i], i + 1 < stats.length ? stats[i + 1] : null],
  ];
}

/// Xếp lưới 2 cột khi một hàng không đủ chỗ: từ 4 số, hoặc 3 số mà có số dài
/// hơn 10 ký tự (vd "199.434.000đ") — ba cột trên 390 làm số gãy giữa chừng.
bool _grid(List<OmniTotalStat> stats) =>
    stats.length > 3 ||
    (stats.length == 3 && stats.any((s) => s.value.length > 10));

class _Stat extends StatelessWidget {
  const _Stat({required this.stat});
  final OmniTotalStat stat;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // Đang chọn = mực đậm hơn (D12), không màu nhấn: số không phải nút.
    final color = stat.active
        ? scheme.onSurface
        : stat.warning
        ? OmniColors.warningTextOf(context)
        : stat.positive
        ? OmniColors.successTextOf(context)
        : scheme.onSurface;
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        // `stat` 15/600 — không thu nhỏ, hẹp thì xuống dòng ở dấu ngăn nghìn.
        _HeroAmount(
          amount: stat.value,
          style: OmniType.money.copyWith(
            height: 1.4,
            color: color,
            fontWeight: stat.active ? FontWeight.w700 : null,
          ),
        ),
        Text(
          stat.label,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 12,
            height: 1.4,
            color: scheme.onSurfaceVariant,
          ),
        ),
      ],
    );
    if (stat.onTap == null) {
      return Semantics(
        key: stat.key,
        label: '${stat.label}: ${stat.value}',
        excludeSemantics: true,
        child: body,
      );
    }
    return Semantics(
      key: stat.key,
      button: true,
      selected: stat.active,
      label: '${stat.label}: ${stat.value}',
      excludeSemantics: true,
      child: InkWell(
        onTap: stat.onTap,
        borderRadius: BorderRadius.circular(8),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          // Căn trên: thẳng hàng với số phụ không chạm được bên cạnh.
          child: Align(alignment: Alignment.topLeft, child: body),
        ),
      ),
    );
  }
}

/// Dòng có số tiền (spec §3.4 "Danh sách"): hai hàng — tên 15/600 (tối đa 2
/// dòng) + số tiền 15/600 (không cắt) / dòng phụ 14 xám + nhãn trạng thái.
/// Đặt trong [OmniGroupSection] với `dividerIndent: 16` (hoặc 16 + đầu dòng).
class OmniMoneyRow extends StatelessWidget {
  const OmniMoneyRow({
    super.key,
    required this.title,
    this.amount,
    this.subtitle,
    this.status,
    this.leading,
    this.onTap,
    this.onLongPress,
    this.selected = false,
    this.semanticsLabel,
    this.amountColor,
    this.struck = false,
    this.subtitleMaxLines = 1,
  });

  final String title;

  /// Số dòng tối đa của dòng phụ — 2 khi dòng phụ mang ngày / số không được
  /// cắt (vd "mã · cây · hẹn 05/12" cạnh nhãn trạng thái).
  final int subtitleMaxLines;

  /// Dòng đã huỷ (đơn huỷ): tên + số gạch ngang, màu phụ — vẫn đọc được,
  /// không tính vào tổng nhóm.
  final bool struck;

  /// Số tiền bên phải tên. `null` thì [status] lên hàng tên.
  final String? amount;

  /// Màu số tiền khi khác mực — chỉ cho tiền TRỪ / phạt (đỏ nguy hiểm).
  final Color? amountColor;
  final Widget? subtitle;
  final Widget? status;
  final Widget? leading;
  final VoidCallback? onTap;

  /// Chạm giữ — vào chế độ chọn nhiều (Tồn kho). Luôn có lối hiện song song
  /// (nút "Chọn") vì cử chỉ không tự lộ ra.
  final VoidCallback? onLongPress;

  /// Đang được chọn (chế độ chọn nhiều): nền xanh nhạt + dấu ✓ cuối dòng.
  final bool selected;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final titleText = Text(
      title,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      // `row-title` 15/600.
      style: OmniType.listTitle.copyWith(
        color: struck ? scheme.onSurfaceVariant : scheme.onSurface,
        decoration: struck ? TextDecoration.lineThrough : null,
      ),
    );
    final top = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: titleText),
        if (amount case final a?) ...[
          const SizedBox(width: 12),
          omniMoneyText(
            a,
            unitColor: scheme.onSurfaceVariant,
            maxLines: 1,
            softWrap: false,
            // `row-money` 15/600 — không cắt, không thu nhỏ.
            style: OmniType.money.copyWith(
              height: 1.4,
              color: struck
                  ? scheme.onSurfaceVariant
                  : amountColor ?? scheme.onSurface,
              decoration: struck ? TextDecoration.lineThrough : null,
            ),
          ),
        ] else if (status case final s?) ...[
          const SizedBox(width: 12),
          Padding(padding: const EdgeInsets.only(top: 1), child: s),
        ],
      ],
    );
    final hasSecond = subtitle != null || (amount != null && status != null);
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        top,
        if (hasSecond) ...[
          const SizedBox(height: 3),
          Row(
            children: [
              Expanded(
                child: DefaultTextStyle.merge(
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.4,
                    color: scheme.onSurfaceVariant,
                    fontFeatures: OmniType.tabular,
                  ),
                  maxLines: subtitleMaxLines,
                  overflow: TextOverflow.ellipsis,
                  child: subtitle ?? const SizedBox.shrink(),
                ),
              ),
              if (amount != null && status != null) ...[
                const SizedBox(width: 12),
                status!,
              ],
            ],
          ),
        ],
      ],
    );
    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            if (leading case final l?) ...[l, const SizedBox(width: 12)],
            Expanded(child: content),
            if (selected) ...[
              const SizedBox(width: 10),
              Icon(LucideIcons.check, size: 20, color: scheme.primary),
            ],
          ],
        ),
      ),
    );
    return Semantics(
      button: onTap != null,
      selected: selected,
      label: semanticsLabel,
      // Đang chọn = dấu ✓ cuối dòng; không tô nền dòng màu nhấn.
      child: onTap == null && onLongPress == null
          ? row
          : InkWell(onTap: onTap, onLongPress: onLongPress, child: row),
    );
  }
}

/// Số tiền có ký hiệu "đ" NHỎ và NHẠT (lớp premium, Chuẩn Mobile UI): số giữ
/// nguyên cỡ và đủ, chỉ ký hiệu đơn vị thu 0.7em màu phụ. Vẫn là MỘT Text
/// (Text.rich) — tìm kiếm, test, trình đọc màn hình đọc nguyên chuỗi.
/// Nhận cả "₫" (Kho mới, rà soát 01/12/2026 câu 20: "12.500.000 ₫").
Widget omniMoneyText(
  String amount, {
  required TextStyle style,
  required Color unitColor,
  Key? key,
  int? maxLines,
  bool? softWrap,
}) {
  final i = amount.endsWith('đ') || amount.endsWith('₫')
      ? amount.length - 1
      : -1;
  if (i <= 0) {
    return Text(
      amount,
      key: key,
      style: style,
      maxLines: maxLines,
      softWrap: softWrap,
    );
  }
  return Text.rich(
    TextSpan(
      children: [
        TextSpan(text: amount.substring(0, i)),
        TextSpan(
          text: amount.substring(i),
          style: TextStyle(
            fontSize: (style.fontSize ?? 15) * .7,
            fontWeight: FontWeight.w600,
            color: unitColor,
          ),
        ),
      ],
    ),
    key: key,
    style: style,
    maxLines: maxLines,
    softWrap: softWrap,
  );
}
