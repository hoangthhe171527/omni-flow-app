import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/nav/shell_bar_inset.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../team/team.dart';
import '../application/kho_moi_providers.dart';
import '../domain/inventory_format.dart';
import '../routes.dart';
import 'widgets/inventory_ui.dart';
import 'widgets/kho_moi_ui.dart';
import 'widgets/kho_note_sheet.dart';

/// Nhãn trạng thái phiếu điều chỉnh: Chờ duyệt (cảnh báo) · Từ chối (đỏ) ·
/// Đã ghi / Đã huỷ (xám) — chữ như web `kho.json` › adjust.
Widget khoAdjustStatusLabel(KhoAdjustDoc d) => OmniStatusLabel(
  key: ValueKey('kho-adjust-status-${d.id}'),
  label: d.status.label,
  tone: switch (d.status) {
    KhoAdjustStatus.pending => OmniTone.warning,
    KhoAdjustStatus.rejected => OmniTone.danger,
    _ => OmniTone.neutral,
  },
);

/// Kho › Thêm › **Điều chỉnh kho** (artifact `artifact-app-3ab`, duyệt
/// 03/12/2026; web `/kho/adjust`): phân đoạn Chờ duyệt / Tất cả, phiếu mới
/// nhất trước gom theo ngày phiếu; chạm phiếu mở chi tiết (Duyệt / Từ chối).
class KhoAdjustPage extends ConsumerStatefulWidget {
  const KhoAdjustPage({super.key});

  @override
  ConsumerState<KhoAdjustPage> createState() => _KhoAdjustPageState();
}

class _KhoAdjustPageState extends ConsumerState<KhoAdjustPage> {
  bool _pending = true;

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(khoMoiPermsProvider);
    final appBar = OmniAppBar(
      title: 'Điều chỉnh kho',
      showAccount: false,
      fallbackBack: () =>
          GoRouter.maybeOf(context)?.goNamed(InventoryRoutes.khoStock),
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
    final res = ref.watch(khoAdjustListProvider(_pending));
    final pendingCount = ref
        .watch(khoAdjustListProvider(true))
        .valueOrNull
        ?.length;
    final docs = res.valueOrNull;

    final List<Widget> body = switch (res) {
      AsyncValue(:final error?) when docs == null => [
        OmniErrorView(
          error: error,
          onRetry: () => ref.invalidate(khoAdjustListProvider(_pending)),
        ),
      ],
      _ when docs == null => [const InvSkeleton(count: 4, height: 64)],
      _ when docs.isEmpty => [
        OmniEmptyState(
          compact: true,
          icon: LucideIcons.circleCheck,
          title: _pending
              ? 'Không còn phiếu chờ duyệt'
              : 'Chưa có phiếu điều chỉnh',
          message: _pending ? 'Phiếu nhân viên đề xuất sẽ hiện ở đây.' : null,
        ),
      ],
      _ => _groups(context, docs),
    };

    return Scaffold(
      appBar: appBar,
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(khoAdjustListProvider(_pending).future),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            16,
            8,
            16,
            ShellBarInset.coveredBottom(context) + 24,
          ),
          children: [
            OmniSegmented(
              key: const ValueKey('kho-adjust-tabs'),
              labels: const ['Chờ duyệt', 'Tất cả'],
              counts: [
                if (pendingCount == null || pendingCount == 0)
                  null
                else
                  pendingCount,
                null,
              ],
              index: _pending ? 0 : 1,
              onChanged: (i) => setState(() => _pending = i == 0),
            ),
            for (final w in body) ...[
              const SizedBox(height: OmniGroupSection.gap),
              w,
            ],
          ],
        ),
      ),
    );
  }

  List<Widget> _groups(BuildContext context, List<KhoAdjustDoc> docs) {
    final router = GoRouter.maybeOf(context);
    final byDate = <String, List<KhoAdjustDoc>>{};
    for (final d in docs) {
      (byDate[d.date] ??= []).add(d);
    }
    return [
      for (final MapEntry(key: date, value: list) in byDate.entries)
        OmniGroupSection(
          key: ValueKey('kho-adjust-day-$date'),
          title: InventoryFormat.dmy(date),
          dividerIndent: 16,
          children: [
            for (final d in list)
              OmniMoneyRow(
                key: ValueKey('kho-adjust-${d.id}'),
                title: '${d.code} · ${d.reasonLabel}',
                amount: d.cost == null ? null : KhoUi.vnd(d.cost),
                subtitle: Text(_rowSubtitle(d)),
                // Tiền thu về không bị cắt: dòng phụ xuống 2 dòng.
                subtitleMaxLines: 2,
                status: khoAdjustStatusLabel(d),
                onTap: router == null
                    ? null
                    : () => router.pushNamed(
                        InventoryRoutes.khoAdjustDoc,
                        pathParameters: {'docId': d.id},
                      ),
              ),
          ],
        ),
    ];
  }
}

