import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/utils/fx_money.dart';
import '../../../core/nav/shell_tab_routes.dart';
import '../../../design/components/components.dart';
import '../application/nk_providers.dart';
import '../domain/nk_format.dart';
import '../domain/nk_reports.dart';
import '../routes.dart';
import 'widgets/nk_nav.dart';
import 'widgets/nk_hub.dart';

/// Phân tích nhà cung cấp (artifact nk-supplier-report, duyệt 07/12/2026;
/// web `supplier-report-page.tsx`, API `GET /nk/reports/suppliers?year=`,
/// `nk.read` + `kho.cost`). Chỉ đọc.
///
/// Lọc năm như web: Tất cả (mặc định) · năm nay · hai năm trước. Mỗi NCC: giá
/// nhập TB (¥, số chính), số lô, số cây, thời gian giao TB, giá vốn về kho
/// TB, cây lỗi (nhãn "Lỗi N%" đỏ khi ≥ 10%), cây thiếu, hàng mới, 3 model
/// nhập nhiều. Chạm NCC mở hồ sơ NCC (NK-4) NGAY dưới màn này (giữ tab).
class NkSupplierReportPage extends ConsumerStatefulWidget {
  const NkSupplierReportPage({super.key});

  @override
  ConsumerState<NkSupplierReportPage> createState() =>
      _NkSupplierReportPageState();
}

class _NkSupplierReportPageState extends ConsumerState<NkSupplierReportPage> {
  /// null = Tất cả.
  int? _year;

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(nkPermsProvider);
    final subPage = !ShellTabRoutes.reachable(
      context,
      NkHub.tabOr(context, ImportRoutes.supplierReport),
    );
    return Scaffold(
      appBar: OmniAppBar(
        title: NkHub.titleOr(context, 'Phân tích nhà cung cấp'),
        showAccount: !subPage,
        fallbackBack: subPage
            ? () => GoRouter.maybeOf(context)?.go(ImportRoutes.trackPath)
            : null,
      ),
      body: NkHub.wrap(
        context,
        OmniFabLayer(
          body: !perms.read
              ? const OmniEmptyState(
                  icon: LucideIcons.lock,
                  tone: OmniEmptyTone.neutral,
                  title: 'Chưa có quyền xem Nhập khẩu',
                  message: 'Quản trị cấp quyền ở Cài đặt › Vai trò.',
                )
              : !perms.cost
              ? const OmniEmptyState(
                  key: ValueKey('nk-sup-no-cost'),
                  icon: LucideIcons.lock,
                  tone: OmniEmptyTone.neutral,
                  title: 'Cần quyền xem giá vốn để xem số tiền.',
                )
              : _body(context),
        ),
      ),
    );
  }

  Widget _body(BuildContext context) {
    final years = nkSupplierYears(ref.watch(nkTodayProvider));
    final options = <int?>[null, ...years];
    final report = ref.watch(nkSupplierReportProvider(_year));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, OmniGroupSection.gap),
          child: OmniSegmented(
            key: const ValueKey('nk-sup-year'),
            labels: [for (final y in options) y == null ? 'Tất cả' : '$y'],
            index: options.indexOf(_year).clamp(0, options.length - 1),
            onChanged: (i) => setState(() => _year = options[i]),
          ),
        ),
        Expanded(
          child: OmniAsyncView<List<NkSupplierStat>>(
            value: report,
            onRetry: () => ref.invalidate(nkSupplierReportProvider(_year)),
            loading: const OmniSkeletonList(count: 4, height: 120),
            isEmpty: (rows) => rows.isEmpty,
            empty: OmniEmptyState(
              icon: LucideIcons.store,
              title: _year == null
                  ? 'Chưa có lô nào'
                  : 'Chưa có lô nào trong năm',
              message: 'Số liệu tính từ các lô đã về kho.',
            ),
            data: (rows) => _list(context, rows),
          ),
        ),
      ],
    );
  }

  Widget _list(BuildContext context, List<NkSupplierStat> rows) =>
      RefreshIndicator(
        onRefresh: () => ref.refresh(nkSupplierReportProvider(_year).future),
        child: ListView(
          key: const ValueKey('nk-sup-list'),
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            16,
            0,
            16,
            OmniFabLayer.listBottom(context, hasFab: false),
          ),
          children: [
            OmniGroupSection(
              key: const ValueKey('nk-sup-rows'),
              dividerIndent: 16,
              children: [
                for (final s in rows)
                  _SupplierRow(
                    // API gom theo NCC + ngoại tệ (Đợt 4): một NCC có thể có
                    // hai dòng — khoá thêm mã khi không phải JPY.
                    key: ValueKey(
                      FxMoney.isLegacy(s.currency)
                          ? 'nk-sup-${s.supplierId}'
                          : 'nk-sup-${s.supplierId}-${s.currency}',
                    ),
                    s: s,
                    onTap: s.supplierId.isEmpty
                        ? null
                        : () => nkPushSub<void>(context, s.supplierId),
                  ),
              ],
            ),
          ],
        ),
      );
}

/// Một NCC: giá nhập TB ¥ là số chính; các dòng phụ có nhãn đúng chữ web
/// (`import.json` `sup.col.*`).
class _SupplierRow extends StatelessWidget {
  const _SupplierRow({super.key, required this.s, this.onTap});

  final NkSupplierStat s;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final cost = s.avgCost == null ? '—' : NkFormat.vnd(s.avgCost!);
    final lines = <String>[
      [
        '${NkFormat.number(s.lots)} lô',
        '${NkFormat.number(s.units)} ${Vocab.unit}',
        if (s.leadDays case final d?) 'giao ${NkFormat.number(d)} ngày',
      ].join(' · '),
      'Giá vốn về kho TB $cost',
      '${Vocab.unitCap} lỗi ${nkSupBad(s)} · ${Vocab.unitCap} thiếu ${nkSupMissing(s)}',
      if (s.newsQty > 0) 'Hàng mới ${nkSupNews(s)}',
      for (final (i, m) in s.topModels.take(3).indexed)
        i == 0
            ? 'Model nhập nhiều: ${nkTopModelLine(m, s.currency)}'
            : nkTopModelLine(m, s.currency),
    ];
    final yen = s.avgYen == null ? '—' : NkFormat.fx(s.avgYen!, s.currency);
    return OmniMoneyRow(
      title: s.label,
      amount: yen,
      subtitle: Text(lines.join('\n')),
      subtitleMaxLines: lines.length + 2,
      status: s.badPct == null
          ? null
          : OmniStatusLabel(
              key: ValueKey(
                FxMoney.isLegacy(s.currency)
                    ? 'nk-sup-bad-${s.supplierId}'
                    : 'nk-sup-bad-${s.supplierId}-${s.currency}',
              ),
              label: 'Lỗi ${nkSupPct(s.badPct!)}',
              tone: s.badAlert ? OmniTone.danger : OmniTone.neutral,
            ),
      semanticsLabel: [
        s.label,
        'giá nhập TB $yen',
        ...lines,
        if (s.badAlert) '${Vocab.unit} lỗi từ 10% trở lên',
      ].join(', '),
      onTap: onTap,
    );
  }
}
