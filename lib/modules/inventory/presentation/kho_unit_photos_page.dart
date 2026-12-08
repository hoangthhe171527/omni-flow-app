import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/nav/shell_bar_inset.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../application/kho_moi_providers.dart';
import '../domain/kho_moi_models.dart';
import 'widgets/inventory_ui.dart';
import 'widgets/kho_files_ui.dart';

/// Mở màn Ảnh đàn của một cây.
Future<void> openKhoUnitPhotos(BuildContext context, String unitId) =>
    Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => KhoUnitPhotosPage(unitId: unitId)),
    );

/// Ảnh đàn của cây (KHO-2, artifact kho-unit-photos; web `unit-photos.tsx`):
/// lưới 3 cột, chạm ảnh xem toàn màn; "Chụp" / "Thư viện" thêm ảnh (tối đa
/// [KhoUnit.maxPhotos]); × gỡ ngay kèm "Hoàn tác". Tệp tải bằng `POST
/// /kho/files`, lưu bằng `PUT /kho/units/{id} {photos}` — quyền theo API là
/// `kho.adjust` (web gác `kho.write`, lệch 18): thiếu quyền chỉ xem.
class KhoUnitPhotosPage extends ConsumerStatefulWidget {
  const KhoUnitPhotosPage({super.key, required this.unitId});

  final String unitId;

  @override
  ConsumerState<KhoUnitPhotosPage> createState() => _KhoUnitPhotosPageState();
}

class _KhoUnitPhotosPageState extends ConsumerState<KhoUnitPhotosPage> {
  bool _busy = false;

  /// Danh sách vừa lưu — vẽ ngay, không đợi tải lại cây.
  List<KhoFile>? _local;

  KhoUnitActions get _act => ref.read(khoUnitActionsProvider);

