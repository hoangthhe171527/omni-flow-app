import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/domain/industry_vocabulary.dart';
import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../../inventory/inventory.dart';
import '../../application/orders_providers.dart';
import '../../domain/order_batches.dart';
import '../../domain/order_lines.dart';
import '../../domain/order_units.dart';
import 'order_ui.dart';

/// Tấm "Chia đợt giao" (Bản Chính đợt 3, artifact A1): ngày hẹn từng đợt, từng
/// món chọn đợt bằng nút "Đợt n", hàng đếm được có "Tách 1 cái", tiền từng đợt
/// khi xem được giá. Trả câu báo khi đã lưu.
Future<String?> openEditBatchesSheet(
  BuildContext context, {
  required String orderId,
  required OrderUnits order,
}) => showOmniSheet<String>(
  context: context,
  guardInput: true,
  builder: (_) => EditBatchesSheet(orderId: orderId, order: order),
);

class EditBatchesSheet extends ConsumerStatefulWidget {
  const EditBatchesSheet({
    super.key,
    required this.orderId,
    required this.order,
  });

  final String orderId;
  final OrderUnits order;

  @override
  ConsumerState<EditBatchesSheet> createState() => _EditBatchesSheetState();
}

class _EditBatchesSheetState extends ConsumerState<EditBatchesSheet> {
  late OrderBatchPlan _plan = OrderBatchPlan.start(
    lines: widget.order.lines,
    batches: widget.order.batches,
    today: ref.read(inventoryTodayProvider),
    deliverOn: widget.order.deliverOn,
  );
  bool _dirty = false;
  bool _saving = false;

  void _set(OrderBatchPlan next) => setState(() {
    _plan = next;
    _dirty = true;
  });

  Future<void> _pickDue(BatchDraft b, String name) async {
    final now = ref.read(inventoryTodayProvider);
    final today = DateTime(now.year, now.month, now.day);
    final due = b.dueOn ?? today;
    final picked = await pickOmniDate(
      context: context,
      initialDate: due,
      // Đợt đã quá hẹn vẫn mở được lịch ở ngày cũ.
      firstDate: due.isBefore(today) ? due : today,
      lastDate: today.add(const Duration(days: 730)),
      helpText: 'Hẹn giao $name',
    );
    if (picked != null && mounted) _set(_plan.withDue(b.key, picked));
  }

