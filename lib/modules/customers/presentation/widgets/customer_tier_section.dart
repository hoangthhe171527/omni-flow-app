import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/error/app_exception.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../../../security/session/sales_policy.dart';
import '../../application/customer_editor.dart';
import '../../domain/customer.dart';
import '../../domain/customer_summary.dart';
import 'customer_tier_label.dart';

/// Nhóm Hạng của hồ sơ: hạng đang có, tự xếp hay xếp tay, còn bao nhiêu thì
/// lên hạng. [canChange] — người duyệt đơn và sửa được khách.
class CustomerTierSection extends StatelessWidget {
  const CustomerTierSection({
    super.key,
    required this.customer,
    required this.summary,
    required this.canChange,
  });

  final Customer customer;
  final CustomerSummary summary;
  final bool canChange;

  @override
  Widget build(BuildContext context) {
    final tier = summary.tier;
    if (tier == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final left = tier.manual ? null : tier.nextAmount;
    final caption = OmniType.caption.copyWith(color: scheme.onSurfaceVariant);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, OmniGroupSection.gap),
      child: OmniGroupSection(
        title: 'Hạng',
        trailingTitle: canChange
            ? TextButton(
                key: const ValueKey('customer-tier-change'),
                onPressed: () => showCustomerTierSheet(
                  context,
                  customer: customer,
                  tier: tier,
                  sales12m: summary.sales12m,
                ),
                child: const Text('Đổi hạng'),
              )
            : null,
        children: [
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    CustomerTierLabel(tier),
                    Text(
                      tier.manual
                          ? 'Xếp tay, hạng tự xếp là ${tier.autoName}'
                          : 'Tự xếp theo doanh số 12 tháng',
                      style: OmniType.body.copyWith(color: scheme.onSurface),
                    ),
                  ],
                ),
                if (left != null && left > 0) ...[
                  const SizedBox(height: 12),
                  OmniProgressBar(
                    value: summary.sales12m / (summary.sales12m + left),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Còn ${Formatters.vnd(left)} lên ${tier.nextName}',
                    style: caption,
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Đổi hạng: tự xếp, hoặc giữ ở một hạng.
Future<void> showCustomerTierSheet(
  BuildContext context, {
  required Customer customer,
  required CustomerTier tier,
  required int sales12m,
}) => showOmniSheet<void>(
  context: context,
  builder: (_) =>
      _TierSheet(customer: customer, tier: tier, sales12m: sales12m),
);

class _TierSheet extends ConsumerStatefulWidget {
  const _TierSheet({
    required this.customer,
    required this.tier,
    required this.sales12m,
  });

  final Customer customer;
  final CustomerTier tier;
  final int sales12m;

  @override
  ConsumerState<_TierSheet> createState() => _TierSheetState();
}

class _TierSheetState extends ConsumerState<_TierSheet> {
  /// Hạng giữ lại; null = tự xếp.
  late String? _code = widget.tier.manual ? widget.tier.code : null;
  bool _saving = false;

  Future<void> _save() async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _saving = true);
    try {
      await ref.read(customerEditorProvider).setTier(widget.customer.id, _code);
      if (mounted) Navigator.of(context).pop();
      showOmniToast(null, 'Đã lưu hạng.', messenger: messenger);
    } on AppException catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      showOmniToast(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tiers = ref.watch(salesPolicyProvider.select((p) => p.customerTiers));
    final auto = widget.tier.autoName.isEmpty
        ? widget.tier.name
        : widget.tier.autoName;

    Widget option(String? code, String title, String subtitle) => OmniGroupRow(
      key: ValueKey('customer-tier-${code ?? 'auto'}'),
      title: title,
      subtitle: subtitle,
      chevron: false,
      selected: _code == code,
      onTap: () => setState(() => _code = code),
    );

    return OmniSheetBody(
      header: const OmniSheetHeader(title: 'Hạng'),
      footer: FilledButton(
        key: const ValueKey('customer-tier-save'),
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
        onPressed: _saving ? null : _save,
        child: const Text('Lưu hạng'),
      ),
      children: [
        OmniGroupSection(
          dividerIndent: 14,
          children: [
            OmniGroupRow(
              title: widget.customer.shortName.isEmpty
                  ? widget.customer.name
                  : widget.customer.shortName,
              subtitle: 'Doanh số 12 tháng',
              value: Formatters.vnd(widget.sales12m),
            ),
          ],
        ),
        const SizedBox(height: OmniGroupSection.sheetGap),
        OmniGroupSection(
          dividerIndent: 14,
          children: [
            option(null, 'Tự xếp', 'Đang là $auto, xếp lại mỗi đêm'),
            for (final (i, t) in tiers.indexed)
              option(
                t.code,
                'Giữ ${t.name}',
                t.minAmount > 0
                    ? 'Mốc ${Formatters.vnd(t.minAmount)}'
                    : i > 0
                    ? 'Dưới mốc ${tiers[i - 1].name}'
                    : 'Mọi khách',
              ),
          ],
        ),
      ],
    );
  }
}
