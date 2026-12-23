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
import '../application/ep_refurb_providers.dart';
import '../application/plans_providers.dart';
import '../domain/ap_refurb.dart';
import '../domain/plan.dart';
import '../domain/progress_board.dart';
import '../routes.dart';
import 'widgets/ap_board_sheets.dart';
import 'widgets/ap_sheets.dart';
import 'widgets/no_workflow_page.dart';
import 'widgets/other_team_page.dart';
import 'widgets/project_cover.dart';

/// Mục menu "Đàn cơ" — bảng theo tiến độ (yêu cầu anh Lê Nguyên 14/12/2026,
/// artifact PGyjCfWxvS2uweCee55odf đã duyệt; web `/work/acoustic`
/// `ApRefurbPage`). Ảnh bìa kế hoạch làm nền; chip giai đoạn có số; mỗi giai
/// đoạn một trang lướt ngang trên tấm đặc; thanh KPI tháng + lọc theo khách
/// (ô tìm đã bỏ 15/12/2026); dòng gọn ~10 cây một màn. Cây TỰ sang giai đoạn
/// theo việc con (API tính) — không
/// kéo thả. Xác nhận: admin / quản lý mọi kế hoạch.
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
    if (isOtherTeamError(id.error)) {
      final own = ref.watch(epListProvider(false));
      return OtherTeamPage(
        title: title,
        ownRoute: PlanRoutes.electric,
        ownName: Vocab.checklistName,
        hasOwn: own.isLoading ? null : own.hasValue,
      );
    }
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
///
/// Trang = giai đoạn THẬT của kế hoạch (`section_id`, như web). Thanh KPI
/// tháng + lọc theo khách cho cả bảng (duyệt 15/12/2026): số trên chip = số
/// cây khớp, chip 0 cây mờ đi nhưng vẫn giữ chỗ để lướt không nhảy trang. Viên
/// chip trượt theo ngón tay. Người quản lý kế hoạch có nút Cài đặt bảng.
class ApBoardPage extends ConsumerStatefulWidget {
  const ApBoardPage({super.key, required this.planId, required this.title});

  final String planId;
  final String title;

  @override
  ConsumerState<ApBoardPage> createState() => _ApBoardPageState();
}

class _ApBoardPageState extends ConsumerState<ApBoardPage> {
  /// Mở ở trang thứ hai (Đang làm — chặng thợ xem nhiều nhất, artifact).
  int _page = 1;
  late final _pager = PageController(initialPage: _page);
  late final _position = ValueNotifier<double>(_page.toDouble());
  ApFilter _filter = const ApFilter();
  bool _autoLoadOlder = false;

  /// Bộ lọc của lượt dựng trước — đổi lọc thì đưa trang khớp vào tầm nhìn.
  ApFilter? _seen;

  /// Chip đang chọn luôn nằm trong tầm nhìn khi lướt trang.
  final _chipKeys = <String, GlobalKey>{};
  GlobalKey _chipKey(String id) => _chipKeys.putIfAbsent(id, GlobalKey.new);
  List<String> _ids = const [];

  @override
  void initState() {
    super.initState();
    _pager.addListener(() {
      if (_pager.hasClients && _pager.position.haveDimensions) {
        _position.value = _pager.page ?? _page.toDouble();
      }
    });
  }

  @override
  void dispose() {
    _pager.dispose();
    _position.dispose();
    super.dispose();
  }

