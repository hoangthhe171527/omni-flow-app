import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../application/work_documents_providers.dart';
import '../domain/work_documents.dart';
import '../routes.dart';
import 'widgets/doc_file_picking.dart';
import 'widgets/document_sheets.dart';
import 'widgets/drive_view.dart';

/// Màn "Tài liệu" của ứng dụng Công việc (artifact viec-tai-lieu + viec-tep,
/// duyệt 07/12/2026). Web: Tài liệu (`/crm/documents`) và Tệp (`/drive`) là
/// hai tab của MỘT mục menu (`app-nav.ts` `tabOf: "documents"`) → app: một
/// mục, phân đoạn Tài liệu · Tệp ([initialDrive] = `?tab=tep`).
///
/// Tài liệu: tab theo danh mục `CRM_DOCUMENT_CATEGORY` (số tệp cạnh tên), hàng
/// nhóm (Chung + thư mục, "+ Thư mục"), dòng tệp (chạm = Xem trực tiếp, ⋯ =
/// menu tệp), khay Chụp · Tải lên. Đầu màn: Lịch sử (quyền nhật ký), Quản lý
/// tab (`system_options.read`).
class WorkDocumentsPage extends ConsumerStatefulWidget {
  const WorkDocumentsPage({super.key, this.initialDrive = false});

  final bool initialDrive;

  @override
  ConsumerState<WorkDocumentsPage> createState() => _WorkDocumentsPageState();
}

class _WorkDocumentsPageState extends ConsumerState<WorkDocumentsPage> {
  late bool _drive = widget.initialDrive;
  bool _grid = false;

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(docPermsProvider);
    if (!perms.read && !perms.driveRead) {
      return const Scaffold(
        appBar: OmniAppBar(title: 'Tài liệu'),
        body: OmniEmptyState(
          key: ValueKey('docs-denied'),
          icon: LucideIcons.lock,
          tone: OmniEmptyTone.neutral,
          title: 'Chưa có quyền xem Tài liệu',
          message: 'Quản trị cấp quyền ở Cài đặt › Vai trò.',
        ),
      );
    }
    // Chỉ có một phần được phép → không vẽ phân đoạn.
    final drive = perms.read ? (_drive && perms.driveRead) : true;
    final both = perms.read && perms.driveRead;

    final actions = <Widget>[
      if (!drive && perms.history)
        IconButton(
          key: const ValueKey('docs-history'),
          tooltip: 'Lịch sử',
          onPressed: () => pushDocsSub(context, PlanRoutes.docHistoryPath),
          icon: const Icon(LucideIcons.history, size: OmniIconSize.md),
        ),
      if (!drive && perms.tabsRead)
        IconButton(
          key: const ValueKey('docs-manage-tabs'),
          tooltip: 'Quản lý tab',
          onPressed: () => pushDocsSub(context, PlanRoutes.docTabsPath),
          icon: const Icon(
            LucideIcons.slidersHorizontal,
            size: OmniIconSize.md,
          ),
        ),
      if (drive) ...[
        IconButton(
          key: const ValueKey('drive-trash'),
          tooltip: 'Thùng rác',
          onPressed: () => pushDocsSub(context, PlanRoutes.driveTrashPath),
          icon: const Icon(LucideIcons.trash2, size: OmniIconSize.md),
        ),
        IconButton(
          key: const ValueKey('drive-view-mode'),
          tooltip: _grid ? 'Danh sách' : 'Lưới',
          onPressed: () => setState(() => _grid = !_grid),
          icon: Icon(
            _grid ? LucideIcons.list : LucideIcons.layoutGrid,
            size: OmniIconSize.md,
          ),
        ),
      ],
    ];

    return Scaffold(
      appBar: OmniAppBar(title: 'Tài liệu', actions: actions),
      body: Column(
        children: [
          if (both)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                OmniSpacing.lg,
                OmniSpacing.sm,
                OmniSpacing.lg,
                0,
              ),
              child: OmniSegmented(
                key: const ValueKey('docs-seg'),
                labels: const ['Tài liệu', 'Tệp'],
                index: drive ? 1 : 0,
                onChanged: (i) => setState(() => _drive = i == 1),
              ),
            ),
          Expanded(
            child: drive
                ? DriveView(grid: _grid)
                : const _DocsView(key: ValueKey('docs-view')),
          ),
        ],
      ),
    );
  }
}

