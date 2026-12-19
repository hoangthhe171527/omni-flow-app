import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/error/app_exception.dart';
import '../../../core/utils/fx_money.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../application/kho_providers.dart';
import '../domain/kho_lot_models.dart';
import '../domain/kho_suppliers.dart';
import 'widgets/inventory_ui.dart';

/// Kết quả form NCC: NCC vừa lưu + người dùng bấm "Lưu và tạo đơn mua".
typedef KhoSupplierSaved = ({KhoSupplier supplier, bool newLot});

/// Mở form Thêm (khi [supplier] null) / Sửa nhà cung cấp — màn đẩy toàn màn
/// (trên thanh tab).
Future<KhoSupplierSaved?> openKhoSupplierForm(
  BuildContext context, {
  KhoSupplier? supplier,
}) => Navigator.of(context, rootNavigator: true).push<KhoSupplierSaved>(
  omniPageRoute(
    context: context,
    fullscreenDialog: true,
    builder: (_) => KhoSupplierFormPage(supplier: supplier),
  ),
);

/// Thêm / Sửa nhà cung cấp (artifact nk-supplier-form, duyệt 07/12/2026; web
/// `SupplierDialog`, `suppliers-page.tsx`): đủ ô web — tên (bắt buộc ≤ 160),
/// mã (≤ 20, để trống thì tự đặt), loại (đổi loại → tiền mặc định), tiền
/// mua, quốc gia; cho lô mới: tỉ lệ tạm tính, điều kiện giao, địa điểm giao;
/// liên hệ, điện thoại, FAX, email, địa chỉ; tài khoản công ty / cá nhân
/// (ngân hàng, chủ TK, số TK, SWIFT; tối đa 10); ghi chú. Lưu:
/// `POST|PUT /kho/suppliers` có `Idempotency-Key`; 422 dưới đúng ô (tên /
/// mã trùng). "Lưu và tạo đơn mua" chỉ khi thêm mới loại Nhập khẩu.
class KhoSupplierFormPage extends ConsumerStatefulWidget {
  const KhoSupplierFormPage({super.key, this.supplier});

  final KhoSupplier? supplier;

  @override
  ConsumerState<KhoSupplierFormPage> createState() =>
      _KhoSupplierFormPageState();
}

/// Ô nhập của một tài khoản.
class _Acct {
  _Acct(KhoAcctDraft a)
    : kind = a.kind,
      bank = TextEditingController(text: a.bank),
      owner = TextEditingController(text: a.owner),
      no = TextEditingController(text: a.no),
      swift = TextEditingController(text: a.swift);

  String kind;
  final TextEditingController bank;
  final TextEditingController owner;
  final TextEditingController no;
  final TextEditingController swift;

  KhoAcctDraft get draft => KhoAcctDraft(
    kind: kind,
    no: no.text,
    owner: owner.text,
    bank: bank.text,
    swift: swift.text,
  );

  void dispose() {
    for (final c in [bank, owner, no, swift]) {
      c.dispose();
    }
  }
}

class _KhoSupplierFormPageState extends ConsumerState<KhoSupplierFormPage> {
  late final KhoSupplierDraft _start = widget.supplier == null
      ? KhoSupplierDraft.fresh()
      : KhoSupplierDraft.of(widget.supplier!);
  late final _code = TextEditingController(text: _start.code);
  late final _name = TextEditingController(text: _start.name);
  late final _country = TextEditingController(text: _start.country);
  late final _rate = TextEditingController(text: _start.rate0);
  late final _place = TextEditingController(text: _start.iplace0);
  late final _contact = TextEditingController(text: _start.contact);
  late final _phone = TextEditingController(text: _start.phone);
  late final _fax = TextEditingController(text: _start.fax);
  late final _email = TextEditingController(text: _start.email);
  late final _address = TextEditingController(text: _start.address);
  late final _note = TextEditingController(text: _start.note);
  late String _type = _start.type;
  late String _currency = _start.currency;
  late String? _inco = _start.inco0;
  late final List<_Acct> _accts = [for (final a in _start.accts) _Acct(a)];
  late final String _origSig = _sig(_start);

  bool _busy = false;
  bool _done = false;
  Map<String, String> _errors = const {};
  String? _formError;

  bool get _isNew => widget.supplier == null;

  List<TextEditingController> get _texts => [
    _code,
    _name,
    _country,
    _rate,
    _place,
    _contact,
    _phone,
    _fax,
    _email,
    _address,
    _note,
  ];

