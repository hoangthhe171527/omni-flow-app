import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/files/file_io.dart';
import '../../../core/search/omni_fold.dart';
import '../../../core/sheet/sheet_file.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../application/inventory_providers.dart';
import '../application/kho_catalog_providers.dart';
import '../application/kho_providers.dart';
import '../domain/inventory_format.dart';
import '../domain/kho_models.dart';
import '../routes.dart';
import 'kho_catalog_forms.dart';
import 'widgets/inventory_ui.dart';
import 'widgets/kho_catalog_ui.dart';
import 'widgets/kho_ui.dart';

/// Danh mục hàng (KHO-3, artifact kho-catalog; web `catalog-page.tsx`):
///
/// - Tìm hãng, mã hàng; viên loại hàng thay cây trái của web (số mã của cả
///   nhánh). Chọn một loại: đầu nhóm "Tồn lâu sau N ngày" + "Sửa loại".
/// - Dòng mã: giá lẻ đủ số · sỉ · sàn · "N đang tân trang"; nhãn "Tồn N"
///   (`/kho/stats`). Chạm mở Mã hàng (sửa khi có `kho.settings`).
/// - ⋯: Nhập Excel · Lấy mã từ tồn kho (`kho.settings`) · Xuất Excel ·
///   Loại hàng. Khay "Thêm mã hàng" (`kho.settings`).
class KhoCatalogPage extends ConsumerStatefulWidget {
  const KhoCatalogPage({super.key});

  @override
  ConsumerState<KhoCatalogPage> createState() => _KhoCatalogPageState();
}

class _KhoCatalogPageState extends ConsumerState<KhoCatalogPage> {
  String _q = '';
  String? _kindId;
  bool _busy = false;

  Future<void> _more(BuildContext anchor, bool settings) async {
    final pick = await showKhoMenu(
      anchor,
      [
        if (settings) ...[
          khoMenuEntry('import', LucideIcons.fileUp, 'Nhập Excel'),
          khoMenuEntry('pull', LucideIcons.packageSearch, 'Lấy mã từ tồn kho'),
        ],
        khoMenuEntry(
          'export',
          LucideIcons.fileDown,
          'Xuất Excel',
          enabled: !_busy,
        ),
        khoMenuEntry('kinds', LucideIcons.listTree, 'Loại hàng', divider: true),
      ],
      menuKey: const Key('kho-catalog-more-menu'),
      label: 'Thêm thao tác Danh mục hàng',
    );
    if (pick == null || !mounted) return;
    switch (pick) {
      case 'import':
        await _import();
      case 'pull':
        await showKhoCatalogPullSheet(context);
      case 'export':
        await _export();
      case 'kinds':
        await khoPushSub<void>(context, 'kinds');
    }
  }

