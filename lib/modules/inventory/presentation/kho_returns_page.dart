import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/error/app_exception.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../domain/inventory_models.dart' show MoneyAccount;
import '../application/kho_moi_providers.dart';
import '../application/kho_out_providers.dart';
import '../domain/inventory_format.dart';
import '../domain/kho_moi_models.dart';
import '../domain/kho_report_models.dart' show KhoHoldOrder;
import 'widgets/inventory_ui.dart';
import 'widgets/kho_catalog_ui.dart';
import 'widgets/kho_files_ui.dart' show KhoGroupAction;
import 'widgets/kho_moi_ui.dart';
import 'widgets/money_keypad_sheet.dart';

/// Khách trả hàng (KHO-6, artifact kho-returns · kho-doc-new ·
/// kho-confirm-doc; web `returns-page.tsx`): phiếu TH mới nhất trước (phiếu
/// huỷ còn hiện, viên xám); ô tìm mã phiếu / serial / tên hàng + Quét; khối
/// tổng "Đã hoàn tiền khách" trên mọi phiếu đã ghi. Chạm phiếu → chi tiết
/// (Huỷ phiếu cho `kho.close`). Khay "Nhận hàng khách trả" (`kho.write`).
class KhoReturnsPage extends ConsumerStatefulWidget {
  const KhoReturnsPage({super.key});

  @override
  ConsumerState<KhoReturnsPage> createState() => _KhoReturnsPageState();
}

class _KhoReturnsPageState extends ConsumerState<KhoReturnsPage> {
  String _q = '';
  int _scanSeq = 0;

  Future<void> _scan() async {
    final code = await showOmniBarcodeScanner(
      context,
      title: 'Quét serial',
      manualTitle: 'Nhập serial',
    );
    if (code == null || code.trim().isEmpty || !mounted) return;
    setState(() {
      _q = code.trim();
      _scanSeq++;
    });
  }

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(khoOutPermsProvider);
    if (!perms.read) {
      return const Scaffold(
        appBar: OmniAppBar(title: 'Khách trả hàng'),
        body: OmniEmptyState(
          key: ValueKey('kho-returns-denied'),
          icon: LucideIcons.lock,
          tone: OmniEmptyTone.neutral,
          title: 'Chưa có quyền xem Kho',
          message: 'Quản trị cấp quyền ở Cài đặt › Vai trò.',
        ),
      );
    }
    final meta = ref.watch(khoMetaProvider).valueOrNull ?? const KhoMeta();
    final list = ref.watch(khoReturnsProvider(_q));
    final s = ref.watch(khoReturnsSummaryProvider).valueOrNull;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;

    final dock = perms.write
        ? OmniBottomDock(
            key: const ValueKey('kho-returns-dock'),
            action: FilledButton(
              key: const ValueKey('kho-returns-add'),
              onPressed: () => openKhoReturnNew(context),
              child: const Text('Nhận hàng khách trả', maxLines: 1),
            ),
          )
        : null;

    List<Widget> content(KhoPaged<KhoReturnDoc> d) {
      if (d.items.isEmpty) {
        return [
          if (_q.isEmpty)
            const OmniEmptyState(
              key: ValueKey('kho-returns-empty'),
              compact: true,
              icon: LucideIcons.undo2,
              tone: OmniEmptyTone.neutral,
              title: 'Chưa có phiếu khách trả hàng',
            )
          else
            OmniEmptyState.filtered(
              key: const ValueKey('kho-returns-empty'),
              title: 'Không có phiếu khớp "$_q"',
            ),
        ];
      }
      return [
        OmniGroupSection(
          key: const ValueKey('kho-returns-group'),
          dividerIndent: 16,
          children: [
            for (final x in d.items)
              _ReturnRow(
                key: ValueKey('kho-return-${x.id}'),
                doc: x,
                meta: meta,
                onTap: () => showKhoReturnSheet(context, x),
              ),
          ],
        ),
        const SizedBox(height: OmniGroupSection.gap),
        if (d.loadingMore)
          const InvSkeleton(count: 1, height: 64)
        else if (d.hasMore)
          Center(
            child: TextButton(
              key: const ValueKey('kho-returns-more'),
              onPressed: () => ref
                  .read(khoReturnsProvider(_q).notifier)
                  .loadMore()
                  .catchError((Object e) {
                    if (context.mounted) {
                      showOmniToast(context, InvUi.error(e));
                    }
                  }),
              child: const Text('Tải thêm'),
            ),
          )
        else
          Text(
            'Hàng trả quay lại tồn kho; tiền hoàn ghi trên phiếu và trừ vào '
            'đơn.',
            style: OmniType.caption.copyWith(color: muted),
          ),
      ];
    }

