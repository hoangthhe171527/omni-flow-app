import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/utils/formatters.dart';
import '../../../design/components/components.dart';
import '../../../design/theme/omni_theme.dart';
import '../../../design/tokens/tokens.dart';
import '../../tasks/tasks.dart';
import '../application/ap_refurb_providers.dart';
import '../application/plans_providers.dart';
import '../domain/ap_refurb.dart';
import '../domain/plan.dart';
import 'widgets/ap_sheets.dart';
import 'widgets/no_workflow_page.dart';
import 'widgets/project_cover.dart';

/// Mục menu "Đàn cơ" — bảng theo tiến độ (yêu cầu anh Lê Nguyên 14/12/2026,
/// artifact AuGua6MUetXQumFHGXDf8Z đã duyệt; web `/work/acoustic`
/// `ApRefurbPage`). Ảnh bìa kế hoạch làm nền; chip chặng có số; mỗi chặng một
/// trang lướt ngang trên tấm đặc, ô lọc riêng (khách, đàn, serial, thợ — không
/// dấu cũng được); dòng gọn ~10 cây một màn. Cây TỰ nhảy chặng theo việc con
/// (API tính) — không kéo thả. Xác nhận: admin / quản lý mọi kế hoạch.
///
/// Đợt 3b: gói ngành không khai bộ máy bảng việc thì API trả 404 (RFC 9457) —
/// màn báo "gói ngành không có quy trình này" thay vì lỗi chung.
class AcousticBoardPage extends ConsumerWidget {
  const AcousticBoardPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final title = Vocab.boardName;
    final noWorkflow = NoWorkflowPage(
      title: title,
      stateKey: const ValueKey('acoustic-no-workflow'),
      message: 'Gói ngành của công ty không dùng bảng việc này.',
    );
    // Gói khai `workflows` mà không có bảng việc: không gọi API.
    if (!Vocab.catalogs.hasFlow(IndustryFlow.board)) return noWorkflow;
    final id = ref.watch(acousticPlanIdProvider);
    final planId = id.valueOrNull;
    if (planId != null && planId.isNotEmpty) {
      return ApBoardPage(planId: planId, title: title);
    }
    if (isNoWorkflowError(id.error)) return noWorkflow;
    return Scaffold(
      appBar: OmniAppBar(title: title, showAccount: true),
      body: OmniAsyncView(
        value: id,
        onRetry: () => ref.invalidate(acousticPlanIdProvider),
        data: (_) => OmniEmptyState(
          title: 'Chưa mở được bảng $title',
          message: 'Kéo xuống hoặc thử lại sau.',
        ),
      ),
    );
  }
}

/// Bảng Đàn cơ theo tiến độ của kế hoạch hệ thống [planId].
class ApBoardPage extends ConsumerStatefulWidget {
  const ApBoardPage({super.key, required this.planId, required this.title});

  final String planId;
  final String title;

  @override
  ConsumerState<ApBoardPage> createState() => _ApBoardPageState();
}

class _ApBoardPageState extends ConsumerState<ApBoardPage> {
  /// Mở ở Đang làm — chặng thợ xem nhiều nhất (artifact).
  int _page = ApStage.doing.index;
  late final _pager = PageController(initialPage: _page);
  final _queries = <ApStage, String>{};

  /// Chip đang chọn luôn nằm trong tầm nhìn khi lướt trang (artifact
  /// `scrollIntoView`): hàng chip rộng hơn 390 nên chip cuối ở ngoài màn.
  final _chipKeys = {for (final s in ApStage.values) s: GlobalKey()};

