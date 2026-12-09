part of 'expenses_page.dart';

extension _ExpensesPageCards on _ExpensesPageState {
  Widget _buildLoadingCard(FinancePalette p, FinanceLedgerState state) {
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
            'Đang tải sổ chi phí ${FinanceMonthUtils.formatMonthFull(state.activeMonth)}…',
            textAlign: TextAlign.center,
            style: OmniType.bodySm.copyWith(color: p.muted),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorCard(
    FinancePalette p,
    String message,
    FinanceLedgerNotifier notifier,
  ) {
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 28),
      decoration: BoxDecoration(
        color: p.card,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          Icon(LucideIcons.cloudOff, size: 32, color: p.danger),
          const SizedBox(height: 10),
          Text(
            message,
            textAlign: TextAlign.center,
            style: OmniType.bodySm.copyWith(color: p.ink),
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: 36,
            child: FilledButton.icon(
              onPressed: notifier.refresh,
              icon: const Icon(LucideIcons.refreshCw, size: 16),
              label: const Text('Thử lại'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInlineErrorBanner(
    FinancePalette p,
    String message,
    FinanceLedgerNotifier notifier,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: p.dangerSoft,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Icon(LucideIcons.circleAlert, size: 16, color: p.danger),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: OmniType.caption.copyWith(color: p.danger),
            ),
          ),
          const SizedBox(width: 8),
          InkWell(
            onTap: notifier.refresh,
            borderRadius: BorderRadius.circular(6),
            // Vùng chạm 44 dù chữ nhỏ.
            child: Container(
              constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Text(
                'Thử lại',
                style: OmniType.caption.copyWith(
                  color: p.danger,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Nội dung viên kính dưới thanh trên: ô tìm và sắp xếp.
  /// [OmniTopBar] lo viên kính, lớp mờ khi đang tìm và nút "Huỷ".
  Widget _buildSearchRow(
    FinancePalette p,
    FinanceLedgerState state,
    FinanceLedgerNotifier notifier,
    bool sortActive,
  ) {
    return Material(
      type: MaterialType.transparency,
      child: SizedBox(
        height: 44,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(6, 0, 2, 0),
          child: Row(
            children: [
              // Ô tìm chuẩn; lọc tại chỗ trên các tháng đã tải nên gửi ngay.
              // Sắp xếp nằm TRONG ô tìm (header gọn, duyệt 09/12/2026).
              Expanded(
                child: OmniSearchField(
                  key: const ValueKey('finance-search-input'),
                  hint: 'Tìm khoản chi, số tiền',
                  flat: true,
                  dense: true,
                  debounce: Duration.zero,
                  value: state.searchQuery,
                  onChanged: notifier.setSearchQuery,
                  filter: _buildBarIcon(
                    key: const ValueKey('finance-sort-btn'),
                    anchorKey: _sortBtnKey,
                    tooltip: 'Sắp xếp danh sách',
                    icon: LucideIcons.arrowUpDown,
                    color: sortActive ? p.primaryInk : p.ink,
                    onTap: _openSortMenu,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Biểu tượng phẳng trong viên kính tìm, vùng chạm 44×44.
  Widget _buildBarIcon({
    required Key key,
    Key? anchorKey,
    required String tooltip,
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: InkResponse(
        key: key,
        onTap: onTap,
        radius: 22,
        child: SizedBox(
          key: anchorKey,
          width: 44,
          height: 44,
          child: Icon(icon, size: OmniIconSize.md, color: color),
        ),
      ),
    );
  }

  /// Nút ‹ › đổi tháng liền kề trên thẻ tổng chi, vùng chạm 40×40.
  Widget _buildSummaryCard(
    FinancePalette p,
    FinanceLedgerState state,
    FinanceLedgerNotifier notifier,
  ) {
    final summary = state.activeSummary;
    final prevYm = FinanceMonthUtils.shiftMonth(state.activeMonth, -1);
    final nextYm = FinanceMonthUtils.shiftMonth(state.activeMonth, 1);
    final delta = summary.deltaPill;
    final grpBtnActive = state.grpOpen || state.fltGroup != null;

    // Khối tổng (spec §3.4): thẻ bo 16, số tiền 30/800 lớn nhất màn, số phụ
    // (Đã trả / Phải trả) ở dưới cách một đường kẻ. Giữ bộ chọn tháng trên
    // số nên không dùng thẳng OmniTotalCard (nhãn của nó chỉ là chữ).
    return OmniGroupSection(
      dividerIndent: 16,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 7, 16, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Hàng 1: bộ chọn tháng (‹ Tháng 11/2026 ›) bên trái, nút tỷ trọng
              // theo nhóm bên phải. Tháng đứng ngay trên con số nó chi phối nên
              // không cần nhãn "Tổng chi tháng X".
              Row(
                children: [
                  // Bộ chọn kỳ chuẩn (Chuẩn Mobile UI — PeriodPicker, A4):
                  // tên tháng chạm mở danh sách tháng kèm số khoản / tổng.
                  Expanded(
                    child: OmniPeriodBar(
                      label: FinanceMonthUtils.formatMonthFull(
                        state.activeMonth,
                      ),
                      labelKey: _monthBtnKey,
                      labelTooltip: 'Chọn tháng khác',
                      onTapLabel: _openMonthPickerMenu,
                      prevKey: const ValueKey('finance-prev-month-btn'),
                      nextKey: const ValueKey('finance-next-month-btn'),
                      prevTooltip: 'Tháng trước',
                      nextTooltip: 'Tháng sau',
                      onPrev: () => notifier.selectMonth(prevYm),
                      onNext: () => notifier.selectMonth(nextYm),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Tooltip(
                    message: 'Tỷ trọng theo nhóm',
                    child: InkWell(
                      key: const ValueKey('finance-grp-toggle'),
                      onTap: notifier.toggleGroupBreakdown,
                      borderRadius: BorderRadius.circular(99),
                      // Hình 28, vùng chạm 44.
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            color: grpBtnActive ? p.primarySoft : p.control,
                            shape: BoxShape.circle,
                          ),
                          alignment: Alignment.center,
                          child: Icon(
                            LucideIcons.chartPie,
                            size: 15,
                            color: grpBtnActive ? p.primaryInk : p.ink2,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              // Hàng 2: số tổng chi (không co nhỏ bằng FittedBox) + nhãn biến động.
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 10,
                runSpacing: 6,
                children: [
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Text(
                          FinanceMonthUtils.formatNumber(summary.total),
                          maxLines: 1,
                          softWrap: false,
                          style: OmniType.displayLg.copyWith(
                            color: p.ink,
                            fontWeight: FontWeight.w800,
                            height: 1.25,
                            letterSpacing: -0.6,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          'đ',
                          style: OmniType.section.copyWith(
                            color: p.muted,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  // Biến động so tháng trước = nhãn trạng thái (bo 6): tăng
                  // vàng, giảm xanh lá.
                  if (delta != null)
                    OmniStatusLabel(
                      label: delta.text,
                      tone: delta.isIncrease
                          ? OmniTone.warning
                          : OmniTone.success,
                    ),
                ],
              ),
              // Thanh tiến độ 6px
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: SizedBox(
                    height: 6,
                    child: LinearProgressIndicator(
                      value: summary.paidRatio,
                      backgroundColor: p.amberSoft,
                      valueColor: AlwaysStoppedAnimation<Color>(p.primary),
                    ),
                  ),
                ),
              ),
              if (summary.excluded.count > 0 && summary.excluded.total != 0)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'Ngoài chi phí: ${FinanceMonthUtils.formatVndSpace(summary.excluded.total)} (${summary.excluded.count} khoản không tính CP)',
                    style: OmniType.micro.copyWith(
                      color: p.muted,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
            ],
          ),
        ),
        // Số phụ của khối tổng: chạm để lọc theo trạng thái trả.
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _TotalStat(
                  key: const ValueKey('finance-flt-paid'),
                  label: 'Đã trả',
                  value: FinanceMonthUtils.formatVndSpace(summary.paid),
                  active: state.fltStatus == 'paid',
                  onTap: () => notifier.toggleStatusFilter('paid'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _TotalStat(
                  key: const ValueKey('finance-flt-owe'),
                  label: 'Phải trả',
                  value: FinanceMonthUtils.formatVndSpace(summary.outstanding),
                  warning: summary.outstanding > 0,
                  active: state.fltStatus == 'owe',
                  onTap: () => notifier.toggleStatusFilter('owe'),
                ),
              ),
            ],
          ),
        ),
        // Expandable group breakdown (grp-panel)
        if (state.grpOpen)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 11),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.only(bottom: 7),
                  // Không chữ giải thích "chạm để lọc": dòng nhóm tự là nút.
                  child: Text(
                    'TỶ TRỌNG THEO NHÓM',
                    style: OmniType.overline.copyWith(
                      color: p.muted,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.4,
                    ),
                  ),
                ),
                if (summary.byGroup.isEmpty)
                  const OmniEmptyState(
                    compact: true,
                    icon: LucideIcons.chartPie,
                    title: 'Chưa có số liệu kỳ này',
                  ),
                for (final g in summary.byGroup)
                  _buildGroupBreakdownRow(
                    p,
                    g,
                    total: summary.total,
                    selected: state.fltGroup == g.groupId,
                    onTap: () => notifier.toggleGroupFilter(g.groupId),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Số phụ dưới khối tổng (cùng khuôn `OmniTotalCard`): số 15/700 trên, nhãn
/// 12 xám dưới. Đang lọc → xanh; còn nợ → vàng. Không bao giờ cắt số.
class _TotalStat extends StatelessWidget {
  const _TotalStat({
    super.key,
    required this.label,
    required this.value,
    required this.onTap,
    this.active = false,
    this.warning = false,
  });

  final String label;
  final String value;
  final VoidCallback onTap;
  final bool active;
  final bool warning;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = active
        ? scheme.primary
        : warning
        ? OmniColors.warningTextOf(context)
        : scheme.onSurface;
    return Semantics(
      button: true,
      selected: active,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Align(
            alignment: Alignment.topLeft,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                // Số đủ, không thu nhỏ (không FittedBox): hẹp thì xuống dòng.
                Text(
                  value,
                  style: OmniType.bodyStrong.copyWith(
                    fontWeight: FontWeight.w700,
                    color: color,
                    fontFeatures: OmniType.tabular,
                  ),
                ),
                Text(
                  label,
                  maxLines: 1,
                  style: OmniType.micro.copyWith(
                    fontWeight: FontWeight.w400,
                    color: active ? scheme.primary : scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
