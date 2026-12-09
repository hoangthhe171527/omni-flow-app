part of 'expense_summary_page.dart';

extension _ExpenseSummaryBreakdown on _ExpenseSummaryPageState {
  /// KHỐI 4: Thẻ Cơ cấu Chi phí trong Kỳ (`Theo nhóm` | `Nguồn tiền`).
  Widget _buildBreakdownCard(
    FinancePalette p,
    FinanceLedgerState state,
    List<String> periodMonths,
  ) {
    final rows = _computeDimensionRows(p, state, periodMonths);

    return Column(
      key: const ValueKey('finance-summary-breakdown-card'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OmniSegmented(
          key: const ValueKey('finance-summary-dim'),
          labels: [for (final v in SummaryDimension.values) v.label],
          index: SummaryDimension.values.indexOf(_dimension),
          onChanged: (i) =>
              _setState(() => _dimension = SummaryDimension.values[i]),
        ),
        const SizedBox(height: OmniGroupSection.gap),
        OmniGroupSection(
          dividerIndent: 56,
          children: [
            if (rows.isEmpty)
              const OmniEmptyState(
                compact: true,
                icon: LucideIcons.chartPie,
                title: 'Chưa có số liệu kỳ này',
              )
            else
              for (var i = 0; i < rows.length; i++)
                _buildDimensionRowItem(p, rows[i], rank: i),
          ],
        ),
      ],
    );
  }

  List<_SummaryDimensionRow> _computeDimensionRows(
    FinancePalette p,
    FinanceLedgerState state,
    List<String> periodMonths,
  ) {
    final allItems = <ExpenseItem>[];
    for (final ym in periodMonths) {
      final list = state.itemsByMonth[ym] ?? const <ExpenseItem>[];
      for (final item in list) {
        if (item.countsAsExpense && item.amount > 0) {
          allItems.add(item);
        }
      }
    }
    if (allItems.isEmpty) return const [];

    final totalSpend = allItems.fold<int>(0, (s, e) => s + e.amount);
    if (totalSpend <= 0) return const [];

    if (_dimension == SummaryDimension.group) {
      final byGroup = <String, List<ExpenseItem>>{};
      for (final item in allItems) {
        byGroup.putIfAbsent(item.groupId, () => []).add(item);
      }
      final list = <_SummaryDimensionRow>[];
      for (final entry in byGroup.entries) {
        final items = entry.value;
        final first = items.first;
        final grp = state.groupById(
          entry.key,
          fallbackName: first.groupName,
          fallbackColor: first.groupColor,
          fallbackCountsAsExpense: first.countsAsExpense,
        );
        final amt = items.fold<int>(0, (s, e) => s + e.amount);
        final share = (amt / totalSpend) * 100;
        list.add(
          _SummaryDimensionRow(
            id: grp.id,
            name: grp.name,
            color: p.primary,
            amount: amt,
            count: items.length,
            countLabel: '${items.length} khoản',
            sharePct: share,
            items: items,
          ),
        );
      }
      list.sort((a, b) => b.amount.compareTo(a.amount));
      return list;
    } else {
      final byAccount = <String, List<ExpenseItem>>{};
      final accountNames = <String, String>{};
      for (final item in allItems) {
        final accName =
            item.effectiveAccountName ??
            state.accountNameById(item.accountId) ??
            'Chưa gắn nguồn tiền';
        final key = item.accountId?.isNotEmpty == true
            ? item.accountId!
            : accName;
        accountNames[key] = accName;
        byAccount.putIfAbsent(key, () => []).add(item);
      }
      final list = <_SummaryDimensionRow>[];
      for (final entry in byAccount.entries) {
        final items = entry.value;
        final amt = items.fold<int>(0, (s, e) => s + e.amount);
        final share = (amt / totalSpend) * 100;
        list.add(
          _SummaryDimensionRow(
            id: entry.key,
            name: accountNames[entry.key] ?? 'Nguồn khác',
            color: p.primary,
            amount: amt,
            count: items.length,
            countLabel: '${items.length} khoản',
            sharePct: share,
            items: items,
          ),
        );
      }
      list.sort((a, b) => b.amount.compareTo(a.amount));
      return list;
    }
  }

