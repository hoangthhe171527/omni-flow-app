import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/error/app_exception.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../application/kho_moi_providers.dart';
import '../domain/inventory_format.dart';
import '../domain/kho_inbound.dart';
import '../domain/kho_moi_models.dart';
import 'kho_in_page.dart' show showKhoRangeSheet;
import 'widgets/inventory_ui.dart';
import 'widgets/kho_catalog_ui.dart';
import 'widgets/kho_files_ui.dart' show KhoGroupAction;
import 'widgets/kho_moi_ui.dart';

/// Kỳ của danh sách Chuyển kho: tháng này · tháng trước · tuỳ chọn.
enum _Period { thisMonth, lastMonth, custom }

/// Công ty có từ hai kho đang dùng: API mới cho chuyển kho
/// (`KhoTransfers.php:29-31`).
bool khoCanMove(KhoMeta meta) =>
    meta.warehouses.where((w) => !w.off).length >= 2;

/// Chuyển kho (KHO-5, artifact kho-moves; web `moves-page.tsx`): phiếu CK mới
/// nhất trước, chia theo tháng; tìm mã phiếu / serial; lọc Kho (nguồn hoặc
/// đích, lọc trên máy) + kỳ. Khay "Chuyển kho" (`kho.write` + hai kho) mở
/// form lập phiếu. Một kho → câu "Công ty đang dùng một kho, chưa cần
/// chuyển." như web.
class KhoMovesPage extends ConsumerStatefulWidget {
  const KhoMovesPage({super.key});

  @override
  ConsumerState<KhoMovesPage> createState() => _KhoMovesPageState();
}

class _KhoMovesPageState extends ConsumerState<KhoMovesPage> {
  String _q = '';
  String? _warehouse;
  _Period _period = _Period.thisMonth;
  ({String from, String to})? _custom;

  KhoMovesQuery _query(String today) {
    final r = switch (_period) {
      _Period.thisMonth => khoMonthRange(today),
      _Period.lastMonth => khoMonthRange(khoPrevMonth(today)),
      _Period.custom => _custom ?? khoMonthRange(today),
    };
    return (from: r.from, to: r.to, q: _q);
  }

  Future<void> _pickWarehouse(KhoMeta meta) async {
    final r = await showInvOptions<String>(
      context: context,
      title: 'Kho',
      allLabel: 'Tất cả kho',
      options: [for (final w in meta.warehouses) (w.id, w.name)],
      selected: _warehouse,
    );
    if (r != null && mounted) setState(() => _warehouse = r.value);
  }

