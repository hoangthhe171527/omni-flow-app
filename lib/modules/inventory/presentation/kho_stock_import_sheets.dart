part of 'kho_stock_import_page.dart';

/// Một lượt trong Lịch sử nhập: tệp · số cây · giờ · số phiếu · số chiếc ·
/// trạng thái.
class _HistoryRow extends StatelessWidget {
  const _HistoryRow({super.key, required this.run, this.onTap});

  final KhoImport run;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final r = run;
    final at = DateTime.tryParse(r.createdAt ?? '');
    final undone = DateTime.tryParse(r.undoneAt ?? '');
    final status = undone != null
        ? OmniStatusLabel(label: 'Đã hoàn tác ${Formatters.dayMonth(undone)}')
        : r.status == 'failed'
        ? const OmniStatusLabel(label: 'Lỗi khi nhập', tone: OmniTone.danger)
        : r.status == 'running'
        ? const OmniStatusLabel(label: 'Đang nhập', tone: OmniTone.info)
        : const OmniStatusLabel(label: 'Hoàn tác được', tone: OmniTone.success);
    return OmniMoneyRow(
      title: (r.fileName ?? '').isEmpty ? 'Không tên' : r.fileName!,
      amount: KhoUi.units(r.units),
      subtitle: Text(
        [
          if (at != null) '${Formatters.dayMonth(at)} ${Formatters.time(at)}',
          '${r.docCodes.length} phiếu',
          if (r.itemQty > 0) KhoUi.pieces(r.itemQty),
        ].join(' · '),
        maxLines: 2,
      ),
      subtitleMaxLines: 2,
      status: status,
      onTap: onTap,
    );
  }
}

/// Hoàn tác một lượt (artifact kho-import-undo; web `history.tsx`): Xoá cây ·
/// Xoá hàng mới · Huỷ phiếu; "Loại và kho đã tạo mới vẫn giữ". Máy chủ chặn
/// (422 `blocked`) → liệt kê cây / hàng đã có giao dịch. Pop `undone` khi
/// xong, `download` khi chọn tải dòng không nhập.
class _UndoSheet extends ConsumerStatefulWidget {
  const _UndoSheet({required this.run});

  final KhoImport run;

  @override
  ConsumerState<_UndoSheet> createState() => _UndoSheetState();
}

class _UndoSheetState extends ConsumerState<_UndoSheet> {
  bool _busy = false;
  String? _error;
  List<KhoImportBlocked> _blocked = const [];

