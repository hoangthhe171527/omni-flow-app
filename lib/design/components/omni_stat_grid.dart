import 'package:flutter/material.dart';

import '../tokens/tokens.dart';
import 'omni_card.dart';
import 'omni_status_chip.dart';

/// Một ô số của [OmniStatGrid].
class OmniGridStat {
  const OmniGridStat({
    required this.label,
    required this.value,
    this.tone = OmniTone.neutral,
    this.hint,
    this.key,
  });

  /// Nhãn đúng chữ web — được xuống 2 dòng, không bao giờ cắt.
  final String label;

  /// Dòng phụ nhỏ dưới số (web `StatCard.hint`, vd "Trung bình 11,5 ngày mỗi
  /// cây" của Năng suất xưởng) — được xuống 2 dòng.
  final String? hint;

  /// Số hoặc tiền đủ số (`12.500.000đ`): một dòng, chật thì thu nhỏ chữ chứ
  /// không cắt.
  final String value;

  /// Màu chữ của số: đỏ (quá hạn), cam (chưa thu, chưa hẹn), xanh lá; mặc
  /// định chữ thường.
  final OmniTone tone;
  final Key? key;
}

/// Lưới 2 × 2 ô số đầu màn danh sách (artifact Công việc `.tiles` / `.tl4`,
/// duyệt 07/12/2026): Việc lẻ, Phiếu dịch vụ, Giao hàng — bốn ô số của API
/// như `StatGrid` web. Mỗi hàng cao bằng ô cao nhất (nhãn 2 dòng).
class OmniStatGrid extends StatelessWidget {
  const OmniStatGrid({super.key, required this.stats});

  final List<OmniGridStat> stats;

  @override
  Widget build(BuildContext context) {
    final rows = <List<OmniGridStat>>[
      for (var i = 0; i < stats.length; i += 2)
        stats.sublist(i, i + 2 > stats.length ? stats.length : i + 2),
    ];
    return Column(
      children: [
        for (var r = 0; r < rows.length; r++) ...[
          if (r > 0) const SizedBox(height: OmniSpacing.sm),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var c = 0; c < 2; c++) ...[
                  if (c > 0) const SizedBox(width: OmniSpacing.sm),
                  Expanded(
                    child: c < rows[r].length
                        ? _Tile(stat: rows[r][c])
                        : const SizedBox.shrink(),
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.stat});

  final OmniGridStat stat;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = switch (stat.tone) {
      OmniTone.danger => OmniColors.dangerTextOf(context),
      OmniTone.warning => OmniColors.warningTextOf(context),
      OmniTone.success => OmniColors.successTextOf(context),
      OmniTone.info => scheme.primary,
      OmniTone.neutral => scheme.onSurface,
    };
    return Semantics(
      key: stat.key,
      container: true,
      label: ['${stat.label}: ${stat.value}', ?stat.hint].join(', '),
      excludeSemantics: true,
      child: OmniCard(
        padding: const EdgeInsets.symmetric(
          horizontal: OmniSpacing.md,
          vertical: OmniSpacing.sm + OmniSpacing.xxs,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              stat.label,
              maxLines: 2,
              style: OmniType.caption.copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: OmniSpacing.xxs),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                stat.value,
                maxLines: 1,
                softWrap: false,
                style: OmniType.section.copyWith(
                  color: color,
                  fontWeight: FontWeight.w700,
                  fontFeatures: OmniType.tabular,
                ),
              ),
            ),
            if (stat.hint case final hint?) ...[
              const SizedBox(height: OmniSpacing.xxs),
              Text(
                hint,
                maxLines: 2,
                style: OmniType.caption.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Dải số MỘT hàng trong một thẻ (Lọc gọn, duyệt 09/12/2026): thay lưới 2 × 2
/// khi số đếm đã nằm trên chip trạng thái — dải chỉ giữ số mới (tiền, số tháng
/// này). 2–3 ô, ngăn bằng đường kẻ dọc; nhãn một dòng xám, số đậm đủ số (không
/// thu, không cắt — chật thì xuống dòng).
class OmniStatStrip extends StatelessWidget {
  const OmniStatStrip({super.key, required this.stats, this.onTap});

  final List<OmniGridStat> stats;

  /// Chạm cả dải (vd "Đơn cần xử lý" ở tab Việc mở màn đơn).
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return OmniCard(
      padding: const EdgeInsets.symmetric(vertical: OmniSpacing.sm + 2),
      onTap: onTap,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < stats.length; i++) ...[
              if (i > 0)
                VerticalDivider(
                  width: 1,
                  thickness: 1,
                  color: scheme.outlineVariant.withValues(alpha: .6),
                ),
              // Ô có số dài (tiền) rộng hơn ô đếm — "4.300.000đ" không gãy
              // dòng khi dải có ba ô.
              Expanded(
                flex: stats[i].value.length.clamp(6, 14),
                child: _StripCell(
                  stat: stats[i],
                  hinted: stats.any((s) => s.hint != null),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _StripCell extends StatelessWidget {
  const _StripCell({required this.stat, required this.hinted});

  final OmniGridStat stat;

  /// Dải có ô mang dòng phụ: ô không có cũng chừa chỗ để các số thẳng hàng.
  final bool hinted;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = switch (stat.tone) {
      OmniTone.danger => OmniColors.dangerTextOf(context),
      OmniTone.warning => OmniColors.warningTextOf(context),
      OmniTone.success => OmniColors.successTextOf(context),
      OmniTone.info => scheme.primary,
      OmniTone.neutral => scheme.onSurface,
    };
    return Semantics(
      key: stat.key,
      container: true,
      label: ['${stat.label}: ${stat.value}', ?stat.hint].join(', '),
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: OmniSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          // Nhãn trên, số dưới: nhãn hai dòng ở ô bên cạnh thì số vẫn thẳng
          // hàng đáy.
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              stat.label,
              maxLines: 2,
              style: OmniType.caption.copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 2),
            Text(
              stat.value,
              style: OmniType.section.copyWith(
                color: color,
                fontWeight: FontWeight.w700,
                fontFeatures: OmniType.tabular,
              ),
            ),
            if (hinted)
              Text(
                stat.hint ?? '',
                style: OmniType.caption.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