  Future<void> _save(List<Map<String, Object?>> body, String done) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await saveOrderBatches(ref, widget.orderId, body);
      if (mounted) Navigator.of(context).pop(done);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      InvUi.toast(context, InvUi.error(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = _plan;
    final d = widget.order;
    final nos = p.numbers;
    final money = p.totals(value: d.value, vat: d.vat);
    final error = p.error;
    final today = ref.watch(inventoryTodayProvider);
    final split = d.batches.isNotEmpty;

    return OmniSheetGuard(
      draftKind: 'orders.batches',
      draftScope: widget.orderId,
      keepDraft: false,
      length: OmniSheetLength.short,
      isDirty: () => _dirty,
      child: OmniSheetBody(
        header: OmniSheetHeader(
          title: 'Chia đợt giao',
          subtitle: [
            d.code,
            if (d.customerName.isNotEmpty) d.customerName,
          ].join(' · '),
          closeButton: const OmniSheetCloseButton(
            key: ValueKey('batches-close'),
          ),
        ),
        footer: FilledButton(
          key: const ValueKey('batches-save'),
          onPressed: error != null || _saving
              ? null
              : () => _save(p.body, 'Đã lưu ${p.batches.length} đợt giao.'),
          child: Text(
            _saving ? 'Đang lưu…' : 'Lưu ${p.batches.length} đợt giao',
          ),
        ),
        children: [
          OmniGroupSection(
            key: const ValueKey('batches-due'),
            title: 'Ngày hẹn',
            dividerIndent: 16,
            children: [
              for (final b in p.batches)
                OmniGroupRow(
                  key: ValueKey('batches-due-${nos[b.key]}'),
                  title: 'Đợt ${nos[b.key]}',
                  value: switch (b.deliveredOn) {
                    final on? => 'Đã giao ${OrderUi.dm(on)}',
                    _ => b.dueOn == null ? 'Chọn' : OrderUi.dmy(b.dueOn!),
                  },
                  onTap: b.open && !_saving
                      ? () => _pickDue(b, 'đợt ${nos[b.key]}')
                      : null,
                ),
              if (p.canAdd)
                OmniGroupRow.add(
                  key: const ValueKey('batches-add'),
                  title: 'Thêm đợt',
                  onTap: () => _set(p.add(today)),
                ),
              if (p.removable case final b?)
                OmniGroupRow(
                  key: const ValueKey('batches-remove'),
                  title: 'Bỏ đợt ${nos[b.key]}',
                  destructive: true,
                  onTap: () => _set(p.remove(b.key)),
                ),
            ],
          ),
          OmniGroupSection(
            key: const ValueKey('batches-lines'),
            title: 'Hàng',
            dividerIndent: 16,
            children: [for (final x in p.parts) _partRow(x, nos)],
          ),
          if (money != null)
            OmniGroupSection(
              key: const ValueKey('batches-money'),
              title: 'Tiền từng đợt',
              dividerIndent: 16,
              children: [
                for (final b in p.batches)
                  OmniGroupRow(
                    title: 'Đợt ${nos[b.key]}',
                    value: OrderUi.vnd(money[b.key]),
                  ),
              ],
            ),
          if (error != null)
            Semantics(
              liveRegion: true,
              child: OmniBanner(
                key: const ValueKey('batches-error'),
                tone: OmniBannerTone.warning,
                message: error,
              ),
            ),
          if (split && d.batches.every((b) => !b.delivered))
            OmniGroupSection(
              children: [
                OmniGroupRow(
                  key: const ValueKey('batches-once'),
                  title: 'Giao một lần',
                  subtitle: 'Bỏ chia đợt',
                  onTap: _saving
                      ? null
                      : () => _save(const [], 'Đơn giao một lần.'),
                ),
              ],
            ),
        ],
      ),
    );
  }

  /// Một món: tên, serial / số lượng, hàng nút chọn đợt. Món đã giao chỉ đọc.
  Widget _partRow(BatchPart x, Map<String, int> nos) {
    final scheme = Theme.of(context).colorScheme;
    final l = x.line;
    final sub = [
      ?l.serial,
      ?l.specText,
      if (x.qty != 1) 'SL ${OrderUi.qty(x.qty)}',
      switch (l.kind) {
        OrderLineKind.lot || OrderLineKind.lotItem => 'Chờ lô về',
        OrderLineKind.pick => 'Chưa chọn ${Vocab.unit}',
        _ => null,
      },
      if (x.locked) 'Đã giao đợt ${nos[x.batchKey]}',
    ].whereType<String>().join(' · ');
    return Padding(
      key: ValueKey('batches-part-${x.key}'),
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l.name.isEmpty ? '—' : l.name,
            style: OmniType.body.copyWith(color: scheme.onSurface),
          ),
          if (sub.isNotEmpty)
            Text(
              sub,
              style: OmniType.caption.copyWith(
                color: scheme.onSurfaceVariant,
                fontFeatures: OmniType.tabular,
              ),
            ),
          if (!x.locked) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final b in _plan.open)
                  OmniChoicePill(
                    key: ValueKey('batches-move-${x.key}-${nos[b.key]}'),
                    label: 'Đợt ${nos[b.key]}',
                    selected: b.key == x.batchKey,
                    onTap: () => _set(_plan.move(x.key, b.key)),
                  ),
                if (_plan.canSplit(x))
                  OmniChoicePill(
                    key: ValueKey('batches-split-${x.key}'),
                    label: 'Tách 1 cái',
                    selected: false,
                    onTap: () => _set(_plan.split(x.key, 1)),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
