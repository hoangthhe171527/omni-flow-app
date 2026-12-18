import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/error/app_exception.dart';
import '../../../../design/components/components.dart';
import '../../../../security/session/sales_policy.dart';
import '../../../inventory/inventory.dart';
import '../../application/orders_providers.dart';
import 'order_ui.dart';

/// Sheet "Gia hạn giữ hàng" (Bản Chính 6A, artifact A1 `gia-han`): nút nhanh
/// +3 / +7 / +14 ngày tính từ hạn đang giữ (đã quá hạn thì từ hôm nay), dòng
/// "Giữ đến" chạm để chọn ngày, nút chính "Giữ đến dd/mm/yyyy".
/// `POST /orders/{id}/extend-hold`; lỗi của máy chủ hiện trong sheet, sheet ở
/// lại. Trả true khi đã gia hạn.
Future<bool> showExtendHoldSheet(
  BuildContext context, {
  required String orderId,
  required String code,
  required DateTime? holdUntil,
  required List<String> items,
}) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final until = await showOmniSheet<DateTime>(
    context: context,
    builder: (_) => _ExtendHoldSheet(
      orderId: orderId,
      code: code,
      holdUntil: holdUntil,
      items: items,
    ),
  );
  if (until == null) return false;
  showOmniToast(
    null,
    '$code giữ đến ${OrderUi.dmy(until)}.',
    messenger: messenger,
  );
  return true;
}

/// Hỏi rồi nhả hàng (artifact A1 `a1-nha`): đơn quá hạn giữ, khách chưa cọc →
/// huỷ đơn, [count] món trở lại bán. Trả true khi đã nhả.
Future<bool> confirmReleaseHold(
  BuildContext context,
  WidgetRef ref, {
  required String orderId,
  required String code,
  required String customerName,
  required int count,
}) async {
  final ok = await showOmniConfirm(
    context: context,
    title: 'Nhả hàng của $code?',
    message:
        '$customerName chưa cọc. $count món trở lại bán, đơn chuyển sang '
        'Đã huỷ.',
    confirmLabel: 'Nhả $count món',
    cancelLabel: 'Giữ tiếp',
    destructive: true,
  );
  if (!ok || !context.mounted) return false;
  try {
    await releaseOrderHold(ref, orderId);
    if (context.mounted) InvUi.toast(context, 'Đã nhả hàng của $code.');
    return true;
  } catch (e) {
    if (context.mounted) InvUi.toast(context, _holdError(e, 'id'));
    return false;
  }
}

const _quick = [3, 7, 14];

/// Câu 422 của ô [field] (hoặc `id` / `status`), không thì câu chung.
String _holdError(Object e, String field) {
  if (e is ValidationException) {
    for (final k in [field, 'id', 'status']) {
      if (e.errors[k]?.firstOrNull case final m? when m.trim().isNotEmpty) {
        return m;
      }
    }
  }
  return InvUi.error(e);
}

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

class _ExtendHoldSheet extends ConsumerStatefulWidget {
  const _ExtendHoldSheet({
    required this.orderId,
    required this.code,
    required this.holdUntil,
    required this.items,
  });

  final String orderId;
  final String code;
  final DateTime? holdUntil;
  final List<String> items;

  @override
  ConsumerState<_ExtendHoldSheet> createState() => _ExtendHoldSheetState();
}

class _ExtendHoldSheetState extends ConsumerState<_ExtendHoldSheet> {
  late final DateTime _today = _day(ref.read(inventoryTodayProvider));

  /// Mốc cộng ngày: hạn đang giữ nếu còn hạn, không thì hôm nay.
  late final DateTime _from = switch (widget.holdUntil) {
    final h? when _day(h).isAfter(_today) => _day(h),
    _ => _today,
  };
  late DateTime _until = _plus(_quick.first);
  bool _busy = false;
  String? _error;

  DateTime _plus(int n) => DateTime(_from.year, _from.month, _from.day + n);

  SalesPolicy get _policy => ref.read(salesPolicyProvider);

  Future<void> _pick() async {
    final picked = await pickOmniDate(
      context: context,
      initialDate: _policy.clampHold(_until, _today),
      firstDate: _today,
      lastDate: _policy.holdLastDate(_today),
      helpText: 'Giữ đến',
    );
    if (picked == null || !mounted) return;
    setState(() {
      _until = _day(picked);
      _error = null;
    });
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    try {
      await extendOrderHold(ref, widget.orderId, _until);
      if (mounted) Navigator.of(context).pop(_until);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = _holdError(e, 'hold_until');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final last = _policy.holdLastDate(_today);
    final current = widget.holdUntil;
    final late = current != null && _day(current).isBefore(_today);
    return OmniSheetBody(
      header: OmniSheetHeader(title: 'Gia hạn giữ hàng', subtitle: widget.code),
      footer: FilledButton(
        key: const ValueKey('order-hold-save'),
        onPressed: _busy ? null : _save,
        child: Text(
          _busy ? 'Đang lưu…' : 'Giữ đến ${OrderUi.dmy(_until)}',
          maxLines: 1,
        ),
      ),
      children: [
        if (_error case final e?)
          OmniBanner(
            key: const ValueKey('order-hold-error'),
            tone: OmniBannerTone.danger,
            title: 'Chưa gia hạn được',
            message: e,
          ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final n in _quick)
              if (!_plus(n).isAfter(last))
                OmniFilterPill(
                  key: ValueKey('order-hold-plus-$n'),
                  label: 'Thêm $n ngày',
                  selected: _until == _plus(n),
                  onTap: _busy
                      ? () {}
                      : () => setState(() {
                          _until = _plus(n);
                          _error = null;
                        }),
                ),
          ],
        ),
        OmniGroupSection(
          dividerIndent: 14,
          children: [
            OmniGroupRow(
              key: const ValueKey('order-hold-current'),
              title: 'Đang giữ đến',
              value: current == null ? 'Không có hạn' : null,
              trailing: current == null
                  ? null
                  : late
                  ? OmniStatusLabel(
                      label: OrderUi.dmy(current),
                      tone: OmniTone.danger,
                    )
                  : Text(OrderUi.dmy(current)),
            ),
            OmniGroupRow(
              key: const ValueKey('order-hold-until'),
              title: 'Giữ đến',
              value: OrderUi.dmy(_until),
              onTap: _busy ? null : _pick,
            ),
            if (widget.items.isNotEmpty)
              OmniGroupRow(
                key: const ValueKey('order-hold-items'),
                title: 'Hàng',
                subtitle: widget.items.join(', '),
              ),
          ],
        ),
      ],
    );
  }
}
