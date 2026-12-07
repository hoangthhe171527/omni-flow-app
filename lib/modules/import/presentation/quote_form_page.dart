import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../inventory/domain/kho_files.dart';
import '../../inventory/inventory.dart'
    show
        KhoFileRow,
        openKhoFile,
        pickAndUploadKhoFile,
        showInvOptions,
        showKhoFileSource;
import '../application/nk_actions.dart';
import '../application/nk_providers.dart';
import '../domain/nk_format.dart';
import '../domain/nk_forwarders.dart';
import 'widgets/nk_fields.dart';

/// Mở Thêm ([index] null) / Sửa báo giá thứ [index] của [forwarder] — màn
/// đẩy toàn màn. Trả true khi đã lưu.
Future<bool?> openNkQuoteForm(
  BuildContext context, {
  required NkForwarder forwarder,
  int? index,
}) => Navigator.of(context, rootNavigator: true).push<bool>(
  omniPageRoute(
    context: context,
    fullscreenDialog: true,
    builder: (_) => NkQuoteFormPage(forwarder: forwarder, index: index),
  ),
);

/// Thêm / Sửa báo giá (artifact nk-quote-form, duyệt 07/12/2026; web
/// `QuoteDialog`): tên (trống → "Báo giá dd/mm/yyyy"), ngày báo giá, hiệu lực
/// đến (không trước ngày báo giá — lỗi dưới ô), khoản phí (tên, đơn vị tính,
/// đơn giá, ghi chú), tệp (PDF, ảnh, Excel; tối đa 20), ghi chú. Cần ít nhất
/// một khoản phí hoặc tệp. Lưu = `PUT /nk/forwarders/{id} {quotes}` cả danh
/// sách (`nk.write`).
class NkQuoteFormPage extends ConsumerStatefulWidget {
  const NkQuoteFormPage({super.key, required this.forwarder, this.index});

  final NkForwarder forwarder;
  final int? index;

  @override
  ConsumerState<NkQuoteFormPage> createState() => _NkQuoteFormPageState();
}

class _NkQuoteFormPageState extends ConsumerState<NkQuoteFormPage> {
  NkQuote? get _quote =>
      widget.index == null ? null : widget.forwarder.quotes[widget.index!];

  late String _title = _quote?.title ?? '';
  late String _date = _quote?.date ?? ref.read(nkTodayProvider);
  late String? _valid = _quote?.valid;
  late String? _note = _quote?.note;
  late List<NkQuoteLine> _lines = _quote == null
      ? const [
          NkQuoteLine(name: 'Phí khai báo hải quan', unit: 'tờ khai'),
          NkQuoteLine(name: 'Kéo container về kho', unit: "cont 40'"),
        ]
      : [..._quote!.lines];
  late List<KhoFile> _files = [...?_quote?.files];
  late final String _orig;

  bool _busy = false;
  bool _uploading = false;
  bool _done = false;
  bool _tried = false;
  String? _formError;

  String _sig() => jsonEncode({
    't': _title,
    'd': _date,
    'v': _valid,
    'n': _note,
    'l': [for (final l in _lines) l.toJson()],
    'f': [for (final f in _files) f.url],
  });

  bool get _dirty => _sig() != _orig;

  @override
  void initState() {
    super.initState();
    _orig = _sig();
  }

  Map<String, String> get _problems => nkQuoteProblems(
    date: _date.isEmpty ? null : _date,
    valid: _valid,
    lines: _lines,
    files: _files.length,
  );

