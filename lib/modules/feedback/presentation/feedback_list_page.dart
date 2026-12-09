import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/nav/screen_menu.dart';
import '../../../core/utils/formatters.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../application/feedback_providers.dart';
import '../domain/feedback_models.dart';
import '../domain/feedback_screen.dart';
import '../routes.dart';
import 'feedback_create_sheet.dart';
import 'widgets/feedback_ui.dart';

/// Góp ý và báo lỗi (artifact "Giữ hàng, bảng lô, góp ý" § 3 › App › Danh
/// sách, duyệt 08/12/2026; chọn màn theo menu 09/12/2026): ô tìm (tiêu đề,
/// màn, mã, `#số`) + nút lọc (ưu tiên, người gửi, ứng dụng, màn — số đếm từ
/// `meta.screen_counts`), lọc đang bật là chip có ✕; mặc định Tất cả; hàng
/// chip trạng thái có số đếm (`meta.counts`, không theo bộ lọc); nhóm Hôm nay
/// / Trước đó; khay đáy "Gửi góp ý". Mọi thành viên thấy mọi góp ý của công
/// ty.
class FeedbackListPage extends ConsumerStatefulWidget {
  const FeedbackListPage({super.key});

  @override
  ConsumerState<FeedbackListPage> createState() => _FeedbackListPageState();
}

class _FeedbackListPageState extends ConsumerState<FeedbackListPage> {
  static const _statusKeys = <String?>[null, ...FeedbackStatus.all];

  void _setQuery(FeedbackQuery Function(FeedbackQuery q) f) {
    final n = ref.read(feedbackQueryProvider.notifier);
    n.state = f(n.state);
  }

  Future<void> _create(List<FeedbackOption> priorities) async {
    final r = await showFeedbackCreateSheet(context, priorities: priorities);
    if (r == null || !mounted) return;
    showOmniToast(context, 'Đã gửi góp ý #${r.number}.');
  }

  Future<void> _filter(FeedbackListMeta meta) async {
    await showOmniSheet<void>(
      context: context,
      expand: true,
      builder: (_) =>
          _FilterSheet(priorities: meta.priorities, counts: meta.screenCounts),
    );
  }

