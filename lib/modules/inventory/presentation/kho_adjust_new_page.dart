import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/error/app_exception.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../application/kho_moi_providers.dart';
import '../domain/inventory_format.dart';
import '../domain/inventory_models.dart' show MoneyAccount;
import '../domain/kho_moi_models.dart';
import 'widgets/inventory_ui.dart';
import 'widgets/kho_catalog_ui.dart';
import 'widgets/kho_files_ui.dart';
import 'widgets/kho_moi_ui.dart';
import 'widgets/money_keypad_sheet.dart';

/// Một dòng hàng mới chọn sẵn của phiếu (lập lại từ phiếu bị từ chối).
typedef KhoAdjustPrefillItem = ({String id, String name, int qty});

/// Mở form lập phiếu điều chỉnh (artifact kho-adjust-new). Chọn sẵn [units]
/// (từ trang cây, kết quả kiểm kê), [items], [reason], kho, người mua, tiền,
/// ghi chú, tệp (lập lại từ phiếu bị từ chối). Trả phiếu đã lập.
Future<KhoAdjustDoc?> openKhoAdjustNew(
  BuildContext context, {
  String? reason,
  List<KhoAdjustPickUnit> units = const [],
  List<KhoAdjustPrefillItem> items = const [],
  String? warehouseId,
  String? buyer,
  int amount = 0,
  String? note,
  List<KhoFile> files = const [],
}) => Navigator.of(context, rootNavigator: true).push<KhoAdjustDoc>(
  omniPageRoute(
    context: context,
    fullscreenDialog: true,
    builder: (_) => KhoAdjustNewPage(
      reason: reason,
      units: units,
      items: items,
      warehouseId: warehouseId,
      buyer: buyer,
      amount: amount,
      note: note,
      files: files,
    ),
  ),
);

/// Lập / Đề xuất phiếu điều chỉnh (web `AdjustDialog`; `POST
/// /kho/adjustments`, `kho.adjust`, gửi `Idempotency-Key`).
///
/// - Lý do một chạm: Hỏng · Mất · Thanh lý · Dùng nội bộ.
/// - Ngày phiếu (không sau hôm nay; tháng đã khoá sổ chặn như API) · Kho.
/// - Hàng: cây Còn bán của kho (cây Đã giữ không điều chỉnh được) + hàng mới
///   còn ở kho (số lượng ≤ còn).
/// - Thanh lý: Người mua · Thu về · Tài khoản nhận (thu về > 0 thì bắt buộc,
///   một tài khoản → chọn sẵn).
/// - Ghi chú · Ảnh, biên bản (tối đa 20 tệp, ≤ 10 MB).
/// - Người không có `kho.adjust.approve`: "Gửi đề xuất N món" (Chờ duyệt);
///   người duyệt được: "Ghi N món" (rời tồn ngay). 422 dưới đúng ô.
class KhoAdjustNewPage extends ConsumerStatefulWidget {
  const KhoAdjustNewPage({
    super.key,
    this.reason,
    this.units = const [],
    this.items = const [],
    this.warehouseId,
    this.buyer,
    this.amount = 0,
    this.note,
    this.files = const [],
  });

  final String? reason;
  final List<KhoAdjustPickUnit> units;
  final List<KhoAdjustPrefillItem> items;
  final String? warehouseId;
  final String? buyer;
  final int amount;
  final String? note;
  final List<KhoFile> files;

  @override
  ConsumerState<KhoAdjustNewPage> createState() => _KhoAdjustNewPageState();
}

class _KhoAdjustNewPageState extends ConsumerState<KhoAdjustNewPage> {
  late String _reason = widget.reason ?? 'damaged';
  late final List<KhoAdjustPickUnit> _units = [...widget.units];
  late final List<KhoAdjustPrefillItem> _items = [...widget.items];
  late String? _warehouse = widget.warehouseId;
  late int _amount = widget.amount;
  late final _buyer = TextEditingController(text: widget.buyer ?? '');
  late final _note = TextEditingController(text: widget.note ?? '');
  late final List<KhoFile> _files = [...widget.files];
  List<MoneyAccount>? _accounts;
  MoneyAccount? _account;
  late DateTime _today;
  late DateTime _date;
  int _uploading = 0;
  bool _saving = false;
  Map<String, String> _errors = const {};

