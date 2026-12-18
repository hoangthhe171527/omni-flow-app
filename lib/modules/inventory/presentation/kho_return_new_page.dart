part of 'kho_returns_page.dart';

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

  /// Bản Chính 5B-2: cây trả về KHÔNG cần tân trang lại (mặc định mọi cây
  /// được chọn đều cần — `refurb_unit_ids`).
  final _noRefurb = <String>{};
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
      if (d != null && d.openUnits.any((l) => _units.contains(l.unitId)))
        OmniGroupSection(
          key: const ValueKey('kho-ret-new-refurb'),
          title: 'Cần ${Vocab.refurb} lại',
          dividerIndent: 14,
          children: [
            for (final l in d.openUnits)
              if (_units.contains(l.unitId))
                OmniGroupRow(
                  key: ValueKey('kho-ret-refurb-${l.unitId}'),
                  title: l.name.isEmpty ? Vocab.unitNounCap : l.name,
                  subtitle: l.serial.isEmpty ? null : l.serial,
                  chevron: false,
                  trailing: Switch.adaptive(
                    key: ValueKey('kho-ret-refurb-switch-${l.unitId}'),
                    value: !_noRefurb.contains(l.unitId),
                    onChanged: _saving
                        ? null
                        : (v) => setState(() {
                            if (v) {
                              _noRefurb.remove(l.unitId);
                            } else {
                              _noRefurb.add(l.unitId);
                            }
                          }),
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

  /// Cho extension ở file part gọi setState (thành viên @protected của State).
  void _setState(VoidCallback fn) => setState(fn);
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
