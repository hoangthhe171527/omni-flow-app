import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/error/app_exception.dart';
import '../../../core/files/file_io.dart';
import '../../../core/net/idempotency.dart';
import '../../../core/sheet/sheet_file.dart';
import '../../../core/utils/formatters.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../application/kho_inbound_providers.dart';
import '../application/kho_moi_providers.dart';
import '../domain/inventory_format.dart';
import '../domain/kho_moi_models.dart';
import '../routes.dart';
import 'widgets/inventory_ui.dart';
import 'widgets/kho_catalog_ui.dart';
import 'widgets/kho_moi_ui.dart';

/// Bước của luồng Nhập tồn.
enum _Step { source, rows, check, done }

/// Lọc dòng của bước 1.
enum _RowsFilter { all, skipped, valid }

/// Số dòng vẽ mỗi nhóm trước khi bấm "Hiện thêm" (tệp tới 5.000 dòng).
const _shownRows = 200;

/// Nhập tồn từ Excel (KHO-4, artifact kho-import · kho-import-rows ·
/// kho-import-cols · kho-import-edit · kho-import-check · kho-import-done ·
/// kho-import-undo; web `stock-import-page.tsx` + `stock-import/*`; API
/// `KhoImportController`, quyền `kho.adjust` + capability `kho.nhap-ton`).
///
/// 1. Nguồn: cột như tệp mẫu + Tải tệp mẫu, Ngày phiếu, Lịch sử nhập (chạm
///    lượt hoàn tác được → Hoàn tác); khay Chọn tệp · Dán từ Excel.
/// 2. Dòng: dòng bỏ qua (thiếu cột bắt buộc, serial trùng trong tệp, serial
///    đã có trong kho — máy chủ kiểm sau mỗi lần sửa) lên đầu, chạm để sửa;
///    Dán thêm · Thêm dòng; "Kiểm tra N dòng".
/// 3. Kiểm tra: xem trước của máy chủ (Loại / Kho mới chọn tạo, kiểu theo
///    dõi), tháng khoá sổ chặn; "Nhập N dòng" (`client_batch_id` + Idempotency).
/// 4. Xong: số đã nhập, phiếu Tồn đầu kỳ, dòng không nhập + Chia sẻ Excel.
class KhoStockImportPage extends ConsumerStatefulWidget {
  const KhoStockImportPage({super.key});

  @override
  ConsumerState<KhoStockImportPage> createState() => _KhoStockImportPageState();
}

class _KhoStockImportPageState extends ConsumerState<KhoStockImportPage> {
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

  @override
  void initState() {
    super.initState();
    final t = DateTime.tryParse(ref.read(khoTodayProvider)) ?? DateTime.now();
    _today = DateTime(t.year, t.month, t.day);
    _date = _today;
  }

  @override
  void dispose() {
    _verifyTimer?.cancel();
    super.dispose();
  }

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
    final r = khoPasteCells(kept, table, kept.length, col);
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
        'file_name': (_fileName ?? 'Dán từ Excel').length > 255
            ? (_fileName ?? '').substring(0, 255)
            : (_fileName ?? 'Dán từ Excel'),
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

