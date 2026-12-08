import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/domain/industry_vocabulary.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../application/work_reports_providers.dart';
import '../domain/work_reports.dart' show ymLabel;
import '../domain/workshop_reports.dart';
import 'widgets/work_report_table.dart';

/// Màn "Năng suất xưởng" (artifact viec-nang-suat, duyệt 07/12/2026; web
/// `/work/productivity` `ProductivityPage`): bốn ô số tháng này đúng chữ web
/// (ô chi phí chỉ với `kho.cost`) + bảng 6 tháng gần nhất, tháng CŨ ở trên
/// (kiem-dinh A30). Bảng gọn 5 cột (đàn cơ đủ, đàn điện chỉ số cây); chạm
/// tháng → ngày TB, chi phí TB đàn điện.
class WorkProductivityPage extends ConsumerWidget {
  const WorkProductivityPage({super.key});

  static const _title = 'Năng suất xưởng';

  Future<void> _month(
    BuildContext context,
    ProductivityMonth m,
    List<IndustryTemplate> templates,
    bool money,
  ) => showOmniSheet<void>(
    context: context,
    builder: (_) => OmniSheetBody(
      header: OmniSheetHeader(title: 'Tháng ${ymLabel(m.month)}'),
      children: [
        for (final (label, c) in [
          for (final t in templates) (workshopShort(t), m.cell(t.key)),
        ])
          OmniGroupSection(
            title: label,
            dividerIndent: 16,
            children: [
              OmniGroupRow(
                title: 'Số ${Vocab.unit} xong',
                value: '${c.done} ${Vocab.unit}',
              ),
              OmniGroupRow(
                title: 'Số ngày trung bình',
                value: c.avgDays == null ? '—' : formatDays(c.avgDays!),
              ),
              if (money)
                OmniGroupRow(
                  title: 'Chi phí trung bình',
                  value: avgCostText(c),
                ),
            ],
          ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final perms = ref.watch(workReportPermsProvider);
    if (!perms.khoRead) {
      return const Scaffold(
        appBar: OmniAppBar(title: _title),
        body: OmniEmptyState(
          key: ValueKey('prod-denied'),
          icon: LucideIcons.lock,
          tone: OmniEmptyTone.neutral,
          title: 'Chưa có quyền xem Kho',
          message: 'Quản trị cấp quyền ở Cài đặt › Vai trò.',
        ),
      );
    }
    final money = perms.khoCost;
    final async = ref.watch(productivityProvider);
    final data = async.valueOrNull;
    final cur = data?.current;
    // Nhóm theo gói (Đợt 3b): nhóm đầu đủ cột (piano: đàn cơ), nhóm sau chỉ
    // số cây (piano: đàn điện).
    final templates = data?.templates ?? workshopTemplates();
    final first = templates.first;
    final rest = templates.skip(1).toList();
    final restNames = rest.map(workshopShortLower).join(', ');
    String units(int? n) => n == null ? '—' : '$n ${Vocab.unit}';
    final pad = const EdgeInsets.fromLTRB(
      OmniSpacing.lg,
      OmniSpacing.md,
      OmniSpacing.lg,
      0,
    );

    return Scaffold(
      appBar: const OmniAppBar(title: _title),
      body: RefreshIndicator.adaptive(
        onRefresh: () => ref.refresh(productivityProvider.future),
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverPadding(
              padding: pad,
              sliver: SliverToBoxAdapter(
                child: OmniStatGrid(
                  key: const ValueKey('prod-tiles'),
                  stats: [
                    for (final t in templates)
                      OmniGridStat(
                        key: ValueKey('prod-tile-${t.key}'),
                        label: '${workshopShort(t)} xong tháng này',
                        value: units(cur?.cell(t.key).done),
                        hint: cur == null ? null : avgDaysHint(cur.cell(t.key)),
                      ),
                    if (money)
                      OmniGridStat(
                        key: const ValueKey('prod-tile-cost'),
                        label:
                            'Chi phí trung bình ${workshopShortLower(first)}',
                        value: cur == null
                            ? '—'
                            : avgCostText(cur.cell(first.key)),
                      ),
                    OmniGridStat(
                      key: const ValueKey('prod-tile-waiting'),
                      label: 'Đang chờ ${Vocab.refurb}',
                      value: units(data?.waiting),
                      tone: (data?.waiting ?? 0) > 0
                          ? OmniTone.warning
                          : OmniTone.neutral,
                    ),
                  ],
                ),
              ),
            ),
            ...switch (async) {
              AsyncError(:final error) when data == null => [
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: OmniErrorView(
                    error: error,
                    onRetry: () => ref.invalidate(productivityProvider),
                  ),
                ),
              ],
              _ when data == null => [
                const SliverPadding(
                  padding: EdgeInsets.all(OmniSpacing.lg),
                  sliver: SliverToBoxAdapter(
                    child: OmniSkeletonBox(height: 240),
                  ),
                ),
              ],
              _ => [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(
                    OmniSpacing.lg,
                    OmniSpacing.lg,
                    OmniSpacing.lg,
                    0,
                  ),
                  sliver: SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const OmniGroupHeader(title: '6 tháng gần nhất'),
                        WorkReportTable(
                          key: const ValueKey('prod-table'),
                          columns: [
                            const WorkReportColumn('Tháng', flex: 3),
                            WorkReportColumn(workshopShort(first)),
                            const WorkReportColumn('Ngày TB'),
                            if (money)
                              const WorkReportColumn('Chi phí TB', flex: 4),
                            for (final t in rest)
                              WorkReportColumn(workshopShort(t)),
                          ],
                          rowKeys: [
                            for (final m in data.months)
                              ValueKey('prod-month-${m.month}'),
                          ],
                          rows: [
                            for (final m in data.months)
                              [
                                ymLabel(m.month),
                                '${m.cell(first.key).done}',
                                m.cell(first.key).avgDays == null
                                    ? '—'
                                    : formatDays(m.cell(first.key).avgDays!),
                                if (money) avgCostText(m.cell(first.key)),
                                for (final t in rest) '${m.cell(t.key).done}',
                              ],
                          ],
                          onRowTap: (i) =>
                              _month(context, data.months[i], templates, money),
                        ),
                        if (rest.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(
                              OmniSpacing.lg,
                              OmniSpacing.sm,
                              OmniSpacing.lg,
                              0,
                            ),
                            child: Text(
                              money
                                  ? 'Chạm tháng để xem ngày TB, chi phí TB '
                                        '$restNames'
                                  : 'Chạm tháng để xem ngày TB $restNames',
                              style: OmniType.caption.copyWith(
                                color: Theme.of(
                                  context,
                                ).colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            },
            SliverPadding(
              padding: EdgeInsets.only(
                bottom: OmniFabLayer.listBottom(context, hasFab: false),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
