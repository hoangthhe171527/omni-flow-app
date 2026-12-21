import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/utils/fx_money.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../inventory/inventory.dart';
import '../application/nk_actions.dart';
import '../application/nk_providers.dart';
import '../domain/nk_format.dart';
import '../domain/nk_models.dart';
import '../domain/nk_pay.dart';
import '../domain/nk_pay_sources.dart';
import 'widgets/nk_fields.dart';
import 'widgets/nk_pay_sources.dart';

/// Điền sẵn cho khoản mới (dòng mẫu, "Thanh toán ngoài · lần N", "Giảm giá,
/// hoàn tiền") — đi qua query của route để mở lại được.
class NkCostPreset {
  const NkCostPreset({
    this.name = '',
    this.yen = false,
    this.cat,
    this.refund = false,
  });

  factory NkCostPreset.fromQuery(Map<String, String> q) => NkCostPreset(
    name: q['name'] ?? '',
    yen: q['yen'] == '1',
    cat: nkCostCats.containsKey(q['cat']) ? q['cat'] : null,
    refund: q['refund'] == '1',
  );

  final String name;
  final bool yen;
  final String? cat;
  final bool refund;

  Map<String, String> toQuery() => {
    if (name.isNotEmpty) 'name': name,
    if (yen) 'yen': '1',
    'cat': ?cat,
    if (refund) 'refund': '1',
  };
}

/// Sửa / thêm một khoản (artifact nk-pay-line · nk-pay-states · nk-money-del,
/// duyệt 07/12/2026) — màn đẩy, nút đáy nêu việc + số tiền. Đủ ô như web
/// (`SaveLotCostRequest`): số tiền ¥ / ₫, Dự kiến | Đã trả, ngày trả, số ₫
/// thật cho khoản ¥ đã trả, tài khoản, tên, nhóm, VAT đầu vào, hạn trả + nhắc
/// trước, cách chia vào giá vốn, tệp; "Vị trí trong lô ↑ ↓" thay kéo thả
/// (`pay_rows`). Khoản ¥ còn Dự kiến ước ₫ theo tỉ giá lần trả gần nhất (D4).
/// 422 → lỗi dưới đúng ô; khoản khoá / tháng khoá sổ: chỉ xem.
class NkPayLinePage extends ConsumerStatefulWidget {
  const NkPayLinePage({
    super.key,
    required this.lotId,
    required this.cid,
    this.preset = const NkCostPreset(),
  });

  final String lotId;

  /// `new` = khoản mới.
  final String cid;
  final NkCostPreset preset;

  @override
  ConsumerState<NkPayLinePage> createState() => _NkPayLinePageState();
}

class _NkPayLinePageState extends ConsumerState<NkPayLinePage> {
  bool _ready = false;
  NkCost? _orig;
  late NkLot _lot;

  String _name = '';
  bool _yen = false;
  int _jpy = 0;
  int _vnd = 0;
  bool _paid = false;
  String _date = '';
  String? _due;
  int? _remind;
  String? _cat;
  String? _goodsKind;
  int _vi = 0;
  String _alloc = 'yen';
  bool _refund = false;
  String? _accountId;
  List<MoneyAccount> _accounts = const [];

  /// Bản Chính đợt 5: khoản trả từ nhiều tài khoản; `null` = một tài khoản.
  List<NkPaySrc>? _multi;
  List<KhoFile> _files = const [];

  /// Thứ tự dòng (cả dòng mẫu) — "Vị trí trong lô" đổi chỗ ở đây.
  List<NkPayRow> _order = const [];
  int _origPos = -1;

  bool _busy = false;
  bool _uploading = false;
  bool _saved = false;
  Map<String, String> _errors = const {};
  String? _formError;

  bool get _isNew => _orig == null;

