import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/utils/decimal_input.dart';
import '../../../core/utils/fx_money.dart';

import '../../../core/error/app_exception.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../inventory/inventory.dart';
import '../application/nk_actions.dart';
import '../application/nk_providers.dart';
import '../domain/nk_format.dart';
import '../domain/nk_lot_form.dart';
import '../domain/nk_lot_grid.dart';
import 'lot_items_page.dart';
import 'widgets/nk_fields.dart';
import 'widgets/nk_lot_code_sheet.dart';

/// Kết quả của form khi lô bị xoá (màn mở form rời khỏi lô đó).
const nkLotDeleted = 'deleted';

/// Lô hàng mới / Sửa chi tiết lô — màn đẩy (artifact nk-lot-new · nk-lot-del,
/// duyệt 07/12/2026; web `LotFormDialog`). Đủ ô như web: mã (≤ 60), NCC (chỉ
/// NCC đang giao dịch; chọn NCC điền sẵn tỉ lệ, điều kiện, địa điểm), số
/// invoice, giá trên invoice ¥ (`nk.dot4` + `kho.cost`), ngày đặt / giao hàng /
/// dự kiến về kho, tỉ lệ tạm tính, điều kiện giao (7), địa điểm giao,
/// container, seal, VAT NK không khấu trừ, mở bán trước; "Hàng của lô" mở màn
/// cây. Lô đã về kho: danh sách hàng chỉ xem. Lưu: `POST|PUT /kho/lots` có
/// `Idempotency-Key`; 422 dưới đúng ô; serial máy chủ báo trùng tô đỏ.
/// Xoá lô (`kho.settings`): hỏi lại; 422 → "Chưa xóa được lô này" + lý do.
///
/// Trả [KhoLot] vừa lưu, hoặc [nkLotDeleted].
class NkLotFormPage extends ConsumerStatefulWidget {
  const NkLotFormPage({super.key, this.lotId, this.supplierId});

  /// null = lô mới.
  final String? lotId;

  /// Lô mới điền sẵn NCC này ("Tạo đơn mua từ …" ở hồ sơ NCC, NK-4): tỉ lệ,
  /// điều kiện, địa điểm giao theo NCC như khi chọn tay. NCC ngừng giao dịch
  /// thì bỏ qua.
  final String? supplierId;

  @override
  ConsumerState<NkLotFormPage> createState() => _NkLotFormPageState();
}

class _NkLotFormPageState extends ConsumerState<NkLotFormPage> {
  bool _ready = false;
  KhoLot? _lot;
  late NkLotDraft _d;
  late String _origSig;
  bool _busy = false;
  bool _done = false;
  Map<String, String> _errors = const {};
  String? _formError;

  /// Bước đang mở (Bản Chính): 0 = Thông tin lô, 1 = Hàng trong lô.
  int _step = 0;

  static bool _isItemKey(String k) =>
      k.startsWith('items') || k.startsWith('news');

  /// Serial máy chủ báo trùng khi lưu — ô tô đỏ tới khi sửa.
  Set<String> _taken = const {};

  late bool _presetPending = widget.lotId == null && widget.supplierId != null;

  bool get _isNew => widget.lotId == null;
  bool get _received => _lot?.arrived ?? false;

  String _sig(NkLotDraft d) => jsonEncode(
    nkLotBody(
      d,
      withItems: true,
      withInvoiceYen: true,
      unitKind: '',
      qtyKind: '',
    ),
  );

  bool get _dirty => _ready && _sig(_d) != _origSig;

  void _init(KhoLot? lot) {
    _ready = true;
    _lot = lot;
    _d = lot == null
        ? NkLotDraft.fresh(ref.read(nkTodayProvider))
        : NkLotDraft.of(lot);
    _origSig = _sig(_d);
  }

  /// Điền NCC của [NkLotFormPage.supplierId] khi danh sách NCC đã tải.
  void _applyPreset() {
    final list = ref.watch(nkSuppliersProvider).valueOrNull;
    if (list == null) return;
    _presetPending = false;
    final hit = list.where((s) => s.id == widget.supplierId).firstOrNull;
    if (hit == null || hit.off) return;
    _d = _d.withSupplier(hit, isNew: true);
    _origSig = _sig(_d);
  }