/// "YAMAHA U1H · 1 món · thu 6.000.000 ₫"; phiếu từ chối kèm lý do.
String _rowSubtitle(KhoAdjustDoc d) {
  final first = d.lines.isEmpty ? '' : d.lines.first.name;
  final more = d.lines.length > 1 ? ' +${d.lines.length - 1}' : '';
  return [
    if (first.isNotEmpty) '$first$more',
    '${InventoryFormat.number(d.pieces)} món',
    // Khoảng trắng không ngắt: số và "₫" không tách dòng.
    if (d.amount > 0) 'thu ${KhoUi.vnd(d.amount).replaceAll(' ', ' ')}',
    if (d.status == KhoAdjustStatus.rejected && (d.rejectReason ?? '') != '')
      '“${d.rejectReason}”',
  ].join(' · ');
}

/// Chi tiết một phiếu điều chỉnh: tổng giá vốn rời kho (có `kho.cost`), hàng,
/// thông tin phiếu. Phiếu Chờ duyệt + người duyệt được: khay đáy Từ chối
/// (viền) · Duyệt (đặc), cùng cỡ. Người khác chỉ xem.
class KhoAdjustDocPage extends ConsumerStatefulWidget {
  const KhoAdjustDocPage({super.key, required this.docId});

  final String docId;

  @override
  ConsumerState<KhoAdjustDocPage> createState() => _KhoAdjustDocPageState();
}

class _KhoAdjustDocPageState extends ConsumerState<KhoAdjustDocPage> {
  bool _busy = false;

  void _back() {
    final router = GoRouter.maybeOf(context);
    if (router != null && router.canPop()) {
      router.pop();
    } else {
      router?.goNamed(InventoryRoutes.khoAdjust);
    }
  }

  Future<void> _approve(KhoAdjustDoc d) async {
    if (_busy) return;
    final pieces = '${InventoryFormat.number(d.pieces)} món';
    final ok = await showOmniConfirm(
      context: context,
      title: 'Duyệt phiếu ${d.code} · ${d.reasonLabel}?',
      message: d.amount > 0
          ? '$pieces rời khỏi tồn kho, thu về ${KhoUi.vnd(d.amount)}.'
          : '$pieces rời khỏi tồn kho.',
      confirmLabel: 'Duyệt',
    );
    if (!ok || !mounted || _busy) return;
    setState(() => _busy = true);
    try {
      await ref.read(khoAdjustActionsProvider).approve(d.id);
      if (!mounted) return;
      InvUi.toast(context, 'Đã duyệt · ${d.code}');
      _back();
    } catch (e) {
      if (!mounted) return;
      InvUi.toast(context, InvUi.error(e));
      ref.invalidate(khoAdjustDocProvider(d.id));
      setState(() => _busy = false);
    }
  }

  Future<void> _reject(KhoAdjustDoc d) async {
    if (_busy) return;
    final done = await showKhoNoteSheet(
      context,
      title: 'Từ chối đề xuất',
      subtitle: [
        d.code,
        if (d.lines.isNotEmpty) d.lines.first.name,
      ].join(' · '),
      message: 'Hàng giữ nguyên trong tồn kho.',
      hint: 'Lý do từ chối (không bắt buộc)',
      confirmLabel: 'Từ chối ${d.code}',
      destructive: true,
      fieldKey: const ValueKey('kho-adjust-reject-reason'),
      confirmKey: const ValueKey('kho-adjust-reject-save'),
      onSubmit: (note) =>
          ref.read(khoAdjustActionsProvider).reject(d.id, reason: note),
    );
    if (done != true || !mounted) return;
    InvUi.toast(context, 'Đã từ chối · ${d.code}');
    _back();
  }