  void _init(NkLot lot, NkPayTemplate? tpl, String today) {
    _ready = true;
    _lot = lot;
    _order = buildPayRows(lot, tpl);
    final c = lot.costs.where((x) => x.cid == widget.cid).firstOrNull;
    _orig = c;
    if (c != null) {
      final row = _order.where((r) => r.cost?.cid == c.cid).firstOrNull;
      _name = c.name;
      _yen = row?.yenRow ?? c.yen;
      _jpy = c.jpy;
      _vnd = c.vnd;
      _paid = c.paid;
      _date = c.date ?? today;
      _due = c.dueDate;
      _remind = c.remindDays;
      _cat = c.cat;
      _goodsKind = c.goodsKind;
      _vi = c.vi;
      _alloc = c.alloc;
      _refund = c.refund;
      _accountId = c.accountId;
      if (c.pays.length > 1) _multi = [...c.pays];
      _files = [...c.files];
      _origPos = _filledIndex(c.cid);
    } else {
      final p = widget.preset;
      _name = p.name;
      _yen = p.yen;
      _cat = p.cat;
      _refund = p.refund;
      _date = today;
    }
    khoMoneyAccounts(ref).then((all) {
      if (!mounted) return;
      setState(() => _accounts = all);
    });
  }

  /// Dòng tài khoản đang xem: nhiều dòng, hoặc một dòng = [_accountId] (giữ
  /// id lần trả đầu của khoản đã lưu).
  List<NkPaySrc> get _payRows =>
      _multi ??
      [NkPaySrc(id: _orig?.pays.firstOrNull?.id, accountId: _accountId)];

  void _setPayRows(List<NkPaySrc> v) => setState(() {
    _errors = {..._errors}..remove('pays');
    _multi = v.length > 1 ? v : null;
    _accountId = v.first.accountId;
  });

  /// `pays` / `account_id` gửi kèm khi khoản đã trả từ nhiều tài khoản, hoặc
  /// trở về một tài khoản (web `LotCostDialog`). Không đổi thì không gửi.
  Map<String, Object?> _paysFields() {
    final prev = _orig?.pays ?? const <NkPaySrc>[];
    if (!_paid || _refund) return const {};
    String sig(List<NkPaySrc> r) =>
        r.map((x) => '${x.accountId}:${x.amount}').join('|');
    if (_multi != null &&
        prev.length > 1 &&
        sig(_multi!) == sig(prev) &&
        _date == _orig?.date) {
      return const {};
    }
    return nkPaySourcesFields(
      rows: _payRows,
      total: _vnd,
      paidOn: _date,
      prevCount: prev.length,
    );
  }

  List<NkPayRow> get _filled => [
    for (final r in _order)
      if (r.filled) r,
  ];

  int _filledIndex(String cid) => _filled.indexWhere((r) => r.cost!.cid == cid);

  int get _pos => _orig == null ? -1 : _filledIndex(_orig!.cid);

  bool get _moved => !_isNew && _pos != _origPos;

  /// Đổi chỗ với khoản có số liền trên / dưới (dòng mẫu trống giữ chỗ).
  void _move(int delta) {
    final me = _order.indexWhere((r) => r.cost?.cid == _orig!.cid);
    var j = me + delta;
    while (j >= 0 && j < _order.length && !_order[j].filled) {
      j += delta;
    }
    if (j < 0 || j >= _order.length) return;
    setState(() {
      final next = [..._order];
      final t = next[me];
      next[me] = next[j];
      next[j] = t;
      _order = next;
    });
  }

  String get _effectiveCat => _cat ?? nkGuessCat(_name, _yen ? _jpy : 0);

  /// Ngoại tệ của lô (đa ngành Đợt 4; JPY như cũ).
  String get _cur => _ready ? _lot.fxCurrency : 'JPY';

  // Đa ngành Đợt 4: số ngoại tệ chỉ gửi bằng khoá chung `fx` (không `jpy`).
  // Cách chia theo giá ngoại tệ giữ mã `yen` trong màn (API đọc trả `yen`),
  // lên dây đổi thành `fx` ở [_changes].
  Map<String, Object?> _current() => {
    'name': _name.trim(),
    if (_yen) 'fx': _jpy,
    'vnd': _vnd,
    'status': _paid ? 'paid' : 'planned',
    'date': _paid ? _date : _orig?.date,
    'due_date': _paid ? _orig?.dueDate : _due,
    'remind_days': _paid ? _orig?.remindDays : _remind,
    'account_id': _paid ? _accountId : _orig?.accountId,
    'cat': _effectiveCat,
    if (_yen) 'goods_kind': _goodsKind,
    'vi': _vi,
    'alloc': _yen && _jpy > 0 ? 'yen' : _alloc,
    'refund': _refund,
    'files': [for (final f in _files) f.toJson()],
  };

