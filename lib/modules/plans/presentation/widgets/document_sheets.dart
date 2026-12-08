import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/error/app_exception.dart';
import '../../../../core/files/file_io.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../../team/application/team_providers.dart';
import '../../application/work_documents_providers.dart';
import '../../domain/work_documents.dart';
import '../../routes.dart';
import 'doc_file_picking.dart';
import 'work_pickers.dart' show WorkErrorLine;

/// Mở màn con của Tài liệu. Từ màn gốc (`/work/documents`) đẩy `<gốc>/sub`;
/// từ một màn con ([fromChild], vd Xem trực tiếp) đẩy màn ANH EM — vẫn trong
/// nhánh tab nên thanh tab giữ mục "Tài liệu".
Future<T?> pushDocsSub<T extends Object?>(
  BuildContext context,
  String sub, {
  Map<String, String> query = const {},
  bool fromChild = false,
}) {
  var base = GoRouterState.of(context).matchedLocation;
  if (base.endsWith('/')) base = base.substring(0, base.length - 1);
  if (fromChild) base = base.substring(0, base.lastIndexOf('/'));
  final uri = Uri(
    path: '$base/$sub',
    queryParameters: query.isEmpty ? null : query,
  );
  return GoRouter.of(context).push<T>(uri.toString());
}

/// Xem trực tiếp một tài liệu (artifact viec-tl-xem).
Future<void> viewDoc(
  BuildContext context,
  BusinessDoc doc, {
  bool fromChild = false,
}) => pushDocsSub(
  context,
  PlanRoutes.docViewPath,
  query: {'id': doc.id, 'tab': doc.category},
  fromChild: fromChild,
);

/// "Tải về, chia sẻ": tải nội dung (có xác thực) rồi mở hộp "Lưu vào…" của
/// máy (web: tải xuống).
Future<void> saveDoc(
  BuildContext context,
  WidgetRef ref,
  BusinessDoc doc,
) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    final bytes = await ref.read(docBytesProvider(doc.id).future);
    final saved = await ref.read(bytesFileSaverProvider)(
      fileName: doc.fileName,
      bytes: bytes,
    );
    if (saved) showOmniToast(null, 'Đã lưu tệp.', messenger: messenger);
  } on FileAccessError catch (e) {
    showOmniToast(null, e.message, messenger: messenger);
  } on Object catch (e) {
    showOmniToast(
      null,
      humanError(e, fallback: 'Không tải được tệp'),
      messenger: messenger,
    );
  }
}

enum _DocAction { view, save, replace, move, note, history, delete }

/// ⋯ của một tài liệu (artifact viec-tl-menu; web `AttachmentsPanel` hàng
/// nút của tệp): Xem trực tiếp · Tải về, chia sẻ · Thay file mới · Chuyển vào
/// nhóm · Ghi chú · Lịch sử file · Xoá (hỏi lại — tệp bị xoá hẳn). Nút ghi chỉ
/// khi có `crm.customers.update`; Lịch sử khi xem được nhật ký.
Future<void> openDocMenu(
  BuildContext context,
  WidgetRef ref,
  BusinessDoc doc, {
  bool inViewer = false,
}) async {
  final perms = ref.read(docPermsProvider);
  final action = await showOmniSheet<_DocAction>(
    context: context,
    builder: (sheet) =>
        _DocMenuSheet(doc: doc, perms: perms, inViewer: inViewer),
  );
  if (action == null || !context.mounted) return;
  switch (action) {
    case _DocAction.view:
      await viewDoc(context, doc);
    case _DocAction.save:
      await saveDoc(context, ref, doc);
    case _DocAction.replace:
      await _replace(context, ref, doc);
    case _DocAction.move:
      await showOmniSheet<void>(
        context: context,
        builder: (_) => _MoveSheet(doc: doc),
      );
    case _DocAction.note:
      await showOmniSheet<void>(
        context: context,
        builder: (_) => _NoteSheet(doc: doc),
      );
    case _DocAction.history:
      await pushDocsSub(
        context,
        PlanRoutes.docHistoryPath,
        query: {'id': doc.id, 'name': doc.fileName},
        fromChild: inViewer,
      );
    case _DocAction.delete:
      await _delete(context, ref, doc, inViewer: inViewer);
  }
}

