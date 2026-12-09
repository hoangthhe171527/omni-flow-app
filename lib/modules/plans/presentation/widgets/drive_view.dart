import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/error/app_exception.dart';
import '../../../../core/utils/text_search.dart';
import '../../../../core/utils/web_url.dart';
import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../application/work_documents_providers.dart';
import '../../domain/work_documents.dart';
import 'doc_file_picking.dart';
import 'work_pickers.dart' show WorkErrorLine;

/// Phần "Tệp" của màn Tài liệu (artifact viec-tep, viec-tep-menu,
/// viec-tep-ten; web `drive-page.tsx`): đường dẫn Workspace › …, ô tìm (máy
/// chủ) + sắp xếp (Mới nhất · Tên · Dung lượng), thư mục con rồi tệp (danh
/// sách | lưới — [grid]), dung lượng công ty. Khay Thư mục mới · Tải lên chỉ
/// khi có `drive.write`; ⋯ thư mục (Đổi tên · Xoá thư mục chỉ khi trống — API
/// 409) và ⋯ tệp (Xem · Tải xuống · Xoá vào thùng rác).
class DriveView extends ConsumerStatefulWidget {
  const DriveView({super.key, this.grid = false});

  final bool grid;

  @override
  ConsumerState<DriveView> createState() => _DriveViewState();
}

class _DriveViewState extends ConsumerState<DriveView> {
  String? _folder;
  String _q = '';
  DriveSort _sort = DriveSort.date;
  bool _busy = false;

  DriveQuery get _query => (folder: _folder, search: _q);

  Future<void> _pickSort() async {
    final picked = await showOmniSheet<DriveSort>(
      context: context,
      builder: (sheet) => OmniSheetBody(
        header: const OmniSheetHeader(title: 'Sắp xếp'),
        children: [
          OmniGroupSection(
            dividerIndent: 16,
            children: [
              for (final s in DriveSort.values)
                OmniGroupRow(
                  key: ValueKey('drive-sort-${s.name}'),
                  title: s.label,
                  selected: s == _sort,
                  onTap: () => Navigator.of(sheet).pop(s),
                ),
            ],
          ),
        ],
      ),
    );
    if (picked != null && mounted) setState(() => _sort = picked);
  }

