import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/error/app_exception.dart';
import '../../../core/nav/shell_bar_inset.dart';
import '../../../core/nav/shell_tab_routes.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../../security/session/session_controller.dart';
import '../../team/team.dart';
import '../application/kho_providers.dart';
import '../domain/inventory_format.dart';
import '../domain/inventory_models.dart' show MoneyAccount;
import '../domain/kho_adjust_slip.dart';
import '../domain/kho_models.dart';
import '../routes.dart';
import 'kho_adjust_new_page.dart';
import 'print/kho_adjust_print_page.dart';
import 'widgets/inventory_ui.dart';
import 'widgets/kho_catalog_ui.dart';
import 'widgets/kho_files_ui.dart';
import 'widgets/kho_ui.dart';
import 'widgets/kho_note_sheet.dart';
import 'widgets/kho_void_ui.dart';
import 'widgets/money_keypad_sheet.dart';

part 'kho_adjust_doc_actions.dart';
part 'kho_adjust_doc_page.dart';
part 'kho_adjust_edit_sheet.dart';

/// Nhãn trạng thái phiếu điều chỉnh: Chờ duyệt / Chờ duyệt huỷ (cảnh báo) ·
/// Từ chối (đỏ) · Đã ghi / Đã huỷ (xám) — chữ như web `kho.json` › adjust.
Widget khoAdjustStatusLabel(KhoAdjustDoc d) => OmniStatusLabel(
  key: ValueKey('kho-adjust-status-${d.id}'),
  label: d.statusLabel,
  tone: d.cancelPending
      ? OmniTone.warning
      : switch (d.status) {
          KhoAdjustStatus.pending => OmniTone.warning,
          KhoAdjustStatus.rejected => OmniTone.danger,
          _ => OmniTone.neutral,
        },
);

/// Phân đoạn của danh sách Điều chỉnh.
enum _Tab { pending, cancelAsked, all }

/// Kho › Tồn kho › **Điều chỉnh kho** (KHO-5, artifact kho-adjust; web
/// `adjust-page.tsx`).
///
/// - Khối tổng: Vốn rời kho (`kho.cost`) · N món đã ghi · số món theo lý do
///   (`GET /kho/docs/summary?type=DC&status=posted`).
/// - Viên "Lý do" (lọc ở máy chủ, `reason`) rồi Chờ duyệt · Chờ duyệt huỷ ·
///   Tất cả. "Chờ duyệt huỷ" = phiếu đã ghi có yêu cầu huỷ (API không có
///   trạng thái riêng — lọc trên trang phiếu đã ghi).
/// - Dòng "DC-0031 · Thanh lý" · thu về / số món · hàng · người lập · ngày.
/// - Khay "Lập phiếu điều chỉnh" (người duyệt được) / "Đề xuất điều chỉnh".
class KhoAdjustPage extends ConsumerStatefulWidget {
  const KhoAdjustPage({super.key});

  @override
  ConsumerState<KhoAdjustPage> createState() => _KhoAdjustPageState();
}

class _KhoAdjustPageState extends ConsumerState<KhoAdjustPage> {
  _Tab _tab = _Tab.pending;
  String? _reason;

  KhoAdjustQuery get _query => switch (_tab) {
    _Tab.pending => (status: 'pending', reason: _reason),
    _Tab.cancelAsked => (status: 'posted', reason: _reason),
    _Tab.all => (status: null, reason: _reason),
  };

  Future<void> _pickReason() async {
    final r = await showInvOptions<String>(
      context: context,
      title: 'Lý do',
      allLabel: 'Tất cả lý do',
      options: khoAdjustReasons,
      selected: _reason,
    );
    if (r != null && mounted) setState(() => _reason = r.value);
  }

