import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/nav/shell_bar_inset.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../kpi/kpi.dart';
import '../../tasks/tasks.dart';
import '../application/ep_refurb_providers.dart';
import '../application/plans_providers.dart';
import '../domain/ep_refurb.dart';
import '../routes.dart';
import 'widgets/ep_sheets.dart';
import 'widgets/no_workflow_page.dart';
import 'widgets/other_team_page.dart';

/// Màn "Đàn điện" (artifact viec-dien · viec-dien-chon · viec-loc-cot, duyệt
/// 07/12/2026; đồng bộ web `/work/electric`): thanh KPI tháng của bảng ·
/// thanh lọc Tất cả · Chờ admin kiểm tra · Chờ làm · Chờ duyệt · Lỗi · Không
/// thấy · Đã xong tháng này · ô tìm + nút lọc cột · mỗi cây một dòng. Quản
/// lý: khay đáy "Tạo việc" + "Duyệt cả n cây" (cây thiếu ảnh bỏ qua, báo
/// trước); chạm giữ / nút "Chọn nhiều" → chọn nhiều: Đổi yêu cầu · Duyệt n
/// cây. Chạm dòng → chi tiết (trong nhánh tab: thanh tab giữ mục).
class EpRefurbPage extends ConsumerStatefulWidget {
  const EpRefurbPage({super.key});

  @override
  ConsumerState<EpRefurbPage> createState() => _EpRefurbPageState();
}

class _EpRefurbPageState extends ConsumerState<EpRefurbPage> {
  EpFilter _filter = EpFilter.all;
  String _q = '';
  EpColView _cols = const EpColView();
  bool _selecting = false;
  final _sel = <String>{};
  bool _busy = false;

  bool get _done => _filter == EpFilter.done;
  bool get _archived => _filter == EpFilter.archived;

  /// Dòng đang hiện: thanh lọc + ô tìm, rồi lọc / sắp xếp theo cột (chỉ bảng
  /// chưa xong, như web).
  List<EpRow> _visible(EpList data) {
    final base = filterEpRows(
      data.rows,
      _done || _archived ? EpFilter.all : _filter,
      _q,
    );
    return _done || _archived ? base : _cols.apply(base);
  }

  void _toggle(String id) => setState(() {
    if (!_sel.remove(id)) _sel.add(id);
    if (_sel.isEmpty) _selecting = false;
  });

  void _endSelect() => setState(() {
    _selecting = false;
    _sel.clear();
  });

  Future<void> _openCols(List<EpRow> open) async {
    final picked = await showEpColSheet(
      context,
      rows: open.where((r) => !r.done).toList(),
      view: _cols,
      show: ref.read(epRowShowProvider),
    );
    if (picked == null || !mounted) return;
    setState(() => _cols = picked.view);
    ref.read(epRowShowProvider.notifier).set(picked.show);
  }

  /// Sheet KPI tháng (chỉ xem). Giao / sửa KPI chỉ ở Cài đặt xưởng.
  Future<void> _openKpi(String projectId) async {
    await showBoardKpiSheet(
      context,
      projectId: projectId,
      boardName: epScreenTitle,
    );
  }

