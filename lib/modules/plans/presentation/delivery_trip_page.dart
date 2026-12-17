import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/error/app_exception.dart';
import '../../../core/utils/formatters.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../../security/session/session_controller.dart';
import '../../tasks/tasks.dart';
import '../application/work_services_providers.dart';
import '../domain/work_deliveries.dart';
import '../domain/work_services.dart';
import 'widgets/carrier_picker_sheet.dart';
import 'widgets/work_pickers.dart';

/// Tên route chi tiết đơn (`OrdersRoutes.detail`). Chép chuỗi: Đơn hàng đã
/// phụ thuộc module này (`module_cycle_test`), plans không import orders.
const kWorkOrderDetailRoute = 'inventory.order';

/// Ô của form chuyến có chỗ hiện lỗi (web `FORM_KEYS`); khoá lạ (vd khoá sổ
/// trả ở ô khác) hiện ở dòng lỗi chung, không nuốt.
const _formKeys = {
  'date',
  'time',
  'carrier',
  'fare',
  'status',
  'crew',
  'address',
  'note',
};

/// "Chuyến xe" của một đơn (artifact viec-giao-chuyen; web `DeliveryDialog`):
/// tình trạng chuyến · ngày, giờ giao · nhà xe (chọn / gõ mới) · cước thuê
/// xe (tự ghi Sổ chi phí) · người đi cùng xe · địa chỉ · ghi chú ≤ 1000.
/// `PUT /kho/deliveries/{orderId}` kèm `Idempotency-Key`. Khoá sổ: câu dưới ô
/// Ngày (cả trước khi gửi lẫn `errors.date` của API); cước về 0 sau khi đã
/// ghi → lỗi dưới ô Cước. Nút → mở đơn hàng.
class DeliveryTripPage extends ConsumerStatefulWidget {
  const DeliveryTripPage({super.key, required this.orderId, this.batchNo});

  final String orderId;

  /// Đợt giao của đơn chia đợt (`?dot=`); null = dòng đầu tiên của đơn.
  final int? batchNo;

  @override
  ConsumerState<DeliveryTripPage> createState() => _DeliveryTripPageState();
}

class _DeliveryTripPageState extends ConsumerState<DeliveryTripPage> {
  final _crew = TextEditingController();
  final _address = TextEditingController();
  final _note = TextEditingController();

  DeliveryRow? _row;
  String? _date;
  String? _time;
  String _carrier = '';
  int _fare = 0;
  DeliveryStatus _status = DeliveryStatus.unscheduled;

  bool _busy = false;
  Map<String, String> _errors = const {};
  String? _general;

  @override
  void dispose() {
    _crew.dispose();
    _address.dispose();
    _note.dispose();
    super.dispose();
  }

  void _load(DeliveryRow r) {
    _row = r;
    _date = r.date ?? r.deliverOn;
    _time = r.time;
    _carrier = r.carrier ?? '';
    _fare = r.fare;
    _status = r.status;
    _crew.text = r.crew ?? '';
    _address.text = r.address ?? '';
    _note.text = r.note ?? '';
  }

  /// Đơn trong các trang đã tải của bảng giao (cả hai tab). Trang đầu mỗi tab
  /// luôn đọc (mở thẳng bằng đường dẫn); trang sau chỉ khi bảng đã tải.
  DeliveryRow? _find() {
    for (final tab in DeliveryTab.values) {
      for (var page = 1; page <= 50; page++) {
        final p = deliveryPageProvider((tab: tab, page: page));
        if (page > 1 && !ref.exists(p)) break;
        final data = (page == 1 ? ref.watch(p) : ref.read(p)).valueOrNull;
        if (data == null) break;
        for (final r in data.rows) {
          if (r.orderId == widget.orderId &&
              (widget.batchNo == null || r.batchNo == widget.batchNo)) {
            return r;
          }
        }
        if (!data.hasMore) break;
      }
    }
    return null;
  }

  Future<void> _pickDateTime() async {
    final today = VnTime.today();
    final cur = _date == null ? null : DateTime.tryParse(_date!);
    final d = await pickOmniDate(
      context: context,
      initialDate: cur ?? today,
      firstDate: today.subtract(const Duration(days: 730)),
      lastDate: today.add(const Duration(days: 730)),
      helpText: 'Ngày giao',
    );
    if (d == null || !mounted) return;
    final parts = (_time ?? '09:00').split(':');
    final t = await pickOmniTime(
      context: context,
      initialTime: TimeOfDay(
        hour: int.tryParse(parts.first) ?? 9,
        minute: parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0,
      ),
      helpText: 'Giờ',
    );
    if (!mounted) return;
    setState(() {
      _date = ymd(d);
      if (t != null) {
        _time =
            '${t.hour.toString().padLeft(2, '0')}:'
            '${t.minute.toString().padLeft(2, '0')}';
      }
      _errors = {..._errors}
        ..remove('date')
        ..remove('time');
    });
  }

