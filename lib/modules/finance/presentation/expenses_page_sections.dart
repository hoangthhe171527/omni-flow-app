part of 'expenses_page.dart';

extension _ExpensesPageSections on _ExpensesPageState {
  Widget _buildGroupBreakdownRow(
    FinancePalette p,
    LedgerGroupTotal g, {
    required int total,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final isExcluded = !g.countsAsExpense;
    final pct = (!isExcluded && total > 0 && g.amount > 0)
        ? (g.amount / total * 100).round()
        : 0;
    final ratio = (!isExcluded && total > 0 && g.amount > 0)
        ? (g.amount / total).clamp(0.0, 1.0)
        : 0.0;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        margin: const EdgeInsets.only(top: 2),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? p.primarySoft : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          children: [
            Row(
              children: [
                OmniIconTile(
                  LucideIcons.shapes,
                  color: p.primary,
                  background: p.primarySoft,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    g.resolvedName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: OmniType.caption.copyWith(
                      color: p.ink,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  isExcluded ? 'Không tính CP' : '$pct%',
                  style: OmniType.micro.copyWith(
                    color: p.muted,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  FinanceMonthUtils.formatVndSpace(g.amount),
                  maxLines: 1,
                  style: OmniType.caption.copyWith(
                    color: p.ink,
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 5),
            ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: SizedBox(
                height: 4,
                child: LinearProgressIndicator(
                  value: ratio,
                  backgroundColor: p.track,
                  valueColor: AlwaysStoppedAnimation<Color>(p.primary),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRecurringCard(
    FinancePalette p,
    FinanceLedgerState state,
    FinanceLedgerNotifier notifier,
  ) {
    final suggestions = state.activeRecurringSuggestions;
    final selectedCount = state.selectedRecurringCount;
    final selectedSum = state.selectedRecurringSum;
    final allSum = state.allRecurringSum;

    return OmniGroupSection(
      dividerIndent: 54,
      children: [
        // Header: rc-head với OmniIconTile một tông màu chính
        InkWell(
          key: const ValueKey('finance-recur-head'),
          onTap: notifier.toggleRecurringExpanded,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                OmniIconTile(
                  LucideIcons.refreshCw,
                  color: p.primary,
                  background: p.primarySoft,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Khoản cố định',
                        style: OmniType.bodySm.copyWith(
                          color: p.ink,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        allSum > 0
                            ? '${suggestions.length} khoản · ${FinanceMonthUtils.formatVndSpace(allSum)}'
                            : '${suggestions.length} khoản gợi ý · Chạm để nhập số tiền',
                        style: OmniType.caption.copyWith(
                          color: p.muted,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                // "Ghi tất cả" pill button (hoặc mở danh sách nếu chưa có số tiền lịch sử)
                InkWell(
                  key: const ValueKey('finance-recur-commit-all'),
                  onTap: allSum > 0
                      ? () => notifier.commitRecurring(all: true)
                      : notifier.toggleRecurringExpanded,
                  borderRadius: BorderRadius.circular(99),
                  // Viên 32, vùng chạm 44.
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Container(
                      height: 32,
                      padding: const EdgeInsets.symmetric(horizontal: 11),
                      alignment: Alignment.center,
                      // Nút phụ (spec §3.2): nền xanh nhạt, chữ xanh.
                      decoration: BoxDecoration(
                        color: p.primary.withValues(alpha: .10),
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        allSum > 0 ? 'Ghi tất cả' : 'Mở nhập',
                        style: OmniType.caption.copyWith(
                          color: p.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 2),
                AnimatedRotation(
                  turns: state.recurOpen ? 0.25 : 0.0,
                  duration: const Duration(milliseconds: 180),
                  child: Icon(
                    LucideIcons.chevronRight,
                    size: 17,
                    color: p.muted,
                  ),
                ),
              ],
            ),
          ),
        ),
        // Expanded checklist: rc-body
        if (state.recurOpen)
          Column(
            children: [
              for (var i = 0; i < suggestions.length; i++)
                Container(
                  // Dọc 2: ô chọn + ô số tiền đã có vùng chạm 44 riêng.
                  padding: const EdgeInsets.fromLTRB(2, 2, 14, 2),
                  decoration: BoxDecoration(
                    border: i == suggestions.length - 1
                        ? null
                        : Border(
                            bottom: BorderSide(color: p.divider, width: 0.5),
                          ),
                  ),
                  child: Row(
                    children: [
                      InkWell(
                        onTap: () => notifier.toggleRecurringItem(i),
                        borderRadius: BorderRadius.circular(99),
                        // Ô chọn 20, vùng chạm 44.
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Container(
                            width: 20,
                            height: 20,
                            decoration: BoxDecoration(
                              color: state.recurSel[i]
                                  ? p.primary
                                  : Colors.transparent,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: state.recurSel[i]
                                    ? p.primary
                                    : p.muted.withValues(alpha: 0.5),
                                width: 1.5,
                              ),
                            ),
                            alignment: Alignment.center,
                            child: state.recurSel[i]
                                ? const Icon(
                                    LucideIcons.check,
                                    size: 13,
                                    color: Colors.white,
                                  )
                                : null,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: InkWell(
                          onTap: () => notifier.toggleRecurringItem(i),
                          child: Text(
                            suggestions[i].titleForMonth,
                            maxLines: 2,
                            style: OmniType.bodySm.copyWith(
                              color: p.ink,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      InkWell(
                        onTap: () => _openRecurringAmountKeypad(
                          i,
                          suggestions[i],
                          state.recurAmt[i],
                        ),
                        borderRadius: BorderRadius.circular(10),
                        // Ô 29, vùng chạm 44.
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 7.5),
                          child: Container(
                            height: 29,
                            padding: const EdgeInsets.symmetric(horizontal: 9),
                            decoration: BoxDecoration(
                              color: p.control,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  state.recurAmt[i] > 0
                                      ? FinanceMonthUtils.formatVndSpace(
                                          state.recurAmt[i],
                                        )
                                      : 'Nhập số tiền',
                                  maxLines: 1,
                                  style: OmniType.caption.copyWith(
                                    color: state.recurAmt[i] > 0
                                        ? p.ink
                                        : p.primary,
                                    fontWeight: FontWeight.w600,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Icon(
                                  LucideIcons.pencil,
                                  size: 12,
                                  color: p.muted,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 9, 14, 11),
                child: SizedBox(
                  width: double.infinity,
                  height: 44,
                  child: FilledButton(
                    onPressed: selectedCount > 0 && selectedSum > 0
                        ? () => notifier.commitRecurring()
                        : null,
                    child: Text(
                      selectedCount > 0 && selectedSum > 0
                          ? 'Ghi $selectedCount khoản · ${FinanceMonthUtils.formatVndSpace(selectedSum)}'
                          : (selectedCount > 0
                                ? 'Nhập số tiền cho khoản đã chọn'
                                : 'Chọn ít nhất 1 khoản'),
                      maxLines: 1,
                      softWrap: false,
                      style: OmniType.bodySm.copyWith(
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
      ],
    );
  }

  Widget _buildActiveFilterBanner(
    FinancePalette p,
    FinanceLedgerState state,
    FinanceLedgerNotifier notifier,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: p.primarySoft,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: p.selLine, width: 0.5),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              'Đang lọc: ${state.activeFilterDescription}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: OmniType.caption.copyWith(
                color: p.primaryInk,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 8),
          InkWell(
            key: const ValueKey('finance-clear-filter'),
            onTap: notifier.clearFilters,
            borderRadius: BorderRadius.circular(6),
            // Vùng chạm 44 dù chữ nhỏ.
            child: Container(
              constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                '× Bỏ lọc',
                style: OmniType.caption.copyWith(
                  color: p.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget Function()> _buildGroupedSectionBuilders(
    FinancePalette p,
    FinanceLedgerState state,
  ) {
    final sections = state.groupedSections;
    if (sections.isEmpty) {
      final isMonthEmpty =
          state.activeMonthItems.isEmpty && !state.hasActiveFilter;
      // Chuẩn Mobile UI: trống thật mời tạo khoản đầu tiên; trống do lọc /
      // tìm chỉ một câu + "Bỏ lọc".
      final notifier = ref.read(financeLedgerProvider.notifier);
      return [
        () => isMonthEmpty
            ? OmniEmptyState(
                compact: true,
                icon: LucideIcons.banknote,
                title:
                    'Chưa có khoản chi nào trong ${FinanceMonthUtils.formatMonthFull(state.activeMonth)}',
                actionLabel: 'Thêm khoản chi',
                onAction: () => showExpenseAddSheet(context: context),
              )
            : OmniEmptyState.filtered(
                title: 'Không có khoản chi khớp bộ lọc',
                onAction: () {
                  notifier.clearFilters();
                  notifier.clearSearch();
                },
              ),
      ];
    }

    return [
      for (final section in sections) ...[
        () => Padding(
          padding: const EdgeInsets.fromLTRB(4, 12, 4, 6),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  section.headerLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: OmniType.caption.copyWith(
                    color: p.muted,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                FinanceMonthUtils.formatVndSpace(section.totalAmount),
                maxLines: 1,
                style: OmniType.caption.copyWith(
                  color: p.muted,
                  fontWeight: FontWeight.w500,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
        for (var i = 0; i < section.items.length; i++)
          () {
            final item = section.items[i];
            final len = section.items.length;
            return Container(
              decoration: BoxDecoration(
                color: p.card,
                borderRadius: BorderRadius.vertical(
                  // Nhóm bo 16 (spec §3.5).
                  top: i == 0 ? const Radius.circular(16) : Radius.zero,
                  bottom: i == len - 1
                      ? const Radius.circular(16)
                      : Radius.zero,
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: ExpenseRowTile(
                key: ValueKey('expense-row-${item.id}'),
                item: item,
                showBottomDivider: i < len - 1,
                isFlashed: state.flashedIds.contains(item.id),
              ),
            );
          },
      ],
    ];
  }
}