  /// Trần tệp của một phiếu (`Attachments::MAX`).
  static const _maxFiles = 20;

  @override
  void initState() {
    super.initState();
    final t = DateTime.tryParse(ref.read(khoTodayProvider)) ?? DateTime.now();
    _today = DateTime(t.year, t.month, t.day);
    _date = _today;
    khoMoneyAccounts(ref).then((list) {
      if (!mounted) return;
      setState(() {
        _accounts = list;
        if (list.length == 1) _account = list.single;
      });
    });
  }

  @override
  void dispose() {
    _buyer.dispose();
    _note.dispose();
    super.dispose();
  }

  bool get _liquidated => _reason == 'liquidated';

  bool get _needsAccount =>
      _liquidated && _amount > 0 && (_accounts?.isNotEmpty ?? false);

  String get _ymd => InventoryFormat.isoDay(_date);

  void _clear(String key) {
    if (_errors.containsKey(key)) {
      setState(() => _errors = {..._errors}..remove(key));
    }
  }

  /// Kho của phiếu: kho chọn, không thì kho mặc định / kho đầu (web).
  String? _wh(KhoMeta meta) {
    if (_warehouse != null) return _warehouse;
    final active = [
      for (final w in meta.warehouses)
        if (!w.off) w,
    ];
    return (active.where((w) => w.isDefault).firstOrNull ?? active.firstOrNull)
        ?.id;
  }

  List<KhoAdjustPickItem> _pickItems(List<KhoItem> all, String? wh) => [
    for (final i in _items)
      (
        id: i.id,
        name: i.name,
        qty: i.qty,
        left: () {
          final it = all.where((x) => x.id == i.id).firstOrNull;
          if (it == null) return i.qty;
          return wh == null ? it.qty : khoItemQtyAt(it, wh);
        }(),
      ),
  ];

  Future<void> _pickDate() async {
    final d = await pickOmniDate(
      context: context,
      initialDate: _date,
      firstDate: DateTime(_today.year - 2, _today.month, _today.day),
      // Ngày phiếu không sau hôm nay (API `KhoRules::pastDate`).
      lastDate: _today,
      helpText: 'Ngày phiếu',
    );
    if (d == null || !mounted) return;
    setState(() => _date = DateTime(d.year, d.month, d.day));
    _clear('date');
  }

  Future<void> _pickWarehouse(KhoMeta meta) async {
    final r = await showInvOptions<String>(
      context: context,
      title: 'Kho',
      options: [
        for (final w in meta.warehouses)
          if (!w.off) (w.id, w.name),
      ],
      selected: _wh(meta),
    );
    if (r?.value == null || !mounted || r!.value == _wh(meta)) return;
    // Đổi kho: cây và hàng mới theo kho cũ bỏ ra (web lọc theo kho).
    setState(() {
      _warehouse = r.value;
      _units.clear();
      _items.clear();
    });
  }

  Future<void> _add(KhoMeta meta) async {
    final r = await showInvOptions<String>(
      context: context,
      title: 'Thêm hàng',
      options: [
        ('unit', '${Vocab.goodsCap} từng ${Vocab.unit}'),
        ('item', 'Hàng mới'),
      ],
    );
    if (!mounted) return;
    switch (r?.value) {
      case 'unit':
        final picked = await showOmniSheet<List<KhoAdjustPickUnit>>(
          context: context,
          expand: true,
          builder: (_) =>
              _UnitPickSheet(warehouseId: _wh(meta), picked: _units),
        );
        if (picked == null || !mounted) return;
        setState(() {
          _units
            ..clear()
            ..addAll(picked);
        });
        _clear('unit_ids');
      case 'item':
        await _addItem(meta);
    }
  }

