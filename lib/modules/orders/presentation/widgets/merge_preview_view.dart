import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../../../security/session/sales_policy.dart';
import '../../../inventory/inventory.dart';
import '../../application/orders_providers.dart';
import '../../domain/order_list.dart';
import '../../domain/order_merge.dart';
import 'order_ui.dart';

/// Đơn mới đang xem cùng cách tính VAT sẽ gửi đi.
typedef MergeDraft = ({
  MergeQuery query,
  AsyncValue<MergePreview> preview,
  MergeVat? vat,
  bool ready,
});

/// Xem trước khi gộp [ids]. Các đơn tính VAT khác nhau thì phải chọn một cách:
/// mặc định cộng 8%, đổi bằng [picked]; cùng cách thì không gửi lựa chọn.
MergeDraft watchMergeDraft(WidgetRef ref, List<String> ids, MergeVat? picked) {
  final MergeQuery plain = (ids: ids.join(','), vat: null);
  final first = ref.watch(mergePreviewProvider(plain));
  if (first.valueOrNull?.vatMixed != true) {
    return (
      query: plain,
      preview: first,
      vat: null,
      ready: first.hasValue && !first.isLoading && !first.hasError,
    );
  }
  final policy = ref.watch(salesPolicyProvider);
  final defaultVat = MergeVat.parse(policy.defaultVat) ?? MergeVat.eight;
  final MergeQuery q = (ids: plain.ids, vat: picked ?? defaultVat);
  final res = ref.watch(mergePreviewProvider(q));
  return (
    query: q,
    preview: res,
    vat: q.vat,
    ready: res.hasValue && !res.isLoading && !res.hasError,
  );
}

/// Đơn mới sẽ ra sao: hàng kèm đơn gốc, VAT, tiền, hẹn giao và những gì phải
/// làm lại. Mọi số do máy chủ tính.
class MergePreviewView extends ConsumerWidget {
  const MergePreviewView({super.key, required this.draft, required this.onVat});

  final MergeDraft draft;
  final ValueChanged<MergeVat>? onVat;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (draft.preview.error case final e? when !draft.preview.isLoading) {
      return OmniErrorView(
        error: InvUi.error(e),
        onRetry: () => ref.invalidate(mergePreviewProvider(draft.query)),
      );
    }
    final p = draft.preview.valueOrNull;
    if (p == null) return const InvSkeleton(count: 4, height: 56);
    final parts = [
      OmniGroupSection(
        key: const ValueKey('merge-lines'),
        title: 'Đơn mới',
        trailingTitle: OrderUi.stageLabel(
          p.status == OrderStatus.processing
              ? OrderStage.confirmed
              : OrderStage.newOrder,
        ),
        dividerIndent: 16,
        children: [
          for (final l in p.lines)
            OmniMoneyRow(
              title: l.name,
              amount: l.amount == null ? null : OrderUi.vnd(l.amount),
              subtitle: Text(
                [
                  l.orderCode,
                  if (l.qty != 1) 'SL ${OrderUi.qty(l.qty)}',
                ].join(' · '),
              ),
            ),
        ],
      ),
      if (p.vatMixed)
        Wrap(
          key: const ValueKey('merge-vat'),
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final v in MergeVat.forRates(
              ref.watch(salesPolicyProvider).vatRates,
            ))
              OmniChoicePill(
                key: ValueKey('merge-vat-${v.name}'),
                label: v.label,
                selected: v == draft.vat,
                onTap: onVat == null ? null : () => onVat!(v),
              ),
          ],
        ),
      OmniGroupSection(
        key: const ValueKey('merge-money'),
        dividerIndent: 16,
        children: [
          OmniGroupRow(title: 'Tiền hàng', value: OrderUi.vnd(p.goods)),
          if (p.vat > 0) OmniGroupRow(title: 'VAT', value: OrderUi.vnd(p.vat)),
          OmniGroupRow(
            title: 'Tổng tiền',
            trailing: Text(
              OrderUi.vnd(p.total),
              style: OmniType.body.copyWith(
                fontWeight: FontWeight.w600,
                color: Theme.of(context).colorScheme.onSurface,
                fontFeatures: OmniType.tabular,
              ),
            ),
          ),
          OmniGroupRow(title: 'Đã thu chuyển sang', value: OrderUi.vnd(p.paid)),
          OmniGroupRow(title: 'Còn phải thu', value: OrderUi.vnd(p.remaining)),
          OmniGroupRow(
            title: 'Hẹn giao',
            value: p.deliverOn == null ? 'Chưa hẹn' : OrderUi.dmy(p.deliverOn!),
          ),
        ],
      ),
      if (p.notices.isNotEmpty)
        OmniBanner(
          key: const ValueKey('merge-notices'),
          tone: OmniBannerTone.warning,
          message: p.notices.join('\n'),
        ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, w) in parts.indexed) ...[
          if (i > 0) const SizedBox(height: OmniGroupSection.gap),
          w,
        ],
      ],
    );
  }
}

/// Ô lý do trong tấm gộp: người gửi yêu cầu hoặc người từ chối nhập.
class MergeReasonField extends StatelessWidget {
  const MergeReasonField({
    super.key,
    required this.fieldKey,
    required this.controller,
    required this.label,
    required this.hint,
    this.error,
    this.autofocus = false,
    this.onChanged,
  });

  final Key fieldKey;
  final TextEditingController controller;
  final String label;
  final String hint;
  final String? error;
  final bool autofocus;
  final VoidCallback? onChanged;

  @override
  Widget build(BuildContext context) => OmniGroupSection(
    children: [
      OmniGroupField(
        label: label,
        required: true,
        error: error,
        child: TextField(
          key: fieldKey,
          controller: controller,
          autofocus: autofocus,
          maxLength: 500,
          minLines: 1,
          maxLines: 4,
          textCapitalization: TextCapitalization.sentences,
          onChanged: (_) => onChanged?.call(),
          style: OmniType.body,
          decoration: omniBareDecoration(
            InputDecoration(hintText: hint, counterText: ''),
          ),
        ),
      ),
    ],
  );
}