  Widget _buildDimensionRowItem(
    FinancePalette p,
    _SummaryDimensionRow row, {
    required int rank,
  }) {
    final ratio = (row.sharePct / 100).clamp(0.0, 1.0);
    final barAlpha = rank == 0 ? 1.0 : (rank == 1 ? 0.72 : 0.48);
    final icon = _dimension == SummaryDimension.group
        ? LucideIcons.shapes
        : LucideIcons.wallet;
    // Dòng tiền (spec §3.4): tên 16/600 + tiền 16/700 / dòng phụ 14 + vạch.
    return OmniMoneyRow(
      key: ValueKey('finance-summary-row-${row.id}'),
      onTap: () => _openDimensionDrilldownSheet(row),
      leading: OmniIconTile(icon, color: p.primary, background: p.primarySoft),
      title: row.name,
      amount: FinanceMonthUtils.formatVndSpace(row.amount),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '${row.countLabel} · '
            '${row.sharePct.toStringAsFixed(1).replaceAll('.', ',')}%',
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: SizedBox(
              height: 4,
              child: LinearProgressIndicator(
                value: ratio,
                backgroundColor: p.control,
                valueColor: AlwaysStoppedAnimation<Color>(
                  p.primary.withValues(alpha: barAlpha),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openDimensionDrilldownSheet(_SummaryDimensionRow row) async {
    final p = FinancePalette.of(context);
    final sorted = List<ExpenseItem>.from(row.items)
      ..sort((a, b) => b.spentOn.compareTo(a.spentOn));
    final icon = _dimension == SummaryDimension.group
        ? LucideIcons.shapes
        : LucideIcons.wallet;

    await showOmniSheet<void>(
      context: context,
      maxHeight: MediaQuery.sizeOf(context).height * 0.78,
      builder: (ctx) {
        return OmniSheetBody(
          semanticsLabel: row.name,
          header: OmniSheetHeader(
            title: row.name,
            subtitle:
                '${row.countLabel} · ${FinanceMonthUtils.formatVndSpace(row.amount)}',
            leading: OmniIconTile(
              icon,
              color: p.primary,
              background: p.primarySoft,
            ),
            // ✕ do OmniSheetHeader tự thêm (spec §3.4).
          ),
          // Các khoản gom trong MỘT nhóm lồng, không từng thẻ viền.
          children: [
            Material(
              color: p.card,
              borderRadius: BorderRadius.circular(16),
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  for (var i = 0; i < sorted.length; i++)
                    ExpenseRowTile(
                      item: sorted[i],
                      showBottomDivider: i < sorted.length - 1,
                      isFlashed: false,
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Sheet chọn kỳ tổng hợp: chip năm (đổi tại chỗ) rồi chip quý / tháng (chạm
/// là chọn và đóng). Chế độ Năm: chạm năm là chọn.
class _PeriodPickerSheet extends StatefulWidget {
  const _PeriodPickerSheet({
    required this.scope,
    required this.years,
    required this.year,
    required this.part,
  });

  final ExpenseSummaryScope scope;
  final List<int> years;
  final int year;

  /// Tháng (1–12) hoặc quý (1–4) đang chọn; 0 ở chế độ Năm.
  final int part;

  @override
  State<_PeriodPickerSheet> createState() => _PeriodPickerSheetState();
}

class _PeriodPickerSheetState extends State<_PeriodPickerSheet> {
  late int _year = widget.year;

  void _pick(int part) => Navigator.of(context).pop((year: _year, part: part));

  @override
  Widget build(BuildContext context) {
    final years = Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final y in widget.years)
          OmniChoicePill(
            key: ValueKey('finance-summary-year-chip-$y'),
            label: 'Năm $y',
            selected: y == _year,
            onTap: widget.scope == ExpenseSummaryScope.year
                ? () => Navigator.of(context).pop((year: y, part: 0))
                : () => setState(() => _year = y),
          ),
      ],
    );
    final sameYear = _year == widget.year;
    final parts = switch (widget.scope) {
      ExpenseSummaryScope.year => null,
      ExpenseSummaryScope.quarter => Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (var q = 1; q <= 4; q++)
            OmniChoicePill(
              key: ValueKey('finance-summary-quarter-$q'),
              label: 'Quý $q',
              selected: sameYear && q == widget.part,
              onTap: () => _pick(q),
            ),
        ],
      ),
      ExpenseSummaryScope.month => Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (var m = 1; m <= 12; m++)
            OmniChoicePill(
              key: ValueKey('finance-summary-month-chip-$m'),
              label: 'Tháng $m',
              selected: sameYear && m == widget.part,
              onTap: () => _pick(m),
            ),
        ],
      ),
    };

    return OmniSheetBody(
      header: OmniSheetHeader(
        title: 'Chọn kỳ',
        // ✕ do OmniSheetHeader tự thêm (spec §3.4).
      ),
      children: [
        OmniGroupSection(
          title: 'Năm',
          children: [Padding(padding: const EdgeInsets.all(14), child: years)],
        ),
        if (parts != null)
          OmniGroupSection(
            title: widget.scope == ExpenseSummaryScope.quarter
                ? 'Quý'
                : 'Tháng',
            children: [
              Padding(padding: const EdgeInsets.all(14), child: parts),
            ],
          ),
      ],
    );
  }
}
