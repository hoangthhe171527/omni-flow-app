import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/utils/decimal_input.dart';
import '../../../core/utils/fx_money.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../application/kho_providers.dart';
import '../application/kho_out_providers.dart';
import '../domain/inventory_format.dart';
import '../domain/kho_lot_models.dart';
import '../domain/kho_models.dart';
import 'widgets/inventory_ui.dart';
import 'widgets/kho_catalog_ui.dart';
import 'widgets/kho_files_ui.dart' show KhoGroupAction;
import 'widgets/kho_invoice_sheet.dart';
import 'widgets/kho_ui.dart';

/// Tab của màn VAT theo thứ tự artifact kho-vat + Wave 2 (`not_required`):
/// Chưa xuất · Đã tạo · Đã xuất · Không xuất · Tất cả (null).
const _tabs = <String?>['none', 'created', 'issued', 'not_required', null];

/// Xuất hóa đơn VAT (KHO-6, artifact kho-vat · kho-vat-select · kho-vat-rate;
/// web `vat-page.tsx`, `invoice-dialog.tsx`; API `KhoSalesInvoices`): mỗi
/// cây trong kho / đã giao với giá bán và tình trạng hóa đơn. Cần
/// `kho.cost` + capability `kho.invoices`; ghi thêm cần `kho.write` hoặc
/// `finance.expenses`.
///
/// - Ô tìm loại, hãng, model, serial, số hóa đơn, khách (máy chủ).
/// - Viên "Hàng · Lô" (Đang trong kho / Đã giao, lô) rồi bốn tab có số đếm.
/// - Khối tổng: tổng giá Invoice của mọi cây đang lọc (máy chủ).
/// - Chạm cây → sheet "Tình trạng xuất hóa đơn" (tỉ giá, giá xuất, số…).
/// - "Chọn" → chọn nhiều: Đánh dấu đã xuất / Bỏ đánh dấu (tháng khoá sổ bỏ
///   qua, báo số cây).
/// - ⋯ Điền tỉ giá xuất hóa đơn cho mọi cây đang lọc.
class KhoVatPage extends ConsumerStatefulWidget {
  const KhoVatPage({super.key});

  @override
  ConsumerState<KhoVatPage> createState() => _KhoVatPageState();
}

class _KhoVatPageState extends ConsumerState<KhoVatPage> {
  KhoInvoiceFilter _f = const KhoInvoiceFilter();
  String? _lotCode;
  bool _selecting = false;
  final _picked = <String>{};
  bool _busy = false;

  void _setFilter(KhoInvoiceFilter f) => setState(() {
    _f = f;
    _picked.clear();
  });

  void _exitSelect() => setState(() {
    _selecting = false;
    _picked.clear();
  });

  List<KhoInvoiceRow> get _loaded =>
      ref.read(khoInvoicesProvider(_f)).valueOrNull?.items ??
      const <KhoInvoiceRow>[];

  Future<void> _openFilters() async {
    final lots = await ref
        .read(khoLotsProvider.future)
        .catchError((Object _) => const <KhoLot>[]);
    if (!mounted) return;
    final sel = await showOmniFilterSheet(
      context: context,
      groups: [
        OmniFilterGroup(
          id: 'scope',
          title: 'Hàng',
          options: [
            for (final s in KhoInvoiceScope.values)
              if (s.wire != null) OmniFilterOption(s.wire!, s.label),
          ],
        ),
        if (lots.isNotEmpty)
          OmniFilterGroup(
            id: 'lot',
            title: 'Lô',
            options: [for (final l in lots) OmniFilterOption(l.id, l.code)],
          ),
      ],
      initial: {
        if (_f.scope.wire case final w?) 'scope': {w},
        if (_f.lotId case final l?) 'lot': {l},
      },
    );
    if (sel == null || !mounted) return;
    final scope = sel['scope']?.firstOrNull;
    final lot = sel['lot']?.firstOrNull;
    _lotCode = lots.where((l) => l.id == lot).firstOrNull?.code;
    _setFilter(
      _f.copyWith(
        scope:
            KhoInvoiceScope.values
                .where((s) => s.wire == scope && scope != null)
                .firstOrNull ??
            KhoInvoiceScope.all,
        lotId: lot,
      ),
    );
  }