  void _select(int i) {
    setState(() => _page = i);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _chipKeys[ApStage.values[i]]?.currentContext;
      if (ctx == null || !ctx.mounted) return;
      Scrollable.ensureVisible(
        ctx,
        alignment: 0.5,
        duration: MediaQuery.disableAnimationsOf(ctx)
            ? Duration.zero
            : OmniDuration.base,
      );
    });
  }

  @override
  void dispose() {
    _pager.dispose();
    super.dispose();
  }

  void _go(int i) {
    _select(i);
    final reduce = MediaQuery.disableAnimationsOf(context);
    if (reduce) {
      _pager.jumpToPage(i);
    } else {
      _pager.animateToPage(
        i,
        duration: OmniDuration.slow,
        curve: OmniCurves.standard,
      );
    }
  }

  Future<void> _create() async {
    final created = await showApCreateSheet(context);
    if (created && mounted) {
      _go(ApStage.todo.index);
      showOmniToast(context, 'Đã tạo · nằm ở Chưa làm');
    }
  }

  Future<void> _confirm(ApRow row) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    await apConfirm(ref, messenger, row);
  }

  void _open(ApRow row, {required bool canEdit, required bool canConfirm}) {
    showApDetailSheet(
      context,
      row: row,
      canEdit: canEdit,
      canConfirm: canConfirm,
    );
  }

  @override
  Widget build(BuildContext context) {
    final plan = ref.watch(planProvider(widget.planId)).valueOrNull;
    final rights = ref.watch(planPermissionsProvider);
    final canEdit = plan != null && rights.canEditTasks(plan);
    final canConfirm = ref.watch(taskAccessProvider).isAssigner;
    final board = ref.watch(apBoardProvider);
    final data = board.valueOrNull;
    final light = Theme.of(context).brightness == Brightness.light;

    final bar = OmniAppBar(title: widget.title, showAccount: true);
    final PreferredSizeWidget appBar = light
        ? PreferredSize(
            preferredSize: bar.preferredSize,
            child: Theme(
              data: OmniTheme.dark(Theme.of(context).platform),
              child: bar,
            ),
          )
        : bar;

    final fab = canEdit
        ? OmniLiquidFab(
            key: const Key('ap-create'),
            tooltip: 'Tạo việc',
            onPressed: (_) => _create(),
          )
        : null;

    final body = OmniFabLayer(
      fab: fab,
      body: OmniTopBarOverlap.wrap(
        child: Builder(
          builder: (context) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(height: OmniTopBarOverlap.of(context)),
              // Chip chặng trên ảnh bìa: theme tối để viên đọc rõ trên nền
              // ảnh đã phủ lớp tối (đang chọn = nền sáng chữ đậm).
              Theme(
                data: OmniTheme.dark(Theme.of(context).platform),
                child: OmniPillFilter(
                  key: const Key('ap-stages'),
                  semanticsLabel: 'Chặng',
                  index: _page,
                  onChanged: _go,
                  items: [
                    for (final s in ApStage.values)
                      OmniPillFilterItem(
                        s.label,
                        key: _chipKeys[s],
                        tally: data?.countOf(s),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: OmniSpacing.sm),
              Expanded(
                child: PageView(
                  key: const Key('ap-pages'),
                  controller: _pager,
                  onPageChanged: _select,
                  children: [
                    for (final s in ApStage.values)
                      _StagePage(
                        key: Key('ap-page-${s.name}'),
                        stage: s,
                        board: board,
                        query: _queries[s] ?? '',
                        onQuery: (v) => setState(() => _queries[s] = v),
                        hasFab: fab != null,
                        canConfirm: canConfirm,
                        onOpen: (r) =>
                            _open(r, canEdit: canEdit, canConfirm: canConfirm),
                        onConfirm: _confirm,
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        extendBodyBehindAppBar: true,
        backgroundColor: Colors.transparent,
        appBar: appBar,
        body: _Cover(plan: plan, child: body),
      ),
    );
  }
}

/// Ảnh bìa kế hoạch (đã duyệt 09/12) + lớp tối để chữ trắng đọc được.
class _Cover extends StatelessWidget {
  const _Cover({required this.plan, required this.child});

  final Plan? plan;
  final Widget child;

  @override
  Widget build(BuildContext context) => ProjectCoverSurface(
    key: const Key('ap-background'),
    cover: plan?.cover,
    color: plan?.color,
    child: DecoratedBox(
      decoration: const BoxDecoration(gradient: OmniCovers.photoScrim),
      child: child,
    ),
  );
}

/// Một chặng: tấm đặc bo 16 gồm đầu (tên · số · khoảng), ô lọc, danh sách.
class _StagePage extends ConsumerWidget {
  const _StagePage({
    super.key,
    required this.stage,
    required this.board,
    required this.query,
    required this.onQuery,
    required this.hasFab,
    required this.canConfirm,
    required this.onOpen,
    required this.onConfirm,
  });

  final ApStage stage;
  final AsyncValue<ApBoard> board;
  final String query;
  final ValueChanged<String> onQuery;
  final bool hasFab;
  final bool canConfirm;
  final ValueChanged<ApRow> onOpen;
  final ValueChanged<ApRow> onConfirm;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final data = board.valueOrNull;
    final all = data?.of(stage) ?? const <ApRow>[];
    final rows = all.where((r) => r.matches(query)).toList();
    final bottom = OmniFabLayer.listBottom(context, hasFab: hasFab);

    final Widget list;
    if (data == null && board.hasError) {
      list = OmniErrorView(
        error: board.error!,
        onRetry: () => ref.invalidate(apBoardProvider),
      );
    } else if (data == null) {
      list = const Padding(
        padding: EdgeInsets.all(OmniSpacing.lg),
        child: OmniSkeletonList(inline: true, height: 60),
      );
    } else {
      final today = VnTime.today();
      final older = stage == ApStage.confirmed && data.confirmedOlder > 0;
      list = RefreshIndicator.adaptive(
        onRefresh: () async => ref.invalidate(apBoardProvider),
        child: rows.isEmpty && !older
            ? ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.fromLTRB(16, 32, 16, bottom),
                children: [
                  Text(
                    query.trim().isEmpty ? 'Chưa có cây' : 'Không có cây khớp',
                    key: Key('ap-empty-${stage.name}'),
                    textAlign: TextAlign.center,
                    style: OmniType.bodySm.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              )
            : ListView.separated(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.only(bottom: bottom),
                itemCount: rows.length + (older ? 1 : 0),
                separatorBuilder: (_, _) => Divider(
                  height: 1,
                  thickness: 1,
                  indent: 92,
                  color: scheme.outlineVariant,
                ),
                itemBuilder: (context, i) {
                  if (i == rows.length) {
                    return ApOlderBlock(
                      days: data.recentDays,
                      query: query,
                      onOpen: onOpen,
                    );
                  }
                  final r = rows[i];
                  return ApRowTile(
                    key: Key('ap-row-${r.id}'),
                    row: r,
                    today: today,
                    onTap: () => onOpen(r),
                    onConfirm: canConfirm && r.confirmable
                        ? () => onConfirm(r)
                        : null,
                  );
                },
              ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: OmniSpacing.md),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.surface,
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(OmniRadius.xl),
          ),
        ),
        child: ClipRRect(
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(OmniRadius.xl),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Tên chặng đã ở chip đang chọn: đầu tấm chỉ nói số cây + điều
              // kiện của chặng (chấm điểm 14/12: bỏ lặp, "1–7/10" phải rõ).
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                child: Text(
                  '${data?.countOf(stage) ?? '–'} cây · ${stage.hint}',
                  key: Key('ap-head-${stage.name}'),
                  style: OmniType.bodySm.copyWith(
                    color: scheme.onSurfaceVariant,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: OmniSearchField(
                  fieldKey: Key('ap-filter-${stage.name}'),
                  hint: 'Khách, đàn, serial, thợ',
                  debounce: Duration.zero,
                  dense: true,
                  initialValue: query,
                  onChanged: onQuery,
                ),
              ),
              Expanded(child: list),
            ],
          ),
        ),
      ),
    );
  }
}

/// Dòng một cây (artifact `.ar`): ô x/y 46×28 · tên đàn đậm + serial xám ·
/// khách (hoặc "Chưa có khách") + "Trễ N ngày" đỏ · "Xác nhận" viền bên phải.
class ApRowTile extends StatelessWidget {
  const ApRowTile({
    super.key,
    required this.row,
    required this.today,
    required this.onTap,
    this.onConfirm,
  });

  final ApRow row;
  final DateTime today;
  final VoidCallback onTap;
  final VoidCallback? onConfirm;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final p = row.piano;
    final late = row.lateDays(today);
    final customer = row.ap.customer;
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 60),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
          child: Row(
            children: [
              ApProgressBadge(done: row.ap.done, total: row.ap.total),
              const SizedBox(width: OmniSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text.rich(
                      TextSpan(
                        text: p.name,
                        children: [
                          if (p.serial != null && p.serial!.isNotEmpty)
                            TextSpan(
                              text: '  ${p.serial}',
                              style: TextStyle(
                                color: scheme.onSurfaceVariant,
                                fontWeight: FontWeight.w400,
                              ),
                            ),
                        ],
                      ),
                      // Tối đa 2 dòng: serial không bị cắt khi có nút Xác nhận.
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: OmniType.bodyStrong.copyWith(
                        color: scheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text.rich(
                      TextSpan(
                        text: customer ?? 'Chưa có khách',
                        children: [
                          if (late > 0)
                            TextSpan(
                              text: ' · Trễ $late ngày',
                              style: TextStyle(
                                color: OmniColors.dangerTextOf(context),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: OmniType.caption.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              if (onConfirm != null) ...[
                const SizedBox(width: OmniSpacing.sm),
                OutlinedButton(
                  key: Key('ap-confirm-${row.id}'),
                  onPressed: onConfirm,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 36),
                    tapTargetSize: MaterialTapTargetSize.padded,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    textStyle: OmniType.bodySm.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  child: Semantics(
                    label: 'Xác nhận ${p.name}',
                    excludeSemantics: true,
                    child: const Text('Xác nhận'),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Ô x/y 46×28 bo 6: thang màu 11/11 của thẻ bảng (đỏ < 60%, cam < 90%, xanh
/// dương còn lại; app không chữ xanh lá) — 0 xong để xám, chưa làm không phải
/// lỗi; đủ thì thêm dấu ✓. Không có việc con: "—".
class ApProgressBadge extends StatelessWidget {
  const ApProgressBadge({super.key, required this.done, required this.total});

  final int done;
  final int total;

  @override
  Widget build(BuildContext context) {
    final tone = done <= 0
        ? OmniTone.neutral
        : switch (progressLevelOf(done, total)) {
            ProgressLevel.low => OmniTone.danger,
            ProgressLevel.mid => OmniTone.warning,
            ProgressLevel.near || ProgressLevel.done => OmniTone.info,
            null => OmniTone.neutral,
          };
    final (fg, bg) = tone.of(context);
    final full = total > 0 && done >= total;
    return Semantics(
      label: total == 0 ? 'Chưa có việc con' : '$done trên $total việc con',
      excludeSemantics: true,
      child: Container(
        // Rộng tối thiểu bằng ô "✓10/10": cột tên thẳng hàng mọi dòng; chữ
        // phóng to thì ô giãn theo (không thu số).
        constraints: const BoxConstraints(minWidth: 64, minHeight: 28),
        padding: const EdgeInsets.symmetric(horizontal: 6),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(OmniRadius.sm),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (full) ...[
              Icon(LucideIcons.check, size: 12, color: fg),
              const SizedBox(width: 2),
            ],
            Text(
              total == 0 ? '—' : '$done/$total',
              style: OmniType.caption.copyWith(
                color: fg,
                fontWeight: FontWeight.w700,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