  KhoSupplierDraft get _draft => KhoSupplierDraft(
    code: _code.text,
    name: _name.text,
    type: _type,
    currency: _currency,
    country: _country.text,
    rate0: _rate.text,
    inco0: _inco,
    iplace0: _place.text,
    contact: _contact.text,
    phone: _phone.text,
    fax: _fax.text,
    email: _email.text,
    address: _address.text,
    note: _note.text,
    accts: [for (final a in _accts) a.draft],
  );

  static String _sig(KhoSupplierDraft d) => jsonEncode(d.body());

  bool get _dirty => _sig(_draft) != _origSig;

  @override
  void dispose() {
    for (final c in _texts) {
      c.dispose();
    }
    for (final a in _accts) {
      a.dispose();
    }
    super.dispose();
  }

  void _clear(String key) {
    setState(() {
      if (_errors.containsKey(key)) _errors = {..._errors}..remove(key);
    });
  }

  /// Khoá 422 có ô hiện lỗi; khoá khác lên băng lỗi đầu form.
  static final _shown = RegExp(
    r'^(code|name|type|currency|country|rate0|inco0|iplace0|contact|phone|'
    r'fax|email|address|note|accts\.\d+\.(kind|no|owner|bank|swift))$',
  );

  Future<void> _save({required bool newLot}) async {
    if (_busy) return;
    final d = _draft;
    final local = d.validate();
    if (local.isNotEmpty) {
      setState(() {
        _errors = local;
        _formError = null;
      });
      return;
    }
    setState(() {
      _busy = true;
      _errors = const {};
      _formError = null;
    });
    try {
      final actions = ref.read(khoSupplierActionsProvider);
      final saved = _isNew
          ? await actions.create(d)
          : await actions.update(widget.supplier!.id, d);
      if (!mounted) return;
      setState(() => _done = true);
      showOmniToast(context, 'Đã lưu');
      Navigator.of(
        context,
      ).pop<KhoSupplierSaved>((supplier: saved, newLot: newLot));
    } on ValidationException catch (e) {
      if (!mounted) return;
      final errs = {
        for (final x in e.errors.entries)
          if (x.value.isNotEmpty) x.key: x.value.first,
      };
      final other = errs.entries.where((x) => !_shown.hasMatch(x.key));
      setState(() {
        _busy = false;
        _errors = errs;
        _formError = errs.isEmpty
            ? InvUi.error(e)
            : other.isEmpty
            ? null
            : other.first.value;
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _formError = InvUi.error(e);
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

  Future<void> _pickType() async {
    final v = await showInvOptions<String>(
      context: context,
      title: 'Loại',
      options: [for (final e in khoSupplierTypes.entries) (e.key, e.value)],
      selected: _type,
    );
    final t = v?.value;
    if (t == null || !mounted) return;
    setState(() {
      _type = t;
      // Đa ngành Đợt 4: sang Nhập khẩu mà đang là ngoại tệ (USD…) thì giữ.
      _currency = t == 'import' ? (FxMoney.lotCode(_currency) ?? 'JPY') : 'VND';
    });
    _clear('type');
  }

  Future<void> _pickCurrency() async {
    final v = await showInvOptions<String>(
      context: context,
      title: 'Tiền mua hàng',
      // Danh sách mã API nhận (`config/currencies.php` + VND) — đa ngành Đợt 4.
      options: khoSupplierCurrencyOptions(_currency),
      selected: _currency,
    );
    final c = v?.value;
    if (c == null || !mounted) return;
    setState(() => _currency = c);
    _clear('currency');
  }

  /// NCC nhập từ Nhật theo ô Quốc gia / Tiền mua hàng đang nhập (luật API
  /// `origin_jp`): khác Nhật thì nhãn điều kiện giao bỏ chữ "cảng Nhật".
  bool get _originJp =>
      khoOriginJp(country: _country.text, currency: _currency);

  Future<void> _pickInco() async {
    final v = await showInvOptions<String>(
      context: context,
      title: 'Điều kiện giao hàng',
      allLabel: 'Chưa chọn',
      options: [
        for (final e in khoIncoterms.keys)
          (e, khoIncoLabel(e, originJp: _originJp)!),
      ],
      selected: _inco,
    );
    if (v == null || !mounted) return;
    setState(() => _inco = v.value);
    _clear('inco0');
  }

  Widget _field(
    String key,
    String label,
    TextEditingController c, {
    required int max,
    String? hint,
    TextInputType? keyboard,
    bool required = false,
    bool multiline = false,
    TextCapitalization caps = TextCapitalization.none,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return OmniGroupField(
      key: ValueKey('kho-sup-f-$key'),
      label: label,
      required: required,
      error: _errors[key],
      child: TextField(
        key: ValueKey('kho-sup-$key-input'),
        controller: c,
        readOnly: _busy,
        keyboardType: multiline ? TextInputType.multiline : keyboard,
        textCapitalization: caps,
        minLines: multiline ? 3 : 1,
        maxLines: multiline ? null : 1,
        inputFormatters: [LengthLimitingTextInputFormatter(max)],
        textInputAction: multiline ? null : TextInputAction.next,
        style: OmniType.body.copyWith(color: scheme.onSurface),
        decoration: omniBareDecoration(InputDecoration(hintText: hint)),
        onChanged: (_) => _clear(key),
      ),
    );
  }

  List<Widget> _acctSection(int i) {
    final a = _accts[i];
    final p = 'accts.$i';
    final last = i == _accts.length - 1;
    final canAdd = last && _accts.length < KhoSupplierLimits.accts && !_busy;
    return [
      const SizedBox(height: OmniGroupSection.gap),
      OmniGroupSection(
        key: ValueKey('kho-sup-acct-$i'),
        title: 'Tài khoản ${i + 1}',
        dividerIndent: 14,
        trailingTitle: canAdd
            ? TextButton(
                key: const ValueKey('kho-sup-acct-add'),
                onPressed: () =>
                    setState(() => _accts.add(_Acct(const KhoAcctDraft()))),
                child: const Text('Thêm tài khoản'),
              )
            : null,
        children: [
          Padding(
            padding: const EdgeInsets.all(OmniSpacing.sm),
            child: OmniSegmented(
              key: ValueKey('kho-sup-acct-$i-kind'),
              compact: true,
              labels: const ['Tài khoản công ty', 'Tài khoản cá nhân'],
              index: a.kind == 'personal' ? 1 : 0,
              onChanged: _busy
                  ? (_) {}
                  : (x) => setState(
                      () => a.kind = x == 1 ? 'personal' : 'company',
                    ),
            ),
          ),
          _field(
            '$p.bank',
            'Ngân hàng',
            a.bank,
            max: KhoSupplierLimits.acctBank,
            caps: TextCapitalization.words,
          ),
          _field(
            '$p.owner',
            'Tên chủ tài khoản',
            a.owner,
            max: KhoSupplierLimits.acctOwner,
            caps: TextCapitalization.words,
          ),
          _field(
            '$p.no',
            'Số tài khoản',
            a.no,
            max: KhoSupplierLimits.acctNo,
            keyboard: TextInputType.visiblePassword,
          ),
          _field(
            '$p.swift',
            'Mã SWIFT',
            a.swift,
            max: KhoSupplierLimits.acctSwift,
            caps: TextCapitalization.characters,
          ),
          if (_accts.length > 1)
            OmniGroupRow(
              key: ValueKey('kho-sup-acct-$i-remove'),
              title: 'Bỏ tài khoản ${i + 1}',
              destructive: true,
              chevron: false,
              onTap: _busy
                  ? null
                  : () => setState(() {
                      _accts.removeAt(i).dispose();
                      _errors = {
                        for (final e in _errors.entries)
                          if (!e.key.startsWith('accts.')) e.key: e.value,
                      };
                    }),
            ),
        ],
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.supplier;
    final ready = _name.text.trim().isNotEmpty && !_busy;
    final canSave = ready && (_isNew || _dirty);
    final withLot = _isNew && _type == 'import';
    // Hai nút cạnh nhau ở khổ 390: đệm ngang 8 để chữ một dòng, không co.
    const pad = EdgeInsets.symmetric(horizontal: OmniSpacing.sm);
    final dockButton = OutlinedButton.styleFrom(padding: pad);
    final dock = OmniBottomDock(
      key: const ValueKey('kho-sup-form-dock'),
      action: Row(
        children: [
          if (withLot) ...[
            Expanded(
              child: OutlinedButton(
                key: const ValueKey('kho-sup-save-lot'),
                style: dockButton,
                onPressed: ready ? () => _save(newLot: true) : null,
                child: const Text(
                  'Lưu và tạo đơn mua',
                  maxLines: 1,
                  softWrap: false,
                ),
              ),
            ),
            const SizedBox(width: OmniSpacing.sm),
          ],
          Expanded(
            child: FilledButton(
              key: const ValueKey('kho-sup-save'),
              style: withLot ? FilledButton.styleFrom(padding: pad) : null,
              onPressed: canSave ? () => _save(newLot: false) : null,
              child: Text(
                _busy
                    ? 'Đang lưu…'
                    : _isNew
                    ? 'Lưu nhà cung cấp'
                    : 'Lưu thay đổi',
                maxLines: 1,
                softWrap: false,
              ),
            ),
          ),
        ],
      ),
    );
    return PopScope(
      canPop: _done || _busy || !_dirty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmLeave();
      },
      child: Scaffold(
        appBar: OmniAppBar(
          title: s == null ? 'Thêm nhà cung cấp' : 'Sửa thông tin ${s.name}',
          showAccount: false,
          close: true,
        ),
        body: OmniDockLayer(
          dock: dock,
          body: ListView(
            key: const ValueKey('kho-sup-form'),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: EdgeInsets.fromLTRB(
              16,
              4,
              16,
              OmniDockLayer.listBottom(context),
            ),
            children: [
              if (_formError case final e?) ...[
                OmniBanner(
                  key: const ValueKey('kho-sup-form-error'),
                  tone: OmniBannerTone.danger,
                  title: 'Chưa lưu được',
                  message: e,
                ),
                const SizedBox(height: OmniSpacing.md),
              ],
              OmniGroupSection(
                dividerIndent: 14,
                children: [
                  _field(
                    'name',
                    'Tên nhà cung cấp',
                    _name,
                    max: KhoSupplierLimits.name,
                    hint: 'Nhập tên nhà cung cấp',
                    required: true,
                    caps: TextCapitalization.words,
                  ),
                ],
              ),
              const SizedBox(height: OmniGroupSection.gap),
              OmniGroupSection(
                dividerIndent: 14,
                children: [
                  _field(
                    'code',
                    'Mã nhà cung cấp',
                    _code,
                    max: KhoSupplierLimits.code,
                    hint: 'Để trống thì tự đặt',
                    caps: TextCapitalization.characters,
                  ),
                  OmniGroupRow(
                    key: const ValueKey('kho-sup-type'),
                    title: 'Loại',
                    value: khoSupplierTypes[_type],
                    error: _errors['type'],
                    onTap: _busy ? null : _pickType,
                  ),
                  OmniGroupRow(
                    key: const ValueKey('kho-sup-currency'),
                    title: 'Tiền mua hàng',
                    value: _currency,
                    error: _errors['currency'],
                    onTap: _busy ? null : _pickCurrency,
                  ),
                  _field(
                    'country',
                    'Quốc gia',
                    _country,
                    max: KhoSupplierLimits.country,
                    hint: khoSupplierDefaultCountry.isEmpty
                        ? null
                        : khoSupplierDefaultCountry,
                    caps: TextCapitalization.words,
                  ),
                ],
              ),
              const SizedBox(height: OmniGroupSection.gap),
              OmniGroupSection(
                title: 'Cho lô mới',
                dividerIndent: 14,
                children: [
                  _field(
                    'rate0',
                    'Tỉ lệ tạm tính '
                        '(${FxMoney.rateUnitD(FxMoney.lotCode(_currency))})',
                    _rate,
                    max: 12,
                    hint: '200',
                    keyboard: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                  ),
                  OmniGroupRow(
                    key: const ValueKey('kho-sup-inco'),
                    title: 'Điều kiện giao',
                    value:
                        khoIncoLabel(_inco, originJp: _originJp) ?? 'Chưa chọn',
                    error: _errors['inco0'],
                    onTap: _busy ? null : _pickInco,
                  ),
                  _field(
                    'iplace0',
                    'Địa điểm giao',
                    _place,
                    max: KhoSupplierLimits.iplace,
                    hint: 'VD: Cát Lái',
                    caps: TextCapitalization.words,
                  ),
                ],
              ),
              const SizedBox(height: OmniGroupSection.gap),
              OmniGroupSection(
                title: 'Liên hệ',
                dividerIndent: 14,
                children: [
                  _field(
                    'contact',
                    'Người liên hệ',
                    _contact,
                    max: KhoSupplierLimits.contact,
                    caps: TextCapitalization.words,
                  ),
                  _field(
                    'phone',
                    'Điện thoại',
                    _phone,
                    max: KhoSupplierLimits.phone,
                    keyboard: TextInputType.phone,
                  ),
                  _field(
                    'fax',
                    'FAX',
                    _fax,
                    max: KhoSupplierLimits.fax,
                    keyboard: TextInputType.phone,
                  ),
                  _field(
                    'email',
                    'Email',
                    _email,
                    max: KhoSupplierLimits.email,
                    keyboard: TextInputType.emailAddress,
                  ),
                  _field(
                    'address',
                    'Địa chỉ',
                    _address,
                    max: KhoSupplierLimits.address,
                    keyboard: TextInputType.streetAddress,
                  ),
                ],
              ),
              for (var i = 0; i < _accts.length; i++) ..._acctSection(i),
              const SizedBox(height: OmniGroupSection.gap),
              OmniGroupSection(
                dividerIndent: 14,
                children: [
                  _field(
                    'note',
                    'Ghi chú',
                    _note,
                    max: KhoSupplierLimits.note,
                    hint: 'Điều khoản thanh toán…',
                    multiline: true,
                    caps: TextCapitalization.sentences,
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
