import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/nav/shell_tab_routes.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../application/nk_providers.dart';
import '../domain/nk_format.dart';
import '../domain/nk_forwarders.dart';
import '../domain/nk_models.dart';
import '../routes.dart';
import 'forwarder_form_page.dart';
import 'widgets/nk_nav.dart';
import 'widgets/nk_hub.dart';

/// Đại lý hải quan (artifact nk-fwd, duyệt 07/12/2026; web
/// `forwarders-page.tsx` + `ForwarderTiles` + `ForwarderTable`): ô tìm (đại
/// lý, người liên hệ); thẻ tổng "Chi phí logistics năm N" (`kho.cost`) với
/// Đang dùng · Lô đang xử lý · Chưa gán đại lý (chạm để gán); phân đoạn Đang
/// dùng · Ngừng dùng; mỗi đại lý một dòng: tổng chi phí logistics, người
/// liên hệ, số lô, đang xử lý, báo giá mới nhất, TB một lô, "Còn nợ" bảng kê.
/// Chạm mở hồ sơ ngay dưới màn này (giữ tab). Nút + Thêm đại lý (`nk.write`).
class NkForwardersPage extends ConsumerStatefulWidget {
  const NkForwardersPage({super.key});

  @override
  ConsumerState<NkForwardersPage> createState() => _NkForwardersPageState();
}

class _NkForwardersPageState extends ConsumerState<NkForwardersPage> {
  String _q = '';
  bool _off = false;

  Future<void> _add() async {
    final saved = (await openNkForwarderForm(context))?.saved;
    if (saved != null && mounted) {
      await nkPushSub<void>(context, NkHub.sub(context, saved.id));
    }
  }