  Future<void> _approve(List<EpRow> rows) async {
    if (_busy) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      final ok = await epApprove(ref, messenger, rows);
      if (ok && mounted) _endSelect();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _bulkRequest(List<EpRow> rows) async {
    final current = rows.map((r) => r.request).toSet();
    final picked = await showEpRequestSheet(
      context,
      count: rows.length,
      current: current.length == 1 ? current.first : null,
    );
    if (picked == null || !mounted) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final act = ref.read(epRefurbActionsProvider);
    try {
      await act.setRequests([for (final r in rows) r.id], picked);
      showOmniToast(
        null,
        'Đã đổi yêu cầu ${rows.length} ${Vocab.unit}.',
        messenger: messenger,
      );
      if (mounted) _endSelect();
    } on Object catch (e) {
      showOmniToast(null, epFailText(e), messenger: messenger);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _unarchive(EpRow row) async {
    if (_busy) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final act = ref.read(epRefurbActionsProvider);
    try {
      await act.setArchived(row.id, false);
      showOmniToast(
        null,
        'Đã bỏ lưu trữ ${row.name}.',
        messenger: messenger,
        actionLabel: 'Hoàn tác',
        onAction: () {
          act.setArchived(row.id, true).catchError((Object e) {
            showOmniToast(null, epFailText(e), messenger: messenger);
          });
        },
      );
    } on Object catch (e) {
      showOmniToast(null, epFailText(e), messenger: messenger);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Mở thẳng route khi gói ngành không có quy trình checklist (biết trước
    // qua `workflows`, hoặc API 404 RFC 9457): như màn Đàn cơ.
    if (!Vocab.catalogs.hasFlow(IndustryFlow.checklist)) {
      return NoWorkflowPage(
        title: epScreenTitle,
        stateKey: const ValueKey('ep-no-workflow'),
      );
    }
    final open = ref.watch(epListProvider(false));
    if (isNoWorkflowError(open.error)) {
      return NoWorkflowPage(
        title: epScreenTitle,
        stateKey: const ValueKey('ep-no-workflow'),
      );
    }
    if (!open.hasValue && isOtherTeamError(open.error)) {
      final own = ref.watch(acousticPlanIdProvider);
      return OtherTeamPage(
        title: epScreenTitle,
        ownRoute: PlanRoutes.acoustic,
        ownName: Vocab.boardName,
        hasOwn: own.isLoading ? null : own.hasValue,
      );
    }
    final list = _archived
        ? ref.watch(epArchivedListProvider)
        : _done
        ? ref.watch(epListProvider(true))
        : open;
    final openRows = open.valueOrNull?.rows ?? const <EpRow>[];
    final counts = open.valueOrNull?.counts;
    final projectId = open.valueOrNull?.projectId ?? '';
    final manager = ref.watch(taskAccessProvider).isAssigner;
    final today = vnToday();
    final visible = list.valueOrNull == null
        ? const <EpRow>[]
        : _visible(list.valueOrNull!);

    // DD-17: nút duyệt cả luôn hiện khi còn cây chờ duyệt (không theo tab).
    final readyRows = openRows
        .where((r) => !r.done && r.mark == EpMark.ready)
        .toList();
    final readyOk = readyRows.where(canApproveNow).length;
    final selRows = visible.where((r) => _sel.contains(r.id)).toList();
    final selReady = selRows
        .where((r) => !r.done && r.mark == EpMark.ready)
        .length;
    final selOk = selRows.where(canApproveNow).length;

    final OmniBottomDock? dock;
    if (_selecting) {
      dock = OmniBottomDock(
        key: const ValueKey('ep-sel-dock'),
        action: Row(
          children: [
            if (manager && !_done)
              Expanded(
                child: OutlinedButton(
                  key: const ValueKey('ep-sel-request'),
                  onPressed: _busy || selRows.isEmpty
                      ? null
                      : () => _bulkRequest(selRows),
                  child: const Text('Đổi yêu cầu', maxLines: 1),
                ),
              ),
            if (manager && !_done && selReady > 0)
              const SizedBox(width: OmniSpacing.sm),
            if (manager && selReady > 0)
              Expanded(
                child: FilledButton(
                  key: const ValueKey('ep-sel-approve'),
                  onPressed: _busy || selOk == 0
                      ? null
                      : () => _approve(selRows),
                  child: Text('Duyệt $selOk ${Vocab.unit}', maxLines: 1),
                ),
              ),
          ],
        ),
      );
    } else if (manager && !_done && !_archived) {
      final noPhoto = readyRows.length - readyOk;
      dock = OmniBottomDock(
        key: const ValueKey('ep-dock'),
        extra: [
          if (readyRows.isNotEmpty && noPhoto > 0)
            Text(
              '$noPhoto ${Vocab.unit} cần ảnh, sẽ bỏ qua',
              key: const ValueKey('ep-dock-hint'),
              textAlign: TextAlign.center,
              style: OmniType.caption.copyWith(
                color: OmniColors.warningTextOf(context),
                fontWeight: FontWeight.w600,
              ),
            ),
        ],
        action: Row(
          children: [
            Expanded(
              child: OutlinedButton(
                key: const ValueKey('ep-create'),
                onPressed: () =>
                    epPushSub(context, PlanRoutes.electricCreatePath),
                child: const Text('Tạo việc', maxLines: 1),
              ),
            ),
            if (readyRows.isNotEmpty) ...[
              const SizedBox(width: OmniSpacing.sm),
              Expanded(
                child: FilledButton(
                  key: const ValueKey('ep-approve-all'),
                  onPressed: _busy || readyOk == 0
                      ? null
                      : () => _approve(readyRows),
                  child: Text('Duyệt cả $readyOk ${Vocab.unit}', maxLines: 1),
                ),
              ),
            ],
          ],
        ),
      );
    } else {
      dock = null;
    }

    final bottom = dock != null
        ? OmniDockLayer.listBottom(context, rows: dock.extra.isEmpty ? 1 : 2)
        : ShellBarInset.coveredBottom(context) + 24;

    final body = RefreshIndicator.adaptive(
      onRefresh: () async {
        ref
          ..invalidate(epListProvider(false))
          ..invalidate(epListProvider(true))
          ..invalidate(epArchivedListProvider)
          ..invalidate(boardKpiProvider);
      },
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          // Thanh KPI tháng của bảng (dùng chung với Đàn cơ, artifact
          // Nc9dy1vNvmgpSBH4QvL4Gk duyệt 15/12/2026) thay dải KPI cũ.
          if (!_selecting && projectId.isNotEmpty)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(
                OmniSpacing.lg,
                OmniSpacing.md,
                OmniSpacing.lg,
                0,
              ),
              sliver: SliverToBoxAdapter(
                child: BoardKpiBar(
                  projectId: projectId,
                  onOpen: () => _openKpi(projectId),
                ),
              ),
            ),
          SliverToBoxAdapter(
            child: SizedBox(
              height: 52,
              child: ListView(
                key: const ValueKey('ep-filters'),
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(
                  OmniSpacing.lg,
                  OmniSpacing.md,
                  OmniSpacing.lg,
                  0,
                ),
                children: [
                  for (final f in EpFilter.values)
                    // Đợt 3b (DD-03): ô "Chờ admin kiểm tra" chỉ khi API trả
                    // `counts.check`.
                    if (f != EpFilter.check || counts?.check != null)
                      Padding(
                        padding: const EdgeInsets.only(right: OmniSpacing.sm),
                        // Số đỏ chỉ cho mục cần xử lý (Chờ admin kiểm tra,
                        // Lỗi); còn lại số xám.
                        child: OmniPill(
                          key: ValueKey('ep-f-${f.name}'),
                          label: f.label,
                          count: _hot(f) ? counts?.countOf(f, openRows) : null,
                          tally: _hot(f) ? null : counts?.countOf(f, openRows),
                          selected: _filter == f,
                          onTap: () => setState(() {
                            _filter = f;
                            _sel.clear();
                            _selecting = false;
                          }),
                        ),
                      ),
                ],
              ),
            ),
          ),
          if (!_selecting && manager && !_done && visible.isNotEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  OmniSpacing.xl,
                  OmniSpacing.sm + 2,
                  OmniSpacing.xl,
                  0,
                ),
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        '${visible.length} ${Vocab.unit} chờ',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: OmniType.micro.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    const SizedBox(width: OmniSpacing.sm),
                    Expanded(
                      child: Text(
                        'Nhấn giữ chọn nhiều',
                        textAlign: TextAlign.end,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: OmniType.micro.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ...switch (list) {
            AsyncData(:final value) => _rows(
              context,
              value,
              visible,
              today,
              bottom,
              manager,
            ),
            AsyncError(:final error) => [
              SliverFillRemaining(
                hasScrollBody: false,
                child: OmniErrorView(
                  error: error,
                  onRetry: () => _archived
                      ? ref.invalidate(epArchivedListProvider)
                      : ref.invalidate(epListProvider(_done)),
                ),
              ),
            ],
            _ => [
              const SliverPadding(
                padding: EdgeInsets.all(OmniSpacing.lg),
                sliver: SliverToBoxAdapter(
                  child: OmniSkeletonList(inline: true, height: 56),
                ),
              ),
            ],
          },
        ],
      ),
    );

    return PopScope(
      canPop: !_selecting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _selecting) _endSelect();
      },
      child: Scaffold(
        appBar: _selecting
            ? _SelectBar(
                count: _sel.length,
                total: visible.length,
                allSelected:
                    visible.isNotEmpty && _sel.length == visible.length,
                onCancel: _endSelect,
                onAll: () => setState(() {
                  if (_sel.length == visible.length) {
                    _sel.clear();
                  } else {
                    _sel
                      ..clear()
                      ..addAll(visible.map((r) => r.id));
                  }
                }),
              )
            : OmniAppBar(
                title: epScreenTitle,
                bottom: OmniSearchBottom(
                  fieldKey: const ValueKey('ep-search'),
                  hint: 'Tìm hãng, model, serial, khách…',
                  debounce: const Duration(milliseconds: 200),
                  onChanged: (v) => setState(() => _q = v),
                  filterKey: const ValueKey('ep-col-filter'),
                  onFilter: _done || _archived
                      ? null
                      : () => _openCols(openRows),
                  activeFilters: EpCol.values.where(_cols.touches).length,
                ),
              ),
        body: OmniDockLayer(body: body, dock: dock),
      ),
    );
  }

  static bool _hot(EpFilter f) => f == EpFilter.check || f == EpFilter.error;

  List<Widget> _rows(
    BuildContext context,
    EpList data,
    List<EpRow> rows,
    String today,
    double bottom,
    bool manager,
  ) {
    if (rows.isEmpty) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: data.rows.isEmpty
              ? OmniEmptyState(
                  icon: _archived ? LucideIcons.archive : LucideIcons.piano,
                  title: _archived
                      ? 'Chưa có ${Vocab.unit} nào đang lưu trữ'
                      : _done
                      ? 'Tháng này chưa có ${Vocab.unit} nào được duyệt.'
                      : epPianoChecklist
                      ? 'Chưa có ${Vocab.unit} đàn điện nào cần làm'
                      : 'Chưa có ${Vocab.unit} nào cần làm',
                  message: _done || _archived
                      ? null
                      : 'Tạo việc từ đơn hàng hoặc chọn ${Vocab.unit} trong tồn kho.',
                )
              : OmniEmptyState.filtered(
                  title: 'Không có ${Vocab.unit} nào khớp bộ lọc',
                  actionLabel: 'Bỏ lọc',
                  onAction: () => setState(() {
                    _cols = const EpColView();
                    _filter = EpFilter.all;
                  }),
                ),
        ),
      ];
    }
    final show = ref.watch(epRowShowProvider);
    final (_, warnBg) = OmniTone.warning.of(context);
    final scheme = Theme.of(context).colorScheme;
    return [
      if (_archived)
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(
            OmniSpacing.lg,
            OmniSpacing.xs,
            OmniSpacing.lg,
            0,
          ),
          sliver: SliverToBoxAdapter(
            child: Text(
              'Tạm ẩn khỏi danh sách cần làm · không tính vào KPI tháng.',
              style: OmniType.caption.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
        ),
      SliverPadding(
        padding: EdgeInsets.fromLTRB(
          OmniSpacing.lg,
          OmniSpacing.md,
          OmniSpacing.lg,
          bottom,
        ),
        sliver: OmniSliverGroup(
          dividerIndent: 54,
          itemCount: rows.length,
          itemBuilder: (context, i) {
            final r = rows[i];
            final due = dueInfo(r.dueDate, today);
            final needPhoto =
                !r.done &&
                !_archived &&
                r.mark == EpMark.ready &&
                r.photoCount == 0;
            final customerText = r.customerName == null
                ? 'Hàng chưa bán'
                : shortCustomerName(r.customerName);
            final restParts = [
              if (r.specs.isNotEmpty) r.specs,
              if (due != null)
                due.label == null || r.done
                    ? due.date
                    : '${due.date} ${due.label}',
              if (show.lot && r.lotCode != null) 'Lô ${r.lotCode}',
              if (show.markBy && r.markByName != null) r.markByName!,
              // Lý do thợ báo Lỗi / Không thấy (ghi chú) hiện lại trên dòng.
              if (r.flagged && r.note.trim().isNotEmpty) r.note.trim(),
            ];
            final sub = [
              r.request.short,
              customerText,
              ...restParts,
            ].join(' · ');
            final subtitleWidget = Text.rich(
              TextSpan(
                style: OmniType.caption.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
                children: [
                  TextSpan(text: '${r.request.short} · '),
                  TextSpan(
                    text: customerText,
                    style: r.customerName != null
                        ? TextStyle(
                            color: scheme.onSurface,
                            fontWeight: FontWeight.w600,
                          )
                        : null,
                  ),
                  if (restParts.isNotEmpty)
                    TextSpan(text: ' · ${restParts.join(' · ')}'),
                ],
              ),
            );
            final selected = _sel.contains(r.id);
            final row = OmniGroupRow(
              key: ValueKey('ep-${r.id}'),
              icon: _selecting
                  ? null
                  : _archived
                  ? LucideIcons.archive
                  : LucideIcons.keyboard,
              leading: _selecting ? OmniCheckMark(checked: selected) : null,
              title: r.name,
              subtitleWidget: subtitleWidget,
              error: _selecting && needPhoto ? '0 ảnh · cần ảnh' : null,
              chevron: false,
              selected: _selecting && selected,
              semanticsLabel: _archived
                  ? '${r.name}, Đã lưu trữ, $sub'
                  : '${r.name}, ${r.done ? 'Sẵn sàng' : r.mark.label}, $sub',
              trailing: _archived
                  ? (manager
                        ? OutlinedButton.icon(
                            key: ValueKey('ep-unarchive-${r.id}'),
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 34),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                              ),
                              visualDensity: VisualDensity.compact,
                            ),
                            onPressed: _busy ? null : () => _unarchive(r),
                            icon: const Icon(
                              LucideIcons.archiveRestore,
                              size: 14,
                            ),
                            label: const Text('Bỏ lưu trữ', maxLines: 1),
                          )
                        : const OmniStatusLabel(label: 'Đã lưu trữ'))
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        EpStatusOf(row: r),
                        if (!r.done && r.mark == EpMark.ready) ...[
                          const SizedBox(height: OmniSpacing.xs),
                          Text(
                            '${r.photoCount} ảnh',
                            style: OmniType.caption.copyWith(
                              color: needPhoto
                                  ? OmniColors.dangerTextOf(context)
                                  : scheme.onSurfaceVariant,
                              fontWeight: needPhoto ? FontWeight.w600 : null,
                            ),
                          ),
                        ],
                      ],
                    ),
              onTap: _selecting
                  ? () => _toggle(r.id)
                  : () => epPushSub(
                      context,
                      r.id,
                      query: {
                        if (_done) 'done': '1',
                        if (_archived) 'archived': '1',
                      },
                    ),
            );
            final tile = manager && !_done && !_archived && !_selecting
                ? GestureDetector(
                    onLongPress: () => setState(() {
                      _selecting = true;
                      _sel.add(r.id);
                    }),
                    child: row,
                  )
                : row;
            return !_archived && isUrgent(r, today)
                ? DecoratedBox(
                    decoration: BoxDecoration(
                      color: warnBg.withValues(alpha: .55),
                    ),
                    child: tile,
                  )
                : tile;
          },
        ),
      ),
    ];
  }
}

