import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../inventory/inventory.dart' show KhoFileRow, openKhoFile;
import '../application/nk_actions.dart';
import '../application/nk_providers.dart';
import '../domain/nk_format.dart';
import '../domain/nk_forwarders.dart';
import '../domain/nk_models.dart';
import '../domain/nk_pay.dart' show nkMonthOf;
import '../routes.dart';
import 'bill_pages.dart';
import 'forwarder_form_page.dart';
import 'quote_form_page.dart';
import 'widgets/nk_contact.dart';
import 'widgets/nk_fields.dart';
import 'widgets/nk_nav.dart';

/// Phân đoạn của hồ sơ đại lý.
enum NkFwdTab { info, quotes, bills, lots }

/// Hồ sơ đại lý hải quan (artifact nk-fwd-info · nk-fwd-quotes ·
/// nk-fwd-detail, duyệt 07/12/2026; web `ForwarderDetail`, `ForwarderQuotes`,
/// `ForwarderBills`, `ForwarderLots`): đầu "tên · Đang dùng · cảng", Sửa
/// (`nk.write`); Gọi · Zalo · Email một chạm; phân đoạn Thông tin · Báo giá ·
/// Bảng kê (`kho.cost`) · Lô.
/// - Thông tin: MST, người liên hệ, điện thoại, email, cảng, địa chỉ, tài
///   khoản, dịch vụ, số nhân sự, ghi chú; nhân sự làm việc (gọi / Zalo);
///   nghiệp vụ; các lô gần nhất.
/// - Báo giá: Đang áp dụng / Hết hiệu lực, dòng phí, tệp; ••• Sửa / Xoá;
///   nút + Thêm báo giá.
/// - Bảng kê: còn nợ, "Chờ báo phí: lô…", Còn nợ / Đã trả; chạm bảng kê →
///   Ghi đã trả · Xoá (chưa trả) hoặc Sửa thanh toán · Bỏ ghi trả (đã trả);
///   tháng khoá sổ chặn; nút + Nhập bảng kê phí.
/// - Lô: tình trạng, cảng, container, chi phí logistics, TB một lô; chạm mở
///   Chi tiết lô ngay dưới hồ sơ (giữ tab).
class NkForwarderPage extends ConsumerStatefulWidget {
  const NkForwarderPage({
    super.key,
    required this.forwarderId,
    this.tab = NkFwdTab.info,
  });

  final String forwarderId;
  final NkFwdTab tab;

  @override
  ConsumerState<NkForwarderPage> createState() => _NkForwarderPageState();
}

class _NkForwarderPageState extends ConsumerState<NkForwarderPage> {
  late NkFwdTab _tab = widget.tab;
  bool _busy = false;

  Future<void> _edit(NkForwarder f) async {
    final r = await openNkForwarderForm(context, forwarder: f);
    if (r != null && r.deleted && mounted) {
      if (!await Navigator.of(context).maybePop() && mounted) {
        GoRouter.maybeOf(context)?.go(ImportRoutes.forwardersPath);
      }
    }
  }

