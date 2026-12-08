import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/files/file_io.dart';
import '../../../core/sheet/sheet_file.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../import/routes.dart';
import '../application/kho_moi_providers.dart';
import '../domain/inventory_format.dart';
import '../domain/kho_lot_models.dart';
import '../domain/kho_lots_view.dart';
import '../routes.dart';
import 'widgets/kho_moi_ui.dart';

/// Lô hàng của Kho (`/kho/lots`): cùng một màn với Lô hàng của Nhập khẩu
/// ([KhoLotsView]) như web `lots-page.tsx`. Chạm lô mở lô Kho; "Tạo đơn mua"
/// mở form lô của Nhập khẩu (artifact kho-lots: "Tạo đơn, dán cây: sang Nhập
/// khẩu").
class KhoLotsPage extends ConsumerWidget {
  const KhoLotsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final perms = ref.watch(khoMoiPermsProvider);
    final canWrite = ref.watch(khoCanWriteProvider);
    return KhoLotsView(
      lots: ref.watch(khoLotsProvider),
      access: KhoLotsAccess(read: perms.read, cost: perms.cost),
      onRetry: () => ref.invalidate(khoLotsProvider),
      onRefresh: () => ref.refresh(khoLotsProvider.future),
      onOpen: (c, l) =>
          c.pushNamed(InventoryRoutes.khoLot, pathParameters: {'lotId': l.id}),
      onCreate: canWrite ? (c) => c.pushNamed(ImportRoutes.lotNew) : null,
    );
  }
}

/// Quyền của màn Lô hàng: đọc lô, thấy tiền (`kho.cost`).
@immutable
class KhoLotsAccess {
  const KhoLotsAccess({required this.read, this.cost = false});

  final bool read;
  final bool cost;
}

/// Màn Lô hàng dùng chung Kho + Nhập khẩu (artifact nk-lots · nk-filter, duyệt
/// 07/12/2026): ô tìm (mã lô, invoice, NCC) + nút Lọc (NCC, Sắp xếp); thẻ tổng
/// "Còn phải trả nhà cung cấp" (lô đang về · đã chốt đơn chưa gửi · lô về gần
/// nhất); bốn tab như web; ⇩ lưu Excel "hang-sap-ve" (¥ chỉ khi `kho.cost`);
/// nút + "Tạo đơn mua" khi [onCreate] có.
class KhoLotsView extends ConsumerStatefulWidget {
  const KhoLotsView({
    super.key,
    required this.lots,
    required this.access,
    required this.onRetry,
    required this.onRefresh,
    required this.onOpen,
    this.onCreate,
  });

  final AsyncValue<List<KhoLot>> lots;
  final KhoLotsAccess access;
  final VoidCallback onRetry;
  final Future<void> Function() onRefresh;
  final void Function(BuildContext context, KhoLot lot) onOpen;
  final void Function(BuildContext context)? onCreate;

  @override
  ConsumerState<KhoLotsView> createState() => _KhoLotsViewState();
}

class _KhoLotsViewState extends ConsumerState<KhoLotsView> {
  String _q = '';
  KhoLotsTab _tab = KhoLotsTab.all;
  String? _supplierId;
  KhoLotsSort? _sort;
  bool _saving = false;

  List<KhoLot> get _all => widget.lots.valueOrNull ?? const [];

  List<KhoLot> _shown({String? supplierId, KhoLotsSort? sort}) =>
      khoLotsShown(_all, q: _q, tab: _tab, supplierId: supplierId, sort: sort);

  Future<void> _filter() async {
    final suppliers = khoLotSuppliers(_all);
    final picked = await showOmniFilterSheet(
      context: context,
      resultNoun: 'lô',
      groups: [
        if (suppliers.length > 1)
          OmniFilterGroup(
            id: 'supplier',
            title: 'Nhà cung cấp',
            options: [
              for (final s in suppliers) OmniFilterOption(s.id, s.name),
            ],
          ),
        OmniFilterGroup(
          id: 'sort',
          title: 'Sắp xếp',
          options: [
            for (final s in KhoLotsSort.values)
              if (s != KhoLotsSort.due || widget.access.cost)
                OmniFilterOption(s.name, s.labelFor(_all)),
          ],
        ),
      ],
      initial: {
        if (_supplierId case final id?) 'supplier': {id},
        if (_sort case final s?) 'sort': {s.name},
      },
      countResults: (sel) =>
          _shown(supplierId: sel['supplier']?.firstOrNull).length,
    );
    if (picked == null || !mounted) return;
    setState(() {
      _supplierId = picked['supplier']?.firstOrNull;
      final s = picked['sort']?.firstOrNull;
      _sort = KhoLotsSort.values.where((x) => x.name == s).firstOrNull;
    });
  }

