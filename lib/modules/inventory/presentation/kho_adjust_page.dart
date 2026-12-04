import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/nav/shell_bar_inset.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../../security/session/session_controller.dart';
import '../../team/team.dart';
import '../application/kho_moi_providers.dart';
import '../domain/inventory_format.dart';
import '../domain/kho_adjust_slip.dart';
import '../domain/kho_moi_models.dart';
import '../routes.dart';
import 'print/kho_adjust_print_page.dart';
import 'widgets/inventory_ui.dart';
import 'widgets/kho_files_ui.dart';
import 'widgets/kho_moi_ui.dart';
import 'widgets/kho_note_sheet.dart';
import 'widgets/money_keypad_sheet.dart';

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
            OmniPillFilter(
              key: const ValueKey('kho-adjust-tabs'),
              padding: EdgeInsets.zero,
              items: [
                OmniPillFilterItem('Chờ duyệt', count: pendingCount),
                const OmniPillFilterItem('Tất cả'),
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

  // ---------------- Đợt 4 (KH-33): sửa phiếu Đã ghi, tệp ----------------

  /// Một lượt `PUT /kho/adjustments/{id}`; 422 (kỳ khoá sổ, có tiền thiếu
  /// tài khoản…) hiện câu của server.
  Future<void> _update(
    KhoAdjustDoc d,
    Map<String, Object?> changes,
    String done,
  ) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await ref.read(khoDot4ActionsProvider).updateAdjustment(d.id, changes);
      ref.invalidate(khoAdjustDocProvider(d.id));
      if (mounted) InvUi.toast(context, done);
    } catch (e) {
      if (mounted) InvUi.toast(context, InvUi.error(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _editDate(KhoAdjustDoc d) async {
    if (_busy) return;
    final t = DateTime.tryParse(ref.read(khoTodayProvider)) ?? DateTime.now();
    final today = DateTime(t.year, t.month, t.day);
    final was = DateTime.tryParse(d.date) ?? today;
    final picked = await pickOmniDate(
      context: context,
      initialDate: was.isAfter(today) ? today : was,
      firstDate: DateTime(today.year - 2, today.month, today.day),
      lastDate: today,
      helpText: 'Ngày phiếu',
    );
    if (picked == null || !mounted) return;
    final iso = InventoryFormat.isoDay(picked);
    if (iso == d.date) return;
    await _update(d, {'date': iso}, 'Đã đổi ngày phiếu · ${d.code}');
  }

  Future<void> _editBuyer(KhoAdjustDoc d) async {
    if (_busy) return;
    final v = await showOmniPrompt(
      context: context,
      title: 'Người mua',
      confirmLabel: 'Lưu',
      hintText: 'Tên người mua',
      initialValue: d.buyer ?? '',
      maxLength: 160,
      optional: true,
      fieldKey: const ValueKey('kho-adjust-buyer-input'),
    );
    if (v == null || !mounted || v.trim() == (d.buyer ?? '')) return;
    await _update(d, {
      'buyer': v.trim().isEmpty ? null : v.trim(),
    }, 'Đã lưu người mua · ${d.code}');
  }

  Future<void> _editNote(KhoAdjustDoc d) async {
    if (_busy) return;
    final v = await showOmniPrompt(
      context: context,
      title: 'Ghi chú',
      confirmLabel: 'Lưu',
      hintText: 'Ghi chú phiếu',
      initialValue: d.note ?? '',
      maxLength: 2000,
      optional: true,
      fieldKey: const ValueKey('kho-adjust-note-input'),
    );
    if (v == null || !mounted || v.trim() == (d.note ?? '').trim()) return;
    await _update(d, {
      'note': v.trim().isEmpty ? null : v.trim(),
    }, 'Đã lưu ghi chú · ${d.code}');
  }

  /// Thu về: bàn phím số; có tiền mà phiếu chưa có tài khoản nhận thì chọn
  /// tài khoản (một tài khoản → chọn sẵn), như lúc lập phiếu.
  Future<void> _editAmount(KhoAdjustDoc d) async {
    if (_busy) return;
    final v = await showMoneyKeypad(
      context: context,
      title: 'Thu về',
      subtitle: d.code,
      initial: d.amount,
    );
    if (v == null || !mounted || v == d.amount.round()) return;
    String? account;
    if (v > 0 && d.accountId == null) {
      final list = await khoMoneyAccounts(ref);
      if (!mounted) return;
      if (list.length == 1) {
        account = list.single.id;
      } else if (list.length > 1) {
        final r = await showInvOptions<String>(
          context: context,
          title: 'Tài khoản nhận',
          options: [for (final a in list) (a.id, a.name)],
        );
        if (r?.value == null || !mounted) return;
        account = r!.value;
      }
    }
    await _update(d, {
      'amount': v,
      'account_id': ?account,
    }, 'Đã lưu tiền thu về · ${d.code}');
  }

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
          title: 'Xoá tệp ${f.name}?',
          message: 'Tệp bỏ khỏi phiếu ${d.code}.',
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
          if (mounted) InvUi.toast(context, 'Đã xoá ${f.name}.');
        } catch (e) {
          if (mounted) InvUi.toast(context, InvUi.error(e));
        } finally {
          if (mounted) setState(() => _busy = false);
        }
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
        // Ngày đã có ở dòng Ngày phiếu: phụ đề chỉ còn trạng thái.
        subtitle: d?.status.label,
        showAccount: false,
        fallbackBack: () =>
            GoRouter.maybeOf(context)?.goNamed(InventoryRoutes.khoAdjust),
        actions: [
          // In phiếu: phiếu Đã ghi, API có `kho.dot4` (như web).
          if (d != null &&
              d.status == KhoAdjustStatus.posted &&
              ref.watch(khoDot4Provider))
            IconButton(
              key: const ValueKey('kho-adjust-print'),
              tooltip: 'In phiếu',
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints.tightFor(width: 44, height: 44),
              onPressed: () => _print(d, meta),
              icon: Icon(
                LucideIcons.printer,
                size: OmniIconSize.md,
                color: Theme.of(context).colorScheme.onSurface,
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

  List<Widget> _content(BuildContext context, KhoAdjustDoc d) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final pieces = '${InventoryFormat.number(d.pieces)} món';
    // Đợt 4 (KH-33, duyệt 04/12/2026 artifact app-0412 › Phiếu ĐC): người
    // duyệt được chạm dòng để sửa phiếu Đã ghi; người điều chỉnh được thêm /
    // bỏ tệp (trừ phiếu đã huỷ). API cũ thiếu `kho.dot4` → như cũ.
    final dot4 = ref.watch(khoDot4Provider);
    final meta = ref.watch(khoMetaProvider).valueOrNull;
    final canEdit =
        dot4 &&
        d.status == KhoAdjustStatus.posted &&
        meta?.canApproveAdjust == true;
    final canFiles =
        dot4 &&
        d.status != KhoAdjustStatus.cancelled &&
        meta?.canAdjust == true;
    VoidCallback? edit(Future<void> Function(KhoAdjustDoc) f) =>
        canEdit && !_busy ? () => f(d) : null;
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
            key: const ValueKey('kho-adjust-date'),
            title: 'Ngày phiếu',
            value: InventoryFormat.dmy(d.date),
            chevron: canEdit,
            onTap: edit(_editDate),
          ),
          if (dot4 && d.liquidated && ((d.buyer ?? '') != '' || canEdit))
            OmniGroupRow(
              key: const ValueKey('kho-adjust-buyer'),
              title: 'Người mua',
              value: d.buyer ?? 'Thêm',
              chevron: canEdit,
              onTap: edit(_editBuyer),
            ),
          if (d.amount > 0 || (canEdit && d.liquidated))
            OmniGroupRow(
              key: const ValueKey('kho-adjust-amount'),
              title: 'Thu về',
              value: KhoUi.vnd(d.amount),
              chevron: canEdit && d.liquidated,
              onTap: d.liquidated ? edit(_editAmount) : null,
            ),
          if ((d.note ?? '').trim() != '' || canEdit)
            OmniGroupRow(
              key: const ValueKey('kho-adjust-note'),
              title: 'Ghi chú',
              subtitle: (d.note ?? '').trim() == '' ? null : d.note,
              value: (d.note ?? '').trim() == '' ? 'Thêm' : null,
              chevron: canEdit,
              onTap: edit(_editNote),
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
        ],
      ),
      if (dot4 && (d.files.isNotEmpty || canFiles))
        OmniGroupSection(
          key: const ValueKey('kho-adjust-files'),
          title: 'Tệp đính kèm · ${d.files.length}',
          trailingTitle: canFiles
              ? KhoGroupAction(
                  key: const ValueKey('kho-adjust-file-add'),
                  label: 'Thêm',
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
