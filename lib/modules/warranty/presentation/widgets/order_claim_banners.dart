import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../design/components/components.dart';
import '../../application/warranty_providers.dart';
import 'open_claim.dart';

/// Yêu cầu bảo hành chưa đóng của một đơn, mỗi yêu cầu một băng. Không có
/// quyền bảo hành hoặc không có yêu cầu thì không chiếm chỗ.
class OrderClaimBanners extends ConsumerWidget {
  const OrderClaimBanners({super.key, required this.orderId});

  final String orderId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final claims =
        ref.watch(orderOpenClaimsProvider(orderId)).valueOrNull ?? const [];
    return Column(
      children: [
        for (final c in claims)
          Padding(
            padding: const EdgeInsets.only(top: OmniGroupSection.gap),
            child: OmniBanner(
              key: ValueKey('order-claim-${c.id}'),
              tone: OmniBannerTone.warning,
              title: c.code,
              message: c.description,
              actionLabel: 'Mở',
              onAction: () => openWarrantyClaim(context, c.id),
            ),
          ),
      ],
    );
  }
}
