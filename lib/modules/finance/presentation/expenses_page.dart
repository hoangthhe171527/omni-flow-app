import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../application/finance_providers.dart';
import '../domain/finance_models.dart';
import 'widgets/expense_add_sheet.dart';
import 'widgets/expense_keypad_sheet.dart';
import 'widgets/expense_row_tile.dart';
import 'widgets/finance_palette.dart';

part 'expenses_page_cards.dart';
part 'expenses_page_sections.dart';

/// Màn hình gốc **Sổ chi phí** (`lib/modules/finance/presentation/expenses_page.dart`),
/// đồng bộ dữ liệu trực tiếp với API `/api/v1/finance/*` và Web:
/// - 5 khoản cố định hàng tháng (Chi phí kho, Điện nước, Lương nhân sự, Lãi vay, Lương kế toán dịch vụ)
/// - Tìm kiếm theo số tiền (`450k`, `2.45tr`, `2.450.000`), ngày, loại, chứng từ
/// - Sắp xếp đa chiều chuẩn iOS (`Ngày ghi nhận`, `Thời gian nhập`, `Ngày thanh toán`, `Loại chi phí`, `Số tiền`)
/// - Đính kèm chứng từ / phiếu chi thật lên máy chủ
/// - Hiển thị toàn bộ số tiền rõ ràng, tự co giãn thông minh (`FittedBox`), tuyệt đối không cắt `...`
/// - Header cùng khuôn các màn khác: `OmniTopBar` + viên kính tìm (sắp xếp); "+" là nút kính góc phải dưới;
///   tháng chọn ngay trên thẻ tổng chi (‹ Tháng 11/2026 ›, chạm tên tháng mở menu, vuốt ngang thẻ)
class ExpensesPage extends ConsumerStatefulWidget {
  const ExpensesPage({super.key});

  @override
  ConsumerState<ExpensesPage> createState() => _ExpensesPageState();
}

class _ExpensesPageState extends ConsumerState<ExpensesPage> {
  final GlobalKey _monthBtnKey = GlobalKey();
  final GlobalKey _sortBtnKey = GlobalKey();

  Future<void> _openMonthPickerMenu() async {
    final state = ref.read(financeLedgerProvider);
    final months = FinanceMonthUtils.pickerMonths(
      activeMonth: state.activeMonth,
      clock: state.clock,
    );
    final picked = await showFinancePopoverMenu<String>(
      context: context,
      anchorContext: _monthBtnKey.currentContext,
      header: 'Chọn kỳ sổ chi phí',
      width: 248,
      items: [
        for (final ym in months)
          FinancePopoverItem<String>(
            value: ym,
            label: FinanceMonthUtils.formatMonthFull(ym),
            subtitle: state.statsForMonth(ym).loaded
                ? '${state.statsForMonth(ym).count} khoản · ${FinanceMonthUtils.formatVndSpace(state.statsForMonth(ym).total)}'
                : 'Chạm để tải dữ liệu',
            stackSubtitle: true,
            selected: ym == state.activeMonth,
          ),
      ],
    );
    if (picked != null && mounted) {
      await ref.read(financeLedgerProvider.notifier).selectMonth(picked);
    }
  }

  Future<void> _openSortMenu() async {
    final state = ref.read(financeLedgerProvider);
    final picked = await showFinancePopoverMenu<ExpenseSortMode>(
      context: context,
      anchorContext: _sortBtnKey.currentContext,
      header: 'Sắp xếp danh sách',
      width: 256,
      items: [
        for (final mode in ExpenseSortMode.values)
          FinancePopoverItem<ExpenseSortMode>(
            value: mode,
            label: mode.label,
            selected: mode == state.sortMode,
          ),
      ],
    );
    if (picked != null && mounted) {
      ref.read(financeLedgerProvider.notifier).setSortMode(picked);
    }
  }