Future<void> _replace(
  BuildContext context,
  WidgetRef ref,
  BusinessDoc doc,
) async {
  final files = await pickUploads(
    context,
    ref,
    DocPickSource.files,
    maxBytes: docMaxBytes,
    multiple: false,
  );
  if (files.isEmpty || !context.mounted) return;
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    await ref.read(docActionsProvider).replace(doc, files.first);
    showOmniToast(null, 'Đã thay file mới', messenger: messenger);
  } on Object catch (e) {
    showOmniToast(
      null,
      humanError(e, fallback: 'Lỗi thay file'),
      messenger: messenger,
    );
  }
}

Future<void> _delete(
  BuildContext context,
  WidgetRef ref,
  BusinessDoc doc, {
  required bool inViewer,
}) async {
  final ok = await showOmniConfirm(
    context: context,
    title: 'Xoá tệp “${doc.fileName}”?',
    message: 'Tệp bị xoá hẳn khỏi máy chủ, không khôi phục được.',
    confirmLabel: 'Xoá',
    destructive: true,
  );
  if (!ok || !context.mounted) return;
  final messenger = ScaffoldMessenger.maybeOf(context);
  final router = GoRouter.of(context);
  try {
    await ref.read(docActionsProvider).delete(doc);
    showOmniToast(null, 'Đã xoá tệp.', messenger: messenger);
    if (inViewer && router.canPop()) router.pop();
  } on Object catch (e) {
    showOmniToast(null, humanError(e), messenger: messenger);
  }
}

class _DocMenuSheet extends ConsumerWidget {
  const _DocMenuSheet({
    required this.doc,
    required this.perms,
    required this.inViewer,
  });

  final BusinessDoc doc;
  final DocPerms perms;
  final bool inViewer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final who = doc.uploadedBy == null
        ? null
        : ref.watch(teamUserNameProvider(doc.uploadedBy!)).valueOrNull;
    final at = doc.updatedAt ?? doc.createdAt;
    void pick(_DocAction a) => Navigator.of(context).pop(a);
    return OmniSheetBody(
      key: const ValueKey('doc-menu'),
      header: OmniSheetHeader(
        title: doc.fileName,
        subtitle: [
          formatBytes(doc.size),
          ?who,
          if (at != null) Formatters.dayMonth(at),
          doc.folderName,
        ].where((s) => s.isNotEmpty).join(' · '),
      ),
      children: [
        OmniGroupSection(
          dividerIndent: 54,
          children: [
            if (!inViewer)
              OmniGroupRow(
                key: const ValueKey('doc-act-view'),
                icon: LucideIcons.eye,
                title: 'Xem trực tiếp',
                chevron: false,
                onTap: () => pick(_DocAction.view),
              ),
            OmniGroupRow(
              key: const ValueKey('doc-act-save'),
              icon: LucideIcons.share,
              title: 'Tải về, chia sẻ',
              chevron: false,
              onTap: () => pick(_DocAction.save),
            ),
            if (perms.manage) ...[
              OmniGroupRow(
                key: const ValueKey('doc-act-replace'),
                icon: LucideIcons.refreshCw,
                title: 'Thay file mới',
                value: 'giữ ghi chú, nhóm',
                chevron: false,
                onTap: () => pick(_DocAction.replace),
              ),
              OmniGroupRow(
                key: const ValueKey('doc-act-move'),
                icon: LucideIcons.folderInput,
                title: 'Chuyển vào nhóm',
                value: doc.folderName,
                chevron: false,
                onTap: () => pick(_DocAction.move),
              ),
              OmniGroupRow(
                key: const ValueKey('doc-act-note'),
                icon: LucideIcons.stickyNote,
                title: doc.note == null ? 'Thêm ghi chú' : 'Sửa ghi chú',
                chevron: false,
                onTap: () => pick(_DocAction.note),
              ),
            ],
            if (perms.history)
              OmniGroupRow(
                key: const ValueKey('doc-act-history'),
                icon: LucideIcons.history,
                title: 'Lịch sử file',
                chevron: false,
                onTap: () => pick(_DocAction.history),
              ),
          ],
        ),
        if (perms.manage)
          OmniGroupSection(
            children: [
              OmniGroupRow(
                key: const ValueKey('doc-act-delete'),
                icon: LucideIcons.trash2,
                title: 'Xoá',
                destructive: true,
                onTap: () => pick(_DocAction.delete),
              ),
            ],
          ),
      ],
    );
  }
}

