part of 'suppliers_page.dart';

/// Hồ sơ nhà cung cấp (artifact nk-supplier · nk-supplier-del, duyệt
/// 07/12/2026; web `SupplierCard` + `SupplierLots`): thẻ tổng (còn phải trả,
/// tổng giá nhập, tỉ lệ tạm tính, lô đang về — tiền chỉ khi `kho.cost`),
/// Thông tin (quốc gia · tiền mua, điều kiện giao, liên hệ, điện thoại, FAX,
/// email, địa chỉ, tài khoản nhận tiền, ghi chú), tỉ lệ chốt các lô đã về,
/// các lô (trạng thái, số cây, ¥, cần trả, tỉ lệ; chạm mở lô) + "Tạo đơn mua
/// từ …" (`kho.write`, NCC nhập khẩu đang giao dịch). ⋯: Sửa · Lịch sử (quyền
/// nhật ký) · Ngừng giao dịch (hỏi lại) / Giao dịch lại · Xoá (`kho.settings`,
/// chỉ khi NCC chưa có lô; API vẫn chặn → hộp "Không xoá được" + Ngừng).
class SupplierDetailPage extends ConsumerStatefulWidget {
  const SupplierDetailPage({
    super.key,
    required this.supplierId,
    this.onOpenLot,
    this.startNewLot = false,
  });

  final String supplierId;

  /// Mở lô; null = lô Kho (`kho.lot`).
  final KhoSupplierOpenLot? onOpenLot;

  /// Vừa "Lưu và tạo đơn mua" ở danh sách (`?newLot=1`): mở ngay form lô.
  final bool startNewLot;

  @override
  ConsumerState<SupplierDetailPage> createState() => _SupplierDetailPageState();
}

class _SupplierDetailPageState extends ConsumerState<SupplierDetailPage> {
  bool _busy = false;

  String get _id => widget.supplierId;