  @override
  Widget build(BuildContext context) {
    final res = ref.watch(khoAdjustDocProvider(widget.docId));
    final meta = ref.watch(khoMetaProvider).valueOrNull;
    final d = res.valueOrNull;
    final canDecide = d != null && d.pending && meta?.canApproveAdjust == true;

    final List<Widget> body = switch (res) {
      AsyncValue(:final error?) when d == null => [
        OmniErrorView(
          error: error,
          onRetry: () => ref.invalidate(khoAdjustDocProvider(widget.docId)),
        ),
      ],
      _ when d == null => [const InvSkeleton(count: 3, height: 64)],
      _ => _content(context, d),
    };

    final dock = canDecide
        ? OmniBottomDock(
            key: const ValueKey('kho-adjust-dock'),
            action: Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    key: const ValueKey('kho-adjust-reject'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: OmniColors.dangerTextOf(context),
                    ),
                    onPressed: _busy ? null : () => _reject(d),
                    child: const Text('Từ chối'),
                  ),
                ),
                const SizedBox(width: OmniSpacing.sm),
                Expanded(
                  child: FilledButton(
                    key: const ValueKey('kho-adjust-approve'),
                    onPressed: _busy ? null : () => _approve(d),
                    child: const Text('Duyệt'),
                  ),
                ),
              ],
            ),
          )
        : null;

    return Scaffold(
      appBar: OmniAppBar(
        title: d?.code ?? 'Phiếu điều chỉnh',
        subtitle: d == null
            ? null
            : '${d.status.label} · ${InventoryFormat.dmy(d.date)}',
        showAccount: false,
        fallbackBack: () =>
            GoRouter.maybeOf(context)?.goNamed(InventoryRoutes.khoAdjust),
      ),
      body: OmniDockLayer(
        dock: dock,
        body: RefreshIndicator(
          onRefresh: () =>
              ref.refresh(khoAdjustDocProvider(widget.docId).future),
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
              for (var i = 0; i < body.length; i++) ...[
                if (i > 0) const SizedBox(height: OmniGroupSection.gap),
                body[i],
              ],
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _content(BuildContext context, KhoAdjustDoc d) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final pieces = '${InventoryFormat.number(d.pieces)} món';
    final by = d.byId == null
        ? null
        : ref.watch(teamUserNameProvider(d.byId!)).valueOrNull;
    return [
      OmniTotalCard(
        key: const ValueKey('kho-adjust-hero'),
        label: d.cost == null ? 'Hàng rời kho' : 'Giá vốn rời kho',
        trailingLabel: d.cost == null ? null : pieces,
        amount: d.cost == null ? pieces : KhoUi.vnd(d.cost),
      ),
      OmniGroupSection(
        title: 'Hàng',
        dividerIndent: 16,
        children: [
          for (final l in d.lines)
            OmniMoneyRow(
              title: l.name.isEmpty ? '—' : l.name,
              amount: l.total == null ? null : KhoUi.vnd(l.total),
              subtitle: Text(
                [
                  if (l.serial.isNotEmpty) l.serial,
                  if (l.unitId == null) '${l.qty} chiếc',
                ].join(' · '),
              ),
            ),
        ],
      ),
      OmniGroupSection(
        title: 'Phiếu',
        dividerIndent: 16,
        children: [
          OmniGroupRow(title: 'Lý do', value: d.reasonLabel, chevron: false),
          if (by != null)
            OmniGroupRow(title: 'Người lập', value: by, chevron: false),
          OmniGroupRow(
            title: 'Ngày phiếu',
            value: InventoryFormat.dmy(d.date),
            chevron: false,
          ),
          if (d.amount > 0)
            OmniGroupRow(
              title: 'Thu về',
              value: KhoUi.vnd(d.amount),
              chevron: false,
            ),
          if ((d.note ?? '').trim() != '')
            OmniGroupRow(title: 'Ghi chú', subtitle: d.note, chevron: false),
          if (d.status == KhoAdjustStatus.rejected)
            OmniGroupRow(
              key: const ValueKey('kho-adjust-reject-row'),
              title: 'Lý do từ chối',
              subtitle: (d.rejectReason ?? '').trim() == ''
                  ? 'Không ghi lý do'
                  : d.rejectReason,
              chevron: false,
            ),
        ],
      ),
      if (d.pending)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: OmniSpacing.lg),
          child: Text(
            ref.watch(khoMetaProvider).valueOrNull?.canApproveAdjust == true
                ? 'Duyệt thì hàng rời tồn kho, ghi sổ ngày phiếu.'
                : 'Chờ quản trị duyệt. Hàng chỉ rời tồn kho khi được duyệt.',
            key: const ValueKey('kho-adjust-hint'),
            style: OmniType.caption.copyWith(color: muted),
          ),
        ),
    ];
  }
}
