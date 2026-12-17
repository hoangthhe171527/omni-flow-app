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

/// Một dòng báo giá: khách · tổng; dưới là số · món, mã đơn hoặc hạn còn lại,
/// món không còn bán; nhãn trạng thái.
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
    final second =
        q.orderCode ??
        q.left(today) ??
        (created == null ? null : Formatters.dayMonth(created));
    return OmniMoneyRow(
      key: ValueKey('quote-row-${q.id}'),
      title: q.customerName.isEmpty ? q.no : q.customerName,
      amount: QuoteUi.vnd(q.total),
      subtitleMaxLines: 5,
      subtitle: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: [q.no, q.summary].where((s) => s.isNotEmpty).join(' · '),
            ),
            if (second != null) TextSpan(text: '\n$second'),
            if (!q.hasOrder && q.goneCount > 0)
              TextSpan(
                text:
                    '${second == null ? '\n' : ' · '}${q.goneCount} món đã bán',
                style: TextStyle(color: OmniColors.dangerTextOf(context)),
              ),
          ],
        ),
      ),
      status: QuoteUi.status(q.status),
      onTap: onTap,
    );
  }
}