  @override
  void initState() {
    super.initState();
    if (widget.startNewLot) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _newLot();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(khoSupplierPermsProvider);
    final async = ref.watch(khoSupplierProvider(_id));
    final s = async.valueOrNull;
    final lotsAsync = ref.watch(khoSupplierLotsProvider(_id));
    final lots = lotsAsync.valueOrNull;
    final items = s == null || !perms.read
        ? const <(String, IconData, String, bool)>[]
        : _moreItems(s, perms, lots);
    // Header sạch (duyệt 09/12/2026): ⋮ ở thẻ đầu nhà cung cấp.
    final Widget? more = s != null && items.isNotEmpty
        ? IconButton(
            key: const ValueKey('kho-sup-more'),
            tooltip: 'Thêm thao tác',
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 44, height: 44),
            onPressed: _busy ? null : () => _more(s, perms, lots),
            icon: OmniMoreIcon(
              vertical: true,
              size: OmniIconSize.md,
              color: Theme.of(context).colorScheme.onSurface,
            ),
          )
        : null;
    return Scaffold(
      appBar: OmniAppBar(
        title: s == null
            ? 'Nhà cung cấp'
            : (s.name.trim().isEmpty ? s.code : s.name),
        subtitle: s == null
            ? null
            : [
                s.code,
                khoSupplierTypeLine(s),
                if (s.off) 'Ngừng giao dịch',
              ].where((x) => x.isNotEmpty).join(' · '),
        showAccount: false,
        fallbackBack: () => _goParent(context),
      ),
      body: !perms.read
          ? const OmniEmptyState(
              icon: LucideIcons.lock,
              title: 'Chưa có quyền xem nhà cung cấp',
              message: 'Quản trị cấp quyền ở Cài đặt › Vai trò.',
            )
          : s == null
          ? OmniAsyncView<KhoSupplier>(
              value: async,
              onRetry: () => ref.invalidate(khoSupplierProvider(_id)),
              loading: const OmniSkeletonList(count: 5, height: 56),
              data: (_) => const SizedBox.shrink(),
            )
          : RefreshIndicator(
              onRefresh: () async {
                ref
                  ..invalidate(khoSupplierLotsProvider(_id))
                  ..invalidate(khoSupplierProvider(_id));
                await ref.read(khoSupplierProvider(_id).future);
              },
              child: ListView(
                key: const ValueKey('kho-sup-detail'),
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.fromLTRB(
                  16,
                  4,
                  16,
                  ShellBarInset.coveredBottom(context) + 24,
                ),
                children: _body(context, s, perms, lotsAsync, more),
              ),
            ),
    );
  }

  List<Widget> _body(
    BuildContext context,
    KhoSupplier s,
    KhoSupplierPerms perms,
    AsyncValue<List<KhoLot>> lotsAsync,
    Widget? more,
  ) {
    final lots = lotsAsync.valueOrNull ?? const <KhoLot>[];
    final st = KhoSupStat.of(lots);
    final closed = khoClosedRateLots(lots);
    final canLot = perms.write && !s.off && s.type == 'import';
    String? has(String? v) => (v ?? '').trim().isEmpty ? null : v!.trim();
    final info = <Widget>[
      OmniGroupRow(
        key: const ValueKey('kho-sup-country'),
        title: 'Quốc gia · tiền mua',
        value: '${has(s.country) ?? '—'} · ${s.currency}',
        chevron: false,
      ),
      if (!perms.cost && s.rate0 != null)
        OmniGroupRow(
          title: 'Tỉ lệ tạm tính',
          value:
              '${KhoUi.rate(s.rate0)} '
              '${FxMoney.rateUnitD(FxMoney.lotCode(s.currency))}',
          chevron: false,
        ),
      if (has(s.inco0) != null || has(s.iplace0) != null)
        OmniGroupRow(
          key: const ValueKey('kho-sup-inco'),
          title: 'Điều kiện giao',
          value: [?has(s.inco0), ?has(s.iplace0)].join(' · '),
          chevron: false,
        ),
      if (has(s.contact) case final v?)
        OmniGroupRow(title: 'Người liên hệ', value: v, chevron: false),
      if (has(s.phone) case final v?)
        OmniGroupRow(
          key: const ValueKey('kho-sup-phone'),
          title: 'Điện thoại',
          value: v,
          chevron: false,
          onTap: () => _copy(v, 'Đã chép số điện thoại.'),
        ),
      if (has(s.fax) case final v?)
        OmniGroupRow(title: 'FAX', value: v, chevron: false),
      if (has(s.email) case final v?)
        OmniGroupRow(
          title: 'Email',
          value: v,
          chevron: false,
          onTap: () => _copy(v, 'Đã chép email.'),
        ),
      if (has(s.address) case final v?)
        OmniGroupRow(title: 'Địa chỉ', subtitle: v, chevron: false),
      if (s.accounts.isNotEmpty)
        OmniGroupRow(
          key: const ValueKey('kho-sup-accts'),
          title: 'Tài khoản nhận tiền',
          value: '${s.accounts.length} tài khoản',
          onTap: () => _accounts(s),
        ),
      if (has(s.note) case final v?)
        OmniGroupRow(title: 'Ghi chú', subtitle: v, chevron: false),
    ];
    return [
      if (lotsAsync.hasValue)
        _hero(s, st, perms, more)
      else
        const InvSkeleton(count: 1, height: 120),
      const SizedBox(height: OmniGroupSection.gap),
      OmniGroupSection(
        key: const ValueKey('kho-sup-info'),
        title: 'Thông tin',
        // Thẻ đầu chưa có (đang tải lô) thì ⋮ ở đầu khối Thông tin.
        trailingTitle: lotsAsync.hasValue ? null : more,
        dividerIndent: 14,
        children: info,
      ),
      if (closed.isNotEmpty) ...[
        const SizedBox(height: OmniGroupSection.gap),
        OmniGroupSection(
          key: const ValueKey('kho-sup-rates'),
          title: 'Tỉ lệ chốt các lô đã về',
          dividerIndent: 14,
          footer: 'Dùng để gợi ý tỉ lệ tạm cho lô mới thay vì mặc định 200.',
          children: [
            OmniGroupRow(
              key: const ValueKey('kho-sup-rates-row'),
              title: [
                for (final l in closed.take(3)) KhoUi.rate(l.closedRate),
              ].join(' · '),
              value: '${closed.length} lô',
              onTap: () => _rates(s, closed),
            ),
          ],
        ),
      ],
      const SizedBox(height: OmniGroupSection.gap),
      OmniGroupSection(
        key: const ValueKey('kho-sup-lots'),
        title: 'Các lô · ${InventoryFormat.number(st.lots)}',
        dividerIndent: 16,
        children: [
          if (lotsAsync.hasError)
            OmniGroupRow(
              title: 'Không tải được lô',
              subtitle: 'Chạm để thử lại',
              onTap: () => ref.invalidate(khoSupplierLotsProvider(_id)),
            )
          else if (!lotsAsync.hasValue)
            const OmniGroupRow(title: 'Đang tải…', chevron: false)
          else if (lots.isEmpty)
            const OmniGroupRow(
              title: 'Chưa có lô nào của nhà cung cấp này.',
              chevron: false,
            )
          else
            for (final l in lots)
              _LotRow(
                key: ValueKey('kho-sup-lot-${l.id}'),
                lot: l,
                cost: perms.cost,
                onTap: () => _openLot(l),
              ),
          // Tên NCC dài: dòng riêng (xuống dòng được) thay vì chữ cạnh đầu
          // nhóm.
          if (canLot)
            OmniGroupRow.add(
              key: const ValueKey('kho-sup-new-lot'),
              title: 'Tạo đơn mua từ ${s.name}',
              onTap: () {
                if (!_busy) _newLot();
              },
            ),
        ],
      ),
    ];
  }

  Widget _hero(
    KhoSupplier s,
    KhoSupStat st,
    KhoSupplierPerms perms,
    Widget? more,
  ) {
    final lotsText =
        '${InventoryFormat.number(st.lots)} lô · ${KhoUi.units(st.units)}';
    final transit = OmniTotalStat(
      key: const ValueKey('kho-sup-d-transit'),
      value: '${InventoryFormat.number(st.transit)} lô',
      label: 'Đang về',
    );
    if (!perms.cost) {
      return OmniTotalCard(
        key: const ValueKey('kho-sup-d-total'),
        more: more,
        label: 'Các lô',
        trailingLabel: KhoUi.units(st.units),
        amount: '${InventoryFormat.number(st.lots)} lô',
        stats: [
          transit,
          OmniTotalStat(
            value: '${InventoryFormat.number(st.ordered)} lô',
            label: 'Đã chốt đơn',
          ),
        ],
      );
    }
    final String amount;
    if (st.due > 0) {
      amount = KhoUi.fxTotals(st.dueFx);
    } else if (st.prepaid > 0) {
      amount = 'Trả trước ${KhoUi.fxTotals(st.prepaidFx)}';
    } else {
      amount = st.lots == 0
          ? KhoUi.fx(0, FxMoney.lotCode(s.currency))
          : 'Đã trả đủ';
    }
    return OmniTotalCard(
      key: const ValueKey('kho-sup-d-total'),
      more: more,
      label: 'Còn phải trả',
      trailingLabel: lotsText,
      amount: amount,
      stats: [
        OmniTotalStat(
          key: const ValueKey('kho-sup-d-yen'),
          value: st.lots == 0
              ? KhoUi.fx(st.yen, FxMoney.lotCode(s.currency))
              : KhoUi.fxTotals(st.yenFx),
          label: 'Tổng giá nhập',
        ),
        OmniTotalStat(
          key: const ValueKey('kho-sup-d-rate'),
          value: s.rate0 == null ? '—' : KhoUi.rate(s.rate0),
          label: 'Tỉ lệ tạm tính',
        ),
        transit,
        if (st.due > 0 && st.prepaid > 0)
          OmniTotalStat(
            value: KhoUi.fxTotals(st.prepaidFx),
            label: 'Trả trước',
          ),
      ],
    );
  }

  Future<void> _copy(String text, String done) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) showOmniToast(context, done);
  }

  Future<void> _accounts(KhoSupplier s) => showOmniSheet<void>(
    context: context,
    builder: (sheet) => OmniSheetBody(
      header: const OmniSheetHeader(title: 'Tài khoản nhận tiền'),
      children: [
        OmniGroupSection(
          key: const ValueKey('kho-sup-accts-sheet'),
          dividerIndent: 14,
          children: [
            for (final a in s.accounts)
              OmniGroupRow(
                title: a.no,
                subtitle: [
                  a.kind == 'personal'
                      ? 'Tài khoản cá nhân'
                      : 'Tài khoản công ty',
                  ?a.bank,
                  ?a.owner,
                  if (a.swift case final w? when w.isNotEmpty) 'SWIFT $w',
                ].join(' · '),
                trailing: Text(
                  'Chép',
                  style: OmniType.body.copyWith(
                    color: Theme.of(sheet).colorScheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                onTap: () => _copy(a.no, 'Đã chép số tài khoản.'),
              ),
          ],
        ),
      ],
    ),
  );

  Future<void> _rates(KhoSupplier s, List<KhoLot> closed) =>
      showOmniSheet<void>(
        context: context,
        builder: (sheet) => OmniSheetBody(
          header: OmniSheetHeader(
            title: 'Tỉ lệ chốt các lô đã về',
            subtitle: s.name,
          ),
          children: [
            OmniGroupSection(
              dividerIndent: 14,
              children: [
                for (final l in closed)
                  OmniGroupRow(
                    title: l.code,
                    value:
                        '${KhoUi.rate(l.closedRate)} '
                        '${FxMoney.rateUnitD(l.fxCurrency)}',
                    chevron: false,
                  ),
              ],
            ),
          ],
        ),
      );

  /// Cho extension ở file part gọi setState (thành viên @protected của State).
  void _setState(VoidCallback fn) => setState(fn);
}

/// Một lô của NCC (web `SupplierLots`): mã, cần trả (¥); dòng dưới "Đang về
/// · 30 cây · 4.800.000 ¥"; nhãn tỉ lệ "210,00 tạm" / "209,80 chốt".
class _LotRow extends StatelessWidget {
  const _LotRow({
    super.key,
    required this.lot,
    required this.cost,
    required this.onTap,
  });

  final KhoLot lot;
  final bool cost;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l = lot;
    final due = cost ? l.totals.dueYen ?? 0 : null;
    final rate = cost ? khoLotRate(l) : null;
    final fin = l.closed && l.closedRate != null;
    return OmniMoneyRow(
      title: l.code,
      amount: KhoUi.due(due, l.fxCurrency),
      amountColor: KhoUi.dueColor(context, due),
      subtitle: Text(
        [
          khoLotStatusLabel(l),
          KhoUi.units(l.totals.units),
          if (cost) KhoUi.fx(khoLotYen(l), l.fxCurrency),
        ].join(' · '),
        maxLines: 2,
        style: TextStyle(fontFeatures: OmniType.tabular),
      ),
      subtitleMaxLines: 2,
      status: rate == null
          ? null
          : OmniStatusLabel(
              label: '${KhoUi.rate(rate)} ${fin ? 'chốt' : 'tạm'}',
              tone: fin ? OmniTone.success : OmniTone.neutral,
            ),
      onTap: onTap,
    );
  }
}

