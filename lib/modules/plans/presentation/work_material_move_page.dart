import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/error/app_exception.dart';
import '../../../core/utils/formatters.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../tasks/tasks.dart';
import '../../warranty/warranty.dart'
    show WarrantyClaimOption, openWarrantyClaimOptionsProvider;
import '../application/work_materials_providers.dart';
import '../application/work_services_providers.dart';
import '../domain/work_materials.dart';
import '../domain/work_services.dart';
import 'widgets/work_pickers.dart';

/// "Ghi vật tư" (artifact viec-vattu-nhap + viec-vattu-ghi, duyệt 07/12/2026;
/// web `MaterialInDialog` / `MaterialOutDialog`): một màn Nhập | Xuất.
///
/// - Nhập (`POST /kho/materials/in`): vật tư có sẵn hoặc "+ Vật tư mới" (tên,
///   đơn vị, tồn tối thiểu) · số lượng · đơn giá + thành tiền và "Trả từ tài
///   khoản" (chỉ `kho.cost`) · ngày nhập · nơi mua · ghi chú (web #274).
/// - Xuất (`POST /kho/materials/out`): vật tư còn tồn · số lượng ≤ tồn (giá
///   trị theo giá vốn bình quân) · ngày · Dùng cho Cây đàn / Phiếu dịch vụ (có
///   phiếu mới hiện) / Việc khác · ghi chú.
///
/// Cả hai gửi `Idempotency-Key`; nút khoá khi đang gửi. Tháng đã khoá sổ
/// (`/kho/meta` `locked_through`) → câu khoá sổ dưới ô ngày, nút khoá. 422
/// hiện dưới đúng ô.
class WorkMaterialMovePage extends ConsumerStatefulWidget {
  const WorkMaterialMovePage({super.key, required this.isIn, this.materialId});

  final bool isIn;

  /// Vật tư chọn sẵn (Nhập thêm từ sheet Sửa vật tư).
  final String? materialId;

  @override
  ConsumerState<WorkMaterialMovePage> createState() =>
      _WorkMaterialMovePageState();
}

class _WorkMaterialMovePageState extends ConsumerState<WorkMaterialMovePage> {
  late bool _isIn = widget.isIn;

  /// Nhập: null = "+ Vật tư mới". Xuất: vật tư đang chọn.
  String? _materialId;
  bool _pickedInit = false;

  final _name = TextEditingController();
  final _unit = TextEditingController(text: 'cái');
  final _min = TextEditingController();
  final _qty = TextEditingController();
  final _place = TextEditingController();
  final _note = TextEditingController();

  int _price = 0;
  String? _account;
  late String _date = ref.read(workTodayProvider);
  MaterialUse _use = MaterialUse.unit;
  TaskUnitOption? _unitPick;
  String? _serviceId;
  String? _warrantyClaimId;

  bool _busy = false;
  Map<String, String> _errors = const {};
  String? _general;

  @override
  void initState() {
    super.initState();
    // Nút đáy đọc số lượng + đơn vị ("Nhập 4 bộ").
    _qty.addListener(_refresh);
    _unit.addListener(_refresh);
  }

