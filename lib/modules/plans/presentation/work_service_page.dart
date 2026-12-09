import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/error/app_exception.dart';
import '../../../core/utils/formatters.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../../security/session/session_controller.dart';
import '../../customers/customers.dart';
import '../../tasks/tasks.dart';
import '../application/work_services_providers.dart';
import '../domain/work_services.dart';
import 'widgets/service_collect_sheet.dart';
import 'widgets/work_pickers.dart';

/// Phiếu dịch vụ: tạo (artifact viec-dv-tao, [id] null) và xem / sửa
/// (viec-dv-phieu) — đúng tập ô của hộp phiếu web (`ServiceTicketDialog`):
/// khách (hoặc tên mới) · dịch vụ · đàn của khách · ngày, giờ hẹn · người
/// làm · thu của khách · địa chỉ · yêu cầu, ghi chú · tình trạng; vật tư đã
/// dùng (chỉ đọc, `kho.cost`). Phiếu đã thu khoá tình trạng và số tiền.
/// Khay đáy: Tạo phiếu / Lưu; phiếu Xong có phí chưa thu (quyền quản lý) và
/// không sửa dở → "Thu tiền · số tiền". ⋯ → Xoá phiếu (hỏi lại; API từ chối thì
/// báo "Chưa xoá được" kèm câu của API).
class WorkServicePage extends ConsumerStatefulWidget {
  const WorkServicePage({super.key, this.id});

  final String? id;

  @override
  ConsumerState<WorkServicePage> createState() => _WorkServicePageState();
}

class _WorkServicePageState extends ConsumerState<WorkServicePage> {
  final _customerName = TextEditingController();
  final _instrument = TextEditingController();
  final _address = TextEditingController();
  final _note = TextEditingController();

  /// Phiếu đang mở (đã lưu). Null khi tạo mới hoặc chưa tải xong.
  ServiceTicket? _ticket;
  bool _inited = false;

  String? _customerId;
  String? _customerLabel;
  ServiceKind _kind = ServiceKind.tuning;
  String? _date;
  String? _time;
  String? _assignee;
  ServiceStatus _status = ServiceStatus.fresh;
  int _fee = 0;

  bool _dirty = false;
  bool _busy = false;
  Map<String, String> _errors = const {};
  String? _general;

  bool get _creating => widget.id == null;

  @override
  void initState() {
    super.initState();
    if (_creating) {
      _date = ref.read(workTodayProvider);
      _inited = true;
    }
    for (final c in [_customerName, _instrument, _address, _note]) {
      c.addListener(_touch);
    }
  }