  // ============================================================ dựng

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(khoInboundPermsProvider);
    if (!perms.import) {
      return Scaffold(
        appBar: const OmniAppBar(
          title: 'Nhập tồn từ Excel',
          close: true,
          showAccount: false,
        ),
        body: OmniEmptyState(
          key: const ValueKey('kho-import-denied'),
          icon: LucideIcons.lock,
          tone: OmniEmptyTone.neutral,
          title: 'Bạn chưa có quyền nhập tồn kho',
          message:
              'Cần quyền Điều chỉnh kho. Quản trị viên cấp ở Cài đặt › Vai '
              'trò.',
          actionLabel: 'Về Tồn kho',
          onAction: () => Navigator.of(context).maybePop(),
        ),
      );
    }
    final template = ref.watch(khoImportTemplateProvider);
    final meta = ref.watch(khoMetaProvider).valueOrNull ?? const KhoMeta();
    final subtitle = switch (_step) {
      _Step.source => 'Bước 1/3',
      _Step.rows => 'Bước 1/3 · ${InventoryFormat.number(_rows.length)} dòng',
      _Step.check => 'Bước 2/3 · Kiểm tra',
      _Step.done => 'Bước 3/3',
    };
    return PopScope(
      canPop: _step == _Step.source || _step == _Step.done,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
        appBar: OmniAppBar(
          title: 'Nhập tồn từ Excel',
          subtitle: subtitle,
          close: _step == _Step.source || _step == _Step.done,
          showAccount: false,
          actions: [
            if (_step == _Step.rows)
              Builder(
                builder: (anchor) => IconButton(
                  key: const ValueKey('kho-import-rows-more'),
                  tooltip: 'Thêm',
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(
                    width: 44,
                    height: 44,
                  ),
                  onPressed: () => _rowsMore(anchor),
                  icon: Icon(
                    LucideIcons.ellipsis,
                    size: OmniIconSize.md,
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                ),
              ),
          ],
        ),
        body: template.when(
          loading: () => const OmniSkeletonList(count: 5, height: 64),
          error: (e, _) => OmniEmptyState(
            key: const ValueKey('kho-import-template-error'),
            icon: LucideIcons.circleAlert,
            tone: OmniEmptyTone.neutral,
            title: 'Không tải được định nghĩa cột của tệp mẫu',
            message: InvUi.error(e),
            actionLabel: 'Thử lại',
            onAction: () => ref.invalidate(khoImportTemplateProvider),
          ),
          data: (t) => switch (_step) {
            _Step.source => _sourceStep(t, meta),
            _Step.rows => _rowsStep(t),
            _Step.check => _checkStep(meta),
            _Step.done => _doneStep(),
          },
        ),
      ),
    );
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

  // ---------------- bước 1 · nguồn

  Widget _sourceStep(KhoImportTemplate t, KhoMeta meta) {
    final history = ref.watch(khoImportHistoryProvider);
    final required = [
      for (final c in t.columns)
        if (c.required) c.label,
    ];
    final others = [
      for (final c in t.columns)
        if (!c.required) c.label,
    ];
    final locked = khoMonthLocked(_ymd, meta.lockedThrough)
        ? khoPeriodLockedText(meta.lockedThrough!)
        : null;
    final dock = OmniBottomDock(
      key: const ValueKey('kho-import-source-dock'),
      action: Row(
        children: [
          Expanded(
            child: OutlinedButton(
              key: const ValueKey('kho-import-file'),
              onPressed: _reading ? null : _pickFile,
              child: Text(_reading ? 'Đang đọc…' : 'Chọn tệp', maxLines: 1),
            ),
          ),
          const SizedBox(width: OmniSpacing.sm),
          Expanded(
            child: FilledButton(
              key: const ValueKey('kho-import-paste'),
              onPressed: _reading ? null : _paste,
              child: const Text('Dán từ Excel', maxLines: 1),
            ),
          ),
        ],
      ),
    );
    return _list(key: const ValueKey('kho-import-source'), dock: dock, [
      if (_rows.isNotEmpty)
        OmniGroupSection(
          children: [
            OmniGroupRow(
              key: const ValueKey('kho-import-resume'),
              icon: LucideIcons.fileSpreadsheet,
              title: _fileName ?? 'Dán từ Excel',
              value: '${InventoryFormat.number(_rows.length)} dòng',
              onTap: () => setState(() => _step = _Step.rows),
            ),
          ],
        ),
      OmniGroupSection(
        key: const ValueKey('kho-import-cols'),
        title: 'Cột như tệp mẫu',
        trailingTitle: TextButton(
          key: const ValueKey('kho-import-template'),
          onPressed: _saveTemplate,
          child: const Text('Tải tệp mẫu'),
        ),
        footer:
            'Dùng để đưa hàng đang có sẵn trong kho vào hệ thống một lần. ${Vocab.unitCap} '
            'không có serial thì để trống, vẫn nhập được. Serial đã có trong '
            'kho thì bỏ qua. Tối đa ${InventoryFormat.number(t.maxRows)} dòng '
            'mỗi lượt.',
        children: [
          OmniGroupRow(
            title: 'Bắt buộc',
            value: required.join(', '),
            chevron: false,
          ),
          OmniGroupRow(
            title: 'Cột khác · ${others.length}',
            subtitle: others.join(', '),
            chevron: false,
          ),
        ],
      ),
      OmniGroupSection(children: [_dateRow(locked)]),
      OmniGroupSection(
        key: const ValueKey('kho-import-history'),
        title: 'Lịch sử nhập',
        dividerIndent: 16,
        children: history.when(
          loading: () => const [
            OmniGroupRow(title: 'Đang tải…', chevron: false),
          ],
          error: (e, _) => [
            OmniGroupRow(
              key: const ValueKey('kho-import-history-error'),
              title: 'Không tải được lịch sử nhập',
              subtitle: InvUi.error(e),
              value: 'Thử lại',
              onTap: () => ref.invalidate(khoImportHistoryProvider),
            ),
          ],
          data: (list) => list.isEmpty
              ? const [
                  OmniGroupRow(
                    key: ValueKey('kho-import-history-empty'),
                    title: 'Chưa có lượt nhập nào.',
                    chevron: false,
                  ),
                ]
              : [
                  for (final imp in list)
                    _HistoryRow(
                      key: ValueKey('kho-import-run-${imp.id}'),
                      run: imp,
                      onTap: () => _openRun(imp),
                    ),
                ],
        ),
      ),
    ]);
  }