class _DocsView extends ConsumerStatefulWidget {
  const _DocsView({super.key});

  @override
  ConsumerState<_DocsView> createState() => _DocsViewState();
}

class _DocsViewState extends ConsumerState<_DocsView> {
  String? _tab;
  String _folder = docCommonFolder;
  bool _busy = false;

  Future<void> _upload(String category, DocPickSource source) async {
    if (_busy) return;
    final files = await pickUploads(
      context,
      ref,
      source,
      maxBytes: docMaxBytes,
    );
    if (files.isEmpty || !mounted) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final outcome = await ref
        .read(docActionsProvider)
        .upload(category, files, folder: _folder);
    showOmniToast(null, docOutcomeText(outcome), messenger: messenger);
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _newFolder(String category, List<DocFolder> folders) async {
    final name = await showOmniPrompt(
      context: context,
      title: 'Thư mục mới',
      confirmLabel: 'Tạo',
      hintText: 'Tên thư mục mới',
      maxLength: docFolderMax,
      fieldKey: const ValueKey('docs-folder-name'),
    );
    if (name == null || !mounted) return;
    final err = docFolderNameError(name, folders);
    if (err != null) {
      showOmniToast(context, err);
      return;
    }
    ref.read(docActionsProvider).addFolder(category, name);
    setState(() => _folder = name.trim());
    showOmniToast(context, 'Đã tạo thư mục “${name.trim()}”');
  }

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(docPermsProvider);
    final tabsAsync = ref.watch(docTabsProvider);
    final tabs = tabsAsync.valueOrNull;
    if (tabs == null) {
      return switch (tabsAsync) {
        AsyncError(:final error) => OmniErrorView(
          error: error,
          onRetry: () => ref.invalidate(docTabsProvider),
        ),
        _ => const Padding(
          padding: EdgeInsets.all(OmniSpacing.lg),
          child: OmniSkeletonList(inline: true, height: 56),
        ),
      };
    }
    if (tabs.isEmpty) {
      return OmniEmptyState(
        key: const ValueKey('docs-no-tabs'),
        icon: LucideIcons.fileText,
        title: 'Chưa có tab tài liệu nào',
        message: perms.tabsWrite ? 'Thêm tab ở Quản lý tab.' : null,
        actionLabel: perms.tabsWrite ? 'Thêm tab' : null,
        onAction: perms.tabsWrite
            ? () => pushDocsSub(context, PlanRoutes.docTabsPath)
            : null,
      );
    }
    // Tab đang chọn bị ẩn / chưa chọn → về tab đầu (web `DocumentsPage`).
    final tab = tabs.firstWhere(
      (t) => t.code == _tab,
      orElse: () => tabs.first,
    );
    final counts = ref.watch(docCountsProvider).valueOrNull;
    final docsAsync = ref.watch(businessDocsProvider(tab.code));
    final docs = docsAsync.valueOrNull;
    final folders = docFolders(
      docs ?? const [],
      ref.watch(docExtraFoldersProvider)[tab.code] ?? const [],
    );
    final folder = folders.any((f) => f.name == _folder)
        ? _folder
        : docCommonFolder;
    final rows = docs == null
        ? const <BusinessDoc>[]
        : docsInFolder(docs, folder);
    final bottom = perms.manage
        ? OmniDockLayer.listBottom(context)
        : OmniFabLayer.listBottom(context, hasFab: false);

    final list = RefreshIndicator.adaptive(
      onRefresh: () {
        ref.invalidate(docCountsProvider);
        return ref.refresh(businessDocsProvider(tab.code).future);
      },
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(top: OmniSpacing.sm),
              child: OmniPillFilter(
                key: const ValueKey('docs-tabs'),
                semanticsLabel: 'Tab tài liệu',
                index: tabs.indexOf(tab),
                onChanged: (i) => setState(() {
                  _tab = tabs[i].code;
                  _folder = docCommonFolder;
                }),
                items: [
                  for (final t in tabs)
                    OmniPillFilterItem(
                      t.label,
                      key: ValueKey('docs-tab-${t.code}'),
                      tally: counts?[t.code],
                    ),
                ],
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: SingleChildScrollView(
              key: const ValueKey('docs-folders'),
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(
                OmniSpacing.lg,
                OmniSpacing.xs,
                OmniSpacing.lg,
                0,
              ),
              child: Row(
                children: [
                  for (final f in folders) ...[
                    OmniChoicePill(
                      key: ValueKey('docs-folder-${f.name}'),
                      label: '${f.name} · ${f.count}',
                      selected: f.name == folder,
                      onTap: () => setState(() => _folder = f.name),
                    ),
                    const SizedBox(width: OmniSpacing.sm),
                  ],
                  if (perms.manage)
                    OmniChoicePill(
                      key: const ValueKey('docs-folder-add'),
                      label: 'Thư mục',
                      icon: LucideIcons.plus,
                      selected: false,
                      onTap: () => _newFolder(tab.code, folders),
                    ),
                ],
              ),
            ),
          ),
          ...switch (docsAsync) {
            AsyncError(:final error) when docs == null => [
              SliverFillRemaining(
                hasScrollBody: false,
                child: OmniErrorView(
                  error: error,
                  onRetry: () => ref.invalidate(businessDocsProvider(tab.code)),
                ),
              ),
            ],
            _ when docs == null => [
              const SliverPadding(
                padding: EdgeInsets.all(OmniSpacing.lg),
                sliver: SliverToBoxAdapter(
                  child: OmniSkeletonList(inline: true, height: 56),
                ),
              ),
            ],
            _ when rows.isEmpty => [
              SliverFillRemaining(
                hasScrollBody: false,
                child: docs.isEmpty
                    ? OmniEmptyState(
                        key: const ValueKey('docs-empty'),
                        icon: LucideIcons.paperclip,
                        title: 'Chưa có tệp đính kèm',
                        message: perms.manage ? 'Bấm “Tải lên” để thêm.' : null,
                      )
                    : const OmniEmptyState(
                        key: ValueKey('docs-folder-empty'),
                        icon: LucideIcons.folderOpen,
                        tone: OmniEmptyTone.neutral,
                        title: 'Thư mục trống',
                        message: 'Chạm Tuỳ chọn ở một tệp › Chuyển vào nhóm.',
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
                  itemBuilder: (context, i) => _DocRow(doc: rows[i]),
                ),
              ),
            ],
          },
          SliverPadding(padding: EdgeInsets.only(bottom: bottom)),
        ],
      ),
    );

    final OmniBottomDock? dock = perms.manage
        ? OmniBottomDock(
            key: const ValueKey('docs-dock'),
            action: Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    key: const ValueKey('docs-camera'),
                    onPressed: _busy
                        ? null
                        : () => _upload(tab.code, DocPickSource.camera),
                    icon: const Icon(LucideIcons.camera, size: OmniIconSize.md),
                    label: const Text('Chụp', maxLines: 1),
                  ),
                ),
                const SizedBox(width: OmniSpacing.sm),
                Expanded(
                  child: FilledButton.icon(
                    key: const ValueKey('docs-upload'),
                    onPressed: _busy
                        ? null
                        : () => _upload(tab.code, DocPickSource.files),
                    icon: const Icon(LucideIcons.upload, size: OmniIconSize.md),
                    label: Text(_busy ? 'Đang tải…' : 'Tải lên', maxLines: 1),
                  ),
                ),
              ],
            ),
          )
        : null;

    return OmniDockLayer(body: list, dock: dock);
  }
}

/// Một dòng tài liệu (artifact viec-tai-lieu): ô loại tệp, tên ≤ 2 dòng,
/// `PDF · 290 KB · 06/12` (+ ghi chú), ⋯ mở menu tệp. Chạm = Xem trực tiếp.
class _DocRow extends ConsumerWidget {
  const _DocRow({required this.doc});

  final BusinessDoc doc;

  @override
  Widget build(BuildContext context, WidgetRef ref) => OmniGroupRow(
    key: ValueKey('doc-${doc.id}'),
    icon: doc.isImage ? LucideIcons.image : LucideIcons.fileText,
    title: doc.fileName,
    subtitle: [doc.meta, ?doc.note].join('\n'),
    chevron: false,
    semanticsLabel: [doc.fileName, doc.meta, ?doc.note].join(', '),
    trailing: IconButton(
      key: ValueKey('doc-more-${doc.id}'),
      tooltip: 'Tuỳ chọn: ${doc.fileName}',
      onPressed: () => openDocMenu(context, ref, doc),
      icon: const Icon(LucideIcons.ellipsis, size: OmniIconSize.md),
    ),
    onTap: () => viewDoc(context, doc),
  );
}