  @override
  void dispose() {
    for (final c in [_customerName, _instrument, _address, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  void _touch() {
    if (!_inited || _dirty) return;
    setState(() => _dirty = true);
  }

  void _set(VoidCallback fn) => setState(() {
    fn();
    _dirty = true;
  });

  /// Đổ phiếu vào form (lần đầu tải, sau khi lưu).
  void _load(ServiceTicket t) {
    _ticket = t;
    _inited = false;
    _customerId = t.customerId;
    _customerLabel = t.customerId == null ? null : t.customerLabel;
    _customerName.text = t.customerId == null ? (t.customerName ?? '') : '';
    _kind = t.kind;
    _instrument.text = t.instrument ?? '';
    _date = t.date;
    _time = t.time;
    _assignee = t.assigneeId;
    _status = t.status;
    _fee = t.fee;
    _address.text = t.address ?? '';
    _note.text = t.note ?? '';
    _dirty = false;
    _inited = true;
  }

  Future<void> _pickCustomer() async {
    final c = await showOmniSheet<Customer>(
      context: context,
      builder: (_) => const CustomerPickerSheet(),
    );
    if (c == null || !mounted) return;
    _set(() {
      _customerId = c.id;
      _customerLabel = c.name;
      if (_address.text.trim().isEmpty && c.address.trim().isNotEmpty) {
        _address.text = c.address.trim();
      }
      _errors = {..._errors}
        ..remove('customer_id')
        ..remove('customer_name');
    });
  }

  Future<void> _pickDateTime() async {
    final today = VnTime.today();
    final cur = _date == null ? null : DateTime.tryParse(_date!);
    final d = await pickOmniDate(
      context: context,
      initialDate: cur ?? today,
      firstDate: today.subtract(const Duration(days: 730)),
      lastDate: today.add(const Duration(days: 730)),
      helpText: 'Ngày hẹn',
    );
    if (d == null || !mounted) return;
    final parts = (_time ?? '09:00').split(':');
    final t = await pickOmniTime(
      context: context,
      initialTime: TimeOfDay(
        hour: int.tryParse(parts.first) ?? 9,
        minute: parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0,
      ),
      helpText: 'Giờ hẹn',
    );
    if (!mounted) return;
    _set(() {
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

  Future<void> _pickAssignee(List<ServicePerson> people) async {
    final picked = await showWorkPicker<String>(
      context,
      title: 'Người làm',
      options: [for (final p in people) WorkOption(p.userId, p.label)],
      selected: _assignee,
      noneLabel: '— Chưa giao',
      searchable: people.length > 8,
    );
    if (picked == null || !mounted) return;
    _set(() {
      _assignee = picked.value;
      _errors = {..._errors}..remove('assignee_id');
    });
  }

  Future<void> _pickFee() async {
    final v = await showOmniMoneyKeypad(
      context: context,
      title: 'Thu của khách',
      initial: _fee,
    );
    if (v == null || !mounted) return;
    _set(() {
      _fee = v;
      _errors = {..._errors}..remove('fee');
    });
  }

  Future<void> _save() async {
    final local = serviceCustomerError(_customerId, _customerName.text);
    if (local != null) {
      setState(() => _errors = {'customer_name': local});
      return;
    }
    if (_busy) return;
    setState(() {
      _busy = true;
      _errors = const {};
      _general = null;
    });
    final messenger = ScaffoldMessenger.maybeOf(context);
    final navigator = Navigator.of(context);
    final body = serviceBody(
      customerId: _customerId,
      customerName: _customerName.text,
      kind: _kind,
      instrument: _instrument.text,
      date: _date,
      time: _time,
      assigneeId: _assignee,
      address: _address.text,
      note: _note.text,
      status: _status,
      fee: _fee,
      paid: _ticket?.paid != null,
    );
    final actions = ref.read(workServicesActionsProvider);
    try {
      if (_creating) {
        await actions.createService(body);
        showOmniToast(null, 'Đã lưu phiếu dịch vụ.', messenger: messenger);
        navigator.pop();
        return;
      }
      final saved = await actions.updateService(_ticket!.id, body);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _load(saved);
      });
      showOmniToast(null, 'Đã lưu phiếu dịch vụ.', messenger: messenger);
    } on ValidationException catch (e) {
      if (!mounted) return;
      final byField = {
        for (final f in e.errors.keys) f: e.errors[f]!.firstOrNull ?? '',
      };
      setState(() {
        _busy = false;
        _errors = byField;
        _general = byField.isEmpty ? humanError(e) : null;
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _general = humanError(e);
      });
    }
  }

  Future<void> _collect() async {
    final t = _ticket;
    if (t == null) return;
    final ok = await showServiceCollectSheet(context, t);
    if (!ok || !mounted) return;
    try {
      final fresh = await ref.refresh(serviceTicketProvider(t.id).future);
      if (mounted) setState(() => _load(fresh));
    } on Object {
      // Đọc lại lỗi: phiếu cũ vẫn hiện; kéo về danh sách sẽ thấy đã thu.
    }
  }

  Future<void> _menu() async {
    final t = _ticket;
    if (t == null) return;
    final del = await showOmniSheet<bool>(
      context: context,
      builder: (ctx) => OmniSheetBody(
        header: OmniSheetHeader(title: t.code),
        children: [
          OmniGroupSection(
            children: [
              OmniGroupRow(
                key: const ValueKey('svc-delete'),
                icon: LucideIcons.trash2,
                title: 'Xoá phiếu',
                destructive: true,
                onTap: () => Navigator.of(ctx).pop(true),
              ),
            ],
          ),
        ],
      ),
    );
    if (del != true || !mounted) return;
    final ok = await showOmniConfirm(
      context: context,
      title: 'Xóa phiếu ${t.code}?',
      message: 'Phiếu chưa thu tiền và chưa dùng vật tư mới xóa được.',
      confirmLabel: 'Xóa',
      destructive: true,
    );
    if (!ok || !mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final navigator = Navigator.of(context);
    setState(() => _busy = true);
    try {
      await ref.read(workServicesActionsProvider).deleteService(t.id);
      showOmniToast(null, 'Đã xóa phiếu.', messenger: messenger);
      navigator.pop();
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      // Đã thu / đã xuất vật tư: API 409, lý do ở `message` (đợt W A6) — hộp
      // "Chưa xoá được" (artifact viec-xn-2), không nuốt.
      await showOmniNotice(
        context: context,
        title: 'Chưa xoá được phiếu ${t.code}',
        message: humanError(e),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final meta = ref.watch(servicePageProvider(serviceMetaQuery));
    final id = widget.id;
    if (id != null) {
      final async = ref.watch(serviceTicketProvider(id));
      final fresh = async.valueOrNull;
      if (fresh != null && _ticket == null) {
        _load(fresh);
      }
      if (_ticket == null) {
        return Scaffold(
          appBar: const OmniAppBar(title: 'Phiếu dịch vụ', showAccount: false),
          body: switch (async) {
            AsyncError(:final error) => OmniErrorView(
              error: error,
              onRetry: () => ref.invalidate(serviceTicketProvider(id)),
            ),
            _ => const Padding(
              padding: EdgeInsets.all(OmniSpacing.lg),
              child: OmniSkeletonList(inline: true, height: 56),
            ),
          },
        );
      }
    }
    if (_creating && meta.valueOrNull == null) {
      return Scaffold(
        appBar: const OmniAppBar(
          title: 'Phiếu dịch vụ mới',
          showAccount: false,
          close: true,
        ),
        body: switch (meta) {
          AsyncError(:final error) => OmniErrorView(
            error: error,
            onRetry: () =>
                ref.invalidate(servicePageProvider(serviceMetaQuery)),
          ),
          _ => const Padding(
            padding: EdgeInsets.all(OmniSpacing.lg),
            child: OmniSkeletonList(inline: true, height: 56),
          ),
        },
      );
    }

    final can = meta.valueOrNull?.can ?? const ServiceCan();
    final people = meta.valueOrNull?.people ?? const <ServicePerson>[];
    final t = _ticket;
    final paid = t?.paid;
    final readOnly = !can.write;
    final lockMoney = paid != null || readOnly || _busy;
    final canCustomers = ref
        .watch(sessionProvider)
        .policy
        .canAny(CustomerPermissions.anyRead);
    final collectable = t != null && canCollectService(t, can) && !_dirty;
    final assigneeName = _assignee == null
        ? null
        : people
                  .where((p) => p.userId == _assignee)
                  .map((p) => p.label)
                  .firstOrNull ??
              (t?.assigneeId == _assignee ? t?.assigneeName : null) ??
              _assignee;
    final accounts = paid == null
        ? const <WorkMoneyAccount>[]
        : ref.watch(workMoneyAccountsProvider).valueOrNull ??
              const <WorkMoneyAccount>[];

    Widget text(
      TextEditingController c, {
      required String key,
      String? hint,
      int maxLength = 200,
      int maxLines = 1,
    }) => TextField(
      key: ValueKey('svc-f-$key'),
      controller: c,
      maxLength: maxLength,
      minLines: 1,
      maxLines: maxLines,
      enabled: !readOnly && !_busy,
      textCapitalization: TextCapitalization.sentences,
      style: OmniType.body,
      decoration: omniBareDecoration(
        InputDecoration(hintText: hint, counterText: ''),
      ),
    );

    final body = ListView(
      key: const ValueKey('svc-form'),
      padding: EdgeInsets.fromLTRB(
        OmniSpacing.lg,
        OmniSpacing.md,
        OmniSpacing.lg,
        OmniDockLayer.listBottom(context),
      ),
      children: [
        if (t != null)
          WorkBigHeader(
            // Header sạch (duyệt 09/12/2026): ⋮ ở thẻ đầu phiếu.
            more: can.manage && paid == null
                ? IconButton(
                    key: const ValueKey('svc-more'),
                    tooltip: 'Tuỳ chọn phiếu',
                    onPressed: _busy ? null : _menu,
                    icon: const OmniMoreIcon(vertical: true),
                  )
                : null,
            title: t.customer,
            subtitle: [
              t.kind.label,
              if (t.instrument != null) t.instrument!,
            ].join(' · '),
          ),
        OmniGroupSection(
          dividerIndent: 14,
          children: [
            OmniGroupRow(
              key: const ValueKey('svc-f-customer'),
              title: 'Khách hàng',
              value: _customerId != null
                  ? (_customerLabel ?? 'Khách trong danh sách')
                  : '— Khách chưa có trong danh sách',
              error: _customerId != null ? _errors['customer_id'] : null,
              trailing: _customerId != null && !readOnly && !_busy
                  ? IconButton(
                      key: const ValueKey('svc-f-customer-clear'),
                      tooltip: 'Bỏ chọn khách',
                      onPressed: () => _set(() {
                        _customerId = null;
                        _customerLabel = null;
                      }),
                      icon: const Icon(LucideIcons.x, size: OmniIconSize.md),
                    )
                  : null,
              onTap: readOnly || _busy || !canCustomers ? null : _pickCustomer,
            ),
            if (_customerId == null)
              OmniGroupField(
                label: 'Tên khách (nếu chưa có trong danh sách)',
                error: _errors['customer_name'] ?? _errors['customer_id'],
                child: text(
                  _customerName,
                  key: 'customer-name',
                  hint: 'Nguyễn Văn A',
                  maxLength: 160,
                ),
              ),
          ],
        ),
        const WorkHeader('Dịch vụ'),
        Wrap(
          key: const ValueKey('svc-f-kinds'),
          spacing: OmniSpacing.sm,
          runSpacing: OmniSpacing.sm,
          children: [
            for (final k in ServiceKind.values)
              OmniChoicePill(
                key: ValueKey('svc-kind-${k.wire}'),
                label: k.label,
                selected: _kind == k,
                onTap: readOnly || _busy ? null : () => _set(() => _kind = k),
              ),
          ],
        ),
        if (_errors['kind'] != null) WorkErrorLine(text: _errors['kind']!),
        const SizedBox(height: OmniSpacing.lg),
        OmniGroupSection(
          dividerIndent: 14,
          children: [
            OmniGroupField(
              label: '${Vocab.goodsCap} của khách',
              child: text(
                _instrument,
                key: 'instrument',
                hint: 'Hãng, model, serial',
              ),
            ),
            OmniGroupRow(
              key: const ValueKey('svc-f-date'),
              title: 'Ngày, giờ hẹn',
              value: _date == null && _time == null
                  ? 'Chưa hẹn'
                  : workDateTimeText(_date, _time),
              error: _errors['date'] ?? _errors['time'],
              onTap: readOnly || _busy ? null : _pickDateTime,
            ),
            OmniGroupRow(
              key: const ValueKey('svc-f-assignee'),
              title: 'Người làm',
              value: assigneeName ?? '— Chưa giao',
              error: _errors['assignee_id'],
              onTap: readOnly || _busy ? null : () => _pickAssignee(people),
            ),
            OmniGroupRow(
              key: const ValueKey('svc-f-fee'),
              title: 'Thu của khách',
              value: Formatters.vnd(_fee),
              error: _errors['fee'],
              trailing: paid != null
                  ? const Icon(LucideIcons.lock, size: OmniIconSize.sm)
                  : null,
              onTap: lockMoney ? null : _pickFee,
            ),
            OmniGroupField(
              label: 'Địa chỉ làm',
              error: _errors['address'],
              child: text(_address, key: 'address', maxLength: 500),
            ),
            if (can.cost && t != null)
              OmniGroupRow(
                key: const ValueKey('svc-f-material'),
                title: 'Vật tư đã dùng',
                value: Formatters.vnd(t.materialCost ?? 0),
                chevron: false,
              ),
          ],
        ),
        const SizedBox(height: OmniSpacing.md),
        OmniGroupSection(
          children: [
            OmniGroupField(
              label: 'Yêu cầu, ghi chú',
              error: _errors['note'],
              child: text(
                _note,
                key: 'note',
                hint: 'Thêm',
                maxLength: 2000,
                maxLines: 5,
              ),
            ),
          ],
        ),
        const WorkHeader('Tình trạng'),
        Wrap(
          key: const ValueKey('svc-f-statuses'),
          spacing: OmniSpacing.sm,
          runSpacing: OmniSpacing.sm,
          children: [
            for (final s in ServiceStatus.values)
              OmniChoicePill(
                key: ValueKey('svc-status-${s.wire}'),
                label: s.label,
                selected: _status == s,
                onTap: lockMoney ? null : () => _set(() => _status = s),
              ),
          ],
        ),
        if (_errors['status'] != null) WorkErrorLine(text: _errors['status']!),
        if (paid != null) ...[
          WorkNoteLine(
            key: const ValueKey('svc-paid-line'),
            icon: LucideIcons.circleCheck,
            text:
                'Đã thu ${Formatters.vnd(paid.amount)} ngày '
                '${workDmy(paid.date)} vào '
                '${accounts.where((a) => a.id == paid.accountId).map((a) => a.name).firstOrNull ?? '—'}',
          ),
          const WorkNoteLine(
            icon: LucideIcons.lock,
            text: 'Thu xong thì không đổi tình trạng, số tiền',
          ),
        ] else if (_creating)
          const WorkNoteLine(text: 'Thu tiền ở phiếu sau khi Xong'),
        if (_general != null) WorkErrorLine(text: _general!),
      ],
    );

    final OmniBottomDock? dock = readOnly
        ? null
        : OmniBottomDock(
            key: const ValueKey('svc-dock'),
            action: collectable
                ? FilledButton(
                    key: const ValueKey('svc-collect'),
                    onPressed: _busy ? null : _collect,
                    child: Text(
                      'Thu tiền · ${Formatters.vnd(t.fee)}',
                      maxLines: 1,
                    ),
                  )
                : FilledButton(
                    key: const ValueKey('svc-save'),
                    onPressed: _busy || (!_creating && !_dirty) ? null : _save,
                    child: Text(_creating ? 'Tạo phiếu' : 'Lưu', maxLines: 1),
                  ),
          );

    return Scaffold(
      appBar: OmniAppBar(
        title: t?.code ?? 'Phiếu dịch vụ mới',
        showAccount: false,
        close: _creating,
      ),
      body: OmniDockLayer(body: body, dock: dock),
    );
  }
}
