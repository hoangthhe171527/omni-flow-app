import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../inventory/domain/kho_files.dart';
import '../../inventory/domain/kho_lot_models.dart';
import '../../inventory/inventory.dart'
    show
        KhoFileRow,
        openKhoFile,
        pickAndUploadKhoFile,
        showInvOptions,
        showKhoFileSource;
import '../application/nk_actions.dart';
import '../application/nk_providers.dart';
import '../domain/nk_lot_ops.dart';
import 'widgets/nk_fields.dart';

/// Tệp đính kèm của lô (artifact nk-lot-files, duyệt 07/12/2026; web
/// `LotFilesPanel`): mỗi tệp tên, "cỡ · ngày", nhãn loại (Contract, Invoice,
/// Packing List, Bill of Lading, Khác); loại bắt buộc còn thiếu có dòng
/// "Thêm" chọn sẵn loại. "Đính kèm tệp": chọn loại → chụp / chọn ảnh / tệp →
/// tải (`POST /kho/files`, ≤ 10 MB) → `PUT /kho/lots/{id}/files`. Xoá (vuốt
/// trái hoặc chạm tệp) hỏi lại. Tối đa 20 tệp. Ghi: `kho.write` | `nk.write`.
class NkLotFilesPage extends ConsumerStatefulWidget {
  const NkLotFilesPage({super.key, required this.lotId});

  final String lotId;

  @override
  ConsumerState<NkLotFilesPage> createState() => _NkLotFilesPageState();
}

class _NkLotFilesPageState extends ConsumerState<NkLotFilesPage> {
  bool _busy = false;

  /// Lô sau lượt ghi gần nhất — hiện ngay trong lúc tải lại.
  KhoLot? _local;

  Future<void> _save(KhoLot lot, List<KhoFile> files, String done) async {
    try {
      final next = await ref.read(nkActionsProvider).saveFiles(lot.id, files);
      if (!mounted) return;
      setState(() => _local = next);
      showOmniToast(context, done);
    } on Object catch (e) {
      if (mounted) showOmniToast(context, nkErrorText(e));
    }
  }