  Future<void> _upload() async {
    if (_busy) return;
    final files = await pickUploads(
      context,
      ref,
      DocPickSource.files,
      maxBytes: driveMaxBytes,
    );
    if (files.isEmpty || !mounted) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final outcome = await ref.read(driveActionsProvider).upload(files, _folder);
    showOmniToast(null, driveOutcomeText(outcome), messenger: messenger);
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _folderName({DriveFolder? rename, String? where}) =>
      showOmniSheet<void>(
        context: context,
        builder: (_) =>
            _FolderNameSheet(rename: rename, parent: _folder, where: where),
      );

  Future<void> _folderMenu(DriveFolder f) async {
    final act = await showOmniSheet<String>(
      context: context,
      builder: (sheet) => OmniSheetBody(
        key: const ValueKey('drive-folder-menu'),
        header: OmniSheetHeader(title: 'Thư mục “${f.name}”'),
        children: [
          OmniGroupSection(
            dividerIndent: 54,
            children: [
              OmniGroupRow(
                key: const ValueKey('drive-folder-rename'),
                icon: LucideIcons.pencil,
                title: 'Đổi tên',
                chevron: false,
                onTap: () => Navigator.of(sheet).pop('rename'),
              ),
              OmniGroupRow(
                key: const ValueKey('drive-folder-delete'),
                icon: LucideIcons.trash2,
                title: 'Xoá thư mục',
                value: 'chỉ khi trống',
                destructive: true,
                onTap: () => Navigator.of(sheet).pop('delete'),
              ),
            ],
          ),
        ],
      ),
    );
    if (!mounted || act == null) return;
    if (act == 'rename') {
      await _folderName(rename: f);
      return;
    }
    final ok = await showOmniConfirm(
      context: context,
      title: 'Xoá thư mục “${f.name}”?',
      message:
          'Chỉ xoá được thư mục trống. Còn tệp hoặc thư mục con thì xoá hoặc '
          'chuyển chúng trước — tệp xoá sẽ vào thùng rác.',
      confirmLabel: 'Xoá',
      destructive: true,
    );
    if (!ok || !mounted) return;
    try {
      await ref.read(driveActionsProvider).deleteFolder(f.id);
      if (mounted) showOmniToast(context, 'Đã xoá thư mục');
    } on Object catch (e) {
      if (!mounted) return;
      // 409 "Thư mục không rỗng…" (artifact viec-xn-2): hộp báo lý do.
      await showOmniNotice(
        context: context,
        title: 'Chưa xoá được thư mục “${f.name}”',
        message: humanError(e),
      );
    }
  }

  Future<void> _open(DriveFile f, List<DriveFile> files) async {
    if (f.isImage) {
      final images = [
        for (final x in files)
          if (x.isImage && x.url.isNotEmpty) x,
      ];
      await openOmniImageViewer(
        context,
        images: [
          for (final x in images)
            OmniViewerImage(url: x.resolvedUrl, name: x.name, caption: x.meta),
        ],
        initialIndex: images.indexOf(f),
      );
      return;
    }
    await _launch(f);
  }

  Future<void> _launch(DriveFile f) async {
    final uri = webUriOrNull(f.resolvedUrl);
    var ok = false;
    if (uri != null) {
      try {
        ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      } on Object {
        ok = false;
      }
    }
    if (!ok && mounted) showOmniToast(context, 'Không mở được tệp.');
  }

  Future<void> _fileMenu(DriveFile f, List<DriveFile> files) async {
    final write = ref.read(docPermsProvider).driveWrite;
    final act = await showOmniSheet<String>(
      context: context,
      builder: (sheet) => OmniSheetBody(
        key: const ValueKey('drive-file-menu'),
        header: OmniSheetHeader(title: f.name, subtitle: f.meta),
        children: [
          OmniGroupSection(
            dividerIndent: 54,
            children: [
              OmniGroupRow(
                key: const ValueKey('drive-file-view'),
                icon: LucideIcons.eye,
                title: 'Xem',
                chevron: false,
                onTap: () => Navigator.of(sheet).pop('view'),
              ),
              OmniGroupRow(
                key: const ValueKey('drive-file-download'),
                icon: LucideIcons.share,
                title: 'Tải xuống, chia sẻ',
                chevron: false,
                onTap: () => Navigator.of(sheet).pop('download'),
              ),
            ],
          ),
          if (write)
            OmniGroupSection(
              children: [
                OmniGroupRow(
                  key: const ValueKey('drive-file-delete'),
                  icon: LucideIcons.trash2,
                  title: 'Xoá',
                  value: 'vào thùng rác',
                  destructive: true,
                  onTap: () => Navigator.of(sheet).pop('delete'),
                ),
              ],
            ),
        ],
      ),
    );
    if (!mounted || act == null) return;
    switch (act) {
      case 'view':
        await _open(f, files);
      case 'download':
        await _launch(f);
      case 'delete':
        try {
          await ref.read(driveActionsProvider).deleteFile(f.id);
          if (mounted) showOmniToast(context, 'Đã chuyển vào thùng rác');
        } on Object catch (e) {
          if (mounted) showOmniToast(context, humanError(e));
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(docPermsProvider);
    if (!perms.driveRead) {
      return const OmniEmptyState(
        key: ValueKey('drive-denied'),
        icon: LucideIcons.lock,
        tone: OmniEmptyTone.neutral,
        title: 'Chưa có quyền xem Tệp',
        message: 'Quản trị cấp quyền ở Cài đặt › Vai trò.',
      );
    }
    final foldersAsync = ref.watch(driveFoldersProvider);
    final allFolders = foldersAsync.valueOrNull ?? const <DriveFolder>[];
    final filesAsync = ref.watch(driveFilesProvider(_query));
    final files = filesAsync.valueOrNull;
    final storage = ref.watch(driveStorageProvider).valueOrNull;
    final crumb = driveBreadcrumb(allFolders, _folder);
    // Đang tìm: máy chủ lọc tệp; thư mục con lọc tại chỗ theo tên.
    final children = driveChildren(allFolders, _folder)
        .where(
          (f) =>
              _q.isEmpty || foldDiacritics(f.name).contains(foldDiacritics(_q)),
        )
        .toList();
    final sorted = files == null ? null : sortDriveFiles(files, _sort);
    final bottom = perms.driveWrite
        ? OmniDockLayer.listBottom(context)
        : OmniFabLayer.listBottom(context, hasFab: false);
    final scheme = Theme.of(context).colorScheme;

    Widget folderRow(DriveFolder f) => OmniGroupRow(
      key: ValueKey('drive-folder-${f.id}'),
      icon: LucideIcons.folder,
      title: f.name,
      chevron: !perms.driveWrite,
      trailing: perms.driveWrite
          ? IconButton(
              key: ValueKey('drive-folder-more-${f.id}'),
              tooltip: 'Tuỳ chọn: ${f.name}',
              onPressed: () => _folderMenu(f),
              icon: const Icon(LucideIcons.ellipsis, size: OmniIconSize.md),
            )
          : null,
      onTap: () => setState(() => _folder = f.id),
    );

    Widget fileRow(DriveFile f, List<DriveFile> all) => OmniGroupRow(
      key: ValueKey('drive-file-${f.id}'),
      icon: f.isImage ? LucideIcons.image : LucideIcons.fileText,
      title: f.name,
      subtitle: f.meta,
      chevron: false,
      trailing: IconButton(
        key: ValueKey('drive-file-more-${f.id}'),
        tooltip: 'Tuỳ chọn: ${f.name}',
        onPressed: () => _fileMenu(f, all),
        icon: const Icon(LucideIcons.ellipsis, size: OmniIconSize.md),
      ),
      onTap: () => _open(f, all),
    );

    Widget gridTile({
      required Key key,
      required IconData icon,
      required String name,
      String? meta,
      required VoidCallback onTap,
      required VoidCallback? onMore,
    }) => OmniCard(
      key: key,
      onTap: onTap,
      padding: const EdgeInsets.all(OmniSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              OmniIconTile(icon),
              const Spacer(),
              if (onMore != null)
                IconButton(
                  tooltip: 'Tuỳ chọn: $name',
                  onPressed: onMore,
                  icon: const Icon(LucideIcons.ellipsis, size: OmniIconSize.md),
                ),
            ],
          ),
          const SizedBox(height: OmniSpacing.sm),
          Text(
            name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: OmniType.bodySm.copyWith(fontWeight: FontWeight.w600),
          ),
          if (meta != null && meta.isNotEmpty)
            Text(
              meta,
              style: OmniType.caption.copyWith(color: scheme.onSurfaceVariant),
            ),
        ],
      ),
    );

    List<Widget> content() {
      if (files == null) {
        return switch (filesAsync) {
          AsyncError(:final error) => [
            SliverFillRemaining(
              hasScrollBody: false,
              child: OmniErrorView(
                error: error,
                onRetry: () => ref.invalidate(driveFilesProvider(_query)),
              ),
            ),
          ],
          _ => [
            const SliverPadding(
              padding: EdgeInsets.all(OmniSpacing.lg),
              sliver: SliverToBoxAdapter(
                child: OmniSkeletonList(inline: true, height: 56),
              ),
            ),
          ],
        };
      }
      if (children.isEmpty && sorted!.isEmpty) {
        return [
          SliverFillRemaining(
            hasScrollBody: false,
            child: _q.isNotEmpty
                ? OmniEmptyState.filtered(
                    title: 'Không có tệp nào khớp',
                    actionLabel: null,
                    onAction: null,
                  )
                : OmniEmptyState(
                    key: const ValueKey('drive-empty'),
                    icon: LucideIcons.folderOpen,
                    title: 'Thư mục trống',
                    message: perms.driveWrite
                        ? 'Tải tệp lên hoặc tạo thư mục con.'
                        : null,
                  ),
          ),
        ];
      }
      const pad = EdgeInsets.fromLTRB(
        OmniSpacing.lg,
        OmniSpacing.md,
        OmniSpacing.lg,
        0,
      );
      if (widget.grid) {
        return [
          SliverPadding(
            padding: pad,
            sliver: SliverGrid.count(
              crossAxisCount: 2,
              mainAxisSpacing: OmniSpacing.sm,
              crossAxisSpacing: OmniSpacing.sm,
              childAspectRatio: 1.15,
              children: [
                for (final f in children)
                  gridTile(
                    key: ValueKey('drive-folder-${f.id}'),
                    icon: LucideIcons.folder,
                    name: f.name,
                    onTap: () => setState(() => _folder = f.id),
                    onMore: perms.driveWrite ? () => _folderMenu(f) : null,
                  ),
                for (final f in sorted!)
                  gridTile(
                    key: ValueKey('drive-file-${f.id}'),
                    icon: f.isImage ? LucideIcons.image : LucideIcons.fileText,
                    name: f.name,
                    meta: f.meta,
                    onTap: () => _open(f, sorted),
                    onMore: () => _fileMenu(f, sorted),
                  ),
              ],
            ),
          ),
        ];
      }
      return [
        SliverPadding(
          padding: pad,
          sliver: OmniSliverGroup(
            dividerIndent: 54,
            itemCount: children.length + sorted!.length,
            itemBuilder: (context, i) => i < children.length
                ? folderRow(children[i])
                : fileRow(sorted[i - children.length], sorted),
          ),
        ),
      ];
    }

    final body = RefreshIndicator.adaptive(
      onRefresh: () {
        ref.invalidate(driveFoldersProvider);
        ref.invalidate(driveStorageProvider);
        return ref.refresh(driveFilesProvider(_query).future);
      },
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(
              OmniSpacing.sm,
              OmniSpacing.sm,
              OmniSpacing.lg,
              0,
            ),
            sliver: SliverToBoxAdapter(
              child: Wrap(
                key: const ValueKey('drive-crumb'),
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  TextButton(
                    key: const ValueKey('drive-crumb-root'),
                    onPressed: _folder == null
                        ? null
                        : () => setState(() => _folder = null),
                    child: const Text('Workspace'),
                  ),
                  for (final c in crumb) ...[
                    Icon(
                      LucideIcons.chevronRight,
                      size: OmniIconSize.sm,
                      color: scheme.onSurfaceVariant,
                    ),
                    TextButton(
                      key: ValueKey('drive-crumb-${c.id}'),
                      onPressed: c.id == _folder
                          ? null
                          : () => setState(() => _folder = c.id),
                      child: Text(c.name),
                    ),
                  ],
                ],
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: OmniSpacing.lg),
            sliver: SliverToBoxAdapter(
              // Sắp xếp nằm TRONG ô tìm (header gọn, duyệt 09/12/2026).
              child: OmniSearchField(
                fieldKey: const ValueKey('drive-search'),
                hint: 'Tìm tệp',
                onChanged: (v) => setState(() => _q = v.trim()),
                filter: IconButton(
                  key: const ValueKey('drive-sort'),
                  tooltip: 'Sắp xếp: ${_sort.label}',
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(
                    width: 44,
                    height: 44,
                  ),
                  onPressed: _pickSort,
                  icon: const Icon(
                    LucideIcons.arrowUpDown,
                    size: OmniIconSize.md,
                  ),
                ),
              ),
            ),
          ),
          ...content(),
          if (storage != null) ...[
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(
                OmniSpacing.lg,
                OmniSpacing.lg,
                OmniSpacing.lg,
                0,
              ),
              sliver: SliverToBoxAdapter(
                child: OmniGroupHeader(
                  key: const ValueKey('drive-storage'),
                  title: 'Dung lượng',
                  trailing: Text(
                    storage.label,
                    style: OmniType.caption.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: OmniSpacing.lg),
              sliver: SliverToBoxAdapter(
                child: OmniProgressBar(value: storage.ratio),
              ),
            ),
          ],
          SliverPadding(padding: EdgeInsets.only(bottom: bottom)),
        ],
      ),
    );

    final OmniBottomDock? dock = perms.driveWrite
        ? OmniBottomDock(
            key: const ValueKey('drive-dock'),
            action: Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    key: const ValueKey('drive-new-folder'),
                    onPressed: () => _folderName(
                      where: crumb.isEmpty ? 'Workspace' : crumb.last.name,
                    ),
                    child: const Text('Thư mục mới', maxLines: 1),
                  ),
                ),
                const SizedBox(width: OmniSpacing.sm),
                Expanded(
                  child: FilledButton(
                    key: const ValueKey('drive-upload'),
                    onPressed: _busy ? null : _upload,
                    child: Text(_busy ? 'Đang tải…' : 'Tải lên', maxLines: 1),
                  ),
                ),
              ],
            ),
          )
        : null;

    return OmniDockLayer(body: body, dock: dock);
  }
}