  void _set(NkLotDraft d, [String? clearError]) => setState(() {
    _d = d;
    if (clearError != null && _errors.containsKey(clearError)) {
      _errors = {..._errors}..remove(clearError);
    }
  });

  Future<String?> _prompt(
    String title,
    String value,
    int max, {
    String? hint,
    String? key,
    bool optional = true,
  }) async {
    final v = await showOmniPrompt(
      context: context,
      title: title,
      confirmLabel: 'Xong',
      hintText: hint,
      initialValue: value,
      maxLength: max,
      optional: optional,
      fieldKey: key == null ? null : ValueKey(key),
    );
    return v?.trim();
  }

  Future<void> _pickSupplier(List<KhoSupplier> all) async {
    final shown = [
      for (final s in all)
        if (!s.off || s.id == _lot?.supplierId) s,
    ];
    if (shown.isEmpty) {
      showOmniToast(context, 'Chưa có nhà cung cấp. Thêm ở Nhà cung cấp.');
      return;
    }
    final picked = await showOmniSheet<KhoSupplier>(
      context: context,
      expand: shown.length > 8,
      builder: (sheet) => OmniSheetBody(
        header: const OmniSheetHeader(title: 'Nhà cung cấp'),
        children: [
          OmniGroupSection(
            children: [
              for (final s in shown)
                OmniGroupRow(
                  key: ValueKey('nk-lot-supplier-${s.id}'),
                  title: s.name,
                  selected: s.id == _d.supplierId,
                  chevron: false,
                  onTap: () => Navigator.of(sheet).pop(s),
                ),
            ],
          ),
        ],
      ),
    );
    if (picked != null && mounted) {
      _set(_d.withSupplier(picked, isNew: _isNew), 'supplier_id');
    }
  }

  Future<void> _pickDate(
    String field,
    String title,
    String? value,
    void Function(String? v) apply,
  ) async {
    if (value != null) {
      final pick = await showInvOptions<String>(
        context: context,
        title: title,
        options: const [('change', 'Đổi ngày'), ('clear', 'Bỏ ngày')],
      );
      if (!mounted || pick == null) return;
      if (pick.value == 'clear') {
        apply(null);
        return;
      }
    }
    final now = NkFormat.parse(ref.read(nkTodayProvider)) ?? DateTime.now();
    final d = await pickOmniDate(
      context: context,
      initialDate: NkFormat.parse(value) ?? now,
      firstDate: DateTime(now.year - 3),
      lastDate: DateTime(now.year + 2, 12, 31),
      helpText: title,
    );
    if (d != null && mounted) apply(NkFormat.ymd(d));
  }

  Future<void> _pickRate() async {
    final v = await _prompt(
      'Tỉ lệ tạm tính (${NkFormat.rateUnit(_d.fxCurrency)})',
      _d.rate == null ? '' : NkFormat.rate(_d.rate!),
      12,
      hint: '210,00',
      key: 'nk-lot-rate-input',
    );
    if (v == null || !mounted) return;
    if (v.isEmpty) {
      _set(_d.copyWith(rate: () => null), 'rate');
      return;
    }
    final n = parseDecimalInput(v);
    if (n == null || n <= 0) {
      setState(() => _errors = {..._errors, 'rate': 'Nhập tỉ lệ lớn hơn 0.'});
      return;
    }
    _set(_d.copyWith(rate: () => n), 'rate');
  }

  Future<void> _pickInco(KhoSupplier? supplier) async {
    final v = await showInvOptions<String>(
      context: context,
      title: 'Điều kiện giao hàng',
      allLabel: 'Chưa chọn',
      options: [
        for (final e in nkIncoterms.keys)
          (e, nkIncoLabel(e, supplier: supplier, currency: _d.fxCurrency)!),
      ],
      selected: _d.inco,
    );
    if (v != null && mounted) _set(_d.copyWith(inco: () => v.value), 'inco');
  }

  Future<void> _pickPresale() async {
    final v = await showInvOptions<String>(
      context: context,
      title: 'Mở bán trước',
      options: [for (final e in nkPresaleModes.entries) (e.key, e.value)],
      selected: _d.presaleMode,
    );
    if (v?.value != null && mounted) {
      _set(_d.copyWith(presaleMode: v!.value), 'presale_mode');
    }
  }

