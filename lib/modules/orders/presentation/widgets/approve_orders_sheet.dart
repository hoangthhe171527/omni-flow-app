import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../../inventory/inventory.dart';
import '../../application/orders_providers.dart';
import '../../domain/order_list.dart';
import 'cancel_order_sheet.dart';
import 'order_ui.dart';

/// Tấm Duyệt đơn (Bản Chính đợt 2, câu 1): một hoặc nhiều đơn, mọi đơn chờ
/// duyệt đều duyệt được kể cả có cảnh báo. Cảnh báo đọc lại lúc mở tấm vì nợ
/// của khách đổi theo ngày; đọc lỗi thì hiện cờ đang lưu trên đơn. Một đơn có
/// thêm nút "Từ chối". Trả `true` khi có đơn vừa duyệt hoặc vừa từ chối.
Future<bool> openApproveOrdersSheet(
  BuildContext context, {
  required List<ApprovableOrder> orders,
}) async {
  if (orders.isEmpty) return false;
  final r = await showOmniSheet<_ApproveResult>(
    context: context,
    builder: (_) => ApproveOrdersSheet(orders: orders),
  );
  if (r == _ApproveResult.reject && context.mounted) {
    return openRejectOrderFlow(context, orders.first);
  }
  return r == _ApproveResult.approved;
}

enum _ApproveResult { approved, reject }

class ApproveOrdersSheet extends ConsumerStatefulWidget {
  const ApproveOrdersSheet({super.key, required this.orders});

  final List<ApprovableOrder> orders;

  @override
  ConsumerState<ApproveOrdersSheet> createState() => _ApproveOrdersSheetState();
}

class _ApproveOrdersSheetState extends ConsumerState<ApproveOrdersSheet> {
  final _skipped = <String>{};
  bool _saving = false;

  bool get _one => widget.orders.length == 1;

  Future<void> _approve(List<ApprovableOrder> picked) async {
    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      final results = await approveOrders(ref, [for (final o in picked) o.id]);
      final ok = [
        for (final r in results)
          if (r.ok) r,
      ];
      // Đơn lỗi (người khác vừa duyệt, vừa huỷ…) không chặn đơn khác: nói rõ
      // từng đơn.
      final failed = [
        for (final r in results)
          if (!r.ok) [r.code, ?r.message].where((s) => s.isNotEmpty).join(': '),
      ];
      if (mounted) {
        Navigator.of(context).pop(ok.isEmpty ? null : _ApproveResult.approved);
      }
      showOmniToast(
        null,
        [
          if (ok.length == 1) 'Đã duyệt ${ok.first.code}',
          if (ok.length > 1) 'Đã duyệt ${ok.length} đơn',
          ...failed,
        ].join('\n'),
        messenger: messenger,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      InvUi.toast(context, InvUi.error(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final orders = widget.orders;
    final picked = [
      for (final o in orders)
        if (!_skipped.contains(o.id)) o,
    ];
    final total = picked.fold<double>(0, (s, o) => s + o.total);
    return OmniSheetBody(
      header: OmniSheetHeader(
        title: _one ? 'Duyệt ${orders.first.code}' : 'Duyệt đơn',
        closeButton: const OmniSheetCloseButton(key: ValueKey('approve-close')),
      ),
      footer: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FilledButton(
            key: const ValueKey('approve-save'),
            onPressed: _saving || picked.isEmpty
                ? null
                : () => _approve(picked),
            child: Text(
              _saving
                  ? 'Đang duyệt…'
                  : picked.isEmpty
                  ? 'Chọn đơn để duyệt'
                  : _one
                  ? 'Duyệt đơn · ${OrderUi.vnd(total)}'
                  : 'Duyệt ${picked.length} đơn · ${OrderUi.vnd(total)}',
            ),
          ),
          if (_one)
            TextButton(
              key: const ValueKey('approve-reject'),
              style: TextButton.styleFrom(
                foregroundColor: OmniColors.dangerTextOf(context),
                minimumSize: const Size(44, 44),
              ),
              onPressed: _saving
                  ? null
                  : () => Navigator.of(context).pop(_ApproveResult.reject),
              child: const Text('Từ chối'),
            ),
        ],
      ),
      children: [
        OmniGroupSection(
          dividerIndent: _one ? 16 : 54,
          children: [for (final o in orders) _row(o)],
        ),
      ],
    );
  }

  Widget _row(ApprovableOrder o) {
    final flags =
        ref.watch(orderApprovalFlagsProvider(o.id)).valueOrNull ?? o.flags;
    final on = !_skipped.contains(o.id);
    return OmniMoneyRow(
      key: ValueKey('approve-row-${o.id}'),
      leading: _one ? null : OmniCheckMark(checked: on),
      title: o.customerName.isEmpty ? o.code : o.customerName,
      amount: OrderUi.vnd(o.total),
      subtitleMaxLines: 8,
      subtitle: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: [
                o.code,
                if (o.paid > 0) 'cọc ${OrderUi.vnd(o.paid)}' else 'chưa cọc',
              ].join(' · '),
            ),
            for (final f in flags)
              TextSpan(
                text: '\n${f.text}',
                style: TextStyle(color: OmniColors.warningTextOf(context)),
              ),
          ],
        ),
      ),
      semanticsLabel: _one
          ? null
          : [
              '${on ? 'Bỏ chọn' : 'Chọn'} ${o.code}',
              if (flags.isNotEmpty) orderFlagLabels(flags),
            ].join(', '),
      onTap: _one || _saving
          ? null
          : () => setState(() {
              if (!_skipped.remove(o.id)) _skipped.add(o.id);
            }),
    );
  }
}

