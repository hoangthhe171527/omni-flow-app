import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../design/components/components.dart';
import '../../../inventory/inventory.dart';
import '../../application/orders_providers.dart';
import '../../domain/order_merge.dart';
import '../../routes.dart';
import 'merge_preview_view.dart';
import 'order_ui.dart';

/// Kết quả tấm Gộp đơn; [order] null = mới gửi yêu cầu, chưa gộp.
typedef MergeDone = ({String message, OrderRef? order});

/// Tấm "Gộp đơn" (Bản Chính đợt 3, artifact `gop-don`): chọn đơn cùng khách, xem
/// trước đơn mới. Người duyệt gộp ngay; người bán gửi yêu cầu kèm lý do. Đơn
/// đầu tiên của [orderIds] quyết định khách và người bán.
///
/// Gộp xong mở đơn mới; [replace] = đang đứng ở một đơn cũ nên thay luôn màn
/// đó. Trả `true` khi đã gộp hoặc đã gửi yêu cầu.
Future<bool> openMergeOrdersSheet(
  BuildContext context, {
  required List<String> orderIds,
  required String customerName,
  bool replace = false,
}) async {
  final done = await showOmniSheet<MergeDone>(
    context: context,
    guardInput: true,
    builder: (_) =>
        MergeOrdersSheet(orderIds: orderIds, customerName: customerName),
  );
  if (done == null) return false;
  if (context.mounted) {
    InvUi.toast(context, done.message);
    openMergedOrder(context, done.order, replace: replace);
  }
  return true;
}

/// Mở đơn mới sau khi gộp.
void openMergedOrder(
  BuildContext context,
  OrderRef? order, {
  bool replace = false,
}) {
  final router = GoRouter.maybeOf(context);
  if (router == null || order == null || order.id.isEmpty) return;
  final params = {'orderId': order.id};
  replace
      ? router.pushReplacementNamed(OrdersRoutes.detail, pathParameters: params)
      : router.pushNamed(OrdersRoutes.detail, pathParameters: params);
}

class MergeOrdersSheet extends ConsumerStatefulWidget {
  const MergeOrdersSheet({
    super.key,
    required this.orderIds,
    required this.customerName,
  });

  final List<String> orderIds;
  final String customerName;

  @override
  ConsumerState<MergeOrdersSheet> createState() => _MergeOrdersSheetState();
}

class _MergeOrdersSheetState extends ConsumerState<MergeOrdersSheet> {
  late final _picked = {...widget.orderIds};
  final _reason = TextEditingController();
  MergeVat? _vat;
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  void _toggle(String id) => setState(() {
    if (!_picked.remove(id)) _picked.add(id);
    // Tập đơn khác thì chọn lại cách tính VAT.
    _vat = null;
  });

  Future<void> _save(
    List<String> ids,
    MergeVat? vat, {
    required bool canApprove,
  }) async {
    if (_saving) return;
    final reason = _reason.text.trim();
    if (!canApprove && reason.isEmpty) {
      setState(() => _error = 'Nhập lý do gộp.');
      return;
    }
    setState(() => _saving = true);
    try {
      final MergeDone done;
      if (canApprove) {
        final order = await runMerge(ref, (api) => api.merge(ids, vat));
        done = (
          message: 'Đã gộp ${ids.length} đơn thành ${order.code}.',
          order: order,
        );
      } else {
        await runMerge(ref, (api) => api.requestMerge(ids, reason));
        done = (
          message: 'Đã gửi yêu cầu gộp, chờ quản trị xử lý.',
          order: null,
        );
      }
      if (mounted) Navigator.of(context).pop(done);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      InvUi.toast(context, InvUi.error(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final source = mergeCandidatesProvider(widget.orderIds.first);
    final res = ref.watch(source);
    final rows = res.valueOrNull;
    final canApprove = ref.watch(canApproveOrdersProvider);
    final ids = [
      for (final r in rows ?? const <MergeCandidate>[])
        if (r.block == null && _picked.contains(r.id)) r.id,
    ];
    final enough = ids.length >= MergeRule.min;
    final draft = enough ? watchMergeDraft(ref, ids, _vat) : null;

    return OmniSheetGuard(
      draftKind: 'orders.merge',
      draftScope: widget.orderIds.first,
      keepDraft: false,
      length: OmniSheetLength.short,
      listenable: _reason,
      isDirty: () => _reason.text.trim().isNotEmpty,
      child: OmniSheetBody(
        header: OmniSheetHeader(
          title: 'Gộp đơn',
          subtitle: widget.customerName.isEmpty ? null : widget.customerName,
          closeButton: const OmniSheetCloseButton(key: ValueKey('merge-close')),
        ),
        footer: FilledButton(
          key: const ValueKey('merge-save'),
          onPressed: _saving || draft?.ready != true
              ? null
              : () => _save(ids, draft!.vat, canApprove: canApprove),
          child: Text(
            _saving
                ? (canApprove ? 'Đang gộp…' : 'Đang gửi…')
                : !enough
                ? 'Chọn từ hai đơn'
                : canApprove
                ? 'Gộp ${ids.length} đơn'
                : 'Gửi yêu cầu gộp',
          ),
        ),
        children: [
          if (res.error case final e? when rows == null)
            OmniErrorView(
              error: InvUi.error(e),
              onRetry: () => ref.invalidate(source),
            )
          else if (rows == null)
            const InvSkeleton(count: 3, height: 60)
          else ...[
            OmniGroupSection(
              key: const ValueKey('merge-candidates'),
              dividerIndent: 54,
              children: [for (final r in rows) _row(r, ids)],
            ),
            if (rows.length < MergeRule.min)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  'Khách không có đơn nào khác chưa giao.',
                  style: OrderUi.note(context),
                ),
              ),
            if (draft != null)
              MergePreviewView(
                draft: draft,
                onVat: _saving ? null : (v) => setState(() => _vat = v),
              ),
            if (enough && !canApprove)
              MergeReasonField(
                fieldKey: const ValueKey('merge-reason'),
                controller: _reason,
                label: 'Lý do',
                hint: 'Vì sao cần gộp',
                error: _error,
                onChanged: () {
                  if (_error != null) setState(() => _error = null);
                },
              ),
          ],
        ],
      ),
    );
  }

  Widget _row(MergeCandidate r, List<String> ids) {
    final on = ids.contains(r.id);
    final locked = r.block != null || (!on && ids.length >= MergeRule.max);
    final detail = r.block ?? r.product;
    return OmniMoneyRow(
      key: ValueKey('merge-order-${r.id}'),
      leading: Opacity(
        opacity: locked ? .4 : 1,
        child: OmniCheckMark(checked: on),
      ),
      title: r.code,
      amount: OrderUi.vnd(r.total),
      subtitle: detail.isEmpty ? null : Text(detail),
      subtitleMaxLines: 3,
      semanticsLabel: locked
          ? [r.code, detail].join(', ')
          : '${on ? 'Bỏ chọn' : 'Chọn'} ${r.code}',
      onTap: locked || _saving ? null : () => _toggle(r.id),
    );
  }
}