  Future<void> _addItem(KhoMeta meta) async {
    final all = await ref.read(khoItemsProvider.future);
    if (!mounted) return;
    final wh = _wh(meta);
    final have = {for (final i in _items) i.id};
    final here = [
      for (final i in all)
        if (!have.contains(i.id) &&
            (wh == null ? i.qty : khoItemQtyAt(i, wh)) > 0)
          i,
    ];
    if (here.isEmpty) {
      InvUi.toast(context, 'Kho này không còn hàng mới.');
      return;
    }
    final r = await showInvOptions<String>(
      context: context,
      title: 'Thêm hàng mới',
      options: [
        for (final i in here)
          (
            i.id,
            '${i.fullName} · còn '
                '${InventoryFormat.number(wh == null ? i.qty : khoItemQtyAt(i, wh))}',
          ),
      ],
    );
    final item = here.where((i) => i.id == r?.value).firstOrNull;
    if (item == null || !mounted) return;
    setState(() => _items.add((id: item.id, name: item.fullName, qty: 1)));
  }

  Future<void> _pickAmount() async {
    final v = await showMoneyKeypad(
      context: context,
      title: 'Thu về',
      initial: _amount,
    );
    if (v == null || !mounted) return;
    setState(() => _amount = v);
    _clear('amount');
  }

  Future<void> _pickAccount() async {
    final list = _accounts ?? const <MoneyAccount>[];
    if (list.isEmpty) return;
    final r = await showInvOptions<String>(
      context: context,
      title: 'Tài khoản nhận',
      selected: _account?.id,
      options: [for (final a in list) (a.id, a.name)],
    );
    final id = r?.value;
    if (id == null || !mounted) return;
    setState(() => _account = list.firstWhere((a) => a.id == id));
    _clear('account_id');
  }

  Future<void> _attach(KhoPickSource source) async {
    if (_files.length + _uploading >= _maxFiles) return;
    setState(() => _uploading++);
    final f = await pickAndUploadKhoFile(context, ref, source);
    if (!mounted) return;
    setState(() {
      _uploading--;
      if (f != null) _files.add(f);
    });
  }

