import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/error/app_exception.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../application/work_documents_providers.dart';
import '../domain/work_documents.dart';

/// "Thùng rác tệp" (artifact viec-tep-rac; web `drive-page.tsx` hộp Thùng
/// rác, `GET /drive/files/trashed`, `POST /drive/files/{id}/restore`). Khôi
/// phục cần `drive.write`; thư mục cũ đã xoá thì tệp về Workspace (API
/// `restored_to_root`).
class DriveTrashPage extends ConsumerStatefulWidget {
  const DriveTrashPage({super.key});

  @override
  ConsumerState<DriveTrashPage> createState() => _DriveTrashPageState();
}

class _DriveTrashPageState extends ConsumerState<DriveTrashPage> {
  final _busy = <String>{};

  Future<void> _restore(DriveFile f) async {
    if (!_busy.add(f.id)) return;
    setState(() {});
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      final toRoot = await ref.read(driveActionsProvider).restoreFile(f.id);
      showOmniToast(
        null,
        toRoot ? 'Đã khôi phục về Workspace' : 'Đã khôi phục',
        messenger: messenger,
      );
    } on Object catch (e) {
      showOmniToast(null, humanError(e), messenger: messenger);
    } finally {
      _busy.remove(f.id);
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(docPermsProvider);
    if (!perms.driveRead) {
      return const Scaffold(
        appBar: OmniAppBar(title: 'Thùng rác tệp'),
        body: OmniEmptyState(
          key: ValueKey('drive-trash-denied'),
          icon: LucideIcons.lock,
          tone: OmniEmptyTone.neutral,
          title: 'Chưa có quyền xem Tệp',
        ),
      );
    }
    final async = ref.watch(driveTrashProvider);
    final rows = async.valueOrNull;
    return Scaffold(
      appBar: const OmniAppBar(title: 'Thùng rác tệp'),
      body: RefreshIndicator.adaptive(
        onRefresh: () => ref.refresh(driveTrashProvider.future),
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            ...switch (async) {
              AsyncError(:final error) when rows == null => [
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: OmniErrorView(
                    error: error,
                    onRetry: () => ref.invalidate(driveTrashProvider),
                  ),
                ),
              ],
              _ when rows == null => [
                const SliverPadding(
                  padding: EdgeInsets.all(OmniSpacing.lg),
                  sliver: SliverToBoxAdapter(
                    child: OmniSkeletonList(inline: true, height: 56),
                  ),
                ),
              ],
              _ when rows.isEmpty => [
                const SliverFillRemaining(
                  hasScrollBody: false,
                  child: OmniEmptyState(
                    key: ValueKey('drive-trash-empty'),
                    icon: LucideIcons.trash2,
                    tone: OmniEmptyTone.neutral,
                    title: 'Thùng rác trống.',
                  ),
                ),
              ],
              _ => [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(
                    OmniSpacing.lg,
                    OmniSpacing.md,
                    OmniSpacing.lg,
                    0,
                  ),
                  sliver: OmniSliverGroup(
                    dividerIndent: 54,
                    itemCount: rows.length,
                    itemBuilder: (context, i) {
                      final f = rows[i];
                      return OmniGroupRow(
                        key: ValueKey('drive-trash-${f.id}'),
                        icon: f.isImage
                            ? LucideIcons.image
                            : LucideIcons.fileText,
                        title: f.name,
                        subtitle: f.meta,
                        chevron: false,
                        trailing: perms.driveWrite
                            ? TextButton(
                                key: ValueKey('drive-restore-${f.id}'),
                                onPressed: _busy.contains(f.id)
                                    ? null
                                    : () => _restore(f),
                                child: const Text('Khôi phục', maxLines: 1),
                              )
                            : null,
                      );
                    },
                  ),
                ),
              ],
            },
            SliverPadding(
              padding: EdgeInsets.only(
                bottom: OmniFabLayer.listBottom(context, hasFab: false),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
