import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/nav/shell_bar_inset.dart';
import '../../../core/utils/formatters.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../application/ep_refurb_providers.dart';
import '../domain/ep_refurb.dart';
import '../routes.dart';

/// Màn "Đàn điện" (artifact duyệt 29/11/2026; đồng bộ màn web `/work/electric`):
/// dải KPI tháng · thanh lọc dạng viên cuộn ngang (5 lựa chọn > 4 của segmented) ·
/// ô tìm · mỗi cây một dòng: hãng + model, dòng phụ yêu cầu · khách · hạn, tình trạng
/// bên phải ("Chờ làm" chữ xám, chỉ trạng thái cần xử lý có nhãn màu); cây gấp nền
/// cảnh báo nhạt. Chạm dòng → chi tiết.
class EpRefurbPage extends ConsumerStatefulWidget {
  const EpRefurbPage({super.key});

  @override
  ConsumerState<EpRefurbPage> createState() => _EpRefurbPageState();
}

class _EpRefurbPageState extends ConsumerState<EpRefurbPage> {
  EpFilter _filter = EpFilter.all;
  String _q = '';

  bool get _done => _filter == EpFilter.done;

  @override
  Widget build(BuildContext context) {
    final open = ref.watch(epListProvider(false));
    final list = _done ? ref.watch(epListProvider(true)) : open;
    final counts = open.valueOrNull?.counts;
    final kpi = ref.watch(epKpiProvider).valueOrNull;
    final today = vnToday();
    final month = int.parse(today.substring(5, 7));
    final bottom =
        ShellBarInset.of(context) +
        MediaQuery.viewPaddingOf(context).bottom +
        24;

    return Scaffold(
      appBar: OmniAppBar(
        title: 'Đàn điện',
        bottom: OmniSearchBottom(
          fieldKey: const ValueKey('ep-search'),
          hint: 'Tìm cây, serial, khách, đơn',
          debounce: const Duration(milliseconds: 200),
          onChanged: (v) => setState(() => _q = v),
        ),
      ),
      body: RefreshIndicator.adaptive(
        onRefresh: () async {
          ref.invalidate(epListProvider(false));
          ref.invalidate(epListProvider(true));
          ref.invalidate(epKpiProvider);
        },
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(
                OmniSpacing.lg,
                OmniSpacing.md,
                OmniSpacing.lg,
                0,
              ),
              sliver: SliverToBoxAdapter(
                child: _KpiCard(
                  month: month,
                  done: kpi != null && kpi.hasTeam
                      ? kpi.trees
                      : counts?.doneMonth,
                  today: counts?.doneToday,
                  kpi: kpi,
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: SizedBox(
                height: 52,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(
                    OmniSpacing.lg,
                    OmniSpacing.md,
                    OmniSpacing.lg,
                    0,
                  ),
                  children: [
                    for (final (f, label, count) in [
                      (EpFilter.all, 'Tất cả', counts?.all),
                      (EpFilter.todo, 'Chờ làm', counts?.todo),
                      (EpFilter.ready, 'Chờ duyệt', counts?.ready),
                      (EpFilter.issue, 'Có vấn đề', counts?.issue),
                      // Đợt 3b (DD-03, ô "Chờ admin kiểm tra" của thiết kế):
                      // chỉ khi API trả `counts.check`.
                      if (counts?.check case final check?)
                        (EpFilter.check, 'Chờ admin kiểm tra', check),
                      (EpFilter.done, 'Đã duyệt T$month', counts?.doneMonth),
                    ])
                      Padding(
                        padding: const EdgeInsets.only(right: OmniSpacing.sm),
                        // Viên thuốc dùng chung (duyệt 04/12/2026): số đỏ
                        // chỉ cho mục cần xử lý, còn lại số xám.
                        child: OmniPill(
                          label: label,
                          count: f == EpFilter.issue || f == EpFilter.check
                              ? count
                              : null,
                          tally: f == EpFilter.issue || f == EpFilter.check
                              ? null
                              : count,
                          selected: _filter == f,
                          onTap: () => setState(() => _filter = f),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            ...switch (list) {
              AsyncData(:final value) => _rows(context, value, today, bottom),
              AsyncError(:final error) => [
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: OmniErrorView(
                    error: error,
                    onRetry: () => ref.invalidate(epListProvider(_done)),
                  ),
                ),
              ],
              _ => [
                const SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(child: CircularProgressIndicator.adaptive()),
                ),
              ],
            },
          ],
        ),
      ),
    );
  }

  List<Widget> _rows(
    BuildContext context,
    EpList data,
    String today,
    double bottom,
  ) {
    final rows = filterEpRows(data.rows, _done ? EpFilter.all : _filter, _q);
    if (rows.isEmpty) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: data.rows.isEmpty
              ? OmniEmptyState(
                  icon: LucideIcons.piano,
                  title: _done
                      ? 'Tháng này chưa có cây nào được duyệt'
                      : 'Chưa có cây đàn điện nào cần làm',
                )
              : OmniEmptyState.filtered(title: 'Không có cây nào khớp bộ lọc'),
        ),
      ];
    }
    final (_, warnBg) = OmniTone.warning.of(context);
    return [
      SliverPadding(
        padding: EdgeInsets.fromLTRB(
          OmniSpacing.lg,
          OmniSpacing.md,
          OmniSpacing.lg,
          bottom,
        ),
        sliver: OmniSliverGroup(
          dividerIndent: 14,
          itemCount: rows.length,
          itemBuilder: (context, i) {
            final r = rows[i];
            final due = dueInfo(r.dueDate, today);
            final sub = [
              r.request.short,
              r.customerName == null
                  ? 'Hàng chưa bán'
                  : shortCustomerName(r.customerName),
              if (due != null)
                due.label == null || r.done
                    ? due.date
                    : '${due.date} ${due.label}',
            ].join(' · ');
            final row = OmniGroupRow(
              key: ValueKey('ep-${r.id}'),
              title: r.name,
              subtitle: sub,
              chevron: false,
              semanticsLabel:
                  '${r.name}, ${r.done ? 'Sẵn sàng' : r.mark.label}, $sub',
              trailing: _StatusOf(row: r),
              onTap: () => context.pushNamed(
                PlanRoutes.electricDetail,
                pathParameters: {'id': r.id},
                queryParameters: {if (_done) 'done': '1'},
              ),
            );
            return isUrgent(r, today)
                ? DecoratedBox(
                    decoration: BoxDecoration(
                      color: warnBg.withValues(alpha: .55),
                    ),
                    child: row,
                  )
                : row;
          },
        ),
      ),
    ];
  }
}