  Future<void> _openRecurringAmountKeypad(
    int index,
    RecurringExpenseSuggestion suggestion,
    int currentAmount,
  ) async {
    final chips = FinanceSeedCatalog.buildHistoryChips(suggestion.history);
    final res = await showExpenseKeypadSheet(
      context: context,
      title: suggestion.titleForMonth,
      initialAmount: currentAmount,
      chips: chips,
    );
    if (res != null && res.amount > 0 && mounted) {
      ref
          .read(financeLedgerProvider.notifier)
          .updateRecurringAmount(index, res.amount);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Toast chuẩn của app (nền theo chế độ, nút "Hoàn tác" ở lại tới khi bấm
    // hoặc có toast mới) thay băng tự dựng tự ẩn sau 4,5 giây.
    ref.listen(financeLedgerProvider.select((s) => s.toast), (prev, next) {
      if (next == null || next.id == prev?.id) return;
      showOmniToast(
        context,
        next.text,
        actionLabel: next.canUndo ? 'Hoàn tác' : null,
        onAction: next.canUndo
            ? ref.read(financeLedgerProvider.notifier).undo
            : null,
      );
    });
    final state = ref.watch(financeLedgerProvider);
    final notifier = ref.read(financeLedgerProvider.notifier);
    final p = FinancePalette.of(context);
    final sortActive = state.sortMode != ExpenseSortMode.spentDateDesc;
    final activeLoaded = state.isMonthLoaded(state.activeMonth);

    return Scaffold(
      // Cùng khuôn với Khách / Cơ hội: hàng logo + chuông + tài khoản, bên
      // dưới là một viên kính 44 chứa ô tìm và sắp xếp. Danh sách chạy
      // dưới thanh và nhoè dần.
      extendBodyBehindAppBar: true,
      backgroundColor: p.bg,
      appBar: OmniTopBar(
        allowBack: true,
        semanticsTitle: 'Sổ chi phí',
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(44),
          child: _buildSearchRow(p, state, notifier, sortActive),
        ),
      ),
      // Thêm khoản chi: nút + kính góc phải dưới (rà soát 12/11); ô tìm chỉ
      // còn tìm + sắp xếp.
      body: OmniFabLayer(
        fab: OmniLiquidFab(
          key: const ValueKey('finance-add-btn'),
          tooltip: 'Thêm khoản chi',
          onPressed: (_) => showExpenseAddSheet(context: context),
        ),
        body: Stack(
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 680),
                child: OmniTopBarOverlap.wrap(
                  child: Builder(
                    builder: (context) {
                      final top = OmniTopBarOverlap.of(context);
                      return RefreshIndicator(
                        edgeOffset: top,
                        onRefresh: notifier.refresh,
                        color: p.primary,
                        // builder: tháng đông khoản chi chỉ dựng các nhóm ngày
                        // đang hiện trên màn, không dựng cả tháng một lượt.
                        child: _lazyList(
                          physics: const AlwaysScrollableScrollPhysics(),
                          // Chừa thanh tab kính + vùng an toàn + nút + kính.
                          padding: EdgeInsets.fromLTRB(
                            16,
                            top + 4,
                            16,
                            OmniFabLayer.listBottom(context),
                          ),
                          builders: [
                            if (state.isLoading && !activeLoaded)
                              () => _buildLoadingCard(p, state)
                            else if (state.errorMessage != null &&
                                !activeLoaded)
                              () => _buildErrorCard(
                                p,
                                state.errorMessage!,
                                notifier,
                              )
                            else ...[
                              if (state.errorMessage != null)
                                () => Padding(
                                  padding: const EdgeInsets.only(bottom: 10),
                                  child: _buildInlineErrorBanner(
                                    p,
                                    state.errorMessage!,
                                    notifier,
                                  ),
                                ),
                              // TIER 1: Summary Card
                              // Vuốt ngang thẻ để sang tháng liền kề.
                              () => GestureDetector(
                                key: const ValueKey('finance-month-carousel'),
                                onHorizontalDragEnd: (details) {
                                  final vx = details.primaryVelocity ?? 0;
                                  if (vx.abs() < 120) return;
                                  notifier.selectMonth(
                                    FinanceMonthUtils.shiftMonth(
                                      state.activeMonth,
                                      vx < 0 ? 1 : -1,
                                    ),
                                  );
                                },
                                child: _buildSummaryCard(p, state, notifier),
                              ),
                              // TIER 2: Monthly Recurring Card (5 khoản cố định)
                              if (state.showRecurringCard)
                                () => Padding(
                                  padding: const EdgeInsets.only(top: 10),
                                  child: _buildRecurringCard(
                                    p,
                                    state,
                                    notifier,
                                  ),
                                ),
                              // Active Filter / Sort Banner
                              if (state.hasActiveFilter)
                                () => Padding(
                                  padding: const EdgeInsets.only(top: 10),
                                  child: _buildActiveFilterBanner(
                                    p,
                                    state,
                                    notifier,
                                  ),
                                ),
                              // TIER 3: Grouped Expense List (lazy per row)
                              ..._buildGroupedSectionBuilders(p, state),
                            ],
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  static Widget _lazyList({
    required ScrollPhysics physics,
    required EdgeInsetsGeometry padding,
    required List<Widget Function()> builders,
  }) {
    return ListView.builder(
      physics: physics,
      padding: padding,
      itemCount: builders.length,
      itemBuilder: (_, i) => builders[i](),
    );
  }
}