  Future<void> _run(Future<void> Function(NkActions a) run) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await run(ref.read(nkActionsProvider));
    } on Object catch (e) {
      if (mounted) showOmniToast(context, nkErrorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ---------------- báo giá ----------------

  Future<void> _quoteMore(NkForwarder f, int index) async {
    final q = f.quotes[index];
    final pick = await showOmniSheet<String>(
      context: context,
      builder: (sheet) => OmniSheetBody(
        header: OmniSheetHeader(title: q.label),
        children: [
          OmniGroupSection(
            children: [
              OmniGroupRow(
                key: const ValueKey('nk-quote-more-edit'),
                icon: LucideIcons.pencil,
                title: 'Sửa báo giá',
                onTap: () => Navigator.of(sheet).pop('edit'),
              ),
              OmniGroupRow(
                key: const ValueKey('nk-quote-more-delete'),
                icon: LucideIcons.trash2,
                title: 'Xoá báo giá',
                destructive: true,
                chevron: false,
                onTap: () => Navigator.of(sheet).pop('delete'),
              ),
            ],
          ),
        ],
      ),
    );
    if (!mounted) return;
    switch (pick) {
      case 'edit':
        await openNkQuoteForm(context, forwarder: f, index: index);
      case 'delete':
        final ok = await showOmniConfirm(
          context: context,
          title: 'Xóa báo giá ${q.label}?',
          message:
              'Xóa báo giá này khỏi đơn vị ${f.name}. Tệp đính kèm cũng bỏ '
              'khỏi danh sách.',
          confirmLabel: 'Xóa',
          destructive: true,
        );
        if (!ok || !mounted) return;
        await _run((a) async {
          await a.saveForwarder(f.id, {
            'quotes': [
              for (var i = 0; i < f.quotes.length; i++)
                if (i != index) f.quotes[i].toJson(),
            ],
          });
          if (mounted) showOmniToast(context, 'Đã xoá báo giá.');
        });
    }
  }

  // ---------------- bảng kê ----------------

  Future<void> _newBill(NkForwarder f) async {
    final lots = nkFwdLots(f, ref.read(nkLotsProvider).valueOrNull ?? const []);
    if (lots.isEmpty) {
      showOmniToast(context, 'Chưa có lô nào gán ${f.name}.');
      return;
    }
    if (lots.every((l) => nkLotBilled(f, l))) {
      showOmniToast(
        context,
        'Mọi lô của ${f.name} đã có bảng kê phí. Mỗi lô chỉ chia một lần.',
      );
      return;
    }
    await openNkBillForm(context, forwarder: f);
  }

  Future<void> _billMore(NkForwarder f, NkBill b, List<NkLot> lots) async {
    final locked = ref.read(nkLockedThroughProvider);
    if (nkBillLocked(b, locked)) {
      await showNkNotice(
        context,
        title: 'Tháng ${nkMonthOf(b.moneyDate.substring(0, 7))} đã khoá sổ',
        message: nkPeriodLockedText(locked!),
      );
      return;
    }
    final pick = await showOmniSheet<String>(
      context: context,
      builder: (sheet) => OmniSheetBody(
        header: OmniSheetHeader(
          title: b.no.isEmpty ? 'Bảng kê ${NkFormat.date(b.date)}' : b.no,
          subtitle: NkFormat.vnd(b.amount),
        ),
        children: [
          OmniGroupSection(
            children: [
              if (b.paid) ...[
                OmniGroupRow(
                  key: const ValueKey('nk-bill-more-edit'),
                  icon: LucideIcons.pencil,
                  title: 'Sửa thanh toán',
                  onTap: () => Navigator.of(sheet).pop('pay'),
                ),
                OmniGroupRow(
                  key: const ValueKey('nk-bill-more-undo'),
                  icon: LucideIcons.rotateCcw,
                  title: 'Bỏ ghi trả',
                  chevron: false,
                  onTap: () => Navigator.of(sheet).pop('undo'),
                ),
              ] else ...[
                OmniGroupRow(
                  key: const ValueKey('nk-bill-more-pay'),
                  icon: LucideIcons.wallet,
                  title: 'Ghi đã trả',
                  onTap: () => Navigator.of(sheet).pop('pay'),
                ),
                OmniGroupRow(
                  key: const ValueKey('nk-bill-more-delete'),
                  icon: LucideIcons.trash2,
                  title: 'Xoá bảng kê',
                  destructive: true,
                  chevron: false,
                  onTap: () => Navigator.of(sheet).pop('delete'),
                ),
              ],
            ],
          ),
        ],
      ),
    );
    if (!mounted) return;
    final codes = _codes(b, lots);
    switch (pick) {
      case 'pay':
        await showNkBillPaySheet(context, forwarder: f, bill: b);
      case 'undo':
        final ok = await showOmniConfirm(
          context: context,
          title: 'Bỏ ghi trả bảng kê ngày ${NkFormat.date(b.date)}?',
          message: 'Khoản quay về Chưa trả, Sổ quỹ bỏ dòng chi.',
          confirmLabel: 'Bỏ ghi trả',
          destructive: true,
        );
        if (!ok || !mounted) return;
        await _run((a) async {
          await a.saveBill(f.id, b.unpayBody());
          if (mounted) showOmniToast(context, 'Đã bỏ ghi trả.');
        });
      case 'delete':
        final ok = await showOmniConfirm(
          context: context,
          title: 'Xóa bảng kê phí ngày ${NkFormat.date(b.date)}?',
          message: '${NkFormat.vnd(b.amount)} · $codes',
          confirmLabel: 'Xoá',
          destructive: true,
        );
        if (!ok || !mounted) return;
        await _run((a) async {
          await a.deleteBill(f.id, b.id);
          if (mounted) showOmniToast(context, 'Đã xoá bảng kê.');
        });
    }
  }

  static String _codes(NkBill b, List<NkLot> lots, [String sep = ', ']) {
    final byId = {for (final l in lots) l.id: l.code};
    return b.split.map((s) => byId[s.lotId] ?? '…').join(sep);
  }

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(nkPermsProvider);
    final async = ref.watch(nkForwarderProvider(widget.forwarderId));
    final f = async.valueOrNull;
    final tabs = [
      NkFwdTab.info,
      NkFwdTab.quotes,
      if (perms.cost) NkFwdTab.bills,
      NkFwdTab.lots,
    ];
    final tab = tabs.contains(_tab) ? _tab : NkFwdTab.info;
    final fab = f == null
        ? null
        : tab == NkFwdTab.quotes && perms.write
        ? OmniLiquidFab(
            key: const ValueKey('nk-quote-add'),
            tooltip: 'Thêm báo giá',
            onPressed: (_) => openNkQuoteForm(context, forwarder: f),
          )
        : tab == NkFwdTab.bills && perms.bills
        ? OmniLiquidFab(
            key: const ValueKey('nk-bill-add'),
            tooltip: 'Nhập bảng kê phí',
            onPressed: (_) => _newBill(f),
          )
        : null;
    return Scaffold(
      appBar: OmniAppBar(
        title: f?.name ?? 'Đại lý hải quan',
        subtitle: f == null
            ? null
            : [f.off ? 'Ngừng dùng' : 'Đang dùng', ?f.ports].join(' · '),
        showAccount: false,
        fallbackBack: () =>
            GoRouter.maybeOf(context)?.go(ImportRoutes.forwardersPath),
      ),
      body: !perms.read
          ? const OmniEmptyState(
              icon: LucideIcons.lock,
              tone: OmniEmptyTone.neutral,
              title: 'Chưa có quyền xem Nhập khẩu',
              message: 'Quản trị cấp quyền ở Cài đặt › Vai trò.',
            )
          : f == null
          ? (async.hasValue
                ? OmniEmptyState(
                    icon: LucideIcons.searchX,
                    tone: OmniEmptyTone.neutral,
                    title: 'Không tìm thấy đại lý này',
                    message: 'Đại lý có thể đã bị xoá.',
                    actionLabel: 'Quay lại',
                    onAction: () => Navigator.of(context).maybePop(),
                  )
                : OmniAsyncView<NkForwarder?>(
                    value: async,
                    onRetry: () => ref.invalidate(nkFwdPageProvider),
                    loading: const OmniSkeletonList(count: 6, height: 56),
                    data: (_) => const SizedBox.shrink(),
                  ))
          : OmniFabLayer(
              fab: fab,
              body: RefreshIndicator(
                onRefresh: () async {
                  ref
                    ..invalidate(nkLotsProvider)
                    ..invalidate(nkFwdPageProvider);
                  await ref.read(nkFwdPageProvider.future);
                },
                child: ListView(
                  key: const ValueKey('nk-fwd-detail'),
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: EdgeInsets.fromLTRB(
                    16,
                    4,
                    16,
                    OmniFabLayer.listBottom(context, hasFab: fab != null),
                  ),
                  children: [
                    NkContactActions(
                      phone: f.contactPhone,
                      zalo: f.contactZalo,
                      email: f.contactEmail,
                    ),
                    const SizedBox(height: OmniGroupSection.gap),
                    OmniSegmented(
                      key: const ValueKey('nk-fwd-tabs'),
                      compact: true,
                      labels: [
                        for (final t in tabs)
                          switch (t) {
                            NkFwdTab.info => 'Thông tin',
                            NkFwdTab.quotes => 'Báo giá',
                            NkFwdTab.bills => 'Bảng kê',
                            NkFwdTab.lots => 'Lô',
                          },
                      ],
                      counts: [
                        for (final t in tabs)
                          switch (t) {
                            NkFwdTab.info => null,
                            NkFwdTab.quotes => f.quotes.length,
                            // Đếm như các ô khác (tổng số bảng kê); số còn nợ nằm ở thẻ đầu tab.
                            NkFwdTab.bills => f.bills.length,
                            NkFwdTab.lots => f.lots,
                          },
                      ],
                      index: tabs.indexOf(tab),
                      onChanged: (i) => setState(() => _tab = tabs[i]),
                    ),
                    const SizedBox(height: OmniGroupSection.gap),
                    ...switch (tab) {
                      NkFwdTab.info => _info(context, f, perms),
                      NkFwdTab.quotes => _quotes(context, f, perms),
                      NkFwdTab.bills => _bills(context, f, perms),
                      NkFwdTab.lots => _lots(context, f, perms, null),
                    },
                  ],
                ),
              ),
            ),
    );
  }

  Future<void> _copy(String text, String done) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) showOmniToast(context, done);
  }

  List<Widget> _info(BuildContext context, NkForwarder f, NkPerms perms) {
    String? has(String? v) => (v ?? '').trim().isEmpty ? null : v!.trim();
    final services = [
      for (final s in f.services) nkFwdServices[s] ?? s,
    ].join(', ');
    final info = <Widget>[
      if (f.short != null && f.fullName != f.name)
        OmniGroupRow(title: 'Tên đơn vị', subtitle: f.fullName, chevron: false),
      if (has(f.tax) case final v?)
        OmniGroupRow(
          key: const ValueKey('nk-fwd-tax'),
          title: 'Mã số thuế',
          value: v,
          chevron: false,
          onTap: () => _copy(v, 'Đã chép mã số thuế.'),
        ),
      if (has(f.contact) case final v?)
        OmniGroupRow(title: 'Người liên hệ', value: v, chevron: false),
      if (has(f.phone) case final v?)
        OmniGroupRow(
          key: const ValueKey('nk-fwd-phone'),
          title: 'Điện thoại',
          value: v,
          chevron: false,
          onTap: () => nkLaunch(
            context,
            nkTelUri(v),
            'Không mở được ứng dụng gọi điện.',
          ),
        ),
      if (has(f.email) case final v?)
        OmniGroupRow(
          title: 'Email',
          value: v,
          chevron: false,
          onTap: () =>
              nkLaunch(context, nkMailUri(v), 'Không mở được ứng dụng email.'),
        ),
      if (has(f.ports) case final v?)
        OmniGroupRow(title: 'Cảng làm hàng', value: v, chevron: false),
      if (has(f.address) case final v?)
        OmniGroupRow(title: 'Địa chỉ', subtitle: v, chevron: false),
      for (final a in f.accts)
        OmniGroupRow(
          key: ValueKey('nk-fwd-acct-${a.no}'),
          title: 'Tài khoản',
          subtitle: [
            a.kind == 'personal' ? 'Tài khoản cá nhân' : 'Tài khoản công ty',
            ?a.owner,
            if (a.swift case final w? when w.isNotEmpty) 'SWIFT $w',
          ].join(' · '),
          value: [?a.bank, a.no].join(' · '),
          chevron: false,
          onTap: () => _copy(a.no, 'Đã chép số tài khoản.'),
        ),
      if (f.accts.isEmpty && has(f.bank) != null)
        OmniGroupRow(title: 'Tài khoản', subtitle: f.bank, chevron: false),
      if (services.isNotEmpty)
        OmniGroupRow(
          key: const ValueKey('nk-fwd-services'),
          title: 'Dịch vụ',
          subtitle: services,
          chevron: false,
        ),
      if (f.staff case final n? when n > 0)
        OmniGroupRow(
          title: 'Số nhân sự',
          value: '${NkFormat.number(n)} người',
          chevron: false,
        ),
      if (has(f.note) case final v?)
        OmniGroupRow(title: 'Ghi chú', subtitle: v, chevron: false),
    ];
    return [
      // Header sạch (duyệt 09/12/2026): Sửa ở đầu khối thông tin đại lý.
      if (info.isNotEmpty || perms.write)
        OmniGroupSection(
          key: const ValueKey('nk-fwd-info'),
          dividerIndent: 14,
          trailingTitle: perms.write
              ? TextButton(
                  key: const ValueKey('nk-fwd-edit'),
                  onPressed: _busy ? null : () => _edit(f),
                  child: const Text('Sửa'),
                )
              : null,
          children: info,
        ),
      const SizedBox(height: OmniGroupSection.gap),
      OmniGroupSection(
        key: const ValueKey('nk-fwd-people'),
        title: 'Nhân sự làm việc · ${f.people.length}',
        dividerIndent: 14,
        children: [
          for (var i = 0; i < f.people.length; i++)
            _PersonRow(key: ValueKey('nk-fwd-person-$i'), person: f.people[i]),
          if (f.people.isEmpty)
            OmniGroupRow(
              title: perms.write
                  ? 'Chưa ghi người nào. Bấm “Sửa” để thêm.'
                  : 'Chưa ghi người nào.',
              chevron: false,
            ),
        ],
      ),
      if (has(f.biz) case final v?) ...[
        const SizedBox(height: OmniGroupSection.gap),
        OmniGroupSection(
          title: 'Nghiệp vụ',
          dividerIndent: 14,
          children: [OmniGroupRow(title: v, maxTitleLines: 6, chevron: false)],
        ),
      ],
      const SizedBox(height: OmniGroupSection.gap),
      ..._lots(context, f, perms, 3),
    ];
  }

  List<Widget> _quotes(BuildContext context, NkForwarder f, NkPerms perms) {
    final today = ref.watch(nkTodayProvider);
    final order = [for (var i = 0; i < f.quotes.length; i++) i]
      ..sort(
        (a, b) => (f.quotes[b].date ?? '').compareTo(f.quotes[a].date ?? ''),
      );
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    if (order.isEmpty) {
      return [
        OmniEmptyState(
          compact: true,
          icon: LucideIcons.fileText,
          title: 'Chưa có báo giá.',
          message: perms.write
              ? 'Bấm “Thêm báo giá” để nhập các khoản phí hoặc đính kèm tệp '
                    'báo giá (PDF, ảnh, Excel).'
              : null,
        ),
      ];
    }
    return [
      for (final i in order) ...[
        () {
          final q = f.quotes[i];
          final expired = q.expiredOn(today);
          return OmniGroupSection(
            key: ValueKey('nk-quote-$i'),
            title: q.label,
            dividerIndent: 14,
            trailingTitle: perms.write
                ? IconButton(
                    key: ValueKey('nk-quote-more-$i'),
                    tooltip: 'Sửa hoặc xoá báo giá',
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints.tightFor(
                      width: 44,
                      height: 44,
                    ),
                    onPressed: _busy ? null : () => _quoteMore(f, i),
                    icon: Icon(
                      LucideIcons.ellipsis,
                      size: OmniIconSize.md,
                      color: muted,
                    ),
                  )
                : null,
            children: [
              OmniGroupRow(
                title: [
                  if (q.date != null) NkFormat.date(q.date!),
                  if (q.valid != null) 'đến ${NkFormat.date(q.valid!)}',
                ].join(' · ').ifEmpty('Chưa ghi ngày'),
                chevron: false,
                trailing: OmniStatusLabel(
                  label: expired ? 'Hết hiệu lực' : 'Đang áp dụng',
                  tone: expired ? OmniTone.neutral : OmniTone.success,
                ),
              ),
              for (final l in q.lines)
                OmniGroupRow(
                  title: [l.name, ?l.unit].join(' · '),
                  subtitle: l.note,
                  value: l.price == null || l.price == 0
                      ? '—'
                      : NkFormat.vnd(l.price!),
                  chevron: false,
                ),
              for (final file in q.files)
                KhoFileRow(file: file, onTap: () => openKhoFile(context, file)),
              if (q.note case final n? when n.isNotEmpty)
                OmniGroupRow(title: n, maxTitleLines: 6, chevron: false),
            ],
          );
        }(),
        const SizedBox(height: OmniGroupSection.gap),
      ],
    ];
  }

  List<Widget> _bills(BuildContext context, NkForwarder f, NkPerms perms) {
    final lots = ref.watch(nkLotsProvider).valueOrNull ?? const <NkLot>[];
    final all = f.billsNewest;
    final open = all.where((b) => !b.paid).toList();
    final paid = all.where((b) => b.paid).toList();
    Widget row(NkBill b) => _BillRow(
      key: ValueKey('nk-bill-${b.id}'),
      bill: b,
      codes: _codes(b, lots, ' · '),
      onTap: perms.bills && !_busy ? () => _billMore(f, b, lots) : null,
    );
    return [
      OmniTotalCard(
        key: const ValueKey('nk-bill-total'),
        label: 'Còn nợ',
        trailingLabel: open.isEmpty ? null : '${open.length} bảng kê',
        amount: f.unpaid > 0 ? NkFormat.vnd(f.unpaid) : 'Không còn nợ',
      ),
      if (f.waitingCodes.isNotEmpty) ...[
        const SizedBox(height: OmniGroupSection.gap),
        OmniBanner(
          key: const ValueKey('nk-bill-waiting'),
          tone: OmniBannerTone.warning,
          message: 'Chờ báo phí: ${f.waitingCodes.join(', ')}',
        ),
      ],
      const SizedBox(height: OmniGroupSection.gap),
      if (all.isEmpty)
        const OmniEmptyState(
          compact: true,
          icon: LucideIcons.receipt,
          title: 'Chưa có bảng kê phí nào',
          message:
              'Khi đại lý báo tổng phí cho các lô, bấm “Nhập bảng kê phí” để '
              'chia cho từng lô; số chia thành công nợ của các lô cho tới khi '
              'ghi đã trả.',
        ),
      if (open.isNotEmpty) ...[
        OmniGroupSection(
          key: const ValueKey('nk-bills-open'),
          title: 'Còn nợ',
          dividerIndent: 16,
          children: [for (final b in open) row(b)],
        ),
        const SizedBox(height: OmniGroupSection.gap),
      ],
      if (paid.isNotEmpty)
        OmniGroupSection(
          key: const ValueKey('nk-bills-paid'),
          title: 'Đã trả',
          dividerIndent: 16,
          children: [for (final b in paid) row(b)],
        ),
    ];
  }

  /// Các lô đại lý đã làm; [limit] = chỉ vài lô gần nhất (phân đoạn Thông
  /// tin) kèm dòng "Xem cả N lô".
  List<Widget> _lots(
    BuildContext context,
    NkForwarder f,
    NkPerms perms,
    int? limit,
  ) {
    final async = ref.watch(nkLotsProvider);
    final mine = nkFwdLots(f, async.valueOrNull ?? const <NkLot>[]);
    final shown = limit == null ? mine : mine.take(limit).toList();
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return [
      OmniGroupSection(
        key: const ValueKey('nk-fwd-lots'),
        title: 'Các lô đại lý đã làm · ${NkFormat.number(mine.length)}',
        trailingTitle: perms.cost && f.perLot != null
            ? Text(
                'TB ${NkFormat.vnd(f.perLot!)} một lô',
                style: OmniType.caption.copyWith(
                  color: muted,
                  fontFeatures: OmniType.tabular,
                ),
              )
            : null,
        dividerIndent: 16,
        children: [
          if (async.hasError)
            OmniGroupRow(
              title: 'Không tải được lô',
              subtitle: 'Chạm để thử lại',
              onTap: () => ref.invalidate(nkLotsProvider),
            )
          else if (!async.hasValue)
            const OmniGroupRow(title: 'Đang tải…', chevron: false)
          else if (mine.isEmpty)
            const OmniGroupRow(
              title:
                  'Chưa có lô nào ghi đơn vị này. Chọn đơn vị ở ô “Đại lý hải '
                  'quan” khi cập nhật Theo dõi lô hàng.',
              maxTitleLines: 4,
              chevron: false,
            )
          else ...[
            for (final l in shown)
              OmniMoneyRow(
                key: ValueKey('nk-fwd-lot-${l.id}'),
                title: [l.code, ?l.port].join(' · '),
                amount: perms.cost ? NkFormat.vnd(f.byLot[l.id] ?? 0) : null,
                subtitle: Text(
                  [
                    ?l.container,
                    if (l.eta != null) 'ETA ${NkFormat.dayMonth(l.eta!)}',
                  ].join(' · ').ifEmpty('Chưa có container'),
                  maxLines: 2,
                  style: TextStyle(fontFeatures: OmniType.tabular),
                ),
                subtitleMaxLines: 2,
                status: OmniStatusLabel(
                  label: nkLotStatusLabel(l),
                  tone: l.stage == NkStage.received
                      ? OmniTone.success
                      : OmniTone.info,
                ),
                onTap: () => nkPushSub<void>(context, l.id),
              ),
            if (limit != null && mine.length > limit)
              OmniGroupRow(
                key: const ValueKey('nk-fwd-lots-all'),
                title: 'Xem cả ${NkFormat.number(mine.length)} lô',
                accent: true,
                onTap: () => setState(() => _tab = NkFwdTab.lots),
              ),
          ],
        ],
      ),
    ];
  }
}

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}

