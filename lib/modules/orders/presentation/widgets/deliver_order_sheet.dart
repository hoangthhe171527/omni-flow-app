import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/domain/industry_vocabulary.dart';
import '../../../../core/error/app_exception.dart';
import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../../inventory/inventory.dart';
import '../../application/orders_providers.dart';
import '../../domain/order_units.dart';
import 'order_ui.dart';

/// Sheet "Giao hàng · xuất kho" (rà soát Kho 03/12/2026 KH-17, thiết kế đã
/// duyệt D:671-673): câu hệ quả, cảnh báo "N cây chưa tân trang xong" khi đơn
/// còn cây ở xưởng (`summary.in_shop`), ô Ngày giao (mặc định hôm nay, lịch
/// không cho chọn ngày sau hôm nay). Nút đáy "Giao hàng" — còn cây ở xưởng
/// thì "Vẫn giao hàng". 422 `delivered_at` (ngày tương lai, tháng đã khoá sổ)
/// hiện đúng câu của máy chủ dưới ô ngày, sheet ở lại, đơn giữ trạng thái;
/// lỗi khác hiện toast. Trả `true` khi đã giao.
Future<bool> openDeliverOrderSheet(
  BuildContext context, {
  required String orderId,
  required OrderUnits order,
}) async {
  final ok = await showOmniSheet<bool>(
    context: context,
    builder: (_) => DeliverOrderSheet(orderId: orderId, order: order),
  );
  return ok == true;
}

class DeliverOrderSheet extends ConsumerStatefulWidget {
  const DeliverOrderSheet({
    super.key,
    required this.orderId,
    required this.order,
  });

  final String orderId;
  final OrderUnits order;

  @override
  ConsumerState<DeliverOrderSheet> createState() => _DeliverOrderSheetState();
}

class _DeliverOrderSheetState extends ConsumerState<DeliverOrderSheet> {
  late DateTime _date = _day(ref.read(inventoryTodayProvider));
  String? _dateError;
  bool _saving = false;

  static DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

  Future<void> _pickDate() async {
    final today = _day(ref.read(inventoryTodayProvider));
    final d = await pickOmniDate(
      context: context,
      initialDate: _date,
      firstDate: DateTime(today.year - 1),
      // Ngày giao không được sau hôm nay (D:673).
      lastDate: today,
      helpText: 'Ngày giao',
    );
    if (d == null || !mounted) return;
    setState(() {
      _date = _day(d);
      _dateError = null;
    });
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _dateError = null;
    });
    try {
      await deliverOrder(ref, widget.orderId, deliveredAt: _date);
      if (mounted) Navigator.of(context).pop(true);
    } on ValidationException catch (e) {
      if (!mounted) return;
      final dateError = e.firstFor('delivered_at');
      setState(() {
        _saving = false;
        _dateError = dateError;
      });
      if (dateError == null) InvUi.toast(context, InvUi.error(e));
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      InvUi.toast(context, InvUi.error(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final o = widget.order;
    final scheme = Theme.of(context).colorScheme;
    final today = _day(ref.watch(inventoryTodayProvider));
    final inShop = o.inShop;
    final shopUnits = [
      for (final u in o.units)
        if (u.bucket == OrderUnitBucket.inShop)
          [u.label, ?u.serial].join(' · '),
    ];
    final error = _dateError;

    return OmniSheetBody(
      header: OmniSheetHeader(
        title: 'Giao hàng · xuất kho',
        subtitle: [
          o.code,
          if (o.customerName.isNotEmpty) o.customerName,
        ].join(' · '),
        closeButton: const OmniSheetCloseButton(key: ValueKey('deliver-close')),
      ),
      footer: FilledButton(
        key: const ValueKey('deliver-save'),
        onPressed: _saving ? null : _save,
        child: Text(
          _saving
              ? 'Đang giao…'
              : inShop > 0
              ? 'Vẫn giao hàng'
              : 'Giao hàng',
        ),
      ),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Text(
            [
              'Xuất kho ${o.total} ${Vocab.unit} và hàng mới của đơn.',
              'Đơn thành Đã giao; thu đủ thì tự Hoàn tất'
                  '${o.remaining > 0 ? ' (còn ${OrderUi.vnd(o.remaining)})' : ''}.',
            ].join(' '),
            style: OmniType.bodySm.copyWith(
              color: scheme.onSurfaceVariant,
              fontFeatures: OmniType.tabular,
            ),
          ),
        ),
        if (inShop > 0)
          OmniBanner(
            key: const ValueKey('deliver-in-shop'),
            tone: OmniBannerTone.warning,
            title: '$inShop ${Vocab.unit} chưa ${Vocab.refurb} xong',
            message: [
              if (shopUnits.isNotEmpty) '${shopUnits.join(', ')}.',
              'Kiểm tra với xưởng trước khi giao.',
            ].join(' '),
          ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            OmniGroupSection(
              children: [
                OmniGroupRow(
                  key: const ValueKey('deliver-date'),
                  title: 'Ngày giao',
                  value: _date == today
                      ? 'Hôm nay, ${OrderUi.dm(_date)}'
                      : OrderUi.dmy(_date),
                  onTap: _saving ? null : _pickDate,
                ),
              ],
            ),
            if (error != null)
              Semantics(
                liveRegion: true,
                child: Padding(
                  key: const ValueKey('deliver-date-error'),
                  padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
                  child: Text(
                    error,
                    style: OmniType.caption.copyWith(
                      color: OmniColors.dangerTextOf(context),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}