  /// Ngoại tệ của lô (đa ngành Đợt 4): đổi được khi lô mới, hoặc lô chưa về,
  /// chưa chốt, chưa có khoản chi (API `fx_currency_locked`). Đổi mã thì số
  /// ngoại tệ đã nhập giữ nguyên chữ số — kiểm lại giá và tỉ lệ.
  bool get _fxEditable => _isNew || _fxLockReason == null;

  /// Một dòng lý do khi lô đã khoá ngoại tệ (artifact da-nganh-ui B).
  String? get _fxLockReason {
    final l = _lot;
    if (l == null) return null;
    final c = l.fxCurrency;
    if (l.arrived) return 'Lô đã về kho nên giữ ngoại tệ $c.';
    if (l.closed) return 'Lô đã chốt giá vốn nên giữ ngoại tệ $c.';
    if ((l.costs ?? const []).isNotEmpty) {
      return 'Lô đã có khoản trả nên giữ ngoại tệ $c.';
    }
    return null;
  }

  /// Đổi ngoại tệ (artifact da-nganh-ui B, câu chốt 4): chọn mã khác mở ngay
  /// khay nhập TỈ LỆ MỚI (bắt buộc — số đã lưu đổi nghĩa theo đơn vị mới, API
  /// 422 `errors.rate` khi thiếu); giá đã nhập giữ nguyên chữ số, một dòng
  /// nhắc kiểm lại. Huỷ khay thì giữ mã cũ.
  Future<void> _pickCurrency() async {
    final v = await showInvOptions<String>(
      context: context,
      title: 'Ngoại tệ của lô',
      options: [for (final c in FxMoney.codes) (c, c)],
      selected: _d.fxCurrency,
    );
    final c = v?.value;
    if (c == null || c == _d.fxCurrency || !mounted) return;
    final priced =
        _d.invoiceYen ??
        _d.items.map((i) => i.yen).nonNulls.firstOrNull ??
        _d.news.map((n) => n.yen).nonNulls.firstOrNull;
    final code = _d.code.trim();
    final n = await showMoneyKeypad(
      context: context,
      title: 'Đổi sang $c',
      subtitle: [
        if (code.isNotEmpty) 'Lô $code',
        if (!_isNew) 'chưa có khoản trả',
      ].join(' · '),
      unit: '',
      decimals: 2,
      caption: 'Tỉ lệ tạm tính mới · ${NkFormat.perFx(c)}',
      notice: priced == null
          ? null
          : 'Giá đã nhập giữ nguyên số: ${FxMoney.digits(priced, c)} sẽ là '
                '$c. Kiểm lại giá từng ${Vocab.unit}.',
      confirmLabel: 'Đổi sang $c',
      requirePositive: true,
    );
    if (n == null || n <= 0 || !mounted) return;
    setState(() {
      _d = _d.copyWith(fxCurrency: c, rate: () => n / 100);
      _errors = {..._errors}
        ..remove('fx_currency')
        ..remove('rate');
    });
  }

  Future<void> _pickInvoiceYen() async {
    final v = await showMoneyKeypad(
      context: context,
      title: 'Giá trên invoice (${NkFormat.fxSymbol(_d.fxCurrency)})',
      initial: _d.invoiceYen,
      unit: NkFormat.fxUnit(_d.fxCurrency),
      decimals: _d.fxExponent,
    );
    if (v != null && mounted) {
      _set(_d.copyWith(invoiceYen: () => v > 0 ? v : null), 'invoice_fx');
    }
  }

  Future<void> _openItems() async {
    final next = await Navigator.of(context).push<NkLotDraft>(
      omniPageRoute(
        context: context,
        builder: (_) =>
            NkLotItemsPage.draft(draft: _d, code: _d.code, taken: _taken),
      ),
    );
    if (next != null && mounted) _set(next);
  }

