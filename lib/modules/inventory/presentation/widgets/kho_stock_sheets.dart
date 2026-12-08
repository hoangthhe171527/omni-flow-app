import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/domain/industry_vocabulary.dart';
import '../../../../core/error/app_exception.dart';
import '../../../../core/search/omni_fold.dart';
import '../../../../core/utils/thousands_input_formatter.dart';
import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../application/kho_moi_providers.dart';
import '../../domain/inventory_format.dart';
import '../../domain/kho_lot_models.dart' show KhoLot, KhoSupplier;
import '../../domain/kho_moi_models.dart';
import 'inventory_ui.dart';

/// Khay của màn Tồn kho (KHO-1, artifact `kho.src.html`): Lọc + Sắp xếp
/// (kho-stock-filter), Lọc cột (kho-stock-values), Cột hiển thị
/// (kho-stock-view), Chuyển nhanh (kho-transfer), Sửa nhanh (sửa tại chỗ của
/// web, `kho.adjust`). Nhãn theo `omni-flow/src/locales/vi/kho.json`.

// ---------------------------------------------------------------- Lọc

/// Khay Lọc: Loại hàng + Tân trang (viên), Kho · Lô · Nguồn · Nhà cung cấp ·
/// Kênh bán · Lọc cột · Sắp xếp (dòng chọn). Nút đáy "Xem N cây" đếm sống
/// theo `/kho/units/summary`. Áp khi bấm nút; kéo xuống = huỷ.
Future<KhoStockQuery?> showKhoStockFilterSheet(
  BuildContext context, {
  required KhoStockQuery query,
}) => showOmniSheet<KhoStockQuery>(
  context: context,
  radius: OmniFilterHeader.sheetRadius,
  builder: (_) => _FilterSheet(query: query),
);

class _FilterSheet extends ConsumerStatefulWidget {
  const _FilterSheet({required this.query});
  final KhoStockQuery query;