  void _select(int i) {
    setState(() => _page = i);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (i >= _ids.length) return;
      final ctx = _chipKeys[_ids[i]]?.currentContext;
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

  void _go(int i) {
    _select(i);
    if (!_pager.hasClients) return;
    if (MediaQuery.disableAnimationsOf(context)) {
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
      _go(0);
      showOmniToast(context, 'Đã tạo · nằm ở giai đoạn đầu');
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

  Future<void> _openFilter(List<ApRow> rows, DateTime today) async {
    final f = await showApFilterSheet(
      context,
      filter: _filter,
      rows: rows,
      today: today,
    );
    if (f != null && mounted) setState(() => _filter = f);
  }

  /// Đổi tìm / lọc mà trang đang xem không còn cây khớp: sang trang khớp đầu.
  void _followFilter(List<List<ApRow>> shown) {
    if (_seen == _filter) return;
    final changed = _seen != null;
    _seen = _filter;
    if (!changed || !_filter.active) return;
    if (_page < shown.length && shown[_page].isNotEmpty) return;
    final first = shown.indexWhere((r) => r.isNotEmpty);
    if (first >= 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _go(first);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final plan = ref.watch(planProvider(widget.planId)).valueOrNull;
    final rights = ref.watch(planPermissionsProvider);
    final canEdit = plan != null && rights.canEditTasks(plan);
    final canManage = plan != null && rights.canManage(plan);
    final canConfirm = ref.watch(taskAccessProvider).isAssigner;
    final board = ref.watch(apBoardProvider);
    final data = board.valueOrNull;
    final light = Theme.of(context).brightness == Brightness.light;
    final today = VnTime.today();

    final columns = apColumns(
      plan?.sections ?? const [],
      plan?.boardMode,
      data?.rows ?? const [],
      today,
    ).columns;
    _ids = [for (final c in columns) c.section.id];
    final shown = [for (final c in columns) _filter.apply(c.rows, today)];
    final filtering = _filter.active;
    if (data != null) _followFilter(shown);
    if (_page >= columns.length && columns.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _go(columns.length - 1);
      });
    }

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

    final fab = canManage
        ? OmniLiquidFab(
            key: const Key('ap-create'),
            tooltip: 'Tạo việc',
            onPressed: (_) => _create(),
          )
        : null;

    final customer = _filter.customer;
    final allRows = data?.rows ?? const <ApRow>[];
    final totalCount = allRows.length;
    final matchedCount = shown.fold<int>(0, (sum, list) => sum + list.length);
    final approvalIdx = columns.indexWhere((c) => c.section.approval);
    final olderCount = data?.confirmedOlder ?? 0;
    final recentDays = data?.recentDays ?? 30;
    void searchOlder() {
      if (approvalIdx < 0) return;
      setState(() => _autoLoadOlder = true);
      _go(approvalIdx);
    }

    final body = OmniFabLayer(
      fab: fab,
      body: OmniTopBarOverlap.wrap(
        child: Builder(
          builder: (context) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(height: OmniTopBarOverlap.of(context)),
              // Đầu bảng trên ảnh bìa: theme tối để viên / ô tìm đọc rõ.
              Theme(
                data: OmniTheme.dark(Theme.of(context).platform),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Hàng 1 (D21 besideSearch): ô tìm không dấu + nút lọc khách.
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        OmniSpacing.lg,
                        0,
                        OmniSpacing.lg,
                        OmniSpacing.xs,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: OmniSearchField(
                              fieldKey: const Key('ap-search'),
                              value: _filter.query,
                              hint: 'Tìm hãng, model, serial, khách…',
                              debounce: Duration.zero,
                              onCover: true,
                              onChanged: (v) => setState(
                                () => _filter = _filter.copyWith(query: v),
                              ),
                            ),
                          ),
                          const SizedBox(width: OmniSpacing.sm),
                          ApCustomerFilterButton(
                            key: const Key('ap-filter'),
                            active: _filter.sheetCount > 0,
                            onPressed: data == null
                                ? null
                                : () => _openFilter(data.rows, today),
                          ),
                        ],
                      ),
                    ),
                    // Hàng 2: tiến độ "x/y cây" hoặc tóm tắt số khớp + Xoá lọc.
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        OmniSpacing.lg,
                        0,
                        OmniSpacing.lg,
                        OmniSpacing.xs,
                      ),
                      child: filtering
                          ? Builder(
                              builder: (context) {
                                final darkScheme = Theme.of(
                                  context,
                                ).colorScheme;
                                return Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        'Khớp $matchedCount/$totalCount cây',
                                        key: const Key('ap-filter-hits'),
                                        style: OmniType.bodySm.copyWith(
                                          color: darkScheme.onSurfaceVariant,
                                          fontWeight: FontWeight.w600,
                                          fontFeatures: OmniType.tabular,
                                        ),
                                      ),
                                    ),
                                    TextButton(
                                      key: const Key('ap-filter-clear'),
                                      onPressed: () => setState(() {
                                        _filter = ApFilter(sort: _filter.sort);
                                        _autoLoadOlder = false;
                                      }),
                                      style: TextButton.styleFrom(
                                        minimumSize: const Size(0, 32),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: OmniSpacing.sm,
                                        ),
                                        tapTargetSize:
                                            MaterialTapTargetSize.padded,
                                      ),
                                      child: const Text('Xoá lọc'),
                                    ),
                                  ],
                                );
                              },
                            )
                          : ApTreeProgress(rows: allRows),
                    ),
                    OmniActiveFilterRow(
                      filters: [
                        if (customer != null)
                          (
                            label: customer == ApFilter.noCustomer
                                ? 'Chưa có khách'
                                : 'Khách: $customer',
                            onRemove: () => setState(
                              () => _filter = _filter.copyWith(
                                clearCustomer: true,
                              ),
                            ),
                            key: const Key('ap-tag-customer'),
                          ),
                        if (_filter.lateOnly)
                          (
                            label: 'Trễ hạn',
                            onRemove: () => setState(
                              () => _filter = _filter.copyWith(lateOnly: false),
                            ),
                            key: const Key('ap-tag-late'),
                          ),
                      ],
                    ),
                    OmniPillFilter(
                      key: const Key('ap-stages'),
                      semanticsLabel: 'Giai đoạn',
                      index: _page.clamp(0, columns.length - 1),
                      position: _position,
                      onChanged: _go,
                      items: [
                        for (var i = 0; i < columns.length; i++)
                          OmniPillFilterItem(
                            columns[i].section.name,
                            key: _chipKey(columns[i].section.id),
                            tally: data == null ? null : shown[i].length,
                            dim: filtering && shown[i].isEmpty,
                          ),
                      ],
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
                    for (var i = 0; i < columns.length; i++)
                      _StagePage(
                        key: Key('ap-page-${columns[i].section.id}'),
                        column: columns[i],
                        rule: plan == null || plan.sections.isEmpty
                            ? null
                            : stageRuleLine(columns[i].section, plan.boardMode),
                        defaultPoints: plan?.defaultPoints ?? 0,
                        rows: shown[i],
                        filtering: filtering,
                        board: board,
                        filter: _filter,
                        highlightQuery: _filter.query,
                        autoLoadOlder: _autoLoadOlder,
                        olderCount: olderCount,
                        recentDays: recentDays,
                        onSearchOlder: approvalIdx >= 0 ? searchOlder : null,
                        today: today,
                        hasFab: fab != null,
                        canConfirm: canConfirm,
                        onOpen: (r) =>
                            _open(r, canEdit: canEdit, canConfirm: canConfirm),
                        onConfirm: _confirm,
                        onClearFilter: () => setState(() {
                          _filter = ApFilter(sort: _filter.sort);
                          _autoLoadOlder = false;
                        }),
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

/// Một giai đoạn: tấm đặc bo 16 chứa danh sách cây.
class _StagePage extends ConsumerWidget {
  const _StagePage({
    super.key,
    required this.column,
    this.rule,
    this.defaultPoints = 0,
    required this.rows,
    required this.filtering,
    required this.board,
    required this.filter,
    this.highlightQuery = '',
    this.autoLoadOlder = false,
    this.olderCount = 0,
    this.recentDays = 30,
    this.onSearchOlder,
    required this.today,
    required this.hasFab,
    required this.canConfirm,
    required this.onOpen,
    required this.onConfirm,
    required this.onClearFilter,
  });

  final ApColumn column;

  /// Dòng xám đầu danh sách: cách cây vào giai đoạn ("1–7 việc xong").
  final String? rule;

  /// Điểm KPI mặc định của kế hoạch (cây không có điểm riêng).
  final int defaultPoints;

  /// Cây khớp lọc (không lọc thì là cả giai đoạn, đã sắp xếp).
  final List<ApRow> rows;

  /// Đang lọc (trống thì báo "không có cây khớp" + Bỏ lọc).
  final bool filtering;
  final AsyncValue<ApBoard> board;
  final ApFilter filter;
  final String highlightQuery;
  final bool autoLoadOlder;
  final int olderCount;
  final int recentDays;
  final VoidCallback? onSearchOlder;
  final DateTime today;
  final bool hasFab;
  final bool canConfirm;
  final ValueChanged<ApRow> onOpen;
  final ValueChanged<ApRow> onConfirm;

  /// Trống vì đang lọc: bỏ hết điều kiện (giữ sắp xếp).
  final VoidCallback onClearFilter;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final data = board.valueOrNull;
    final section = column.section;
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
      final older = section.approval && data.confirmedOlder > 0;
      final head = rule != null;
      final ruleLine = Padding(
        key: Key('ap-rule-${section.id}'),
        padding: const EdgeInsets.fromLTRB(
          OmniSpacing.lg,
          OmniSpacing.xs,
          OmniSpacing.lg,
          OmniSpacing.xs,
        ),
        child: Text(
          rule ?? '',
          style: OmniType.bodySm.copyWith(
            color: scheme.onSurfaceVariant,
            fontFeatures: OmniType.tabular,
          ),
        ),
      );
      list = RefreshIndicator.adaptive(
        onRefresh: () async => ref.invalidate(apBoardProvider),
        child: rows.isEmpty && !older
            ? ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.fromLTRB(0, 0, 0, bottom),
                children: [
                  if (head) ruleLine,
                  const SizedBox(height: 32),
                  Text(
                    filtering
                        ? 'Không có cây khớp ở giai đoạn này'
                        : 'Chưa có cây',
                    key: Key('ap-empty-${section.id}'),
                    textAlign: TextAlign.center,
                    style: OmniType.bodySm.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  if (filtering) ...[
                    const SizedBox(height: 8),
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: OmniSpacing.sm,
                      runSpacing: OmniSpacing.xs,
                      children: [
                        TextButton(
                          key: const Key('ap-empty-clear'),
                          onPressed: onClearFilter,
                          child: const Text('Bỏ lọc'),
                        ),
                        if (filter.query.trim().isNotEmpty &&
                            !section.approval &&
                            olderCount > 0 &&
                            onSearchOlder != null)
                          TextButton(
                            key: const Key('ap-search-older'),
                            onPressed: onSearchOlder,
                            child: Text(
                              'Tìm thêm trong $olderCount cây cũ hơn $recentDays ngày',
                            ),
                          ),
                      ],
                    ),
                  ],
                ],
              )
            : ListView.separated(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.only(bottom: bottom),
                itemCount: rows.length + (older ? 1 : 0) + (head ? 1 : 0),
                separatorBuilder: (_, i) => head && i == 0
                    ? const SizedBox.shrink()
                    : Divider(
                        height: 1,
                        thickness: 1,
                        indent: 92,
                        color: scheme.outlineVariant,
                      ),
                itemBuilder: (context, index) {
                  if (head && index == 0) return ruleLine;
                  final i = head ? index - 1 : index;
                  if (i == rows.length) {
                    return ApOlderBlock(
                      days: data.recentDays,
                      match: (r) => filter.accepts(r, today),
                      highlightQuery: highlightQuery,
                      autoLoad: autoLoadOlder,
                      onOpen: onOpen,
                    );
                  }
                  final r = rows[i];
                  return ApRowTile(
                    key: Key('ap-row-${r.id}'),
                    row: r,
                    today: today,
                    highlightQuery: highlightQuery,
                    // Điểm đúng như KPI đội đang tính (theo loại / riêng);
                    // API cũ chưa có `ap.points` thì như trước.
                    points:
                        r.ap.points?.value ?? r.task.points ?? defaultPoints,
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
              // Số cây đã ở chip, luật vào ở Cài đặt bảng: tấm không còn dòng
              // chữ đầu (artifact 15/12/2026).
              const SizedBox(height: OmniSpacing.sm),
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
    this.points = 0,
    this.highlightQuery = '',
  });

  final ApRow row;
  final DateTime today;
  final VoidCallback onTap;
  final VoidCallback? onConfirm;

  /// Điểm KPI của cây (điểm riêng ?? mặc định kế hoạch — web
  /// `effectiveTaskPoints`); 0 = không hiện.
  final int points;

  /// Từ khoá đang tìm để tô sáng khớp (nền [OmniColors.searchMark]).
  final String highlightQuery;

  List<InlineSpan> _hlSpans(String text, TextStyle? base) {
    final segs = apHighlightSegments(text, highlightQuery);
    if (segs.length <= 1 && (segs.isEmpty || !segs.first.hit)) {
      return [TextSpan(text: text, style: base)];
    }
    return [
      for (final s in segs)
        TextSpan(
          text: s.text,
          style: s.hit
              ? (base ?? const TextStyle()).copyWith(
                  backgroundColor: OmniColors.searchMark,
                  color: OmniColors.searchMarkForeground,
                )
              : base,
        ),
    ];
  }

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
                        children: [
                          ..._hlSpans(p.name, null),
                          if (p.serial != null && p.serial!.isNotEmpty) ...[
                            TextSpan(
                              text: '  ',
                              style: TextStyle(
                                color: scheme.onSurfaceVariant,
                                fontWeight: FontWeight.w400,
                              ),
                            ),
                            ..._hlSpans(
                              p.serial!,
                              TextStyle(
                                color: scheme.onSurfaceVariant,
                                fontWeight: FontWeight.w400,
                              ),
                            ),
                          ],
                        ],
                      ),
                      // Tối đa 2 dòng: serial không bị cắt khi có nút Xác nhận.
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: OmniType.bodyStrong.copyWith(
                        color: scheme.onSurface,
                      ),
                    ),
                    if (row.specs case final s?) ...[
                      const SizedBox(height: 2),
                      Text(
                        s,
                        key: Key('ap-specs-${row.id}'),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: OmniType.caption.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                    const SizedBox(height: 2),
                    Text.rich(
                      TextSpan(
                        children: [
                          ..._hlSpans(
                            customer ?? 'Chưa có khách',
                            customer != null
                                ? TextStyle(
                                    color: scheme.onSurface,
                                    fontWeight: FontWeight.w600,
                                  )
                                : null,
                          ),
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
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: OmniType.caption.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              if (points > 0) ...[
                const SizedBox(width: OmniSpacing.sm),
                Text(
                  '${formatPoints(points)} điểm',
                  key: Key('ap-points-${row.id}'),
                  style: OmniType.bodySm.copyWith(
                    color: scheme.onSurfaceVariant,
                    fontFeatures: OmniType.tabular,
                  ),
                ),
              ],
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

/// Nút tròn 36 (vùng chạm 44) chỉ có icon lọc theo khách, nền đặc tối trên
/// ảnh bìa; chấm đỏ khi đang lọc (artifact Đợt C `.apline .kh`).
class ApCustomerFilterButton extends StatelessWidget {
  const ApCustomerFilterButton({
    super.key,
    required this.active,
    required this.onPressed,
  });

  final bool active;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: active ? 'Lọc theo khách · đang lọc' : 'Lọc theo khách',
      excludeSemantics: true,
      child: Tooltip(
        message: 'Lọc theo khách',
        excludeFromSemantics: true,
        child: InkResponse(
          onTap: onPressed,
          radius: 22,
          child: SizedBox.square(
            dimension: 44,
            child: Center(
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: OmniCovers.chip,
                      shape: BoxShape.circle,
                      border: MediaQuery.highContrastOf(context)
                          ? Border.all(color: scheme.outline)
                          : null,
                    ),
                    child: Icon(
                      LucideIcons.userRoundSearch,
                      size: OmniIconSize.md,
                      color: scheme.onSurface,
                    ),
                  ),
                  if (active)
                    const Positioned(
                      top: 0,
                      right: 0,
                      child: OmniUnreadDot(
                        key: Key('ap-filter-dot'),
                        size: 9,
                        ring: false,
                        excludeSemantics: true,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Vạch tiến độ mảnh của cả bảng + "x/y cây": x = cây đã xong hết việc con
/// (hoặc đã xác nhận), y = cây đang trên bảng. Không %, không màu trạng thái.
class ApTreeProgress extends StatelessWidget {
  const ApTreeProgress({super.key, required this.rows});

  final List<ApRow> rows;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final total = rows.length;
    final done = rows
        .where(
          (r) =>
              r.ap.stage == ApStage.confirmed ||
              (r.ap.total > 0 && r.ap.done >= r.ap.total),
        )
        .length;
    return Semantics(
      label: '$done trên $total cây đã xong',
      excludeSemantics: true,
      child: Row(
        children: [
          Expanded(
            child: OmniProgressBar(
              key: const Key('ap-progress'),
              value: total == 0 ? 0 : done / total,
              color: scheme.onSurface,
              trackColor: scheme.outlineVariant,
              thin: true,
            ),
          ),
          const SizedBox(width: OmniSpacing.md),
          Text(
            '$done/$total cây',
            key: const Key('ap-progress-label'),
            style: OmniType.bodySm.copyWith(
              color: scheme.onSurfaceVariant,
              fontWeight: FontWeight.w600,
              fontFeatures: OmniType.tabular,
            ),
          ),
        ],
      ),
    );
  }
}