/// "Chuyển vào nhóm" (artifact viec-tl-nhom; web menu chuyển nhóm + thư mục
/// mới + xoá thư mục trống): chọn nhóm, tạo thư mục mới, xoá thư mục trống.
class _MoveSheet extends ConsumerStatefulWidget {
  const _MoveSheet({required this.doc});

  final BusinessDoc doc;

  @override
  ConsumerState<_MoveSheet> createState() => _MoveSheetState();
}

class _MoveSheetState extends ConsumerState<_MoveSheet> {
  late String _selected = widget.doc.folderName;
  final _name = TextEditingController();
  String? _nameError;
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  List<DocFolder> _folders() {
    final cat = widget.doc.category;
    final docs =
        ref.watch(businessDocsProvider(cat)).valueOrNull ?? [widget.doc];
    return docFolders(docs, ref.watch(docExtraFoldersProvider)[cat] ?? []);
  }

  void _create(List<DocFolder> folders) {
    final err = docFolderNameError(_name.text, folders);
    if (err != null) {
      setState(() => _nameError = err);
      return;
    }
    final name = _name.text.trim();
    ref.read(docActionsProvider).addFolder(widget.doc.category, name);
    _name.clear();
    setState(() {
      _nameError = null;
      _selected = name;
    });
  }

  Future<void> _move() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.maybeOf(context);
    final navigator = Navigator.of(context);
    try {
      await ref.read(docActionsProvider).move(widget.doc, _selected);
      showOmniToast(
        null,
        _selected == docCommonFolder
            ? 'Đã chuyển về Chung'
            : 'Đã chuyển vào “$_selected”',
        messenger: messenger,
      );
      navigator.pop();
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e is ValidationException
            ? (e.firstFor('folder') ?? humanError(e))
            : humanError(e, fallback: 'Lỗi chuyển nhóm');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final folders = _folders();
    final danger = OmniColors.dangerTextOf(context);
    final same = _selected == widget.doc.folderName;
    return OmniSheetBody(
      key: const ValueKey('doc-move-sheet'),
      header: const OmniSheetHeader(title: 'Chuyển vào nhóm'),
      footer: FilledButton(
        key: const ValueKey('doc-move-save'),
        onPressed: _busy || same ? null : _move,
        child: Text(
          'Chuyển vào $_selected',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      children: [
        OmniGroupSection(
          dividerIndent: 54,
          children: [
            for (final f in folders)
              OmniGroupRow(
                key: ValueKey('doc-folder-${f.name}'),
                icon: LucideIcons.folder,
                title: f.name,
                selected: f.name == _selected,
                value: f.count > 0 && f.name != _selected ? '${f.count}' : null,
                trailing:
                    f.count == 0 &&
                        f.name != docCommonFolder &&
                        f.name != _selected
                    ? TextButton(
                        key: ValueKey('doc-folder-del-${f.name}'),
                        onPressed: () {
                          ref
                              .read(docActionsProvider)
                              .removeFolder(widget.doc.category, f.name);
                          showOmniToast(
                            context,
                            'Đã xoá thư mục trống “${f.name}”',
                          );
                        },
                        style: TextButton.styleFrom(foregroundColor: danger),
                        child: const Text('Xoá · trống', maxLines: 1),
                      )
                    : null,
                chevron: false,
                onTap: () => setState(() => _selected = f.name),
              ),
          ],
        ),
        OmniGroupSection(
          children: [
            OmniGroupField(
              key: const ValueKey('doc-folder-new-field'),
              label: 'Thư mục mới',
              error: _nameError,
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const ValueKey('doc-folder-new'),
                      controller: _name,
                      maxLength: docFolderMax,
                      textInputAction: TextInputAction.done,
                      onSubmitted: (_) => _create(folders),
                      style: OmniType.body,
                      decoration: omniBareDecoration(
                        const InputDecoration(
                          hintText: 'Tên thư mục mới',
                          counterText: '',
                        ),
                      ),
                    ),
                  ),
                  TextButton(
                    key: const ValueKey('doc-folder-create'),
                    onPressed: () => _create(folders),
                    child: const Text('Tạo', maxLines: 1),
                  ),
                ],
              ),
            ),
          ],
        ),
        if (_error != null) WorkErrorLine(text: _error!),
      ],
    );
  }
}

