import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/nav/shell_tab_routes.dart';
import '../../../core/utils/fx_money.dart';
import '../../../design/components/components.dart';
import '../application/nk_providers.dart';
import '../domain/nk_format.dart';
import '../domain/nk_reports.dart';
import '../routes.dart';
import 'widgets/nk_nav.dart';
import 'widgets/nk_hub.dart';

/// Tỉ giá yên (artifact nk-fx · nk-fx-pays, duyệt 07/12/2026; đa ngành
/// da-nganh-ui C, 08/12/2026: hàng viên chọn ngoại tệ khi công ty có từ hai
/// mã, tiêu đề "Tỉ giá"; một mã giữ y như trước; web
/// `fx-page.tsx`, API `GET /nk/reports/fx` + `/nk/reports/fx/payments`,
/// `nk.read` + `kho.cost`). Chỉ đọc.
///
/// API có `nk.dot4`: khối tổng "Bình quân mọi lần trả" (số chính, gia quyền
/// Σ₫ / Σ¥ trên MỌI lần) · số lần trả · Lần trả gần nhất (ngày, lô) · chênh
/// tháng gần nhất so với tháng trước; phân đoạn "Theo tháng" | "Từng lần trả"
/// (≤ 200 lần gần nhất: ngày, lô — chạm mở Chi tiết lô dưới màn này —, ¥, ₫,
/// tỉ giá, nguồn tiền). API cũ: khối "Tỉ giá tháng gần nhất" · Tháng trước ·
/// Thay đổi như web, chỉ bảng theo tháng.
class NkFxPage extends ConsumerStatefulWidget {
  const NkFxPage({super.key});

  @override
  ConsumerState<NkFxPage> createState() => _NkFxPageState();
}

class _NkFxPageState extends ConsumerState<NkFxPage> {
  int _seg = 0;

  /// Ngoại tệ đang xem (`?currency=`); null = ngoại tệ của gói.
  String? _cur;

  /// Mã đã thấy trong các lần đọc (suy hàng viên khi API chưa trả
  /// `currencies`).
  final _seen = <String>{};