/// Thanh trên khi chọn nhiều (artifact viec-dien-chon): Bỏ chọn · n cây ·
/// Chọn tất cả.
class _SelectBar extends StatelessWidget implements PreferredSizeWidget {
  const _SelectBar({
    required this.count,
    required this.total,
    required this.allSelected,
    required this.onCancel,
    required this.onAll,
  });

  final int count;
  final int total;
  final bool allSelected;
  final VoidCallback onCancel;
  final VoidCallback onAll;

  @override
  Size get preferredSize => const Size.fromHeight(52);

  @override
  Widget build(BuildContext context) => SafeArea(
    bottom: false,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: OmniSpacing.sm),
      child: OmniCenteredBar(
        minHeight: 52,
        left: OmniSheetTextAction(
          key: const ValueKey('ep-sel-cancel'),
          label: 'Bỏ chọn',
          onPressed: onCancel,
        ),
        middle: Text(
          total > 0 ? 'Đã chọn $count / $total' : '$count ${Vocab.unit}',
          key: const ValueKey('ep-sel-count'),
          style: OmniType.navTitle.copyWith(fontFeatures: OmniType.tabular),
          maxLines: 1,
        ),
        right: OmniSheetTextAction(
          key: const ValueKey('ep-sel-all'),
          label: allSelected ? 'Bỏ chọn hết' : 'Chọn tất cả',
          onPressed: onAll,
        ),
      ),
    ),
  );
}
