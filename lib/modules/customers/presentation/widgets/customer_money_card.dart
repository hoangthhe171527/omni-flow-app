import 'package:flutter/material.dart';

import '../../../../core/utils/formatters.dart';
import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../domain/customer_summary.dart';

/// Thẻ đầu hồ sơ: đang nợ bao nhiêu, dùng hết mấy phần hạn mức, doanh số 12
/// tháng và lần mua gần nhất.
class CustomerMoneyCard extends StatelessWidget {
  const CustomerMoneyCard({super.key, required this.summary});

  final CustomerSummary summary;

  @override
  Widget build(BuildContext context) {
    final s = summary;
    final scheme = Theme.of(context).colorScheme;
    final danger = OmniTone.danger.of(context).$1;
    final refund = s.refundDue > 0 && s.debt == 0;
    final used = refund ? null : s.creditUsed;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: OmniTotalCard(
        label: refund ? 'Phải trả lại khách' : 'Đang nợ',
        amount: Formatters.vnd(refund ? s.refundDue : s.debt),
        amountKey: const ValueKey('customer-debt'),
        trailingLabel: used == null ? null : '${(used * 100).round()}% hạn mức',
        stats: [
          OmniTotalStat(
            value: Formatters.vnd(s.revenueYtd > 0 ? s.revenueYtd : s.sales12m),
            label: s.revenueYtd > 0
                ? 'Mua năm ${DateTime.now().year} · 12T ${Formatters.vnd(s.sales12m)}'
                : 'Doanh số 12 tháng',
          ),
          OmniTotalStat(
            value: s.lastOrderAt == null
                ? 'Chưa mua'
                : Formatters.date(s.lastOrderAt),
            label: s.avgOrderIntervalDays != null
                ? '${s.ordersCount} đơn · TB ${s.avgOrderIntervalDays} ngày/đơn'
                : 'Mua gần nhất, ${s.ordersCount} đơn',
          ),
        ],
        child: used == null
            ? null
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  OmniProgressBar(
                    value: used.clamp(0, 1).toDouble(),
                    color: s.overLimit ? danger : null,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    s.overLimit
                        ? 'Vượt ${Formatters.vnd(-s.creditLeft)}'
                        : 'Còn được nợ ${Formatters.vnd(s.creditLeft)}',
                    style: OmniType.caption.copyWith(
                      color: s.overLimit ? danger : scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