/// Một người làm việc: tên, chức vụ · điện thoại; nút Zalo (có Zalo) hoặc
/// Gọi (có số).
class _PersonRow extends StatelessWidget {
  const _PersonRow({super.key, required this.person});

  final NkFwdPerson person;

  @override
  Widget build(BuildContext context) {
    final p = person;
    final zalo = p.zalo.isNotEmpty ? p.zalo : '';
    final VoidCallback? act = zalo.isNotEmpty
        ? () => nkLaunch(
            context,
            nkZaloUri(zalo),
            'Không mở được Zalo.',
            mode: LaunchMode.externalApplication,
          )
        : p.phone.isNotEmpty
        ? () => nkLaunch(
            context,
            nkTelUri(p.phone),
            'Không mở được ứng dụng gọi điện.',
          )
        : null;
    return OmniGroupRow(
      title: p.name.isEmpty ? (p.phone.isEmpty ? p.email : p.phone) : p.name,
      subtitle: [
        p.role,
        p.phone,
        p.email,
        p.note,
      ].where((x) => x.isNotEmpty).join(' · '),
      chevron: false,
      trailing: act == null
          ? null
          : Text(
              zalo.isNotEmpty ? 'Zalo' : 'Gọi',
              style: OmniType.body.copyWith(
                color: Theme.of(context).colorScheme.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
      onTap: act,
    );
  }
}

/// Một bảng kê: "07/12 · BK-1205", tổng phí; "NK43811 · NK43827 · theo số
/// cây" hoặc "… · trả 22/11"; Còn nợ / Đã trả.
class _BillRow extends StatelessWidget {
  const _BillRow({
    super.key,
    required this.bill,
    required this.codes,
    this.onTap,
  });

  final NkBill bill;
  final String codes;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final b = bill;
    return OmniMoneyRow(
      title: [NkFormat.dayMonth(b.date), if (b.no.isNotEmpty) b.no].join(' · '),
      amount: NkFormat.vnd(b.amount),
      subtitle: Text(
        [
          if (codes.isNotEmpty) codes,
          if (b.paid)
            'trả ${NkFormat.dayMonth(b.paidAt ?? b.date)}'
          else
            b.splitBy.label.toLowerCase(),
        ].join(' · '),
        maxLines: 2,
        style: TextStyle(fontFeatures: OmniType.tabular),
      ),
      subtitleMaxLines: 2,
      status: OmniStatusLabel(
        label: b.paid ? 'Đã trả' : 'Còn nợ',
        tone: b.paid ? OmniTone.success : OmniTone.warning,
      ),
      onTap: onTap,
    );
  }
}