  Future<void> _save(NkPerms perms, NkKinds kinds) async {
    final withItems = !_received && perms.editItems;
    final err = nkValidateLot(_d, withItems: withItems);
    if (err != null) {
      setState(() {
        _formError = err;
        // Ngoài mã lô, mọi lỗi kiểm trước là của hàng trong lô.
        _step = _d.code.trim().isEmpty ? 0 : 1;
        if (_d.code.trim().isEmpty) {
          _errors = {..._errors, 'code': err};
        }
      });
      return;
    }
    setState(() {
      _busy = true;
      _formError = null;
      _errors = const {};
      _taken = const {};
    });
    final body = nkLotBody(
      _d,
      origPresale: _lot?.presaleMode,
      origCurrency: _lot?.fxCurrency,
      withItems: withItems,
      withInvoiceYen: perms.invoiceYen,
      unitKind: kinds.unitDefault,
      qtyKind: kinds.qtyDefault,
    );
    try {
      final actions = ref.read(nkActionsProvider);
      final saved = _isNew
          ? await actions.createLot(body)
          : await actions.updateLot(widget.lotId!, body);
      if (!mounted) return;
      setState(() => _done = true);
      showOmniToast(context, 'Đã lưu lô ${saved.code}');
      Navigator.of(context).pop(saved);
    } on Object catch (e) {
      if (!mounted) return;
      final errs = nkFieldErrors(e);
      setState(() {
        _busy = false;
        _errors = errs;
        _taken = nkServerDupKeys(_d, errs);
        _formError = errs.isEmpty
            ? nkErrorText(e)
            : (errs['items'] ?? errs['news'] ?? errs.values.first);
        // Lỗi chỉ ở hàng của lô thì mở bước Hàng trong lô.
        if (errs.isNotEmpty) {
          _step = errs.keys.every(_isItemKey) ? 1 : 0;
        }
      });
    }
  }

