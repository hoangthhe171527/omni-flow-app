part of 'kho_catalog_forms.dart';

// ======================================================= Nhập danh mục

/// Mở màn xem trước nhập danh mục (artifact kho-catalog-import).
Future<void> openKhoCatalogImport(
  BuildContext context, {
  required String source,
  required KhoCatalogImport parsed,
}) => Navigator.of(context).push<void>(
  omniPageRoute(
    context: context,
    fullscreenDialog: true,
    builder: (_) => KhoCatalogImportPage(source: source, parsed: parsed),
  ),
);

/// Kiểm rồi nhập danh mục (web `CatalogImportDialog`): Sẽ nhập N mã · Thêm
/// mới · Cập nhật · Bỏ qua (thiếu Mã hàng, loại không có — KHÔNG tự tạo —,
/// trùng mã dòng trên); nhập từng mã (`POST` / `PUT /kho/catalog`, không có
/// endpoint hàng loạt), tiến độ trên nút.
class KhoCatalogImportPage extends ConsumerStatefulWidget {
  const KhoCatalogImportPage({
    super.key,
    required this.source,
    required this.parsed,
  });

  final String source;
  final KhoCatalogImport parsed;

  @override
  ConsumerState<KhoCatalogImportPage> createState() =>
      _KhoCatalogImportPageState();
}

class _KhoCatalogImportPageState extends ConsumerState<KhoCatalogImportPage> {
  bool _busy = false;
  int _done = 0;

  List<KhoCatalogImportRow> get _rows => widget.parsed.rows;

  Future<void> _run(List<KhoCatalogImportRow> ready) async {
    if (_busy || ready.isEmpty) return;
    setState(() {
      _busy = true;
      _done = 0;
    });
    final r = await ref
        .read(khoCatalogActionsProvider)
        .importCatalog(
          ready,
          onProgress: (n) {
            if (mounted) setState(() => _done = n);
          },
          describe: InvUi.error,
        );
    if (!mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    Navigator.of(context).pop();
    showOmniToast(
      null,
      r.failed.isEmpty
          ? 'Đã nhập ${InventoryFormat.number(r.ok)} mã vào danh mục.'
          : 'Đã nhập ${InventoryFormat.number(r.ok)} mã. '
                '${r.failed.take(3).join(' · ')}',
      messenger: messenger,
    );
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows;
    final skipped = [
      for (final r in rows)
        if (r.skip != null) r,
    ];
    final ready = [
      for (final r in rows)
        if (r.skip == null) r,
    ];
    final created = ready.where((r) => r.isCreate).length;
    final updated = ready.where((r) => r.isUpdate).length;
    final dock = OmniBottomDock(
      key: const ValueKey('kho-cimp-dock'),
      action: FilledButton(
        key: const ValueKey('kho-cimp-run'),
        onPressed: ready.isEmpty || _busy ? null : () => _run(ready),
        child: Text(
          _busy
              ? 'Đang nhập $_done/${ready.length}…'
              : 'Nhập ${InventoryFormat.number(ready.length)} mã',
          maxLines: 1,
        ),
      ),
    );
    final danger = OmniColors.dangerTextOf(context);

    Widget line(KhoCatalogImportRow r, {required bool skip}) {
      final rt = r.body?['rt'];
      final ws = r.body?['ws'];
      final sub = skip
          ? (r.kindText.isEmpty
                ? 'Dòng ${r.line}'
                : 'Dòng ${r.line} · Loại: ${r.kindText}')
          : [
              if (rt is int) 'lẻ ${KhoUi.vnd(rt)}',
              if (ws is int) 'sỉ ${KhoUi.vnd(ws)}',
              if (rt is! int && ws is! int) 'Dòng ${r.line}',
            ].join(' · ');
      return OmniMoneyRow(
        key: ValueKey('kho-cimp-${r.line}'),
        title: r.name.isEmpty ? '${r.brand} · trống'.trim() : r.name,
        subtitle: Text(sub),
        subtitleMaxLines: 2,
        status: skip
            ? OmniStatusLabel(
                label: r.skipLabel,
                tone: r.skip == KhoCatalogSkip.duplicate
                    ? OmniTone.neutral
                    : OmniTone.danger,
              )
            : OmniStatusLabel(
                label: r.isUpdate ? 'Cập nhật' : 'Thêm mới',
                tone: r.isUpdate ? OmniTone.info : OmniTone.neutral,
              ),
      );
    }

    return Scaffold(
      appBar: OmniAppBar(
        title: 'Nhập danh mục',
        subtitle: widget.source,
        close: true,
        showAccount: false,
      ),
      body: OmniDockLayer(
        dock: dock,
        body: CustomScrollView(
          key: const ValueKey('kho-cimp-scroll'),
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                16,
                8,
                16,
                OmniDockLayer.listBottom(context),
              ),
              sliver: SliverMainAxisGroup(
                slivers: [
                  SliverToBoxAdapter(
                    child: OmniTotalCard(
                      key: const ValueKey('kho-cimp-hero'),
                      label: 'Sẽ nhập',
                      trailingLabel:
                          '${InventoryFormat.number(rows.length)} dòng đọc '
                          'được',
                      amount: '${InventoryFormat.number(ready.length)} mã',
                      stats: [
                        OmniTotalStat(
                          value: '${InventoryFormat.number(created)} mã',
                          label: 'Thêm mới',
                        ),
                        OmniTotalStat(
                          value: '${InventoryFormat.number(updated)} mã',
                          label: 'Cập nhật',
                        ),
                        OmniTotalStat(
                          value:
                              '${InventoryFormat.number(skipped.length)} dòng',
                          label: 'Bỏ qua',
                          warning: skipped.isNotEmpty,
                        ),
                      ],
                    ),
                  ),
                  if (rows.isEmpty)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.only(
                          top: OmniGroupSection.gap,
                        ),
                        child: Text(
                          'Tệp không có dòng nào dưới tiêu đề.',
                          style: OmniType.body.copyWith(color: danger),
                        ),
                      ),
                    ),
                  if (skipped.isNotEmpty) ...[
                    const SliverToBoxAdapter(
                      child: SizedBox(height: OmniGroupSection.gap),
                    ),
                    OmniSliverGroup(
                      key: const ValueKey('kho-cimp-skipped'),
                      title: 'Bỏ qua · ${skipped.length}',
                      dividerIndent: 16,
                      itemCount: skipped.length,
                      itemBuilder: (_, n) => line(skipped[n], skip: true),
                    ),
                  ],
                  if (ready.isNotEmpty) ...[
                    const SliverToBoxAdapter(
                      child: SizedBox(height: OmniGroupSection.gap),
                    ),
                    OmniSliverGroup(
                      key: const ValueKey('kho-cimp-ready'),
                      title: 'Sẽ nhập · ${ready.length}',
                      dividerIndent: 16,
                      itemCount: ready.length,
                      itemBuilder: (_, n) => line(ready[n], skip: false),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