  @override
  ConsumerState<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends ConsumerState<_FilterSheet> {
  late KhoStockQuery _d = widget.query;

  void _set(KhoStockQuery q) => setState(() => _d = q);

  Future<void> _pick<T>({
    required String title,
    required List<(T, String)> options,
    required T? selected,
    required void Function(T? value) apply,
  }) async {
    final r = await showInvOptions<T>(
      context: context,
      title: title,
      options: options,
      selected: selected,
      allLabel: 'Tất cả',
    );
    if (r == null || !mounted) return;
    apply(r.value);
  }

  Widget _chips<T>(String title, List<(T, String)> options, T? on, String id) {
    if (options.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OmniFilterGroupLabel(
            title: title,
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Wrap(
              spacing: OmniSpacing.sm,
              children: [
                for (final (v, label) in options)
                  OmniFilterPill(
                    key: ValueKey('kho-filter-$id-$label'),
                    label: label,
                    selected: v == on,
                    onTap: () => _set(switch (id) {
                      'kind' => _d.copyWith(kindId: v == on ? null : v),
                      _ => _d.copyWith(work: v == on ? null : v),
                    }),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final meta = ref.watch(khoMetaProvider).valueOrNull ?? const KhoMeta();
    final dot4 = ref.watch(khoDot4Provider);
    final cost = ref.watch(khoMoiPermsProvider).cost;
    final lots = ref.watch(khoLotsProvider).valueOrNull ?? const <KhoLot>[];
    final suppliers = dot4
        ? ref.watch(khoSuppliersProvider).valueOrNull ?? const <KhoSupplier>[]
        : const <KhoSupplier>[];
    final sum = ref.watch(khoStockSummaryProvider(_d.summaryKey));
    final count = sum.isLoading ? null : sum.valueOrNull?.tabs[_d.tab.wire];
    final noSupplier = sum.valueOrNull?.noSupplier ?? 0;
    final any = _d.filterCount > 0 || _d.sort != null;
    final lot = lots.where((l) => l.id == _d.lotId).firstOrNull;
    final supplier = _d.supplierId == khoNoSupplier
        ? 'Chưa có nhà cung cấp'
        : suppliers.where((s) => s.id == _d.supplierId).firstOrNull?.name;
    final valueText = [
      for (final f in _d.valueFields)
        '${f.label}: ${_d.values[f]!.map(_valueLabel).join(', ')}',
    ].join(' · ');
    // Cột lọc / sắp theo thuộc tính của loại đang xét (Đợt 3c).
    final fields = khoValueFields(meta.kinds, kindId: _d.kindId);
    final sorts = khoStockSorts(
      meta.kinds,
      kindId: _d.kindId,
      currencies: lots.map((l) => l.fxCurrency),
    );

    return OmniSheetBody(
      header: OmniFilterHeader(
        resetKey: const ValueKey('kho-filter-reset'),
        padding: const EdgeInsets.fromLTRB(22, 4, 12, 4),
        onReset: any
            ? () => _set(_d.clearFilters().copyWith(sort: null, desc: false))
            : null,
      ),
      footer: FilledButton(
        key: const ValueKey('kho-filter-apply'),
        onPressed: count == 0 ? null : () => Navigator.of(context).pop(_d),
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
        child: Text(
          count == null
              ? 'Xem kết quả'
              : count == 0
              ? 'Không có ${Vocab.unit}'
              : 'Xem ${InventoryFormat.number(count)} ${Vocab.unit}',
        ),
      ),
      children: [
        _chips<String>(
          'Loại hàng',
          [
            for (final k in meta.kinds)
              if (!k.byQty) (k.id, k.name),
          ],
          _d.kindId,
          'kind',
        ),
        _chips<KhoWork>(
          Vocab.refurbCap,
          [for (final w in KhoWork.values) (w, w.label)],
          _d.work,
          'work',
        ),
        const SizedBox(height: OmniSpacing.md),
        OmniGroupSection(
          children: [
            if (meta.multiWarehouse)
              OmniGroupRow(
                key: const ValueKey('kho-filter-wh'),
                title: 'Kho',
                value: meta.warehouseName(_d.warehouseId) ?? 'Tất cả',
                onTap: () => _pick<String>(
                  title: 'Kho',
                  options: [for (final w in meta.warehouses) (w.id, w.name)],
                  selected: _d.warehouseId,
                  apply: (v) => _set(_d.copyWith(warehouseId: v)),
                ),
              ),
            OmniGroupRow(
              key: const ValueKey('kho-filter-lot'),
              title: 'Lô',
              value: lot?.code ?? (_d.lotId == null ? 'Tất cả' : 'Đã chọn'),
              onTap: () => _pick<String>(
                title: 'Lô',
                options: [for (final l in lots) (l.id, l.code)],
                selected: _d.lotId,
                apply: (v) => _set(_d.copyWith(lotId: v)),
              ),
            ),
            OmniGroupRow(
              key: const ValueKey('kho-filter-source'),
              title: 'Nguồn',
              value: _d.source?.label ?? 'Tất cả',
              onTap: () => _pick<KhoUnitSource>(
                title: 'Nguồn',
                options: [for (final s in KhoUnitSource.values) (s, s.label)],
                selected: _d.source,
                apply: (v) => _set(_d.copyWith(source: v)),
              ),
            ),
            // NCC (Đợt 4, KH-30): chỉ khi API có `kho.dot4`.
            if (dot4)
              OmniGroupRow(
                key: const ValueKey('kho-filter-supplier'),
                title: 'Nhà cung cấp',
                value: supplier ?? 'Tất cả',
                onTap: () => _pick<String>(
                  title: 'Nhà cung cấp',
                  options: [
                    for (final s in suppliers)
                      if (!s.off || s.id == _d.supplierId)
                        (s.id, s.name.isEmpty ? s.code : s.name),
                    if (noSupplier > 0 || _d.supplierId == khoNoSupplier)
                      (
                        khoNoSupplier,
                        'Chưa có nhà cung cấp '
                            '(${InventoryFormat.number(noSupplier)})',
                      ),
                  ],
                  selected: _d.supplierId,
                  apply: (v) => _set(_d.copyWith(supplierId: v)),
                ),
              ),
            OmniGroupRow(
              key: const ValueKey('kho-filter-channel'),
              title: 'Kênh bán',
              value: _d.channel?.label ?? 'Tất cả',
              onTap: () => _pick<KhoStockChannel>(
                title: 'Kênh bán',
                options: [for (final c in KhoStockChannel.values) (c, c.label)],
                selected: _d.channel,
                apply: (v) => _set(_d.copyWith(channel: v)),
              ),
            ),
            if (fields.isNotEmpty)
              OmniGroupRow(
                key: const ValueKey('kho-filter-values'),
                title: fields.map((f) => f.label).join(' · '),
                value: valueText.isEmpty ? 'Tất cả' : valueText,
                onTap: () async {
                  final q = await showKhoValueSheet(
                    context,
                    query: _d,
                    fields: fields,
                  );
                  if (q != null && mounted) _set(q);
                },
              ),
            OmniGroupRow(
              key: const ValueKey('kho-filter-sort'),
              title: 'Sắp xếp',
              value: _d.sort == null
                  ? 'Mặc định'
                  : '${_d.sort!.label} · ${_d.sort!.dirLabel(desc: _d.desc)}',
              onTap: () async {
                final r = await showKhoSortSheet(
                  context,
                  sort: _d.sort,
                  desc: _d.desc,
                  cost: cost,
                  sorts: sorts,
                );
                if (r != null && mounted) {
                  _set(_d.copyWith(sort: r.sort, desc: r.desc));
                }
              },
            ),
          ],
        ),
      ],
    );
  }
}

String _valueLabel(String v) => v == khoValueNone ? khoValueNoneLabel : v;

// ---------------------------------------------------------------- Sắp xếp

/// Khay Sắp xếp (web `SortHead` từng cột): chiều + cột; "Mặc định" bỏ sắp
/// xếp. Cột tiền chỉ khi có `kho.cost`.
///
/// [sorts]: cột sắp được ([khoStockSorts], Đợt 3c); mặc định bộ cố định.
Future<({KhoStockSort? sort, bool desc})?> showKhoSortSheet(
  BuildContext context, {
  required KhoStockSort? sort,
  required bool desc,
  required bool cost,
  List<KhoStockSort> sorts = KhoStockSort.values,
}) => showOmniSheet<({KhoStockSort? sort, bool desc})>(
  context: context,
  builder: (_) => _SortSheet(sort: sort, desc: desc, cost: cost, sorts: sorts),
);

class _SortSheet extends StatefulWidget {
  const _SortSheet({
    required this.sort,
    required this.desc,
    required this.cost,
    required this.sorts,
  });
  final KhoStockSort? sort;
  final bool desc;
  final bool cost;
  final List<KhoStockSort> sorts;

  @override
  State<_SortSheet> createState() => _SortSheetState();
}

class _SortSheetState extends State<_SortSheet> {
  late bool _desc = widget.desc;

  @override
  Widget build(BuildContext context) {
    final sel = widget.sort;
    return OmniSheetBody(
      header: const OmniSheetHeader(title: 'Sắp xếp'),
      children: [
        OmniSegmented(
          key: const ValueKey('kho-sort-dir'),
          labels: const ['Tăng dần', 'Giảm dần'],
          index: _desc ? 1 : 0,
          onChanged: (i) => setState(() => _desc = i == 1),
        ),
        const SizedBox(height: OmniSpacing.md),
        OmniGroupSection(
          children: [
            OmniGroupRow(
              title: 'Mặc định',
              selected: sel == null,
              chevron: false,
              onTap: () => Navigator.of(context).pop((sort: null, desc: false)),
            ),
            for (final s in widget.sorts)
              if (!s.needsCost || widget.cost)
                OmniGroupRow(
                  key: ValueKey('kho-sort-${s.wire}'),
                  title: s.label,
                  subtitle: s.dirLabel(desc: _desc),
                  selected: s == sel,
                  chevron: false,
                  onTap: () =>
                      Navigator.of(context).pop((sort: s, desc: _desc)),
                ),
          ],
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------- Lọc cột

/// Khay "Lọc cột …" (web `ValueFilterDialog`, `GET /kho/units/values`): đổi
/// cột bằng phân đoạn [fields] (thuộc tính lọc được của loại hàng — Đợt 3c;
/// mặc định Màu sắc · Size · Pedal), tích nhiều giá trị (số cây bên phải),
/// "Bỏ lọc cột này" / "Áp dụng · N cây". Trả truy vấn mới.
Future<KhoStockQuery?> showKhoValueSheet(
  BuildContext context, {
  required KhoStockQuery query,
  KhoValueField? field,
  List<KhoValueField> fields = KhoValueField.values,
}) {
  final list = fields.isEmpty ? KhoValueField.values : fields;
  return showOmniSheet<KhoStockQuery>(
    context: context,
    builder: (_) => _ValueSheet(
      query: query,
      field: list.contains(field) ? field! : list.first,
      fields: list,
    ),
  );
}

class _ValueSheet extends ConsumerStatefulWidget {
  const _ValueSheet({
    required this.query,
    required this.field,
    required this.fields,
  });
  final KhoStockQuery query;
  final KhoValueField field;
  final List<KhoValueField> fields;

  @override
  ConsumerState<_ValueSheet> createState() => _ValueSheetState();
}

class _ValueSheetState extends ConsumerState<_ValueSheet> {
  late KhoValueField _field = widget.field;
  late final Map<KhoValueField, Set<String>> _picked = {
    for (final f in widget.fields) f: {...?widget.query.values[f]},
  };
  String _term = '';

  KhoStockQuery get _result {
    var q = widget.query;
    for (final f in widget.fields) {
      q = q.withValues(f, _picked[f]!.toList());
    }
    return q;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final res = ref.watch(khoUnitValuesProvider((_field, widget.query)));
    final rows = res.valueOrNull ?? const <KhoUnitValue>[];
    final shown = [
      for (final r in rows)
        if (omniMatches(r.value ?? khoValueNoneLabel, _term)) r,
    ];
    final picked = _picked[_field]!;
    final n = [
      for (final r in rows)
        if (picked.contains(r.value ?? khoValueNone)) r.count,
    ].fold<int>(0, (a, b) => a + b);
    final had = widget.query.values[_field]?.isNotEmpty ?? false;

    return OmniSheetBody(
      header: OmniSheetHeader(
        title: 'Lọc cột ${_field.label}',
        subtitle: 'Chọn giá trị cần hiện; số bên phải là số ${Vocab.unit}.',
      ),
      footer: Row(
        children: [
          if (had) ...[
            Expanded(
              flex: 4,
              child: OutlinedButton(
                key: const ValueKey('kho-values-clear'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                ),
                onPressed: () => Navigator.of(
                  context,
                ).pop(widget.query.withValues(_field, const [])),
                child: const FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text('Bỏ lọc cột này', maxLines: 1),
                ),
              ),
            ),
            const SizedBox(width: OmniSpacing.sm),
          ],
          Expanded(
            flex: 5,
            child: FilledButton(
              key: const ValueKey('kho-values-apply'),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
              ),
              onPressed: () => Navigator.of(context).pop(_result),
              // Hai nút một hàng ở khổ 390: chữ co lại thay vì cắt.
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  n > 0
                      ? 'Áp dụng · ${InventoryFormat.number(n)} ${Vocab.unit}'
                      : 'Áp dụng',
                  maxLines: 1,
                ),
              ),
            ),
          ),
        ],
      ),
      children: [
        OmniSegmented(
          key: const ValueKey('kho-values-field'),
          labels: [for (final f in widget.fields) f.label],
          index: widget.fields.indexOf(_field),
          onChanged: (i) => setState(() {
            _field = widget.fields[i];
            _term = '';
          }),
        ),
        const SizedBox(height: OmniSpacing.md),
        if (rows.length > 8) ...[
          OmniSearchField(
            key: ValueKey('kho-values-search-${_field.wire}'),
            hint: 'Tìm giá trị…',
            debounce: Duration.zero,
            onChanged: (v) => setState(() => _term = v),
          ),
          const SizedBox(height: OmniSpacing.md),
        ],
        if (res.hasError)
          OmniErrorView(
            error: res.error!,
            onRetry: () =>
                ref.invalidate(khoUnitValuesProvider((_field, widget.query))),
          )
        else if (res.isLoading && rows.isEmpty)
          const InvSkeleton(count: 4, height: 52)
        else if (rows.isEmpty)
          const OmniEmptyState(
            compact: true,
            icon: LucideIcons.listFilter,
            title: 'Không có giá trị nào.',
          )
        else
          OmniGroupSection(
            dividerIndent: 54,
            children: [
              for (final r in shown)
                OmniGroupRow(
                  key: ValueKey('kho-value-${r.value ?? khoValueNone}'),
                  leading: OmniCheckMark(
                    checked: picked.contains(r.value ?? khoValueNone),
                  ),
                  title: r.value ?? khoValueNoneLabel,
                  value: InventoryFormat.number(r.count),
                  chevron: false,
                  onTap: () => setState(() {
                    final k = r.value ?? khoValueNone;
                    if (!picked.remove(k)) picked.add(k);
                  }),
                ),
            ],
          ),
        if (shown.isEmpty && rows.isNotEmpty)
          Text(
            'Không có giá trị khớp.',
            style: OmniType.caption.copyWith(color: scheme.onSurfaceVariant),
          ),
      ],
    );
  }
}

// ---------------------------------------------------------------- Cột

/// Khay "Cột hiển thị" (web `ColumnsMenu` + Chuyển cột trái / phải + Về thứ
/// tự cột mặc định): bật / tắt thông tin trên dòng phụ của cây, ↑↓ đổi thứ
/// tự. Đổi là áp ngay, lưu tại máy.
Future<void> showKhoStockViewSheet(
  BuildContext context, {
  required bool cost,
  required bool multi,
}) => showOmniSheet<void>(
  context: context,
  builder: (_) => _ViewSheet(cost: cost, multi: multi),
);

class _ViewSheet extends ConsumerWidget {
  const _ViewSheet({required this.cost, required this.multi});
  final bool cost;
  final bool multi;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final view = ref.watch(khoStockViewProvider);
    final ctl = ref.read(khoStockViewProvider.notifier);
    final cols = view.available(cost: cost, multi: multi);
    final lots = ref.watch(khoLotsProvider).valueOrNull ?? const <KhoLot>[];
    final currencies = [for (final l in lots) l.fxCurrency];
    return OmniSheetBody(
      header: const OmniSheetHeader(title: 'Cột hiển thị'),
      footer: Row(
        children: [
          Expanded(
            child: OutlinedButton(
              key: const ValueKey('kho-cols-reset'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
              ),
              onPressed: view.isStandard
                  ? null
                  : () => ctl.set(KhoStockView.standard),
              child: const Text('Về mặc định', maxLines: 1),
            ),
          ),
          const SizedBox(width: OmniSpacing.sm),
          Expanded(
            child: FilledButton(
              key: const ValueKey('kho-cols-done'),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
              ),
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Xong', maxLines: 1),
            ),
          ),
        ],
      ),
      children: [
        OmniGroupSection(
          children: [
            for (final (i, c) in cols.indexed)
              OmniGroupRow(
                key: ValueKey('kho-col-${c.name}'),
                title: c.labelFor(currencies),
                chevron: false,
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      key: ValueKey('kho-col-up-${c.name}'),
                      tooltip: 'Lên trên',
                      onPressed: i == 0
                          ? null
                          : () => ctl.set(view.move(c, -1, cols)),
                      icon: const Icon(LucideIcons.arrowUp),
                    ),
                    IconButton(
                      key: ValueKey('kho-col-down-${c.name}'),
                      tooltip: 'Xuống dưới',
                      onPressed: i == cols.length - 1
                          ? null
                          : () => ctl.set(view.move(c, 1, cols)),
                      icon: const Icon(LucideIcons.arrowDown),
                    ),
                    Switch.adaptive(
                      key: ValueKey('kho-col-on-${c.name}'),
                      value: view.shown.contains(c),
                      onChanged: (_) => ctl.set(view.toggle(c)),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------- Chuyển kho

/// Khay "Chuyển N cây sang kho khác" (web `StockTransferDialog`, artifact
/// kho-transfer): chọn kho đích (kho đã ngừng dùng không có), ghi chú; cây đã
/// ở kho đích không gửi đi; cây đang giữ cho đơn vẫn chuyển (câu cảnh báo).
/// `POST /kho/transfers` có `Idempotency-Key`. Trả `true` khi đã ghi phiếu.
Future<bool> showKhoTransferSheet(
  BuildContext context, {
  required List<KhoUnit> units,
}) async =>
    await showOmniSheet<bool>(
      context: context,
      guardInput: true,
      builder: (_) => _TransferSheet(units: units),
    ) ??
    false;

class _TransferSheet extends ConsumerStatefulWidget {
  const _TransferSheet({required this.units});
  final List<KhoUnit> units;

  @override
  ConsumerState<_TransferSheet> createState() => _TransferSheetState();
}

class _TransferSheetState extends ConsumerState<_TransferSheet> {
  final _note = TextEditingController();
  String? _to;
  bool _saving = false;
  String? _toErr;
  String? _noteErr;
  String? _err;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _save(List<KhoUnit> moving) async {
    final to = _to;
    if (to == null) return;
    setState(() {
      _saving = true;
      _toErr = _noteErr = _err = null;
    });
    try {
      final code = await ref
          .read(khoStockActionsProvider)
          .transfer([for (final u in moving) u.id], to, note: _note.text);
      if (!mounted) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      Navigator.of(context).pop(true);
      showOmniToast(
        null,
        code == null ? 'Đã chuyển kho' : 'Đã chuyển kho · $code',
        messenger: messenger,
      );
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        if (e is ValidationException) {
          _toErr = e.firstFor('to_warehouse_id');
          _noteErr = e.firstFor('note');
          _err = _toErr == null && _noteErr == null
              ? e.firstFor('unit_ids') ?? e.message
              : null;
        } else {
          _err = InvUi.error(e);
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final meta = ref.watch(khoMetaProvider).valueOrNull ?? const KhoMeta();
    final units = widget.units;
    final whs = [
      for (final w in meta.warehouses)
        if (!w.off) w,
    ];
    final moving = khoTransferMoving(units, _to);
    final held = [
      for (final u in units)
        if (u.sale == KhoSale.reserved) u.name,
    ];
    final scheme = Theme.of(context).colorScheme;
    return OmniSheetBody(
      header: OmniSheetHeader(
        title: 'Chuyển ${units.length} ${Vocab.unit}',
        subtitle: 'sang kho khác',
      ),
      footer: FilledButton(
        key: const ValueKey('kho-transfer-save'),
        onPressed: _to != null && moving.isNotEmpty && !_saving
            ? () => _save(moving)
            : null,
        child: Text(
          _saving ? 'Đang chuyển…' : 'Chuyển ${moving.length} món',
          maxLines: 1,
        ),
      ),
      children: [
        if (_err case final m?)
          OmniBanner(
            key: const ValueKey('kho-transfer-error'),
            tone: OmniBannerTone.danger,
            message: m,
          ),
        OmniGroupSection(
          title: 'Chuyển tới kho',
          dividerIndent: 54,
          children: [
            for (final w in whs)
              () {
                final here = units.where((u) => u.warehouseId == w.id).length;
                return OmniGroupRow(
                  key: ValueKey('kho-transfer-wh-${w.id}'),
                  leading: OmniCheckMark(checked: _to == w.id),
                  title: w.name,
                  subtitle: [
                    if (w.addr case final a? when a.trim().isNotEmpty) a,
                    if (here > 0) '$here ${Vocab.unit} đã ở kho này',
                  ].join(' · '),
                  chevron: false,
                  error: _to == w.id ? _toErr : null,
                  onTap: () => setState(() {
                    _to = w.id;
                    _toErr = null;
                  }),
                );
              }(),
          ],
        ),
        OmniGroupSection(
          children: [
            OmniGroupField(
              label: 'Ghi chú',
              error: _noteErr,
              child: TextField(
                key: const ValueKey('kho-transfer-note'),
                controller: _note,
                maxLength: 2000,
                decoration: omniBareDecoration(
                  const InputDecoration(
                    hintText: 'Không bắt buộc',
                    counterText: '',
                  ),
                ),
              ),
            ),
          ],
        ),
        if (held.isNotEmpty)
          OmniBanner(
            key: const ValueKey('kho-transfer-held'),
            message:
                'Đang giữ cho đơn: ${held.join(', ')}. Vẫn chuyển, đơn giữ '
                'nguyên.',
          ),
        Text(
          'Phiếu ghi ngay, không chờ kho đích xác nhận; giá vốn không đổi.',
          style: OmniType.caption.copyWith(color: scheme.onSurfaceVariant),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------- Sửa nhanh

/// Sửa nhanh Màu sắc · Size · Pedal · Giá sỉ · Giá lẻ của một cây (sửa tại
/// chỗ của bảng Tồn kho web — K-06; `PUT /kho/units/{id}`, cần `kho.adjust`
/// như API, web #274). Chỉ gửi trường đổi; 422 dưới đúng ô.
Future<bool> showKhoQuickEditSheet(
  BuildContext context, {
  required KhoUnit unit,
}) async =>
    await showOmniSheet<bool>(
      context: context,
      guardInput: true,
      builder: (_) => _QuickEditSheet(unit: unit),
    ) ??
    false;

class _QuickEditSheet extends ConsumerStatefulWidget {
  const _QuickEditSheet({required this.unit});
  final KhoUnit unit;

  @override
  ConsumerState<_QuickEditSheet> createState() => _QuickEditSheetState();
}

/// Ô cũ của Sửa nhanh: khoá API, nhãn web (`stock.col.*`), độ dài tối đa.
const _quickRoot = <String, (String, int)>{
  'color': ('Màu sắc', 60),
  'size': ('Size', 20),
  'pedal': ('Pedal', 10),
};

/// Thuộc tính mới: tối đa 120 ký tự (API, §3).
const _quickAttrMax = 120;

/// Ô giá của Sửa nhanh.
const _quickMoney = <(String, String, int)>[
  ('ws', 'Giá sỉ (₫)', 13),
  ('rt', 'Giá lẻ (₫)', 13),
];

class _QuickEditSheetState extends ConsumerState<_QuickEditSheet> {
  /// Thuộc tính cây của loại (Đợt 3c; piano / API cũ: màu, size, pedal).
  late final List<KhoAttrDef> _attrs =
      (ref.read(khoMetaProvider).valueOrNull ?? const KhoMeta()).attrsOf(
        widget.unit.kindId,
        KhoAttrOn.unit,
      );

  /// Ô: khoá lỗi / khoá ô (thuộc tính mới `attrs.<khoá>`), nhãn, độ dài.
  late final List<(String, String, int)> _fields = [
    for (final d in _attrs)
      if (khoAttrIsRoot(KhoAttrOn.unit, d.key))
        (
          d.key,
          khoAttrLabel(d, {d.key: _quickRoot[d.key]!.$1}),
          _quickRoot[d.key]!.$2,
        )
      else
        ('attrs.${d.key}', khoAttrLabel(d), _quickAttrMax),
    ..._quickMoney,
  ];

  late final Map<String, TextEditingController> _c = {
    for (final (k, _, _) in _fields) k: TextEditingController(text: _now(k)),
  };
  final _errors = <String, String>{};
  bool _saving = false;

  bool _money(String k) => k == 'ws' || k == 'rt';

  KhoAttrDef? _def(String k) =>
      _attrs.where((d) => k == d.key || k == 'attrs.${d.key}').firstOrNull;

  String _now(String k) {
    final u = widget.unit;
    return switch (k) {
      'ws' => u.ws == null ? '' : InventoryFormat.number(u.ws),
      'rt' => u.rt == null ? '' : InventoryFormat.number(u.rt),
      _ => khoAttrText(u.attr(_def(k)?.key ?? k)),
    };
  }

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  /// Giá gửi ở gốc; mọi thuộc tính (cả màu · size · pedal, ô giữ khoá cũ)
  /// gửi qua `attrs`, vá từng khoá (Đợt 3c §3).
  Map<String, Object?> get _changes {
    final attrs = khoAttrPatch(_attrs, {
      for (final d in _attrs)
        d.key:
            _c[khoAttrIsRoot(KhoAttrOn.unit, d.key) ? d.key : 'attrs.${d.key}']
                ?.text ??
            '',
    }, widget.unit.attr);
    return {
      for (final (k, _, _) in _fields)
        if (_money(k) && _c[k]!.text.trim() != _now(k))
          k: () {
            final raw = _c[k]!.text.trim();
            if (raw.isEmpty) return null;
            return _money(k) ? int.parse(InventoryFormat.digits(raw)) : raw;
          }(),
      if (attrs.isNotEmpty) 'attrs': attrs,
    };
  }

  Future<void> _save() async {
    final changes = _changes;
    if (changes.isEmpty) {
      Navigator.of(context).pop(false);
      return;
    }
    setState(() {
      _saving = true;
      _errors.clear();
    });
    try {
      await ref
          .read(khoStockActionsProvider)
          .quickEdit(widget.unit.id, changes);
      if (!mounted) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      Navigator.of(context).pop(true);
      showOmniToast(null, 'Đã lưu', messenger: messenger);
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        if (e is ValidationException) {
          for (final (k, _, _) in _fields) {
            // Thuộc tính cũ gửi qua `attrs`: lỗi `attrs.color` về ô `color`.
            if (e.firstFor(k) ?? e.firstFor('attrs.$k') case final m?) {
              _errors[k] = m;
            }
          }
        }
      });
      if (_errors.isEmpty) showOmniToast(context, InvUi.error(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final u = widget.unit;
    return OmniSheetBody(
      header: OmniSheetHeader(
        title: 'Sửa nhanh',
        subtitle: [u.name, if (u.serial.isNotEmpty) u.serial].join(' · '),
      ),
      footer: FilledButton(
        key: const ValueKey('kho-quick-save'),
        onPressed: _saving ? null : _save,
        child: Text(_saving ? 'Đang lưu…' : 'Lưu'),
      ),
      children: [
        OmniGroupSection(
          children: [
            for (final (k, label, max) in _fields)
              OmniGroupField(
                label: label,
                error: _errors[k],
                child: TextField(
                  key: ValueKey('kho-quick-$k'),
                  controller: _c[k],
                  maxLength: max,
                  keyboardType: _money(k) || (_def(k)?.isNumber ?? false)
                      ? TextInputType.number
                      : null,
                  inputFormatters: _money(k)
                      ? [const ThousandsInputFormatter()]
                      : const <TextInputFormatter>[],
                  textAlign: _money(k) ? TextAlign.right : TextAlign.start,
                  decoration: omniBareDecoration(
                    const InputDecoration(counterText: ''),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}
