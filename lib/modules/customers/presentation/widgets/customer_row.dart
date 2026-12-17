import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/utils/formatters.dart';
import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../domain/customer.dart';
import 'customer_tier_label.dart';

/// Dòng khách (Bản Chính đợt 4): tên · tiền còn nợ / tên viết tắt · loại khách
/// · hạng. Vượt hạn mức thì số nợ đỏ và có thêm dòng số tiền vượt.
class CustomerRow extends StatelessWidget {
  const CustomerRow({
    super.key,
    required this.customer,
    required this.onTap,
    this.divider = true,
  });

  final Customer customer;
  final VoidCallback onTap;

  /// Vạch mảnh phía trên; dòng đầu của thẻ thì không.
  final bool divider;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final c = customer;
    final danger = OmniTone.danger.of(context).$1;
    final over = c.overLimit;

    return ColoredBox(
      color: scheme.surface,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (divider)
            Padding(
              padding: const EdgeInsets.only(left: 16),
              child: ColoredBox(
                color: scheme.outlineVariant.withValues(alpha: .55),
                child: const SizedBox(height: 0.5, width: double.infinity),
              ),
            ),
          Material(
            type: MaterialType.transparency,
            child: OmniMoneyRow(
              title: c.name,
              amount: c.debt > 0 ? Formatters.vnd(c.debt) : null,
              amountColor: over ? danger : OmniColors.warningTextOf(context),
              subtitleMaxLines: 3,
              subtitle: Text.rich(
                TextSpan(
                  text: [
                    if (c.shortName.isNotEmpty) c.shortName,
                    c.kindText,
                  ].join(' · '),
                  children: [
                    if (over)
                      TextSpan(
                        text:
                            '\nVượt hạn mức '
                            '${Formatters.vnd(c.debt - c.creditLimit)}',
                        style: TextStyle(color: danger),
                      ),
                  ],
                ),
              ),
              status: switch (c.tier) {
                final tier? => CustomerTierLabel(tier),
                null => null,
              },
              onTap: () {
                HapticFeedback.selectionClick();
                onTap();
              },
            ),
          ),
        ],
      ),
    );
  }
}
