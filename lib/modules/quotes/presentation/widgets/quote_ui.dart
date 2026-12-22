import 'package:flutter/material.dart';

import '../../../../core/utils/formatters.dart';
import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../domain/quote.dart';

/// Mẩu chữ + nhãn dùng chung của Báo giá.
abstract final class QuoteUi {
  static String vnd(num? n) => Formatters.money(n, suffix: ' ₫');

  static Widget status(QuoteStatus s, {Key? key}) => OmniStatusLabel(
    key: key,
    label: s.label,
    tone: switch (s) {
      QuoteStatus.draft => OmniTone.neutral,
      QuoteStatus.sent => OmniTone.info,
      QuoteStatus.accepted => OmniTone.success,
      QuoteStatus.rejected => OmniTone.danger,
      QuoteStatus.expired => OmniTone.warning,
    },
  );

  static String? priceMode(String? raw) => switch (raw) {
    'wholesale' => 'Giá sỉ',
    'retail' => 'Giá lẻ',
    'custom' => 'Tự nhập',
    _ => null,
  };
}

/// Một dòng báo giá 3 tầng (đồng bộ Web Đợt 3): khách · tổng; tầng 2 mã · ngày
/// lập · hàng hóa; cảnh báo đỏ món đã bán; tầng 3 hạn còn lại / đã lên đơn ·
/// người lập; nhãn trạng thái.
class QuoteListTile extends StatelessWidget {
  const QuoteListTile({
    super.key,
    required this.quote,
    required this.today,
    this.onTap,
  });

  final Quote quote;
  final DateTime today;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final q = quote;
    final created = q.createdAt;
    final leftText = q.left(today);
    final line1 = [
      q.no,
      if (created != null) 'Lập ${Formatters.dayMonth(created)}',
      q.summary,
    ].where((s) => s.isNotEmpty).join(' · ');
    final validityText = q.orderCode != null
        ? 'Đã lên đơn ${q.orderCode}'
        : q.validUntil != null && leftText != null
        ? 'Hạn ${Formatters.dayMonth(q.validUntil!)} (${leftText.toLowerCase()})'
        : leftText;
    final owner = q.ownerName?.trim();
    final line3 = [
      ?validityText,
      if (owner != null && owner.isNotEmpty) owner,
    ].join(' · ');
    return OmniMoneyRow(
      key: ValueKey('quote-row-${q.id}'),
      title: q.customerName.isEmpty ? q.no : q.customerName,
      amount: QuoteUi.vnd(q.total),
      subtitleMaxLines: 5,
      subtitle: Text.rich(
        TextSpan(
          children: [
            TextSpan(text: line1),
            if (!q.hasOrder && q.goneCount > 0)
              TextSpan(
                text: '\n${q.goneCount} món đã bán',
                style: TextStyle(color: OmniColors.dangerTextOf(context)),
              ),
            if (line3.isNotEmpty) TextSpan(text: '\n$line3'),
          ],
        ),
      ),
      status: QuoteUi.status(q.status),
      onTap: onTap,
    );
  }
}
