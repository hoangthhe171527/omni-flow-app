import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/error/app_exception.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../application/kho_inbound_providers.dart';
import '../application/kho_providers.dart';
import '../domain/inventory_format.dart';
import '../domain/inventory_models.dart' show MoneyAccount;
import '../domain/kho_models.dart';
import '../routes.dart';
import 'kho_purchase_forms.dart';
import 'widgets/inventory_ui.dart';
import 'widgets/kho_catalog_ui.dart';
import 'widgets/kho_doc_prices_sheet.dart';
import 'widgets/kho_ui.dart';
import 'widgets/kho_void_ui.dart';
import 'widgets/money_keypad_sheet.dart';

/// Mua trong nước (KHO-4, artifact kho-purchases; web `purchases-page.tsx`):
/// phân đoạn Tất cả · Nhà cung cấp · Thu mua của khách; ô tìm mã phiếu,
/// serial, người bán; khối tổng Còn phải trả · Mua trong tháng · Thu mua
/// tháng này (trên MỌI phiếu, `meta.summary`, chỉ `kho.cost`); phiếu chia
/// theo tháng. Chạm mở chi tiết (màn con, giữ tab); khay "Tạo phiếu mua"
/// (`kho.write`).
class KhoPurchasesPage extends ConsumerStatefulWidget {
  const KhoPurchasesPage({super.key});

  @override
  ConsumerState<KhoPurchasesPage> createState() => _KhoPurchasesPageState();
}

class _KhoPurchasesPageState extends ConsumerState<KhoPurchasesPage> {
  int _tab = 0;
  String _q = '';

