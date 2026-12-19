import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../application/finance_providers.dart';
import '../domain/finance_models.dart';
import 'widgets/expense_row_tile.dart';
import 'widgets/finance_palette.dart';

part 'expense_summary_cards.dart';
part 'expense_summary_breakdown.dart';

/// Chế độ kỳ tổng hợp trên màn hình **Tổng hợp chi phí** (`/finance/summary`).
enum ExpenseSummaryScope {
  month('Theo Tháng'),
  quarter('Theo Quý'),
  year('Theo Năm');

  const ExpenseSummaryScope(this.label);
  final String label;
}

/// Chế độ xem diễn biến trong Năm (`4 Quý` hoặc `12 Tháng`).
enum YearTrendBreakdown {
  quarter('4 Quý'),
  month('12 Tháng');

  const YearTrendBreakdown(this.label);
  final String label;
}

/// Chiều phân tích cơ cấu chi phí (`Theo nhóm` hoặc `Nguồn tiền`).
enum SummaryDimension {
  group('Theo nhóm'),
  account('Nguồn tiền');

  const SummaryDimension(this.label);
  final String label;
}

/// Dữ liệu một dòng diễn biến kỳ con (Tháng hoặc Quý).
@immutable
class _SummaryTrendRow {
  const _SummaryTrendRow({
    required this.key,
    required this.label,
    required this.amount,
    required this.sharePct,
    required this.barRatio,
    this.isPeak = false,
    this.isCurrent = false,
    this.currentLabel = 'Kỳ này',
    this.onTap,
  });

  final String key;
  final String label;
  final int amount;
  final double sharePct;
  final double barRatio;
  final bool isPeak;
  final bool isCurrent;
  final String currentLabel;
  final VoidCallback? onTap;
}

/// Dữ liệu một dòng cơ cấu theo Nhóm chi phí hoặc Nguồn tiền.
@immutable
class _SummaryDimensionRow {
  const _SummaryDimensionRow({
    required this.id,
    required this.name,
    required this.color,
    required this.amount,
    required this.count,
    required this.countLabel,
    required this.sharePct,
    required this.items,
  });

  final String id;
  final String name;
  final Color color;
  final int amount;
  final int count;
  final String countLabel;
  final double sharePct;
  final List<ExpenseItem> items;
}

/// Màn hình độc lập **Tổng hợp chi phí** (`/finance/summary`),
/// tách biệt hoàn toàn với **Sổ chi phí** ghi chép hàng ngày (`/finance/expenses`):
/// - Chuyển đổi 1 chạm giữa **Theo Tháng** · **Theo Quý** · **Theo Năm**
/// - Thẻ Hero Tổng hợp Kỳ: Tổng chi (`Zero-Ellipsis`), TB tháng/ngày, tổng số khoản, biến động so với kỳ trước, Đã trả / Phải trả
/// - Thẻ Diễn biến trong Kỳ: So sánh 3 tháng trong Quý, 4 Quý / 12 Tháng trong Năm, hoặc 3 tháng gần nhất
/// - Thẻ Cơ cấu Chi phí: Chuyển đổi 1 chạm giữa **Theo nhóm** và **Nguồn tiền**, kèm thanh tỷ trọng đa sắc (`Stacked Bar`) và xem danh sách khoản chi của từng mục
class ExpenseSummaryPage extends ConsumerStatefulWidget {
  const ExpenseSummaryPage({
    super.key,
    this.initialScope = ExpenseSummaryScope.quarter,
  });

  final ExpenseSummaryScope initialScope;

  @override
  ConsumerState<ExpenseSummaryPage> createState() => _ExpenseSummaryPageState();
}

class _ExpenseSummaryPageState extends ConsumerState<ExpenseSummaryPage> {
  late ExpenseSummaryScope _scope;
  late int _selectedYear;
  late int _selectedQuarter;
  late int _selectedMonth;
  YearTrendBreakdown _yearTrend = YearTrendBreakdown.quarter;
  SummaryDimension _dimension = SummaryDimension.group;
  bool _initialized = false;

