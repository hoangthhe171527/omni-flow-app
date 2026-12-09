part of 'kho_adjust_page.dart';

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

  @override
  Widget build(BuildContext context) {
    final res = ref.watch(khoAdjustDocProvider(widget.docId));
    final meta = ref.watch(khoMetaProvider).valueOrNull;
    final perms = ref.watch(khoPermsProvider);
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

  /// Cho extension ở file part gọi setState (thành viên @protected của State).
  void _setState(VoidCallback fn) => setState(fn);
}
