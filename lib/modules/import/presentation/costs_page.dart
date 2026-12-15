import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/files/file_io.dart';
import '../../../core/nav/shell_tab_routes.dart';
import '../../../core/sheet/sheet_file.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../inventory/inventory.dart';
import '../application/nk_cost_providers.dart';
import '../application/nk_providers.dart';
import '../domain/nk_costs.dart';
import '../domain/nk_format.dart';
import '../routes.dart';
import 'lot_ops_sheets.dart';
import 'widgets/nk_nav.dart';
import 'widgets/nk_hub.dart';

/// Chi phí nhập hàng (artifact nk-costs · nk-filter · nk-cost-pick, duyệt
/// 07/12/2026; web `costs-page.tsx`) — một màn cho Nhập khẩu và Kho. Ô tìm
/// (mã lô, NCC, invoice) + Lọc (NCC, trạng thái); thẻ tổng "Còn phải trả nhà
/// cung cấp" (đã chi, số lô, chốt được ngay — chạm để lọc) như API
/// `costSummary`; phân đoạn Chưa chốt · Tất cả; mỗi lô một dòng: tổng chi lô,
/// cần thanh toán ¥ + tỉ lệ gợi ý / áp dụng, trạng thái hoặc "Chốt được
/// ngay". Chạm lô mở tóm tắt chi phí (tiền hàng, thuế và phí, chênh lệch) →
/// Thanh toán lô / Chốt giá vốn. Nút + : Thêm khoản thanh toán (chọn lô) ·
/// Chia khoản chi cho nhiều lô. ⇩ Xuất Excel "chi-phi-nhap-hang".
class NkCostsPage extends ConsumerStatefulWidget {
  const NkCostsPage({
    super.key,
    this.tabRoute = ImportRoutes.costs,
    this.fallbackPath = ImportRoutes.lotsPath,
  });

  /// Tên route của màn ở thanh tab / "Thêm" của ứng dụng đang mở.
  final String tabRoute;

  /// Màn về khi mở thẳng (không phải tab) mà không có màn trước.
  final String fallbackPath;

  @override
  ConsumerState<NkCostsPage> createState() => _NkCostsPageState();
}

class _NkCostsPageState extends ConsumerState<NkCostsPage> {
  String _q = '';
  String? _supplierId;
  String? _status;

  /// Mặc định "Chưa chốt" (artifact nk-costs: phân đoạn Chưa chốt · Tất cả).
  bool _openOnly = true;
  bool _readyOnly = false;
  bool _saving = false;

  List<KhoLot> get _all => ref.read(nkCostLotsProvider).valueOrNull ?? const [];

  Future<void> _filter() async {
    final all = _all;
    final suppliers = <String, String>{
      for (final l in all) ?l.supplierId: l.supplierName ?? '',
    };
    final picked = await showOmniFilterSheet(
      context: context,
      resultNoun: 'lô',
      groups: [
        if (suppliers.length > 1)
          OmniFilterGroup(
            id: 'supplier',
            title: 'Nhà cung cấp',
            options: [
              for (final e in suppliers.entries)
                OmniFilterOption(e.key, e.value),
            ],
          ),
        OmniFilterGroup(
          id: 'status',
          title: 'Trạng thái',
          options: [
            for (final e in nkCostStatuses.entries)
              OmniFilterOption(e.key, e.value),
          ],
        ),
      ],
      initial: {
        if (_supplierId case final id?) 'supplier': {id},
        if (_status case final s?) 'status': {s},
      },
      countResults: (sel) => nkCostsFiltered(
        all,
        supplierId: sel['supplier']?.firstOrNull,
        status: sel['status']?.firstOrNull,
        openOnly: _openOnly,
        readyOnly: _readyOnly,
      ).length,
    );
    if (picked == null || !mounted) return;
    setState(() {
      _supplierId = picked['supplier']?.firstOrNull;
      _status = picked['status']?.firstOrNull;
    });
  }