  Future<void> _add(KhoLot lot, {KhoLotFileType? type}) async {
    if (_busy) return;
    if (lot.files.length >= nkLotFileMax) {
      showOmniToast(context, 'Mỗi lô kèm tối đa $nkLotFileMax tệp.');
      return;
    }
    setState(() => _busy = true);
    try {
      final have = {for (final f in lot.files) f.type};
      final missing = KhoLotFileType.required
          .where((t) => !have.contains(t))
          .firstOrNull;
      final picked =
          type ??
          (await showInvOptions<KhoLotFileType>(
            context: context,
            title: 'Loại tệp',
            selected: missing ?? KhoLotFileType.other,
            options: [
              for (final t in KhoLotFileType.values) (t, nkLotFileTypeLabel(t)),
            ],
          ))?.value;
      if (picked == null || !mounted) return;
      final source = await showKhoFileSource(context);
      if (source == null || !mounted) return;
      final f = await pickAndUploadKhoFile(context, ref, source);
      if (f == null || !mounted) return;
      await _save(lot, [
        ...lot.files,
        f.withType(picked),
      ], 'Đã đính kèm 1 tệp.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _remove(KhoLot lot, KhoFile f) async {
    final ok = await showOmniConfirm(
      context: context,
      title: 'Xoá tệp “${f.name}”?',
      message: 'Tệp bỏ khỏi lô ${lot.code}.',
      confirmLabel: 'Xoá tệp',
      destructive: true,
    );
    if (!ok || !mounted || _busy) return;
    setState(() => _busy = true);
    try {
      await _save(lot, [
        for (final x in lot.files)
          if (x.id != f.id) x,
      ], 'Đã xoá tệp.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _tap(KhoLot lot, KhoFile f, bool canEdit) async {
    if (!canEdit) return openKhoFile(context, f);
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
        await _remove(lot, f);
    }
  }

  Widget _row(KhoLot lot, KhoFile f, bool canEdit) => KhoFileRow(
    file: f,
    withDate: true,
    typeLabel: nkLotFileTypeLabel(f.type),
    onTap: _busy ? null : () => _tap(lot, f, canEdit),
  );

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(nkKhoLotProvider(widget.lotId));
    final fresh = async.valueOrNull;
    final lot = _local != null && (fresh == null || async.isLoading)
        ? _local
        : fresh;
    final canEdit = ref.watch(nkPermsProvider).lotFiles;
    if (lot == null) {
      return Scaffold(
        appBar: const OmniAppBar(title: 'Tệp đính kèm của lô'),
        body: async.hasError
            ? OmniErrorView(
                error: async.error!,
                onRetry: () => ref.invalidate(nkKhoLotProvider(widget.lotId)),
              )
            : const OmniSkeletonList(count: 4, height: 56),
      );
    }
    final files = lot.files;
    final have = {for (final f in files) f.type ?? KhoLotFileType.other};
    final full = files.length >= nkLotFileMax;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final dock = canEdit
        ? OmniBottomDock(
            key: const ValueKey('nk-files-dock'),
            action: FilledButton.icon(
              key: const ValueKey('nk-files-add'),
              onPressed: _busy || full ? null : () => _add(lot),
              icon: const Icon(LucideIcons.paperclip),
              label: Text(_busy ? 'Đang tải…' : 'Đính kèm tệp'),
            ),
          )
        : null;
    return Scaffold(
      appBar: OmniAppBar(
        title: 'Tệp đính kèm của lô',
        subtitle: '${lot.code} · ${files.length}/$nkLotFileMax tệp',
      ),
      body: OmniDockLayer(
        dock: dock,
        body: RefreshIndicator.adaptive(
          onRefresh: () => ref.refresh(nkKhoLotProvider(widget.lotId).future),
          child: ListView(
            key: const ValueKey('nk-files-list'),
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(
              OmniSpacing.lg,
              OmniSpacing.xs,
              OmniSpacing.lg,
              dock == null
                  ? OmniFabLayer.listBottom(context, hasFab: false)
                  : OmniDockLayer.listBottom(context),
            ),
            children: [
              OmniGroupSection(
                key: const ValueKey('nk-files'),
                children: [
                  for (final f in files)
                    if (canEdit)
                      OmniSwipeActions(
                        key: ValueKey('nk-file-${f.id}'),
                        actions: [
                          OmniSwipeAction(
                            label: 'Xoá',
                            icon: LucideIcons.trash2,
                            color: OmniColors.dangerTextOf(context),
                            onTap: () => _remove(lot, f),
                          ),
                        ],
                        child: _row(lot, f, canEdit),
                      )
                    else
                      KeyedSubtree(
                        key: ValueKey('nk-file-${f.id}'),
                        child: _row(lot, f, canEdit),
                      ),
                  if (files.isEmpty)
                    const OmniGroupRow(
                      title: 'Chưa có tệp nào.',
                      chevron: false,
                    ),
                ],
              ),
              if (canEdit &&
                  !full &&
                  KhoLotFileType.required.any((t) => !have.contains(t))) ...[
                const SizedBox(height: OmniGroupSection.gap),
                OmniGroupSection(
                  key: const ValueKey('nk-files-missing'),
                  children: [
                    for (final t in KhoLotFileType.required)
                      if (!have.contains(t))
                        OmniGroupRow(
                          key: ValueKey('nk-files-missing-${t.wire}'),
                          title: nkLotFileTypeLabel(t),
                          trailing: const NkAddText(),
                          chevron: false,
                          onTap: _busy ? null : () => _add(lot, type: t),
                        ),
                  ],
                ),
              ],
              Padding(
                padding: const EdgeInsets.only(top: OmniSpacing.sm),
                child: Text(
                  canEdit
                      ? 'Vuốt trái hoặc chạm tệp để xoá · tối đa '
                            '$nkLotFileMax tệp, mỗi tệp 10 MB'
                      : 'Chạm tệp để mở.',
                  style: OmniType.caption.copyWith(color: muted),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