  @override
  void dispose() {
    for (final c in [_name, _unit, _min, _qty, _place, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  void _refresh() => setState(() {});

  int get _qtyValue => int.tryParse(_qty.text) ?? 0;

  void _clear(List<String> fields) =>
      _errors = {..._errors}..removeWhere((k, _) => fields.contains(k));

  /// Lần đầu có dữ liệu: chọn sẵn vật tư như web (Nhập: vật tư được chỉ
  /// định hoặc vật tư đầu; Xuất: vật tư được chỉ định nếu còn tồn, hoặc vật
  /// tư còn tồn đầu tiên).
  void _initPick(WorkMaterialsData d) {
    if (_pickedInit) return;
    _pickedInit = true;
    _materialId = _defaultPick(d, _isIn, widget.materialId);
  }

  static String? _defaultPick(WorkMaterialsData d, bool isIn, String? want) {
    final list = isIn ? d.materials : d.inStock;
    final hit = list.where((m) => m.id == want).firstOrNull;
    return hit?.id ?? list.firstOrNull?.id;
  }

  void _switch(bool isIn, WorkMaterialsData d) {
    if (isIn == _isIn) return;
    setState(() {
      _isIn = isIn;
      // Đang xem vật tư hết hàng mà sang Xuất → chọn vật tư còn tồn.
      final cur = d.byId(_materialId);
      if (!isIn && (cur == null || cur.qty <= 0)) {
        _materialId = d.inStock.firstOrNull?.id;
      } else if (isIn && cur == null) {
        _materialId = d.materials.firstOrNull?.id;
      }
      _errors = const {};
      _general = null;
    });
  }

  Future<void> _pickMaterial(WorkMaterialsData d) async {
    final list = _isIn ? d.materials : d.inStock;
    final picked = await showWorkPicker<String>(
      context,
      title: 'Vật tư',
      options: [for (final m in list) WorkOption(m.id, m.option)],
      selected: _materialId,
      noneLabel: _isIn ? '+ Vật tư mới' : null,
      searchable: list.length > 8,
    );
    if (picked == null || !mounted) return;
    setState(() {
      _materialId = picked.value;
      _clear(['material_id', 'name', 'qty']);
    });
  }

  Future<void> _pickDate() async {
    final today = VnTime.today();
    final cur = DateTime.tryParse(_date) ?? today;
    final d = await pickOmniDate(
      context: context,
      initialDate: DateTime(cur.year, cur.month, cur.day),
      firstDate: today.subtract(const Duration(days: 730)),
      lastDate: today.add(const Duration(days: 30)),
      helpText: _isIn ? 'Ngày nhập' : 'Ngày',
    );
    if (d != null && mounted) {
      setState(() {
        _date = ymd(d);
        _clear(['date']);
      });
    }
  }

  Future<void> _pickPrice() async {
    final v = await showOmniMoneyKeypad(
      context: context,
      title: 'Đơn giá',
      initial: _price,
    );
    if (v == null || !mounted) return;
    setState(() {
      _price = v;
      _clear(['price']);
    });
  }

  Future<void> _pickAccount(List<WorkMoneyAccount> accounts) async {
    final picked = await showWorkPicker<String>(
      context,
      title: 'Trả từ tài khoản',
      options: [for (final a in accounts) WorkOption(a.id, a.name)],
      selected: _account,
      noneLabel: '— Không ghi sổ quỹ',
    );
    if (picked == null || !mounted) return;
    setState(() {
      _account = picked.value;
      _clear(['account_id']);
    });
  }

  Future<void> _pickUnit() async {
    final r = await showWorkUnitPicker(context, linked: false);
    final u = r?.unit;
    if (u == null || !mounted) return;
    setState(() {
      _unitPick = u;
      _clear(['unit_id']);
    });
  }

  Future<void> _pickService(List<MaterialServiceOption> services) async {
    final picked = await showWorkPicker<String>(
      context,
      title: 'Phiếu dịch vụ',
      options: [for (final s in services) WorkOption(s.id, s.label)],
      selected: _serviceId,
      searchable: services.length > 8,
    );
    final v = picked?.value;
    if (v == null || !mounted) return;
    setState(() {
      _serviceId = v;
      _clear(['service_id']);
    });
  }

  Future<void> _pickWarranty(List<WarrantyClaimOption> claims) async {
    final picked = await showWorkPicker<String>(
      context,
      title: 'Yêu cầu bảo hành',
      options: [for (final c in claims) WorkOption(c.id, c.label)],
      selected: _warrantyClaimId,
      searchable: claims.length > 8,
    );
    final v = picked?.value;
    if (v == null || !mounted) return;
    setState(() {
      _warrantyClaimId = v;
      _clear(['warranty_claim_id']);
    });
  }

  Future<void> _submit(WorkMaterialsData d, bool money) async {
    final material = d.byId(_materialId);
    final local = _isIn
        ? materialInErrors(
            isNew: _materialId == null,
            name: _name.text,
            qty: _qtyValue,
          )
        : materialOutErrors(
            material: material,
            qty: _qtyValue,
            use: _use,
            unitId: _unitPick?.id,
            serviceId: _serviceId,
            warrantyClaimId: _warrantyClaimId,
          );
    if (local.isNotEmpty) {
      setState(() {
        _errors = local;
        _general = null;
      });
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
    final actions = ref.read(workMaterialsActionsProvider);
    try {
      if (_isIn) {
        await actions.receive(
          materialInBody(
            materialId: _materialId,
            name: _name.text,
            unit: _unit.text,
            min: int.tryParse(_min.text) ?? 0,
            qty: _qtyValue,
            date: _date,
            place: _place.text,
            note: _note.text,
            money: money,
            price: _price,
            accountId: _account,
          ),
        );
        showOmniToast(null, 'Đã nhập vật tư.', messenger: messenger);
      } else {
        final mv = await actions.issue(
          materialOutBody(
            materialId: material!.id,
            qty: _qtyValue,
            date: _date,
            use: _use,
            unitId: _unitPick?.id,
            serviceId: _serviceId,
            warrantyClaimId: _warrantyClaimId,
            note: _note.text,
          ),
        );
        showOmniToast(
          null,
          mv.unitLabel != null && mv.value != null
              ? 'Đã xuất ${materialNum(mv.qty)} ${mv.name}, cộng '
                    '${Formatters.vnd(mv.value)} vào chi phí ${Vocab.refurb} của '
                    '${Vocab.unit}.'
              : 'Đã xuất ${materialNum(mv.qty)} ${mv.name}.',
          messenger: messenger,
        );
      }
      navigator.pop();
    } on ValidationException catch (e) {
      if (!mounted) return;
      final byField = {
        for (final f in e.errors.keys) f: e.errors[f]!.firstOrNull ?? '',
      };
      // Ô không có trên màn (vd `use`) → câu chung, không nuốt.
      final shown = _isIn ? _inFields : _outFields;
      final other = [
        for (final e in byField.entries)
          if (!shown.contains(e.key)) e.value,
      ];
      setState(() {
        _busy = false;
        _errors = byField;
        _general = byField.isEmpty
            ? humanError(e)
            : other.isEmpty
            ? null
            : other.join(' ');
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _general = humanError(e);
      });
    }
  }

  static const _inFields = {
    'material_id',
    'name',
    'unit',
    'min',
    'qty',
    'price',
    'date',
    'place',
    'account_id',
    'note',
  };
  static const _outFields = {
    'material_id',
    'qty',
    'date',
    'unit_id',
    'service_id',
    'note',
  };

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(workMaterialsProvider);
    final data = async.valueOrNull;
    if (data == null) {
      return Scaffold(
        appBar: const OmniAppBar(
          title: 'Ghi vật tư',
          showAccount: false,
          close: true,
        ),
        body: switch (async) {
          AsyncError(:final error) => OmniErrorView(
            error: error,
            onRetry: () => ref.invalidate(workMaterialsProvider),
          ),
          _ => const Padding(
            padding: EdgeInsets.all(OmniSpacing.lg),
            child: OmniSkeletonList(inline: true, height: 56),
          ),
        },
      );
    }
    _initPick(data);
    final perms = ref.watch(materialPermsProvider);
    final money = perms.cost;
    final material = data.byId(_materialId);
    final locked = ref.watch(workLockedThroughProvider).valueOrNull;
    final lockError = workMonthLocked(_date, locked)
        ? workPeriodLockedText(locked!)
        : null;
    final today = ref.watch(workTodayProvider);
    final qty = _qtyValue;
    final unitName = _isIn
        ? (material?.unit ??
              (_unit.text.trim().isEmpty ? 'cái' : _unit.text.trim()))
        : (material?.unit ?? '');
    final dateText = _date == today
        ? 'Hôm nay, ${workDm(_date)}'
        : workDmy(_date);

    final text = _field;

    final materialRow = OmniGroupRow(
      key: const ValueKey('mat-f-material'),
      title: 'Vật tư',
      value: material != null
          ? material.option
          : _isIn
          ? '+ Vật tư mới'
          : 'Chọn',
      error: _errors['material_id'],
      onTap: _busy ? null : () => _pickMaterial(data),
    );

    final qtyField = OmniGroupField(
      key: const ValueKey('mat-f-qty-field'),
      label: _isIn ? 'Số lượng nhập' : 'Số lượng',
      required: true,
      error: _errors['qty'],
      hint: _isIn
          ? null
          : switch (materialOutValue(material, qty)) {
              final v? => 'Giá trị ${Formatters.vnd(v)} theo giá vốn bình quân',
              null => null,
            },
      child: Row(
        children: [
          Expanded(
            child: text(
              _qty,
              key: 'qty',
              hint: '0',
              maxLength: 7,
              digits: true,
              style: OmniType.money,
            ),
          ),
          if (unitName.isNotEmpty)
            Text(
              unitName,
              style: OmniType.body.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
        ],
      ),
    );

    final dateRow = OmniGroupRow(
      key: const ValueKey('mat-f-date'),
      title: _isIn ? 'Ngày nhập' : 'Ngày',
      value: dateText,
      error: _errors['date'] ?? lockError,
      onTap: _busy ? null : _pickDate,
    );

    final noteField = OmniGroupField(
      label: 'Ghi chú',
      error: _errors['note'],
      child: text(_note, key: 'note', hint: 'Thêm', maxLength: 500),
    );

    final children = _isIn
        ? _inForm(
            context,
            materialRow: materialRow,
            qtyField: qtyField,
            dateRow: dateRow,
            noteField: noteField,
            money: money,
            qty: qty,
          )
        : _outForm(
            context,
            data: data,
            materialRow: materialRow,
            qtyField: qtyField,
            dateRow: dateRow,
            noteField: noteField,
          );

    final body = ListView(
      key: const ValueKey('mat-form'),
      padding: EdgeInsets.fromLTRB(
        OmniSpacing.lg,
        OmniSpacing.md,
        OmniSpacing.lg,
        OmniDockLayer.listBottom(context),
      ),
      children: [
        OmniSegmented(
          key: const ValueKey('mat-kind'),
          labels: const ['Nhập', 'Xuất'],
          index: _isIn ? 0 : 1,
          onChanged: _busy ? (_) {} : (i) => _switch(i == 0, data),
        ),
        const SizedBox(height: OmniSpacing.md),
        ...children,
        if (_general != null) WorkErrorLine(text: _general!),
      ],
    );

    final qtyLabel = qty > 0 ? ' ${materialQty(qty, unitName)}' : '';
    final label = _isIn
        ? 'Nhập$qtyLabel'
              '${money && qty > 0 && _price > 0 ? ' · ${Formatters.vnd(qty * _price)}' : ''}'
        : 'Xuất$qtyLabel';
    final dock = OmniBottomDock(
      key: const ValueKey('mat-dock-submit'),
      action: FilledButton(
        key: const ValueKey('mat-submit'),
        onPressed: _busy || lockError != null
            ? null
            : () => _submit(data, money),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(label, maxLines: 1),
        ),
      ),
    );

    return Scaffold(
      appBar: const OmniAppBar(
        title: 'Ghi vật tư',
        showAccount: false,
        close: true,
      ),
      body: OmniDockLayer(body: body, dock: dock),
    );
  }

  /// Ô chữ / số trần trong dòng nhóm; sửa ô đang báo lỗi thì bỏ lỗi đó.
  Widget _field(
    TextEditingController c, {
    required String key,
    String? hint,
    int maxLength = 200,
    bool digits = false,
    TextStyle? style,
  }) => TextField(
    key: ValueKey('mat-f-$key'),
    controller: c,
    maxLength: maxLength,
    enabled: !_busy,
    keyboardType: digits ? TextInputType.number : TextInputType.text,
    inputFormatters: digits
        ? [FilteringTextInputFormatter.digitsOnly]
        : const <TextInputFormatter>[],
    textCapitalization: digits
        ? TextCapitalization.none
        : TextCapitalization.sentences,
    style: style ?? OmniType.body,
    onChanged: (_) {
      if (_errors.containsKey(key)) setState(() => _clear([key]));
    },
    decoration: omniBareDecoration(
      InputDecoration(hintText: hint, counterText: ''),
    ),
  );

  List<Widget> _inForm(
    BuildContext context, {
    required Widget materialRow,
    required Widget qtyField,
    required Widget dateRow,
    required Widget noteField,
    required bool money,
    required int qty,
  }) {
    final text = _field;
    final isNew = _materialId == null;
    final accountsAsync = money ? ref.watch(workMoneyAccountsProvider) : null;
    final accounts = accountsAsync?.valueOrNull ?? const <WorkMoneyAccount>[];
    final accountName = _account == null
        ? '— Không ghi sổ quỹ'
        : accounts
                  .where((a) => a.id == _account)
                  .map((a) => a.name)
                  .firstOrNull ??
              '—';
    return [
      OmniGroupSection(
        dividerIndent: 14,
        children: [
          materialRow,
          if (isNew) ...[
            OmniGroupField(
              key: const ValueKey('mat-f-name-field'),
              label: 'Tên vật tư',
              required: true,
              error: _errors['name'],
              child: text(
                _name,
                key: 'name',
                hint: Vocab.isPiano
                    ? 'Ví dụ: Dây đàn số 14'
                    : 'Ví dụ: Băng keo đóng gói',
                maxLength: 120,
              ),
            ),
            OmniGroupField(
              label: 'Đơn vị',
              error: _errors['unit'],
              child: text(_unit, key: 'unit', maxLength: 20),
            ),
            OmniGroupField(
              label: 'Tồn tối thiểu (để nhắc)',
              error: _errors['min'],
              child: text(
                _min,
                key: 'min',
                hint: '0',
                maxLength: 7,
                digits: true,
                style: OmniType.money,
              ),
            ),
          ],
        ],
      ),
      const SizedBox(height: OmniSpacing.md),
      OmniGroupSection(
        dividerIndent: 14,
        children: [
          qtyField,
          if (money)
            OmniGroupRow(
              key: const ValueKey('mat-f-price'),
              title: 'Đơn giá',
              value: Formatters.vnd(_price),
              subtitle: qty > 0 && _price > 0
                  ? 'Thành tiền ${Formatters.vnd(qty * _price)}'
                  : null,
              error: _errors['price'],
              onTap: _busy ? null : _pickPrice,
            ),
          dateRow,
          OmniGroupField(
            label: 'Nơi mua',
            error: _errors['place'],
            child: text(_place, key: 'place', hint: 'Thêm'),
          ),
          if (money)
            OmniGroupRow(
              key: const ValueKey('mat-f-account'),
              title: 'Trả từ tài khoản',
              value: switch (accountsAsync) {
                AsyncError() when _account != null => 'Chưa tải được',
                _ => accountName,
              },
              subtitle: 'Chọn “Không ghi sổ quỹ” nếu đã trả ở nơi khác',
              error:
                  _errors['account_id'] ??
                  (accountsAsync is AsyncError<List<WorkMoneyAccount>>
                      ? humanError(accountsAsync.error)
                      : null),
              onTap: _busy || accountsAsync is! AsyncData
                  ? null
                  : () => _pickAccount(accounts),
            ),
          noteField,
        ],
      ),
      WorkNoteLine(
        text:
            'Chưa tính vào chi phí; xuất cho ${Vocab.unit} mới cộng vào ${Vocab.refurb}',
      ),
    ];
  }

  List<Widget> _outForm(
    BuildContext context, {
    required WorkMaterialsData data,
    required Widget materialRow,
    required Widget qtyField,
    required Widget dateRow,
    required Widget noteField,
  }) {
    final services = data.services;
    final warranties =
        ref.watch(openWarrantyClaimOptionsProvider).valueOrNull ??
        const <WarrantyClaimOption>[];
    // Web chỉ cho chọn Phiếu dịch vụ khi có phiếu (người có `work.services`),
    // và chọn Bảo hành khi có yêu cầu bảo hành đang mở.
    final uses = [
      for (final u in MaterialUse.values)
        if ((u != MaterialUse.service || services.isNotEmpty) &&
            (u != MaterialUse.warranty || warranties.isNotEmpty))
          u,
    ];
    final serviceLabel = services
        .where((s) => s.id == _serviceId)
        .map((s) => s.label)
        .firstOrNull;
    final warrantyLabel = warranties
        .where((c) => c.id == _warrantyClaimId)
        .map((c) => c.label)
        .firstOrNull;
    return [
      OmniGroupSection(
        dividerIndent: 14,
        children: [materialRow, qtyField, dateRow],
      ),
      const WorkHeader('Dùng cho'),
      Wrap(
        key: const ValueKey('mat-f-uses'),
        spacing: OmniSpacing.sm,
        runSpacing: OmniSpacing.sm,
        children: [
          for (final u in uses)
            OmniChoicePill(
              key: ValueKey('mat-use-${u.wire}'),
              label: u.label,
              selected: _use == u,
              onTap: _busy
                  ? null
                  : () => setState(() {
                      _use = u;
                      _clear(['unit_id', 'service_id', 'warranty_claim_id']);
                    }),
            ),
        ],
      ),
      const SizedBox(height: OmniSpacing.md),
      OmniGroupSection(
        dividerIndent: 14,
        children: [
          if (_use == MaterialUse.unit)
            OmniGroupRow(
              key: const ValueKey('mat-f-unit'),
              icon: LucideIcons.piano,
              title: '${Vocab.unitNounCap} trong kho',
              value: _unitPick?.label ?? 'Chọn',
              error: _errors['unit_id'],
              onTap: _busy ? null : _pickUnit,
            ),
          if (_use == MaterialUse.service)
            OmniGroupRow(
              key: const ValueKey('mat-f-service'),
              icon: LucideIcons.clipboardList,
              title: 'Phiếu dịch vụ',
              value: serviceLabel ?? 'Chọn',
              error: _errors['service_id'],
              onTap: _busy ? null : () => _pickService(services),
            ),
          if (_use == MaterialUse.warranty)
            OmniGroupRow(
              key: const ValueKey('mat-f-warranty'),
              icon: LucideIcons.shieldCheck,
              title: 'Yêu cầu bảo hành',
              value: warrantyLabel ?? 'Chọn',
              error: _errors['warranty_claim_id'],
              onTap: _busy ? null : () => _pickWarranty(warranties),
            ),
          noteField,
        ],
      ),
      if (_use == MaterialUse.unit)
        WorkNoteLine(
          text: 'Giá trị cộng vào chi phí ${Vocab.refurb} của ${Vocab.unit}',
        ),
    ];
  }
}