/// "Ghi chú" của một tệp (artifact viec-tl-ghi-chu; web sửa ghi chú tại
/// chỗ): rỗng = xoá ghi chú (`note: ''`, API đặt null). 422 dưới ô.
class _NoteSheet extends ConsumerStatefulWidget {
  const _NoteSheet({required this.doc});

  final BusinessDoc doc;

  @override
  ConsumerState<_NoteSheet> createState() => _NoteSheetState();
}

class _NoteSheetState extends ConsumerState<_NoteSheet> {
  late final _note = TextEditingController(text: widget.doc.note ?? '');
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _save(String text) async {
    final next = text.trim();
    final navigator = Navigator.of(context);
    if (next == (widget.doc.note ?? '')) {
      navigator.pop();
      return;
    }
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      await ref.read(docActionsProvider).saveNote(widget.doc, next);
      showOmniToast(
        null,
        next.isEmpty ? 'Đã xoá ghi chú' : 'Đã lưu ghi chú',
        messenger: messenger,
      );
      navigator.pop();
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e is ValidationException
            ? (e.firstFor('note') ?? humanError(e))
            : humanError(e, fallback: 'Lỗi lưu ghi chú');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final at = widget.doc.updatedAt;
    final had = widget.doc.note != null;
    final save = FilledButton(
      key: const ValueKey('doc-note-save'),
      onPressed: _busy ? null : () => _save(_note.text),
      child: const Text('Lưu', maxLines: 1),
    );
    return OmniSheetBody(
      key: const ValueKey('doc-note-sheet'),
      header: OmniSheetHeader(
        title: 'Ghi chú',
        subtitle: had && at != null
            ? 'Cập nhật ${Formatters.dayMonth(at)}'
            : widget.doc.fileName,
      ),
      footer: had
          ? Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    key: const ValueKey('doc-note-clear'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: OmniColors.dangerTextOf(context),
                    ),
                    onPressed: _busy ? null : () => _save(''),
                    child: const Text('Xoá ghi chú', maxLines: 1),
                  ),
                ),
                const SizedBox(width: OmniSpacing.sm),
                Expanded(child: save),
              ],
            )
          : save,
      children: [
        OmniGroupSection(
          children: [
            OmniGroupField(
              key: const ValueKey('doc-note-field'),
              label: 'Ghi chú',
              error: _error,
              child: TextField(
                key: const ValueKey('doc-note'),
                controller: _note,
                enabled: !_busy,
                minLines: 3,
                maxLines: 6,
                maxLength: docNoteMax,
                style: OmniType.body,
                decoration: omniBareDecoration(
                  const InputDecoration(
                    hintText: 'Ghi chú: file này mới ở đoạn nào…',
                    counterText: '',
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