  /// Mã cho hàng viên (artifact da-nganh-ui C): chỉ hiện khi ≥ 2.
  List<String> _choices(NkFxView? v) {
    if (v != null) {
      _seen.addAll([
        for (final m in v.months) m.currency,
        if (v.pays case final p?) ...[
          p.currency,
          for (final x in p.payments) x.currency,
        ],
      ]);
    }
    return nkFxCurrencyChoices(v?.currencies, _seen);
  }

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(nkPermsProvider);
    final view = ref.watch(nkFxViewProvider(_cur));
    final subPage = !ShellTabRoutes.reachable(
      context,
      NkHub.tabOr(context, ImportRoutes.fx),
    );
    // Đa ngành Đợt 4: báo cáo một ngoại tệ (của gói ngành khi không chọn;
    // piano ¥ như cũ) — chữ theo mã API trả.
    final v0 = view.valueOrNull;
    final fxCur =
        v0?.months.firstOrNull?.currency ?? v0?.pays?.currency ?? _cur ?? 'JPY';
    final legacy = FxMoney.isLegacy(fxCur);
    final choices = _choices(v0);
    final many = choices.length >= 2;
    return Scaffold(
      appBar: OmniAppBar(
        title:
            NkHub.of(context)?.title ??
            (many
                ? 'Tỉ giá'
                : legacy
                ? 'Tỉ giá yên'
                : 'Tỉ giá $fxCur'),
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
                  key: ValueKey('nk-fx-no-cost'),
                  icon: LucideIcons.lock,
                  tone: OmniEmptyTone.neutral,
                  title: 'Cần quyền xem giá vốn để xem số tiền.',
                )
              : OmniAsyncView<NkFxView>(
                  value: view,
                  onRetry: () => ref.invalidate(nkFxViewProvider(_cur)),
                  loading: const OmniSkeletonList(count: 6, height: 72),
                  isEmpty: (v) => v.months.isEmpty && _choices(v).length < 2,
                  empty: legacy
                      ? const OmniEmptyState(
                          icon: LucideIcons.japaneseYen,
                          title: 'Chưa có lần trả tiền yên nào',
                          message:
                              'Tỉ giá lấy từ các khoản trả tiền hàng có cả số yên '
                              'và số đồng ở Chi phí nhập hàng.',
                        )
                      : OmniEmptyState(
                          icon: LucideIcons.banknote,
                          title: 'Chưa có lần trả tiền $fxCur nào',
                          message:
                              'Tỉ giá lấy từ các khoản trả tiền hàng có cả số '
                              '$fxCur và số đồng ở Chi phí nhập hàng.',
                        ),
                  data: (v) => _body(context, v, fxCur, choices),
                ),
        ),
      ),
    );
  }

  /// Hàng viên chọn ngoại tệ — không bao giờ cộng lẫn hai mã.
  Widget _pills(List<String> choices, String fxCur) => Padding(
    padding: const EdgeInsets.only(bottom: OmniGroupSection.gap),
    child: OmniPillFilter(
      key: const ValueKey('nk-fx-currency'),
      semanticsLabel: 'Ngoại tệ',
      padding: EdgeInsets.zero,
      items: [
        for (final c in choices)
          OmniPillFilterItem(c, key: ValueKey('nk-fx-currency-$c')),
      ],
      index: choices.indexOf(fxCur).clamp(0, choices.length - 1),
      onChanged: (i) => setState(() {
        _cur = choices[i];
        _seg = 0;
      }),
    ),
  );

  Widget _body(
    BuildContext context,
    NkFxView v,
    String fxCur,
    List<String> choices,
  ) {
    final pays = v.pays;
    final seg = pays == null ? 0 : _seg;
    final pills = choices.length >= 2 ? _pills(choices, fxCur) : null;
    if (v.months.isEmpty) {
      return ListView(
        key: const ValueKey('nk-fx-list'),
        padding: EdgeInsets.fromLTRB(
          16,
          4,
          16,
          OmniFabLayer.listBottom(context, hasFab: false),
        ),
        children: [
          ?pills,
          OmniEmptyState(
            compact: true,
            icon: FxMoney.isLegacy(fxCur)
                ? LucideIcons.japaneseYen
                : LucideIcons.banknote,
            title: FxMoney.isLegacy(fxCur)
                ? 'Chưa có lần trả tiền yên nào'
                : 'Chưa có lần trả tiền $fxCur nào',
          ),
        ],
      );
    }
    return RefreshIndicator(
      onRefresh: () => ref.refresh(nkFxViewProvider(_cur).future),
      child: ListView(
        key: const ValueKey('nk-fx-list'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          16,
          4,
          16,
          OmniFabLayer.listBottom(context, hasFab: false),
        ),
        children: [
          ?pills,
          if (pays != null) _hero(v.months, pays) else _heroMonths(v.months),
          const SizedBox(height: OmniGroupSection.gap),
          if (pays != null) ...[
            OmniSegmented(
              key: const ValueKey('nk-fx-seg'),
              labels: const ['Theo tháng', 'Từng lần trả'],
              counts: [null, pays.count],
              index: seg,
              onChanged: (i) => setState(() => _seg = i),
            ),
            const SizedBox(height: OmniGroupSection.gap),
          ],
          if (seg == 0)
            _months(v.months, titled: pays != null)
          else
            _payments(context, pays!, v.accounts),
        ],
      ),
    );
  }

  /// Khối tổng `nk.dot4` (artifact nk-fx): bình quân là số chính.
  Widget _hero(List<NkFxMonth> months, NkFxPayments p) {
    final cur = months.firstOrNull;
    final prev = months.elementAtOrNull(1);
    final last = p.last;
    final today = ref.watch(nkTodayProvider);
    return OmniTotalCard(
      key: const ValueKey('nk-fx-total'),
      label: 'Bình quân mọi lần trả',
      trailingLabel: '${NkFormat.number(p.count)} lần trả',
      amount: p.average == null ? '—' : nkRatePerYen(p.average!, p.currency),
      stats: [
        OmniTotalStat(
          key: const ValueKey('nk-fx-last'),
          value: last == null ? '—' : nkRatePerYen(last.rate, last.currency),
          label: last == null
              ? 'Lần trả gần nhất'
              : 'Lần trả gần nhất · ${nkPayDay(last.date, today)} · '
                    'lô ${last.lotCode}',
        ),
        if (cur?.change case final c?)
          OmniTotalStat(
            key: const ValueKey('nk-fx-change'),
            value: nkFxPct(c),
            label: prev == null
                ? 'So với tháng trước'
                : '${nkMonthLabel(cur!.month)} so với '
                      '${nkMonthLabel(prev.month)}',
            warning: c > 0,
          ),
      ],
    );
  }

  /// Khối tổng API cũ (web không `nk.dot4`): tháng gần nhất · tháng trước ·
  /// thay đổi.
  Widget _heroMonths(List<NkFxMonth> months) {
    final cur = months.first;
    final prev = months.elementAtOrNull(1);
    return OmniTotalCard(
      key: const ValueKey('nk-fx-total'),
      label: 'Tỉ giá tháng gần nhất',
      trailingLabel: nkMonthLabel(cur.month),
      amount: nkRatePerYen(cur.rate, cur.currency),
      stats: [
        OmniTotalStat(
          value:
              '${NkFormat.number(cur.count)} khoản · '
              '${NkFormat.fx(cur.jpy, cur.currency)}',
          label: nkMonthLabel(cur.month),
        ),
        if (prev != null)
          OmniTotalStat(
            value: nkRatePerYen(prev.rate, prev.currency),
            label: 'Tháng trước · ${nkMonthLabel(prev.month)}',
          ),
        if (prev != null && cur.change != null)
          OmniTotalStat(
            key: const ValueKey('nk-fx-change'),
            value: nkFxPct(cur.change!),
            label: 'Thay đổi',
            warning: cur.change! > 0,
          ),
      ],
    );
  }

  Widget _months(List<NkFxMonth> months, {required bool titled}) =>
      OmniGroupSection(
        key: const ValueKey('nk-fx-months'),
        title: titled ? 'Tỉ giá bình quân theo tháng' : null,
        dividerIndent: 16,
        children: [
          for (final m in months)
            OmniMoneyRow(
              key: ValueKey('nk-fx-month-${m.month}'),
              title: 'Tháng ${nkMonthLabel(m.month)}',
              amount: NkFormat.rate(m.rate),
              subtitle: Text(
                [
                  '${NkFormat.number(m.count)} lần',
                  NkFormat.fx(m.jpy, m.currency),
                  NkFormat.vnd(m.vnd),
                ].join(' · '),
              ),
              subtitleMaxLines: 2,
              status: m.change == null
                  ? null
                  : OmniStatusLabel(
                      label: nkFxPct(m.change!),
                      tone: m.change! > 0 ? OmniTone.warning : OmniTone.neutral,
                      icon: m.change! > 0
                          ? LucideIcons.trendingUp
                          : m.change! < 0
                          ? LucideIcons.trendingDown
                          : LucideIcons.minus,
                    ),
              semanticsLabel: [
                'Tháng ${nkMonthLabel(m.month)}',
                'tỉ giá bình quân ${nkRatePerYen(m.rate, m.currency)}',
                '${m.count} lần trả',
                if (m.change case final c?) 'so với tháng trước ${nkFxPct(c)}',
              ].join(', '),
            ),
        ],
      );

  Widget _payments(
    BuildContext context,
    NkFxPayments p,
    Map<String, String> accounts,
  ) {
    if (p.payments.isEmpty) {
      return FxMoney.isLegacy(p.currency)
          ? const OmniEmptyState(
              compact: true,
              icon: LucideIcons.japaneseYen,
              title: 'Chưa có lần trả tiền yên nào',
            )
          : OmniEmptyState(
              compact: true,
              icon: LucideIcons.banknote,
              title: 'Chưa có lần trả tiền ${p.currency} nào',
            );
    }
    final today = ref.watch(nkTodayProvider);
    return OmniGroupSection(
      key: const ValueKey('nk-fx-pays'),
      title: 'Từng lần trả',
      footer: 'Hiện tối đa $nkFxPaymentsLimit lần trả gần nhất',
      dividerIndent: 16,
      children: [
        for (final (i, x) in p.payments.indexed)
          OmniMoneyRow(
            key: ValueKey('nk-fx-pay-$i'),
            title: '${nkPayDay(x.date, today)} · ${x.lotCode}',
            amount: NkFormat.rate(x.rate),
            subtitle: Text(
              [
                NkFormat.fx(x.jpy, x.currency),
                NkFormat.vnd(x.vnd),
                ?accounts[x.accountId],
              ].join(' · '),
            ),
            subtitleMaxLines: 2,
            semanticsLabel: [
              NkFormat.date(x.date),
              'lô ${x.lotCode}',
              NkFormat.fx(x.jpy, x.currency),
              NkFormat.vnd(x.vnd),
              'tỉ giá ${nkRatePerYen(x.rate, x.currency)}',
              ?accounts[x.accountId],
            ].join(', '),
            onTap: x.lotId.isEmpty
                ? null
                : () => nkPushSub<void>(context, NkHub.sub(context, x.lotId)),
          ),
      ],
    );
  }
}