  Future<bool> _write(List<KhoFile> next) async {
    setState(() => _busy = true);
    try {
      final u = await _act.savePhotos(widget.unitId, next);
      if (mounted) setState(() => _local = u.photos.isEmpty ? next : u.photos);
      return true;
    } catch (e) {
      if (mounted) InvUi.toast(context, InvUi.error(e));
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _add(List<KhoFile> photos, KhoPickSource source) async {
    if (_busy) return;
    if (photos.length >= KhoUnit.maxPhotos) {
      InvUi.toast(
        context,
        'Mỗi ${Vocab.unit} tối đa ${KhoUnit.maxPhotos} ảnh.',
      );
      return;
    }
    final picked = await pickKhoFile(context, ref, source);
    if (picked == null || !mounted) return;
    setState(() => _busy = true);
    KhoFile? up;
    try {
      up = await _act.upload(picked.path, filename: picked.name);
    } catch (e) {
      if (mounted) InvUi.toast(context, InvUi.error(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (up == null || !mounted) return;
    if (await _write([...photos, up]) && mounted) {
      InvUi.toast(context, 'Đã thêm 1 ảnh.');
    }
  }

  Future<void> _remove(List<KhoFile> photos, int i) async {
    if (_busy) return;
    final before = photos;
    final next = [...photos]..removeAt(i);
    if (!await _write(next) || !mounted) return;
    showOmniToast(
      context,
      'Đã gỡ ảnh.',
      actionLabel: 'Hoàn tác',
      onAction: () => _write(before),
    );
  }

  void _view(List<KhoFile> photos, int i) => openOmniImageViewer(
    context,
    images: [
      for (final p in photos) OmniViewerImage(url: p.resolvedUrl, name: p.name),
    ],
    initialIndex: i,
  );

  @override
  Widget build(BuildContext context) {
    final res = ref.watch(khoUnitProvider(widget.unitId));
    final u = res.valueOrNull?.unit;
    final canEdit = ref.watch(khoMoiPermsProvider).adjust;
    final photos = _local ?? u?.photos ?? const <KhoFile>[];
    final full = photos.length >= KhoUnit.maxPhotos;

    final Widget body = switch (res) {
      AsyncValue(:final error?) when u == null => OmniErrorView(
        error: error,
        onRetry: () => ref.invalidate(khoUnitProvider(widget.unitId)),
      ),
      _ when u == null => const InvSkeleton(count: 2, height: 110),
      _ when photos.isEmpty && !canEdit => const OmniEmptyState(
        compact: true,
        icon: LucideIcons.image,
        title: 'Chưa có ảnh.',
      ),
      _ => GridView.count(
        key: const ValueKey('kho-photos-grid'),
        crossAxisCount: 3,
        mainAxisSpacing: OmniSpacing.sm,
        crossAxisSpacing: OmniSpacing.sm,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        children: [
          for (final (i, p) in photos.indexed)
            _PhotoTile(
              key: ValueKey('kho-photo-$i'),
              file: p,
              index: i + 1,
              onTap: () => _view(photos, i),
              onRemove: canEdit && !_busy ? () => _remove(photos, i) : null,
            ),
          if (canEdit && !full) ...[
            _AddTile(
              key: const ValueKey('kho-photo-camera'),
              icon: LucideIcons.camera,
              label: 'Chụp',
              onTap: _busy ? null : () => _add(photos, KhoPickSource.camera),
            ),
            _AddTile(
              key: const ValueKey('kho-photo-gallery'),
              icon: LucideIcons.plus,
              label: 'Thư viện',
              onTap: _busy ? null : () => _add(photos, KhoPickSource.gallery),
            ),
          ],
        ],
      ),
    };

    return Scaffold(
      appBar: OmniAppBar(
        title: photos.isEmpty
            ? 'Ảnh ${Vocab.goods}'
            : 'Ảnh ${Vocab.goods} · ${photos.length}',
        subtitle: u == null ? null : '${u.name} · tối đa ${KhoUnit.maxPhotos}',
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          16,
          8,
          16,
          ShellBarInset.coveredBottom(context) + 24,
        ),
        children: [
          body,
          if (_busy)
            const Padding(
              padding: EdgeInsets.only(top: OmniSpacing.lg),
              child: Center(child: CircularProgressIndicator.adaptive()),
            ),
        ],
      ),
    );
  }
}

/// Một ảnh: ảnh vuông bo 10, số thứ tự góc dưới trái, × gỡ góc trên phải.
class _PhotoTile extends StatelessWidget {
  const _PhotoTile({
    super.key,
    required this.file,
    required this.index,
    required this.onTap,
    this.onRemove,
  });

  final KhoFile file;
  final int index;
  final VoidCallback onTap;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final muted = scheme.onSurfaceVariant;
    return Stack(
      fit: StackFit.expand,
      children: [
        Semantics(
          button: true,
          label: 'Ảnh $index, chạm để xem',
          excludeSemantics: true,
          child: InkWell(
            onTap: onTap,
            borderRadius: OmniRadius.mdAll,
            child: ClipRRect(
              borderRadius: OmniRadius.mdAll,
              child: ColoredBox(
                color: scheme.surfaceContainerHighest,
                child: Image.network(
                  file.resolvedUrl,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => Icon(
                    LucideIcons.image,
                    size: OmniIconSize.md,
                    color: muted,
                  ),
                ),
              ),
            ),
          ),
        ),
        Positioned(
          left: OmniSpacing.xs,
          bottom: OmniSpacing.xs,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: scheme.surface,
              borderRadius: OmniRadius.xsAll,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: OmniSpacing.xs,
                vertical: OmniSpacing.xxs,
              ),
              child: Text(
                '$index',
                style: OmniType.caption.copyWith(
                  color: scheme.onSurface,
                  fontFeatures: OmniType.tabular,
                ),
              ),
            ),
          ),
        ),
        if (onRemove != null)
          Positioned(
            top: 0,
            right: 0,
            child: IconButton(
              tooltip: 'Gỡ ảnh $index',
              onPressed: onRemove,
              constraints: const BoxConstraints.tightFor(width: 44, height: 44),
              padding: EdgeInsets.zero,
              icon: DecoratedBox(
                decoration: BoxDecoration(
                  color: scheme.surface,
                  shape: BoxShape.circle,
                ),
                child: Padding(
                  padding: const EdgeInsets.all(OmniSpacing.xs),
                  child: Icon(
                    LucideIcons.x,
                    size: OmniIconSize.sm,
                    color: scheme.onSurface,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Ô thêm ảnh ("Chụp" / "Thư viện").
class _AddTile extends StatelessWidget {
  const _AddTile({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fg = onTap == null ? scheme.onSurfaceVariant : scheme.primary;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: OmniRadius.mdAll,
        child: OmniDashedBox(
          radius: OmniRadius.md,
          color: onTap == null ? scheme.outlineVariant : null,
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: OmniIconSize.md, color: fg),
                const SizedBox(height: OmniSpacing.xs),
                Text(label, style: OmniType.caption.copyWith(color: fg)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
