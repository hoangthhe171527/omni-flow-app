import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../routes.dart';
import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/error/app_exception.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../domain/inventory_models.dart' show MoneyAccount;
import '../application/kho_providers.dart';
import '../application/kho_out_providers.dart';
import '../domain/inventory_format.dart';
import '../domain/kho_models.dart';
import 'widgets/inventory_ui.dart';
import 'widgets/kho_catalog_ui.dart';
import 'widgets/kho_files_ui.dart' show KhoGroupAction;
import 'widgets/kho_ui.dart';
import 'widgets/kho_void_ui.dart';
import 'widgets/money_keypad_sheet.dart';

part 'kho_return_new_actions.dart';
part 'kho_return_new_page.dart';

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
        tabs: OmniPageTabs.of(context, InventoryRoutes.khoReturns),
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
        // Bản Chính 5B-2: huỷ / xin huỷ / duyệt huỷ chung (`void-request`).
        if (perms.dot3a && !d.cancelled) ...[
          const SizedBox(height: OmniGroupSection.sheetGap),
          KhoVoidSection(
            key: const ValueKey('kho-return-void'),
            id: d.id,
            code: d.code,
            request: d.voidRequest,
            inSheet: true,
            message: [
              'Hàng ghi lại là đã giao cho ${order?.customerName ?? '—'} theo '
                  'đơn ${order?.code ?? '—'}.',
              if (d.refund > 0)
                'Khoản hoàn ${KhoUi.vnd(d.refund)} gỡ khỏi đơn.',
            ].join(' '),
          ),
        ],
        const SizedBox(height: OmniSpacing.xs),
      ],
    );
  }
}