  Map<String, Object?> _original(NkCost c) => {
    'name': c.name,
    if (_yen) 'fx': c.jpy,
    'vnd': c.vnd,
    'status': c.paid ? 'paid' : 'planned',
    'date': c.date,
    'due_date': c.dueDate,
    'remind_days': c.remindDays,
    'account_id': c.accountId,
    'cat': nkCatOf(c),
    if (_yen) 'goods_kind': c.goodsKind,
    'vi': c.vi,
    'alloc': c.alloc,
    'refund': c.refund,
    'files': [for (final f in c.files) f.toJson()],
  };

  Map<String, Object?> _changes() {
    final cur = _current();
    final c = _orig;
    if (c == null) {
      return _wire({
        for (final e in cur.entries)
          if (_sendNew(e.key, e.value)) e.key: e.value,
        ..._paysFields(),
      });
    }
    final old = _original(c);
    String norm(Object? v) => v is List
        ? v.map((f) => (f as Map)['url']).join('|')
        : (v ?? '').toString();
    return _wire({
      for (final e in cur.entries)
        if (norm(e.value) != norm(old[e.key])) e.key: e.value,
      ..._paysFields(),
    });
  }

  /// Cách chia `yen` (mã API trả) gửi bằng giá trị chung `fx` (Đợt 4 §2).
  static Map<String, Object?> _wire(Map<String, Object?> m) =>
      m['alloc'] == 'yen' ? {...m, 'alloc': 'fx'} : m;

  /// Khoản mới chỉ gửi trường có giá trị (nhóm khi đã chọn / điền sẵn).
  bool _sendNew(String key, Object? v) => switch (key) {
    'cat' => _cat != null,
    'vi' => _vi > 0,
    'alloc' => v == 'per_unit',
    'refund' => _refund,
    'files' => _files.isNotEmpty,
    _ => v != null,
  };

  /// Khoản mới: đã nhập gì khác phần điền sẵn; khoản có: có trường đổi.
  bool get _dirty =>
      _ready &&
      (_isNew
          ? _jpy > 0 ||
                _vnd > 0 ||
                _name != widget.preset.name ||
                _files.isNotEmpty
          : _changes().isNotEmpty || _moved);

  /// Kiểm như web `payProblem` + luật API trước khi gửi; trả lỗi theo ô.
  Map<String, String> _problems(String today) {
    final name = _name.trim();
    return {
      if (name.isEmpty) 'name': 'Khoản chưa có tên.',
      if (_paid && _date.isEmpty)
        'date': 'Khoản “$name” ghi Đã trả nhưng chưa có ngày trả.',
      if (_paid && _date.compareTo(today) > 0)
        'date':
            'Khoản “$name” ghi Đã trả nhưng ngày trả chưa tới. Đổi sang Dự '
            'kiến, hoặc sửa ngày trả.',
      if (_vi > _vnd) 'vi': 'VAT đầu vào không quá số tiền (₫).',
      if (_paid && _multi != null) 'pays': ?nkPaySourcesProblem(_multi!, _vnd),
    };
  }

  Future<void> _save() async {
    final today = ref.read(nkTodayProvider);
    final probs = _problems(today);
    if (probs.isNotEmpty) {
      setState(() {
        _errors = probs;
        _formError = probs.values.first;
      });
      return;
    }
    setState(() {
      _busy = true;
      _errors = const {};
      _formError = null;
    });
    final a = ref.read(nkActionsProvider);
    try {
      final changes = _changes();
      if (_isNew) {
        await a.addCost(_lot.id, changes);
      } else if (changes.isNotEmpty) {
        await a.updateCost(_lot.id, _orig!.cid, changes);
      }
      if (_moved) {
        await a.saveCostGrid(
          _lot.id,
          cids: [for (final r in _filled) r.cost!.cid],
          payRows: [
            for (final r in _order)
              if (r.cost?.cid == _orig?.cid && r.filled)
                (name: _name.trim(), yen: _yen)
              else if (r.name.trim().isNotEmpty)
                (name: r.name.trim(), yen: r.yen),
          ],
        );
      }
      if (!mounted) return;
      setState(() => _saved = true);
      Navigator.of(context).pop();
    } on Object catch (e) {
      if (!mounted) return;
      final errs = nkFieldErrors(e);
      // 422: lỗi dưới đúng ô + băng "Chưa lưu được" nêu lỗi đầu (artifact
      // nk-pay-states) — kể cả lỗi không có ô (`refund`, `files`…).
      setState(() {
        _busy = false;
        _errors = errs;
        _formError = errs.isEmpty ? nkErrorText(e) : errs.values.first;
      });
    }
  }