/// Tình trạng bên phải dòng: "Chờ làm" chữ xám; Chờ duyệt / Lỗi / Không thấy / Sẵn sàng có nhãn màu.
class _StatusOf extends StatelessWidget {
  const _StatusOf({required this.row});

  final EpRow row;

  @override
  Widget build(BuildContext context) {
    if (row.done) {
      return const OmniStatusLabel(
        label: 'Sẵn sàng',
        tone: OmniTone.success,
        icon: LucideIcons.check,
      );
    }
    return switch (row.mark) {
      EpMark.todo => Text(
        'Chờ làm',
        style: OmniType.bodySm.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
      EpMark.ready => const OmniStatusLabel(
        label: 'Chờ duyệt',
        tone: OmniTone.warning,
        icon: LucideIcons.check,
      ),
      EpMark.error => const OmniStatusLabel(
        label: 'Lỗi',
        tone: OmniTone.danger,
        icon: LucideIcons.triangleAlert,
      ),
      EpMark.missing => const OmniStatusLabel(
        label: 'Không thấy',
        icon: LucideIcons.searchX,
      ),
    };
  }
}

/// Dải KPI tháng: số cây KPI đội đếm (chưa có đội thì số đã duyệt) + số duyệt hôm nay +
/// mốc kế "Còn N cây tới mốc X" (quản lý thấy thêm tiền thưởng thêm và thưởng đội).
class _KpiCard extends StatelessWidget {
  const _KpiCard({required this.month, this.done, this.today, this.kpi});

  final int month;
  final int? done;
  final int? today;
  final EpKpi? kpi;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (okFg, _) = OmniTone.success.of(context);
    final k = kpi;
    final next = k != null && k.hasTeam && !k.closed ? k.next : null;
    final gross = k != null && k.hasTeam ? k.gross : null;
    return OmniCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'KPI đội · tháng $month',
                      style: OmniType.caption.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: OmniSpacing.xs),
                    Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: done == null ? '—' : '$done',
                            style: OmniType.moneyHero,
                          ),
                          TextSpan(
                            text: ' cây',
                            style: OmniType.bodySm.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              // ▲ bằng icon (Be Vietnam Pro không có glyph U+25B2), như K6.
              if ((today ?? 0) > 0)
                Row(
                  key: const ValueKey('ep-kpi-today'),
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      LucideIcons.triangle,
                      size: OmniIconSize.xs,
                      color: okFg,
                    ),
                    const SizedBox(width: OmniSpacing.xxs),
                    Text(
                      '$today hôm nay',
                      style: OmniType.bodyStrong.copyWith(color: okFg),
                    ),
                  ],
                ),
            ],
          ),
          if (next != null || gross != null) ...[
            const SizedBox(height: OmniSpacing.sm),
            Text.rich(
              key: const ValueKey('ep-kpi-next'),
              TextSpan(
                style: OmniType.bodySm.copyWith(color: scheme.onSurfaceVariant),
                children: [
                  if (next != null)
                    TextSpan(text: 'Còn ${next.need} cây tới mốc ${next.at}'),
                  if (next?.gain != null)
                    TextSpan(
                      text: '  +${Formatters.vnd(next!.gain)}',
                      style: OmniType.bodyStrong.copyWith(
                        color: scheme.onSurface,
                      ),
                    ),
                  if (next != null && gross != null) const TextSpan(text: '\n'),
                  if (gross != null)
                    TextSpan(text: 'Thưởng đội ${Formatters.vnd(gross)}'),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