  void _refresh() {
    ref.invalidate(khoAdjustListProvider);
    ref.invalidate(khoAdjustSummaryProvider);
  }

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(khoPermsProvider);
    // Mở từ ngăn ☰ của Kho (mục "Điều chỉnh kho" cùng nhóm Tồn kho) là màn
    // gốc trong khung ứng dụng như Chuyển kho / Kiểm kê: không ←. Mở từ màn
    // khác (khung tắt, lối phụ) thì ← về Tồn kho.
    final subPage = !ShellTabRoutes.reachable(
      context,
      InventoryRoutes.khoAdjust,
    );
    final appBar = OmniAppBar(
      title: 'Điều chỉnh kho',
      tabs: subPage
          ? null
          : OmniPageTabs.of(context, InventoryRoutes.khoAdjust),
      showAccount: !subPage,
      fallbackBack: subPage
          ? () => GoRouter.maybeOf(context)?.goNamed(InventoryRoutes.khoStock)
          : null,
    );
    if (!perms.read) {
      return Scaffold(
        appBar: appBar,
        body: const OmniEmptyState(
          icon: LucideIcons.lock,
          title: 'Chưa có quyền xem Kho',
          message: 'Quản trị cấp quyền ở Cài đặt › Vai trò.',
        ),
      );
    }
    final meta = ref.watch(khoMetaProvider).valueOrNull ?? const KhoMeta();
    final res = ref.watch(khoAdjustListProvider(_query));
    final pendingTotal = ref
        .watch(khoAdjustListProvider((status: 'pending', reason: _reason)))
        .valueOrNull
        ?.total;
    final asked = ref
        .watch(khoAdjustListProvider((status: 'posted', reason: _reason)))
        .valueOrNull
        ?.items
        .where((d) => d.cancelPending)
        .length;
    final summary = ref.watch(khoAdjustSummaryProvider(_reason)).valueOrNull;
    final page = res.valueOrNull;
    final docs = page == null
        ? null
        : _tab == _Tab.cancelAsked
        ? [
            for (final d in page.items)
              if (d.cancelPending) d,
          ]
        : page.items;