  Future<void> _pickRange(String today) async {
    final cur = _custom ?? khoMonthRange(today);
    final r = await showKhoRangeSheet(
      context,
      from: cur.from,
      to: cur.to,
      today: today,
    );
    if (r != null && mounted) {
      setState(() {
        _custom = r;
        _period = _Period.custom;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(khoMoiPermsProvider);
    if (!perms.read) {
      return const Scaffold(
        appBar: OmniAppBar(title: 'Chuyển kho'),
        body: OmniEmptyState(
          key: ValueKey('kho-moves-denied'),
          icon: LucideIcons.lock,
          tone: OmniEmptyTone.neutral,
          title: 'Chưa có quyền xem Kho',
          message: 'Quản trị cấp quyền ở Cài đặt › Vai trò.',
        ),
      );
    }
    final metaRes = ref.watch(khoMetaProvider);
    final meta = metaRes.valueOrNull ?? const KhoMeta();
    final multi = khoCanMove(meta);
    final today = ref.watch(khoTodayProvider);
    final query = _query(today);
    final docs = ref.watch(khoMovesProvider(query));
    final thisMonth = int.parse(today.substring(5, 7));
    final lastMonth = int.parse(khoPrevMonth(today).substring(5, 7));
    final customLabel = _custom == null
        ? 'Tuỳ chọn'
        : '${KhoUi.dayMonth(_custom!.from)} – ${KhoUi.dayMonth(_custom!.to)}';
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;

    final dock = perms.write && multi
        ? OmniBottomDock(
            key: const ValueKey('kho-moves-dock'),
            action: FilledButton(
              key: const ValueKey('kho-moves-add'),
              onPressed: () => openKhoMoveNew(context),
              child: const Text('Chuyển kho', maxLines: 1),
            ),
          )
        : null;

    List<Widget> content(({List<KhoMoveDoc> items, int total}) d) {
      final rows = [
        for (final x in d.items)
          if (_warehouse == null || x.touches(_warehouse!)) x,
      ];
      if (metaRes.hasValue && !multi && rows.isEmpty) {
        return const [
          OmniEmptyState(
            key: ValueKey('kho-moves-single'),
            compact: true,
            icon: LucideIcons.warehouse,
            tone: OmniEmptyTone.neutral,
            title: 'Công ty đang dùng một kho, chưa cần chuyển.',
            message: 'Thêm kho ở Kho › Danh sách kho.',
          ),
        ];
      }
      if (rows.isEmpty) {
        return const [
          OmniEmptyState(
            key: ValueKey('kho-moves-empty'),
            compact: true,
            icon: LucideIcons.arrowLeftRight,
            tone: OmniEmptyTone.neutral,
            title: 'Chưa có phiếu chuyển kho',
          ),
        ];
      }
      return [
        for (final g in khoMonthGroups(rows, (x) => x.date, today)) ...[
          OmniGroupSection(
            key: ValueKey('kho-moves-month-${g.label}'),
            title: g.label,
            dividerIndent: 16,
            children: [
              for (final x in g.docs)
                KhoMoveRow(
                  key: ValueKey('kho-move-${x.id}'),
                  doc: x,
                  meta: meta,
                ),
            ],
          ),
          const SizedBox(height: OmniGroupSection.gap),
        ],
        if (d.total > d.items.length)
          Text(
            'Hiện ${d.items.length}/${d.total} phiếu mới nhất. Chọn kỳ ngắn '
            'hơn để xem đủ.',
            style: OmniType.caption.copyWith(color: muted),
          ),
        Text(
          'Phiếu ghi ngay, giá vốn không đổi.',
          key: const ValueKey('kho-moves-help'),
          style: OmniType.caption.copyWith(color: muted),
        ),
      ];
    }

    return Scaffold(
      appBar: OmniAppBar(
        title: 'Chuyển kho',
        bottom: OmniSearchBottom(
          fieldKey: const ValueKey('kho-moves-search'),
          hint: 'Mã phiếu, serial',
          initialValue: _q,
          onChanged: (v) => setState(() => _q = v.trim()),
        ),
      ),
      body: OmniDockLayer(
        dock: dock,
        body: RefreshIndicator(
          onRefresh: () => ref.refresh(khoMovesProvider(query).future),
          child: ListView(
            key: const ValueKey('kho-moves-list'),
            physics: const AlwaysScrollableScrollPhysics(),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: EdgeInsets.fromLTRB(
              OmniSpacing.lg,
              OmniSpacing.xs,
              OmniSpacing.lg,
              dock == null
                  ? OmniFabLayer.listBottom(context, hasFab: false)
                  : OmniDockLayer.listBottom(context),
            ),
            children: [
              OmniPillFilter(
                key: const ValueKey('kho-moves-period'),
                padding: EdgeInsets.zero,
                semanticsLabel: 'Kỳ',
                leading: meta.warehouses.length > 1
                    ? OmniFilterLeadPill(
                        key: const ValueKey('kho-moves-warehouse'),
                        label: 'Kho',
                        count: _warehouse == null ? 0 : 1,
                        onTap: () => _pickWarehouse(meta),
                      )
                    : null,
                items: [
                  OmniPillFilterItem('Tháng $thisMonth'),
                  OmniPillFilterItem('Tháng $lastMonth'),
                  OmniPillFilterItem(customLabel),
                ],
                index: _period.index,
                onChanged: (i) {
                  if (i == 2) {
                    _pickRange(today);
                  } else {
                    setState(() => _period = _Period.values[i]);
                  }
                },
              ),
              if (_warehouse case final w?)
                OmniActiveFilterRow(
                  padding: EdgeInsets.zero,
                  filters: [
                    (
                      label: meta.warehouseName(w) ?? 'Kho',
                      key: const ValueKey('kho-moves-active-warehouse'),
                      onRemove: () => setState(() => _warehouse = null),
                    ),
                  ],
                ),
              const SizedBox(height: OmniGroupSection.gap),
              ...docs.when(
                loading: () => const [InvSkeleton(count: 3, height: 64)],
                error: (e, _) => [
                  OmniErrorView(
                    error: e,
                    onRetry: () => ref.invalidate(khoMovesProvider(query)),
                  ),
                ],
                data: content,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Một phiếu chuyển: "Kho chính › Kho Q7" · "3 cây · 4 chiếc" · "CK-0012 ·
/// 06/12 · Minh". Thiếu `kho.cost` API bỏ kho nguồn → "Sang Kho Q7".
class KhoMoveRow extends StatelessWidget {
  const KhoMoveRow({super.key, required this.doc, required this.meta});

  final KhoMoveDoc doc;
  final KhoMeta meta;

  @override
  Widget build(BuildContext context) {
    final d = doc;
    final to = meta.warehouseName(d.toWarehouseId) ?? 'kho khác';
    final from = [
      for (final id in d.fromWarehouseIds) ?meta.warehouseName(id),
    ].join(', ');
    final amount = [
      if (d.units > 0) KhoUi.units(d.units),
      if (d.qty > 0) KhoUi.pieces(d.qty),
    ].join(' · ');
    return OmniMoneyRow(
      title: from.isEmpty ? 'Sang $to' : '$from › $to',
      amount: amount.isEmpty ? null : amount,
      struck: d.cancelled,
      subtitle: Text(
        [
          d.code,
          KhoUi.dayMonth(d.date),
          if ((d.byName ?? '').isNotEmpty) d.byName!,
          if (d.goods.isNotEmpty) d.goods,
        ].join(' · '),
        maxLines: 2,
      ),
      subtitleMaxLines: 2,
    );
  }
}

/// Mở form "Chuyển kho" (artifact kho-move-new). [units] cây chọn sẵn. Trả
/// mã phiếu khi đã ghi.
Future<String?> openKhoMoveNew(
  BuildContext context, {
  List<KhoUnit> units = const [],
}) => Navigator.of(context).push<String>(
  omniPageRoute(
    context: context,
    fullscreenDialog: true,
    builder: (_) => KhoMoveNewPage(units: units),
  ),
);

/// Lập phiếu chuyển kho (web `MoveDialog`; `POST /kho/transfers`,
/// `kho.write`, `idempotency`): Kho đích · Ghi chú · Cây cần chuyển (chỉ cây
/// còn trong kho; cây đã ở kho đích mờ; quét serial) · Hàng mới (kho nguồn +
/// số lượng). Nút "Chuyển N món" (N = cây + số dòng hàng mới, như web). 422
/// hiện dưới đúng ô.
class KhoMoveNewPage extends ConsumerStatefulWidget {
  const KhoMoveNewPage({super.key, this.units = const []});

  final List<KhoUnit> units;

  @override
  ConsumerState<KhoMoveNewPage> createState() => _KhoMoveNewPageState();
}

class _KhoMoveNewPageState extends ConsumerState<KhoMoveNewPage> {
  final _note = TextEditingController();
  late final List<KhoUnit> _picked = [...widget.units];
  final _items = <KhoMoveItemDraft>[];
  String? _to;
  String _q = '';
  bool _saving = false;
  Map<String, String> _errors = const {};

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  bool _isPicked(KhoUnit u) => _picked.any((p) => p.id == u.id);

  void _toggle(KhoUnit u) => setState(() {
    if (_isPicked(u)) {
      _picked.removeWhere((p) => p.id == u.id);
    } else {
      _picked.add(u);
    }
    _errors = {..._errors}..remove('unit_ids');
  });

  Future<void> _pickTo(List<KhoWarehouse> whs) async {
    final r = await showInvOptions<String>(
      context: context,
      title: 'Kho đích',
      options: [for (final w in whs) (w.id, w.name)],
      selected: _to,
    );
    if (r?.value == null || !mounted) return;
    setState(() {
      _to = r!.value;
      _errors = {..._errors}..remove('to_warehouse_id');
    });
  }

  Future<void> _scan() async {
    final code = await showOmniBarcodeScanner(
      context,
      title: 'Quét serial',
      manualTitle: 'Nhập serial',
    );
    final s = code?.trim() ?? '';
    if (s.isEmpty || !mounted) return;
    try {
      final found = await ref.read(khoStockActionsProvider).findSerial(s);
      if (!mounted) return;
      final u = found
          .where((x) => x.serial.toLowerCase() == s.toLowerCase())
          .firstOrNull;
      if (u == null) {
        InvUi.toast(context, 'Không tìm thấy serial $s.');
      } else if (!u.inStock) {
        InvUi.toast(context, '${u.name} không còn trong kho.');
      } else if (!_isPicked(u)) {
        _toggle(u);
      }
    } catch (e) {
      if (mounted) InvUi.toast(context, InvUi.error(e));
    }
  }

  Future<void> _addItem(KhoMeta meta) async {
    final items = await ref.read(khoItemsProvider.future);
    if (!mounted) return;
    final have = {for (final i in _items) i.item.id};
    final left = [
      for (final i in items)
        if (i.qty > 0 && !have.contains(i.id)) i,
    ];
    if (left.isEmpty) {
      InvUi.toast(context, 'Không còn hàng mới nào trong kho.');
      return;
    }
    final r = await showInvOptions<String>(
      context: context,
      title: 'Thêm hàng mới',
      options: [
        for (final i in left)
          (i.id, '${i.fullName} · còn ${InventoryFormat.number(i.qty)}'),
      ],
    );
    final item = left.where((i) => i.id == r?.value).firstOrNull;
    if (item == null || !mounted) return;
    final from = khoMoveDefaultSource(item, _to);
    if (from == null) return;
    setState(
      () => _items.add(KhoMoveItemDraft(item: item, fromWarehouseId: from)),
    );
  }

  Future<void> _pickSource(int index, KhoMeta meta) async {
    final d = _items[index];
    final r = await showInvOptions<String>(
      context: context,
      title: 'Chuyển từ kho',
      options: [
        for (final s in d.item.stock)
          if (s.qty > 0)
            (
              s.warehouseId,
              '${meta.warehouseName(s.warehouseId) ?? s.warehouseId} · còn '
                  '${InventoryFormat.number(s.qty)}',
            ),
      ],
      selected: d.fromWarehouseId,
    );
    if (r?.value == null || !mounted) return;
    setState(() {
      final next = _items[index].copyWith(fromWarehouseId: r!.value);
      _items[index] = next.copyWith(
        qty: next.qty.clamp(1, next.left < 1 ? 1 : next.left),
      );
    });
  }

  Future<void> _save() async {
    final to = _to;
    if (to == null || _saving) return;
    final body = khoTransferBody(
      to: to,
      units: _picked,
      items: _items,
      note: _note.text,
    );
    setState(() {
      _saving = true;
      _errors = const {};
    });
    try {
      final r = await ref.read(khoStockActionsProvider).transferDoc(body);
      if (!mounted) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      Navigator.of(context).pop(r.code ?? '');
      showOmniToast(
        null,
        r.code == null ? 'Đã chuyển kho' : 'Đã chuyển kho · ${r.code}',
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
    final whs = [
      for (final w in meta.warehouses)
        if (!w.off) w,
    ];
    final to = _to;
    final results =
        ref
            .watch(khoUnitPickProvider((tab: 'all', q: _q, warehouseId: null)))
            .valueOrNull ??
        const <KhoUnit>[];
    final others = [
      for (final u in results)
        if (!_isPicked(u) && u.inStock) u,
    ];
    final count = khoMoveCount(_picked, _items, to);
    final held = [
      for (final u in _picked)
        if (u.sale == KhoSale.reserved && khoMovable(u, to)) u.name,
    ];
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;

    Widget unitRow(KhoUnit u, bool picked) {
      final there = to != null && u.warehouseId == to;
      final row = OmniGroupRow(
        key: ValueKey('kho-move-unit-${u.id}'),
        leading: OmniCheckMark(checked: picked && !there),
        title: u.name.isEmpty ? '${Vocab.unitCap} đàn' : u.name,
        subtitle: [
          if (u.serial.isNotEmpty) u.serial,
          there ? 'đã ở kho này' : (meta.warehouseName(u.warehouseId) ?? ''),
        ].where((s) => s.isNotEmpty).join(' · '),
        trailing: u.sale == KhoSale.reserved
            ? const OmniStatusLabel(label: 'Đã giữ', tone: OmniTone.info)
            : null,
        chevron: false,
        onTap: _saving || (there && !picked) ? null : () => _toggle(u),
      );
      return there ? Opacity(opacity: .45, child: row) : row;
    }

    final dock = OmniBottomDock(
      key: const ValueKey('kho-move-dock'),
      action: FilledButton(
        key: const ValueKey('kho-move-save'),
        onPressed: to != null && count > 0 && !_saving ? _save : null,
        child: Text(
          _saving ? 'Đang chuyển…' : 'Chuyển $count món',
          maxLines: 1,
        ),
      ),
    );

    final sections = <Widget>[
      OmniGroupSection(
        key: const ValueKey('kho-move-head'),
        dividerIndent: 14,
        children: [
          OmniGroupRow(
            key: const ValueKey('kho-move-to'),
            title: 'Kho đích',
            value: meta.warehouseName(to) ?? 'Chọn kho',
            error: _errors['to_warehouse_id'],
            onTap: _saving ? null : () => _pickTo(whs),
          ),
          KhoTextField(
            label: 'Ghi chú',
            controller: _note,
            fieldKey: const ValueKey('kho-move-note'),
            placeholder: 'Không bắt buộc',
            error: _errors['note'],
            maxLength: 2000,
            enabled: !_saving,
          ),
        ],
      ),
      if (_errors['unit_ids'] case final m?)
        OmniBanner(
          key: const ValueKey('kho-move-error'),
          tone: OmniBannerTone.danger,
          message: m,
        ),
      OmniGroupSection(
        key: const ValueKey('kho-move-units'),
        title: '${Vocab.unitCap} cần chuyển · ${_picked.length}',
        trailingTitle: KhoGroupAction(
          key: const ValueKey('kho-move-scan'),
          label: 'Quét',
          onPressed: _saving ? null : _scan,
        ),
        dividerIndent: 54,
        children: [
          Padding(
            padding: const EdgeInsets.all(OmniSpacing.sm),
            child: OmniSearchField(
              fieldKey: const ValueKey('kho-move-search'),
              hint: 'Serial, model',
              dense: true,
              onChanged: (v) => setState(() => _q = v.trim()),
            ),
          ),
          for (final u in _picked) unitRow(u, true),
          for (final u in others) unitRow(u, false),
          if (_picked.isEmpty && others.isEmpty)
            InvMutedRow('Không có ${Vocab.unit} nào khớp'),
        ],
      ),
      OmniGroupSection(
        key: const ValueKey('kho-move-items'),
        title: 'Hàng mới',
        trailingTitle: KhoGroupAction(
          key: const ValueKey('kho-move-item-add'),
          label: '+ Thêm hàng mới',
          onPressed: _saving ? null : () => _addItem(meta),
        ),
        dividerIndent: 14,
        children: [
          for (var i = 0; i < _items.length; i++)
            OmniGroupRow(
              key: ValueKey('kho-move-item-${_items[i].item.id}'),
              title: _items[i].item.fullName,
              subtitle:
                  'từ ${meta.warehouseName(_items[i].fromWarehouseId) ?? 'kho'}'
                  ' · còn ${InventoryFormat.number(_items[i].left)}',
              error:
                  _errors['items.$i.qty'] ??
                  _errors['items.$i.from_warehouse_id'],
              chevron: false,
              onTap: _saving ? null : () => _pickSource(i, meta),
              trailing: InvStepper(
                value: _items[i].qty,
                min: 0,
                max: _items[i].left < 1 ? 1 : _items[i].left,
                onChanged: _saving
                    ? (_) {}
                    : (v) => setState(() {
                        if (v <= 0) {
                          _items.removeAt(i);
                        } else {
                          _items[i] = _items[i].copyWith(qty: v);
                        }
                      }),
              ),
            ),
          if (_items.isEmpty) const InvMutedRow('Chưa thêm hàng mới'),
        ],
      ),
      if (held.isNotEmpty)
        OmniBanner(
          key: const ValueKey('kho-move-held'),
          message:
              'Đang giữ cho đơn: ${held.join(', ')}. Vẫn chuyển, đơn giữ '
              'nguyên.',
        ),
      Text(
        'Phiếu ghi ngay, không chờ kho đích xác nhận; giá vốn không đổi.',
        style: OmniType.caption.copyWith(color: muted),
      ),
    ];

    return Scaffold(
      appBar: const OmniAppBar(
        title: 'Chuyển kho',
        close: true,
        showAccount: false,
      ),
      body: OmniDockLayer(
        dock: dock,
        body: ListView(
          key: const ValueKey('kho-move-list'),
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
