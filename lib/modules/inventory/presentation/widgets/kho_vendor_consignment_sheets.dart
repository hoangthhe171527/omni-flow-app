import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/error/app_exception.dart';
import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../application/kho_docs_providers.dart';
import '../../application/kho_providers.dart';
import '../../domain/kho_models.dart';
import 'inventory_ui.dart';
import 'kho_catalog_ui.dart';

enum KhoVendorSheetMode { sendConsignment, returnConsignment, vendorReturn }

Future<KhoDocRow?> showKhoVendorSheet(
  BuildContext context, {
  required KhoVendorSheetMode mode,
}) => showOmniSheet<KhoDocRow>(
  context: context,
  guardInput: true,
  builder: (_) => _KhoVendorSheet(mode: mode),
);

class _KhoVendorSheet extends ConsumerStatefulWidget {
  const _KhoVendorSheet({required this.mode});

  final KhoVendorSheetMode mode;

  @override
  ConsumerState<_KhoVendorSheet> createState() => _KhoVendorSheetState();
}

class _KhoVendorSheetState extends ConsumerState<_KhoVendorSheet> {
  final _partner = TextEditingController();
  final _note = TextEditingController();
  final _refund = TextEditingController();
  final _unitQuery = TextEditingController();
  final _selectedUnitIds = <String>{};
  String? _toWarehouseId;
  String? _dueOn;
  bool _saving = false;
  Map<String, String> _errors = const {};
  List<KhoUnit> _units = const [];
  bool _loadingUnits = true;

  bool get _isSend => widget.mode == KhoVendorSheetMode.sendConsignment;
  bool get _isReturn => widget.mode == KhoVendorSheetMode.returnConsignment;

  String get _title => switch (widget.mode) {
    KhoVendorSheetMode.sendConsignment => 'Xuất ký gửi',
    KhoVendorSheetMode.returnConsignment => 'Nhận lại ký gửi',
    KhoVendorSheetMode.vendorReturn => 'Trả hàng nhà cung cấp',
  };

  String get _cta => switch (widget.mode) {
    KhoVendorSheetMode.sendConsignment => 'Lập phiếu ký gửi',
    KhoVendorSheetMode.returnConsignment => 'Nhận lại về kho',
    KhoVendorSheetMode.vendorReturn => 'Lập phiếu trả NCC',
  };

  @override
  void initState() {
    super.initState();
    _loadUnits('');
  }

  @override
  void dispose() {
    _partner.dispose();
    _note.dispose();
    _refund.dispose();
    _unitQuery.dispose();
    super.dispose();
  }

  Future<void> _loadUnits(String q) async {
    setState(() => _loadingUnits = true);
    try {
      final page = await ref
          .read(khoApiProvider)
          .units(tab: 'available', q: q, perPage: 30);
      if (!mounted) return;
      setState(() {
        _units = page.items;
        _loadingUnits = false;
      });
    } on Object {
      if (mounted) setState(() => _loadingUnits = false);
    }
  }

  Future<void> _pickWarehouse(List<KhoWarehouse> all) async {
    final active = [
      for (final w in all)
        if (!w.off) w,
    ];
    final preferred = _isSend
        ? active.where((w) => w.warehouseType == 'consignment').toList()
        : active.where((w) => w.warehouseType != 'consignment').toList();
    final list = preferred.isNotEmpty ? preferred : active;
    final r = await showInvOptions<String>(
      context: context,
      title: _isSend ? 'Kho ký gửi' : 'Kho nhận lại',
      options: [
        for (final w in list) (w.id, '${w.name} (${w.warehouseTypeLabel})'),
      ],
      selected: _toWarehouseId,
    );
    if (r?.value case final v? when mounted) {
      setState(() {
        _toWarehouseId = v;
        _errors = {..._errors}..remove('to_warehouse_id');
      });
    }
  }

