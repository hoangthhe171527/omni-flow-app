import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/utils/formatters.dart';
import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../../inventory/inventory.dart';
import '../../application/orders_providers.dart';
import '../../domain/order_merge.dart';
import 'merge_orders_sheet.dart';
import 'merge_preview_view.dart';

/// Tấm "Yêu cầu gộp" (artifact `xu-ly-gop`): người duyệt xem đơn mới rồi gộp
/// hoặc từ chối kèm lý do; người gửi rút lại. Yêu cầu đã xử lý (mở từ chuông
/// cũ) chỉ hiện kết quả.
Future<void> openMergeRequestSheet(
  BuildContext context,
  String id, {
  bool replace = false,
}) async {
  final done = await showOmniSheet<MergeDone>(
    context: context,
    guardInput: true,
    builder: (_) => MergeRequestSheet(id: id),
  );
  if (done == null || !context.mounted) return;
  if (done.message.isNotEmpty) InvUi.toast(context, done.message);
  openMergedOrder(context, done.order, replace: replace);
}

class MergeRequestSheet extends ConsumerStatefulWidget {
  const MergeRequestSheet({super.key, required this.id});

  final String id;

  @override
  ConsumerState<MergeRequestSheet> createState() => _MergeRequestSheetState();
}

class _MergeRequestSheetState extends ConsumerState<MergeRequestSheet> {
  final _note = TextEditingController();
  MergeVat? _vat;
  String? _error;
  bool _rejecting = false;
  bool _saving = false;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _run(Future<MergeDone> Function(OrdersApi api) write) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final done = await runMerge(ref, write);
      if (mounted) Navigator.of(context).pop(done);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      InvUi.toast(context, InvUi.error(e));
    }
  }

  Future<void> _approve(MergeVat? vat) => _run((api) async {
    final order = await api.approveMerge(widget.id, vat);
    return (message: 'Đã gộp thành ${order.code}.', order: order);
  });

  Future<void> _reject() async {
    final note = _note.text.trim();
    if (note.isEmpty) {
      setState(() => _error = 'Nhập lý do từ chối.');
      return;
    }
    await _run((api) async {
      await api.rejectMerge(widget.id, note);
      return (message: 'Đã từ chối yêu cầu gộp.', order: null);
    });
  }

  Future<void> _withdraw() => _run((api) async {
    await api.withdrawMerge(widget.id);
    return (message: 'Đã rút yêu cầu gộp.', order: null);
  });

  @override
  Widget build(BuildContext context) {
    final res = ref.watch(mergeRequestProvider(widget.id));
    final r = res.valueOrNull;
    final draft = r != null && r.pending && !_rejecting
        ? watchMergeDraft(ref, r.orderIds, _vat)
        : null;
    final codes = r?.orderCodes.join(', ') ?? '';

    return OmniSheetGuard(
      draftKind: 'orders.merge_request',
      draftScope: widget.id,
      keepDraft: false,
      length: OmniSheetLength.short,
      listenable: _note,
      isDirty: () => _rejecting && _note.text.trim().isNotEmpty,
      child: OmniSheetBody(
        header: OmniSheetHeader(
          title: 'Yêu cầu gộp',
          subtitle: r == null || r.customerName.isEmpty ? null : r.customerName,
          closeButton: const OmniSheetCloseButton(
            key: ValueKey('merge-request-close'),
          ),
        ),
        footer: r == null ? null : _footer(r, draft),
        children: [
          if (res.error case final e? when r == null)
            OmniErrorView(
              error: InvUi.error(e),
              onRetry: () => ref.invalidate(mergeRequestProvider(widget.id)),
            )
          else if (r == null)
            const InvSkeleton(count: 4, height: 56)
          else ...[
            OmniGroupSection(
              dividerIndent: 16,
              children: [
                OmniGroupRow(title: 'Các đơn', subtitle: codes),
                OmniGroupRow(
                  title: 'Người gửi',
                  subtitle: r.createdAt == null
                      ? null
                      : '${Formatters.time(r.createdAt)} ${Formatters.date(r.createdAt)}',
                  value: r.requestedByName ?? 'Thành viên',
                ),
                if (r.reason.isNotEmpty)
                  OmniGroupRow(title: 'Lý do', subtitle: r.reason),
              ],
            ),
            if (!r.pending)
              OmniBanner(
                key: const ValueKey('merge-request-outcome'),
                icon: LucideIcons.combine,
                message: r.outcome,
              ),
            if (draft != null)
              MergePreviewView(
                draft: draft,
                onVat: r.canDecide && !_saving
                    ? (v) => setState(() => _vat = v)
                    : null,
              ),
            if (r.pending && _rejecting)
              MergeReasonField(
                fieldKey: const ValueKey('merge-reject-note'),
                controller: _note,
                label: 'Lý do từ chối',
                hint: 'Người gửi sẽ thấy lý do này',
                error: _error,
                autofocus: true,
                onChanged: () {
                  if (_error != null) setState(() => _error = null);
                },
              ),
          ],
        ],
      ),
    );
  }

  Widget? _footer(MergeRequest r, MergeDraft? draft) {
    final danger = FilledButton.styleFrom(
      backgroundColor: OmniColors.dangerSurface,
      foregroundColor: OmniColors.primaryForeground,
    );
    if (!r.pending) {
      final order = r.result;
      return order == null
          ? null
          : FilledButton(
              key: const ValueKey('merge-request-open'),
              onPressed: () =>
                  Navigator.of(context).pop((message: '', order: order)),
              child: Text('Mở ${order.code}'),
            );
    }
    if (!r.canDecide) {
      return r.canWithdraw
          ? OutlinedButton(
              key: const ValueKey('merge-request-withdraw'),
              onPressed: _saving ? null : _withdraw,
              child: Text(_saving ? 'Đang rút…' : 'Rút yêu cầu'),
            )
          : null;
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _rejecting
            ? FilledButton(
                key: const ValueKey('merge-request-reject-save'),
                style: danger,
                onPressed: _saving ? null : _reject,
                child: Text(_saving ? 'Đang ghi…' : 'Từ chối yêu cầu'),
              )
            : FilledButton(
                key: const ValueKey('merge-request-approve'),
                onPressed: _saving || draft?.ready != true
                    ? null
                    : () => _approve(draft!.vat),
                child: Text(
                  _saving ? 'Đang gộp…' : 'Gộp ${r.orderIds.length} đơn',
                ),
              ),
        const SizedBox(height: 8),
        TextButton(
          key: const ValueKey('merge-request-reject'),
          style: TextButton.styleFrom(
            foregroundColor: _rejecting
                ? Theme.of(context).colorScheme.onSurfaceVariant
                : OmniColors.dangerTextOf(context),
            backgroundColor: Colors.transparent,
            minimumSize: const Size(44, 44),
          ),
          onPressed: _saving
              ? null
              : () => setState(() {
                  _rejecting = !_rejecting;
                  _error = null;
                }),
          child: Text(_rejecting ? 'Quay lại' : 'Từ chối'),
        ),
      ],
    );
  }
}