  Future<void> _save(KhoMeta meta, List<KhoAdjustPickItem> items) async {
    if (_saving) return;
    final dot4 = ref.read(khoDot4Provider);
    final body = khoAdjustBody(
      reason: _reason,
      units: _units,
      items: items,
      warehouseId: _wh(meta),
      amount: _amount,
      accountId: _account?.id,
      note: _note.text,
      dot4: dot4,
      date: _ymd,
      buyer: _buyer.text,
      files: _files,
    );
    setState(() {
      _saving = true;
      _errors = const {};
    });
    try {
      final d = await ref.read(khoAdjustActionsProvider).create(body);
      if (!mounted) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      Navigator.of(context).pop(d);
      showOmniToast(
        null,
        d.pending
            ? 'Đã gửi đề xuất ${d.code} cho quản trị duyệt.'
            : 'Đã ghi · ${d.code}',
        messenger: messenger,
      );
    } on ValidationException catch (e) {
      if (!mounted) return;
      final fields = khoFieldErrors(e);
      setState(() {
        _saving = false;
        _errors = fields.isEmpty ? {'unit_ids': e.message} : fields;
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _errors = {'unit_ids': InvUi.error(e)};
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final meta = ref.watch(khoMetaProvider).valueOrNull ?? const KhoMeta();
    final dot4 = ref.watch(khoDot4Provider);
    final propose = meta.adjustNeedsApproval;
    final all = ref.watch(khoItemsProvider).valueOrNull ?? const <KhoItem>[];
    final wh = _wh(meta);
    final items = _pickItems(all, wh);
    final pieces = khoAdjustPieces(_units, items);
    final locked = meta.lockedThrough;
    final lockedError = dot4 && khoMonthLocked(_ymd, locked)
        ? khoPeriodLockedText(locked!)
        : null;
    final overStock = items.any((i) => i.qty > i.left);
    final ready =
        !_saving &&
        _uploading == 0 &&
        pieces > 0 &&
        !overStock &&
        lockedError == null &&
        (!_needsAccount || _account != null);
    final verb = propose ? 'Gửi đề xuất' : 'Ghi';
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final full = _files.length + _uploading >= _maxFiles;
    final dateText = _date == _today
        ? 'Hôm nay, ${KhoUi.dayMonth(_ymd)}'
        : InventoryFormat.dmy(_ymd);
    final activeWh = [
      for (final w in meta.warehouses)
        if (!w.off) w,
    ];

    final dock = OmniBottomDock(
      key: const ValueKey('kho-adj-new-dock'),
      action: FilledButton(
        key: const ValueKey('kho-adj-new-save'),
        onPressed: ready ? () => _save(meta, items) : null,
        child: Text(_saving ? 'Đang ghi…' : '$verb $pieces món', maxLines: 1),
      ),
    );

    final sections = <Widget>[
      Wrap(
        key: const ValueKey('kho-adj-new-reasons'),
        spacing: OmniSpacing.sm,
        runSpacing: OmniSpacing.sm,
        children: [
          for (final (key, label) in khoAdjustReasons)
            OmniChoicePill(
              key: ValueKey('kho-adj-reason-$key'),
              label: label,
              selected: _reason == key,
              onTap: _saving
                  ? () {}
                  : () => setState(() {
                      _reason = key;
                      _errors = {..._errors}..remove('reason');
                    }),
            ),
        ],
      ),
      if (propose)
        Text(
          'Phiếu chờ quản trị duyệt. Hàng chỉ rời tồn kho khi được duyệt.',
          key: const ValueKey('kho-adj-new-propose'),
          style: OmniType.caption.copyWith(color: muted),
        ),
      if (dot4 || activeWh.length > 1)
        OmniGroupSection(
          key: const ValueKey('kho-adj-new-head'),
          dividerIndent: 14,
          children: [
            if (dot4)
              OmniGroupRow(
                key: const ValueKey('kho-adj-new-date'),
                title: 'Ngày phiếu',
                value: dateText,
                error: lockedError ?? _errors['date'],
                onTap: _saving ? null : _pickDate,
              ),
            if (activeWh.length > 1)
              OmniGroupRow(
                key: const ValueKey('kho-adj-new-warehouse'),
                title: 'Kho',
                value: meta.warehouseName(wh) ?? 'Chọn kho',
                onTap: _saving ? null : () => _pickWarehouse(meta),
              ),
          ],
        ),
      OmniGroupSection(
        key: const ValueKey('kho-adj-new-goods'),
        title: 'Hàng · $pieces món',
        trailingTitle: KhoGroupAction(
          key: const ValueKey('kho-adj-new-add'),
          label: '+ ${Vocab.unitCap} · Hàng mới',
          onPressed: _saving ? null : () => _add(meta),
        ),
        dividerIndent: 14,
        footer:
            'Chỉ ${Vocab.unit} còn bán; ${Vocab.unit} đang giữ cho đơn không điều chỉnh được.',
        children: [
          for (final u in _units)
            OmniGroupRow(
              key: ValueKey('kho-adj-new-unit-${u.id}'),
              title: u.name.isEmpty ? Vocab.unitNounCap : u.name,
              subtitle: u.serial.isEmpty ? 'không serial' : u.serial,
              chevron: false,
              trailing: IconButton(
                tooltip: 'Bỏ ${u.name}',
                constraints: const BoxConstraints.tightFor(
                  width: 44,
                  height: 44,
                ),
                onPressed: _saving
                    ? null
                    : () => setState(() => _units.remove(u)),
                icon: Icon(LucideIcons.x, size: OmniIconSize.sm, color: muted),
              ),
            ),
          for (var i = 0; i < items.length; i++)
            OmniGroupRow(
              key: ValueKey('kho-adj-new-item-${items[i].id}'),
              title: items[i].name,
              subtitle: 'còn ${InventoryFormat.number(items[i].left)}',
              error:
                  _errors['items.$i.qty'] ??
                  (items[i].qty > items[i].left
                      ? 'Không đủ hàng còn bán trong kho.'
                      : null),
              chevron: false,
              trailing: InvStepper(
                value: items[i].qty,
                min: 0,
                max: items[i].left < 1 ? 1 : items[i].left,
                onChanged: _saving
                    ? (_) {}
                    : (v) => setState(() {
                        if (v <= 0) {
                          _items.removeAt(i);
                        } else {
                          _items[i] = (
                            id: _items[i].id,
                            name: _items[i].name,
                            qty: v,
                          );
                        }
                      }),
              ),
            ),
          if (_units.isEmpty && items.isEmpty)
            const InvMutedRow('Chưa chọn hàng'),
          if (_errors['unit_ids'] ?? _errors['items'] case final m?)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 4, 14, 10),
              child: Text(
                m,
                key: const ValueKey('kho-adj-new-goods-error'),
                style: OmniType.bodySm.copyWith(
                  color: OmniColors.dangerTextOf(context),
                ),
              ),
            ),
        ],
      ),
      if (_liquidated)
        OmniGroupSection(
          key: const ValueKey('kho-adj-new-liq'),
          title: 'Thanh lý',
          dividerIndent: 14,
          children: [
            if (dot4)
              KhoTextField(
                label: 'Người mua',
                controller: _buyer,
                fieldKey: const ValueKey('kho-adj-new-buyer'),
                placeholder: 'Không bắt buộc',
                error: _errors['buyer'],
                maxLength: 160,
                enabled: !_saving,
              ),
            OmniGroupRow(
              key: const ValueKey('kho-adj-new-amount'),
              title: 'Thu về',
              value: KhoUi.vnd(_amount),
              error: _errors['amount'],
              onTap: _saving ? null : _pickAmount,
            ),
            if (_needsAccount)
              OmniGroupRow(
                key: const ValueKey('kho-adj-new-account'),
                title: 'Tài khoản nhận',
                value: _account?.name ?? 'Chọn tài khoản',
                error:
                    _errors['account_id'] ??
                    (_account == null
                        ? 'Có tiền thu về thì chọn tài khoản nhận tiền.'
                        : null),
                chevron: (_accounts?.length ?? 0) > 1,
                onTap: _saving || (_accounts?.length ?? 0) < 2
                    ? null
                    : _pickAccount,
              ),
          ],
        ),
      OmniGroupSection(
        key: const ValueKey('kho-adj-new-extra'),
        dividerIndent: 14,
        children: [
          KhoTextField(
            label: 'Ghi chú',
            controller: _note,
            fieldKey: const ValueKey('kho-adj-new-note'),
            placeholder: 'Không bắt buộc',
            error: _errors['note'],
            maxLength: 2000,
            maxLines: 3,
            enabled: !_saving,
          ),
        ],
      ),
      if (dot4)
        OmniGroupSection(
          key: const ValueKey('kho-adj-new-files'),
          title: 'Ảnh, biên bản · ${_files.length}',
          dividerIndent: 54,
          children: [
            for (final f in _files)
              OmniGroupRow(
                key: ValueKey('kho-adj-new-file-${f.id}'),
                icon: f.isImage ? LucideIcons.image : LucideIcons.fileText,
                title: f.name,
                subtitle: f.meta(),
                chevron: false,
                trailing: IconButton(
                  tooltip: 'Bỏ tệp ${f.name}',
                  constraints: const BoxConstraints.tightFor(
                    width: 44,
                    height: 44,
                  ),
                  onPressed: _saving
                      ? null
                      : () => setState(() => _files.remove(f)),
                  icon: Icon(
                    LucideIcons.x,
                    size: OmniIconSize.sm,
                    color: muted,
                  ),
                ),
              ),
            if (_uploading > 0)
              const OmniGroupRow(
                key: ValueKey('kho-adj-new-uploading'),
                leading: SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                title: 'Đang tải tệp…',
                chevron: false,
              ),
            OmniGroupRow(
              key: const ValueKey('kho-adj-new-camera'),
              icon: LucideIcons.camera,
              title: 'Chụp biên bản',
              accent: true,
              chevron: false,
              onTap: _saving || full
                  ? null
                  : () => _attach(KhoPickSource.camera),
            ),
            OmniGroupRow(
              key: const ValueKey('kho-adj-new-attach'),
              icon: LucideIcons.paperclip,
              title: 'Đính kèm tệp',
              accent: true,
              chevron: false,
              onTap: _saving || full ? null : () => _attach(KhoPickSource.file),
            ),
          ],
        ),
    ];

    return Scaffold(
      appBar: OmniAppBar(
        title: propose ? 'Đề xuất điều chỉnh kho' : 'Lập phiếu điều chỉnh',
        close: true,
        showAccount: false,
      ),
      body: OmniDockLayer(
        dock: dock,
        body: ListView(
          key: const ValueKey('kho-adj-new-list'),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: EdgeInsets.fromLTRB(
            16,
            8,
            16,
            OmniDockLayer.listBottom(context),
          ),
          children: [
            for (var i = 0; i < sections.length; i++) ...[
              if (i > 0) const SizedBox(height: OmniGroupSection.gap),
              sections[i],
            ],
          ],
        ),
      ),
    );
  }
}

/// Chọn cây Còn bán của kho (`GET /kho/units?tab=available&warehouse_id=`,
/// tìm serial / model). Trả danh sách đã chọn.
class _UnitPickSheet extends ConsumerStatefulWidget {
  const _UnitPickSheet({required this.warehouseId, required this.picked});