  Future<void> _more(BuildContext anchor, KhoInvoicePage? page) async {
    final pick = await showKhoMenu(
      anchor,
      [
        khoMenuEntry('select', LucideIcons.listChecks, 'Chọn nhiều'),
        khoMenuEntry(
          'rate',
          LucideIcons.japaneseYen,
          'Điền tỉ giá xuất hóa đơn',
          enabled: (page?.total ?? 0) > 0,
        ),
      ],
      menuKey: const Key('kho-vat-more-menu'),
      label: 'Thêm thao tác Xuất hóa đơn VAT',
    );
    if (!mounted) return;
    switch (pick) {
      case 'select':
        setState(() => _selecting = true);
      case 'rate':
        await showOmniSheet<void>(
          context: context,
          builder: (_) => _RateSheet(
            filter: _f,
            count: page?.total ?? 0,
            rateLabel: khoInvoiceRateLabel(
              page?.kpiFx.keys ?? const <String>[],
            ),
          ),
        );
    }
  }

  Future<void> _mark(bool issued) async {
    if (_busy || _picked.isEmpty) return;
    setState(() => _busy = true);
    try {
      final r = await ref
          .read(khoOutActionsProvider)
          .markInvoices(_picked.toList(), issued: issued);
      if (!mounted) return;
      showOmniToast(
        context,
        [
          issued
              ? 'Đã đánh dấu đã xuất hóa đơn ${r.updated} ${Vocab.unit}.'
              : 'Đã bỏ đánh dấu hóa đơn ${r.updated} ${Vocab.unit}.',
          if (r.locked > 0)
            '${r.locked} ${Vocab.unit} thuộc tháng đã khoá sổ, không đổi.',
        ].join(' '),
      );
      setState(() {
        _busy = false;
        _selecting = false;
        _picked.clear();
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      showOmniToast(context, InvUi.error(e));
    }
  }

  Future<void> _open(KhoInvoiceRow r) => showKhoInvoiceSheet(
    context,
    KhoInvoiceTarget(
      unitId: r.id,
      caption: [r.name, if (r.serial.isNotEmpty) r.serial].join(' · '),
      invoice: r.invoice,
      rate: r.rateSet ? r.rate : null,
      lotRate: r.lotRate,
      hasJpy: r.invoiceJpy != null,
      fxCurrency: r.fxCurrency,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(khoOutPermsProvider);
    if (!perms.vat) {
      return Scaffold(
        appBar: const OmniAppBar(title: 'Xuất hóa đơn VAT'),
        body: OmniEmptyState(
          key: const ValueKey('kho-vat-denied'),
          icon: LucideIcons.lock,
          tone: OmniEmptyTone.neutral,
          title: !perms.cost
              ? 'Chỉ người xem được giá vốn mới xem mục này'
              : 'Máy chủ chưa có mục Xuất hóa đơn VAT.',
          message: !perms.cost
              ? 'Mục này có giá nhập trên Invoice của từng ${Vocab.unit}.'
              : null,
        ),
      );
    }
    final list = ref.watch(khoInvoicesProvider(_f));
    final page = list.valueOrNull?.meta as KhoInvoicePage?;
    final meta = ref.watch(khoMetaProvider).valueOrNull ?? const KhoMeta();
    final today = ref.watch(khoTodayProvider);
    final pickedRows = [
      for (final r in list.valueOrNull?.items ?? const <KhoInvoiceRow>[])
        if (_picked.contains(r.id)) r,
    ];
    final locked = _selecting
        ? khoInvoiceLockedCount(
            pickedRows,
            issued: true,
            lockedThrough: meta.lockedThrough,
            today: today,
          )
        : 0;

    final dock = _selecting
        ? OmniBottomDock(
            key: const ValueKey('kho-vat-dock'),
            extra: [
              OutlinedButton(
                key: const ValueKey('kho-vat-unmark'),
                onPressed: _picked.isEmpty || _busy ? null : () => _mark(false),
                child: const Text('Bỏ đánh dấu', maxLines: 1),
              ),
            ],
            action: FilledButton(
              key: const ValueKey('kho-vat-mark'),
              onPressed: _picked.isEmpty || _busy ? null : () => _mark(true),
              child: const Text('Đánh dấu đã xuất', maxLines: 1),
            ),
          )
        : null;

    final PreferredSizeWidget appBar = _selecting
        ? _selectBar()
        : OmniAppBar(
            title: 'Xuất hóa đơn VAT',
            actions: [
              if (perms.invoiceEdit)
                KhoMoreButton(
                  key: const ValueKey('kho-vat-more'),
                  onOpen: (anchor) => _more(anchor, page),
                ),
            ],
            bottom: OmniSearchBottom(
              fieldKey: const ValueKey('kho-vat-search'),
              hint: 'Serial, số hóa đơn, khách',
              initialValue: _f.q,
              onChanged: (v) => _setFilter(_f.copyWith(q: v.trim())),
            ),
          );

    return PopScope(
      canPop: !_selecting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _selecting) _exitSelect();
      },
      child: Scaffold(
        appBar: appBar,
        body: OmniDockLayer(
          dock: dock,
          body: NotificationListener<ScrollNotification>(
            onNotification: (n) {
              if (n.metrics.extentAfter < 400) {
                ref
                    .read(khoInvoicesProvider(_f).notifier)
                    .loadMore()
                    .catchError((Object _) {});
              }
              return false;
            },
            child: RefreshIndicator(
              onRefresh: () => ref.refresh(khoInvoicesProvider(_f).future),
              child: ListView(
                key: const ValueKey('kho-vat-list'),
                physics: const AlwaysScrollableScrollPhysics(),
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: EdgeInsets.fromLTRB(
                  OmniSpacing.lg,
                  OmniSpacing.xs,
                  OmniSpacing.lg,
                  dock == null
                      ? OmniFabLayer.listBottom(context, hasFab: false)
                      : OmniDockLayer.listBottom(context),
                ),
                children: [
                  if (!_selecting) ...[
                    OmniPillFilter(
                      key: const ValueKey('kho-vat-tabs'),
                      padding: EdgeInsets.zero,
                      semanticsLabel: 'Tình trạng hóa đơn',
                      leading: OmniFilterLeadPill(
                        key: const ValueKey('kho-vat-filter'),
                        label: 'Hàng · Lô',
                        count:
                            (_f.scope == KhoInvoiceScope.all ? 0 : 1) +
                            (_f.lotId == null ? 0 : 1),
                        onTap: _openFilters,
                      ),
                      items: [
                        for (final t in _tabs)
                          OmniPillFilterItem(
                            t == null
                                ? 'Tất cả'
                                : khoInvoiceStatuses
                                      .firstWhere((s) => s.$1 == t)
                                      .$2,
                            tally: page?.counts[t ?? 'all'],
                            key: ValueKey('kho-vat-tab-${t ?? 'all'}'),
                          ),
                      ],
                      index: _tabs.indexOf(_f.status),
                      onChanged: (i) =>
                          _setFilter(_f.copyWith(status: _tabs[i])),
                    ),
                    OmniActiveFilterRow(
                      padding: EdgeInsets.zero,
                      filters: [
                        if (_f.scope != KhoInvoiceScope.all)
                          (
                            label: _f.scope.label,
                            key: const ValueKey('kho-vat-active-scope'),
                            onRemove: () => _setFilter(
                              _f.copyWith(scope: KhoInvoiceScope.all),
                            ),
                          ),
                        if (_f.lotId != null)
                          (
                            label: 'Lô ${_lotCode ?? ''}'.trim(),
                            key: const ValueKey('kho-vat-active-lot'),
                            onRemove: () =>
                                _setFilter(_f.copyWith(lotId: null)),
                          ),
                      ],
                    ),
                    const SizedBox(height: OmniGroupSection.gap),
                  ],
                  _hero(page),
                  if (locked > 0) ...[
                    const SizedBox(height: OmniGroupSection.gap),
                    OmniBanner(
                      key: const ValueKey('kho-vat-locked'),
                      tone: OmniBannerTone.warning,
                      message:
                          '$locked ${Vocab.unit} thuộc tháng đã khoá sổ, không đổi',
                    ),
                  ],
                  if (page?.truncated ?? false) ...[
                    const SizedBox(height: OmniGroupSection.gap),
                    OmniBanner(
                      key: const ValueKey('kho-vat-truncated'),
                      tone: OmniBannerTone.warning,
                      message:
                          'Số tổng tính trên 5.000 ${Vocab.unit} đầu. Lọc theo lô để '
                          'xem đủ.',
                    ),
                  ],
                  const SizedBox(height: OmniGroupSection.gap),
                  ...list.when(
                    skipLoadingOnReload: true,
                    loading: () => const [InvSkeleton(count: 5, height: 64)],
                    error: (e, _) => [
                      OmniErrorView(
                        error: e,
                        onRetry: () => ref.invalidate(khoInvoicesProvider(_f)),
                      ),
                    ],
                    data: (d) => _rows(d, perms),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Thanh trên khi chọn nhiều: Huỷ · "Đã chọn N cây" · Cả trang / Bỏ chọn.
  PreferredSizeWidget _selectBar() {
    final loaded = _loaded;
    final all =
        loaded.isNotEmpty && loaded.every((r) => _picked.contains(r.id));
    return OmniTopBar(
      key: const ValueKey('kho-vat-selectbar'),
      semanticsTitle: 'Đã chọn ${_picked.length} ${Vocab.unit}',
      onBack: _exitSelect,
      backIcon: LucideIcons.x,
      showBell: false,
      showAccount: false,
      actions: [
        OmniGlassAction(
          child: TextButton(
            key: const ValueKey('kho-vat-pick-all'),
            onPressed: () => setState(() {
              if (all) {
                _picked.clear();
              } else {
                _picked.addAll([for (final r in loaded) r.id]);
              }
            }),
            child: Text(all ? 'Bỏ chọn' : 'Cả trang'),
          ),
        ),
      ],
    );
  }

  Widget _hero(KhoInvoicePage? p) {
    final k = p?.kpi ?? const <String, int>{};
    final c = p?.counts ?? const <String, int>{};
    // Đa ngành Đợt 4: có giá Invoice ngoại tệ khác ¥ → tổng theo từng mã;
    // chỉ ¥ giữ ô cũ (số ¥ đọc ở `kpi.fx.JPY`, không đọc `kpi.jpy`).
    final fx = p?.kpiFx ?? const <String, int>{};
    final fxMixed = fx.keys.any((cur) => !FxMoney.isLegacy(cur));
    return OmniTotalCard(
      key: const ValueKey('kho-vat-hero'),
      label: 'Tổng giá Invoice',
      trailingLabel: p == null
          ? null
          : '${InventoryFormat.number(c['all'] ?? 0)} ${Vocab.unit} đang lọc',
      amount: p == null ? '—' : KhoUi.vnd(k['vnd'] ?? 0),
      stats: [
        OmniTotalStat(
          value: fxMixed
              ? KhoUi.fxTotals(fx)
              : KhoUi.yen(fx[FxMoney.legacy] ?? 0),
          label: fxMixed ? 'Giá Invoice (ngoại tệ)' : 'Giá Invoice (JPY)',
        ),
        OmniTotalStat(
          value: KhoUi.vnd(k['none_vnd'] ?? 0),
          label:
              'Chưa xuất · ${InventoryFormat.number(c['none'] ?? 0)} ${Vocab.unit}',
          warning: (c['none'] ?? 0) > 0,
        ),
        OmniTotalStat(
          value: KhoUi.vnd(k['issued_price'] ?? 0),
          label:
              'Đã xuất · ${InventoryFormat.number(c['issued'] ?? 0)} ${Vocab.unit}',
        ),
      ],
    );
  }

  List<Widget> _rows(KhoPaged<KhoInvoiceRow> d, KhoOutPerms perms) {
    if (d.items.isEmpty) {
      final filtered =
          _f.q.isNotEmpty ||
          _f.scope != KhoInvoiceScope.all ||
          _f.lotId != null ||
          _f.status != null;
      return [
        if (filtered)
          OmniEmptyState.filtered(
            key: const ValueKey('kho-vat-empty'),
            title: 'Không có ${Vocab.unit} nào khớp.',
          )
        else
          OmniEmptyState(
            key: const ValueKey('kho-vat-empty'),
            compact: true,
            icon: LucideIcons.receipt,
            tone: OmniEmptyTone.neutral,
            title:
                'Chưa có ${Vocab.unitNoun} nào. ${Vocab.unitCap} vào đây khi lô được nhập kho.',
          ),
      ];
    }
    final groups = <(String, List<KhoInvoiceRow>)>[
      (
        'Đang trong kho',
        [
          for (final r in d.items)
            if (!r.delivered) r,
        ],
      ),
      (
        'Đã giao',
        [
          for (final r in d.items)
            if (r.delivered) r,
        ],
      ),
    ];
    return [
      for (final (i, (title, rows)) in groups.indexed)
        if (rows.isNotEmpty) ...[
          OmniGroupSection(
            key: ValueKey('kho-vat-group-$i'),
            title: '$title · ${InventoryFormat.number(rows.length)}',
            trailingTitle: perms.invoiceEdit && !_selecting
                ? KhoGroupAction(
                    key: ValueKey('kho-vat-select-$i'),
                    label: 'Chọn',
                    onPressed: () => setState(() => _selecting = true),
                  )
                : null,
            dividerIndent: _selecting ? 54 : 16,
            children: [
              for (final r in rows)
                _VatRow(
                  key: ValueKey('kho-vat-row-${r.id}'),
                  row: r,
                  selecting: _selecting,
                  picked: _picked.contains(r.id),
                  onTap: _selecting
                      ? () => setState(() {
                          if (!_picked.remove(r.id)) _picked.add(r.id);
                        })
                      : perms.invoiceEdit
                      ? () => _open(r)
                      : null,
                ),
            ],
          ),
          const SizedBox(height: OmniGroupSection.gap),
        ],
      if (d.loadingMore)
        const InvSkeleton(count: 1, height: 64)
      else if (d.hasMore)
        Center(
          child: TextButton(
            key: const ValueKey('kho-vat-load-more'),
            onPressed: () => ref
                .read(khoInvoicesProvider(_f).notifier)
                .loadMore()
                .catchError((Object e) {
                  if (mounted) showOmniToast(context, InvUi.error(e));
                }),
            child: const Text('Tải thêm'),
          ),
        ),
    ];
  }
}

/// Một cây: tên · giá bán; "serial · ¥ Invoice" (chưa xuất) hoặc "HĐ số ·
/// ngày"; viên tình trạng.
class _VatRow extends StatelessWidget {
  const _VatRow({
    super.key,
    required this.row,
    required this.selecting,
    required this.picked,
    this.onTap,
  });

  final KhoInvoiceRow row;
  final bool selecting;
  final bool picked;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final r = row;
    final inv = r.invoice;
    final sub = inv.status == 'none'
        ? [
            if (r.serial.isNotEmpty) r.serial else 'Chưa có serial',
            if (r.invoiceJpy != null) KhoUi.fx(r.invoiceJpy, r.fxCurrency),
          ]
        : [
            if ((inv.no ?? '').isNotEmpty) 'HĐ ${inv.no}' else 'Chưa có số',
            if ((inv.date ?? '').isNotEmpty) KhoUi.dayMonth(inv.date),
          ];
    return OmniMoneyRow(
      title: r.name,
      amount: r.salePrice == null ? null : KhoUi.vnd(r.salePrice),
      leading: selecting ? OmniCheckMark(checked: picked) : null,
      selected: selecting && picked,
      subtitle: Text(
        [
          sub.join(' · '),
          if ((r.customerName ?? '').isNotEmpty) r.customerName!,
        ].join('\n'),
        maxLines: 2,
      ),
      subtitleMaxLines: 2,
      status: OmniStatusLabel(
        label: inv.label,
        tone: switch (inv.status) {
          'issued' => OmniTone.success,
          'created' => OmniTone.info,
          _ => OmniTone.neutral,
        },
      ),
      semanticsLabel: selecting
          ? '${picked ? 'Bỏ chọn' : 'Chọn'} ${r.name}'
          : null,
      onTap: onTap,
    );
  }
}

/// "Điền tỉ giá xuất hóa đơn" (artifact kho-vat-rate; web `FillRateDialog`):
/// áp cho mọi cây đang lọc; trống = xoá, quay về tỉ lệ lô. "Chỉ điền cho cây
/// chưa có tỉ giá" bật sẵn (artifact).
class _RateSheet extends ConsumerStatefulWidget {
  const _RateSheet({
    required this.filter,
    required this.count,
    required this.rateLabel,
  });

  final KhoInvoiceFilter filter;
  final int count;

  /// [khoInvoiceRateLabel] của trang đang lọc.
  final String rateLabel;

  @override
  ConsumerState<_RateSheet> createState() => _RateSheetState();
}

class _RateSheetState extends ConsumerState<_RateSheet> {
  final _rate = TextEditingController();
  bool _onlyEmpty = true;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _rate.dispose();
    super.dispose();
  }

  Future<void> _apply() async {
    if (_saving) return;
    final raw = _rate.text.trim();
    final rate = raw.isEmpty ? null : parseDecimalInput(raw);
    if (raw.isNotEmpty && (rate == null || rate <= 0)) {
      setState(() => _error = 'Tỉ giá không hợp lệ.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final n = await ref
          .read(khoOutActionsProvider)
          .fillInvoiceRate(widget.filter, rate: rate, onlyEmpty: _onlyEmpty);
      if (!mounted) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      Navigator.of(context).pop();
      showOmniToast(
        null,
        'Đã điền tỉ giá cho $n ${Vocab.unit}.',
        messenger: messenger,
      );
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = InvUi.error(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final n = InventoryFormat.number(widget.count);
    return OmniSheetBody(
      header: OmniSheetHeader(
        title: 'Điền tỉ giá xuất hóa đơn',
        subtitle: '$n ${Vocab.unit} đang lọc',
      ),
      footer: FilledButton(
        key: const ValueKey('kho-vat-rate-apply'),
        onPressed: _saving ? null : _apply,
        child: Text(
          _saving ? 'Đang lưu…' : 'Áp dụng · $n ${Vocab.unit}',
          maxLines: 1,
        ),
      ),
      children: [
        OmniGroupSection(
          dividerIndent: 14,
          children: [
            KhoTextField(
              label: widget.rateLabel,
              controller: _rate,
              fieldKey: const ValueKey('kho-vat-rate'),
              placeholder: 'Ví dụ 172,5',
              hint: 'Để trống: xoá tỉ giá đã điền, về tỉ lệ của lô',
              decimal: true,
              error: _error,
              maxLength: 16,
              enabled: !_saving,
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
            ),
            OmniGroupRow(
              key: const ValueKey('kho-vat-rate-only'),
              title: 'Chỉ điền cho ${Vocab.unit} chưa có tỉ giá',
              chevron: false,
              trailing: Switch.adaptive(
                key: const ValueKey('kho-vat-rate-only-switch'),
                value: _onlyEmpty,
                onChanged: _saving
                    ? null
                    : (v) => setState(() => _onlyEmpty = v),
              ),
            ),
          ],
        ),
        const SizedBox(height: OmniSpacing.xs),
      ],
    );
  }
}
