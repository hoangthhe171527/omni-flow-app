import 'package:flutter/material.dart';

import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';

/// Một cột của [WorkReportTable]: cột đầu canh trái, giãn; cột số canh phải.
class WorkReportColumn {
  const WorkReportColumn(this.label, {this.flex = 2});

  final String label;
  final int flex;
}

/// Bảng số gọn trong thẻ nhóm (artifact Công việc `.mt`: Năng suất 6 tháng,
/// Chi phí cần chia): hàng đầu nhãn xám, các hàng số tabular canh phải, hàng
/// [bold] (Tổng) đậm. Cột đầu được xuống 3 dòng; cột số rộng theo số dài nhất,
/// không thu nhỏ, không gãy (chật thì số xuống dòng dưới nhãn). Chạm hàng → [onRowTap].
class WorkReportTable extends StatelessWidget {
  const WorkReportTable({
    super.key,
    required this.columns,
    required this.rows,
    this.bold = const {},
    this.onRowTap,
    this.rowKeys,
  });

  final List<WorkReportColumn> columns;
  final List<List<String>> rows;

  /// Chỉ số hàng in đậm (hàng Tổng).
  final Set<int> bold;
  final ValueChanged<int>? onRowTap;
  final List<Key>? rowKeys;

  static const _padH = OmniSpacing.md + 2;
  static const _gap = OmniSpacing.sm;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final scaler = MediaQuery.textScalerOf(context);
    final head = OmniType.caption.copyWith(
      fontWeight: FontWeight.w600,
      color: scheme.onSurfaceVariant,
    );
    final body = OmniType.bodySm.copyWith(color: scheme.onSurface);
    final bodyBold = body.copyWith(fontWeight: FontWeight.w700);
    TextStyle num(TextStyle s) => s.copyWith(fontFeatures: OmniType.tabular);

    // Cột số rộng đúng bằng số dài nhất của cột (đo thật, theo cỡ chữ người
    // dùng) — số không bao giờ thu nhỏ (chuẩn mobile: không FittedBox quanh
    // số) và không gãy dòng giữa số; cột đầu lấy phần còn lại, xuống 3 dòng.
    // Đo bằng đúng kiểu chữ Text sẽ vẽ: ghép lên DefaultTextStyle (phông của
    // theme) — đo bằng style trần thì sai phông, số hẹp hơn thật rồi gãy dòng.
    final base = DefaultTextStyle.of(context).style;
    double measure(String text, TextStyle style) {
      final p = TextPainter(
        text: TextSpan(text: text, style: base.merge(style)),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      final w = p.width;
      p.dispose();
      return w.ceilToDouble() + 1;
    }

    final numWidths = [
      for (var c = 1; c < columns.length; c++)
        [
          for (var r = 0; r < rows.length; r++)
            measure(rows[r][c], num(bold.contains(r) ? bodyBold : body)),
          // Tiêu đề cột: từ dài nhất (tiêu đề được xuống dòng giữa các từ).
          for (final w in columns[c].label.split(' ')) measure(w, head),
        ].fold<double>(0, (a, b) => a > b ? a : b),
    ];

    return LayoutBuilder(
      builder: (context, box) {
        final inner = box.maxWidth - _padH * 2;
        final numTotal =
            numWidths.fold<double>(0, (a, b) => a + b) +
            _gap * numWidths.length;
        // Chật (số rất lớn, chữ phóng to): nhãn dòng trên, số dòng dưới.
        final stacked = inner - numTotal < inner * 0.28;

        Widget numCell(int c, String text, TextStyle style) => Text(
          text,
          maxLines: 2,
          textAlign: TextAlign.right,
          style: num(style),
        );

        Widget line(List<String> cells, TextStyle style) {
          final nums = [
            for (var c = 1; c < columns.length; c++) ...[
              if (c > 1 || !stacked) const SizedBox(width: _gap),
              if (stacked)
                Expanded(child: numCell(c, cells[c], style))
              else
                SizedBox(
                  width: numWidths[c - 1],
                  child: numCell(c, cells[c], style),
                ),
            ],
          ];
          final label = Text(cells[0], maxLines: 3, style: style);
          return Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: _padH,
              vertical: OmniSpacing.sm + 2,
            ),
            child: stacked
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      label,
                      const SizedBox(height: OmniSpacing.xs),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: nums,
                      ),
                    ],
                  )
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: label),
                      ...nums,
                    ],
                  ),
          );
        }

        return OmniGroupSection(
          dividerIndent: 14,
          children: [
            line([for (final c in columns) c.label], head),
            for (var r = 0; r < rows.length; r++)
              InkWell(
                key: rowKeys == null ? null : rowKeys![r],
                onTap: onRowTap == null ? null : () => onRowTap!(r),
                child: line(rows[r], bold.contains(r) ? bodyBold : body),
              ),
          ],
        );
      },
    );
  }
}