  Future<void> _export(List<KhoLot> rows) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final bytes = buildXlsx(
        'Lô hàng',
        khoLotsExportRows(rows, cost: widget.access.cost),
      );
      final done = await ref.read(bytesFileSaverProvider)(
        fileName: khoLotsExportFile,
        bytes: bytes,
      );
      if (done && mounted) {
        showOmniToast(context, 'Đã lưu $khoLotsExportFile · ${rows.length} lô');
      }
    } on FileAccessError catch (e) {
      if (mounted) showOmniToast(context, e.message);
    } on Object {
      if (mounted) showOmniToast(context, 'Không lưu được tệp Excel.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final access = widget.access;
    final today = ref.watch(khoTodayProvider);
    final create = widget.onCreate;
    final rows = _shown(supplierId: _supplierId, sort: _sort);
    final filters = (_supplierId == null ? 0 : 1) + (_sort == null ? 0 : 1);
    return Scaffold(
      appBar: OmniAppBar(
        title: 'Lô hàng',
        actions: [
          if (access.read && rows.isNotEmpty)
            IconButton(
              key: const ValueKey('kho-lots-export'),
              tooltip: 'Xuất Excel hàng sắp về',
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
        bottom: access.read
            ? OmniSearchBottom(
                fieldKey: const ValueKey('kho-lots-search'),
                hint: 'Mã lô, invoice, nhà cung cấp',
                onChanged: (v) => setState(() => _q = v),
                onFilter: _filter,
                activeFilters: filters,
                filterKey: const ValueKey('kho-lots-filter'),
              )
            : null,
      ),
      body: OmniFabLayer(
        fab: access.read && create != null
            ? OmniLiquidFab(
                key: const ValueKey('kho-lots-new'),
                tooltip: 'Tạo đơn mua',
                onPressed: (_) => create(context),
              )
            : null,
        body: !access.read
            ? const OmniEmptyState(
                icon: LucideIcons.lock,
                title: 'Chưa có quyền xem lô hàng',
                message: 'Quản trị cấp quyền ở Cài đặt › Vai trò.',
              )
            : OmniAsyncView<List<KhoLot>>(
                value: widget.lots,
                onRetry: widget.onRetry,
                loading: const OmniSkeletonList(count: 6, height: 72),
                data: (all) => _list(context, all, rows, today),
              ),
      ),
    );
  }

  Widget _list(
    BuildContext context,
    List<KhoLot> all,
    List<KhoLot> rows,
    String today,
  ) {
    final base = khoLotsShown(all, q: _q, supplierId: _supplierId);
    final filtered = _q.trim().isNotEmpty || _supplierId != null;
    return RefreshIndicator(
      onRefresh: widget.onRefresh,
      child: ListView(
        key: const ValueKey('kho-lots-list'),
        physics: const AlwaysScrollableScrollPhysics(),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: EdgeInsets.fromLTRB(
          16,
          4,
          16,
          OmniFabLayer.listBottom(context, hasFab: widget.onCreate != null),
        ),
        children: [
          if (all.isNotEmpty) ...[
            _hero(all, today),
            const SizedBox(height: OmniGroupSection.gap),
          ],
          OmniPillFilter(
            key: const ValueKey('kho-lots-tabs'),
            padding: EdgeInsets.zero,
            items: [
              for (final t in KhoLotsTab.values)
                OmniPillFilterItem(
                  t.label,
                  tally: base.where((l) => khoLotInTab(l, t)).length,
                ),
            ],
            index: _tab.index,
            onChanged: (i) => setState(() => _tab = KhoLotsTab.values[i]),
          ),
          const SizedBox(height: OmniGroupSection.gap),
          if (rows.isNotEmpty)
            OmniGroupSection(
              dividerIndent: 16,
              children: [
                for (final l in rows)
                  KhoLotListRow(
                    key: ValueKey('kho-lot-${l.id}'),
                    lot: l,
                    today: today,
                    cost: widget.access.cost,
                    onTap: () => widget.onOpen(context, l),
                  ),
              ],
            )
          else if (all.isEmpty)
            OmniEmptyState(
              compact: true,
              icon: LucideIcons.truck,
              title: 'Chưa có lô hàng nào',
              message:
                  'Tạo đơn mua đầu tiên rồi nhập danh sách ${Vocab.unit} từ file Excel '
                  'của nhà cung cấp.',
              actionLabel: widget.onCreate == null ? null : 'Tạo đơn mua',
              onAction: widget.onCreate == null
                  ? null
                  : () => widget.onCreate!(context),
            )
          else if (filtered)
            OmniEmptyState.filtered(
              title: _q.trim().isEmpty
                  ? 'Không có lô khớp bộ lọc'
                  : 'Không có lô khớp "${_q.trim()}"',
            )
          else
            const OmniEmptyState(
              compact: true,
              icon: LucideIcons.truck,
              title: 'Không có lô nào ở trạng thái này.',
            ),
        ],
      ),
    );
  }

  /// Thẻ tổng (artifact nk-lots, nhãn web `lots.kpi.*`).
  Widget _hero(List<KhoLot> all, String today) {
    final k = KhoLotsKpi.of(all, today);
    final soon = k.soon;
    final stats = [
      OmniTotalStat(
        key: const ValueKey('kho-lots-transit'),
        value: '${k.transitLots} lô · ${KhoUi.units(k.transitUnits)}',
        label: 'Lô đang về',
      ),
      OmniTotalStat(
        key: const ValueKey('kho-lots-ordered'),
        value: '${k.orderedLots} lô',
        label: 'Đã chốt đơn, chưa gửi',
      ),
      OmniTotalStat(
        key: const ValueKey('kho-lots-soon'),
        value: soon == null ? '—' : KhoUi.dayMonth(soon.eta),
        warning: k.soonLate > 0,
        label: k.soonLate > 0
            ? 'Lô về gần nhất · trễ ${k.soonLate} ngày'
            : 'Lô về gần nhất',
      ),
    ];
    if (!widget.access.cost) {
      return OmniTotalCard(
        key: const ValueKey('kho-lots-total'),
        label: 'Lô đang về',
        trailingLabel: KhoUi.units(k.transitUnits),
        amount: '${k.transitLots} lô',
        stats: stats.skip(1).toList(),
      );
    }
    return OmniTotalCard(
      key: const ValueKey('kho-lots-total'),
      label: 'Còn phải trả nhà cung cấp',
      trailingLabel: '${k.owingLots} lô',
      amount: KhoUi.fxTotals(k.dueFx),
      stats: [
        ...stats,
        if (k.prepaidCodes.isNotEmpty)
          OmniTotalStat(
            key: const ValueKey('kho-lots-prepaid'),
            value: 'Trả trước ${KhoUi.fxTotals(k.prepaidFx)}',
            label: k.prepaidCodes.join(', '),
          ),
      ],
    );
  }
}

/// Một lô của danh sách (artifact nk-lots): "Mã · NCC", còn trả NCC; dòng
/// dưới theo trạng thái — Đã chốt đơn "Đặt 02/12 · 14 cây · chưa có ETA",
/// Đang về "Về 07/12 · 24 cây · đặt trước 3" (trễ: "01/12 · trễ 6 ngày" đỏ),
/// Đã về kho "Về 28/11 · 26 cây · Chờ chốt giá vốn"; nhãn trạng thái.
class KhoLotListRow extends StatelessWidget {
  const KhoLotListRow({
    super.key,
    required this.lot,
    required this.today,
    required this.onTap,
    this.cost = true,
  });

  final KhoLot lot;
  final String today;
  final bool cost;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l = lot;
    final due = cost ? l.totals.dueYen : null;
    final late = l.lateDays(today);
    final units = l.totals.newsQty > 0
        ? '${KhoUi.units(l.totals.units)} + ${KhoUi.pieces(l.totals.newsQty)}'
        : KhoUi.units(l.totals.units);
    final danger = TextStyle(
      color: OmniColors.dangerTextOf(context),
      fontWeight: FontWeight.w600,
    );
    final List<TextSpan> parts;
    final OmniTone tone;
    switch (l.stage) {
      case KhoLotStage.received:
        tone = OmniTone.success;
        parts = [
          TextSpan(text: 'Về ${KhoUi.dayMonth(l.receivedAt)} · $units · '),
          l.closed
              ? const TextSpan(text: 'Đã chốt giá vốn')
              : l.reclose
              ? TextSpan(text: 'Cần chốt lại', style: danger)
              : const TextSpan(text: 'Chờ chốt giá vốn'),
        ];
      case KhoLotStage.ordered:
        tone = OmniTone.neutral;
        parts = [
          TextSpan(
            text: [
              if (l.orderedAt != null) 'Đặt ${KhoUi.dayMonth(l.orderedAt)}',
              units,
            ].join(' · '),
          ),
          const TextSpan(text: ' · '),
          if (l.eta == null)
            const TextSpan(text: 'chưa có ETA')
          else if (late > 0)
            TextSpan(
              text: '${KhoUi.dayMonth(l.eta)} · trễ $late ngày',
              style: danger,
            )
          else
            TextSpan(text: 'Về ${KhoUi.dayMonth(l.eta)}'),
        ];
      default:
        tone = OmniTone.info;
        parts = [
          if (l.eta == null)
            const TextSpan(text: 'Chưa có ETA')
          else if (late > 0)
            TextSpan(
              text: '${KhoUi.dayMonth(l.eta)} · trễ $late ngày',
              style: danger,
            )
          else
            TextSpan(text: 'Về ${KhoUi.dayMonth(l.eta)}'),
          TextSpan(text: ' · $units'),
          if (l.totals.pre > 0)
            TextSpan(
              text: ' · đặt trước ${InventoryFormat.number(l.totals.pre)}',
            ),
        ];
    }
    return OmniMoneyRow(
      title: [l.code, ?l.supplierName].join(' · '),
      amount: KhoUi.due(due, l.fxCurrency),
      amountColor: KhoUi.dueColor(context, due),
      subtitle: Text.rich(TextSpan(children: parts), maxLines: 2),
      subtitleMaxLines: 2,
      status: OmniStatusLabel(label: khoLotStatusLabel(l), tone: tone),
      onTap: onTap,
    );
  }
}