  Future<void> _pickDueOn() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: now.add(const Duration(days: 14)),
      firstDate: now,
      lastDate: now.add(const Duration(days: 365)),
    );
    if (picked == null || !mounted) return;
    final iso =
        '${picked.year.toString().padLeft(4, '0')}-'
        '${picked.month.toString().padLeft(2, '0')}-'
        '${picked.day.toString().padLeft(2, '0')}';
    setState(() => _dueOn = iso);
  }

  Future<void> _submit() async {
    if (_saving) return;
    if (_selectedUnitIds.isEmpty) {
      setState(() => _errors = const {'unit_ids': 'Chọn ít nhất 1 món hàng'});
      return;
    }
    if ((_isSend || _isReturn) && _toWarehouseId == null) {
      setState(() => _errors = const {'to_warehouse_id': 'Chọn kho đích'});
      return;
    }
    setState(() {
      _saving = true;
      _errors = const {};
    });
    final actions = ref.read(khoVendorActionsProvider);
    final note = _note.text.trim();
    final partner = _partner.text.trim();
    final refund = khoParseInt(_refund.text);
    try {
      final KhoDocRow doc;
      if (_isSend) {
        doc = await actions.sendConsignment({
          'to_warehouse_id': _toWarehouseId!,
          'unit_ids': _selectedUnitIds.toList(),
          if (partner.isNotEmpty) 'partner_name': partner,
          if (_dueOn != null) 'due_on': _dueOn,
          if (note.isNotEmpty) 'note': note,
        });
      } else if (_isReturn) {
        doc = await actions.returnConsignment({
          'to_warehouse_id': _toWarehouseId!,
          'unit_ids': _selectedUnitIds.toList(),
          if (note.isNotEmpty) 'note': note,
        });
      } else {
        doc = await actions.createVendorReturn({
          'unit_ids': _selectedUnitIds.toList(),
          if (partner.isNotEmpty) 'supplier_name': partner,
          if (refund != null && refund > 0) 'refund_amount': refund,
          if (note.isNotEmpty) 'note': note,
        });
      }
      if (!mounted) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      Navigator.of(context).pop(doc);
      showOmniToast(null, 'Đã lập ${doc.code}', messenger: messenger);
    } on ValidationException catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _errors = khoFieldErrors(e);
      });
      InvUi.toast(context, e.message);
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      InvUi.toast(context, InvUi.error(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final meta = ref.watch(khoMetaProvider).valueOrNull ?? const KhoMeta();
    final whLabel = meta.warehouses
        .where((w) => w.id == _toWarehouseId)
        .map((w) => w.name)
        .firstOrNull;
    final scheme = Theme.of(context).colorScheme;

    return OmniSheetBody(
      header: OmniSheetHeader(title: _title),
      footer: FilledButton(
        key: const ValueKey('kho-vendor-submit'),
        onPressed: _saving ? null : _submit,
        child: Text(
          _saving
              ? 'Đang lưu…'
              : _selectedUnitIds.isEmpty
              ? _cta
              : '$_cta (${_selectedUnitIds.length})',
          maxLines: 1,
        ),
      ),
      children: [
        if (_isSend || _isReturn) ...[
          OmniGroupSection(
            children: [
              OmniGroupRow(
                key: const ValueKey('kho-vendor-warehouse'),
                title: _isSend ? 'Kho ký gửi' : 'Kho nhận lại',
                value: whLabel ?? 'Chọn kho',
                onTap: () => _pickWarehouse(meta.warehouses),
              ),
              if (_isSend) ...[
                KhoTextField(
                  label: 'Đối tác ký gửi',
                  controller: _partner,
                  fieldKey: const ValueKey('kho-vendor-partner'),
                  maxLength: 160,
                ),
                OmniGroupRow(
                  key: const ValueKey('kho-vendor-due'),
                  title: 'Hạn đối soát',
                  value: _dueOn ?? 'Không đặt',
                  onTap: _pickDueOn,
                ),
              ],
            ],
          ),
          if (_errors['to_warehouse_id'] case final err?)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                err,
                style: OmniType.caption.copyWith(color: scheme.error),
              ),
            ),
          const SizedBox(height: OmniGroupSection.sheetGap),
        ] else ...[
          OmniGroupSection(
            children: [
              KhoTextField(
                label: 'Nhà cung cấp',
                controller: _partner,
                fieldKey: const ValueKey('kho-vendor-supplier'),
                maxLength: 160,
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: OmniSpacing.lg,
                  vertical: OmniSpacing.sm,
                ),
                child: TextField(
                  key: const ValueKey('kho-vendor-refund'),
                  controller: _refund,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                    labelText: 'Tiền hoàn (đ, tuỳ chọn)',
                    border: InputBorder.none,
                    isDense: true,
                  ),
                  style: OmniType.body.copyWith(fontFeatures: OmniType.tabular),
                ),
              ),
            ],
          ),
          const SizedBox(height: OmniGroupSection.sheetGap),
        ],
        OmniGroupSection(
          title: 'CHỌN HÀNG (${_selectedUnitIds.length})',
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: OmniSpacing.md,
                vertical: OmniSpacing.xs,
              ),
              child: TextField(
                key: const ValueKey('kho-vendor-unit-search'),
                controller: _unitQuery,
                decoration: const InputDecoration(
                  prefixIcon: Icon(LucideIcons.search, size: 18),
                  hintText: 'Tìm serial, model…',
                  border: InputBorder.none,
                  isDense: true,
                ),
                onSubmitted: _loadUnits,
              ),
            ),
            if (_loadingUnits)
              const Padding(
                padding: EdgeInsets.all(OmniSpacing.md),
                child: Center(
                  child: CircularProgressIndicator.adaptive(strokeWidth: 2),
                ),
              )
            else if (_units.isEmpty)
              const Padding(
                padding: EdgeInsets.all(OmniSpacing.md),
                child: Text('Không tìm thấy hàng còn bán'),
              )
            else
              for (final u in _units.take(12))
                OmniGroupRow(
                  title: u.name,
                  subtitle: u.serial,
                  chevron: false,
                  trailing: Icon(
                    _selectedUnitIds.contains(u.id)
                        ? LucideIcons.circleCheck
                        : LucideIcons.circle,
                    color: _selectedUnitIds.contains(u.id)
                        ? scheme.primary
                        : scheme.outlineVariant,
                    size: 20,
                  ),
                  onTap: () => setState(() {
                    if (!_selectedUnitIds.remove(u.id)) {
                      _selectedUnitIds.add(u.id);
                    }
                    _errors = {..._errors}..remove('unit_ids');
                  }),
                ),
          ],
        ),
        if (_errors['unit_ids'] case final err?)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              err,
              style: OmniType.caption.copyWith(color: scheme.error),
            ),
          ),
        const SizedBox(height: OmniGroupSection.sheetGap),
        OmniGroupSection(
          children: [
            KhoTextField(
              label: 'Ghi chú',
              controller: _note,
              fieldKey: const ValueKey('kho-vendor-note'),
              maxLength: 500,
            ),
          ],
        ),
      ],
    );
  }
}
