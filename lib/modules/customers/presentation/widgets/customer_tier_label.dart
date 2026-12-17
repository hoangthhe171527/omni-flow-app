import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../design/components/components.dart';
import '../../../../security/session/sales_policy.dart';
import '../../domain/customer_tier.dart';

/// Nhãn hạng khách: hạng cao nhất xanh, hạng kế vàng, còn lại xám — theo thứ
/// tự hạng của công ty, không theo tên.
class CustomerTierLabel extends ConsumerWidget {
  const CustomerTierLabel(this.tier, {super.key});

  final CustomerTier tier;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tiers = ref.watch(salesPolicyProvider.select((p) => p.customerTiers));
    final at = tiers.indexWhere((t) => t.code == tier.code);
    return OmniStatusLabel(
      label: tier.name,
      tone: switch (at) {
        0 when tiers.length > 1 => OmniTone.info,
        1 when tiers.length > 2 => OmniTone.warning,
        _ => OmniTone.neutral,
      },
    );
  }
}
