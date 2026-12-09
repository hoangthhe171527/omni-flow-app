part of 'expense_summary_page.dart';

extension _ExpenseSummaryCards on _ExpenseSummaryPageState {
  /// ‹ Quý 4 · 2026 ›: bộ chọn kỳ chuẩn (Chuẩn Mobile UI — PeriodPicker, A4);
  /// chạm tên kỳ mở sheet chọn năm / quý / tháng cụ thể.
  Widget _buildPeriodRow(FinanceLedgerState state) {
    final unit = switch (_scope) {
      ExpenseSummaryScope.month => 'Tháng',
      ExpenseSummaryScope.quarter => 'Quý',
      ExpenseSummaryScope.year => 'Năm',
    };
    final label = _periodLabel;
    return OmniPeriodBar(
      label: label,
      labelKey: const ValueKey('finance-summary-period-btn'),
      labelSemantics: 'Chọn kỳ, $label',
      onTapLabel: () => _openPeriodPicker(state),
      prevKey: const ValueKey('finance-summary-prev-btn'),
      nextKey: const ValueKey('finance-summary-next-btn'),
      prevTooltip: '$unit trước',
      nextTooltip: '$unit sau',
      onPrev: () => _shiftPeriod(-1),
      onNext: () => _shiftPeriod(1),
    );
  }