  final String? warehouseId;
  final List<KhoAdjustPickUnit> picked;

  @override
  ConsumerState<_UnitPickSheet> createState() => _UnitPickSheetState();
}

class _UnitPickSheetState extends ConsumerState<_UnitPickSheet> {
  late final List<KhoAdjustPickUnit> _picked = [...widget.picked];
  String _q = '';

  bool _has(String id) => _picked.any((p) => p.id == id);

  void _toggle(KhoUnit u) => setState(() {
    if (_has(u.id)) {
      _picked.removeWhere((p) => p.id == u.id);
    } else {
      _picked.add((id: u.id, name: u.name, serial: u.serial));
    }
  });

  @override
  Widget build(BuildContext context) {
    final res = ref.watch(
      khoUnitPickProvider((
        tab: 'available',
        q: _q,
        warehouseId: widget.warehouseId,
      )),
    );
    final units = res.valueOrNull ?? const <KhoUnit>[];
    return OmniSheetBody(
      header: OmniSheetHeader(
        title: 'Chọn ${Vocab.unit}',
        subtitle: 'Chỉ ${Vocab.unit} còn bán · đã chọn ${_picked.length}',
      ),
      footer: FilledButton(
        key: const ValueKey('kho-adj-pick-done'),
        onPressed: () => Navigator.of(context).pop(_picked),
        child: Text('Xong · ${KhoUi.units(_picked.length)}', maxLines: 1),
      ),
      children: [
        OmniSearchField(
          fieldKey: const ValueKey('kho-adj-pick-search'),
          hint: 'Serial, model',
          dense: true,
          onChanged: (v) => setState(() => _q = v.trim()),
        ),
        OmniGroupSection(
          dividerIndent: 54,
          children: [
            if (res.isLoading && units.isEmpty)
              const InvMutedRow('Đang tải…')
            else if (units.isEmpty)
              InvMutedRow('Không có ${Vocab.unit} nào khớp'),
            for (final u in units)
              OmniGroupRow(
                key: ValueKey('kho-adj-pick-${u.id}'),
                leading: OmniCheckMark(checked: _has(u.id)),
                title: u.name.isEmpty ? Vocab.unitNounCap : u.name,
                subtitle: [
                  if (u.serial.isNotEmpty) u.serial,
                  if ((u.lotText ?? '').isNotEmpty) u.lotText!,
                ].join(' · '),
                chevron: false,
                onTap: () => _toggle(u),
              ),
          ],
        ),
      ],
    );
  }
}