  Future<void> _undo() async {
    setState(() {
      _busy = true;
      _error = null;
      _blocked = const [];
    });
    try {
      await ref.read(khoInboundActionsProvider).undoImport(widget.run.id);
      if (mounted) Navigator.of(context).pop('undone');
    } on ValidationException catch (e) {
      if (!mounted) return;
      final raw = e.data is Map ? (e.data as Map)['blocked'] : null;
      setState(() {
        _busy = false;
        _error = e.errors.values.expand((v) => v).firstOrNull ?? e.message;
        _blocked = [
          if (raw is List)
            for (final b in raw.whereType<Map>())
              (
                serial: '${b['serial'] ?? ''}',
                model: '${b['model'] ?? ''}',
                message: '${b['message'] ?? b['reason'] ?? ''}',
              ),
        ];
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = InvUi.error(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.run;
    final at = DateTime.tryParse(r.createdAt ?? '');
    final sub = [
      if (at != null) '${Formatters.dayMonth(at)} ${Formatters.time(at)}',
      (r.fileName ?? '').isEmpty ? 'Không tên' : r.fileName!,
    ].join(' · ');
    final scheme = Theme.of(context).colorScheme;
    return OmniSheetBody(
      header: OmniSheetHeader(
        title: r.canUndo ? 'Hoàn tác lượt nhập?' : 'Lượt nhập',
        subtitle: sub,
      ),
      footer: r.canUndo
          ? OutlinedButton(
              key: const ValueKey('kho-import-undo'),
              style: OutlinedButton.styleFrom(
                foregroundColor: OmniColors.dangerTextOf(context),
              ),
              onPressed: _busy ? null : _undo,
              child: Text(_busy ? 'Đang hoàn tác…' : 'Hoàn tác', maxLines: 1),
            )
          : null,
      children: [
        OmniGroupSection(
          children: [
            OmniGroupRow(
              title: 'Xoá ${Vocab.unit}',
              value: KhoUi.units(r.units),
              chevron: false,
            ),
            OmniGroupRow(
              title: 'Xoá hàng mới',
              value: KhoUi.pieces(r.itemQty),
              chevron: false,
            ),
            OmniGroupRow(
              title: 'Huỷ phiếu',
              value: '${r.docCodes.length} phiếu',
              subtitle: r.docCodes.join(' · '),
              chevron: false,
            ),
            if (r.notImportedCount > 0)
              OmniGroupRow(
                key: const ValueKey('kho-import-run-download'),
                icon: LucideIcons.download,
                title: 'Tải ${r.notImportedCount} dòng không nhập',
                accent: true,
                chevron: false,
                onTap: _busy
                    ? null
                    : () => Navigator.of(context).pop('download'),
              ),
          ],
        ),
        if (r.canUndo)
          Text(
            'Loại và kho đã tạo mới vẫn giữ',
            style: OmniType.caption.copyWith(color: scheme.onSurfaceVariant),
          ),
        if (_error case final e?)
          OmniBanner(
            key: const ValueKey('kho-import-undo-error'),
            tone: OmniBannerTone.danger,
            title: _blocked.isEmpty ? null : 'Chưa hoàn tác được',
            message: _blocked.isEmpty
                ? e
                : '${_blocked.length} mục của lượt này đã có giao dịch. Gỡ '
                      'giao dịch rồi thử lại.',
          ),
        if (_blocked.isNotEmpty)
          OmniGroupSection(
            key: const ValueKey('kho-import-blocked'),
            children: [
              for (final b in _blocked)
                OmniGroupRow(
                  title: [
                    b.model,
                    b.serial,
                  ].where((s) => s.isNotEmpty).join(' · '),
                  subtitle: b.message,
                  chevron: false,
                ),
            ],
          ),
      ],
    );
  }
}

/// Dán không có dòng tiêu đề (artifact kho-import-cols): chọn cột đầu tiên
/// của vùng dán, xem ô đầu khớp vào cột nào. Trả chỉ số cột trong
/// [KhoImportTemplate.gridKeys].
class _ColsSheet extends StatefulWidget {
  const _ColsSheet({required this.table, required this.template});

  final List<List<String>> table;
  final KhoImportTemplate template;

  @override
  State<_ColsSheet> createState() => _ColsSheetState();
}

class _ColsSheetState extends State<_ColsSheet> {
  int _col = 0;

  @override
  Widget build(BuildContext context) {
    final first = widget.table.firstOrNull ?? const <String>[];
    final t = widget.template;
    return OmniSheetBody(
      header: OmniSheetHeader(
        title: 'Cột đầu tiên là',
        subtitle: '${widget.table.length} dòng · không có tiêu đề',
      ),
      footer: FilledButton(
        key: const ValueKey('kho-import-cols-paste'),
        onPressed: () => Navigator.of(context).pop(_col),
        child: Text('Dán ${widget.table.length} dòng', maxLines: 1),
      ),
      children: [
        OmniPillFilter(
          key: const ValueKey('kho-import-cols-pick'),
          padding: EdgeInsets.zero,
          semanticsLabel: 'Cột đầu tiên',
          items: [
            for (final k in t.gridKeys)
              OmniPillFilterItem(
                t.labelOf(k),
                key: ValueKey('kho-import-col-$k'),
              ),
          ],
          index: _col,
          onChanged: (i) => setState(() => _col = i),
        ),
        OmniGroupSection(
          children: [
            for (
              var c = 0;
              c < first.length && _col + c < t.gridKeys.length;
              c++
            )
              OmniGroupRow(
                title: first[c].trim().isEmpty ? '(trống)' : first[c].trim(),
                value: t.labelOf(t.gridKeys[_col + c]),
                chevron: false,
              ),
          ],
        ),
      ],
    );
  }
}

/// Sửa một dòng tại chỗ (artifact kho-import-edit): Loại hàng · Hãng · Model
/// · Serial · Giá vốn · Giá lẻ; "Màu, size, pedal, lô, Yên, sỉ" mở thêm sáu
/// ô. Cột tệp khác (Kho, Số lượng, Ngày về kho…) đi theo dòng không đổi.
class _RowSheet extends StatefulWidget {
  const _RowSheet({
    required this.row,
    required this.template,
    required this.kinds,
    required this.title,
    this.issue,
  });

  final KhoImportRow row;
  final KhoImportTemplate template;
  final List<String> kinds;
  final String title;
  final String? issue;

  @override
  State<_RowSheet> createState() => _RowSheetState();
}

class _RowSheetState extends State<_RowSheet> {
  static const _main = ['kind', 'brand', 'model', 'serial', 'cost', 'rt'];

  /// Ô mở thêm: màu, size, pedal, thuộc tính mới của loại (Đợt 3c), lô,
  /// Yên, sỉ — theo thứ tự lưới.
  late final List<String> _more = [
    for (final k in widget.template.gridKeys)
      if (!_main.contains(k)) k,
  ];

  late final Map<String, TextEditingController> _c = {
    for (final k in [..._main, ..._more])
      k: TextEditingController(
        text: khoImportMoneyKey(k)
            ? khoMoneyText(khoCellMoney(widget.row[k]))
            : (widget.row[k] ?? '').toString(),
      ),
  };
  bool _open = false;

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  KhoImportRow get _row {
    var r = {...widget.row};
    for (final e in _c.entries) {
      r = khoSetCell(r, e.key, e.value.text);
    }
    return r;
  }

  Future<void> _pickKind() async {
    if (widget.kinds.isEmpty) return;
    final r = await showInvOptions<String>(
      context: context,
      title: 'Loại hàng',
      options: [for (final k in widget.kinds) (k, k)],
      selected: _c['kind']!.text,
    );
    if (r?.value != null && mounted) {
      setState(() => _c['kind']!.text = r!.value!);
    }
  }

  Future<void> _scan() async {
    final code = await showOmniBarcodeScanner(
      context,
      title: 'Quét serial',
      manualTitle: 'Nhập serial',
    );
    if (code != null && code.trim().isNotEmpty && mounted) {
      _c['serial']!.text = code.trim();
    }
  }

  Widget _field(String k) {
    final money = khoImportMoneyKey(k);
    return KhoTextField(
      label: widget.template.labelOf(k),
      controller: _c[k]!,
      fieldKey: ValueKey('kho-import-edit-$k'),
      money: money,
      suffix: money ? (k == 'yen' ? '¥' : 'đ') : null,
      required: widget.template.columns.any((c) => c.key == k && c.required),
      trailing: switch (k) {
        'kind' when widget.kinds.isNotEmpty => IconButton(
          key: const ValueKey('kho-import-edit-kind-pick'),
          tooltip: 'Chọn loại hàng',
          onPressed: _pickKind,
          icon: const Icon(LucideIcons.chevronDown, size: OmniIconSize.sm),
        ),
        'serial' => IconButton(
          key: const ValueKey('kho-import-edit-scan'),
          tooltip: 'Quét serial',
          onPressed: _scan,
          icon: const Icon(LucideIcons.scanBarcode, size: OmniIconSize.sm),
        ),
        _ => null,
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final filled = _more.where((k) => _c[k]!.text.trim().isNotEmpty).length;
    return OmniSheetBody(
      header: OmniSheetHeader(title: widget.title, subtitle: widget.issue),
      footer: Row(
        children: [
          Expanded(
            child: OutlinedButton(
              key: const ValueKey('kho-import-edit-delete'),
              style: OutlinedButton.styleFrom(
                foregroundColor: OmniColors.dangerTextOf(context),
              ),
              onPressed: () =>
                  Navigator.of(context).pop((row: null, delete: true)),
              child: const Text('Xoá dòng', maxLines: 1),
            ),
          ),
          const SizedBox(width: OmniSpacing.sm),
          Expanded(
            child: FilledButton(
              key: const ValueKey('kho-import-edit-save'),
              onPressed: () =>
                  Navigator.of(context).pop((row: _row, delete: false)),
              child: const Text('Lưu', maxLines: 1),
            ),
          ),
        ],
      ),
      children: [
        OmniGroupSection(
          dividerIndent: 14,
          children: [for (final k in _main.take(4)) _field(k)],
        ),
        OmniGroupSection(
          dividerIndent: 14,
          children: [
            for (final k in _main.skip(4)) _field(k),
            OmniGroupRow(
              key: const ValueKey('kho-import-edit-more'),
              title: 'Màu, size, pedal, lô, Yên, sỉ',
              value: '$filled/${_more.length}',
              trailing: Icon(
                _open ? LucideIcons.chevronUp : LucideIcons.chevronDown,
                size: OmniIconSize.sm,
              ),
              chevron: false,
              onTap: () => setState(() => _open = !_open),
            ),
            if (_open)
              for (final k in _more) _field(k),
          ],
        ),
      ],
    );
  }
}