  Widget _buildLoadingCard(FinancePalette p) {
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 36),
      decoration: BoxDecoration(
        color: p.card,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          SizedBox(
            width: 24,
            height: 24,
            child: CircularProgressIndicator(
              strokeWidth: 2.4,
              valueColor: AlwaysStoppedAnimation<Color>(p.primary),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Đang tổng hợp dữ liệu chi phí…',
            textAlign: TextAlign.center,
            style: OmniType.bodySm.copyWith(color: p.muted),
          ),
        ],
      ),
    );
  }

  /// KHỐI 2: Thẻ Hero Tổng hợp Kỳ (Tháng / Quý / Năm).
  Widget _buildHeroSummaryCard(
    FinancePalette p,
    FinanceLedgerState state,
    List<String> periodMonths,
  ) {
    var total = 0;
    var paid = 0;
    var outstanding = 0;
    var count = 0;
    var activeMonthsWithSpend = 0;

    for (final ym in periodMonths) {
      final s = state.summaryForMonth(ym);
      total += s.total;
      paid += s.paid;
      outstanding += s.outstanding;
      count += s.count;
      if (s.total > 0 || s.count > 0) {
        activeMonthsWithSpend++;
      }
    }

    final paidRatio = total <= 0 ? 0.0 : (paid / total).clamp(0.0, 1.0);

    final String titleText;
    final String avgPrefix;
    final int avgAmount;
    ({String text, bool isIncrease})? deltaBadge;

    switch (_scope) {
      case ExpenseSummaryScope.month:
        final ym = periodMonths.first;
        titleText = 'Tổng chi';
        final days = DateTime.utc(
          FinanceMonthUtils.yearOf(ym),
          FinanceMonthUtils.monthNumberOf(ym) + 1,
          0,
        ).day;
        avgPrefix = 'TB ngày: ';
        avgAmount = days > 0 ? (total / days).round() : 0;
        final summary = state.summaryForMonth(ym);
        deltaBadge = summary.deltaPill;
      case ExpenseSummaryScope.quarter:
        // Kỳ đã hiện ở nút ‹ kỳ › ngay trên: tiêu đề không lặp lại.
        titleText = 'Tổng chi';
        avgPrefix = 'TB tháng: ';
        final divisor = activeMonthsWithSpend > 0 ? activeMonthsWithSpend : 3;
        avgAmount = (total / divisor).round();

        final prevQ = _selectedQuarter == 1 ? 4 : _selectedQuarter - 1;
        final prevY = _selectedQuarter == 1 ? _selectedYear - 1 : _selectedYear;
        final prevMonths = _monthsForQuarter(prevY, prevQ);
        final prevTotal = prevMonths.fold<int>(
          0,
          (sum, m) => sum + state.summaryForMonth(m).total,
        );
        if (prevTotal > 0) {
          final pct = (((total - prevTotal) / prevTotal) * 100).round();
          if (pct != 0) {
            final sign = pct > 0 ? '+' : '';
            deltaBadge = (
              text: '$sign$pct% vs Quý $prevQ',
              isIncrease: pct > 0,
            );
          }
        }
      case ExpenseSummaryScope.year:
        titleText = 'Tổng chi';
        avgPrefix = 'TB tháng: ';
        final divisor = activeMonthsWithSpend > 0 ? activeMonthsWithSpend : 12;
        avgAmount = (total / divisor).round();
    }

    // Khối tổng (spec §3.4): nhãn 13 xám, số 30/800 lớn nhất màn, số phụ
    // Đã trả / Phải trả dưới đường kẻ. Biến động = nhãn trạng thái.
    return OmniTotalCard(
      key: const ValueKey('finance-summary-hero-card'),
      label: titleText,
      amount: FinanceMonthUtils.formatVndSpace(total),
      stats: [
        OmniTotalStat(
          value: FinanceMonthUtils.formatVndSpace(paid),
          label: 'Đã trả',
        ),
        OmniTotalStat(
          value: FinanceMonthUtils.formatVndSpace(outstanding),
          label: 'Phải trả',
          warning: outstanding > 0,
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (deltaBadge != null)
                OmniStatusLabel(
                  label: deltaBadge.text,
                  tone: deltaBadge.isIncrease
                      ? OmniTone.warning
                      : OmniTone.success,
                ),
              RichText(
                text: TextSpan(
                  style: OmniType.micro.copyWith(
                    color: p.muted,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                  children: [
                    TextSpan(text: avgPrefix),
                    TextSpan(
                      text: FinanceMonthUtils.formatVndSpace(avgAmount),
                      style: TextStyle(
                        color: p.ink2,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              Text('•', style: OmniType.micro.copyWith(color: p.muted)),
              RichText(
                text: TextSpan(
                  style: OmniType.micro.copyWith(color: p.muted),
                  children: [
                    TextSpan(
                      text: '$count',
                      style: TextStyle(
                        color: p.ink2,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const TextSpan(text: ' khoản chi'),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: SizedBox(
              height: 6,
              child: LinearProgressIndicator(
                value: paidRatio,
                backgroundColor: p.amberSoft,
                valueColor: AlwaysStoppedAnimation<Color>(p.primary),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// KHỐI 3: Thẻ Diễn biến trong Kỳ (So sánh 3 tháng trong Quý / 4 Quý hoặc 12 Tháng trong Năm / 3 tháng gần nhất).
  Widget _buildTrendCard(FinancePalette p, FinanceLedgerState state) {
    final currentVnYm = FinanceMonthUtils.currentVnMonth(state.clock);
    final currentVnYear = FinanceMonthUtils.yearOf(currentVnYm);
    final currentVnMonth = FinanceMonthUtils.monthNumberOf(currentVnYm);
    final currentVnQuarter = ((currentVnMonth - 1) ~/ 3) + 1;

    final List<_SummaryTrendRow> rows = [];

    if (_scope == ExpenseSummaryScope.quarter) {
      final months = _monthsForQuarter(_selectedYear, _selectedQuarter);
      final totals = [for (final ym in months) state.summaryForMonth(ym).total];
      final sumTotal = totals.fold<int>(0, (s, v) => s + v);
      final maxVal = totals.fold<int>(0, math.max);

      for (var i = 0; i < months.length; i++) {
        final ym = months[i];
        final mNum = FinanceMonthUtils.monthNumberOf(ym);
        final amt = totals[i];
        final share = sumTotal > 0 ? (amt / sumTotal) * 100 : 0.0;
        final ratio = maxVal > 0 ? (amt / maxVal).clamp(0.0, 1.0) : 0.0;
        rows.add(
          _SummaryTrendRow(
            key: ym,
            label: 'Tháng $mNum/$_selectedYear',
            amount: amt,
            sharePct: share,
            barRatio: ratio,
            isPeak: maxVal > 0 && amt == maxVal,
            isCurrent: ym == currentVnYm,
            currentLabel: 'Tháng này',
            onTap: () {
              _setState(() {
                _selectedMonth = mNum;
                _scope = ExpenseSummaryScope.month;
              });
              unawaited(_ensureActiveScopeLoaded());
            },
          ),
        );
      }
    } else if (_scope == ExpenseSummaryScope.year) {
      if (_yearTrend == YearTrendBreakdown.quarter) {
        final qTotals = <int>[];
        for (var q = 1; q <= 4; q++) {
          final qMonths = _monthsForQuarter(_selectedYear, q);
          final qSum = qMonths.fold<int>(
            0,
            (s, ym) => s + state.summaryForMonth(ym).total,
          );
          qTotals.add(qSum);
        }
        final yearSum = qTotals.fold<int>(0, (s, v) => s + v);
        final maxVal = qTotals.fold<int>(0, math.max);

        for (var q = 1; q <= 4; q++) {
          final startM = (q - 1) * 3 + 1;
          final endM = startM + 2;
          final amt = qTotals[q - 1];
          final share = yearSum > 0 ? (amt / yearSum) * 100 : 0.0;
          final ratio = maxVal > 0 ? (amt / maxVal).clamp(0.0, 1.0) : 0.0;
          final quarterIndex = q;
          rows.add(
            _SummaryTrendRow(
              key: 'Q$q-$_selectedYear',
              label: 'Quý $q/$_selectedYear (T$startM–T$endM)',
              amount: amt,
              sharePct: share,
              barRatio: ratio,
              isPeak: maxVal > 0 && amt == maxVal,
              isCurrent:
                  _selectedYear == currentVnYear && q == currentVnQuarter,
              currentLabel: 'Quý này',
              onTap: () {
                _setState(() {
                  _selectedQuarter = quarterIndex;
                  _scope = ExpenseSummaryScope.quarter;
                });
                unawaited(_ensureActiveScopeLoaded());
              },
            ),
          );
        }
      } else {
        final months = _monthsForYear(_selectedYear);
        final mTotals = [
          for (final ym in months) state.summaryForMonth(ym).total,
        ];
        final yearSum = mTotals.fold<int>(0, (s, v) => s + v);
        final maxVal = mTotals.fold<int>(0, math.max);

        for (var i = 0; i < months.length; i++) {
          final ym = months[i];
          final mNum = i + 1;
          final amt = mTotals[i];
          if (amt <= 0 && ym != currentVnYm && yearSum > 0) continue;
          final share = yearSum > 0 ? (amt / yearSum) * 100 : 0.0;
          final ratio = maxVal > 0 ? (amt / maxVal).clamp(0.0, 1.0) : 0.0;
          rows.add(
            _SummaryTrendRow(
              key: ym,
              label: 'Tháng $mNum/$_selectedYear',
              amount: amt,
              sharePct: share,
              barRatio: ratio,
              isPeak: maxVal > 0 && amt == maxVal,
              isCurrent: ym == currentVnYm,
              currentLabel: 'Tháng này',
              onTap: () {
                _setState(() {
                  _selectedMonth = mNum;
                  _scope = ExpenseSummaryScope.month;
                });
                unawaited(_ensureActiveScopeLoaded());
              },
            ),
          );
        }
      }
    } else {
      final activeYm =
          '$_selectedYear-${_selectedMonth.toString().padLeft(2, '0')}';
      final months = [
        FinanceMonthUtils.shiftMonth(activeYm, -2),
        FinanceMonthUtils.shiftMonth(activeYm, -1),
        activeYm,
      ];
      final totals = [for (final ym in months) state.summaryForMonth(ym).total];
      final sumTotal = totals.fold<int>(0, (s, v) => s + v);
      final maxVal = totals.fold<int>(0, math.max);

      for (var i = 0; i < months.length; i++) {
        final ym = months[i];
        final mNum = FinanceMonthUtils.monthNumberOf(ym);
        final yNum = FinanceMonthUtils.yearOf(ym);
        final amt = totals[i];
        final share = sumTotal > 0 ? (amt / sumTotal) * 100 : 0.0;
        final ratio = maxVal > 0 ? (amt / maxVal).clamp(0.0, 1.0) : 0.0;
        rows.add(
          _SummaryTrendRow(
            key: ym,
            label: 'Tháng $mNum/$yNum',
            amount: amt,
            sharePct: share,
            barRatio: ratio,
            isPeak: maxVal > 0 && amt == maxVal,
            isCurrent: ym == activeYm,
            currentLabel: 'Đang xem',
            onTap: () => _selectMonth(mNum, year: yNum),
          ),
        );
      }
    }

    return Container(
      key: const ValueKey('finance-summary-trend-card'),
      padding: const EdgeInsets.fromLTRB(15, 13, 15, 13),
      decoration: BoxDecoration(
        color: p.card,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_scope == ExpenseSummaryScope.year) ...[
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                for (var i = 0; i < YearTrendBreakdown.values.length; i++) ...[
                  if (i > 0) const SizedBox(width: 8),
                  SizedBox(
                    height: 44,
                    child: Center(
                      widthFactor: 1,
                      child: OmniChoicePill(
                        key: ValueKey(
                          'finance-summary-year-by-${YearTrendBreakdown.values[i].name}',
                        ),
                        label: YearTrendBreakdown.values[i].label,
                        selected: _yearTrend == YearTrendBreakdown.values[i],
                        onTap: () => _setState(
                          () => _yearTrend = YearTrendBreakdown.values[i],
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 6),
          ],
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) const SizedBox(height: 7),
            _buildTrendRowItem(p, rows[i]),
          ],
        ],
      ),
    );
  }

  Widget _buildTrendRowItem(FinancePalette p, _SummaryTrendRow row) {
    return InkWell(
      key: ValueKey('finance-summary-trend-${row.key}'),
      onTap: row.onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: row.isCurrent ? p.control : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        row.label,
                        style: OmniType.caption.copyWith(
                          color: p.ink,
                          fontWeight: row.isCurrent
                              ? FontWeight.w600
                              : FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  FinanceMonthUtils.formatVndSpace(row.amount),
                  style: OmniType.caption.copyWith(
                    color: p.ink,
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(width: 6),
                SizedBox(
                  width: 50,
                  child: Text(
                    row.amount > 0
                        ? '${row.sharePct.toStringAsFixed(1).replaceAll('.', ',')}%'
                        : '0%',
                    maxLines: 1,
                    softWrap: false,
                    textAlign: TextAlign.right,
                    style: OmniType.micro.copyWith(
                      color: p.muted,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 5),
            ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: SizedBox(
                height: 5,
                child: LinearProgressIndicator(
                  value: row.barRatio,
                  backgroundColor: p.ink.withValues(alpha: 0.07),
                  valueColor: AlwaysStoppedAnimation<Color>(p.primary),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