/// "Thư mục mới" / "Đổi tên thư mục" (artifact viec-tep-ten; web
/// `drive-page.tsx` hộp tên thư mục). 422 `name` dưới ô.
class _FolderNameSheet extends ConsumerStatefulWidget {
  const _FolderNameSheet({this.rename, this.parent, this.where});

  final DriveFolder? rename;
  final String? parent;
  final String? where;

  @override
  ConsumerState<_FolderNameSheet> createState() => _FolderNameSheetState();
}

class _FolderNameSheetState extends ConsumerState<_FolderNameSheet> {
  late final _name = TextEditingController(text: widget.rename?.name ?? '');
  String? _error;
  String? _general;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Ghi tên thư mục.');
      return;
    }
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _general = null;
    });
    final messenger = ScaffoldMessenger.maybeOf(context);
    final navigator = Navigator.of(context);
    final act = ref.read(driveActionsProvider);
    try {
      if (widget.rename case final f?) {
        await act.renameFolder(f.id, name);
        showOmniToast(null, 'Đã đổi tên', messenger: messenger);
      } else {
        await act.createFolder(name, widget.parent);
        showOmniToast(null, 'Đã tạo thư mục', messenger: messenger);
      }
      navigator.pop();
    } on ValidationException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.firstFor('name');
        _general = _error == null ? humanError(e) : null;
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _general = humanError(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final rename = widget.rename != null;
    return OmniSheetBody(
      key: const ValueKey('drive-folder-sheet'),
      header: OmniSheetHeader(
        title: rename ? 'Đổi tên thư mục' : 'Thư mục mới',
        subtitle: rename || widget.where == null
            ? null
            : 'trong ${widget.where}',
      ),
      footer: FilledButton(
        key: const ValueKey('drive-folder-save'),
        onPressed: _busy ? null : _save,
        child: Text(rename ? 'Lưu' : 'Tạo thư mục', maxLines: 1),
      ),
      children: [
        OmniGroupSection(
          children: [
            OmniGroupField(
              key: const ValueKey('drive-folder-name-field'),
              label: 'Tên thư mục',
              required: true,
              error: _error,
              child: TextField(
                key: const ValueKey('drive-folder-name'),
                controller: _name,
                enabled: !_busy,
                autofocus: true,
                maxLength: driveFolderNameMax,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _save(),
                style: OmniType.body,
                decoration: omniBareDecoration(
                  const InputDecoration(
                    hintText: 'VD: Hợp đồng',
                    counterText: '',
                  ),
                ),
              ),
            ),
          ],
        ),
        if (_general != null) WorkErrorLine(text: _general!),
      ],
    );
  }
}