  Future<void> _export() async {
    setState(() => _busy = true);
    try {
      final list = await ref.read(khoCatalogActionsProvider).catalogNow();
      final kinds = khoKindsOf(ref);
      final names = {for (final k in kinds) k.id: k.name};
      final file = khoCatalogExportFile(ref.read(khoTodayProvider));
      final done = await ref.read(bytesFileSaverProvider)(
        fileName: file,
        bytes: buildXlsx(
          khoCatalogSheet,
          khoCatalogExcelRows(list, (id) => names[id], kinds: kinds),
        ),
      );
      if (done && mounted) {
        showOmniToast(context, 'Đã lưu $file · ${list.length} mã');
      }
    } on FileAccessError catch (e) {
      if (mounted) showOmniToast(context, e.message);
    } on Object catch (e) {
      if (mounted) showOmniToast(context, InvUi.error(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _import() async {
    final kinds = khoKindsOf(ref);
    await showKhoCatalogSource(context, ref, kinds);
  }

  Future<void> _openCode(KhoCatalogEntry? c, int stock) =>
      openKhoCatalogCode(context, entry: c, stock: stock, defaultKind: _kindId);

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(khoPermsProvider);
    if (!perms.read) {
      return const Scaffold(
        appBar: OmniAppBar(title: 'Danh mục hàng'),
        body: OmniEmptyState(
          key: ValueKey('kho-catalog-denied'),
          icon: LucideIcons.lock,
          tone: OmniEmptyTone.neutral,
          title: 'Chưa có quyền xem Kho',
          message: 'Quản trị cấp quyền ở Cài đặt › Vai trò.',
        ),
      );
    }
    final settings = ref.watch(khoSettingsPermProvider);
    final kinds = khoKindsOf(ref);
    final stats = ref.watch(khoStatsProvider).valueOrNull ?? const KhoStats();
    final res = ref.watch(khoCatalogProvider);
    final all = res.valueOrNull;
    final searched = all == null
        ? null
        : [
            for (final c in all)
              if (omniMatchesAny([c.brand, c.model, c.name], _q)) c,
          ];
    final tree = khoKindTree(kinds);
    final branch = {
      for (final n in tree) n.kind.id: khoKindBranch(kinds, n.kind.id),
    };
    int countIn(String id) =>
        searched?.where((c) => branch[id]!.contains(c.kindId)).length ?? 0;
    final pills = [
      for (final n in tree)
        if (all == null ||
            all.any((c) => branch[n.kind.id]!.contains(c.kindId)))
          n.kind,
    ];
    final kindId = pills.any((k) => k.id == _kindId) ? _kindId : null;
    final shown = searched == null
        ? null
        : [
            for (final c in searched)
              if (kindId == null || branch[kindId]!.contains(c.kindId)) c,
          ];

    final slivers = <Widget>[
      if (pills.isNotEmpty) ...[
        SliverToBoxAdapter(
          child: OmniPillFilter(
            key: const ValueKey('kho-catalog-kinds-pills'),
            padding: EdgeInsets.zero,
            semanticsLabel: 'Loại hàng',
            items: [
              OmniPillFilterItem(
                'Tất cả',
                tally: searched?.length,
                key: const ValueKey('kho-catalog-kind-all'),
              ),
              for (final k in pills)
                OmniPillFilterItem(
                  k.name,
                  tally: countIn(k.id),
                  key: ValueKey('kho-catalog-kind-${k.id}'),
                ),
            ],
            index: kindId == null
                ? 0
                : pills.indexWhere((k) => k.id == kindId) + 1,
            onChanged: (i) =>
                setState(() => _kindId = i == 0 ? null : pills[i - 1].id),
          ),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: OmniGroupSection.gap)),
      ],
      ..._list(res, shown, kinds, kindId, stats, settings),
    ];

    final dock = settings
        ? OmniBottomDock(
            key: const ValueKey('kho-catalog-dock'),
            action: FilledButton(
              key: const ValueKey('kho-catalog-add'),
              onPressed: () => _openCode(null, 0),
              child: const Text('Thêm mã hàng', maxLines: 1),
            ),
          )
        : null;

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: OmniAppBar(
        title: 'Danh mục hàng',
        tabs: OmniPageTabs.of(context, InventoryRoutes.khoCatalog),
        actions: [
          KhoMoreButton(
            key: const ValueKey('kho-catalog-more'),
            onOpen: (a) => _more(a, settings),
          ),
        ],
        bottom: OmniSearchBottom(
          fieldKey: const ValueKey('kho-catalog-search'),
          hint: 'Hãng, mã hàng',
          debounce: Duration.zero,
          onChanged: (v) => setState(() => _q = v),
        ),
      ),
      body: OmniDockLayer(
        dock: dock,
        body: OmniTopBarOverlap.wrap(
          child: Builder(
            builder: (context) {
              final top = OmniTopBarOverlap.of(context);
              return RefreshIndicator(
                edgeOffset: top,
                onRefresh: () async => bumpInventory(ref),
                child: CustomScrollView(
                  key: const ValueKey('kho-catalog-scroll'),
                  physics: const AlwaysScrollableScrollPhysics(),
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  slivers: [
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(
                        OmniSpacing.lg,
                        top + OmniSpacing.xs,
                        OmniSpacing.lg,
                        dock == null
                            ? OmniFabLayer.listBottom(context, hasFab: false)
                            : OmniDockLayer.listBottom(context),
                      ),
                      sliver: SliverMainAxisGroup(slivers: slivers),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  List<Widget> _list(
    AsyncValue<List<KhoCatalogEntry>> res,
    List<KhoCatalogEntry>? shown,
    List<KhoKind> kinds,
    String? kindId,
    KhoStats stats,
    bool settings,
  ) {
    if (shown == null) {
      return [
        SliverToBoxAdapter(
          child: res.hasError
              ? OmniErrorView(
                  error: res.error!,
                  onRetry: () => ref.invalidate(khoCatalogProvider),
                )
              : const InvSkeleton(count: 4, height: 64),
        ),
      ];
    }
    if (shown.isEmpty) {
      return [
        SliverToBoxAdapter(
          child: _q.trim().isNotEmpty || kindId != null
              ? OmniEmptyState.filtered(
                  key: const ValueKey('kho-catalog-empty-filtered'),
                  title: 'Không có mã khớp',
                  onAction: () => setState(() => _kindId = null),
                )
              : const OmniEmptyState(
                  key: ValueKey('kho-catalog-empty'),
                  compact: true,
                  icon: LucideIcons.listTree,
                  title: 'Chưa có mã hàng nào',
                  message:
                      'Thêm mã hàng tay để điền sẵn giá và thông số khi nhập '
                      'hàng.',
                ),
        ),
      ];
    }
    final names = {for (final k in kinds) k.id: k};
    Widget row(KhoCatalogEntry c) {
      final stock = stats.stockOf(c);
      final refurb = stats.refurbOf(c);
      final sub = [
        if (c.ws != null) 'sỉ ${KhoUi.vnd(c.ws)}',
        if (c.floor != null) 'sàn ${KhoUi.vnd(c.floor)}',
        if (refurb > 0)
          '${InventoryFormat.number(refurb)} đang ${Vocab.refurb}',
        if (kindId == null && c.ws == null && c.floor == null)
          ?names[c.kindId]?.name,
      ].join(' · ');
      return OmniMoneyRow(
        key: ValueKey('kho-code-${c.id}'),
        title: c.label,
        amount: c.rt == null ? '—' : KhoUi.vnd(c.rt),
        subtitle: sub.isEmpty ? null : Text(sub),
        subtitleMaxLines: 2,
        status: OmniStatusLabel(label: 'Tồn ${InventoryFormat.number(stock)}'),
        onTap: () => _openCode(c, stock),
      );
    }

    if (kindId != null) {
      final k = names[kindId];
      final title = k == null
          ? 'Mã hàng'
          : k.byQty
          ? '${k.name} · ${shown.length} mã'
          : 'Tồn lâu sau ${khoAgedDaysOf(kinds, kindId)} ngày';
      return [
        OmniSliverGroup(
          key: ValueKey('kho-code-group-$kindId'),
          title: title,
          trailingTitle: settings && k != null
              ? TextButton(
                  key: const ValueKey('kho-catalog-edit-kind'),
                  onPressed: () => showKhoKindSheet(context, kind: k),
                  child: const Text('Sửa loại'),
                )
              : null,
          dividerIndent: 16,
          itemCount: shown.length,
          itemBuilder: (_, n) => row(shown[n]),
        ),
      ];
    }
    final order = {
      for (final (i, n) in khoKindTree(kinds).indexed) n.kind.id: i,
    };
    final groups = <String, List<KhoCatalogEntry>>{};
    for (final c in shown) {
      (groups[c.kindId] ??= []).add(c);
    }
    final keys = groups.keys.toList()
      ..sort((a, b) => (order[a] ?? 999).compareTo(order[b] ?? 999));
    return [
      for (final (gi, key) in keys.indexed) ...[
        if (gi > 0)
          const SliverToBoxAdapter(
            child: SizedBox(height: OmniGroupSection.gap),
          ),
        OmniSliverGroup(
          key: ValueKey('kho-code-group-$key'),
          title: '${names[key]?.name ?? 'Khác'} · ${groups[key]!.length}',
          dividerIndent: 16,
          itemCount: groups[key]!.length,
          itemBuilder: (_, n) => row(groups[key]![n]),
        ),
      ],
    ];
  }
}

// ======================================================= Lấy mã từ tồn

/// Lấy mã từ tồn kho (artifact kho-catalog-pull; web `catalog-pull.tsx`;
/// `GET` rồi `POST /kho/catalog-pull`, `kho.settings`): model có cây trong
/// kho mà danh mục chưa có, chọn sẵn tất cả.
Future<void> showKhoCatalogPullSheet(BuildContext context) =>
    showOmniSheet<void>(
      context: context,
      expand: true,
      builder: (_) => const _PullSheet(),
    );

class _PullSheet extends ConsumerStatefulWidget {
  const _PullSheet();

  @override
  ConsumerState<_PullSheet> createState() => _PullSheetState();
}

class _PullSheetState extends ConsumerState<_PullSheet> {
  final _off = <String>{};
  bool _saving = false;

  Future<void> _submit(List<String> keys) async {
    if (_saving || keys.isEmpty) return;
    setState(() => _saving = true);
    try {
      final n = await ref.read(khoCatalogActionsProvider).pullCatalog(keys);
      if (!mounted) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      Navigator.of(context).pop();
      showOmniToast(
        null,
        'Đã thêm ${InventoryFormat.number(n)} mã vào danh mục',
        messenger: messenger,
      );
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      InvUi.toast(context, InvUi.error(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final res = ref.watch(khoCatalogPullProvider);
    final rows = res.valueOrNull;
    final kinds = khoKindsOf(ref);
    final kindName = {for (final k in kinds) k.id: k.name};
    final keys = [
      for (final r in rows ?? const <KhoPullCandidate>[])
        if (!_off.contains(r.key)) r.key,
    ];
    final total = rows?.length ?? 0;
    return OmniSheetBody(
      header: OmniSheetHeader(
        title: 'Lấy mã từ tồn kho',
        subtitle: rows == null || rows.isEmpty
            ? null
            : 'đã chọn ${keys.length} / $total model',
        trailing: rows == null || rows.isEmpty
            ? null
            : OmniSheetTextAction(
                label: keys.length == total ? 'Bỏ chọn' : 'Chọn tất cả',
                onPressed: () => setState(() {
                  if (keys.length == total) {
                    _off.addAll(rows.map((r) => r.key));
                  } else {
                    _off.clear();
                  }
                }),
              ),
      ),
      footer: rows == null || rows.isEmpty
          ? null
          : FilledButton(
              key: const ValueKey('kho-pull-submit'),
              onPressed: keys.isEmpty || _saving ? null : () => _submit(keys),
              child: Text(
                _saving
                    ? 'Đang thêm…'
                    : 'Thêm ${keys.length} model vào danh mục',
                maxLines: 1,
              ),
            ),
      children: [
        if (rows == null)
          res.hasError
              ? OmniErrorView(
                  error: res.error!,
                  onRetry: () => ref.invalidate(khoCatalogPullProvider),
                )
              : const InvSkeleton(count: 3, height: 56)
        else if (rows.isEmpty)
          const OmniEmptyState(
            key: ValueKey('kho-pull-none'),
            compact: true,
            icon: LucideIcons.circleCheck,
            title: 'Mọi model trong tồn kho đã có trong danh mục.',
          )
        else ...[
          OmniGroupSection(
            key: const ValueKey('kho-pull-list'),
            footer: 'Giá theo ${Vocab.unit} về gần nhất',
            children: [
              for (final r in rows)
                OmniGroupRow(
                  key: ValueKey('kho-pull-${r.key}'),
                  leading: OmniCheckMark(checked: !_off.contains(r.key)),
                  title: r.name,
                  subtitle: [
                    ?kindName[r.kindId],
                    ?r.size,
                    if (r.pedal != null && r.pedal!.isNotEmpty)
                      '${r.pedal} pedal',
                    '${InventoryFormat.number(r.units)} ${Vocab.unit}',
                  ].join(' · '),
                  value: r.rt == null ? '—' : KhoUi.vnd(r.rt),
                  chevron: false,
                  onTap: () => setState(() {
                    if (!_off.remove(r.key)) _off.add(r.key);
                  }),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

// ======================================================= Nhập Excel

/// Nguồn nhập danh mục (artifact kho-catalog-src): Dán từ Excel / Chọn tệp
/// (.xlsx · .xls · .csv) · cột đọc được · tệp mẫu. Đọc xong mở màn xem trước
/// (kho-catalog-import).
Future<void> showKhoCatalogSource(
  BuildContext context,
  WidgetRef ref,
  List<KhoKind> kinds,
) async {
  final pick = await showOmniSheet<String>(
    context: context,
    builder: (sheet) => OmniSheetBody(
      header: const OmniSheetHeader(
        title: 'Nhập Excel',
        subtitle: 'Danh mục hàng',
      ),
      children: [
        OmniGroupSection(
          children: [
            OmniGroupRow(
              key: const ValueKey('kho-cat-src-paste'),
              icon: LucideIcons.clipboardPaste,
              title: 'Dán từ Excel',
              subtitle: 'Từ bảng tính',
              onTap: () => Navigator.of(sheet).pop('paste'),
            ),
            OmniGroupRow(
              key: const ValueKey('kho-cat-src-file'),
              icon: LucideIcons.fileSpreadsheet,
              title: 'Chọn tệp',
              subtitle: '.xlsx · .xls · .csv',
              onTap: () => Navigator.of(sheet).pop('file'),
            ),
          ],
        ),
        const SizedBox(height: OmniGroupSection.sheetGap),
        OmniGroupSection(
          footer:
              'Bắt buộc có Mã hàng và Loại hàng (đúng tên loại đã có). Trùng '
              'Hãng và Mã hàng thì cập nhật, chưa có thì thêm mới.',
          children: [
            OmniGroupRow(
              title: 'Cột đọc được',
              subtitle: [
                for (final c in KhoCatalogCol.values)
                  c.required ? '${c.label} *' : c.label,
              ].join(' · '),
              chevron: false,
            ),
            OmniGroupRow(
              key: const ValueKey('kho-cat-src-template'),
              title: 'Tệp mẫu',
              trailing: Text(
                'Tải về',
                style: OmniType.body.copyWith(
                  color: Theme.of(sheet).colorScheme.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              chevron: false,
              onTap: () => Navigator.of(sheet).pop('template'),
            ),
          ],
        ),
      ],
    ),
  );
  if (!context.mounted || pick == null) return;
  switch (pick) {
    case 'template':
      try {
        final ok = await ref.read(bytesFileSaverProvider)(
          fileName: khoCatalogTemplateFile,
          bytes: buildXlsxTable(khoCatalogSheet, khoCatalogTemplateTable()),
        );
        if (ok && context.mounted) {
          showOmniToast(context, 'Đã lưu $khoCatalogTemplateFile');
        }
      } on FileAccessError catch (e) {
        if (context.mounted) showOmniToast(context, e.message);
      }
    case 'paste':
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      final raw = data?.text ?? '';
      if (!context.mounted) return;
      if (raw.trim().isEmpty) {
        showOmniToast(
          context,
          'Chưa có bảng trong bộ nhớ tạm. Chép các ô trong Excel rồi bấm Dán.',
        );
        return;
      }
      await _preview(
        context,
        ref,
        'Dán từ bảng tính',
        readDelimitedText(raw, tab: true),
        kinds,
      );
    case 'file':
      try {
        final f = await ref.read(bytesFilePickerProvider)(
          extensions: sheetFileExtensions,
        );
        if (f == null || !context.mounted) return;
        await _preview(
          context,
          ref,
          f.name,
          readSheetFile(f.name, f.bytes),
          kinds,
        );
      } on SheetLegacyXlsException {
        if (context.mounted) {
          showOmniToast(
            context,
            'Tệp .xls đời cũ chưa đọc được trên điện thoại. Lưu lại dạng '
            '.xlsx rồi chọn lại.',
          );
        }
      } on FileAccessError catch (e) {
        if (context.mounted) showOmniToast(context, e.message);
      } on Object {
        if (context.mounted) {
          showOmniToast(context, 'Không đọc được tệp này.');
        }
      }
  }
}

Future<void> _preview(
  BuildContext context,
  WidgetRef ref,
  String source,
  SheetData sheet,
  List<KhoKind> kinds,
) async {
  final List<KhoCatalogEntry> existing;
  try {
    existing = await ref.read(khoCatalogActionsProvider).catalogNow();
  } on Object catch (e) {
    if (context.mounted) showOmniToast(context, InvUi.error(e));
    return;
  }
  if (!context.mounted) return;
  final parsed = khoParseCatalogSheet(
    sheet.rows,
    kinds: kinds,
    existing: existing,
    firstLine: sheet.firstLine,
  );
  if (!parsed.headerFound) {
    showOmniToast(context, 'Chưa thấy dòng tiêu đề có cột Mã hàng.');
    return;
  }
  await openKhoCatalogImport(context, source: source, parsed: parsed);
}