/// Từ chối duyệt: hỏi lý do (bắt buộc, gửi cho người tạo đơn) rồi huỷ đơn.
/// Đơn đã thu cọc sang tiếp tấm Huỷ đơn để chọn hoàn hay giữ. Trả `true` khi
/// đã từ chối.
Future<bool> openRejectOrderFlow(
  BuildContext context,
  ApprovableOrder order,
) async {
  final r = await showOmniSheet<({String reason, bool settle})>(
    context: context,
    guardInput: true,
    builder: (_) => RejectOrderSheet(order: order),
  );
  if (r == null || !context.mounted) return false;
  if (r.settle) {
    final ok = await openCancelOrderSheet(
      context,
      order: CancelTarget(
        id: order.id,
        code: order.code,
        customerName: order.customerName,
        paid: order.paid,
      ),
      rejectReason: r.reason,
    );
    if (!ok || !context.mounted) return false;
  }
  InvUi.toast(context, 'Đã từ chối ${order.code}');
  return true;
}

class RejectOrderSheet extends ConsumerStatefulWidget {
  const RejectOrderSheet({super.key, required this.order});

  final ApprovableOrder order;

  @override
  ConsumerState<RejectOrderSheet> createState() => _RejectOrderSheetState();
}

class _RejectOrderSheetState extends ConsumerState<RejectOrderSheet> {
  final _reason = TextEditingController();
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final reason = _reason.text.trim();
    if (reason.isEmpty) {
      setState(() => _error = 'Nhập lý do từ chối.');
      return;
    }
    if (widget.order.paid > 0) {
      Navigator.of(context).pop((reason: reason, settle: true));
      return;
    }
    setState(() => _saving = true);
    try {
      await rejectOrder(ref, widget.order.id, reason: reason);
      if (mounted) Navigator.of(context).pop((reason: reason, settle: false));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = InvUi.error(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final o = widget.order;
    return OmniSheetGuard(
      draftKind: 'orders.reject',
      keepDraft: false,
      length: OmniSheetLength.short,
      listenable: _reason,
      isDirty: () => _reason.text.trim().isNotEmpty,
      child: OmniSheetBody(
        header: OmniSheetHeader(
          title: 'Từ chối ${o.code}',
          closeButton: const OmniSheetCloseButton(
            key: ValueKey('reject-close'),
          ),
        ),
        footer: FilledButton(
          key: const ValueKey('reject-save'),
          style: FilledButton.styleFrom(
            backgroundColor: OmniColors.dangerSurface,
            foregroundColor: OmniColors.primaryForeground,
          ),
          onPressed: _saving ? null : _save,
          child: Text(
            _saving
                ? 'Đang từ chối…'
                : o.paid > 0
                ? 'Xử lý tiền cọc'
                : 'Từ chối đơn',
          ),
        ),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Text(
              [
                'Đơn sẽ huỷ, hàng đang giữ mở bán lại.',
                if (o.paid > 0)
                  'Đã thu ${OrderUi.vnd(o.paid)}, chọn cách xử lý ở bước sau.',
              ].join(' '),
              style: OmniType.bodySm.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                fontFeatures: OmniType.tabular,
              ),
            ),
          ),
          OmniGroupSection(
            children: [
              OmniGroupField(
                label: 'Lý do',
                required: true,
                error: _error,
                child: TextField(
                  key: const ValueKey('reject-reason'),
                  controller: _reason,
                  autofocus: true,
                  maxLength: 500,
                  minLines: 2,
                  maxLines: 5,
                  textCapitalization: TextCapitalization.sentences,
                  onChanged: (_) {
                    if (_error != null) setState(() => _error = null);
                  },
                  style: OmniType.body,
                  decoration: omniBareDecoration(
                    const InputDecoration(
                      hintText: 'Gửi cho người tạo đơn',
                      counterText: '',
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