    final List<Widget> body = switch (res) {
      AsyncValue(:final error?) when docs == null => [
        OmniErrorView(error: error, onRetry: _refresh),
      ],
      _ when docs == null => [const InvSkeleton(count: 4, height: 64)],
      _ when docs.isEmpty => [
        OmniEmptyState(
          key: const ValueKey('kho-adjust-empty'),
          compact: true,
          icon: LucideIcons.circleCheck,
          tone: OmniEmptyTone.neutral,
          title: switch (_tab) {
            _Tab.pending => 'Không còn phiếu chờ duyệt',
            _Tab.cancelAsked => 'Không có yêu cầu huỷ nào',
            _Tab.all => 'Chưa có phiếu điều chỉnh',
          },
          message: _tab == _Tab.pending
              ? 'Phiếu nhân viên đề xuất sẽ hiện ở đây.'
              : null,
        ),
      ],
      _ => [
        OmniGroupSection(
          key: const ValueKey('kho-adjust-docs'),
          dividerIndent: 16,
          children: [
            for (final d in docs)
              KhoAdjustRow(
                key: ValueKey('kho-adjust-${d.id}'),
                doc: d,
                onTap: () => khoPushSub<void>(context, d.id),
              ),
          ],
        ),
        if (page != null && page.total > page.items.length)
          Text(
            'Hiện ${page.items.length}/${page.total} phiếu mới nhất.',
            style: OmniType.caption.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
      ],
    };

    final propose = meta.adjustNeedsApproval;
    final dock = perms.adjust
        ? OmniBottomDock(
            key: const ValueKey('kho-adjust-list-dock'),
            action: FilledButton(
              key: const ValueKey('kho-adjust-add'),
              onPressed: () => openKhoAdjustNew(context),
              child: Text(
                propose ? 'Đề xuất điều chỉnh' : 'Lập phiếu điều chỉnh',
                maxLines: 1,
              ),
            ),
          )
        : null;

    return Scaffold(
      appBar: appBar,
      body: OmniDockLayer(
        dock: dock,
        body: RefreshIndicator(
          onRefresh: () async => _refresh(),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(
              16,
              8,
              16,
              dock == null
                  ? ShellBarInset.coveredBottom(context) + 24
                  : OmniDockLayer.listBottom(context),
            ),
            children: [
              if (summary != null) _hero(summary, perms.cost),
              if (summary != null) const SizedBox(height: OmniGroupSection.gap),
              OmniPillFilter(
                key: const ValueKey('kho-adjust-tabs'),
                padding: EdgeInsets.zero,
                leading: OmniFilterLeadPill(
                  key: const ValueKey('kho-adjust-reason'),
                  label: 'Lý do',
                  count: _reason == null ? 0 : 1,
                  onTap: _pickReason,
                ),
                items: [
                  OmniPillFilterItem('Chờ duyệt', count: pendingTotal),
                  OmniPillFilterItem('Chờ duyệt huỷ', count: asked),
                  const OmniPillFilterItem('Tất cả'),
                ],
                index: _tab.index,
                onChanged: (i) => setState(() => _tab = _Tab.values[i]),
              ),
              if (_reason case final r?)
                OmniActiveFilterRow(
                  padding: EdgeInsets.zero,
                  filters: [
                    (
                      label: khoAdjustReasonLabel(r),
                      key: const ValueKey('kho-adjust-active-reason'),
                      onRemove: () => setState(() => _reason = null),
                    ),
                  ],
                ),
              for (final w in body) ...[
                const SizedBox(height: OmniGroupSection.gap),
                w,
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// Khối tổng theo lý do (phiếu đã ghi, mọi phiếu khớp lọc — web
  /// `adjust-page.tsx:182-234`).
  Widget _hero(KhoAdjustSummary s, bool cost) {
    final pieces = '${InventoryFormat.number(s.pieces)} món đã ghi';
    final money = cost ? s.cost : null;
    return OmniTotalCard(
      key: const ValueKey('kho-adjust-hero'),
      label: money == null ? 'Món đã ghi' : 'Vốn rời kho',
      trailingLabel: money == null ? null : pieces,
      amount: money == null ? pieces : KhoUi.vnd(money),
      stats: [
        for (final (key, label) in khoAdjustReasons)
          if (_reason == null || _reason == key)
            OmniTotalStat(
              key: ValueKey('kho-adjust-kpi-$key'),
              value: InventoryFormat.number(s.piecesOf(key)),
              label: label,
            ),
      ],
    );
  }
}

/// Một phiếu điều chỉnh: "DC-0031 · Thanh lý" · "+4.500.000đ" (thanh lý có
/// thu) hoặc "N món" · hàng · người lập · ngày (phiếu từ chối kèm lý do).
class KhoAdjustRow extends StatelessWidget {
  const KhoAdjustRow({super.key, required this.doc, this.onTap});

  final KhoAdjustDoc doc;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final d = doc;
    final first = d.lines.isEmpty ? '' : d.lines.first.name;
    final more = d.lines.length > 1 ? ' +${d.lines.length - 1}' : '';
    final rejected = d.status == KhoAdjustStatus.rejected;
    return OmniMoneyRow(
      title: '${d.code} · ${d.reasonLabel}',
      amount: d.liquidated && d.amount > 0
          ? '+${KhoUi.vnd(d.amount)}'
          : '${InventoryFormat.number(d.pieces)} món',
      amountColor: d.liquidated && d.amount > 0
          ? OmniColors.successTextOf(context)
          : null,
      struck: d.status == KhoAdjustStatus.cancelled,
      subtitle: Text(
        [
          if (rejected)
            (d.rejectReason ?? '').trim().isEmpty
                ? 'Không ghi lý do'
                : '“${d.rejectReason}”'
          else if (first.isNotEmpty)
            '$first$more',
          if (!rejected && (d.byName ?? '').isNotEmpty) d.byName!,
          KhoUi.dayMonth(d.date),
        ].join(' · '),
        maxLines: 2,
      ),
      subtitleMaxLines: 2,
      status: khoAdjustStatusLabel(d),
      onTap: onTap,
    );
  }
}