  Future<void> _delete() async {
    final c = _orig!;
    final amount = _amountText(c.jpy, c.vnd, _yen, _cur);
    final ok = await showOmniConfirm(
      context: context,
      title: c.paid
          ? 'Xoá khoản đã trả “${c.name}”?'
          : 'Xoá khoản “${c.name}”?',
      message: c.paid
          ? '$amount · khoản này và dòng chi ở Sổ quỹ sẽ mất.'
          : '$amount · Lô ${_lot.code}',
      confirmLabel: 'Xoá',
      destructive: true,
    );
    if (!ok || !mounted) return;
    setState(() {
      _busy = true;
      _formError = null;
    });
    try {
      await ref.read(nkActionsProvider).deleteCost(_lot.id, c.cid);
      if (!mounted) return;
      setState(() => _saved = true);
      Navigator.of(context).pop();
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _formError = nkErrorText(e);
      });
    }
  }

  static String _amountText(int jpy, int vnd, bool yen, String cur) =>
      yen && jpy > 0 ? NkFormat.fx(jpy, cur) : NkFormat.vnd(vnd);

  Future<void> _pickAmount() async {
    final v = await showMoneyKeypad(
      context: context,
      title: _yen ? 'Số tiền (${NkFormat.fxSymbol(_cur)})' : 'Số tiền (₫)',
      initial: _yen ? _jpy : _vnd,
      unit: _yen ? NkFormat.fxUnit(_cur) : 'đ',
      decimals: _yen && _ready ? _lot.fxExponent : 0,
    );
    if (v == null || !mounted) return;
    setState(() => _yen ? _jpy = v : _vnd = v);
  }

  Future<void> _pickVnd() async {
    final v = await showMoneyKeypad(
      context: context,
      title: 'Số tiền (₫)',
      subtitle: _jpy > 0 ? NkFormat.fx(_jpy, _cur) : null,
      initial: _vnd,
    );
    if (v != null && mounted) setState(() => _vnd = v);
  }

  Future<void> _pickVi() async {
    final v = await showMoneyKeypad(
      context: context,
      title: 'Trong đó VAT đầu vào (₫)',
      subtitle: 'Số tiền ${NkFormat.vnd(_vnd)}',
      initial: _vi,
    );
    if (v != null && mounted) setState(() => _vi = v);
  }

  Future<void> _pickName() async {
    final v = await showOmniPrompt(
      context: context,
      title: 'Khoản chi',
      confirmLabel: 'Xong',
      hintText: 'Tên khoản chi',
      initialValue: _name,
      maxLength: 160,
      fieldKey: const ValueKey('nk-cost-name-input'),
    );
    if (v != null && mounted) setState(() => _name = v.trim());
  }

  Future<void> _pickCat() async {
    final picked = await showOmniSheet<String>(
      context: context,
      builder: (sheet) => OmniSheetBody(
        header: const OmniSheetHeader(title: 'Nhóm'),
        children: [
          OmniGroupSection(
            children: [
              for (final e in nkCostCats.entries)
                OmniGroupRow(
                  key: ValueKey('nk-cost-cat-${e.key}'),
                  title: e.value,
                  selected: e.key == _effectiveCat,
                  chevron: false,
                  onTap: () => Navigator.of(sheet).pop(e.key),
                ),
            ],
          ),
        ],
      ),
    );
    if (picked != null && mounted) setState(() => _cat = picked);
  }

  Future<void> _pickDue() async {
    final key = await showOmniSheet<String>(
      context: context,
      builder: (sheet) => OmniSheetBody(
        header: const OmniSheetHeader(title: 'Hạn trả · nhắc trước'),
        children: [
          OmniGroupSection(
            children: [
              OmniGroupRow(
                key: const ValueKey('nk-cost-due-date'),
                title: 'Hạn trả',
                value: _due == null ? 'Chưa có' : NkFormat.date(_due!),
                onTap: () => Navigator.of(sheet).pop('due'),
              ),
              OmniGroupRow(
                key: const ValueKey('nk-cost-remind'),
                title: 'Nhắc trước',
                value: _remindText(_remind ?? 2),
                onTap: () => Navigator.of(sheet).pop('remind'),
              ),
            ],
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (key == 'due') {
      final now = NkFormat.parse(ref.read(nkTodayProvider)) ?? DateTime.now();
      final d = await pickOmniDate(
        context: context,
        initialDate: NkFormat.parse(_due) ?? now,
        firstDate: DateTime(now.year - 1),
        lastDate: DateTime(now.year + 2, 12, 31),
        helpText: 'Hạn trả',
      );
      if (d != null && mounted) setState(() => _due = NkFormat.ymd(d));
    } else if (key == 'remind') {
      final days = await showInvOptions<int>(
        context: context,
        title: 'Nhắc trước',
        options: [
          for (final n in const [0, 1, 2, 3, 5, 7, 14]) (n, _remindText(n)),
        ],
        selected: _remind ?? 2,
      );
      if (days != null && mounted) setState(() => _remind = days.value);
    }
  }

  static String _remindText(int n) => n == 0 ? 'Đúng ngày hạn' : '$n ngày';

  Future<void> _pickAlloc() async {
    final v = await showInvOptions<String>(
      context: context,
      title: 'Chia vào giá vốn ${Vocab.unit}',
      options: [
        ('yen', 'Theo giá ${NkFormat.fxSymbol(_cur)}'),
        ('per_unit', 'Chia đều theo ${Vocab.unit}'),
        ('cbm', 'Theo thể tích (CBM)'),
      ],
      selected: _alloc,
    );
    if (v != null && mounted) setState(() => _alloc = v.value ?? 'yen');
  }

  Future<void> _addFile() async {
    final source = await showKhoFileSource(context);
    if (source == null || !mounted) return;
    setState(() => _uploading = true);
    final f = await pickAndUploadKhoFile(context, ref, source);
    if (!mounted) return;
    setState(() {
      _uploading = false;
      if (f != null) _files = [..._files, f];
    });
  }

  Future<void> _fileTap(KhoFile f, bool canEdit) async {
    if (!canEdit) return openKhoFile(context, f);
    final pick = await showInvOptions<String>(
      context: context,
      title: f.name,
      options: const [('open', 'Mở tệp'), ('remove', 'Gỡ khỏi khoản')],
    );
    if (!mounted) return;
    switch (pick?.value) {
      case 'open':
        await openKhoFile(context, f);
      case 'remove':
        setState(
          () => _files = [
            for (final x in _files)
              if (x != f) x,
          ],
        );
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
      setState(() => _saved = true);
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(nkLotProvider(widget.lotId));
    final tpl = ref.watch(nkPayTemplateProvider);
    final perms = ref.watch(nkPermsProvider);
    final title = widget.cid == 'new' ? 'Thêm khoản' : 'Sửa khoản thanh toán';
    final lot = _ready ? _lot : async.valueOrNull;
    if (!_ready && lot != null && !tpl.isLoading) {
      _init(lot, tpl.valueOrNull, ref.read(nkTodayProvider));
    }
    if (!_ready || lot == null) {
      return Scaffold(
        appBar: OmniAppBar(title: title),
        body: async.hasError && lot == null
            ? OmniEmptyState(
                icon: LucideIcons.circleAlert,
                tone: OmniEmptyTone.neutral,
                title: 'Không tải được khoản thanh toán của lô',
                message: 'Máy chủ đang bận hoặc mất kết nối.',
                actionLabel: 'Thử lại',
                onAction: () => ref.invalidate(nkLotProvider(widget.lotId)),
              )
            : const OmniSkeletonList(count: 6, height: 56),
      );
    }
    final back = 'Về lô ${lot.code}';
    if (!perms.payEdit) {
      return Scaffold(
        appBar: OmniAppBar(title: title, subtitle: 'Lô ${lot.code}'),
        body: OmniEmptyState(
          icon: LucideIcons.lock,
          tone: OmniEmptyTone.neutral,
          title: 'Bạn chưa có quyền sửa khoản chi của lô',
          message:
              'Cần quyền “Lập phiếu nhập…” hoặc “Sổ chi phí…”, kèm “Xem giá '
              'Yên, giá vốn”.',
          actionLabel: back,
          onAction: () => Navigator.of(context).maybePop(),
        ),
      );
    }
    if (widget.cid != 'new' && _orig == null) {
      return Scaffold(
        appBar: OmniAppBar(title: title, subtitle: 'Lô ${lot.code}'),
        body: OmniEmptyState(
          icon: LucideIcons.searchX,
          tone: OmniEmptyTone.neutral,
          title: 'Không tìm thấy khoản này',
          message: 'Khoản có thể đã bị xoá.',
          actionLabel: back,
          onAction: () => Navigator.of(context).maybePop(),
        ),
      );
    }
    return PopScope(
      canPop: _saved || !_dirty || _busy,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmLeave();
      },
      child: Scaffold(
        appBar: OmniAppBar(title: title, subtitle: 'Lô ${lot.code}'),
        body: _form(context, lot, perms),
      ),
    );
  }

  Widget _form(BuildContext context, NkLot lot, NkPerms perms) {
    final locked = ref.watch(nkLockedThroughProvider);
    final today = ref.watch(nkTodayProvider);
    final o = _orig;
    final lockedMonth = o != null && o.lockedBy(locked);
    final ro = (o?.lock != null) || lockedMonth || _busy;
    final canEdit = o?.lock == null && !lockedMonth;
    final fx = ref.watch(nkFxRateProvider(lot.fxCurrency)).valueOrNull;
    final rate = fx ?? lastYenPayRate(lot.costs);
    final est = _yen
        ? estVnd(
            jpy: _jpy,
            vnd: _vnd,
            paid: _paid,
            refund: _refund,
            rate: rate,
            exponent: lot.fxExponent,
          )
        : null;
    final sym = NkFormat.fxSymbol(lot.fxCurrency);
    final amount = _yen ? _jpy : _vnd;
    final amountText = _amountText(_jpy, _vnd, _yen, lot.fxCurrency);
    final count = _filled.length;
    final showVnd = _yen && (_paid || _refund);
    final dirty = _dirty;
    final valid = _name.trim().isNotEmpty && (_jpy > 0 || _vnd > 0);
    final label = _isNew
        ? 'Thêm khoản · $amountText'
        : _paid && !(o?.paid ?? false)
        ? 'Ghi đã trả · $amountText'
        : 'Lưu khoản · $amountText';
    final dock = canEdit
        ? OmniBottomDock(
            key: const ValueKey('nk-cost-dock'),
            action: OmniTintedButtons(
              child: FilledButton(
                key: const ValueKey('nk-cost-save'),
                onPressed: valid && dirty && !_busy && !_uploading
                    ? _save
                    : null,
                child: Text(label),
              ),
            ),
          )
        : null;

    return OmniDockLayer(
      dock: dock,
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          16,
          4,
          16,
          dock == null
              ? OmniFabLayer.listBottom(context, hasFab: false)
              : OmniDockLayer.listBottom(context),
        ),
        children: [
          if (_formError case final e?) ...[
            OmniBanner(
              key: const ValueKey('nk-cost-error'),
              tone: OmniBannerTone.danger,
              title: 'Chưa lưu được',
              message: e,
            ),
            const SizedBox(height: OmniSpacing.md),
          ],
          if (lockedMonth) ...[
            OmniBanner(
              key: const ValueKey('nk-cost-locked'),
              tone: OmniBannerTone.warning,
              icon: LucideIcons.lock,
              title: 'Tháng ${nkMonthOf(locked!)} đã khoá sổ.',
              message:
                  'Khoản đã trả trong tháng này chỉ xem. Muốn sửa, nhờ kế toán '
                  'mở khoá tháng ở Tài chính.',
            ),
            const SizedBox(height: OmniSpacing.md),
          ] else if (o?.lock case final lock?) ...[
            OmniBanner(
              tone: OmniBannerTone.info,
              icon: LucideIcons.lock,
              message: lock.hint,
            ),
            const SizedBox(height: OmniSpacing.md),
          ],
          NkAmountHero(
            key: const ValueKey('nk-cost-amount'),
            text: amount == 0 ? 'Nhập số tiền' : amountText,
            empty: amount == 0,
            caption: [
              _yen
                  ? 'Số tiền ($sym) · chạm để sửa'
                  : 'Số tiền (₫) · chạm để sửa',
              if (est != null)
                '≈ ${NkFormat.vnd(est)} theo tỉ giá lần trả gần nhất '
                    '${NkFormat.rate(rate!)}',
            ].join('\n'),
            semanticsLabel: 'Số tiền $amountText',
            error: _yen ? _errors['fx'] : _errors['vnd'],
            onTap: ro ? null : _pickAmount,
          ),
          OmniSegmented(
            key: const ValueKey('nk-cost-status'),
            labels: const ['Dự kiến', 'Đã trả'],
            index: _paid ? 1 : 0,
            onChanged: (i) {
              if (ro) return;
              setState(() {
                _paid = i == 1;
                // Ngày trả mặc định hôm nay; ngày sau hôm nay không hợp lệ.
                if (_paid && (_date.isEmpty || _date.compareTo(today) > 0)) {
                  _date = today;
                }
              });
            },
          ),
          if (_paid || showVnd) ...[
            const SizedBox(height: OmniSpacing.md),
            OmniGroupSection(
              title: 'Trả',
              children: [
                if (_paid)
                  NkDateRow(
                    keyName: 'nk-cost-date',
                    title: 'Ngày trả',
                    value: _date,
                    today: today,
                    notAfterToday: true,
                    enabled: !ro,
                    error: _errors['date'],
                    onPicked: (v) => setState(() => _date = v),
                  ),
                if (_yen)
                  OmniGroupRow(
                    key: const ValueKey('nk-cost-goods-kind'),
                    title: 'Loại tiền hàng',
                    value: _goodsKind == 'invoice'
                        ? 'Theo invoice'
                        : _goodsKind == 'outside'
                        ? 'Ngoài invoice'
                        : 'Tự động',
                    onTap: ro
                        ? null
                        : () async {
                            final v = await showInvOptions<String>(
                              context: context,
                              title: 'Loại tiền hàng',
                              options: const [
                                ('', 'Tự động theo tên khoản'),
                                ('invoice', 'Theo invoice'),
                                ('outside', 'Ngoài invoice'),
                              ],
                              selected: _goodsKind ?? '',
                            );
                            if (v != null && mounted) {
                              setState(
                                () => _goodsKind =
                                    (v.value == null || v.value!.isEmpty)
                                    ? null
                                    : v.value,
                              );
                            }
                          },
                  ),
                if (showVnd)
                  OmniGroupRow(
                    key: const ValueKey('nk-cost-vnd'),
                    title: 'Số tiền (₫)',
                    value: _vnd > 0 ? NkFormat.vnd(_vnd) : null,
                    trailing: _vnd > 0 || ro ? null : const NkAddText(),
                    error: _errors['vnd'],
                    onTap: ro ? null : _pickVnd,
                  ),
                if (_paid)
                  ...nkPaySourceRows(
                    context,
                    keyPrefix: 'nk-cost-pay',
                    singleKey: 'nk-cost-account',
                    title: _refund ? 'Tài khoản nhận' : 'Tài khoản',
                    rows: _payRows,
                    // Hoàn tiền / giảm giá: một tài khoản nhận.
                    total: _refund ? 0 : _vnd,
                    accounts: _accounts,
                    enabled: !ro,
                    error: _multi == null
                        ? _errors['account_id']
                        : _errors['pays'] ?? nkPaySourcesProblem(_multi!, _vnd),
                    onChanged: _setPayRows,
                  ),
              ],
            ),
          ],
          const SizedBox(height: OmniGroupSection.gap),
          OmniGroupSection(
            title: 'Khoản',
            children: [
              OmniGroupRow(
                key: const ValueKey('nk-cost-name'),
                title: 'Khoản chi',
                value: _name.isEmpty ? null : _name,
                trailing: _name.isEmpty && !ro ? const NkAddText() : null,
                error: _errors['name'],
                onTap: ro ? null : _pickName,
              ),
              OmniGroupRow(
                key: const ValueKey('nk-cost-cat'),
                title: 'Nhóm',
                value: nkCostCats[_effectiveCat],
                error: _errors['cat'],
                onTap: ro ? null : _pickCat,
              ),
              if (!_yen || _vnd > 0)
                OmniGroupRow(
                  key: const ValueKey('nk-cost-vi'),
                  title: 'Trong đó VAT đầu vào',
                  value: _vi > 0 ? NkFormat.vnd(_vi) : null,
                  trailing: _vi > 0 || ro ? null : const NkAddText(),
                  error: _errors['vi'],
                  onTap: ro ? null : _pickVi,
                ),
              if (!_paid)
                OmniGroupRow(
                  key: const ValueKey('nk-cost-due'),
                  title: 'Hạn trả · nhắc trước',
                  value: _due == null
                      ? null
                      : '${NkFormat.dayMonth(_due!)} · '
                            '${_remindText(_remind ?? 2)}',
                  trailing: _due == null && !ro ? const NkAddText() : null,
                  error: _errors['due_date'] ?? _errors['remind_days'],
                  onTap: ro ? null : _pickDue,
                ),
              OmniGroupRow(
                key: const ValueKey('nk-cost-alloc'),
                title: 'Chia vào giá vốn ${Vocab.unit}',
                subtitle: _yen && _jpy > 0
                    ? (FxMoney.isLegacy(lot.fxCurrency)
                          ? 'Khoản có tiền Yên (tiền hàng) chia theo giá ¥.'
                          : 'Khoản có tiền $sym (tiền hàng) chia theo giá $sym.')
                    : null,
                value: _yen && _jpy > 0 || _alloc == 'yen'
                    ? 'Theo giá $sym'
                    : _alloc == 'cbm'
                    ? 'Theo thể tích (CBM)'
                    : 'Chia đều theo ${Vocab.unit}',
                error: _errors['alloc'],
                chevron: !(ro || (_yen && _jpy > 0)),
                onTap: ro || (_yen && _jpy > 0) ? null : _pickAlloc,
              ),
              if (!_isNew && perms.payGrid && count > 1)
                OmniGroupRow(
                  key: const ValueKey('nk-cost-pos'),
                  title: 'Vị trí trong lô',
                  value: '${_pos + 1}/$count',
                  chevron: false,
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        key: const ValueKey('nk-cost-up'),
                        tooltip: 'Đưa lên',
                        onPressed: ro || _pos <= 0 ? null : () => _move(-1),
                        icon: const Icon(LucideIcons.arrowUp),
                      ),
                      IconButton(
                        key: const ValueKey('nk-cost-down'),
                        tooltip: 'Đưa xuống',
                        onPressed: ro || _pos >= count - 1
                            ? null
                            : () => _move(1),
                        icon: const Icon(LucideIcons.arrowDown),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          if (_files.isNotEmpty || (perms.files && canEdit)) ...[
            const SizedBox(height: OmniGroupSection.gap),
            OmniGroupSection(
              key: const ValueKey('nk-cost-files'),
              title: 'Tệp · ${_files.length}',
              trailingTitle: perms.files && canEdit
                  ? TextButton(
                      key: const ValueKey('nk-cost-file-add'),
                      onPressed: _uploading || _busy ? null : _addFile,
                      child: Text(_uploading ? 'Đang tải…' : 'Thêm'),
                    )
                  : null,
              children: [
                for (final f in _files)
                  KhoFileRow(
                    key: ValueKey(
                      'nk-cost-file-${f.id.isEmpty ? f.url : f.id}',
                    ),
                    file: f,
                    onTap: () => _fileTap(f, perms.files && canEdit && !_busy),
                  ),
                if (_files.isEmpty)
                  const OmniGroupRow(title: 'Chưa có tệp', chevron: false),
              ],
            ),
          ],
          if (!_isNew && canEdit) ...[
            const SizedBox(height: OmniSpacing.sm),
            Center(
              child: TextButton(
                key: const ValueKey('nk-cost-delete'),
                onPressed: _busy ? null : _delete,
                style: TextButton.styleFrom(
                  foregroundColor: OmniColors.dangerTextOf(context),
                ),
                child: const Text('Xoá khoản'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