  static const _sources = [null, 'domestic', 'buyback'];

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(khoInboundPermsProvider);
    if (!perms.read) {
      return const Scaffold(
        appBar: OmniAppBar(title: 'Mua trong nước'),
        body: OmniEmptyState(
          key: ValueKey('kho-pm-denied'),
          icon: LucideIcons.lock,
          tone: OmniEmptyTone.neutral,
          title: 'Chưa có quyền xem Kho',
          message: 'Quản trị cấp quyền ở Cài đặt › Vai trò.',
        ),
      );
    }
    final query = (source: _sources[_tab], q: _q);
    final async = ref.watch(khoPurchasesProvider(query));
    final today = ref.watch(khoTodayProvider);
    final dock = perms.write
        ? OmniBottomDock(
            key: const ValueKey('kho-pm-dock'),
            action: FilledButton(
              key: const ValueKey('kho-pm-new'),
              onPressed: () => openKhoPurchaseForm(context, buyback: _tab == 2),
              child: const Text('Tạo phiếu mua', maxLines: 1),
            ),
          )
        : null;
    return Scaffold(
      appBar: OmniAppBar(
        title: 'Mua trong nước',
        tabs: OmniPageTabs.of(context, InventoryRoutes.khoPurchases),
        bottom: OmniSearchBottom(
          fieldKey: const ValueKey('kho-pm-search'),
          hint: 'Mã phiếu, serial, người bán',
          onChanged: (v) => setState(() => _q = v.trim()),
        ),
      ),
      body: OmniDockLayer(
        dock: dock,
        body: RefreshIndicator(
          onRefresh: () async => ref.invalidate(khoPurchasesProvider(query)),
          child: ListView(
            key: const ValueKey('kho-pm-list'),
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
              OmniSegmented(
                key: const ValueKey('kho-pm-tabs'),
                labels: const ['Tất cả', 'Nhà cung cấp', 'Thu mua của khách'],
                index: _tab,
                onChanged: (i) => setState(() => _tab = i),
              ),
              const SizedBox(height: OmniGroupSection.gap),
              ...async.when(
                loading: () => const [InvSkeleton()],
                error: (e, _) => [
                  OmniEmptyState(
                    key: const ValueKey('kho-pm-error'),
                    compact: true,
                    icon: LucideIcons.circleAlert,
                    tone: OmniEmptyTone.neutral,
                    title: 'Không tải được phiếu mua',
                    message: InvUi.error(e),
                    actionLabel: 'Thử lại',
                    onAction: () => ref.invalidate(khoPurchasesProvider(query)),
                  ),
                ],
                data: (d) => _content(d, perms, today),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _content(
    KhoPurchaseList d,
    KhoInboundPerms perms,
    String today,
  ) {
    final s = d.summary;
    final groups = khoPurchaseMonthGroups(d.items, today);
    return [
      if (perms.cost) ...[
        OmniTotalCard(
          key: const ValueKey('kho-pm-hero'),
          label: 'Còn phải trả',
          trailingLabel: '${s.dueDocs} phiếu',
          amount: KhoUi.vnd(s.due ?? 0),
          stats: [
            OmniTotalStat(
              key: const ValueKey('kho-pm-month'),
              value: KhoUi.vnd(s.monthTotal ?? 0),
              label: 'Mua trong tháng',
            ),
            OmniTotalStat(
              key: const ValueKey('kho-pm-buyback'),
              value: KhoUi.vnd(s.buybackTotal ?? 0),
              label: 'Thu mua tháng này',
            ),
          ],
        ),
        const SizedBox(height: OmniGroupSection.gap),
      ],
      if (d.items.isEmpty)
        OmniEmptyState(
          key: const ValueKey('kho-pm-empty'),
          compact: true,
          icon: LucideIcons.shoppingBag,
          tone: OmniEmptyTone.neutral,
          title: _q.isEmpty ? 'Chưa có phiếu mua' : 'Không có phiếu khớp "$_q"',
          message: _q.isEmpty
              ? 'Mua của nhà cung cấp trong nước hoặc thu mua ${Vocab.goods} cũ của khách '
                    'đều lập ở đây.'
              : null,
        ),
      for (final g in groups) ...[
        OmniGroupSection(
          key: ValueKey('kho-pm-group-${g.label}'),
          title: g.label,
          dividerIndent: 16,
          children: [
            for (final p in g.items)
              KhoPurchaseRow(
                key: ValueKey('kho-pm-${p.id}'),
                purchase: p,
                cost: perms.cost,
                onTap: () => khoPushSub(context, p.id),
              ),
          ],
        ),
        const SizedBox(height: OmniGroupSection.gap),
      ],
      if (d.total > d.items.length)
        Text(
          'Hiện ${d.items.length}/${d.total} phiếu mới nhất. Tìm theo mã '
          'phiếu để thấy phiếu cũ hơn.',
          style: OmniType.caption.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
    ];
  }
}

/// Một phiếu mua trong danh sách: bên bán · tổng phiếu · mã · ngày · còn
/// nợ / số cây; nhãn Chưa trả hết / Đã trả đủ / Đã trả lại đàn / Tiền mặt ≥
/// 5.000.000đ.
class KhoPurchaseRow extends StatelessWidget {
  const KhoPurchaseRow({
    super.key,
    required this.purchase,
    required this.cost,
    this.onTap,
  });

  final KhoPurchase purchase;
  final bool cost;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = purchase;
    final due = p.due;
    final status = p.awaitingPrice
        ? const OmniStatusLabel(label: 'Chờ giá', tone: OmniTone.warning)
        : !cost
        ? null
        : p.cashOver
        ? const OmniStatusLabel(
            label: 'Tiền mặt ≥ 5.000.000đ',
            tone: OmniTone.danger,
          )
        : p.returnedAt != null
        ? OmniStatusLabel(label: 'Đã trả lại ${Vocab.goods}')
        : (due ?? 0) > 0
        ? const OmniStatusLabel(label: 'Chưa trả hết', tone: OmniTone.warning)
        : const OmniStatusLabel(label: 'Đã trả đủ');
    return OmniMoneyRow(
      title: p.sellerName,
      amount: cost && !p.awaitingPrice && p.totals != null
          ? KhoUi.vnd(p.totals!.total)
          : null,
      struck: p.cancelled,
      subtitle: Text(
        [
          p.code,
          KhoUi.dayMonth(p.date),
          if (cost && (due ?? 0) > 0)
            'còn ${KhoUi.vnd(due)}'
          else
            KhoUi.units(p.lines.length),
        ].join(' · '),
        maxLines: 2,
      ),
      subtitleMaxLines: 2,
      status: p.cancelled ? const OmniStatusLabel(label: 'Đã huỷ') : status,
      onTap: onTap,
    );
  }
}

// ============================================================ chi tiết

/// Chi tiết phiếu mua (artifact kho-purchase; web `PurchaseDetail`): Còn nợ
/// · Tổng phiếu · Đã trả (`kho.cost`); thông tin bên bán; hàng + hiện trạng
/// cây (chạm mở cây); khoản đã trả; ⋯ Giấy mua bán (thu mua, `kho.cost`) ·
/// Huỷ phiếu (`kho.close`) / Xin huỷ phiếu (`kho.write`, Bản Chính 5B-2,
/// ghi lý do); khay "Ghi trả tiền · còn nợ"
/// (`kho.cost` + `kho.write` | `finance.expenses`).
class KhoPurchasePage extends ConsumerStatefulWidget {
  const KhoPurchasePage({super.key, required this.purchaseId});

  final String purchaseId;

  @override
  ConsumerState<KhoPurchasePage> createState() => _KhoPurchasePageState();
}

class _KhoPurchasePageState extends ConsumerState<KhoPurchasePage> {
  List<MoneyAccount> _accounts = const [];

  @override
  void initState() {
    super.initState();
    if (ref.read(khoInboundPermsProvider).cost) {
      khoMoneyAccounts(ref).then((a) {
        if (mounted) setState(() => _accounts = a);
      });
    }
  }

  String? _accountName(String? id) =>
      _accounts.where((a) => a.id == id).firstOrNull?.name;

  Future<void> _more(BuildContext anchor, KhoPurchase p) async {
    final perms = ref.read(khoInboundPermsProvider);
    final pick = await showKhoMenu(
      anchor,
      [
        if (p.buyback && perms.cost && !p.awaitingPrice)
          khoMenuEntry('paper', LucideIcons.fileText, 'Giấy mua bán'),
        if ((perms.close || perms.write) && (p.posted || p.awaitingPrice))
          khoMenuEntry(
            'delete',
            LucideIcons.ban,
            perms.close ? 'Huỷ phiếu' : 'Xin huỷ phiếu',
            destructive: true,
            divider: p.buyback && perms.cost && !p.awaitingPrice,
          ),
      ],
      menuKey: const Key('kho-purchase-more-menu'),
      label: 'Thêm thao tác phiếu mua',
    );
    if (!mounted) return;
    switch (pick) {
      case 'paper':
        await khoPushSub(context, 'paper');
      case 'delete':
        await _void(p, perms.close);
    }
  }

  Future<void> _void(KhoPurchase p, bool close) async {
    final names = [
      for (final l in p.lines)
        [l.name, if (l.serial.isNotEmpty) l.serial].join(' · '),
    ].join(', ');
    final text = await showKhoVoidSheet(
      context,
      actions: ref.read(khoVoidActionsProvider),
      close: close,
      id: p.id,
      code: p.code,
      message: [
        'Các ${Vocab.unit} của phiếu rời tồn kho: $names.',
        if (p.orderId != null)
          'Khoản trừ vào đơn hàng cũng bị gỡ khỏi sổ thu của đơn.',
      ].join(' '),
    );
    if (text == null || !mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (close) Navigator.of(context).maybePop();
    showOmniToast(null, text, messenger: messenger);
  }

  Future<void> _pay(KhoPurchase p) async {
    final done = await showKhoPurchasePaySheet(context, purchase: p);
    if (done != null && mounted) {
      InvUi.toast(context, 'Đã ghi trả ${KhoUi.vnd(done)} cho ${p.code}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(khoInboundPermsProvider);
    final async = ref.watch(khoPurchaseProvider(widget.purchaseId));
    final p = async.valueOrNull;
    if (p == null) {
      return Scaffold(
        appBar: const OmniAppBar(title: 'Phiếu mua'),
        body: async.hasError
            ? OmniErrorView(
                error: async.error!,
                onRetry: () =>
                    ref.invalidate(khoPurchaseProvider(widget.purchaseId)),
              )
            : const OmniSkeletonList(count: 4, height: 64),
      );
    }
    final awaiting = p.awaitingPrice;
    // Phiếu chờ giá chưa có tiền: không thẻ Còn nợ, không Ghi trả.
    final t = awaiting ? null : p.totals;
    final due = t?.due ?? 0;
    final canPay = perms.payEdit && p.posted && due > 0;
    final canPrice = awaiting && perms.cost;
    final hasMore =
        (p.buyback && perms.cost && !awaiting) ||
        ((perms.close || perms.write) && (p.posted || awaiting));
    final meta = ref.watch(khoMetaProvider).valueOrNull ?? const KhoMeta();
    final dock = canPrice
        ? OmniBottomDock(
            key: const ValueKey('kho-purchase-dock'),
            action: FilledButton(
              key: const ValueKey('kho-purchase-price'),
              onPressed: () => showKhoDocPricesSheet(
                context,
                id: p.id,
                code: p.code,
                lines: [
                  for (final l in p.lines)
                    (name: l.name, serial: l.serial, qty: 1),
                ],
              ),
              child: const Text('Điền giá nhập', maxLines: 1),
            ),
          )
        : canPay
        ? OmniBottomDock(
            key: const ValueKey('kho-purchase-dock'),
            action: FilledButton(
              key: const ValueKey('kho-purchase-pay'),
              onPressed: () => _pay(p),
              child: Text('Ghi trả tiền · ${KhoUi.vnd(due)}', maxLines: 1),
            ),
          )
        : null;
    final seller = p.seller;
    // Header sạch (duyệt 09/12/2026): ⋮ ở thẻ đầu phiếu.
    final Widget? more = hasMore
        ? Builder(
            builder: (anchor) => IconButton(
              key: const ValueKey('kho-purchase-more'),
              tooltip: 'Thêm',
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints.tightFor(width: 44, height: 44),
              onPressed: () => _more(anchor, p),
              icon: OmniMoreIcon(
                vertical: true,
                size: OmniIconSize.md,
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
          )
        : null;
    final sections = <Widget>[
      if (p.cancelled)
        const OmniBanner(
          key: ValueKey('kho-purchase-cancelled'),
          message: 'Phiếu đã huỷ.',
        ),
      if (awaiting && !p.cancelled)
        OmniBanner(
          key: const ValueKey('kho-purchase-awaiting'),
          tone: OmniBannerTone.warning,
          title: 'Chưa có giá nhập',
          message:
              'Các ${Vocab.unit} đã vào tồn nhưng chưa bán được, chưa ghi '
              'tiền được tới khi kế toán điền giá.',
        ),
      if (p.returnedAt case final d?)
        OmniBanner(
          key: const ValueKey('kho-purchase-returned'),
          message:
              'Thu cũ đổi mới: đơn đã huỷ, đã trả lại ${Vocab.goods} cho khách ngày '
              '${InventoryFormat.dmy(d)}.',
        ),
      if (t == null && more != null)
        Align(alignment: AlignmentDirectional.centerEnd, child: more),
      if (t != null)
        OmniTotalCard(
          key: const ValueKey('kho-purchase-hero'),
          more: more,
          label: 'Còn nợ',
          trailingLabel: InventoryFormat.dmy(p.date),
          amount: KhoUi.vnd(due),
          stats: [
            OmniTotalStat(value: KhoUi.vnd(t.total), label: 'Tổng phiếu'),
            OmniTotalStat(value: KhoUi.vnd(t.paid), label: 'Đã trả'),
          ],
        ),
      OmniGroupSection(
        key: const ValueKey('kho-purchase-info'),
        children: [
          OmniGroupRow(
            title: 'Ngày',
            value: InventoryFormat.dmy(p.date),
            chevron: false,
          ),
          OmniGroupRow(
            title: p.buyback ? 'Người bán' : 'Nhà cung cấp',
            value: p.sellerName,
            chevron: false,
          ),
          if (p.buyback && seller != null) ...[
            if (seller.phone.isNotEmpty)
              OmniGroupRow(
                title: 'Điện thoại',
                value: seller.phone,
                chevron: false,
              ),
            if (seller.idLine.isNotEmpty)
              OmniGroupRow(
                title: 'CCCD',
                subtitle: seller.idLine,
                chevron: false,
              ),
            if (seller.addr.isNotEmpty)
              OmniGroupRow(
                title: 'Địa chỉ',
                subtitle: seller.addr,
                chevron: false,
              ),
          ],
          if (p.invoiceNo case final no?)
            OmniGroupRow(
              title: 'Số hoá đơn mua vào',
              value: no,
              chevron: false,
            ),
          if (perms.cost && (p.fee ?? 0) > 0)
            OmniGroupRow(
              title: 'Phí vận chuyển, bốc xếp',
              value: KhoUi.vnd(p.fee),
              chevron: false,
            ),
          if (p.note case final n?)
            OmniGroupRow(title: 'Ghi chú', subtitle: n, chevron: false),
        ],
      ),
      OmniGroupSection(
        key: const ValueKey('kho-purchase-lines'),
        title: 'Hàng',
        dividerIndent: 16,
        children: [
          for (final (i, l) in p.lines.indexed)
            OmniMoneyRow(
              key: ValueKey('kho-purchase-line-$i'),
              title: l.name,
              amount: perms.cost && !awaiting && l.price != null
                  ? KhoUi.vnd(l.price)
                  : null,
              subtitle: Text(
                [
                  if (l.serial.isEmpty) 'Chưa có serial' else l.serial,
                  if (perms.cost && !awaiting && l.cost != null)
                    'vốn ${KhoUi.vnd(l.cost)}',
                ].join(' · '),
                maxLines: 2,
              ),
              subtitleMaxLines: 2,
              status: awaiting
                  ? const OmniStatusLabel(
                      label: 'Chờ giá',
                      tone: OmniTone.warning,
                    )
                  : l.sale == null
                  ? null
                  : OmniStatusLabel(label: KhoSale.parse(l.sale).label),
              onTap: l.unitId == null
                  ? null
                  : () => GoRouter.maybeOf(context)?.pushNamed(
                      InventoryRoutes.khoUnit,
                      pathParameters: {'unitId': l.unitId!},
                    ),
            ),
        ],
      ),
      if (perms.cost && !awaiting && (p.pays?.isNotEmpty ?? false))
        OmniGroupSection(
          key: const ValueKey('kho-purchase-pays'),
          title: 'Đã trả',
          children: [
            for (final x in p.pays!)
              OmniMoneyRow(
                title: '${KhoUi.dayMonth(x.date)} · ${x.methodLabel}',
                amount: KhoUi.vnd(x.amount),
                subtitle: _accountName(x.accountId) == null
                    ? null
                    : Text(_accountName(x.accountId)!),
              ),
          ],
        ),
      if (perms.cost && p.cashOver)
        const OmniBanner(
          key: ValueKey('kho-purchase-cash'),
          tone: OmniBannerTone.warning,
          icon: LucideIcons.triangleAlert,
          message:
              'Trả tiền mặt từ 5.000.000đ trở lên thì khoản mua này không '
              'được tính vào chi phí được trừ khi tính thuế. Nên chuyển khoản.',
        ),
      if (p.posted &&
          khoMonthLocked(p.date, meta.lockedThrough) &&
          (perms.close || canPay))
        OmniBanner(
          key: const ValueKey('kho-purchase-locked'),
          tone: OmniBannerTone.warning,
          icon: LucideIcons.lock,
          message: khoPeriodLockedText(meta.lockedThrough!),
        ),
    ];
    return Scaffold(
      appBar: OmniAppBar(
        title: p.code,
        subtitle: '${p.buyback ? 'Thu mua' : 'Nhà cung cấp'} · ${p.sellerName}',
      ),
      body: OmniDockLayer(
        dock: dock,
        body: RefreshIndicator(
          onRefresh: () async =>
              ref.invalidate(khoPurchaseProvider(widget.purchaseId)),
          child: ListView(
            key: const ValueKey('kho-purchase-list'),
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(
              OmniSpacing.lg,
              OmniSpacing.xs,
              OmniSpacing.lg,
              dock == null
                  ? OmniFabLayer.listBottom(context, hasFab: false)
                  : OmniDockLayer.listBottom(context),
            ),
            children: [
              for (var i = 0; i < sections.length; i++) ...[
                if (i > 0) const SizedBox(height: OmniGroupSection.gap),
                sections[i],
              ],
            ],
          ),
        ),
      ),
    );
  }
}

// ============================================================ ghi trả

/// Ghi trả tiền phiếu mua (artifact kho-purchase-pay; web
/// `PurchasePayPanel`; `POST /kho/purchases/{id}/pays`, `idempotency`): số
/// tiền (mặc định còn nợ, ≤ còn nợ) · Chuyển khoản / Tiền mặt · tài khoản
/// trả (bắt buộc khi công ty có tài khoản) · ngày trả (không sau hôm nay,
/// tháng chưa khoá sổ). Thu mua trả tiền mặt ≥ 5.000.000đ → cảnh báo thuế.
/// Trả số tiền đã ghi.
Future<int?> showKhoPurchasePaySheet(
  BuildContext context, {
  required KhoPurchase purchase,
}) => showOmniSheet<int>(
  context: context,
  builder: (_) => KhoPurchasePaySheet(purchase: purchase),
);

class KhoPurchasePaySheet extends ConsumerStatefulWidget {
  const KhoPurchasePaySheet({super.key, required this.purchase});

  final KhoPurchase purchase;

  @override
  ConsumerState<KhoPurchasePaySheet> createState() =>
      _KhoPurchasePaySheetState();
}

class _KhoPurchasePaySheetState extends ConsumerState<KhoPurchasePaySheet> {
  late int _amount = widget.purchase.due ?? 0;
  String _method = 'bank';
  List<MoneyAccount>? _accounts;
  MoneyAccount? _account;
  late DateTime _today;
  late DateTime _date;
  bool _busy = false;
  bool _tried = false;
  Map<String, String> _errors = const {};
  String? _error;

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

  int get _due => widget.purchase.due ?? 0;

  String get _ymd => InventoryFormat.isoDay(_date);

  bool get _needAccount => (_accounts?.isNotEmpty ?? false) && _account == null;

  Future<void> _pickAmount() async {
    final v = await showMoneyKeypad(
      context: context,
      title: 'Số tiền',
      subtitle: 'Không quá ${KhoUi.vnd(_due)}',
      initial: _amount,
    );
    if (v == null || !mounted) return;
    setState(() {
      _amount = v;
      _errors = {..._errors}..remove('amount');
    });
  }

  Future<void> _pickAccount() async {
    final list = _accounts ?? const <MoneyAccount>[];
    if (list.isEmpty) return;
    final r = await showInvOptions<String>(
      context: context,
      title: 'Tài khoản trả',
      options: [for (final a in list) (a.id, a.name)],
      selected: _account?.id,
    );
    final id = r?.value;
    if (id == null || !mounted) return;
    setState(() {
      _account = list.firstWhere((a) => a.id == id);
      _errors = {..._errors}..remove('account_id');
    });
  }

  Future<void> _pickDate() async {
    final d = await pickOmniDate(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: _today,
      helpText: 'Ngày trả',
    );
    if (d == null || !mounted) return;
    setState(() {
      _date = DateTime(d.year, d.month, d.day);
      _errors = {..._errors}..remove('date');
    });
  }

  Future<void> _submit(String? lockedError) async {
    setState(() => _tried = true);
    if (_busy ||
        _amount < 1 ||
        _amount > _due ||
        _needAccount ||
        lockedError != null) {
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _errors = const {};
    });
    try {
      await ref
          .read(khoInboundActionsProvider)
          .payPurchase(
            widget.purchase.id,
            amount: _amount,
            method: _method,
            date: _ymd,
            accountId: _account?.id,
          );
      if (mounted) Navigator.of(context).pop(_amount);
    } on ValidationException catch (e) {
      if (!mounted) return;
      final f = {
        for (final MapEntry(:key, :value) in khoFieldErrors(e).entries)
          (key == 'pays' ? 'amount' : key): value,
      };
      setState(() {
        _busy = false;
        _errors = f;
        _error = f.isEmpty
            ? e.message
            : f.entries
                  .where(
                    (x) =>
                        !const {'amount', 'date', 'account_id'}.contains(x.key),
                  )
                  .firstOrNull
                  ?.value;
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = InvUi.error(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.purchase;
    final locked = ref.watch(khoMetaProvider).valueOrNull?.lockedThrough;
    final lockedError = khoMonthLocked(_ymd, locked)
        ? khoPeriodLockedText(locked!)
        : null;
    final over = _amount > _due;
    final cash = khoCashOver(
      buyback: p.buyback,
      method: _method,
      amount: _amount,
    );
    final ok =
        !_busy &&
        _accounts != null &&
        _amount >= 1 &&
        !over &&
        !_needAccount &&
        lockedError == null;
    final scheme = Theme.of(context).colorScheme;
    return OmniSheetBody(
      header: OmniSheetHeader(
        title: 'Ghi trả tiền',
        subtitle: '${p.code} · còn nợ ${KhoUi.vnd(_due)}',
      ),
      footer: FilledButton(
        key: const ValueKey('kho-pay-save'),
        onPressed: ok ? () => _submit(lockedError) : null,
        child: Text(
          _busy ? 'Đang ghi…' : 'Ghi trả ${KhoUi.vnd(_amount)}',
          maxLines: 1,
        ),
      ),
      children: [
        OmniGroupSection(
          children: [
            OmniGroupRow(
              key: const ValueKey('kho-pay-amount'),
              title: 'Số tiền',
              subtitle: 'Không quá ${KhoUi.vnd(_due)}',
              value: KhoUi.vnd(_amount),
              error:
                  _errors['amount'] ??
                  (over
                      ? 'Không quá số còn phải trả ${KhoUi.vnd(_due)}.'
                      : null),
              onTap: _busy ? null : _pickAmount,
            ),
          ],
        ),
        OmniSegmented(
          key: const ValueKey('kho-pay-method'),
          labels: const ['Chuyển khoản', 'Tiền mặt'],
          index: _method == 'cash' ? 1 : 0,
          onChanged: _busy
              ? (_) {}
              : (i) => setState(() => _method = i == 1 ? 'cash' : 'bank'),
        ),
        OmniGroupSection(
          children: [
            if (_accounts?.isNotEmpty ?? false)
              OmniGroupRow(
                key: const ValueKey('kho-pay-account'),
                title: 'Tài khoản trả',
                value: _account?.name ?? 'Chọn tài khoản',
                error:
                    _errors['account_id'] ??
                    (_tried && _needAccount ? 'Chọn tài khoản' : null),
                onTap: _busy ? null : _pickAccount,
              ),
            OmniGroupRow(
              key: const ValueKey('kho-pay-date'),
              title: 'Ngày trả',
              value: _date == _today
                  ? 'Hôm nay, ${KhoUi.dayMonth(_ymd)}'
                  : InventoryFormat.dmy(_ymd),
              error: _errors['date'] ?? lockedError,
              onTap: _busy ? null : _pickDate,
            ),
          ],
        ),
        if (cash)
          const OmniBanner(
            key: ValueKey('kho-pay-cash'),
            tone: OmniBannerTone.danger,
            icon: LucideIcons.triangleAlert,
            message:
                'Tiền mặt từ 5.000.000đ: không được tính vào chi phí được '
                'trừ. Nên chuyển khoản.',
          ),
        if (_error case final e?)
          Text(
            e,
            key: const ValueKey('kho-pay-error'),
            style: OmniType.bodySm.copyWith(
              color: OmniColors.dangerTextOf(context),
            ),
          ),
        if (_accounts == null)
          Text(
            'Đang tải tài khoản…',
            style: OmniType.caption.copyWith(color: scheme.onSurfaceVariant),
          ),
      ],
    );
  }
}