  @override
  Widget build(BuildContext context) {
    final query = ref.watch(feedbackQueryProvider);
    final pages = ref.watch(feedbackPagesProvider);
    final res = ref.watch(feedbackListProvider((query, pages)));
    final menu = ref.watch(screenMenuProvider);
    final page = res.valueOrNull;
    final meta = page?.meta ?? const FeedbackListMeta();
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final active =
        (query.priority == null ? 0 : 1) +
        (query.mine ? 1 : 0) +
        (query.app == null ? 0 : 1) +
        (query.item == null ? 0 : 1);
    final priorityLabel = meta.priorities
        .where((p) => p.key == query.priority)
        .map((p) => p.label)
        .firstOrNull;
    final (appLabel, itemLabel) = feedbackFilterLabels(query, menu);

    List<Widget> content(FeedbackPage d) {
      if (d.items.isEmpty) {
        final filtered =
            query.status != null ||
            query.priority != null ||
            query.mine ||
            query.app != null ||
            query.q.trim().isNotEmpty;
        return [
          if (filtered)
            OmniEmptyState.filtered(
              key: const ValueKey('feedback-empty-filtered'),
              title: 'Không có góp ý khớp bộ lọc',
              onAction: () => ref.read(feedbackQueryProvider.notifier).state =
                  const FeedbackQuery(),
            )
          else
            const OmniEmptyState(
              key: ValueKey('feedback-empty'),
              compact: true,
              icon: LucideIcons.messageSquareWarning,
              title: 'Chưa có góp ý',
              message: 'Thấy lỗi hay có ý hay, gửi ở đây.',
            ),
        ];
      }
      final today = <FeedbackSummary>[];
      final older = <FeedbackSummary>[];
      for (final x in d.items) {
        final at = x.lastActivityAt ?? x.createdAt;
        (at != null && Formatters.dayHeader(at) == 'Hôm nay' ? today : older)
            .add(x);
      }
      return [
        for (final (title, rows) in [('Hôm nay', today), ('Trước đó', older)])
          if (rows.isNotEmpty) ...[
            OmniGroupSection(
              key: ValueKey('feedback-group-$title'),
              title: title,
              children: [
                for (final x in rows)
                  _FeedbackRow(
                    key: ValueKey('feedback-row-${x.id}'),
                    item: x,
                    menu: menu,
                    onTap: () => context.pushNamed(
                      FeedbackRoutes.detail,
                      pathParameters: {'id': x.id},
                    ),
                  ),
              ],
            ),
            const SizedBox(height: OmniGroupSection.gap),
          ],
        if (d.meta.page < d.meta.lastPage)
          OmniGroupSection(
            children: [
              OmniGroupRow(
                key: const ValueKey('feedback-more'),
                title: 'Xem thêm',
                accent: true,
                chevron: false,
                onTap: () =>
                    ref.read(feedbackPagesProvider.notifier).state = pages + 1,
              ),
            ],
          ),
        if (d.meta.total > 0)
          Text(
            '${d.items.length}/${d.meta.total} góp ý',
            textAlign: TextAlign.center,
            style: OmniType.caption.copyWith(color: muted),
          ),
      ];
    }

    return Scaffold(
      appBar: OmniAppBar(
        title: 'Góp ý và báo lỗi',
        bottom: OmniSearchBottom(
          fieldKey: const ValueKey('feedback-search'),
          hint: 'Tìm tiêu đề, màn, mã, #số',
          initialValue: query.q,
          onChanged: (v) => _setQuery((q) => q.copyWith(q: v.trim())),
          onFilter: () => _filter(meta),
          activeFilters: active,
          filterKey: const ValueKey('feedback-filter'),
        ),
      ),
      body: OmniDockLayer(
        dock: OmniBottomDock(
          key: const ValueKey('feedback-dock'),
          action: FilledButton(
            key: const ValueKey('feedback-new'),
            onPressed: () => _create(meta.priorities),
            child: const Text('Gửi góp ý', maxLines: 1),
          ),
        ),
        body: RefreshIndicator(
          onRefresh: () =>
              ref.refresh(feedbackListProvider((query, pages)).future),
          child: ListView(
            key: const ValueKey('feedback-list'),
            physics: const AlwaysScrollableScrollPhysics(),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: EdgeInsets.fromLTRB(
              OmniSpacing.lg,
              OmniSpacing.xs,
              OmniSpacing.lg,
              OmniDockLayer.listBottom(context),
            ),
            children: [
              OmniPillFilter(
                key: const ValueKey('feedback-status'),
                padding: EdgeInsets.zero,
                semanticsLabel: 'Trạng thái',
                items: [
                  for (final k in _statusKeys)
                    OmniPillFilterItem(
                      k == null ? 'Tất cả' : FeedbackStatus.labelOf(k),
                      key: ValueKey('feedback-status-${k ?? 'all'}'),
                      tally: page == null ? null : meta.countOf(k ?? 'all'),
                    ),
                ],
                index: _statusKeys.indexOf(query.status),
                onChanged: (i) =>
                    _setQuery((q) => q.copyWith(status: () => _statusKeys[i])),
              ),
              if (active > 0)
                OmniActiveFilterRow(
                  padding: EdgeInsets.zero,
                  filters: [
                    if (appLabel != null)
                      (
                        label: appLabel,
                        key: const ValueKey('feedback-active-app'),
                        onRemove: () => _setQuery((q) => q.withScreen()),
                      ),
                    if (itemLabel != null)
                      (
                        label: itemLabel,
                        key: const ValueKey('feedback-active-item'),
                        onRemove: () =>
                            _setQuery((q) => q.withScreen(app: q.app)),
                      ),
                    if (priorityLabel != null)
                      (
                        label: priorityLabel,
                        key: const ValueKey('feedback-active-priority'),
                        onRemove: () =>
                            _setQuery((q) => q.copyWith(priority: () => null)),
                      ),
                    if (query.mine)
                      (
                        label: 'Của tôi',
                        key: const ValueKey('feedback-active-mine'),
                        onRemove: () =>
                            _setQuery((q) => q.copyWith(mine: false)),
                      ),
                  ],
                ),
              const SizedBox(height: OmniGroupSection.gap),
              ...res.when(
                skipLoadingOnReload: true,
                skipLoadingOnRefresh: true,
                loading: () => const [
                  OmniSkeletonList(count: 4, height: 64, inline: true),
                ],
                error: (e, _) => [
                  OmniErrorView(
                    error: e,
                    onRetry: () =>
                        ref.invalidate(feedbackListProvider((query, pages))),
                  ),
                ],
                data: content,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Chữ của chip lọc màn đang bật: tên ứng dụng / "Khác / không rõ màn", tên
/// màn — theo tên hiện tại trong menu; không còn thì "Không còn trong menu",
/// không bao giờ khoá thô.
(String?, String?) feedbackFilterLabels(FeedbackQuery q, ScreenMenu menu) {
  final app = q.app;
  if (app == null) return (null, null);
  if (app == feedbackNoAppFilter) return (feedbackOtherScreenLabel, null);
  final appLabel = menu.app(app)?.name ?? feedbackGoneScreenLabel;
  final item = q.item;
  if (item == null) return (appLabel, null);
  return (appLabel, menu.item(app, item)?.label ?? feedbackGoneScreenLabel);
}

/// Một góp ý: tiêu đề (≤ 2 dòng), dòng phụ "Gấp · Lô hàng · NK2611-07 · #27
/// · giờ" (tên màn theo menu hiện tại), nhãn trạng thái bên phải.
class _FeedbackRow extends StatelessWidget {
  const _FeedbackRow({
    super.key,
    required this.item,
    required this.menu,
    required this.onTap,
  });

  final FeedbackSummary item;
  final ScreenMenu menu;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final x = item;
    final view = feedbackScreenView(x.screen, menu);
    return OmniGroupRow(
      title: x.title,
      subtitle: [
        if (x.urgent) x.priorityLabel,
        ?view?.short,
        ?view?.record,
        // Có mã bản ghi thì bỏ số phiếu cho dòng phụ gọn (artifact § App ›
        // Danh sách); số phiếu vẫn tìm được bằng `#số`.
        if (view?.record == null) '#${x.number}',
        feedbackStamp(x.lastActivityAt ?? x.createdAt),
      ].where((s) => s.isNotEmpty).join(' · '),
      trailing: FeedbackStatusLabel(status: x.status, label: x.statusLabel),
      onTap: onTap,
    );
  }
}

/// Lọc phụ (lọc gọn — mặt lọc phụ trong nút Lọc): ưu tiên, người gửi, ứng
/// dụng, màn của ứng dụng đang chọn; số góp ý cạnh từng ứng dụng / màn
/// (`meta.screen_counts`). Chọn là áp ngay.
class _FilterSheet extends ConsumerWidget {
  const _FilterSheet({required this.priorities, required this.counts});

  final List<FeedbackOption> priorities;
  final FeedbackScreenCounts counts;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final q = ref.watch(feedbackQueryProvider);
    final menu = ref.watch(screenMenuProvider);
    void set(FeedbackQuery next) =>
        ref.read(feedbackQueryProvider.notifier).state = next;
    final app = menu.app(q.app);
    final idle = q.priority == null && !q.mine && q.app == null;
    return OmniSheetBody(
      fill: true,
      header: OmniFilterHeader(
        resetKey: const ValueKey('feedback-filter-reset'),
        onReset: idle
            ? null
            : () => set(
                q.copyWith(priority: () => null, mine: false).withScreen(),
              ),
      ),
      footer: FilledButton(
        key: const ValueKey('feedback-filter-done'),
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Xong'),
      ),
      children: [
        const OmniFilterGroupLabel(title: 'Ưu tiên'),
        Wrap(
          spacing: OmniSpacing.sm,
          runSpacing: OmniSpacing.sm,
          children: [
            OmniFilterPill(
              key: const ValueKey('feedback-filter-priority-all'),
              label: 'Mọi mức',
              selected: q.priority == null,
              onTap: () => set(q.copyWith(priority: () => null)),
            ),
            for (final p in priorities)
              OmniFilterPill(
                key: ValueKey('feedback-filter-priority-${p.key}'),
                label: p.label,
                selected: q.priority == p.key,
                onTap: () => set(q.copyWith(priority: () => p.key)),
              ),
          ],
        ),
        const OmniFilterGroupLabel(title: 'Người gửi'),
        Wrap(
          spacing: OmniSpacing.sm,
          runSpacing: OmniSpacing.sm,
          children: [
            OmniFilterPill(
              key: const ValueKey('feedback-filter-everyone'),
              label: 'Mọi người',
              selected: !q.mine,
              onTap: () => set(q.copyWith(mine: false)),
            ),
            OmniFilterPill(
              key: const ValueKey('feedback-filter-mine'),
              label: 'Của tôi',
              selected: q.mine,
              onTap: () => set(q.copyWith(mine: true)),
            ),
          ],
        ),
        const OmniFilterGroupLabel(title: 'Ứng dụng'),
        Wrap(
          spacing: OmniSpacing.sm,
          runSpacing: OmniSpacing.sm,
          children: [
            OmniFilterPill(
              key: const ValueKey('feedback-filter-app-all'),
              label: 'Mọi ứng dụng',
              selected: q.app == null,
              onTap: () => set(q.withScreen()),
            ),
            for (final a in menu.apps)
              OmniFilterPill(
                key: ValueKey('feedback-filter-app-${a.key}'),
                label: a.name,
                count: counts.app(a.key),
                selected: q.app == a.key,
                onTap: () => set(q.withScreen(app: a.key)),
              ),
            OmniFilterPill(
              key: const ValueKey('feedback-filter-app-other'),
              label: feedbackOtherScreenLabel,
              count: counts.other,
              selected: q.app == feedbackNoAppFilter,
              onTap: () => set(q.withScreen(app: feedbackNoAppFilter)),
            ),
          ],
        ),
        if (app != null) ...[
          OmniFilterGroupLabel(title: 'Màn của ${app.name}'),
          Wrap(
            children: [
              OmniFilterPill(
                key: const ValueKey('feedback-filter-item-all'),
                label: 'Mọi màn',
                count: counts.app(app.key),
                selected: q.item == null,
                onTap: () => set(q.withScreen(app: app.key)),
              ),
            ],
          ),
          // Màn theo đúng nhóm của menu (như bộ chọn màn), không một tường
          // viên phẳng.
          for (final s in app.sections) ...[
            if (s.label case final label?)
              OmniFilterGroupLabel(
                key: ValueKey('feedback-filter-section-${s.key}'),
                title: label,
              ),
            Wrap(
              spacing: OmniSpacing.sm,
              runSpacing: OmniSpacing.sm,
              children: [
                for (final i in s.items)
                  OmniFilterPill(
                    key: ValueKey('feedback-filter-item-${i.key}'),
                    label: i.label,
                    count: counts.item(i.key),
                    selected: q.item == i.key,
                    onTap: () => set(q.withScreen(app: app.key, item: i.key)),
                  ),
              ],
            ),
          ],
        ],
      ],
    );
  }
}