  Future<void> _save() async {
    if (_busy) return;
    final probs = _problems;
    if (probs.isNotEmpty) {
      setState(() => _tried = true);
      return;
    }
    final q = NkQuote(
      id: _quote?.id,
      title: _title.trim().isEmpty
          ? nkQuoteDefaultTitle(
              _date.isEmpty ? ref.read(nkTodayProvider) : _date,
            )
          : _title.trim(),
      date: _date.isEmpty ? null : _date,
      valid: _valid,
      note: _note,
      lines: [
        for (final l in _lines)
          if (l.name.trim().isNotEmpty) l,
      ],
      files: _files,
    );
    final all = [for (final x in widget.forwarder.quotes) x.toJson()];
    final next = widget.index == null
        ? [...all, q.toJson()]
        : [
            for (var i = 0; i < all.length; i++)
              i == widget.index ? q.toJson() : all[i],
          ];
    setState(() {
      _busy = true;
      _formError = null;
    });
    try {
      await ref.read(nkActionsProvider).saveForwarder(widget.forwarder.id, {
        'quotes': next,
      });
      if (!mounted) return;
      setState(() => _done = true);
      showOmniToast(context, 'Đã lưu báo giá.');
      Navigator.of(context).pop(true);
    } on Object catch (e) {
      if (!mounted) return;
      final errs = nkFieldErrors(e);
      setState(() {
        _busy = false;
        _formError = errs.isEmpty ? nkErrorText(e) : errs.values.first;
      });
    }
  }

  Future<void> _confirmLeave() async {
    final ok = await showOmniConfirm(
      context: context,
      title: 'Rời trang?',
      message: 'Các thay đổi chưa lưu sẽ mất.',
      confirmLabel: 'Rời trang',
      destructive: true,
    );
    if (ok && mounted) {
      setState(() => _done = true);
      Navigator.of(context).pop();
    }
  }

  Future<void> _editLine(int? i) async {
    if (i == null && _lines.length >= NkFwdLimits.lines) return;
    final r = await showOmniSheet<({NkQuoteLine? line})>(
      context: context,
      builder: (_) => _LineSheet(line: i == null ? null : _lines[i]),
    );
    if (r == null || !mounted) return;
    setState(() {
      final l = r.line;
      if (i == null) {
        if (l != null) _lines = [..._lines, l];
      } else if (l == null) {
        _lines = [..._lines]..removeAt(i);
      } else {
        _lines = [..._lines]..[i] = l;
      }
    });
  }

