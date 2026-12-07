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
import '../application/kho_moi_providers.dart';
import '../domain/inventory_format.dart';
import '../domain/inventory_models.dart' show MoneyAccount;
import '../domain/kho_adjust_slip.dart';
import '../domain/kho_moi_models.dart';
import '../routes.dart';
import 'kho_adjust_new_page.dart';
import 'print/kho_adjust_print_page.dart';
import 'widgets/inventory_ui.dart';
import 'widgets/kho_catalog_ui.dart';
import 'widgets/kho_files_ui.dart';
import 'widgets/kho_moi_ui.dart';
import 'widgets/kho_note_sheet.dart';
import 'widgets/money_keypad_sheet.dart';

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
    final perms = ref.watch(khoMoiPermsProvider);
    // Mở từ ngăn ☰ của Kho (mục "Điều chỉnh kho" cùng nhóm Tồn kho) là màn
    // gốc trong khung ứng dụng như Chuyển kho / Kiểm kê: không ←. Mở từ màn
    // khác (khung tắt, lối phụ) thì ← về Tồn kho.
    final subPage = !ShellTabRoutes.reachable(
      context,
      InventoryRoutes.khoAdjust,
    );
    final appBar = OmniAppBar(
      title: 'Điều chỉnh kho',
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

/// Chi tiết một phiếu điều chỉnh (artifact kho-adjust-doc; web
/// `adjust-doc.tsx`).
///
/// - Khối đầu: Thu về (thanh lý) hoặc Giá vốn rời kho · số món · ngày ·
///   người lập.
/// - Phiếu: lý do, kho, người mua, tài khoản nhận, ghi chú, lý do từ chối /
///   yêu cầu huỷ. Hàng (giá vốn khi có `kho.cost`). Ảnh, biên bản thêm / xoá
///   tại chỗ (`kho.adjust`, mọi trạng thái trừ đã huỷ).
/// - Khay: Chờ duyệt + `kho.adjust.approve` → Từ chối · Duyệt; Chờ duyệt huỷ
///   + `kho.close` → Bác huỷ · Duyệt huỷ.
/// - ⋯ (phiếu Đã ghi): Sửa phiếu (`kho.adjust.approve`), Huỷ phiếu
///   (`kho.close`) / Yêu cầu huỷ; phiếu bị từ chối: Lập lại phiếu. In phiếu ở
///   nút máy in (Đã ghi).
/// - Tháng đã khoá sổ: Duyệt, Sửa, Huỷ, Duyệt huỷ khoá kèm câu của API.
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
    } else if (router != null) {
      router.goNamed(InventoryRoutes.khoAdjust);
    } else {
      Navigator.of(context).maybePop();
    }
  }

  /// Một lượt ghi có hỏi lại trước; xong báo [done] (null = ở lại phiếu).
  Future<void> _act(
    Future<void> Function() job,
    String done, {
    bool leave = true,
  }) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await job();
      if (!mounted) return;
      InvUi.toast(context, done);
      if (leave) {
        _back();
      } else {
        ref.invalidate(khoAdjustDocProvider(widget.docId));
        setState(() => _busy = false);
      }
    } catch (e) {
      if (!mounted) return;
      InvUi.toast(context, InvUi.error(e));
      ref.invalidate(khoAdjustDocProvider(widget.docId));
      setState(() => _busy = false);
    }
  }

  String _pieces(KhoAdjustDoc d) => '${InventoryFormat.number(d.pieces)} món';

  Future<void> _approve(KhoAdjustDoc d) async {
    if (_busy) return;
    final ok = await showOmniConfirm(
      context: context,
      title: 'Duyệt phiếu ${d.code} · ${d.reasonLabel}?',
      message: d.amount > 0
          ? '${_pieces(d)} rời khỏi tồn kho, thu về ${KhoUi.vnd(d.amount)}.'
          : '${_pieces(d)} rời khỏi tồn kho.',
      confirmLabel: 'Duyệt',
    );
    if (!ok || !mounted) return;
    await _act(
      () => ref.read(khoAdjustActionsProvider).approve(d.id),
      'Đã duyệt · ${d.code}',
    );
  }

  Future<void> _reject(KhoAdjustDoc d) async {
    if (_busy) return;
    final done = await showKhoNoteSheet(
      context,
      title: 'Từ chối đề xuất ${d.code}?',
      subtitle: [
        d.reasonLabel,
        if (d.lines.isNotEmpty) d.lines.first.name,
      ].join(' · '),
      message: 'Hàng giữ nguyên trong tồn kho.',
      hint: 'Lý do từ chối (không bắt buộc)',
      confirmLabel: 'Từ chối',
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

  Future<void> _cancel(KhoAdjustDoc d, bool close) async {
    if (_busy) return;
    final ok = await showOmniConfirm(
      context: context,
      title: 'Huỷ phiếu ${d.code}?',
      message: close
          ? '${_pieces(d)} quay lại tồn.'
          : '${_pieces(d)} quay lại tồn khi quản trị duyệt huỷ. Phiếu gửi yêu '
                'cầu huỷ, chờ duyệt.',
      confirmLabel: close ? 'Huỷ phiếu' : 'Gửi yêu cầu huỷ',
      cancelLabel: 'Giữ phiếu',
      destructive: true,
    );
    if (!ok || !mounted || _busy) return;
    setState(() => _busy = true);
    try {
      final requested = await ref.read(khoAdjustActionsProvider).cancel(d.id);
      if (!mounted) return;
      InvUi.toast(
        context,
        requested
            ? 'Đã gửi yêu cầu huỷ, chờ quản trị duyệt.'
            : 'Đã huỷ · ${d.code}',
      );
      ref.invalidate(khoAdjustDocProvider(widget.docId));
      setState(() => _busy = false);
    } catch (e) {
      if (!mounted) return;
      InvUi.toast(context, InvUi.error(e));
      setState(() => _busy = false);
    }
  }

  Future<void> _approveCancel(KhoAdjustDoc d) async {
    if (_busy) return;
    final ok = await showOmniConfirm(
      context: context,
      title: 'Duyệt huỷ phiếu ${d.code}?',
      message: '${_pieces(d)} quay lại tồn.',
      confirmLabel: 'Duyệt huỷ',
      destructive: true,
    );
    if (!ok || !mounted) return;
    await _act(
      () => ref.read(khoAdjustActionsProvider).approveCancel(d.id),
      'Đã huỷ · ${d.code}',
      leave: false,
    );
  }

  Future<void> _rejectCancel(KhoAdjustDoc d) async {
    if (_busy) return;
    final done = await showKhoNoteSheet(
      context,
      title: 'Bác yêu cầu huỷ phiếu ${d.code}?',
      message: 'Phiếu giữ nguyên Đã ghi, hàng vẫn rời tồn.',
      hint: 'Lý do (không bắt buộc)',
      confirmLabel: 'Bác huỷ',
      destructive: true,
      fieldKey: const ValueKey('kho-adjust-cancel-reject-reason'),
      confirmKey: const ValueKey('kho-adjust-cancel-reject-save'),
      onSubmit: (note) =>
          ref.read(khoAdjustActionsProvider).rejectCancel(d.id, reason: note),
    );
    if (done != true || !mounted) return;
    InvUi.toast(context, 'Đã bác yêu cầu huỷ · ${d.code}');
    ref.invalidate(khoAdjustDocProvider(widget.docId));
  }

  Future<void> _edit(KhoAdjustDoc d) async {
    if (_busy) return;
    final saved = await showOmniSheet<bool>(
      context: context,
      guardInput: true,
      builder: (_) => _EditSheet(doc: d),
    );
    if (saved == true && mounted) {
      InvUi.toast(context, 'Đã lưu phiếu ${d.code}.');
    }
  }

  /// Lập lại từ phiếu bị từ chối: API không sửa phiếu Từ chối (chỉ thêm /
  /// bớt tệp) — mở form mới chép lý do, hàng, người mua, tiền, ghi chú, tệp.
  Future<void> _redo(KhoAdjustDoc d) => openKhoAdjustNew(
    context,
    reason: d.reason,
    units: [
      for (final l in d.lines)
        if (l.unitId case final id?) (id: id, name: l.name, serial: l.serial),
    ],
    items: [
      for (final l in d.lines)
        if (l.itemId case final id?) (id: id, name: l.name, qty: l.qty),
    ],
    warehouseId: d.warehouseId,
    buyer: d.buyer,
    amount: d.amount.round(),
    note: d.note,
    files: d.files,
  );

  Future<void> _addFile(KhoAdjustDoc d) async {
    if (_busy) return;
    final source = await showKhoFileSource(context);
    if (source == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final f = await pickAndUploadKhoFile(context, ref, source);
      if (f == null || !mounted) return;
      await ref.read(khoDot4ActionsProvider).saveAdjustmentFiles(d.id, [
        ...d.files,
        f,
      ]);
      if (mounted) InvUi.toast(context, 'Đã thêm ${f.name}.');
    } catch (e) {
      if (mounted) InvUi.toast(context, InvUi.error(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Chạm tệp: người sửa được chọn Mở / Xoá (lối một chạm thay cho vuốt);
  /// người khác mở luôn.
  Future<void> _fileTap(KhoAdjustDoc d, KhoFile f, bool canFiles) async {
    if (!canFiles) return openKhoFile(context, f);
    final r = await showInvOptions<String>(
      context: context,
      title: f.name,
      options: const [('open', 'Mở tệp'), ('remove', 'Xoá tệp')],
    );
    if (!mounted) return;
    switch (r?.value) {
      case 'open':
        await openKhoFile(context, f);
      case 'remove':
        final ok = await showOmniConfirm(
          context: context,
          title: 'Xoá tệp “${f.name}”?',
          message: 'Tệp bị gỡ khỏi phiếu ${d.code}.',
          confirmLabel: 'Xoá tệp',
          destructive: true,
        );
        if (!ok || !mounted || _busy) return;
        setState(() => _busy = true);
        try {
          await ref.read(khoDot4ActionsProvider).saveAdjustmentFiles(d.id, [
            for (final x in d.files)
              if (x.id != f.id) x,
          ]);
          if (mounted) InvUi.toast(context, 'Đã xoá tệp.');
        } catch (e) {
          if (mounted) InvUi.toast(context, InvUi.error(e));
        } finally {
          if (mounted) setState(() => _busy = false);
        }
    }
  }

  /// In phiếu (Đợt 4 KH-33, như web `AdjustPrintDialog`): phiếu A4 dựng từ
  /// phiếu đang xem — tên loại, kho lấy từ `/kho/meta`.
  Future<void> _print(KhoAdjustDoc d, KhoMeta? meta) {
    final kinds = {for (final k in meta?.kinds ?? const <KhoKind>[]) k.id: k};
    String? warehouse;
    if (meta?.multiWarehouse == true) {
      for (final w in meta!.warehouses) {
        if (w.id == d.warehouseId) warehouse = w.name;
      }
    }
    return openKhoAdjustPrint(
      context,
      KhoAdjustSlip.of(
        d,
        company: ref.read(sessionProvider).tenant?.name ?? '',
        kindName: (id) => kinds[id]?.name ?? '',
        warehouse: warehouse,
      ),
    );
  }

  Future<void> _more(
    BuildContext btn,
    KhoAdjustDoc d, {
    required bool canEdit,
    required bool canCancel,
    required bool close,
    required bool canRedo,
  }) async {
    final box = btn.findRenderObject() as RenderBox?;
    if (box == null) return;
    final pick = await showOmniAnchoredMenu<String>(
      context: context,
      anchor: box.localToGlobal(Offset.zero) & box.size,
      menuKey: const ValueKey('kho-adjust-more-menu'),
      semanticsLabel: 'Thêm',
      builder: (menu) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (canEdit)
            OmniAnchoredMenuItem(
              key: const ValueKey('kho-adjust-edit'),
              icon: LucideIcons.pencil,
              label: 'Sửa phiếu',
              onTap: () => Navigator.of(menu).pop('edit'),
            ),
          if (canRedo)
            OmniAnchoredMenuItem(
              key: const ValueKey('kho-adjust-redo'),
              icon: LucideIcons.copy,
              label: 'Lập lại phiếu',
              onTap: () => Navigator.of(menu).pop('redo'),
            ),
          if (canCancel)
            OmniAnchoredMenuItem(
              key: const ValueKey('kho-adjust-cancel'),
              icon: LucideIcons.ban,
              label: close ? 'Huỷ phiếu' : 'Yêu cầu huỷ',
              destructive: true,
              divider: canEdit,
              onTap: () => Navigator.of(menu).pop('cancel'),
            ),
        ],
      ),
    );
    if (!mounted) return;
    switch (pick) {
      case 'edit':
        await _edit(d);
      case 'redo':
        await _redo(d);
      case 'cancel':
        await _cancel(d, close);
    }
  }

  @override
  Widget build(BuildContext context) {
    final res = ref.watch(khoAdjustDocProvider(widget.docId));
    final meta = ref.watch(khoMetaProvider).valueOrNull;
    final perms = ref.watch(khoMoiPermsProvider);
    final dot4 = ref.watch(khoDot4Provider);
    final d = res.valueOrNull;
    final locked = d != null && khoMonthLocked(d.date, meta?.lockedThrough);
    final approver = meta?.canApproveAdjust == true;
    final posted = d?.status == KhoAdjustStatus.posted;
    final canDecide = d != null && d.pending && approver;
    final canDecideCancel = d != null && d.cancelPending && perms.close;
    final canEdit = dot4 && posted && approver && !locked;
    final canCancel =
        posted && !(d?.cancelPending ?? false) && perms.adjust && !locked;
    final canRedo = d?.status == KhoAdjustStatus.rejected && perms.adjust;

    final List<Widget> body = switch (res) {
      AsyncValue(:final error?) when d == null => [
        OmniErrorView(
          error: error,
          onRetry: () => ref.invalidate(khoAdjustDocProvider(widget.docId)),
        ),
      ],
      _ when d == null => [const InvSkeleton(count: 3, height: 64)],
      _ => _content(context, d, locked: locked, canEdit: canEdit),
    };

    Widget duo({
      required Key noKey,
      required String no,
      required VoidCallback? onNo,
      required Key yesKey,
      required String yes,
      required VoidCallback? onYes,
    }) => Row(
      children: [
        Expanded(
          child: OutlinedButton(
            key: noKey,
            style: OutlinedButton.styleFrom(
              foregroundColor: OmniColors.dangerTextOf(context),
            ),
            onPressed: onNo,
            child: Text(no, maxLines: 1),
          ),
        ),
        const SizedBox(width: OmniSpacing.sm),
        Expanded(
          child: FilledButton(
            key: yesKey,
            onPressed: onYes,
            child: Text(yes, maxLines: 1),
          ),
        ),
      ],
    );

    final dock = canDecide
        ? OmniBottomDock(
            key: const ValueKey('kho-adjust-dock'),
            action: duo(
              noKey: const ValueKey('kho-adjust-reject'),
              no: 'Từ chối',
              onNo: _busy ? null : () => _reject(d),
              yesKey: const ValueKey('kho-adjust-approve'),
              yes: 'Duyệt',
              onYes: _busy || locked ? null : () => _approve(d),
            ),
          )
        : canDecideCancel
        ? OmniBottomDock(
            key: const ValueKey('kho-adjust-cancel-dock'),
            action: duo(
              noKey: const ValueKey('kho-adjust-cancel-reject'),
              no: 'Bác huỷ',
              onNo: _busy ? null : () => _rejectCancel(d),
              yesKey: const ValueKey('kho-adjust-cancel-approve'),
              yes: 'Duyệt huỷ',
              onYes: _busy || locked ? null : () => _approveCancel(d),
            ),
          )
        : null;

    final iconStyle = Theme.of(context).colorScheme.onSurface;
    return Scaffold(
      appBar: OmniAppBar(
        title: d?.code ?? 'Phiếu điều chỉnh',
        subtitle: d == null ? null : '${d.reasonLabel} · ${d.statusLabel}',
        showAccount: false,
        fallbackBack: _back,
        actions: [
          // In phiếu: phiếu Đã ghi, API có `kho.dot4` (như web).
          if (d != null && posted && dot4)
            IconButton(
              key: const ValueKey('kho-adjust-print'),
              tooltip: 'In phiếu',
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints.tightFor(width: 44, height: 44),
              onPressed: () => _print(d, meta),
              icon: Icon(
                LucideIcons.printer,
                size: OmniIconSize.md,
                color: iconStyle,
              ),
            ),
          if (d != null && (canEdit || canCancel || canRedo))
            Builder(
              builder: (btn) => IconButton(
                key: const ValueKey('kho-adjust-more'),
                tooltip: 'Thêm',
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(
                  width: 44,
                  height: 44,
                ),
                onPressed: _busy
                    ? null
                    : () => _more(
                        btn,
                        d,
                        canEdit: canEdit,
                        canCancel: canCancel,
                        close: perms.close,
                        canRedo: canRedo,
                      ),
                icon: Icon(
                  LucideIcons.ellipsis,
                  size: OmniIconSize.md,
                  color: iconStyle,
                ),
              ),
            ),
        ],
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

  List<Widget> _content(
    BuildContext context,
    KhoAdjustDoc d, {
    required bool locked,
    required bool canEdit,
  }) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final pieces = _pieces(d);
    final dot4 = ref.watch(khoDot4Provider);
    final meta = ref.watch(khoMetaProvider).valueOrNull;
    final canFiles =
        dot4 &&
        d.status != KhoAdjustStatus.cancelled &&
        meta?.canAdjust == true;
    final by =
        d.byName ??
        (d.byId == null
            ? null
            : ref.watch(teamUserNameProvider(d.byId!)).valueOrNull);
    final accounts =
        ref.watch(khoMoneyAccountsProvider).valueOrNull ??
        const <MoneyAccount>[];
    final account = accounts.where((a) => a.id == d.accountId).firstOrNull;
    final when = [
      KhoUi.dayMonth(d.date),
      if ((by ?? '').isNotEmpty) by!,
    ].join(' · ');
    final cost = d.cost;
    VoidCallback? edit() => canEdit && !_busy ? () => _edit(d) : null;
    return [
      if (d.liquidated && d.amount > 0)
        OmniTotalCard(
          key: const ValueKey('kho-adjust-hero'),
          label: 'Thu về',
          trailingLabel: pieces,
          amount: KhoUi.vnd(d.amount),
          stats: [
            if (cost != null)
              OmniTotalStat(value: KhoUi.vnd(cost), label: 'Giá vốn rời kho'),
            OmniTotalStat(value: when, label: 'Người lập'),
          ],
        )
      else
        OmniTotalCard(
          key: const ValueKey('kho-adjust-hero'),
          label: cost == null ? 'Hàng rời kho' : 'Giá vốn rời kho',
          trailingLabel: cost == null ? null : pieces,
          amount: cost == null ? pieces : KhoUi.vnd(cost),
          stats: [OmniTotalStat(value: when, label: 'Người lập')],
        ),
      if (locked && (d.pending || d.status == KhoAdjustStatus.posted))
        OmniBanner(
          key: const ValueKey('kho-adjust-locked'),
          tone: OmniBannerTone.warning,
          message: khoPeriodLockedText(meta!.lockedThrough!),
        ),
      if (d.cancelPending)
        OmniBanner(
          key: const ValueKey('kho-adjust-cancel-asked'),
          message: (d.cancelReason ?? '').trim().isEmpty
              ? 'Đang chờ quản trị duyệt huỷ phiếu này.'
              : 'Đang chờ quản trị duyệt huỷ: “${d.cancelReason}”.',
        ),
      OmniGroupSection(
        title: 'Phiếu',
        dividerIndent: 16,
        children: [
          OmniGroupRow(title: 'Lý do', value: d.reasonLabel, chevron: false),
          if (meta?.multiWarehouse == true &&
              meta?.warehouseName(d.warehouseId) != null)
            OmniGroupRow(
              title: 'Kho',
              value: meta!.warehouseName(d.warehouseId),
              chevron: false,
            ),
          OmniGroupRow(
            key: const ValueKey('kho-adjust-date'),
            title: 'Ngày phiếu',
            value: InventoryFormat.dmy(d.date),
            chevron: canEdit,
            onTap: edit(),
          ),
          if (dot4 && d.liquidated && ((d.buyer ?? '') != '' || canEdit))
            OmniGroupRow(
              key: const ValueKey('kho-adjust-buyer'),
              title: 'Người mua',
              value: d.buyer ?? 'Thêm',
              chevron: canEdit,
              onTap: edit(),
            ),
          if (d.amount > 0 || (canEdit && d.liquidated))
            OmniGroupRow(
              key: const ValueKey('kho-adjust-amount'),
              title: 'Thu về',
              value: KhoUi.vnd(d.amount),
              chevron: canEdit && d.liquidated,
              onTap: d.liquidated ? edit() : null,
            ),
          if (d.accountId != null)
            OmniGroupRow(
              key: const ValueKey('kho-adjust-account'),
              title: 'Tài khoản nhận',
              value: account?.name ?? '—',
              chevron: false,
            ),
          if ((d.note ?? '').trim() != '' || canEdit)
            OmniGroupRow(
              key: const ValueKey('kho-adjust-note'),
              title: 'Ghi chú',
              subtitle: (d.note ?? '').trim() == '' ? null : d.note,
              value: (d.note ?? '').trim() == '' ? 'Thêm' : null,
              chevron: canEdit,
              onTap: edit(),
            ),
          if (d.status == KhoAdjustStatus.rejected)
            OmniGroupRow(
              key: const ValueKey('kho-adjust-reject-row'),
              title: 'Lý do từ chối',
              subtitle: (d.rejectReason ?? '').trim() == ''
                  ? 'Không ghi lý do'
                  : d.rejectReason,
              chevron: false,
            ),
          if (d.cancelRejected && !d.cancelPending)
            OmniGroupRow(
              key: const ValueKey('kho-adjust-cancel-rejected'),
              title: 'Yêu cầu huỷ bị bác',
              subtitle: (d.cancelRejectReason ?? '').trim() == ''
                  ? 'Không ghi lý do'
                  : d.cancelRejectReason,
              chevron: false,
            ),
        ],
      ),
      OmniGroupSection(
        title: 'Hàng',
        dividerIndent: 16,
        children: [
          for (final l in d.lines)
            OmniMoneyRow(
              title: l.unitId == null && l.qty > 1
                  ? '${l.name} × ${l.qty}'
                  : (l.name.isEmpty ? '—' : l.name),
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
      if (dot4 && (d.files.isNotEmpty || canFiles))
        OmniGroupSection(
          key: const ValueKey('kho-adjust-files'),
          title: 'Ảnh, biên bản · ${d.files.length}',
          trailingTitle: canFiles
              ? KhoGroupAction(
                  key: const ValueKey('kho-adjust-file-add'),
                  label: '+ Thêm ảnh',
                  onPressed: _busy || d.files.length >= 20
                      ? null
                      : () => _addFile(d),
                )
              : null,
          children: [
            for (final f in d.files)
              KhoFileRow(
                key: ValueKey('kho-adjust-file-${f.id}'),
                file: f,
                onTap: () => _fileTap(d, f, canFiles),
              ),
            if (d.files.isEmpty) const InvMutedRow('Chưa có tệp'),
          ],
        ),
      if (d.pending)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: OmniSpacing.lg),
          child: Text(
            meta?.canApproveAdjust == true
                ? 'Duyệt thì hàng rời tồn kho, ghi sổ ngày phiếu.'
                : 'Chờ quản trị duyệt. Hàng chỉ rời tồn kho khi được duyệt.',
            key: const ValueKey('kho-adjust-hint'),
            style: OmniType.caption.copyWith(color: muted),
          ),
        ),
    ];
  }
}

/// Sheet "Sửa phiếu điều chỉnh" (artifact kho-adjust-edit; web `EditDialog`;
/// `PUT /kho/adjustments/{id}`, `kho.adjust.approve`, chỉ phiếu Đã ghi): Ngày ·
/// Người mua · Thu về · Tài khoản nhận (thanh lý) · Ghi chú. Chỉ gửi ô đổi;
/// tháng khoá sổ chặn như API; 422 dưới đúng ô.
class _EditSheet extends ConsumerStatefulWidget {
  const _EditSheet({required this.doc});

  final KhoAdjustDoc doc;

  @override
  ConsumerState<_EditSheet> createState() => _EditSheetState();
}

class _EditSheetState extends ConsumerState<_EditSheet> {
  late final _buyer = TextEditingController(text: widget.doc.buyer ?? '');
  late final _note = TextEditingController(text: widget.doc.note ?? '');
  late String _date = widget.doc.date;
  late int _amount = widget.doc.amount.round();
  late String? _accountId = widget.doc.accountId;
  List<MoneyAccount> _accounts = const [];
  bool _busy = false;
  Map<String, String> _errors = const {};

  @override
  void initState() {
    super.initState();
    khoMoneyAccounts(ref).then((list) {
      if (!mounted) return;
      setState(() {
        _accounts = list;
        if (_accountId == null && list.length == 1) _accountId = list.single.id;
      });
    });
  }

  @override
  void dispose() {
    _buyer.dispose();
    _note.dispose();
    super.dispose();
  }

  Map<String, Object?> get _changes {
    final d = widget.doc;
    final buyer = _buyer.text.trim();
    final note = _note.text.trim();
    return {
      if (_date != d.date) 'date': _date,
      if (d.liquidated && buyer != (d.buyer ?? ''))
        'buyer': buyer.isEmpty ? null : buyer,
      if (d.liquidated && _amount != d.amount.round()) 'amount': _amount,
      if (d.liquidated &&
          _amount > 0 &&
          _accountId != d.accountId &&
          _accountId != null)
        'account_id': _accountId,
      if (note != (d.note ?? '').trim()) 'note': note.isEmpty ? null : note,
    };
  }

  Future<void> _pickDate() async {
    final t = DateTime.tryParse(ref.read(khoTodayProvider)) ?? DateTime.now();
    final today = DateTime(t.year, t.month, t.day);
    final was = DateTime.tryParse(_date) ?? today;
    final picked = await pickOmniDate(
      context: context,
      initialDate: was.isAfter(today) ? today : was,
      firstDate: DateTime(today.year - 2, today.month, today.day),
      lastDate: today,
      helpText: 'Ngày phiếu',
    );
    if (picked == null || !mounted) return;
    setState(() {
      _date = InventoryFormat.isoDay(picked);
      _errors = {..._errors}..remove('date');
    });
  }

  Future<void> _pickAmount() async {
    final v = await showMoneyKeypad(
      context: context,
      title: 'Thu về',
      subtitle: widget.doc.code,
      initial: _amount,
    );
    if (v == null || !mounted) return;
    setState(() {
      _amount = v;
      _errors = {..._errors}..remove('amount');
    });
  }

  Future<void> _pickAccount() async {
    if (_accounts.isEmpty) return;
    final r = await showInvOptions<String>(
      context: context,
      title: 'Tài khoản nhận',
      selected: _accountId,
      options: [for (final a in _accounts) (a.id, a.name)],
    );
    if (r?.value == null || !mounted) return;
    setState(() {
      _accountId = r!.value;
      _errors = {..._errors}..remove('account_id');
    });
  }

  Future<void> _save() async {
    final changes = _changes;
    if (changes.isEmpty) {
      Navigator.of(context).pop(false);
      return;
    }
    setState(() {
      _busy = true;
      _errors = const {};
    });
    try {
      await ref
          .read(khoDot4ActionsProvider)
          .updateAdjustment(widget.doc.id, changes);
      ref.invalidate(khoAdjustDocProvider(widget.doc.id));
      if (mounted) Navigator.of(context).pop(true);
    } on ValidationException catch (e) {
      if (!mounted) return;
      final f = khoFieldErrors(e);
      setState(() {
        _busy = false;
        _errors = f.isEmpty ? {'_': e.message} : f;
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _errors = {'_': InvUi.error(e)};
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.doc;
    final meta = ref.watch(khoMetaProvider).valueOrNull;
    final locked = meta?.lockedThrough;
    final lockedError = khoMonthLocked(_date, locked)
        ? khoPeriodLockedText(locked!)
        : null;
    final needAccount = d.liquidated && _amount > 0 && _accounts.isNotEmpty;
    final account = _accounts.where((a) => a.id == _accountId).firstOrNull;
    final known = {'date', 'buyer', 'amount', 'account_id', 'note'};
    final other = [
      for (final e in _errors.entries)
        if (!known.contains(e.key)) e.value,
    ].firstOrNull;
    return OmniSheetBody(
      header: OmniSheetHeader(
        title: 'Sửa phiếu điều chỉnh',
        subtitle: '${d.code} · ${d.reasonLabel} · ${d.statusLabel}',
      ),
      footer: FilledButton(
        key: const ValueKey('kho-adjust-edit-save'),
        onPressed:
            _busy || lockedError != null || (needAccount && _accountId == null)
            ? null
            : _save,
        child: Text(_busy ? 'Đang lưu…' : 'Lưu', maxLines: 1),
      ),
      children: [
        if (other != null)
          OmniBanner(
            key: const ValueKey('kho-adjust-edit-error'),
            tone: OmniBannerTone.danger,
            message: other,
          ),
        OmniGroupSection(
          dividerIndent: 14,
          footer: 'Muốn đổi hàng trên phiếu thì huỷ phiếu rồi lập lại.',
          children: [
            OmniGroupRow(
              key: const ValueKey('kho-adjust-edit-date'),
              title: 'Ngày',
              value: InventoryFormat.dmy(_date),
              error: lockedError ?? _errors['date'],
              onTap: _busy ? null : _pickDate,
            ),
            if (d.liquidated)
              KhoTextField(
                label: 'Người mua',
                controller: _buyer,
                fieldKey: const ValueKey('kho-adjust-buyer-input'),
                placeholder: 'Không bắt buộc',
                error: _errors['buyer'],
                maxLength: 160,
                enabled: !_busy,
              ),
            if (d.liquidated)
              OmniGroupRow(
                key: const ValueKey('kho-adjust-edit-amount'),
                title: 'Thu về',
                value: KhoUi.vnd(_amount),
                error: _errors['amount'],
                onTap: _busy ? null : _pickAmount,
              ),
            if (needAccount)
              OmniGroupRow(
                key: const ValueKey('kho-adjust-edit-account'),
                title: 'Tài khoản nhận',
                value: account?.name ?? 'Chọn tài khoản',
                error: _errors['account_id'],
                onTap: _busy ? null : _pickAccount,
              ),
            KhoTextField(
              label: 'Ghi chú',
              controller: _note,
              fieldKey: const ValueKey('kho-adjust-note-input'),
              placeholder: 'Không bắt buộc',
              error: _errors['note'],
              maxLength: 2000,
              maxLines: 3,
              enabled: !_busy,
            ),
          ],
        ),
      ],
    );
  }
}