/// Lịch sử sửa của NCC (artifact nk-history phần NCC; web `SupplierHistory`):
/// "Sửa `trường`" từ nhật ký hệ thống (`target_type=kho_supplier`), mới nhất
/// trước — chỉ người xem được nhật ký mới có lối vào.
class SupplierHistoryPage extends ConsumerWidget {
  const SupplierHistoryPage({super.key, required this.supplier});

  final KhoSupplier supplier;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rows = ref.watch(khoSupplierAuditProvider(supplier.id));
    final n = rows.valueOrNull?.length;
    return Scaffold(
      appBar: OmniAppBar(
        title: 'Lịch sử',
        showAccount: false,
        subtitle: [
          supplier.name,
          if (n != null && n > 0) '$n thao tác gần nhất',
        ].join(' · '),
      ),
      body: OmniAsyncView<List<KhoAuditEntry>>(
        value: rows,
        onRetry: () => ref.invalidate(khoSupplierAuditProvider(supplier.id)),
        loading: const OmniSkeletonList(count: 6, height: 56),
        data: (list) => list.isEmpty
            ? const OmniEmptyState(
                icon: LucideIcons.history,
                title: 'Chưa có lần sửa nào.',
              )
            : ListView(
                padding: EdgeInsets.fromLTRB(
                  16,
                  4,
                  16,
                  ShellBarInset.coveredBottom(context) + 24,
                ),
                children: [
                  OmniGroupSection(
                    key: const ValueKey('kho-sup-history'),
                    dividerIndent: 14,
                    children: [
                      for (final r in list)
                        OmniGroupRow(
                          key: ValueKey('kho-sup-history-${r.id}'),
                          title: khoSupplierAuditText(
                            r,
                            currency: supplier.currency,
                          ),
                          chevron: false,
                          trailing: Text(
                            _when(r.at),
                            style: OmniType.caption.copyWith(
                              color: Theme.of(
                                context,
                              ).colorScheme.onSurfaceVariant,
                              fontFeatures: OmniType.tabular,
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
      ),
    );
  }

  /// `06/12 14:20` giờ Việt Nam.
  static String _when(String iso) {
    final d = DateTime.tryParse(iso);
    if (d == null) return iso;
    final v = VnTime.of(d);
    String two(int x) => x.toString().padLeft(2, '0');
    return '${two(v.day)}/${two(v.month)} ${two(v.hour)}:${two(v.minute)}';
  }
}