  Future<void> _delete() async {
    final lot = _lot!;
    // Bản Chính 16/12 (N5): xoá lô là phá huỷ mức cao → gõ lại mã lô.
    final code = await showNkLotCodeSheet(
      context,
      title: 'Xóa lô ${lot.code}?',
      message:
          'Lô chưa nhận hàng nên xóa không ảnh hưởng tồn kho. Không khôi '
          'phục được.',
      confirmLabel: 'Xóa lô',
      lotCode: lot.code,
      keyPrefix: 'nk-lot-del',
    );
    if (code == null || !mounted) return;
    setState(() {
      _busy = true;
      _formError = null;
    });
    try {
      await ref.read(nkActionsProvider).deleteLot(lot.id, code);
      if (!mounted) return;
      setState(() => _done = true);
      showOmniToast(context, 'Đã xóa lô ${lot.code}');
      Navigator.of(context).pop(nkLotDeleted);
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      final reasons = e is ValidationException
          ? nkDeleteReasons(e.errors)
          : const <String>[];
      if (reasons.isEmpty) {
        setState(() => _formError = nkErrorText(e));
        return;
      }
      await showOmniGlassDialog<void>(
        context: context,
        builder: (dialog) => OmniGlassAlert(
          key: const ValueKey('nk-lot-del-blocked'),
          title: 'Chưa xóa được lô này',
          message: [for (final r in reasons) '• $r'].join('\n'),
          actions: [
            OmniAlertAction(
              key: const ValueKey('nk-lot-del-ok'),
              label: 'Đã hiểu',
              strong: true,
              onPressed: () => Navigator.of(dialog).pop(),
            ),
          ],
        ),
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
      setState(() => _done = true);
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(nkPermsProvider);
    final title = _isNew ? 'Lô hàng mới' : 'Sửa chi tiết lô';
    if (!perms.lotWrite) {
      return Scaffold(
        appBar: OmniAppBar(title: title),
        body: OmniEmptyState(
          icon: LucideIcons.lock,
          tone: OmniEmptyTone.neutral,
          title: 'Bạn chưa có quyền tạo, sửa lô',
          message: 'Cần quyền “Lập phiếu nhập kho” (kho.write).',
          actionLabel: 'Quay lại',
          onAction: () => Navigator.of(context).maybePop(),
        ),
      );
    }
    if (!_ready) {
      if (_isNew) {
        _init(null);
      } else {
        final async = ref.watch(nkKhoLotProvider(widget.lotId!));
        final lot = async.valueOrNull;
        if (lot != null) {
          _init(lot);
        } else {
          return Scaffold(
            appBar: OmniAppBar(title: title),
            body: async.hasError
                ? OmniEmptyState(
                    icon: LucideIcons.circleAlert,
                    tone: OmniEmptyTone.neutral,
                    title: 'Không tải được lô',
                    message: 'Máy chủ đang bận hoặc mất kết nối.',
                    actionLabel: 'Thử lại',
                    onAction: () =>
                        ref.invalidate(nkKhoLotProvider(widget.lotId!)),
                  )
                : const OmniSkeletonList(count: 8, height: 52),
          );
        }
      }
    }
    if (_presetPending) _applyPreset();
    final kinds = nkKindsOf(
      ref.watch(nkKhoMetaProvider).valueOrNull ?? const KhoMeta(),
    );
    final stage = _lot?.stage.label ?? KhoLotStage.ordered.label;
    return PopScope(
      canPop: _done || !_dirty || _busy,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmLeave();
      },
      child: Scaffold(
        appBar: OmniAppBar(
          title: _isNew ? title : 'Lô ${_lot!.code}',
          subtitle: _isNew ? 'Chặng: $stage' : '$title · Chặng: $stage',
          close: true,
        ),
        body: _form(context, perms, kinds),
      ),
    );
  }

  Widget _form(BuildContext context, NkPerms perms, NkKinds kinds) {
    final suppliers = ref.watch(nkSuppliersProvider).valueOrNull ?? const [];
    final supplierName =
        suppliers.where((s) => s.id == _d.supplierId).firstOrNull?.name ??
        _lot?.supplierName;
    final ro = _busy;
    final today = ref.watch(nkTodayProvider);
    String dayText(String? v) => v == null
        ? ''
        : v == today
        ? 'Hôm nay, ${NkFormat.dayMonth(v)}'
        : NkFormat.date(v);
    Widget? add(bool empty) => empty && !ro ? const NkAddText() : null;
    // Ngoại tệ (artifact da-nganh-ui B, câu chốt 3): hiện khi công ty có
    // ngoại tệ khác JPY — NCC nhập khẩu hoặc chính lô này.
    final supplier = suppliers.where((s) => s.id == _d.supplierId).firstOrNull;
    final supCur = FxMoney.lotCode(supplier?.currency);
    final showFx =
        !FxMoney.isLegacy(_d.fxCurrency) ||
        !FxMoney.isLegacy(_lot?.fxCurrency) ||
        _errors['fx_currency'] != null ||
        suppliers.any(
          (x) => switch (FxMoney.lotCode(x.currency)) {
            final c? => !FxMoney.isLegacy(c),
            null => false,
          },
        );
    final fxLock = !_fxEditable;
    final fxValue = supCur == _d.fxCurrency
        ? '${_d.fxCurrency} · theo NCC'
        : _d.fxCurrency;
    final kept = _d.keptItems.length;
    final newsN = _d.keptNews.length;
    final dups = nkDuplicateSerialRowsCount(_d, _taken);
    final dock = OmniBottomDock(
      key: const ValueKey('nk-lot-form-dock'),
      extra: [
        if (_step == 0)
          OutlinedButton(
            key: const ValueKey('nk-lot-form-next'),
            onPressed: () => setState(() => _step = 1),
            child: const Text('Tiếp: Hàng trong lô'),
          ),
      ],
      action: FilledButton(
        key: const ValueKey('nk-lot-save'),
        onPressed: _d.ready && !_busy && (_isNew || _dirty)
            ? () => _save(perms, kinds)
            : null,
        child: Text(_busy ? 'Đang lưu…' : 'Lưu lô hàng'),
      ),
    );
    return OmniDockLayer(
      dock: dock,
      body: ListView(
        key: const ValueKey('nk-lot-form'),
        padding: EdgeInsets.fromLTRB(
          16,
          4,
          16,
          OmniDockLayer.listBottom(context, rows: _step == 0 ? 2 : 1),
        ),
        children: [
          if (_formError case final e?) ...[
            OmniBanner(
              key: const ValueKey('nk-lot-form-error'),
              tone: OmniBannerTone.danger,
              title: 'Chưa lưu được',
              message: e,
            ),
            const SizedBox(height: OmniSpacing.md),
          ],
          // Hai bước trong một màn (Bản Chính, artifact app "Sửa lô").
          OmniSegmented(
            key: const ValueKey('nk-lot-form-steps'),
            labels: const ['Thông tin lô', 'Hàng trong lô'],
            counts: [null, kept + newsN],
            index: _step,
            onChanged: (i) => setState(() => _step = i),
          ),
          const SizedBox(height: OmniGroupSection.gap),
          if (_step == 1) ...[
            _itemsSection(perms, kept, newsN, dups),
          ] else ...[
            OmniGroupSection(
              title: 'Đơn hàng',
              children: [
                OmniGroupRow(
                  key: const ValueKey('nk-lot-code'),
                  title: 'Mã lô',
                  value: _d.code.isEmpty ? null : _d.code,
                  trailing: add(_d.code.isEmpty),
                  error: _errors['code'],
                  onTap: ro
                      ? null
                      : () async {
                          final v = await _prompt(
                            'Mã lô',
                            _d.code,
                            60,
                            hint: 'NK43842',
                            key: 'nk-lot-code-input',
                            optional: false,
                          );
                          if (v != null && mounted) {
                            _set(_d.copyWith(code: v), 'code');
                          }
                        },
                ),
                OmniGroupRow(
                  key: const ValueKey('nk-lot-supplier'),
                  title: 'Nhà cung cấp',
                  value: supplierName,
                  trailing: add(_d.supplierId == null),
                  error: _errors['supplier_id'],
                  onTap: ro ? null : () => _pickSupplier(suppliers),
                ),
                OmniGroupRow(
                  key: const ValueKey('nk-lot-invoice'),
                  title: 'Số invoice',
                  value: _d.invoice.isEmpty ? null : _d.invoice,
                  trailing: add(_d.invoice.isEmpty),
                  error: _errors['invoice'],
                  onTap: ro
                      ? null
                      : () async {
                          final v = await _prompt(
                            'Số invoice',
                            _d.invoice,
                            60,
                            key: 'nk-lot-invoice-input',
                          );
                          if (v != null && mounted) {
                            _set(_d.copyWith(invoice: v), 'invoice');
                          }
                        },
                ),
                if (perms.invoiceYen)
                  OmniGroupRow(
                    key: const ValueKey('nk-lot-invoice-yen'),
                    title:
                        'Giá trên invoice (${NkFormat.fxSymbol(_d.fxCurrency)})',
                    value: _d.invoiceYen == null
                        ? null
                        : NkFormat.fx(_d.invoiceYen!, _d.fxCurrency),
                    trailing: add(_d.invoiceYen == null),
                    error: _errors['invoice_fx'],
                    onTap: ro ? null : _pickInvoiceYen,
                  ),
              ],
            ),
            const SizedBox(height: OmniGroupSection.gap),
            OmniGroupSection(
              title: 'Ngày',
              children: [
                for (final (field, label, value, apply) in [
                  (
                    'invoice_date',
                    'Ngày invoice',
                    _d.invoiceDate,
                    (String? v) =>
                        _set(_d.copyWith(invoiceDate: () => v), 'invoice_date'),
                  ),
                  (
                    'ordered_at',
                    'Ngày đặt',
                    _d.orderedAt,
                    (String? v) =>
                        _set(_d.copyWith(orderedAt: () => v), 'ordered_at'),
                  ),
                  (
                    'delivered_at',
                    'Ngày giao hàng',
                    _d.deliveredAt,
                    (String? v) =>
                        _set(_d.copyWith(deliveredAt: () => v), 'delivered_at'),
                  ),
                  (
                    'eta',
                    'Dự kiến về kho',
                    _d.eta,
                    (String? v) => _set(_d.copyWith(eta: () => v), 'eta'),
                  ),
                ])
                  OmniGroupRow(
                    key: ValueKey('nk-lot-$field'),
                    title: label,
                    value: value == null ? null : dayText(value),
                    trailing: add(value == null),
                    error: _errors[field],
                    onTap: ro
                        ? null
                        : () => _pickDate(field, label, value, apply),
                  ),
              ],
            ),
            const SizedBox(height: OmniGroupSection.gap),
            OmniGroupSection(
              title: 'Tiền',
              footer: [
                if (showFx && fxLock) ?_fxLockReason,
                ?nkIncoHint(_d.inco),
              ].join('\n').emptyNull,
              children: [
                // Gói piano (chỉ ¥: mọi NCC và lô là JPY) không hiện dòng này —
                // màn y như trước; công ty có NCC / lô ngoại tệ khác thì hiện.
                if (showFx)
                  OmniGroupRow(
                    key: const ValueKey('nk-lot-fx-currency'),
                    title: 'Ngoại tệ',
                    value: fxLock ? null : fxValue,
                    error: _errors['fx_currency'],
                    chevron: !fxLock && !ro,
                    trailing: fxLock
                        ? Row(
                            key: const ValueKey('nk-lot-fx-locked'),
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                LucideIcons.lock,
                                size: 14,
                                color: Theme.of(
                                  context,
                                ).colorScheme.onSurfaceVariant,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                _d.fxCurrency,
                                style: OmniType.body.copyWith(
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          )
                        : null,
                    onTap: ro || fxLock ? null : _pickCurrency,
                  ),
                OmniGroupRow(
                  key: const ValueKey('nk-lot-rate'),
                  title: 'Tỉ lệ tạm tính',
                  value: _d.rate == null
                      ? null
                      : '${NkFormat.rate(_d.rate!)} ${NkFormat.perFx(_d.fxCurrency)}',
                  trailing: add(_d.rate == null),
                  error: _errors['rate'],
                  onTap: ro ? null : _pickRate,
                ),
                OmniGroupRow(
                  key: const ValueKey('nk-lot-inco'),
                  title: 'Điều kiện giao hàng',
                  value:
                      nkIncoLabel(
                        _d.inco,
                        supplier: supplier,
                        currency: _d.fxCurrency,
                      ) ??
                      'Chưa chọn',
                  error: _errors['inco'],
                  onTap: ro ? null : () => _pickInco(supplier),
                ),
                OmniGroupRow(
                  key: const ValueKey('nk-lot-place'),
                  title: 'Địa điểm giao',
                  value: _d.incoPlace.isEmpty ? null : _d.incoPlace,
                  trailing: add(_d.incoPlace.isEmpty),
                  error: _errors['inco_place'],
                  onTap: ro
                      ? null
                      : () async {
                          final v = await _prompt(
                            'Địa điểm giao',
                            _d.incoPlace,
                            120,
                            hint: 'VD: Cát Lái, Osaka',
                            key: 'nk-lot-place-input',
                          );
                          if (v != null && mounted) {
                            _set(_d.copyWith(incoPlace: v), 'inco_place');
                          }
                        },
                ),
              ],
            ),
            const SizedBox(height: OmniGroupSection.gap),
            OmniGroupSection(
              title: 'Vận chuyển',
              children: [
                for (final (field, label, value, hint) in [
                  (
                    'container',
                    'Số container',
                    _d.container,
                    'VD: TGHU1234567',
                  ),
                  ('seal', 'Số seal', _d.seal, null),
                ])
                  OmniGroupRow(
                    key: ValueKey('nk-lot-$field'),
                    title: label,
                    value: value.isEmpty ? null : value,
                    trailing: add(value.isEmpty),
                    error: _errors[field],
                    onTap: ro
                        ? null
                        : () async {
                            final v = await _prompt(
                              label,
                              value,
                              40,
                              hint: hint,
                              key: 'nk-lot-$field-input',
                            );
                            if (v == null || !mounted) return;
                            _set(
                              field == 'container'
                                  ? _d.copyWith(container: v)
                                  : _d.copyWith(seal: v),
                              field,
                            );
                          },
                  ),
              ],
            ),
            const SizedBox(height: OmniGroupSection.gap),
            OmniGroupSection(
              title: 'Cài đặt lô',
              dividerIndent: 16,
              children: [
                if (!_received)
                  OmniGroupRow(
                    key: const ValueKey('nk-lot-presale'),
                    title: 'Mở bán trước',
                    value: nkPresaleModes[_d.presaleMode],
                    error: _errors['presale_mode'],
                    onTap: ro ? null : _pickPresale,
                  ),
                OmniGroupRow(
                  key: const ValueKey('nk-lot-vat-into-cost'),
                  title: 'VAT nhập khẩu vào giá vốn',
                  value: switch (_d.vatIntoCost) {
                    true => 'Tính vào giá vốn',
                    false => 'Khấu trừ riêng',
                    null => 'Theo công ty',
                  },
                  error: _errors['vat_into_cost'],
                  onTap: ro
                      ? null
                      : () async {
                          final r = await showInvOptions<bool>(
                            context: context,
                            title: 'VAT nhập khẩu',
                            allLabel: 'Theo cài đặt công ty',
                            options: const [
                              (true, 'Tính vào giá vốn'),
                              (false, 'Khấu trừ riêng'),
                            ],
                            selected: _d.vatIntoCost,
                          );
                          if (r == null || !mounted) return;
                          _set(
                            _d.copyWith(vatIntoCost: () => r.value),
                            'vat_into_cost',
                          );
                        },
                ),
              ],
            ),
          ],
          if (!_isNew && !_received && perms.settings) ...[
            const SizedBox(height: OmniSpacing.sm),
            Center(
              child: TextButton(
                key: const ValueKey('nk-lot-delete'),
                onPressed: _busy ? null : _delete,
                style: TextButton.styleFrom(
                  foregroundColor: OmniColors.dangerTextOf(context),
                ),
                child: const Text('Xóa lô'),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _itemsSection(NkPerms perms, int kept, int newsN, int dups) {
    final sum = [
      '$kept ${Vocab.unit}',
      if (perms.cost && _d.sumYen > 0) NkFormat.fx(_d.sumYen, _d.fxCurrency),
    ].join(' · ');
    if (_received) {
      return OmniGroupSection(
        title: 'Hàng của lô',
        footer: 'Lô đã về kho: không sửa danh sách hàng được nữa.',
        children: [
          OmniGroupRow(
            title: 'Hàng cũ · theo từng ${Vocab.unit}',
            value: '$kept ${Vocab.unit}',
            chevron: false,
          ),
          OmniGroupRow(
            title: 'Hàng mới đi chung lô',
            value: '$newsN model',
            chevron: false,
          ),
        ],
      );
    }
    final editable = perms.editItems && !_busy;
    return OmniGroupSection(
      key: const ValueKey('nk-lot-items-section'),
      title: 'Hàng của lô',
      trailingTitle: Text(
        sum,
        style: OmniType.caption.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
          fontFeatures: OmniType.tabular,
        ),
      ),
      footer: perms.editItems
          ? null
          : 'Cần thêm quyền “Xem giá Yên, giá vốn” để sửa danh sách hàng: '
                'máy chủ ghi lại giá Yên của mọi ${Vocab.unit} khi lưu.',
      children: [
        OmniGroupRow(
          key: const ValueKey('nk-lot-items'),
          title: 'Hàng cũ · theo từng ${Vocab.unit}',
          value: '$kept ${Vocab.unit}',
          error: dups > 0
              ? '$dups serial trùng'
              : (_errors.keys.any((k) => k.startsWith('items'))
                    ? (_errors['items'] ?? 'Có ${Vocab.unit} cần sửa')
                    : null),
          onTap: editable ? _openItems : null,
          chevron: editable,
        ),
        OmniGroupRow(
          key: const ValueKey('nk-lot-news'),
          title: 'Hàng mới đi chung lô',
          value: '$newsN model',
          error: _errors.keys.any((k) => k.startsWith('news'))
              ? (_errors['news'] ?? 'Có dòng hàng mới cần sửa')
              : null,
          onTap: editable ? _openItems : null,
          chevron: editable,
        ),
      ],
    );
  }
}

/// Số dòng serial trùng (trong lưới hoặc máy chủ báo).
int nkDuplicateSerialRowsCount(NkLotDraft d, Set<String> taken) =>
    nkDuplicateSerialRows(d.items, taken).length;

extension on String {
  String? get emptyNull => isEmpty ? null : this;
}