  Future<void> _addFile() async {
    if (_uploading) return;
    if (_files.length >= NkFwdLimits.files) {
      showOmniToast(
        context,
        'Mỗi báo giá kèm tối đa ${NkFwdLimits.files} tệp.',
      );
      return;
    }
    final source = await showKhoFileSource(context);
    if (source == null || !mounted) return;
    setState(() => _uploading = true);
    try {
      final f = await pickAndUploadKhoFile(context, ref, source);
      if (f != null && mounted) setState(() => _files = [..._files, f]);
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _tapFile(KhoFile f) async {
    final r = await showInvOptions<String>(
      context: context,
      title: f.name,
      options: const [('open', 'Mở tệp'), ('remove', 'Bỏ tệp')],
    );
    if (!mounted) return;
    switch (r?.value) {
      case 'open':
        await openKhoFile(context, f);
      case 'remove':
        setState(
          () => _files = [
            for (final x in _files)
              if (!identical(x, f)) x,
          ],
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final today = ref.watch(nkTodayProvider);
    final probs = _tried ? _problems : const <String, String>{};
    final invalid = _problems.containsKey('valid');
    final ro = _busy;
    final dock = OmniBottomDock(
      key: const ValueKey('nk-quote-dock'),
      action: FilledButton(
        key: const ValueKey('nk-quote-save'),
        onPressed: ro || _uploading || invalid ? null : _save,
        child: Text(
          _busy ? 'Đang lưu…' : 'Lưu báo giá',
          maxLines: 1,
          softWrap: false,
        ),
      ),
    );
    return PopScope(
      canPop: _done || _busy || !_dirty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmLeave();
      },
      child: Scaffold(
        appBar: OmniAppBar(
          title: _quote == null ? 'Thêm báo giá' : 'Sửa báo giá',
          subtitle: widget.forwarder.name,
          showAccount: false,
          close: true,
        ),
        body: OmniDockLayer(
          dock: dock,
          body: ListView(
            key: const ValueKey('nk-quote-form'),
            padding: EdgeInsets.fromLTRB(
              16,
              4,
              16,
              OmniDockLayer.listBottom(context),
            ),
            children: [
              if (_formError case final e?) ...[
                OmniBanner(
                  key: const ValueKey('nk-quote-error'),
                  tone: OmniBannerTone.danger,
                  title: 'Chưa lưu được',
                  message: e,
                ),
                const SizedBox(height: OmniSpacing.md),
              ],
              OmniGroupSection(
                children: [
                  OmniGroupRow(
                    key: const ValueKey('nk-quote-title'),
                    title: 'Tên báo giá',
                    value: _title.isEmpty
                        ? nkQuoteDefaultTitle(_date.isEmpty ? today : _date)
                        : _title,
                    onTap: ro
                        ? null
                        : () async {
                            final v = await showOmniPrompt(
                              context: context,
                              title: 'Tên báo giá',
                              confirmLabel: 'Xong',
                              hintText: 'Báo giá dịch vụ 2026',
                              initialValue: _title,
                              maxLength: NkFwdLimits.quoteTitle,
                              optional: true,
                              fieldKey: const ValueKey('nk-quote-title-input'),
                            );
                            if (v != null && mounted) {
                              setState(() => _title = v.trim());
                            }
                          },
                  ),
                  NkDateRow(
                    keyName: 'nk-quote-date',
                    title: 'Ngày báo giá',
                    value: _date,
                    today: today,
                    enabled: !ro,
                    onPicked: (v) => setState(() => _date = v),
                  ),
                  NkDateRow(
                    keyName: 'nk-quote-valid',
                    title: 'Hiệu lực đến',
                    value: _valid ?? '',
                    today: today,
                    enabled: !ro,
                    error: _problems['valid'],
                    onPicked: (v) => setState(() => _valid = v),
                  ),
                ],
              ),
              const SizedBox(height: OmniGroupSection.gap),
              OmniGroupSection(
                key: const ValueKey('nk-quote-lines'),
                title: 'Khoản phí · ${_lines.length}',
                trailingTitle: ro || _lines.length >= NkFwdLimits.lines
                    ? null
                    : TextButton(
                        key: const ValueKey('nk-quote-line-add'),
                        onPressed: () => _editLine(null),
                        child: const Text('Thêm khoản phí'),
                      ),
                dividerIndent: 14,
                children: [
                  for (var i = 0; i < _lines.length; i++)
                    OmniGroupRow(
                      key: ValueKey('nk-quote-line-$i'),
                      title: _lines[i].name,
                      subtitle: [?_lines[i].unit, ?_lines[i].note].join(' · '),
                      value: _lines[i].price == null
                          ? '—'
                          : NkFormat.vnd(_lines[i].price!),
                      onTap: ro ? null : () => _editLine(i),
                    ),
                  if (_lines.isEmpty)
                    const OmniGroupRow(
                      title: 'Chưa có khoản phí.',
                      chevron: false,
                    ),
                ],
              ),
              if (probs['lines'] case final e?)
                Padding(
                  key: const ValueKey('nk-quote-need'),
                  padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
                  child: Text(
                    e,
                    style: OmniType.caption.copyWith(
                      color: OmniColors.dangerTextOf(context),
                    ),
                  ),
                ),
              const SizedBox(height: OmniGroupSection.gap),
              OmniGroupSection(
                key: const ValueKey('nk-quote-files'),
                title: 'Tệp · ${_files.length}',
                trailingTitle: ro
                    ? null
                    : TextButton(
                        key: const ValueKey('nk-quote-file-add'),
                        onPressed: _uploading ? null : _addFile,
                        child: Text(_uploading ? 'Đang tải…' : 'Thêm tệp'),
                      ),
                children: [
                  for (final f in _files)
                    KhoFileRow(file: f, onTap: ro ? null : () => _tapFile(f)),
                  if (_files.isEmpty)
                    const OmniGroupRow(
                      title: 'PDF, ảnh, Excel · mỗi tệp 10 MB',
                      chevron: false,
                    ),
                ],
              ),
              const SizedBox(height: OmniGroupSection.gap),
              OmniGroupSection(
                children: [
                  NkTextRow(
                    keyName: 'nk-quote-note',
                    title: 'Ghi chú',
                    value: _note,
                    maxLength: NkFwdLimits.quoteNote,
                    enabled: !ro,
                    onChanged: (v) => setState(() => _note = v),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Một khoản phí của báo giá: tên (bắt buộc), đơn vị tính, đơn giá (₫), ghi
/// chú. Trả `line: null` = bỏ dòng.
class _LineSheet extends StatefulWidget {
  const _LineSheet({this.line});

  final NkQuoteLine? line;

  @override
  State<_LineSheet> createState() => _LineSheetState();
}

class _LineSheetState extends State<_LineSheet> {
  late final _name = TextEditingController(text: widget.line?.name);
  late final _unit = TextEditingController(text: widget.line?.unit);
  late final _price = TextEditingController(
    text: widget.line?.price == null ? '' : '${widget.line!.price}',
  );
  late final _note = TextEditingController(text: widget.line?.note);

  @override
  void dispose() {
    for (final c in [_name, _unit, _price, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  int? get _priceValue {
    final d = _price.text.replaceAll(RegExp(r'\D'), '');
    return d.isEmpty ? null : int.tryParse(d);
  }

  String? _nul(TextEditingController c) =>
      c.text.trim().isEmpty ? null : c.text.trim();

  Widget _f(
    String key,
    String label,
    TextEditingController c,
    int max, {
    String? hint,
    bool money = false,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return OmniGroupField(
      label: label,
      required: key == 'name',
      child: TextField(
        key: ValueKey('nk-quote-line-$key'),
        controller: c,
        keyboardType: money ? TextInputType.number : null,
        inputFormatters: [
          LengthLimitingTextInputFormatter(max),
          if (money) FilteringTextInputFormatter.digitsOnly,
        ],
        textInputAction: TextInputAction.next,
        style: OmniType.body.copyWith(
          color: scheme.onSurface,
          fontFeatures: money ? OmniType.tabular : null,
        ),
        decoration: omniBareDecoration(InputDecoration(hintText: hint)),
        onChanged: (_) => setState(() {}),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ok = _name.text.trim().isNotEmpty;
    return OmniSheetBody(
      header: OmniSheetHeader(
        title: widget.line == null ? 'Thêm khoản phí' : 'Khoản phí',
      ),
      footer: FilledButton(
        key: const ValueKey('nk-quote-line-done'),
        onPressed: ok
            ? () => Navigator.of(context).pop((
                line: NkQuoteLine(
                  name: _name.text.trim(),
                  unit: _nul(_unit),
                  price: _priceValue,
                  note: _nul(_note),
                ),
              ))
            : null,
        child: const Text('Xong'),
      ),
      children: [
        OmniGroupSection(
          dividerIndent: 14,
          children: [
            _f(
              'name',
              'Khoản phí',
              _name,
              NkFwdLimits.lineName,
              hint: 'Phí khai báo hải quan',
            ),
            _f(
              'unit',
              'Đơn vị tính',
              _unit,
              NkFwdLimits.lineUnit,
              hint: "tờ khai, cont 40'",
            ),
            _f('price', 'Đơn giá (đ)', _price, 12, money: true),
            _f('note', 'Ghi chú', _note, NkFwdLimits.lineNote),
          ],
        ),
        if (widget.line != null) ...[
          const SizedBox(height: OmniGroupSection.sheetGap),
          OmniGroupSection(
            children: [
              OmniGroupRow(
                key: const ValueKey('nk-quote-line-remove'),
                icon: LucideIcons.trash2,
                title: 'Bỏ dòng này',
                destructive: true,
                chevron: false,
                onTap: () => Navigator.of(context).pop((line: null)),
              ),
            ],
          ),
        ],
      ],
    );
  }
}