  Future<void> _export(List<KhoLot> rows) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final bytes = buildXlsx('Chi phí nhập hàng', nkCostsExportRows(rows));
      final done = await ref.read(bytesFileSaverProvider)(
        fileName: nkCostsExportFile,
        bytes: bytes,
      );
      if (done && mounted) {
        showOmniToast(context, 'Đã lưu $nkCostsExportFile · ${rows.length} lô');
      }
    } on FileAccessError catch (e) {
      if (mounted) showOmniToast(context, e.message);
    } on Object {
      if (mounted) showOmniToast(context, 'Không lưu được tệp Excel.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Nút + : hai việc như web ("Thêm khoản thanh toán", "Chia khoản chi cho
  /// nhiều lô"); chỉ chia được thì mở thẳng form chia.
  Future<void> _add(NkCostPerms perms) async {
    if (!perms.pay) {
      await nkPushSub<void>(context, _splitNew);
      return;
    }
    final pick = await showOmniSheet<String>(
      context: context,
      builder: (sheet) => OmniSheetBody(
        header: const OmniSheetHeader(title: 'Thêm'),
        children: [
          OmniGroupSection(
            children: [
              OmniGroupRow(
                key: const ValueKey('nk-costs-add-pay'),
                icon: LucideIcons.receipt,
                title: 'Thêm khoản thanh toán',
                subtitle: 'Chọn lô rồi ghi khoản',
                onTap: () => Navigator.of(sheet).pop('pay'),
              ),
              OmniGroupRow(
                key: const ValueKey('nk-costs-add-split'),
                icon: LucideIcons.split,
                title: 'Chia khoản chi cho nhiều lô',
                subtitle: 'Bên dịch vụ báo phí gộp sau vài lô',
                onTap: () => Navigator.of(sheet).pop('split'),
              ),
            ],
          ),
        ],
      ),
    );
    if (!mounted) return;
    switch (pick) {
      case 'pay':
        final id = await showOmniSheet<String>(
          context: context,
          builder: (_) => _PayLotPicker(lots: _all),
        );
        if (id != null && mounted) {
          await nkPushSub<void>(context, '$id/${ImportRoutes.payPath}');
        }
      case 'split':
        await nkPushSub<void>(context, _splitNew);
    }
  }

  static const _splitNew =
      '${ImportRoutes.splitsPath}/${ImportRoutes.newSplit}';

  /// Chạm lô: tóm tắt chi phí → Thanh toán lô · Chi tiết lô · Chốt giá vốn.
  Future<void> _open(KhoLot l, NkCostPerms perms) async {
    final pick = await showOmniSheet<String>(
      context: context,
      builder: (_) => _LotCostSheet(lot: l, perms: perms),
    );
    if (pick == null || !mounted) return;
    switch (pick) {
      case 'pay':
        await nkPushSub<void>(context, '${l.id}/${ImportRoutes.payPath}');
      case 'lot':
        if (perms.lot) {
          await nkPushSub<void>(context, l.id);
        } else {
          await GoRouter.of(
            context,
          ).pushNamed(InventoryRoutes.khoLot, pathParameters: {'lotId': l.id});
        }
      case 'close':
        // Chốt cần lô đủ cây (biên bản nhận) — đọc lại lô, lỗi thì dùng bản
        // của danh sách.
        KhoLot full = l;
        try {
          full = await ref.read(nkKhoLotProvider(l.id).future);
        } on Object {
          full = l;
        }
        if (mounted) await showNkCloseSheet(context, lot: full);
    }
  }

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(nkCostPermsProvider);
    final lots = ref.watch(nkCostLotsProvider);
    final all = lots.valueOrNull ?? const <KhoLot>[];
    final filtered = nkCostsFiltered(
      all,
      supplierId: _supplierId,
      status: _status,
      openOnly: _openOnly,
      readyOnly: _readyOnly,
    );
    final rows = nkCostsSearch(filtered, _q);
    final subPage = !ShellTabRoutes.reachable(
      context,
      NkHub.tabOr(context, widget.tabRoute),
    );
    final filters = (_supplierId == null ? 0 : 1) + (_status == null ? 0 : 1);
    return Scaffold(
      appBar: OmniAppBar(
        title: NkHub.titleOr(context, 'Chi phí nhập hàng'),
        showAccount: !subPage,
        fallbackBack: subPage
            ? () => GoRouter.maybeOf(context)?.go(widget.fallbackPath)
            : null,
        actions: [
          if (perms.view && rows.isNotEmpty)
            IconButton(
              key: const ValueKey('nk-costs-export'),
              tooltip: 'Xuất Excel',
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints.tightFor(width: 44, height: 44),
              onPressed: _saving ? null : () => _export(rows),
              icon: Icon(
                LucideIcons.download,
                size: OmniIconSize.md,
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
        ],
        bottom: perms.view
            ? OmniSearchBottom(
                fieldKey: const ValueKey('nk-costs-search'),
                hint: 'Tìm lô',
                onChanged: (v) => setState(() => _q = v),
                onFilter: _filter,
                activeFilters: filters,
                filterKey: const ValueKey('nk-costs-filter'),
              )
            : null,
      ),
      body: NkHub.wrap(
        context,
        OmniFabLayer(
          fab: perms.split
              ? OmniLiquidFab(
                  key: const ValueKey('nk-costs-add'),
                  tooltip: 'Thêm khoản thanh toán hoặc chia nhiều lô',
                  onPressed: (_) => _add(perms),
                )
              : null,
          body: !perms.view
              ? const OmniEmptyState(
                  icon: LucideIcons.lock,
                  tone: OmniEmptyTone.neutral,
                  title: 'Cần quyền xem giá vốn',
                  message:
                      'Chi phí nhập hàng cần quyền “Xem giá Yên, giá vốn”. Quản '
                      'trị cấp quyền ở Cài đặt › Vai trò.',
                )
              : OmniAsyncView<List<KhoLot>>(
                  value: lots,
                  onRetry: () => ref.invalidate(nkCostLotsProvider),
                  loading: const OmniSkeletonList(count: 6, height: 72),
                  data: (all) => _list(context, perms, all, filtered, rows),
                ),
        ),
      ),
    );
  }

  Widget _list(
    BuildContext context,
    NkCostPerms perms,
    List<KhoLot> all,
    List<KhoLot> filtered,
    List<KhoLot> rows,
  ) {
    final sum = NkCostSummary.of(filtered);
    final base = nkCostsFiltered(
      all,
      supplierId: _supplierId,
      status: _status,
      readyOnly: _readyOnly,
    );
    final open = base.where((l) => !l.closed).length;
    final splits = perms.split
        ? ref.watch(nkCostSplitsProvider).valueOrNull
        : null;
    final narrowed =
        _q.trim().isNotEmpty ||
        _supplierId != null ||
        _status != null ||
        _readyOnly;
    return RefreshIndicator(
      onRefresh: () => ref.refresh(nkCostLotsProvider.future),
      child: ListView(
        key: const ValueKey('nk-costs-list'),
        physics: const AlwaysScrollableScrollPhysics(),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: EdgeInsets.fromLTRB(
          16,
          4,
          16,
          OmniFabLayer.listBottom(context, hasFab: perms.split),
        ),
        children: [
          if (all.isNotEmpty) ...[
            OmniTotalCard(
              key: const ValueKey('nk-costs-total'),
              label: 'Còn phải trả nhà cung cấp',
              trailingLabel: '${NkFormat.number(sum.dueLots)} lô',
              amount: NkFormat.fxTotals(sum.dueFx),
              stats: [
                OmniTotalStat(
                  key: const ValueKey('nk-costs-paid'),
                  value: NkFormat.vnd(sum.paidVnd),
                  label: 'Đã chi cho các lô này',
                  flex: 2,
                ),
                OmniTotalStat(
                  key: const ValueKey('nk-costs-lots'),
                  value: '${NkFormat.number(sum.lots)} lô',
                  label: 'Lô đang theo dõi',
                ),
                OmniTotalStat(
                  key: const ValueKey('nk-costs-ready'),
                  value: '${NkFormat.number(sum.ready)} lô',
                  label: 'Chốt giá vốn được ngay',
                  active: _readyOnly,
                  onTap: sum.ready > 0 || _readyOnly
                      ? () => setState(() => _readyOnly = !_readyOnly)
                      : null,
                ),
              ],
            ),
            const SizedBox(height: OmniGroupSection.gap),
            OmniSegmented(
              key: const ValueKey('nk-costs-seg'),
              labels: const ['Chưa chốt', 'Tất cả'],
              counts: [open, base.length],
              index: _openOnly ? 0 : 1,
              onChanged: (i) => setState(() => _openOnly = i == 0),
            ),
            const SizedBox(height: OmniGroupSection.gap),
          ],
          if (rows.isNotEmpty)
            OmniGroupSection(
              key: const ValueKey('nk-costs-rows'),
              dividerIndent: 16,
              children: [
                for (final l in rows)
                  _CostLotRow(
                    key: ValueKey('nk-costs-lot-${l.id}'),
                    lot: l,
                    onTap: () => _open(l, perms),
                  ),
              ],
            )
          else if (all.isEmpty)
            const OmniEmptyState(
              compact: true,
              icon: LucideIcons.coins,
              title: 'Chưa có lô nào',
              message: 'Mở một lô và thêm khoản chi để tính tỉ lệ giá vốn.',
            )
          else if (narrowed)
            OmniEmptyState.filtered(
              title: _q.trim().isEmpty
                  ? 'Không có lô khớp bộ lọc'
                  : 'Không có lô khớp "${_q.trim()}"',
              onAction: () => setState(() {
                _supplierId = null;
                _status = null;
                _readyOnly = false;
              }),
            )
          else
            const OmniEmptyState(
              compact: true,
              icon: LucideIcons.circleCheck,
              title: 'Mọi lô đã chốt giá vốn',
            ),
          if (perms.split) ...[
            const SizedBox(height: OmniGroupSection.gap),
            OmniGroupSection(
              children: [
                OmniGroupRow(
                  key: const ValueKey('nk-costs-splits'),
                  icon: LucideIcons.split,
                  title: 'Khoản chia nhiều lô',
                  value: splits == null ? null : NkFormat.number(splits.length),
                  onTap: () =>
                      nkPushSub<void>(context, ImportRoutes.splitsPath),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Nhãn trạng thái của dòng lô (kiểm định NK #8): chốt được ngay · cần chốt
/// lại · đã chốt giá vốn · trạng thái lô.
(String, OmniTone) nkCostLotBadge(KhoLot l) {
  if (l.totals.readyToClose) return ('Chốt được ngay', OmniTone.success);
  if (l.reclose && !l.closed) return ('Cần chốt lại', OmniTone.danger);
  if (l.closed) return ('Đã chốt giá vốn', OmniTone.neutral);
  return (
    nkCostStatusLabel(l),
    switch (l.status) {
      'received' => OmniTone.success,
      'in_transit' => OmniTone.info,
      _ => OmniTone.neutral,
    },
  );
}

/// Dòng nhỏ của lô: cần thanh toán (¥) hoặc số khoản chưa trả, rồi tỉ lệ
/// (gợi ý khi lô về kho chờ chốt, đã chốt, hoặc tạm tính).
String nkCostLotLine(KhoLot l) {
  final due = (l.totals.dueYen ?? 0).round();
  final open = l.totals.plannedCosts;
  final money = due > 0
      ? 'Còn ${NkFormat.fx(due, l.fxCurrency)}'
      : due < 0
      ? 'Trả trước ${NkFormat.fx(-due, l.fxCurrency)}'
      : open > 0
      ? '$open khoản chưa trả'
      : 'Đã trả đủ';
  final suggested = l.totals.suggestedRate;
  final rate = l.closed && l.closedRate != null
      ? 'đã chốt ${NkFormat.rate(l.closedRate!)}'
      : l.arrived && suggested != null
      ? 'gợi ý ${NkFormat.rate(suggested)}'
      : l.rateInUse == null
      ? null
      : NkFormat.rate(l.rateInUse!);
  return [money, ?rate].join(' · ');
}

class _CostLotRow extends StatelessWidget {
  const _CostLotRow({super.key, required this.lot, required this.onTap});

  final KhoLot lot;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l = lot;
    final (label, tone) = nkCostLotBadge(l);
    return OmniMoneyRow(
      title: [l.code, ?l.supplierName].join(' · '),
      amount: NkFormat.vnd(nkLotTotalVnd(l)),
      subtitle: Text(
        nkCostLotLine(l),
        maxLines: 2,
        style: TextStyle(fontFeatures: OmniType.tabular),
      ),
      subtitleMaxLines: 2,
      status: OmniStatusLabel(label: label, tone: tone),
      onTap: onTap,
    );
  }
}

/// Tóm tắt chi phí của một lô (web `LotCostsPanel` + dòng bảng): cần thanh
/// toán, tổng giá nhập, tiền hàng, thuế và phí, tổng chi lô, tỉ lệ gợi ý /
/// áp dụng, chênh lệch. Trả `pay` · `lot` · `close`.
class _LotCostSheet extends StatelessWidget {
  const _LotCostSheet({required this.lot, required this.perms});

  final KhoLot lot;
  final NkCostPerms perms;

  @override
  Widget build(BuildContext context) {
    final l = lot;
    final t = l.totals;
    final m = nkLotMoney(l);
    final due = (t.dueYen ?? 0).round();
    final costs = l.costs ?? const <KhoLotCost>[];
    final open = costs.where((c) => c.open && !c.refund).length;
    final diff = t.diffVnd;
    final canClose = perms.close && l.arrived && !l.closed;
    final rate = l.rateInUse;
    final cur = l.fxCurrency;
    final sym = NkFormat.fxSymbol(cur);
    return OmniSheetBody(
      header: OmniSheetHeader(
        title: 'Lô ${l.code}',
        subtitle: [?l.supplierName, ?l.invoice].join(' · '),
      ),
      footer: canClose
          ? FilledButton(
              key: const ValueKey('nk-costs-close'),
              onPressed: () => Navigator.of(context).pop('close'),
              child: Text(l.reclose ? 'Chốt lại giá vốn' : 'Chốt giá vốn'),
            )
          : null,
      children: [
        OmniGroupSection(
          key: const ValueKey('nk-costs-sheet-money'),
          children: [
            OmniGroupRow(
              title: 'Cần thanh toán ($sym)',
              value: due > 0
                  ? NkFormat.fx(due, cur)
                  : due < 0
                  ? 'Trả trước ${NkFormat.fx(-due, cur)}'
                  : 'Đã trả đủ',
              chevron: false,
            ),
            OmniGroupRow(
              title: 'Tổng giá nhập ($sym)',
              subtitle: l.invoiceYen == null
                  ? 'Chưa nhập invoice'
                  : 'Invoice ${NkFormat.fx(l.invoiceYen!, cur)}',
              value: NkFormat.fx(t.goodsYen ?? 0, cur),
              chevron: false,
            ),
            OmniGroupRow(
              title: 'Tiền hàng (₫)',
              value: NkFormat.vnd(m.goods),
              chevron: false,
            ),
            OmniGroupRow(
              title: 'Thuế và phí (₫)',
              value: NkFormat.vnd(m.fees),
              chevron: false,
            ),
            OmniGroupRow(
              key: const ValueKey('nk-costs-sheet-total'),
              title: 'Tổng chi lô (₫)',
              value: NkFormat.vnd(m.goods + m.fees),
              chevron: false,
            ),
          ],
        ),
        const SizedBox(height: OmniGroupSection.sheetGap),
        OmniGroupSection(
          children: [
            OmniGroupRow(
              title: 'Tỉ lệ gợi ý',
              value: t.suggestedRate == null
                  ? '—'
                  : NkFormat.rate(t.suggestedRate!),
              chevron: false,
            ),
            OmniGroupRow(
              title: 'Tỉ lệ áp dụng',
              value: rate == null
                  ? '—'
                  : '${NkFormat.rate(rate)} · '
                        '${l.closed ? 'Đã chốt giá vốn' : 'tạm'}',
              chevron: false,
            ),
            OmniGroupRow(
              key: const ValueKey('nk-costs-sheet-diff'),
              title: 'Chênh lệch (₫)',
              subtitle: due > 0
                  ? 'Chỉ so sánh khi lô đã trả đủ tiền hàng'
                  : null,
              value: diff == null ? '—' : NkFormat.vnd(diff),
              chevron: false,
            ),
          ],
        ),
        const SizedBox(height: OmniGroupSection.sheetGap),
        OmniGroupSection(
          children: [
            if (perms.lot)
              OmniGroupRow(
                key: const ValueKey('nk-costs-sheet-pay'),
                icon: LucideIcons.receipt,
                title: 'Thanh toán lô',
                value: costs.isEmpty
                    ? 'Chưa có khoản'
                    : '${costs.length} khoản'
                          '${open > 0 ? ' · $open dự kiến' : ''}',
                onTap: () => Navigator.of(context).pop('pay'),
              ),
            OmniGroupRow(
              key: const ValueKey('nk-costs-sheet-lot'),
              icon: LucideIcons.package,
              title: 'Mở lô ${l.code}',
              onTap: () => Navigator.of(context).pop('lot'),
            ),
          ],
        ),
      ],
    );
  }
}

/// "Thêm khoản thanh toán" (artifact nk-cost-pick, web `PayLotPicker`): chọn
/// lô (lô chưa chốt lên trước) rồi Tiếp tục mở Thanh toán lô.
class _PayLotPicker extends StatefulWidget {
  const _PayLotPicker({required this.lots});

  final List<KhoLot> lots;

  @override
  State<_PayLotPicker> createState() => _PayLotPickerState();
}

class _PayLotPickerState extends State<_PayLotPicker> {
  String? _id;

  @override
  Widget build(BuildContext context) {
    final sorted = [...widget.lots]
      ..sort((a, b) {
        final c = (a.closed ? 1 : 0) - (b.closed ? 1 : 0);
        return c != 0 ? c : b.code.compareTo(a.code);
      });
    return OmniSheetBody(
      header: const OmniSheetHeader(
        title: 'Thêm khoản thanh toán',
        subtitle: 'Chọn lô',
      ),
      footer: FilledButton(
        key: const ValueKey('nk-cost-pick-next'),
        onPressed: _id == null ? null : () => Navigator.of(context).pop(_id),
        child: const Text('Tiếp tục'),
      ),
      children: [
        OmniGroupSection(
          children: [
            for (final l in sorted)
              OmniGroupRow(
                key: ValueKey('nk-cost-pick-${l.id}'),
                title: [l.code, ?l.supplierName].join(' · '),
                subtitle: l.closed
                    ? 'Đã chốt'
                    : l.waitingClose
                    ? 'Đã về kho · Chờ chốt giá vốn'
                    : null,
                selected: l.id == _id,
                chevron: false,
                onTap: () => setState(() => _id = l.id),
              ),
            if (sorted.isEmpty)
              const OmniGroupRow(title: 'Chưa có lô', chevron: false),
          ],
        ),
      ],
    );
  }
}
