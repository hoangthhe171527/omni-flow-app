import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/utils/formatters.dart';
import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../../opportunities/routes.dart';
import '../../../tasks/routes.dart';
import '../../../tasks/tasks.dart';
import '../../domain/customer.dart';
import 'customer_contact.dart';
import 'customer_tier_label.dart';

/// Đầu hồ sơ khách: avatar, tên, loại khách và bảng giá, hạng, nút Sửa.
class CustomerHead extends StatelessWidget {
  const CustomerHead({
    super.key,
    required this.customer,
    this.tier,
    this.onEdit,
  });

  final Customer customer;
  final CustomerTier? tier;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final created = customer.createdAt;
    String? since;
    if (created != null) {
      final vn = VnTime.of(created);
      since = 'Khách từ ${vn.month.toString().padLeft(2, '0')}/${vn.year}';
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Row(
        children: [
          OmniAvatar(name: customer.name, size: 56),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  customer.name,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurface,
                  ),
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      [
                        customer.kindText,
                        customer.source.sourceKind,
                        ?since,
                        if (customer.status == CustomerStatus.inactive)
                          customer.status.label,
                      ].join(' · '),
                      key: const ValueKey('customer-source-line'),
                      style: OmniType.caption.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    if (tier case final t?) CustomerTierLabel(t),
                  ],
                ),
              ],
            ),
          ),
          if (onEdit case final edit?) ...[
            const SizedBox(width: OmniSpacing.xs),
            Transform.translate(
              offset: const Offset(OmniRowActions.slack, 0),
              child: OmniRowIcon(
                key: const ValueKey('customer-edit'),
                tooltip: 'Sửa đầy đủ thông tin',
                onPressed: edit,
                icon: const Icon(LucideIcons.notebookPen),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Bốn nút nhanh: Nhắn, Gọi, Việc, Cơ hội.
class CustomerActions extends StatelessWidget {
  const CustomerActions({
    super.key,
    required this.customer,
    required this.canCreateTask,
    required this.canCreateOpportunity,
  });

  final Customer customer;
  final bool canCreateTask;
  final bool canCreateOpportunity;

  @override
  Widget build(BuildContext context) {
    final phone = customer.phone.trim();
    final buttons = <Widget>[
      OmniActButton(
        icon: LucideIcons.messageCircle,
        label: 'Nhắn',
        primary: true,
        onTap: customer.hasPhone
            ? () => launchWithToast(
                context,
                Uri.parse('https://zalo.me/${zaloNumber(phone)}'),
                'Không mở được Zalo.',
                mode: LaunchMode.externalApplication,
              )
            : null,
      ),
      OmniActButton(
        icon: LucideIcons.phone,
        label: 'Gọi',
        onTap: customer.hasPhone ? () => callPhone(context, phone) : null,
      ),
      if (canCreateTask)
        OmniActButton(
          icon: LucideIcons.circleCheckBig,
          label: 'Việc',
          onTap: () => context.pushNamed(
            TaskRoutes.create,
            extra: CreateTaskArgs(initialTitle: 'Liên hệ ${customer.name}'),
          ),
        ),
      if (canCreateOpportunity)
        OmniActButton(
          icon: LucideIcons.trendingUp,
          label: 'Cơ hội',
          onTap: () => context.pushNamed(
            OpportunityRoutes.create,
            queryParameters: {'customer': customer.id},
          ),
        ),
    ];

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: OmniActRow(buttons: buttons),
    );
  }
}