  @override
  void initState() {
    super.initState();
    _scope = widget.initialScope;
    final state = ref.read(financeLedgerProvider);
    final currentYm = state.activeMonth;
    _selectedYear = FinanceMonthUtils.yearOf(currentYm);
    _selectedMonth = FinanceMonthUtils.monthNumberOf(currentYm);
    _selectedQuarter = ((_selectedMonth - 1) ~/ 3) + 1;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _initialized = true;
      _ensureActiveScopeLoaded();
    });
  }

  List<String> _monthsForQuarter(int year, int quarter) {
    final startMonth = (quarter - 1) * 3 + 1;
    return [
      for (var m = startMonth; m < startMonth + 3; m++)
        '$year-${m.toString().padLeft(2, '0')}',
    ];
  }

  List<String> _monthsForYear(int year) {
    return [
      for (var m = 1; m <= 12; m++) '$year-${m.toString().padLeft(2, '0')}',
    ];
  }

  List<String> _activePeriodMonths() {
    return switch (_scope) {
      ExpenseSummaryScope.month => [
        '$_selectedYear-${_selectedMonth.toString().padLeft(2, '0')}',
      ],
      ExpenseSummaryScope.quarter => _monthsForQuarter(
        _selectedYear,
        _selectedQuarter,
      ),
      ExpenseSummaryScope.year => _monthsForYear(_selectedYear),
    };
  }

  List<String> _comparisonPeriodMonths() {
    switch (_scope) {
      case ExpenseSummaryScope.month:
        final ym =
            '$_selectedYear-${_selectedMonth.toString().padLeft(2, '0')}';
        return [
          FinanceMonthUtils.shiftMonth(ym, -1),
          FinanceMonthUtils.shiftMonth(ym, -2),
        ];
      case ExpenseSummaryScope.quarter:
        final prevQ = _selectedQuarter == 1 ? 4 : _selectedQuarter - 1;
        final prevY = _selectedQuarter == 1 ? _selectedYear - 1 : _selectedYear;
        return _monthsForQuarter(prevY, prevQ);
      case ExpenseSummaryScope.year:
        return const [];
    }
  }

  Future<void> _ensureActiveScopeLoaded({bool forceRefresh = false}) async {
    if (!mounted) return;
    final toLoad = <String>{
      ..._activePeriodMonths(),
      ..._comparisonPeriodMonths(),
    };
    await ref
        .read(financeLedgerProvider.notifier)
        .ensureMonthsLoaded(toLoad, forceRefresh: forceRefresh);
  }

  void _setScope(ExpenseSummaryScope next) {
    if (_scope == next) return;
    setState(() => _scope = next);
    unawaited(_ensureActiveScopeLoaded());
  }

  void _selectQuarter(int q) {
    final clamped = q.clamp(1, 4);
    setState(() => _selectedQuarter = clamped);
    unawaited(_ensureActiveScopeLoaded());
  }

  void _selectMonth(int m, {int? year}) {
    setState(() {
      if (year != null) _selectedYear = year;
      _selectedMonth = m.clamp(1, 12);
      _selectedQuarter = ((_selectedMonth - 1) ~/ 3) + 1;
    });
    unawaited(_ensureActiveScopeLoaded());
  }

  void _selectYear(int y) {
    setState(() => _selectedYear = y);
    unawaited(_ensureActiveScopeLoaded());
  }

  void _shiftPeriod(int delta) {
    setState(() {
      switch (_scope) {
        case ExpenseSummaryScope.month:
          final ym =
              '$_selectedYear-${_selectedMonth.toString().padLeft(2, '0')}';
          final shifted = FinanceMonthUtils.shiftMonth(ym, delta);
          _selectedYear = FinanceMonthUtils.yearOf(shifted);
          _selectedMonth = FinanceMonthUtils.monthNumberOf(shifted);
          _selectedQuarter = ((_selectedMonth - 1) ~/ 3) + 1;
        case ExpenseSummaryScope.quarter:
          var q = _selectedQuarter + delta;
          var y = _selectedYear;
          while (q < 1) {
            q += 4;
            y -= 1;
          }
          while (q > 4) {
            q -= 4;
            y += 1;
          }
          _selectedQuarter = q;
          _selectedYear = y;
        case ExpenseSummaryScope.year:
          _selectedYear = (_selectedYear + delta).clamp(2020, 2035);
      }
    });
    unawaited(_ensureActiveScopeLoaded());
  }

  /// Nhãn của nút kỳ: "Tháng 11 · 2026", "Quý 4 · 2026", "Năm 2026".
  String get _periodLabel => switch (_scope) {
    ExpenseSummaryScope.month => 'Tháng $_selectedMonth · $_selectedYear',
    ExpenseSummaryScope.quarter => 'Quý $_selectedQuarter · $_selectedYear',
    ExpenseSummaryScope.year => 'Năm $_selectedYear',
  };

  /// Sheet chọn kỳ: năm (chip) rồi quý / tháng; chế độ Năm chỉ chọn năm.
  Future<void> _openPeriodPicker(FinanceLedgerState state) async {
    final currentYear = FinanceMonthUtils.yearOf(
      FinanceMonthUtils.currentVnMonth(state.clock),
    );
    final years = <int>{
      for (var i = 0; i <= 3; i++) currentYear - i,
      _selectedYear,
    }.toList()..sort((a, b) => b.compareTo(a));

    final picked = await showOmniSheet<({int year, int part})>(
      context: context,
      builder: (_) => _PeriodPickerSheet(
        scope: _scope,
        years: years,
        year: _selectedYear,
        part: switch (_scope) {
          ExpenseSummaryScope.month => _selectedMonth,
          ExpenseSummaryScope.quarter => _selectedQuarter,
          ExpenseSummaryScope.year => 0,
        },
      ),
    );
    if (picked == null || !mounted) return;
    switch (_scope) {
      case ExpenseSummaryScope.month:
        _selectMonth(picked.part, year: picked.year);
      case ExpenseSummaryScope.quarter:
        setState(() => _selectedYear = picked.year);
        _selectQuarter(picked.part);
      case ExpenseSummaryScope.year:
        _selectYear(picked.year);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(
      financeLedgerProvider.select(
        (s) => (
          s.loadedMonths,
          s.isLoading,
          s.syncing,
          s.errorMessage,
          s.itemsByMonth,
          s.summariesByMonth,
          s.clock,
        ),
      ),
    );
    final state = ref.read(financeLedgerProvider);
    final p = FinancePalette.of(context);
    if (!_initialized && state.loadedMonths.isNotEmpty) {
      _initialized = true;
    }

    final periodMonths = _activePeriodMonths();
    final anyLoaded = periodMonths.any(state.isMonthLoaded);

    return Scaffold(
      backgroundColor: p.bg,
      appBar: OmniAppBar(
        title: 'Tổng hợp chi phí',
        backgroundColor: p.bg,
        // Không nút làm mới: kéo xuống để làm mới như mọi màn khác.
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: Column(
            children: [
              // KHỐI 1: Bộ chuyển Tháng / Quý / Năm + Thanh chọn kỳ
              // Hai hàng: Tháng / Quý / Năm, rồi ‹ kỳ › (chạm giữa mở sheet).
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: Column(
                  children: [
                    OmniSegmented(
                      key: const ValueKey('finance-summary-scope'),
                      labels: const ['Tháng', 'Quý', 'Năm'],
                      index: ExpenseSummaryScope.values.indexOf(_scope),
                      onChanged: (i) =>
                          _setScope(ExpenseSummaryScope.values[i]),
                    ),
                    const SizedBox(height: 8),
                    _buildPeriodRow(state),
                  ],
                ),
              ),
              // Nội dung tổng hợp cuộn
              Expanded(
                child: RefreshIndicator(
                  onRefresh: () => _ensureActiveScopeLoaded(forceRefresh: true),
                  color: p.primary,
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    // Thanh tab kính phủ lên body: chừa phần đáy bị che thật.
                    padding: EdgeInsets.fromLTRB(
                      16,
                      0,
                      16,
                      OmniFabLayer.listBottom(context, hasFab: false),
                    ),
                    children: [
                      if ((state.isLoading || state.syncing) && !anyLoaded)
                        _buildLoadingCard(p)
                      // Tải lỗi khi chưa có kỳ nào: báo lỗi + Thử lại, không
                      // hiện "0 đ" như số thật.
                      else if (state.errorMessage != null && !anyLoaded)
                        OmniErrorView(
                          error: state.errorMessage!,
                          onRetry: () => unawaited(
                            _ensureActiveScopeLoaded(forceRefresh: true),
                          ),
                        )
                      else ...[
                        if (ref.watch(financePeriodsProvider).valueOrNull
                            case final fp?
                            when fp.unclosedLots.isNotEmpty) ...[
                          OmniBanner(
                            key: const ValueKey(
                              'finance-unclosed-lots-warning',
                            ),
                            tone: OmniBannerTone.warning,
                            icon: LucideIcons.triangleAlert,
                            title:
                                'Chưa chốt giá vốn ${fp.unclosedLots.length} lô '
                                '(${fp.unclosedLots.take(3).map((l) => l.code).join(', ')}'
                                '${fp.unclosedLots.length > 3 ? ' +${fp.unclosedLots.length - 3}' : ''})',
                            message:
                                'Hoàn tất chốt giá vốn các lô đã về kho tại Nhập khẩu › Chi phí lô trước khi khoá kỳ.',
                          ),
                          const SizedBox(height: 10),
                        ],
                        // KHỐI 2: Thẻ Hero Tổng hợp Kỳ
                        _buildHeroSummaryCard(p, state, periodMonths),
                        const SizedBox(height: 10),
                        // KHỐI 3: Thẻ Diễn biến trong Kỳ
                        _buildTrendCard(p, state),
                        const SizedBox(height: 10),
                        // KHỐI 4: Thẻ Cơ cấu Chi phí (Theo nhóm | Nguồn tiền)
                        _buildBreakdownCard(p, state, periodMonths),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Cho extension ở file part gọi setState (thành viên @protected của State).
  void _setState(VoidCallback fn) => setState(fn);
}