  /// "Lô chưa gán: chạm để gán" — chọn lô rồi mở Chi tiết lô (gán ở dòng
  /// Đại lý · cảng).
  Future<void> _unassigned(List<NkLot> lots) async {
    if (lots.isEmpty) return;
    final id = await showOmniSheet<String>(
      context: context,
      builder: (sheet) => OmniSheetBody(
        header: OmniSheetHeader(
          title: 'Lô đang về chưa gán đại lý',
          subtitle: '${lots.length} lô',
        ),
        children: [
          OmniGroupSection(
            dividerIndent: 14,
            children: [
              for (final l in lots)
                OmniGroupRow(
                  key: ValueKey('nk-fwd-loose-${l.id}'),
                  title: [l.code, ?l.supplierName].join(' · '),
                  subtitle: [
                    l.stageLabel,
                    if (l.eta != null) 'ETA ${NkFormat.dayMonth(l.eta!)}',
                  ].join(' · '),
                  onTap: () => Navigator.of(sheet).pop(l.id),
                ),
            ],
          ),
        ],
      ),
    );
    if (id != null && mounted) {
      await GoRouter.of(context).push('${ImportRoutes.trackPath}/$id');
    }
  }

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(nkPermsProvider);
    final page = ref.watch(nkFwdPageProvider);
    final subPage = !ShellTabRoutes.reachable(
      context,
      NkHub.tabOr(context, ImportRoutes.forwarders),
    );
    return Scaffold(
      appBar: OmniAppBar(
        title: NkHub.titleOr(context, 'Đại lý hải quan'),
        showAccount: !subPage,
        fallbackBack: subPage
            ? () => GoRouter.maybeOf(context)?.go(ImportRoutes.trackPath)
            : null,
        bottom: perms.read
            ? OmniSearchBottom(
                fieldKey: const ValueKey('nk-fwd-search'),
                hint: 'Tìm đại lý, người liên hệ',
                onChanged: (v) => setState(() => _q = v),
              )
            : null,
      ),
      body: NkHub.wrap(
        context,
        OmniFabLayer(
          fab: perms.write
              ? OmniLiquidFab(
                  key: const ValueKey('nk-fwd-add'),
                  tooltip: 'Thêm đại lý',
                  onPressed: (_) => _add(),
                )
              : null,
          body: !perms.read
              ? const OmniEmptyState(
                  icon: LucideIcons.lock,
                  tone: OmniEmptyTone.neutral,
                  title: 'Chưa có quyền xem Nhập khẩu',
                  message: 'Quản trị cấp quyền ở Cài đặt › Vai trò.',
                )
              : OmniAsyncView<NkFwdPage>(
                  value: page,
                  onRetry: () => ref.invalidate(nkFwdPageProvider),
                  loading: const OmniSkeletonList(count: 5, height: 72),
                  data: (p) => _list(context, perms, p),
                ),
        ),
      ),
    );
  }

  Widget _list(BuildContext context, NkPerms perms, NkFwdPage p) {
    final today = ref.watch(nkTodayProvider);
    final lots = ref.watch(nkLotsProvider).valueOrNull ?? const <NkLot>[];
    final loose = nkUnassignedLots(lots);
    final all = nkFwdSorted(p.rows);
    final using = all.where((f) => !f.off).toList();
    final stopped = all.where((f) => f.off).toList();
    final rows = nkFwdSearch(_off ? stopped : using, _q);
    final s = p.summary;
    final unassigned = lots.isEmpty ? s.unassignedLots : loose.length;
    final stats = [
      OmniTotalStat(
        key: const ValueKey('nk-fwd-using'),
        value: '${NkFormat.number(using.length)} đại lý',
        label: 'Đang dùng',
      ),
      OmniTotalStat(
        key: const ValueKey('nk-fwd-active'),
        value: '${NkFormat.number(s.activeLots)} lô',
        label: 'Lô đang xử lý',
      ),
      OmniTotalStat(
        key: const ValueKey('nk-fwd-loose'),
        value: '${NkFormat.number(unassigned)} lô',
        label: 'Chưa gán đại lý',
        warning: unassigned > 0,
        onTap: loose.isEmpty ? null : () => _unassigned(loose),
      ),
    ];
    final year = s.year ?? int.parse(today.substring(0, 4));
    return RefreshIndicator(
      onRefresh: () => ref.refresh(nkFwdPageProvider.future),
      child: ListView(
        key: const ValueKey('nk-fwd-list'),
        physics: const AlwaysScrollableScrollPhysics(),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: EdgeInsets.fromLTRB(
          16,
          4,
          16,
          OmniFabLayer.listBottom(context, hasFab: perms.write),
        ),
        children: [
          if (perms.cost && s.yearCostVnd != null)
            OmniTotalCard(
              key: const ValueKey('nk-fwd-total'),
              label: 'Chi phí logistics',
              trailingLabel: 'năm $year',
              amount: NkFormat.vnd(s.yearCostVnd!),
              stats: stats,
            )
          else
            OmniTotalCard(
              key: const ValueKey('nk-fwd-total'),
              label: 'Đại lý đang dùng',
              trailingLabel: stopped.isEmpty
                  ? null
                  : '${stopped.length} đơn vị ngừng dùng',
              amount: '${NkFormat.number(using.length)} đại lý',
              stats: stats.skip(1).toList(),
            ),
          const SizedBox(height: OmniGroupSection.gap),
          OmniSegmented(
            key: const ValueKey('nk-fwd-seg'),
            labels: const ['Đang dùng', 'Ngừng dùng'],
            counts: [using.length, stopped.length],
            index: _off ? 1 : 0,
            onChanged: (i) => setState(() => _off = i == 1),
          ),
          const SizedBox(height: OmniGroupSection.gap),
          if (rows.isNotEmpty)
            OmniGroupSection(
              key: const ValueKey('nk-fwd-rows'),
              dividerIndent: 16,
              children: [
                for (final f in rows)
                  _FwdRow(
                    key: ValueKey('nk-fwd-${f.id}'),
                    fwd: f,
                    today: today,
                    cost: perms.cost,
                    onTap: () =>
                        nkPushSub<void>(context, NkHub.sub(context, f.id)),
                  ),
              ],
            )
          else if (all.isEmpty)
            OmniEmptyState(
              compact: true,
              icon: LucideIcons.ship,
              title: 'Chưa có đại lý hải quan nào',
              message: perms.write
                  ? 'Bấm “Thêm đại lý” để lưu công ty làm thủ tục hải quan, '
                        'kéo container về kho.'
                  : 'Admin thêm đơn vị ở đây.',
              actionLabel: perms.write ? 'Thêm đại lý' : null,
              onAction: perms.write ? _add : null,
            )
          else if (_q.trim().isNotEmpty)
            OmniEmptyState.filtered(
              title: 'Không có đại lý khớp "${_q.trim()}"',
            )
          else
            OmniEmptyState(
              compact: true,
              icon: LucideIcons.ship,
              title: _off
                  ? 'Không có đại lý ngừng dùng'
                  : 'Không có đại lý đang dùng',
            ),
        ],
      ),
    );
  }
}

class _FwdRow extends StatelessWidget {
  const _FwdRow({
    super.key,
    required this.fwd,
    required this.today,
    required this.cost,
    required this.onTap,
  });

  final NkForwarder fwd;
  final String today;
  final bool cost;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final f = fwd;
    return OmniMoneyRow(
      title: f.name,
      amount: cost && f.costVnd != null ? NkFormat.vnd(f.costVnd!) : null,
      subtitle: Text(
        nkFwdLine(f, today, cost: cost),
        maxLines: 2,
        style: TextStyle(fontFeatures: OmniType.tabular),
      ),
      subtitleMaxLines: 2,
      status: f.off
          ? const OmniStatusLabel(label: 'Ngừng dùng')
          : cost && f.unpaid > 0
          ? const OmniStatusLabel(label: 'Còn nợ', tone: OmniTone.warning)
          : null,
      onTap: onTap,
    );
  }
}