  Future<void> _pickCarrier(List<String> carriers) async {
    final picked = await showCarrierPickerSheet(
      context,
      carriers: carriers,
      current: _carrier,
    );
    if (picked == null || !mounted) return;
    setState(() {
      _carrier = picked.name;
      _errors = {..._errors}..remove('carrier');
    });
  }

  Future<void> _pickFare() async {
    final v = await showOmniMoneyKeypad(
      context: context,
      title: 'Cước thuê xe',
      initial: _fare,
    );
    if (v == null || !mounted) return;
    setState(() {
      _fare = v;
      _errors = {..._errors}..remove('fare');
    });
  }

  Future<void> _save(String? lockedThrough) async {
    final row = _row;
    if (row == null || _busy) return;
    final lock = deliveryLockError(
      before: row,
      date: _date,
      fare: _fare,
      carrier: _carrier,
      today: ref.read(workTodayProvider),
      lockedThrough: lockedThrough,
    );
    if (lock != null) {
      setState(() => _errors = {'date': lock});
      return;
    }
    setState(() {
      _busy = true;
      _errors = const {};
      _general = null;
    });
    final messenger = ScaffoldMessenger.maybeOf(context);
    final navigator = Navigator.of(context);
    try {
      await ref
          .read(workServicesActionsProvider)
          .saveDelivery(
            row.orderId,
            deliveryBody(
              batchNo: row.batchNo,
              date: _date,
              time: _time,
              carrier: _carrier,
              fare: _fare,
              status: _status,
              crew: _crew.text,
              address: _address.text,
              note: _note.text,
            ),
          );
      showOmniToast(null, 'Đã lưu chuyến giao.', messenger: messenger);
      navigator.pop();
    } on ValidationException catch (e) {
      if (!mounted) return;
      final fields = <String, String>{};
      final rest = <String>[];
      e.errors.forEach((k, v) {
        final msg = v.firstOrNull ?? '';
        if (_formKeys.contains(k)) {
          fields[k] = msg;
        } else if (msg.isNotEmpty) {
          rest.add(msg);
        }
      });
      setState(() {
        _busy = false;
        _errors = fields;
        _general = rest.isNotEmpty
            ? rest.join(' ')
            : fields.isEmpty
            ? humanError(e)
            : null;
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _general = humanError(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final found = _find();
    if (_row == null && found != null) _load(found);
    final row = _row;
    final first = ref.watch(
      deliveryPageProvider((tab: DeliveryTab.pending, page: 1)),
    );
    if (row == null) {
      return Scaffold(
        appBar: const OmniAppBar(title: 'Chuyến xe', showAccount: false),
        body: switch (first) {
          AsyncError(:final error) => OmniErrorView(
            error: error,
            onRetry: () => ref.invalidate(deliveryPageProvider),
          ),
          AsyncData() => const OmniEmptyState(
            icon: LucideIcons.truck,
            title: 'Không thấy đơn trong bảng giao',
            message: 'Đơn đã giao quá 14 ngày hoặc đã huỷ.',
          ),
          _ => const Padding(
            padding: EdgeInsets.all(OmniSpacing.lg),
            child: OmniSkeletonList(inline: true, height: 56),
          ),
        },
      );
    }
    final page = first.valueOrNull;
    final can = page?.can ?? const DeliveryCan();
    final carriers = page?.carriers ?? const <String>[];
    final readOnly = !can.write;
    final off = readOnly || _busy;
    final locked = ref.watch(workLockedThroughProvider).valueOrNull;
    final canOrder = ref.watch(sessionProvider).policy.can('orders.read');

    Widget text(
      TextEditingController c, {
      required String key,
      required int maxLength,
      String? hint,
      int maxLines = 1,
      bool counter = false,
    }) => TextField(
      key: ValueKey('dlv-f-$key'),
      controller: c,
      maxLength: maxLength,
      minLines: 1,
      maxLines: maxLines,
      enabled: !off,
      textCapitalization: TextCapitalization.sentences,
      style: OmniType.body,
      decoration: omniBareDecoration(
        InputDecoration(hintText: hint, counterText: counter ? null : ''),
      ),
    );

    final body = ListView(
      key: const ValueKey('dlv-form'),
      padding: EdgeInsets.fromLTRB(
        OmniSpacing.lg,
        OmniSpacing.md,
        OmniSpacing.lg,
        OmniDockLayer.listBottom(context),
      ),
      children: [
        WorkBigHeader(
          // Header sạch (duyệt 09/12/2026): "Mở đơn hàng" ở khối đơn.
          more: canOrder
              ? IconButton(
                  key: const ValueKey('dlv-open-order'),
                  tooltip: 'Mở đơn hàng',
                  onPressed: () => context.pushNamed(
                    kWorkOrderDetailRoute,
                    pathParameters: {'orderId': row.orderId},
                  ),
                  icon: const Icon(LucideIcons.arrowUpRight),
                )
              : null,
          title: row.customerName ?? row.codeText ?? 'Đơn hàng',
          subtitle: row.itemsText,
        ),
        const WorkHeader('Tình trạng chuyến'),
        Wrap(
          key: const ValueKey('dlv-f-statuses'),
          spacing: OmniSpacing.sm,
          runSpacing: OmniSpacing.sm,
          children: [
            for (final s in DeliveryStatus.values)
              OmniChoicePill(
                key: ValueKey('dlv-status-${s.wire}'),
                label: s.label,
                selected: _status == s,
                onTap: off ? null : () => setState(() => _status = s),
              ),
          ],
        ),
        if (_errors['status'] != null) WorkErrorLine(text: _errors['status']!),
        const SizedBox(height: OmniSpacing.lg),
        OmniGroupSection(
          dividerIndent: 14,
          children: [
            OmniGroupRow(
              key: const ValueKey('dlv-f-date'),
              title: 'Ngày, giờ giao',
              value: _date == null && _time == null
                  ? 'Chưa hẹn'
                  : workDateTimeText(_date, _time),
              error: _errors['date'] ?? _errors['time'],
              onTap: off ? null : _pickDateTime,
            ),
            OmniGroupRow(
              key: const ValueKey('dlv-f-carrier'),
              title: 'Nhà xe',
              value: _carrier.isEmpty ? 'Chọn' : _carrier,
              error: _errors['carrier'],
              onTap: off ? null : () => _pickCarrier(carriers),
            ),
            OmniGroupRow(
              key: const ValueKey('dlv-f-fare'),
              title: 'Cước thuê xe',
              subtitle: readOnly
                  ? null
                  : row.expenseRecorded
                  ? 'Cước đã ghi vào Sổ chi phí (sửa số tiền sẽ cập nhật theo)'
                  : 'Cước tự ghi vào Sổ chi phí, nhóm Vận chuyển giao hàng '
                        '(chưa trả, trả sau ở Sổ chi phí)',
              value: _fare > 0 ? Formatters.vnd(_fare) : 'Thêm',
              error: _errors['fare'],
              onTap: off ? null : _pickFare,
            ),
            OmniGroupField(
              label: 'Người đi cùng xe (lắp đặt)',
              error: _errors['crew'],
              child: text(_crew, key: 'crew', maxLength: 200),
            ),
            OmniGroupField(
              label: 'Địa chỉ giao',
              error: _errors['address'],
              child: text(_address, key: 'address', maxLength: 500),
            ),
            OmniGroupField(
              label: 'Ghi chú (tầng, thang máy, hẹn giờ…)',
              error: _errors['note'],
              child: text(
                _note,
                key: 'note',
                maxLength: kDeliveryNoteMax,
                maxLines: 4,
                counter: true,
              ),
            ),
          ],
        ),
        if (!row.shipped)
          const WorkNoteLine(text: 'Hàng chỉ rời kho khi bấm Đã giao trên đơn'),
        if (_general != null) WorkErrorLine(text: _general!),
      ],
    );

    return Scaffold(
      appBar: OmniAppBar(
        title: row.codeText ?? 'Chuyến xe',
        showAccount: false,
      ),
      body: OmniDockLayer(
        body: body,
        dock: readOnly
            ? null
            : OmniBottomDock(
                key: const ValueKey('dlv-dock'),
                action: FilledButton(
                  key: const ValueKey('dlv-save'),
                  onPressed: _busy ? null : () => _save(locked),
                  child: const Text('Lưu', maxLines: 1),
                ),
              ),
      ),
    );
  }
}