  Future<void> _openRun(KhoImport imp) async {
    final r = await showOmniSheet<String>(
      context: context,
      builder: (_) => _UndoSheet(run: imp),
    );
    if (!mounted) return;
    if (r == 'undone') InvUi.toast(context, 'Đã hoàn tác lượt nhập');
    if (r == 'download') {
      try {
        final res = await ref.read(khoInboundActionsProvider).importOf(imp.id);
        await _shareNotImported([
          for (final n in res.notImported)
            (
              line: n.line,
              model: n.model,
              serial: n.serial,
              message: n.message ?? '',
            ),
        ]);
      } on Object catch (e) {
        if (mounted) InvUi.toast(context, InvUi.error(e));
      }
    }
  }

  // ---------------- bước 1 · dòng

  Widget _rowsStep(KhoImportTemplate t) {
    final check = khoCheckGrid(_rows, t.columns, _verdicts);
    final nonBlank = _rows.where((r) => !khoBlankRow(r)).length;
    final tooMany = _rows.length > t.maxRows;
    final keys = <String>{
      for (final r in _rows)
        for (final e in r.entries)
          if (e.key != 'line' && e.value != null) e.key,
    };
    final skipped = [
      for (final (i, r) in _rows.indexed)
        if (check.issues[r['line']] case final issue?) (i + 1, r, issue),
    ];
    final valid = [
      for (final (i, r) in _rows.indexed)
        if (!khoBlankRow(r) && !check.issues.containsKey(r['line'])) (i + 1, r),
    ];
    final showSkipped = _filter != _RowsFilter.valid;
    final showValid = _filter != _RowsFilter.skipped;
    final ready = !tooMany && check.valid.isNotEmpty && !_reading;

    final dock = OmniBottomDock(
      key: const ValueKey('kho-import-rows-dock'),
      extra: [
        Row(
          children: [
            Expanded(
              child: TextButton.icon(
                key: const ValueKey('kho-import-paste-more'),
                onPressed: _paste,
                icon: const Icon(LucideIcons.clipboardPaste),
                label: const Text('Dán thêm', maxLines: 1),
              ),
            ),
            Expanded(
              child: TextButton.icon(
                key: const ValueKey('kho-import-add-row'),
                onPressed: _addRow,
                icon: const Icon(LucideIcons.plus),
                label: const Text('Thêm dòng', maxLines: 1),
              ),
            ),
          ],
        ),
      ],
      action: FilledButton(
        key: const ValueKey('kho-import-to-check'),
        onPressed: ready ? () => _toCheck(check.valid) : null,
        child: Text(
          'Kiểm tra ${InventoryFormat.number(check.valid.length)} dòng',
          maxLines: 1,
        ),
      ),
    );

    Widget row((int, KhoImportRow) x, KhoRowIssue? issue) {
      final (n, r) = x;
      final name = [
        r['brand'],
        r['model'],
      ].where((v) => v != null && '$v'.trim().isNotEmpty).join(' ');
      final cost = khoCellMoney(r['cost']);
      final rt = khoCellMoney(r['rt']);
      return OmniMoneyRow(
        key: ValueKey('kho-import-row-${r['line']}'),
        title: name.isEmpty ? '(Chưa có model)' : name,
        amount: issue == null && rt != null ? KhoUi.vnd(rt) : null,
        status: issue == null
            ? null
            : OmniStatusLabel(
                label: khoRowIssueText(issue, _indexOf),
                tone: issue is KhoRowMissing || issue is KhoRowServer
                    ? OmniTone.danger
                    : OmniTone.neutral,
              ),
        subtitle: Text(
          [
            'Dòng $n',
            if ((r['serial'] ?? '').toString().trim().isNotEmpty)
              '${r['serial']}',
            if (issue != null && r['kind'] != null) '${r['kind']}',
            if (issue == null && cost != null) 'vốn ${KhoUi.vnd(cost)}',
          ].join(' · '),
          maxLines: 2,
        ),
        subtitleMaxLines: 2,
        onTap: () => _editRow(r, issue, n),
      );
    }

    final shownSkipped = _moreSkipped ? skipped : skipped.take(_shownRows);
    final shownValid = _moreValid ? valid : valid.take(_shownRows);
    return _list(key: const ValueKey('kho-import-rows'), dock: dock, [
      OmniBanner(
        key: const ValueKey('kho-import-read'),
        icon: LucideIcons.check,
        message:
            '${_fileName ?? 'Dán từ Excel'} · '
            '${InventoryFormat.number(nonBlank)} dòng · '
            '${keys.length}/${t.columns.length} cột',
      ),
      if (_problem case final p?)
        OmniBanner(
          key: const ValueKey('kho-import-problem'),
          tone: OmniBannerTone.warning,
          icon: LucideIcons.triangleAlert,
          message: p,
        ),
      if (tooMany)
        OmniBanner(
          key: const ValueKey('kho-import-too-many'),
          tone: OmniBannerTone.danger,
          message:
              'Có ${InventoryFormat.number(_rows.length)} dòng — mỗi lượt '
              'tối đa ${InventoryFormat.number(t.maxRows)} dòng. Chia tệp ra '
              'rồi nhập từng phần.',
        ),
      if (_verifyError case final e?)
        OmniBanner(
          key: const ValueKey('kho-import-verify-error'),
          tone: OmniBannerTone.warning,
          message: 'Chưa kiểm được serial trong kho · $e',
          actionLabel: 'Thử lại',
          onAction: _verify,
        )
      else if (_verifying)
        const OmniBanner(
          key: ValueKey('kho-import-verifying'),
          message: 'Đang kiểm serial trong kho…',
        ),
      OmniSegmented(
        key: const ValueKey('kho-import-filter'),
        labels: const ['Tất cả', 'Bỏ qua', 'Hợp lệ'],
        counts: [nonBlank, skipped.length, valid.length],
        index: _filter.index,
        onChanged: (i) => setState(() => _filter = _RowsFilter.values[i]),
      ),
      if (showSkipped && skipped.isNotEmpty)
        OmniGroupSection(
          key: const ValueKey('kho-import-skipped'),
          title: 'Bỏ qua · ${InventoryFormat.number(skipped.length)}',
          trailingTitle: Text(
            'chạm để sửa',
            style: OmniType.caption.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          dividerIndent: 16,
          children: [
            for (final (n, r, issue) in shownSkipped) row((n, r), issue),
            if (!_moreSkipped && skipped.length > _shownRows)
              OmniGroupRow.add(
                title: 'Hiện thêm ${skipped.length - _shownRows} dòng',
                icon: LucideIcons.chevronDown,
                onTap: () => setState(() => _moreSkipped = true),
              ),
          ],
        ),
      if (showValid && valid.isNotEmpty)
        OmniGroupSection(
          key: const ValueKey('kho-import-valid'),
          title: 'Hợp lệ · ${InventoryFormat.number(valid.length)}',
          dividerIndent: 16,
          children: [
            for (final x in shownValid) row(x, null),
            if (!_moreValid && valid.length > _shownRows)
              OmniGroupRow.add(
                title: 'Hiện thêm ${valid.length - _shownRows} dòng',
                icon: LucideIcons.chevronDown,
                onTap: () => setState(() => _moreValid = true),
              ),
          ],
        ),
      if (nonBlank == 0)
        const OmniEmptyState(
          compact: true,
          icon: LucideIcons.fileSpreadsheet,
          tone: OmniEmptyTone.neutral,
          title: 'Chưa có dòng nào',
          message: 'Dán từ Excel hoặc thêm dòng.',
        ),
    ]);
  }

  // ---------------- bước 2 · kiểm tra

  Widget _checkStep(KhoMeta meta) {
    final p = _preview;
    final current = p != null && !_previewing && _previewError == null;
    final choices = p == null ? null : _choices(p);
    final tally = p == null ? null : khoImportTally(p, choices!);
    final locked = p?.periodLocked;
    final canImport =
        current && locked == null && (tally?.ready ?? 0) > 0 && !_committing;
    final scheme = Theme.of(context).colorScheme;
    final out = p == null
        ? const <KhoImportPreviewRow>[]
        : [
            for (final r in p.rows)
              if (!r.ready || choices!.drops(r)) r,
          ];
    final dock = OmniBottomDock(
      key: const ValueKey('kho-import-check-dock'),
      action: FilledButton(
        key: const ValueKey('kho-import-commit'),
        onPressed: canImport ? () => _commit(p) : null,
        child: Text(
          _committing
              ? 'Đang nhập…'
              : 'Nhập ${InventoryFormat.number(tally?.ready ?? 0)} dòng',
          maxLines: 1,
        ),
      ),
    );
    return _list(key: const ValueKey('kho-import-check'), dock: dock, [
      OmniGroupSection(
        children: [
          OmniGroupRow(
            key: const ValueKey('kho-import-back-rows'),
            title: _fileName ?? 'Dán từ Excel',
            value: '${InventoryFormat.number(_submitted.length)} dòng',
            onTap: _committing
                ? null
                : () => setState(() => _step = _Step.rows),
          ),
          _dateRow(
            locked == null ? null : 'Chọn ngày phiếu trong tháng đang mở.',
          ),
        ],
      ),
      if (locked != null)
        OmniBanner(
          key: const ValueKey('kho-import-locked'),
          tone: OmniBannerTone.warning,
          icon: LucideIcons.lock,
          title: 'Tháng của ngày phiếu đã khoá sổ',
          message: locked,
        ),
      if (_previewError case final e?)
        OmniBanner(
          key: const ValueKey('kho-import-preview-error'),
          tone: OmniBannerTone.danger,
          message: 'Không kiểm được — $e',
          actionLabel: 'Thử lại',
          onAction: _runPreview,
        ),
      if (_commitError case final e?)
        OmniBanner(
          key: const ValueKey('kho-import-commit-error'),
          tone: OmniBannerTone.danger,
          title: 'Chưa nhập dòng nào',
          message: e,
        ),
      if (p == null && _previewing)
        OmniBanner(
          key: const ValueKey('kho-import-previewing'),
          message:
              'Đang kiểm ${InventoryFormat.number(_submitted.length)} dòng…',
        ),
      if (tally != null) ...[
        OmniTotalCard(
          key: const ValueKey('kho-import-tally'),
          label: 'Sẵn sàng nhập',
          trailingLabel: '${tally.docs} phiếu Tồn đầu kỳ',
          amount: '${InventoryFormat.number(tally.ready)} dòng',
          stats: [
            OmniTotalStat(
              value: KhoUi.units(tally.units),
              label: '${Vocab.unitCap} mới',
            ),
            OmniTotalStat(
              value: KhoUi.pieces(tally.itemQty),
              label: 'Số lượng',
            ),
            OmniTotalStat(
              key: const ValueKey('kho-import-out'),
              value: '${InventoryFormat.number(tally.notImported)} dòng',
              label: 'Không nhập',
              warning: tally.notImported > 0,
            ),
          ],
        ),
        if (tally.cost case final c?)
          OmniGroupSection(
            children: [
              OmniGroupRow(
                key: const ValueKey('kho-import-cost'),
                title: 'Giá vốn',
                value: KhoUi.vnd(c),
                chevron: false,
              ),
            ],
          ),
      ],
      if (p != null && (p.newKinds.isNotEmpty || p.newWarehouses.isNotEmpty))
        OmniGroupSection(
          key: const ValueKey('kho-import-new'),
          title: 'Mục mới trong tệp',
          footer: p.canSettings
              ? 'Chọn để tạo khi nhập'
              : 'Cần quyền Cài đặt kho để tạo mới. Các dòng dùng mục này sẽ '
                    'không nhập.',
          dividerIndent: 16,
          children: [
            for (final k in p.newKinds)
              OmniGroupRow(
                key: ValueKey('kho-import-kind-${k.name}'),
                leading: OmniCheckMark(
                  checked: choices!.kinds[k.name]?.create ?? false,
                  enabled: p.canSettings,
                ),
                title: k.name,
                subtitle: 'Loại hàng · ${k.rows} dòng',
                chevron: false,
                trailing: SizedBox(
                  width: 120,
                  child: OmniSegmented(
                    key: ValueKey('kho-import-track-${k.name}'),
                    compact: true,
                    labels: [Vocab.unitCap, 'SL'],
                    index: choices.kinds[k.name]?.tracking == 'qty' ? 1 : 0,
                    onChanged: !p.canSettings || _committing
                        ? (_) {}
                        : (i) => _setKind(
                            k.name,
                            tracking: i == 1 ? 'qty' : 'unit',
                          ),
                  ),
                ),
                onTap: !p.canSettings || _committing
                    ? null
                    : () => _setKind(
                        k.name,
                        create: !(choices.kinds[k.name]?.create ?? false),
                      ),
              ),
            for (final w in p.newWarehouses)
              OmniGroupRow(
                key: ValueKey('kho-import-wh-${w.name}'),
                leading: OmniCheckMark(
                  checked: choices!.warehouses[w.name] ?? false,
                  enabled: p.canSettings,
                ),
                title: w.name,
                subtitle: 'Kho · ${w.rows} dòng',
                chevron: false,
                onTap: !p.canSettings || _committing
                    ? null
                    : () => setState(() {
                        _userWarehouses = {
                          ..._userWarehouses,
                          w.name: !(choices.warehouses[w.name] ?? false),
                        };
                        _batchId = null;
                      }),
              ),
          ],
        ),
      if (out.isNotEmpty)
        OmniGroupSection(
          key: const ValueKey('kho-import-out-list'),
          title: 'Không nhập · ${InventoryFormat.number(out.length)}',
          trailingTitle: TextButton(
            key: const ValueKey('kho-import-out-share'),
            onPressed: () => _shareNotImported([
              for (final r in out)
                (
                  line: r.line,
                  model: r.model,
                  serial: r.serial,
                  message: khoPreviewRowReason(r, choices!).text,
                ),
            ]),
            child: const Text('Chia sẻ Excel'),
          ),
          dividerIndent: 16,
          children: [
            for (final r in _moreOut ? out : out.take(_shownRows))
              _outRow(r, choices!, scheme),
            if (!_moreOut && out.length > _shownRows)
              OmniGroupRow.add(
                title: 'Hiện thêm ${out.length - _shownRows} dòng',
                icon: LucideIcons.chevronDown,
                onTap: () => setState(() => _moreOut = true),
              ),
          ],
        ),
    ]);
  }

  Widget _outRow(
    KhoImportPreviewRow r,
    KhoCreateChoices choices,
    ColorScheme scheme,
  ) {
    final why = khoPreviewRowReason(r, choices);
    return OmniMoneyRow(
      key: ValueKey('kho-import-out-${r.line}'),
      title: r.name.isEmpty ? 'Dòng ${r.line}' : r.name,
      status: OmniStatusLabel(
        label: why.pill,
        tone: why.error ? OmniTone.danger : OmniTone.neutral,
      ),
      subtitle: Text(
        'Dòng ${r.line} · ${why.text}',
        maxLines: 2,
        style: why.error
            ? TextStyle(color: OmniColors.dangerTextOf(context))
            : null,
      ),
      subtitleMaxLines: 2,
    );
  }

  // ---------------- bước 3 · xong

  Widget _doneStep() {
    final r = _result!;
    final imp = r.import;
    final s = imp.summary;
    final ready = s?.ready ?? imp.units;
    final scheme = Theme.of(context).colorScheme;
    final router = GoRouter.maybeOf(context);
    final dock = OmniBottomDock(
      key: const ValueKey('kho-import-done-dock'),
      action: Row(
        children: [
          Expanded(
            child: OutlinedButton(
              key: const ValueKey('kho-import-another'),
              onPressed: _reset,
              child: const Text('Nhập tệp khác', maxLines: 1),
            ),
          ),
          const SizedBox(width: OmniSpacing.sm),
          Expanded(
            child: FilledButton(
              key: const ValueKey('kho-import-open-stock'),
              onPressed: () {
                final nav = Navigator.of(context);
                if (nav.canPop()) {
                  nav.pop();
                } else {
                  router?.goNamed(InventoryRoutes.khoStock);
                }
              },
              child: const Text('Mở Tồn kho', maxLines: 1),
            ),
          ),
        ],
      ),
    );
    final created = [
      if (imp.kindsCreated > 0) '${imp.kindsCreated} loại',
      if (imp.warehousesCreated > 0) '${imp.warehousesCreated} kho',
    ];
    return _list(key: const ValueKey('kho-import-done'), dock: dock, [
      Column(
        children: [
          const SizedBox(height: OmniSpacing.lg),
          Icon(
            LucideIcons.circleCheck,
            size: OmniIconSize.hero,
            color: OmniColors.successTextOf(context),
          ),
          const SizedBox(height: OmniSpacing.sm),
          Text(
            'Đã nhập ${InventoryFormat.number(ready)} dòng',
            key: const ValueKey('kho-import-done-title'),
            textAlign: TextAlign.center,
            style: OmniType.title.copyWith(color: scheme.onSurface),
          ),
          const SizedBox(height: OmniSpacing.xs),
          Text(
            [
              KhoUi.units(imp.units),
              KhoUi.pieces(imp.itemQty),
              'giá vốn ${s?.costTotal == null ? '—' : KhoUi.vnd(s!.costTotal)}',
            ].join(' · '),
            textAlign: TextAlign.center,
            style: OmniType.bodySm.copyWith(
              color: scheme.onSurfaceVariant,
              fontFeatures: OmniType.tabular,
            ),
          ),
          if (r.replayed) ...[
            const SizedBox(height: OmniSpacing.xs),
            Text(
              'Lượt này đã nhập trước đó — đây là kết quả lần đó.',
              textAlign: TextAlign.center,
              style: OmniType.caption.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
        ],
      ),
      OmniGroupSection(
        children: [
          if (created.isNotEmpty)
            OmniGroupRow(
              title: 'Tạo mới',
              value: created.join(', '),
              chevron: false,
            ),
          OmniGroupRow(
            key: const ValueKey('kho-import-docs'),
            title: 'Phiếu Tồn đầu kỳ',
            value: '${imp.docCodes.length} phiếu',
            subtitle: imp.docCodes.join(' · '),
            chevron: false,
          ),
          OmniGroupRow(
            key: const ValueKey('kho-import-to-history'),
            title: 'Lịch sử nhập',
            value: 'Hoàn tác được',
            onTap: _reset,
          ),
        ],
      ),
      if (r.notImported.isNotEmpty)
        OmniGroupSection(
          key: const ValueKey('kho-import-done-out'),
          title:
              '${InventoryFormat.number(r.notImported.length)} dòng không nhập',
          trailingTitle: TextButton(
            key: const ValueKey('kho-import-done-share'),
            onPressed: () => _shareNotImported([
              for (final n in r.notImported)
                (
                  line: n.line,
                  model: n.model,
                  serial: n.serial,
                  message: n.message ?? '',
                ),
            ]),
            child: const Text('Chia sẻ Excel'),
          ),
          dividerIndent: 16,
          children: [
            for (final n in r.notImported.take(_shownRows))
              OmniMoneyRow(
                title: n.model.isEmpty ? 'Dòng ${n.line}' : n.model,
                status: OmniStatusLabel(
                  label: n.status == 'error' ? 'Lỗi' : 'Bỏ qua',
                  tone: n.status == 'error'
                      ? OmniTone.danger
                      : OmniTone.neutral,
                ),
                subtitle: Text(
                  [
                    'Dòng ${n.line}',
                    if (n.serial.isNotEmpty) n.serial,
                    ?n.message,
                  ].join(' · '),
                  maxLines: 2,
                ),
                subtitleMaxLines: 2,
              ),
          ],
        ),
    ]);
  }
}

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
/// [khoStockGridKeys].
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
            for (final k in khoStockGridKeys)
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
              c < first.length && _col + c < khoStockGridKeys.length;
              c++
            )
              OmniGroupRow(
                title: first[c].trim().isEmpty ? '(trống)' : first[c].trim(),
                value: t.labelOf(khoStockGridKeys[_col + c]),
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
  static const _more = ['color', 'size', 'pedal', 'lot', 'yen', 'ws'];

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
