part of 'kho_stock_import_page.dart';

/// Trạng thái và thao tác của luồng Nhập tồn (đọc tệp, dán, kiểm dòng với máy
/// chủ, xem trước, nhập, hoàn tác) + khung danh sách dùng chung các bước.
mixin _KhoImportFlow on ConsumerState<KhoStockImportPage> {
  _Step _step = _Step.source;

  late DateTime _today;

  late DateTime _date;

  // ---------------- bước 1
  List<KhoImportRow> _rows = const [];

  String? _fileName;

  String? _problem;

  _RowsFilter _filter = _RowsFilter.all;

  Map<int, KhoRowVerdict> _verdicts = const {};

  bool _verifying = false;

  String? _verifyError;

  Timer? _verifyTimer;

  int _verifySeq = 0;

  bool _reading = false;

  bool _moreSkipped = false;

  bool _moreValid = false;

  // ---------------- bước 2
  List<KhoImportRow> _submitted = const [];

  KhoImportPreview? _preview;

  bool _previewing = false;

  String? _previewError;

  int _previewSeq = 0;

  Map<String, ({bool? create, String? tracking})> _userKinds = const {};

  Map<String, bool> _userWarehouses = const {};

  String? _batchId;

  bool _committing = false;

  String? _commitError;

  bool _moreOut = false;

  // ---------------- bước 3
  KhoImportResult? _result;

  String get _ymd => InventoryFormat.isoDay(_date);

  List<KhoImportColumn> get _columns =>
      ref.read(khoImportTemplateProvider).valueOrNull?.columns ?? const [];

  int get _maxRows =>
      ref.read(khoImportTemplateProvider).valueOrNull?.maxRows ?? 5000;

  // ============================================================ bước 1

  void _setRows(List<KhoImportRow> rows, {String? fileName}) {
    setState(() {
      _rows = rows;
      if (fileName != null) _fileName = fileName;
      _step = _Step.rows;
    });
    _scheduleVerify();
  }

  /// Gửi máy chủ kiểm các dòng hợp lệ tại máy (serial đã có trong kho, ô
  /// không đọc được) — nửa giây sau lần sửa cuối, như web.
  void _scheduleVerify() {
    _verifyTimer?.cancel();
    _verifyTimer = Timer(const Duration(milliseconds: 500), _verify);
  }

  Future<void> _verify() async {
    final columns = _columns;
    if (columns.isEmpty || _rows.length > _maxRows) return;
    final send = khoRowsToVerify(_rows, khoLocalIssues(_rows, columns));
    if (send.isEmpty) {
      if (mounted) setState(() => _verifying = false);
      return;
    }
    final seq = ++_verifySeq;
    final sigs = {for (final r in send) r['line'] as int: khoRowSig(r)};
    setState(() {
      _verifying = true;
      _verifyError = null;
    });
    try {
      final p = await ref.read(khoInboundActionsProvider).importPreview({
        'rows': send,
        'options': {'date': _ymd},
        'create_kinds': const <Object>[],
        'create_warehouses': const <Object>[],
      });
      if (!mounted || seq != _verifySeq) return;
      setState(() {
        _verifying = false;
        _verdicts = {
          ..._verdicts,
          for (final r in p.rows)
            r.line: (
              status: r.status,
              message: r.message,
              sig: sigs[r.line] ?? '',
            ),
        };
      });
    } on Object catch (e) {
      if (!mounted || seq != _verifySeq) return;
      setState(() {
        _verifying = false;
        _verifyError = InvUi.error(e);
      });
    }
  }

  Future<void> _pickFile() async {
    final columns = _columns;
    if (columns.isEmpty || _reading) return;
    try {
      final f = await ref.read(bytesFilePickerProvider)(
        extensions: sheetFileExtensions,
      );
      if (f == null || !mounted) return;
      setState(() => _reading = true);
      final sheet = readSheetFile(f.name, f.bytes);
      final m = khoMatchColumns(sheet.rows, columns);
      final tab = sheet.name.isEmpty ? 'đầu' : sheet.name;
      if (m.headerIndex == null) {
        setState(() {
          _reading = false;
          _problem =
              'Không thấy dòng tiêu đề ở tab $tab. Dòng tiêu đề phải có tên '
              'cột như tệp mẫu (Loại hàng, Model…).';
        });
        InvUi.toast(context, _problem!);
        return;
      }
      final rows = khoRowsFromTable(sheet.rows, m, firstLine: sheet.firstLine);
      setState(() {
        _reading = false;
        _verdicts = const {};
        _problem = m.missing.isNotEmpty
            ? 'Thiếu cột bắt buộc: ${m.missing.map((c) => c.label).join(', ')}. '
                  'Các dòng thiếu cột bắt buộc bị bỏ qua — sửa từng dòng.'
            : rows.isEmpty
            ? 'Tab $tab không có dòng dữ liệu. Điền từ dòng 2, dưới dòng '
                  'tiêu đề của tệp mẫu.'
            : null;
      });
      _setRows(rows, fileName: f.name);
    } on SheetLegacyXlsException {
      if (!mounted) return;
      setState(() => _reading = false);
      InvUi.toast(
        context,
        'Tệp .xls đời cũ chưa đọc được trên điện thoại. Lưu lại dạng .xlsx '
        'rồi chọn lại.',
      );
    } on FileAccessError catch (e) {
      if (!mounted) return;
      setState(() => _reading = false);
      InvUi.toast(context, e.message);
    } on Object {
      if (!mounted) return;
      setState(() => _reading = false);
      InvUi.toast(context, 'Không đọc được tệp này. Chọn tệp .xlsx hoặc .csv.');
    }
  }

  Future<void> _paste() async {
    final columns = _columns;
    if (columns.isEmpty) return;
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final raw = data?.text ?? '';
    if (!mounted) return;
    if (raw.trim().isEmpty || !khoLooksTabular(raw)) {
      InvUi.toast(
        context,
        'Chưa có bảng trong bộ nhớ tạm. Chép các ô trong Excel rồi bấm Dán.',
      );
      return;
    }
    final table = khoParseClipboard(raw);
    final header = khoPastedHeader(table, columns);
    if (header != null) {
      final r = khoAppendPasted(_rows, table, header);
      _setRows(r.rows, fileName: _fileName ?? 'Dán từ Excel');
      InvUi.toast(context, 'Đã thêm ${r.added} dòng');
      return;
    }
    // Không có dòng tiêu đề: hỏi cột đầu tiên rồi dán theo ô (web
    // `pasteStockCells` từ ô đang chọn).
    final col = await showOmniSheet<int>(
      context: context,
      builder: (_) => _ColsSheet(table: table, template: _template),
    );
    if (col == null || !mounted) return;
    final kept = _rows.where((r) => !khoBlankRow(r)).toList();
    final r = khoPasteCells(
      kept,
      table,
      kept.length,
      col,
      keys: _template.gridKeys,
    );
    _setRows(r.rows, fileName: _fileName ?? 'Dán từ Excel');
    InvUi.toast(context, 'Đã dán ${table.length} dòng');
  }

  KhoImportTemplate get _template =>
      ref.read(khoImportTemplateProvider).valueOrNull ??
      const KhoImportTemplate();

  Future<void> _saveTemplate() async {
    final t = _template;
    if (t.columns.isEmpty) return;
    try {
      final ok = await ref.read(bytesFileSaverProvider)(
        fileName: t.fileName,
        bytes: buildXlsxTable('Tồn kho', t.table()),
      );
      if (ok && mounted) InvUi.toast(context, 'Đã lưu ${t.fileName}');
    } on FileAccessError catch (e) {
      if (mounted) InvUi.toast(context, e.message);
    } on Object {
      if (mounted) InvUi.toast(context, 'Không tải được tệp mẫu');
    }
  }

  Future<void> _editRow(KhoImportRow row, KhoRowIssue? issue, int index) async {
    final meta = ref.read(khoMetaProvider).valueOrNull ?? const KhoMeta();
    final r = await showOmniSheet<({KhoImportRow? row, bool delete})>(
      context: context,
      builder: (_) => _RowSheet(
        row: row,
        issue: issue == null ? null : khoRowIssueText(issue, _indexOf),
        template: _template,
        kinds: [for (final k in meta.kinds) k.name],
        title: 'Dòng $index',
      ),
    );
    if (r == null || !mounted) return;
    final line = row['line'];
    setState(() {
      _rows = r.delete
          ? [
              for (final x in _rows)
                if (x['line'] != line) x,
            ]
          : [for (final x in _rows) x['line'] == line ? r.row! : x];
    });
    _scheduleVerify();
  }

  void _addRow() {
    final row = <String, Object?>{'line': khoNextLine(_rows)};
    setState(() => _rows = [..._rows, row]);
    _editRow(row, null, _rows.length);
  }

  int _indexOf(int line) {
    final i = _rows.indexWhere((r) => r['line'] == line);
    return i < 0 ? line : i + 1;
  }

  Future<void> _rowsMore(BuildContext anchor) async {
    final pick = await showKhoMenu(
      anchor,
      [
        khoMenuEntry('clear', LucideIcons.trash2, 'Xoá hết', destructive: true),
        khoMenuEntry('template', LucideIcons.download, 'Tải tệp mẫu'),
      ],
      menuKey: const Key('kho-import-rows-menu'),
      label: 'Thêm thao tác dòng nhập',
    );
    if (!mounted) return;
    switch (pick) {
      case 'clear':
        final ok = await showOmniConfirm(
          context: context,
          title: 'Xoá hết ${_rows.length} dòng?',
          message: 'Các dòng đã dán hoặc đọc từ tệp sẽ mất.',
          confirmLabel: 'Xoá hết',
          destructive: true,
        );
        if (ok && mounted) {
          setState(() {
            _rows = const [];
            _fileName = null;
            _problem = null;
            _verdicts = const {};
            _step = _Step.source;
          });
        }
      case 'template':
        await _saveTemplate();
    }
  }

  Future<void> _pickDate() async {
    final d = await pickOmniDate(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: _today,
      helpText: 'Ngày phiếu',
    );
    if (d == null || !mounted) return;
    setState(() => _date = DateTime(d.year, d.month, d.day));
    if (_step == _Step.check) {
      _batchId = null;
      _runPreview();
    }
  }

  // ============================================================ bước 2

  void _toCheck(List<KhoImportRow> valid) {
    setState(() {
      _submitted = valid;
      _step = _Step.check;
      _userKinds = const {};
      _userWarehouses = const {};
      _batchId = null;
      _commitError = null;
      _moreOut = false;
    });
    _runPreview();
  }

  Future<void> _runPreview() async {
    final seq = ++_previewSeq;
    setState(() {
      _previewing = true;
      _previewError = null;
    });
    try {
      final p = await ref.read(khoInboundActionsProvider).importPreview({
        'rows': _submitted,
        'options': {'date': _ymd},
        'create_kinds': [
          for (final e in _userKinds.entries)
            if (e.value.tracking != null)
              {'name': e.key, 'tracking': e.value.tracking},
        ],
        'create_warehouses': const <Object>[],
      });
      if (!mounted || seq != _previewSeq) return;
      setState(() {
        _preview = p;
        _previewing = false;
      });
    } on Object catch (e) {
      if (!mounted || seq != _previewSeq) return;
      setState(() {
        _previewing = false;
        _previewError = InvUi.error(e);
      });
    }
  }

  KhoCreateChoices _choices(KhoImportPreview p) => KhoCreateChoices.of(
    p,
    userKinds: _userKinds,
    userWarehouses: _userWarehouses,
  );

  void _setKind(String name, {bool? create, String? tracking}) {
    final cur = _userKinds[name];
    setState(() {
      _userKinds = {
        ..._userKinds,
        name: (
          create: create ?? cur?.create,
          tracking: tracking ?? cur?.tracking,
        ),
      };
      _batchId = null;
    });
    // Đổi kiểu theo dõi → máy chủ phân loại lại dòng.
    if (tracking != null) _runPreview();
  }

  Future<void> _commit(KhoImportPreview p) async {
    if (_committing) return;
    final choices = _choices(p);
    // Một mã lượt cho mỗi bộ đầu vào: bấm lại (mạng chập chờn) không nhập
    // hai lần; đổi tệp / ngày / lựa chọn → mã mới.
    _batchId ??= newIdempotencyKey();
    setState(() {
      _committing = true;
      _commitError = null;
    });
    try {
      final r = await ref.read(khoInboundActionsProvider).importCommit({
        'rows': _submitted,
        'options': {'date': _ymd},
        ...choices.bodies(p),
        'client_batch_id': _batchId,
        'file_name': khoImportFileName(_fileName),
      });
      if (!mounted) return;
      setState(() {
        _committing = false;
        _result = r;
        _step = _Step.done;
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _committing = false;
        _commitError = InvUi.error(e);
      });
    }
  }

  Future<void> _shareNotImported(
    List<({int line, String model, String serial, String message})> lines,
  ) async {
    if (lines.isEmpty) return;
    final inputs = {for (final r in _rows) r['line'] as int: r};
    try {
      final ok = await ref.read(bytesFileSaverProvider)(
        fileName: 'dong-khong-nhap.xlsx',
        bytes: buildXlsx(
          'Dòng không nhập',
          khoNotImportedRows(lines, inputs, _template.columns),
        ),
      );
      if (ok && mounted) InvUi.toast(context, 'Đã lưu dong-khong-nhap.xlsx');
    } on FileAccessError catch (e) {
      if (mounted) InvUi.toast(context, e.message);
    } on Object {
      if (mounted) InvUi.toast(context, 'Không xuất được tệp Excel');
    }
  }

  void _reset() => setState(() {
    _rows = const [];
    _fileName = null;
    _problem = null;
    _verdicts = const {};
    _submitted = const [];
    _preview = null;
    _result = null;
    _batchId = null;
    _step = _Step.source;
  });

  void _back() {
    switch (_step) {
      case _Step.source || _Step.done:
        Navigator.of(context).maybePop();
      case _Step.rows:
        setState(() => _step = _Step.source);
      case _Step.check:
        setState(() => _step = _Step.rows);
    }
  }

  Widget _list(List<Widget> sections, {OmniBottomDock? dock, Key? key}) =>
      OmniDockLayer(
        dock: dock,
        body: ListView(
          key: key,
          padding: EdgeInsets.fromLTRB(
            OmniSpacing.lg,
            OmniSpacing.sm,
            OmniSpacing.lg,
            dock == null
                ? OmniFabLayer.listBottom(context, hasFab: false)
                : OmniDockLayer.listBottom(
                    context,
                    rows: dock.extra.isEmpty ? 1 : 2,
                  ),
          ),
          children: [
            for (var i = 0; i < sections.length; i++) ...[
              if (i > 0) const SizedBox(height: OmniGroupSection.gap),
              sections[i],
            ],
          ],
        ),
      );

  OmniGroupRow _dateRow(String? lockedText, {Key? key}) => OmniGroupRow(
    key: key ?? const ValueKey('kho-import-date'),
    title: 'Ngày phiếu',
    subtitle: lockedText == null ? 'Mỗi kho một phiếu Tồn đầu kỳ.' : null,
    value: _date == _today
        ? 'Hôm nay, ${KhoUi.dayMonth(_ymd)}'
        : InventoryFormat.dmy(_ymd),
    error: lockedText,
    onTap: _committing ? null : _pickDate,
  );
}