    return Scaffold(
      appBar: OmniAppBar(
        title: 'Khách trả hàng',
        bottom: OmniSearchBottom(
          key: ValueKey('kho-returns-search-$_scanSeq'),
          fieldKey: const ValueKey('kho-returns-search'),
          hint: 'Mã phiếu, serial, tên hàng',
          initialValue: _q,
          onChanged: (v) => setState(() => _q = v.trim()),
          trailing: IconButton(
            key: const ValueKey('kho-returns-scan'),
            tooltip: 'Quét serial',
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 44, height: 44),
            onPressed: _scan,
            icon: const Icon(LucideIcons.scanBarcode, size: OmniIconSize.md),
          ),
        ),
      ),
      body: OmniDockLayer(
        dock: dock,
        body: NotificationListener<ScrollNotification>(
          onNotification: (n) {
            if (n.metrics.extentAfter < 400) {
              ref
                  .read(khoReturnsProvider(_q).notifier)
                  .loadMore()
                  .catchError((Object _) {});
            }
            return false;
          },
          child: RefreshIndicator(
            onRefresh: () {
              ref.invalidate(khoReturnsSummaryProvider);
              return ref.refresh(khoReturnsProvider(_q).future);
            },
            child: ListView(
              key: const ValueKey('kho-returns-list'),
              physics: const AlwaysScrollableScrollPhysics(),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: EdgeInsets.fromLTRB(
                OmniSpacing.lg,
                OmniSpacing.sm,
                OmniSpacing.lg,
                dock == null
                    ? OmniFabLayer.listBottom(context, hasFab: false)
                    : OmniDockLayer.listBottom(context),
              ),
              children: [
                OmniTotalCard(
                  key: const ValueKey('kho-returns-hero'),
                  label: 'Đã hoàn tiền khách',
                  trailingLabel: 'mọi phiếu đã ghi',
                  amount: s == null ? '—' : KhoUi.vnd(s.refund),
                  stats: [
                    OmniTotalStat(
                      value: s == null
                          ? '—'
                          : '${InventoryFormat.number(s.docs)} phiếu',
                      label: 'Phiếu trả hàng',
                    ),
                    OmniTotalStat(
                      value: s == null
                          ? '—'
                          : '${InventoryFormat.number(s.pieces)} món',
                      label: 'Món nhận lại',
                    ),
                  ],
                ),
                const SizedBox(height: OmniGroupSection.gap),
                ...list.when(
                  skipLoadingOnReload: true,
                  loading: () => const [InvSkeleton(count: 4, height: 64)],
                  error: (e, _) => [
                    OmniErrorView(
                      error: e,
                      onRetry: () => ref.invalidate(khoReturnsProvider(_q)),
                    ),
                  ],
                  data: content,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// "Lê Thu Hà · KAWAI KS-2F" · giá đã bán; "TH-0009 · 01/12 · Kho chính ·
/// lý do"; "hoàn 31.500.000đ" hoặc viên "Đã huỷ".
class _ReturnRow extends ConsumerWidget {
  const _ReturnRow({
    super.key,
    required this.doc,
    required this.meta,
    required this.onTap,
  });

  final KhoReturnDoc doc;
  final KhoMeta meta;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final d = doc;
    final customer = d.orderId == null
        ? null
        : ref.watch(khoHoldOrderProvider(d.orderId!)).valueOrNull?.customerName;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return OmniMoneyRow(
      title: [?customer, if (d.goods.isNotEmpty) d.goods].join(' · '),
      amount: d.sold > 0 ? KhoUi.vnd(d.sold) : null,
      struck: d.cancelled,
      subtitle: Text(
        [
          d.code,
          KhoUi.dayMonth(d.date),
          if (meta.warehouses.length > 1) ?meta.warehouseName(d.warehouseId),
          if ((d.reason ?? '').isNotEmpty) d.reason!,
        ].join(' · '),
        maxLines: 2,
      ),
      subtitleMaxLines: 2,
      status: d.cancelled
          ? const OmniStatusLabel(label: 'Đã huỷ')
          : d.refund > 0
          ? Text(
              'hoàn ${KhoUi.vnd(d.refund)}',
              style: OmniType.caption.copyWith(
                color: muted,
                fontFeatures: OmniType.tabular,
              ),
            )
          : null,
      onTap: onTap,
    );
  }
}

/// Chi tiết một phiếu khách trả (chạm dòng): hàng, khách · đơn, hoàn tiền,
/// lý do, người nhận; "Huỷ phiếu" cho `kho.close` + `kho.dot3a`.
Future<void> showKhoReturnSheet(BuildContext context, KhoReturnDoc doc) =>
    showOmniSheet<void>(
      context: context,
      builder: (_) => _ReturnSheet(doc: doc),
    );

class _ReturnSheet extends ConsumerStatefulWidget {
  const _ReturnSheet({required this.doc});

  final KhoReturnDoc doc;

  @override
  ConsumerState<_ReturnSheet> createState() => _ReturnSheetState();
}

class _ReturnSheetState extends ConsumerState<_ReturnSheet> {
  bool _busy = false;

  Future<void> _cancel(KhoHoldOrder? order) async {
    final d = widget.doc;
    final message = [
      'Hàng trong phiếu được ghi lại là đã giao cho '
          '${order?.customerName ?? '—'} theo đơn ${order?.code ?? '—'}; giá '
          'trị đơn trở lại như trước khi trả.',
      if (d.refund > 0) 'Khoản hoàn ${KhoUi.vnd(d.refund)} bị gỡ khỏi đơn.',
      'Dùng khi nhận nhầm hàng trả.',
    ].join(' ');
    final ok = await showOmniConfirm(
      context: context,
      title: 'Huỷ phiếu ${d.code}?',
      message: message,
      confirmLabel: 'Huỷ phiếu',
      cancelLabel: 'Giữ phiếu',
      destructive: true,
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref.read(khoOutActionsProvider).cancelReturn(d.id);
      if (!mounted) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      Navigator.of(context).pop();
      showOmniToast(null, 'Đã huỷ phiếu ${d.code}', messenger: messenger);
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      showOmniToast(context, InvUi.error(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.doc;
    final perms = ref.watch(khoOutPermsProvider);
    final meta = ref.watch(khoMetaProvider).valueOrNull ?? const KhoMeta();
    final order = d.orderId == null
        ? null
        : ref.watch(khoHoldOrderProvider(d.orderId!)).valueOrNull;
    final accounts =
        ref.watch(khoMoneyAccountsProvider).valueOrNull ??
        const <MoneyAccount>[];
    final account = accounts.where((a) => a.id == d.accountId).firstOrNull;
    return OmniSheetBody(
      header: OmniSheetHeader(
        title: d.code,
        subtitle: [
          InventoryFormat.dmy(d.date),
          ?meta.warehouseName(d.warehouseId),
          if (d.cancelled) 'Đã huỷ',
        ].join(' · '),
      ),
      children: [
        OmniGroupSection(
          dividerIndent: 14,
          children: [
            OmniGroupRow(
              title: 'Khách · đơn',
              value: [?order?.customerName, ?order?.code].join(' · '),
              chevron: false,
            ),
            for (final l in d.lines)
              OmniGroupRow(
                title: l.name.isEmpty ? Vocab.unitNounCap : l.name,
                subtitle: l.serial.isEmpty ? null : l.serial,
                value: l.price == null ? null : KhoUi.vnd(l.price),
                chevron: false,
              ),
            for (final l in d.qtyLines)
              OmniGroupRow(
                title: '${l.name} × ${InventoryFormat.number(l.qty)}',
                value: l.price == null ? null : KhoUi.vnd(l.price! * l.qty),
                chevron: false,
              ),
          ],
        ),
        const SizedBox(height: OmniGroupSection.sheetGap),
        OmniGroupSection(
          dividerIndent: 14,
          children: [
            OmniGroupRow(
              key: const ValueKey('kho-return-refund'),
              title: 'Hoàn tiền',
              value: KhoUi.vnd(d.refund),
              chevron: false,
            ),
            if (account != null)
              OmniGroupRow(
                title: 'Tài khoản hoàn',
                value: account.name,
                chevron: false,
              ),
            OmniGroupRow(
              title: 'Lý do',
              value: (d.reason ?? '').isEmpty ? '—' : d.reason,
              chevron: false,
            ),
            if ((d.byName ?? '').isNotEmpty)
              OmniGroupRow(
                title: 'Người nhận',
                value: d.byName,
                chevron: false,
              ),
          ],
        ),
        if (perms.cancelReturn && !d.cancelled) ...[
          const SizedBox(height: OmniGroupSection.sheetGap),
          OmniGroupSection(
            children: [
              OmniGroupRow(
                key: const ValueKey('kho-return-cancel'),
                icon: LucideIcons.ban,
                title: 'Huỷ phiếu',
                destructive: true,
                onTap: _busy ? null : () => _cancel(order),
              ),
            ],
          ),
        ],
        const SizedBox(height: OmniSpacing.xs),
      ],
    );
  }
}

/// Mở form "Nhận hàng khách trả" (artifact kho-doc-new). Trả phiếu đã ghi.
Future<KhoReturnDoc?> openKhoReturnNew(BuildContext context) =>
    Navigator.of(context).push<KhoReturnDoc>(
      omniPageRoute(
        context: context,
        fullscreenDialog: true,
        builder: (_) => const KhoReturnNewPage(),
      ),
    );

/// Nhận hàng khách trả (web `ReturnDialog`; `POST /kho/returns`,
/// `kho.write`, `idempotency`): Lần giao (phiếu XK) → tích cây / số hàng mới
/// còn trả được → Ngày nhận lại · Nhập về kho → Hoàn tiền (mặc định = trần
/// `refund_max` của `POST /kho/returns/preview`, gồm VAT; gõ quá trần báo
/// ngay + khoá nút) · Tài khoản hoàn (bắt buộc khi có tiền + công ty có tài
/// khoản) · "Đưa đàn về Chưa tân trang" · Lý do. Nút "Nhận N món". 422 dưới
/// đúng ô.
class KhoReturnNewPage extends ConsumerStatefulWidget {
  const KhoReturnNewPage({super.key});

  @override
  ConsumerState<KhoReturnNewPage> createState() => _KhoReturnNewPageState();
}

class _KhoReturnNewPageState extends ConsumerState<KhoReturnNewPage> {
  final _reason = TextEditingController();
  KhoDelivery? _delivery;
  final _units = <String>{};
  final _items = <String, int>{};
  late DateTime _today;
  late DateTime _date;
  String? _warehouse;

  /// Tiền hoàn người dùng đã gõ (null = theo trần của máy chủ).
  int? _refund;
  List<MoneyAccount>? _accounts;
  MoneyAccount? _account;
  bool _reset = true;
  bool _saving = false;
  Map<String, String> _errors = const {};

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
        // Công ty chỉ có một tài khoản → chọn sẵn (web `soleAccount`).
        if (list.length == 1) _account = list.single;
      });
    });
  }

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  String get _ymd => InventoryFormat.isoDay(_date);

  KhoReturnPick get _pick => KhoReturnPick(units: _units, items: _items);

  void _clear(Iterable<String> keys) {
    if (keys.any(_errors.containsKey)) {
      setState(
        () => _errors = {..._errors}..removeWhere((k, _) => keys.contains(k)),
      );
    }
  }

  String? _wh(KhoMeta meta) {
    if (_warehouse != null) return _warehouse;
    final active = [
      for (final w in meta.warehouses)
        if (!w.off) w,
    ];
    return (active.where((w) => w.isDefault).firstOrNull ?? active.firstOrNull)
        ?.id;
  }

  Future<void> _pickDelivery() async {
    final d = await showOmniSheet<KhoDelivery>(
      context: context,
      expand: true,
      builder: (_) => const _DeliveryPickSheet(),
    );
    if (d == null || !mounted) return;
    setState(() {
      _delivery = d;
      _units.clear();
      _items.clear();
      _refund = null;
      _errors = const {};
    });
  }

  Future<void> _pickDate() async {
    final d = await pickOmniDate(
      context: context,
      initialDate: _date,
      firstDate: DateTime(_today.year - 2, _today.month, _today.day),
      // Không sau hôm nay (API `KhoRules::pastDate`).
      lastDate: _today,
      helpText: 'Ngày nhận lại',
    );
    if (d == null || !mounted) return;
    setState(() => _date = DateTime(d.year, d.month, d.day));
    _clear(const ['date']);
  }

  Future<void> _pickWarehouse(KhoMeta meta) async {
    final r = await showInvOptions<String>(
      context: context,
      title: 'Nhập về kho',
      options: [
        for (final w in meta.warehouses)
          if (!w.off) (w.id, w.name),
      ],
      selected: _wh(meta),
    );
    if (r?.value == null || !mounted) return;
    setState(() => _warehouse = r!.value);
    _clear(const ['warehouse_id']);
  }

  Future<void> _pickRefund(int current) async {
    final v = await showMoneyKeypad(
      context: context,
      title: 'Hoàn tiền',
      initial: current,
    );
    if (v == null || !mounted) return;
    setState(() => _refund = v);
    _clear(const ['refund']);
  }

  Future<void> _pickAccount() async {
    final list = _accounts ?? const <MoneyAccount>[];
    if (list.isEmpty) return;
    final r = await showInvOptions<String>(
      context: context,
      title: 'Tài khoản hoàn',
      selected: _account?.id,
      options: [for (final a in list) (a.id, a.name)],
    );
    final id = r?.value;
    if (id == null || !mounted) return;
    setState(() => _account = list.firstWhere((a) => a.id == id));
    _clear(const ['account_id']);
  }

  Future<void> _scan() async {
    final d = _delivery;
    if (d == null) return;
    final code = await showOmniBarcodeScanner(
      context,
      title: 'Quét serial',
      manualTitle: 'Nhập serial',
    );
    final s = code?.trim().toLowerCase() ?? '';
    if (s.isEmpty || !mounted) return;
    final u = d.openUnits.where((l) => l.serial.toLowerCase() == s).firstOrNull;
    if (u == null) {
      InvUi.toast(
        context,
        'Không có serial ${code!.trim()} trong lần giao này.',
      );
      return;
    }
    setState(() => _units.add(u.unitId));
    _clear(const ['unit_ids']);
  }

  Future<void> _save(KhoMeta meta, int refund) async {
    final d = _delivery;
    if (d == null || d.orderId == null || _saving) return;
    final pick = _pick;
    final body = khoReturnBody(
      orderId: d.orderId!,
      date: _ymd,
      warehouseId: _wh(meta),
      unitIds: pick.unitIds(d),
      items: pick.itemBody(d),
      refund: refund,
      accountId: _account?.id,
      reason: _reason.text,
      resetRefurb: _reset,
    );
    setState(() {
      _saving = true;
      _errors = const {};
    });
    try {
      final doc = await ref.read(khoOutActionsProvider).createReturn(body);
      if (!mounted) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      Navigator.of(context).pop(doc);
      showOmniToast(
        null,
        ['Đã nhận hàng trả · ${doc.code}', ?doc.refurbNote].join('. '),
        messenger: messenger,
      );
    } on ValidationException catch (e) {
      if (!mounted) return;
      final fields = khoFieldErrors(e);
      setState(() {
        _saving = false;
        _errors = fields.isEmpty ? {'form': e.message} : fields;
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _errors = {'form': InvUi.error(e)};
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final meta = ref.watch(khoMetaProvider).valueOrNull ?? const KhoMeta();
    final cost = ref.watch(khoOutPermsProvider).cost;
    final d = _delivery;
    final pick = _pick;
    final count = pick.count;
    final value = d == null ? 0 : pick.value(d);
    final previewKey = d == null || d.orderId == null || count == 0
        ? null
        : KhoReturnPreviewKey(
            orderId: d.orderId!,
            date: _ymd,
            unitIds: pick.unitIds(d),
            items: pick.itemBody(d),
          );
    final preview = previewKey == null
        ? null
        : ref.watch(khoReturnPreviewProvider(previewKey));
    final cap = preview?.valueOrNull?.refundMax;
    final previewBusy = preview?.isLoading ?? false;
    final refund = _refund ?? cap ?? value;
    final over = cap != null && refund > cap;
    final accounts = _accounts ?? const <MoneyAccount>[];
    final needAccount = refund > 0 && accounts.isNotEmpty && _account == null;
    final locked = meta.lockedThrough;
    final lockedError = khoMonthLocked(_ymd, locked)
        ? khoPeriodLockedText(locked!)
        : null;
    final ready =
        d != null &&
        count > 0 &&
        !over &&
        !previewBusy &&
        !needAccount &&
        lockedError == null &&
        !_saving;
    final order = d?.orderId == null
        ? null
        : ref.watch(khoHoldOrderProvider(d!.orderId!)).valueOrNull;
    final activeWh = [
      for (final w in meta.warehouses)
        if (!w.off) w,
    ];
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final dateText = _date == _today
        ? 'Hôm nay, ${KhoUi.dayMonth(_ymd)}'
        : InventoryFormat.dmy(_ymd);
    final after = d?.money != null && count > 0
        ? khoReturnAfter(d!.money!, value, refund)
        : null;
    final previewError = preview?.hasError ?? false
        ? (preview!.error is ValidationException
              ? (preview.error! as ValidationException).message
              : InvUi.error(preview.error!))
        : null;

    final dock = OmniBottomDock(
      key: const ValueKey('kho-ret-new-dock'),
      action: FilledButton(
        key: const ValueKey('kho-ret-new-save'),
        onPressed: ready ? () => _save(meta, refund) : null,
        child: Text(
          _saving ? 'Đang ghi…' : 'Nhận ${InventoryFormat.number(count)} món',
          maxLines: 1,
        ),
      ),
    );

    Widget unitRow(KhoDocUnitLine l) {
      final on = _units.contains(l.unitId);
      return OmniGroupRow(
        key: ValueKey('kho-ret-unit-${l.unitId}'),
        leading: OmniCheckMark(checked: on),
        title: l.name.isEmpty ? Vocab.unitNounCap : l.name,
        subtitle: l.serial.isEmpty ? 'không serial' : l.serial,
        value: cost && l.price != null ? KhoUi.vnd(l.price) : null,
        chevron: false,
        onTap: _saving
            ? null
            : () {
                setState(() {
                  if (!_units.remove(l.unitId)) _units.add(l.unitId);
                });
                _clear(const ['unit_ids', 'refund']);
              },
      );
    }

    final sections = <Widget>[
      if (_errors['form'] ?? previewError case final m?)
        OmniBanner(
          key: const ValueKey('kho-ret-new-error'),
          tone: OmniBannerTone.danger,
          message: m,
        ),
      OmniGroupSection(
        key: const ValueKey('kho-ret-new-head'),
        dividerIndent: 14,
        children: [
          OmniGroupRow(
            key: const ValueKey('kho-ret-new-delivery'),
            title: 'Lần giao',
            value: d == null
                ? 'Chọn phiếu xuất · đơn · khách'
                : [d.code, ?order?.code].join(' · '),
            subtitle: order?.customerName,
            error: _errors['order_id'],
            onTap: _saving ? null : _pickDelivery,
          ),
          OmniGroupRow(
            key: const ValueKey('kho-ret-new-date'),
            title: 'Ngày nhận lại',
            value: dateText,
            error: lockedError ?? _errors['date'],
            onTap: _saving ? null : _pickDate,
          ),
          if (activeWh.length > 1)
            OmniGroupRow(
              key: const ValueKey('kho-ret-new-warehouse'),
              title: 'Nhập về kho',
              value: meta.warehouseName(_wh(meta)) ?? 'Chọn kho',
              error: _errors['warehouse_id'],
              onTap: _saving ? null : () => _pickWarehouse(meta),
            ),
        ],
      ),
      if (d != null)
        OmniGroupSection(
          key: const ValueKey('kho-ret-new-goods'),
          title: 'Hàng · ${InventoryFormat.number(count)} món',
          trailingTitle: d.openUnits.isEmpty
              ? null
              : KhoGroupAction(
                  key: const ValueKey('kho-ret-new-scan'),
                  label: 'Quét',
                  onPressed: _saving ? null : _scan,
                ),
          dividerIndent: 54,
          children: [
            for (final l in d.openUnits) unitRow(l),
            for (final (i, l) in d.openItems.indexed)
              OmniGroupRow(
                key: ValueKey('kho-ret-item-${l.itemId}'),
                title: l.name,
                subtitle:
                    'đã giao ${InventoryFormat.number(l.qty)} · đã trả '
                    '${InventoryFormat.number(l.returnedQty)}',
                error: _errors['items.$i.qty'],
                chevron: false,
                trailing: InvStepper(
                  value: _items[l.itemId] ?? 0,
                  min: 0,
                  max: l.qty - l.returnedQty,
                  onChanged: _saving
                      ? (_) {}
                      : (v) {
                          setState(() {
                            if (v <= 0) {
                              _items.remove(l.itemId);
                            } else {
                              _items[l.itemId] = v;
                            }
                          });
                          _clear(['items.$i.qty', 'refund']);
                        },
                ),
              ),
            if (d.openUnits.isEmpty && d.openItems.isEmpty)
              const InvMutedRow('Hàng của lần giao này đã trả hết.'),
            if (_errors['unit_ids'] ?? _errors['items'] case final m?)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 4, 14, 10),
                child: Text(
                  m,
                  key: const ValueKey('kho-ret-new-goods-error'),
                  style: OmniType.bodySm.copyWith(
                    color: OmniColors.dangerTextOf(context),
                  ),
                ),
              ),
          ],
        ),
      OmniGroupSection(
        key: const ValueKey('kho-ret-new-money'),
        title: 'Hoàn tiền',
        dividerIndent: 14,
        children: [
          OmniGroupRow(
            key: const ValueKey('kho-ret-new-refund'),
            title: 'Hoàn tiền',
            value: KhoUi.vnd(refund),
            error: over
                ? 'Số tiền hoàn không được vượt ${KhoUi.vnd(cap)} (phần '
                      'khách đã trả cho hàng trả lại).'
                : _errors['refund'],
            onTap: _saving || d == null ? null : () => _pickRefund(refund),
          ),
          if (refund > 0 && accounts.isNotEmpty)
            OmniGroupRow(
              key: const ValueKey('kho-ret-new-account'),
              title: 'Tài khoản hoàn',
              value: _account?.name ?? 'Chọn tài khoản',
              error:
                  _errors['account_id'] ??
                  (_account == null ? 'Chọn tài khoản' : null),
              chevron: accounts.length > 1,
              onTap: _saving || accounts.length < 2 ? null : _pickAccount,
            ),
          OmniGroupRow(
            key: const ValueKey('kho-ret-new-reset'),
            title: 'Đưa ${Vocab.goods} về "Chưa ${Vocab.refurb}"',
            chevron: false,
            trailing: Switch.adaptive(
              key: const ValueKey('kho-ret-new-reset-switch'),
              value: _reset,
              onChanged: _saving ? null : (v) => setState(() => _reset = v),
            ),
          ),
          KhoTextField(
            label: 'Lý do',
            controller: _reason,
            fieldKey: const ValueKey('kho-ret-new-reason'),
            placeholder: 'Không bắt buộc',
            error: _errors['reason'],
            maxLength: 500,
            enabled: !_saving,
          ),
        ],
      ),
      if (cap != null || after != null)
        Text(
          [
            if (cap != null && !over)
              'Tối đa ${KhoUi.vnd(cap)}: phần khách đã trả cho hàng trả lại.',
            if (after != null)
              'Sau khi trả: đơn còn ${KhoUi.vnd(after.left)}, khách đã trả '
                  '${KhoUi.vnd(after.paid)}, hoàn ${KhoUi.vnd(after.refund)}: '
                  '${after.diff > 0
                      ? 'khách còn nợ ${KhoUi.vnd(after.diff)}'
                      : after.diff < 0
                      ? 'vẫn trả thừa ${KhoUi.vnd(-after.diff)}'
                      : 'đơn đã thu đủ'}.',
          ].join(' '),
          key: const ValueKey('kho-ret-new-cap'),
          style: OmniType.caption.copyWith(color: muted),
        ),
    ];

    return Scaffold(
      appBar: const OmniAppBar(
        title: 'Nhận hàng khách trả',
        close: true,
        showAccount: false,
      ),
      body: OmniDockLayer(
        dock: dock,
        body: ListView(
          key: const ValueKey('kho-ret-new-list'),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: EdgeInsets.fromLTRB(
            OmniSpacing.lg,
            OmniSpacing.sm,
            OmniSpacing.lg,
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

/// Chọn lần giao (phiếu XK): 20 lần mới nhất, gõ số phiếu / serial / tên
/// hàng để tìm lần cũ hơn (máy chủ).
class _DeliveryPickSheet extends ConsumerStatefulWidget {
  const _DeliveryPickSheet();

  @override
  ConsumerState<_DeliveryPickSheet> createState() => _DeliveryPickSheetState();
}

class _DeliveryPickSheetState extends ConsumerState<_DeliveryPickSheet> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final res = ref.watch(khoDeliveriesProvider(_q));
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return OmniSheetBody(
      header: const OmniSheetHeader(title: 'Lần giao'),
      children: [
        OmniSearchField(
          fieldKey: const ValueKey('kho-ret-delivery-search'),
          hint: 'Số phiếu xuất, serial hoặc tên hàng',
          dense: true,
          onChanged: (v) => setState(() => _q = v.trim()),
        ),
        const SizedBox(height: OmniGroupSection.sheetGap),
        ...res.when(
          skipLoadingOnReload: true,
          loading: () => const [InvSkeleton(count: 4, height: 56)],
          error: (e, _) => [
            OmniErrorView(
              error: e,
              onRetry: () => ref.invalidate(khoDeliveriesProvider(_q)),
            ),
          ],
          data: (d) => [
            if (d.items.isEmpty)
              const InvMutedRow('Chưa có lần giao nào')
            else
              OmniGroupSection(
                dividerIndent: 14,
                children: [
                  for (final x in d.items)
                    _DeliveryRow(
                      key: ValueKey('kho-ret-delivery-${x.id}'),
                      delivery: x,
                      onTap: () => Navigator.of(context).pop(x),
                    ),
                ],
              ),
            const SizedBox(height: OmniSpacing.sm),
            Text(
              d.total > d.items.length
                  ? 'Còn ${InventoryFormat.number(d.total - d.items.length)} '
                        'lần giao cũ hơn, gõ để tìm.'
                  : 'Chỉ nhận từ đơn đã giao.',
              style: OmniType.caption.copyWith(color: muted),
            ),
          ],
        ),
        const SizedBox(height: OmniSpacing.xs),
      ],
    );
  }
}

class _DeliveryRow extends ConsumerWidget {
  const _DeliveryRow({super.key, required this.delivery, required this.onTap});

  final KhoDelivery delivery;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final d = delivery;
    final order = d.orderId == null
        ? null
        : ref.watch(khoHoldOrderProvider(d.orderId!)).valueOrNull;
    final left =
        d.openUnits.length +
        d.openItems.fold<int>(0, (a, l) => a + l.qty - l.returnedQty);
    return OmniGroupRow(
      title: [d.code, KhoUi.dayMonth(d.date)].join(' · '),
      subtitle: [
        ?order?.code,
        ?order?.customerName,
        if (left == 0) 'đã trả hết',
      ].join(' · '),
      onTap: onTap,
    );
  }
}
