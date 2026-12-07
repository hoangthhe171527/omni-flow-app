import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/error/app_exception.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../inventory/domain/kho_suppliers.dart' show KhoAcctDraft;
import '../application/nk_actions.dart';
import '../application/nk_providers.dart';
import '../domain/nk_forwarders.dart';
import 'widgets/nk_fields.dart';

/// Kết quả form đại lý: đại lý vừa lưu, hoặc [deleted] khi vừa xoá.
typedef NkFwdFormResult = ({NkForwarder? saved, bool deleted});

/// Mở form Thêm (khi [forwarder] null) / Sửa đại lý — màn đẩy toàn màn
/// (trên thanh tab).
Future<NkFwdFormResult?> openNkForwarderForm(
  BuildContext context, {
  NkForwarder? forwarder,
}) => Navigator.of(context, rootNavigator: true).push<NkFwdFormResult>(
  omniPageRoute(
    context: context,
    fullscreenDialog: true,
    builder: (_) => NkForwarderFormPage(forwarder: forwarder),
  ),
);

/// Thêm / Sửa đại lý hải quan (artifact nk-fwd-form · nk-fwd-del, duyệt
/// 07/12/2026; web `ForwarderDialog`): tên đơn vị (bắt buộc ≤ 160), tên viết
/// tắt, MST, người liên hệ chính, điện thoại, email, cảng làm hàng, địa chỉ;
/// tài khoản công ty / cá nhân (tối đa 10); số nhân sự, nghiệp vụ; nhân sự
/// làm việc (≤ 20); dịch vụ; ghi chú; Ngừng dùng (khi sửa). Lưu `POST|PUT
/// /nk/forwarders` (`nk.write`), 422 dưới đúng ô. "Xoá đại lý" (`nk.settings`):
/// còn lô / có bảng kê → một hộp chặn gộp cả hai lý do + "Ngừng dùng".
class NkForwarderFormPage extends ConsumerStatefulWidget {
  const NkForwarderFormPage({super.key, this.forwarder});

  final NkForwarder? forwarder;

  @override
  ConsumerState<NkForwarderFormPage> createState() =>
      _NkForwarderFormPageState();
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

class _NkForwarderFormPageState extends ConsumerState<NkForwarderFormPage> {
  late final NkFwdDraft _start = widget.forwarder == null
      ? const NkFwdDraft()
      : NkFwdDraft.of(widget.forwarder!);
  late final _name = TextEditingController(text: _start.name);
  late final _short = TextEditingController(text: _start.short);
  late final _tax = TextEditingController(text: _start.tax);
  late final _contact = TextEditingController(text: _start.contact);
  late final _phone = TextEditingController(text: _start.phone);
  late final _email = TextEditingController(text: _start.email);
  late final _ports = TextEditingController(text: _start.ports);
  late final _address = TextEditingController(text: _start.address);
  late final _staff = TextEditingController(text: _start.staff);
  late final _biz = TextEditingController(text: _start.biz);
  late final _note = TextEditingController(text: _start.note);
  late List<String> _services = [..._start.services];
  late bool _off = _start.off;
  late List<NkFwdPerson> _people = [
    for (final p in _start.people)
      if (!p.blank) p,
  ];
  late final List<_Acct> _accts = [for (final a in _start.accts) _Acct(a)];
  late final String _origSig = jsonEncode(_start.body());

  bool _busy = false;
  bool _done = false;
  Map<String, String> _errors = const {};
  String? _formError;

  bool get _isNew => widget.forwarder == null;

  List<TextEditingController> get _texts => [
    _name,
    _short,
    _tax,
    _contact,
    _phone,
    _email,
    _ports,
    _address,
    _staff,
    _biz,
    _note,
  ];

  NkFwdDraft get _draft => NkFwdDraft(
    name: _name.text,
    short: _short.text,
    tax: _tax.text,
    contact: _contact.text,
    phone: _phone.text,
    email: _email.text,
    ports: _ports.text,
    address: _address.text,
    staff: _staff.text,
    biz: _biz.text,
    services: _services,
    note: _note.text,
    off: _off,
    people: _people,
    accts: [for (final a in _accts) a.draft],
  );

  bool get _dirty => jsonEncode(_draft.body()) != _origSig;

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
    if (!_errors.containsKey(key)) return;
    setState(() => _errors = {..._errors}..remove(key));
  }

  /// Khoá 422 có ô hiện lỗi; khoá khác lên băng lỗi đầu form.
  static final _shown = RegExp(
    r'^(name|short|tax|contact|phone|email|ports|address|staff|biz|note|'
    r'accts\.\d+\.(kind|no|owner|bank|swift))$',
  );

  Future<void> _save() async {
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
      final saved = await ref
          .read(nkActionsProvider)
          .saveForwarder(widget.forwarder?.id, d.body());
      if (!mounted) return;
      setState(() => _done = true);
      showOmniToast(context, 'Đã lưu ${saved.name}.');
      Navigator.of(
        context,
      ).pop<NkFwdFormResult>((saved: saved, deleted: false));
    } on ValidationException catch (e) {
      if (!mounted) return;
      final errs = nkFieldErrors(e);
      final other = errs.entries.where((x) => !_shown.hasMatch(x.key));
      setState(() {
        _busy = false;
        _errors = errs;
        _formError = errs.isEmpty
            ? nkErrorText(e)
            : other.isEmpty
            ? null
            : other.first.value;
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _formError = nkErrorText(e);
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

  /// Hộp chặn xoá (artifact nk-fwd-del): nêu lý do; "Ngừng dùng" bật ô
  /// Ngừng dùng rồi lưu ngay.
  Future<void> _blocked(NkForwarder f, String message) async {
    final canStop = !f.off && ref.read(nkPermsProvider).write;
    final stop = await showOmniGlassDialog<bool>(
      context: context,
      builder: (dialog) => OmniGlassAlert(
        key: const ValueKey('nk-fwd-del-blocked'),
        title: 'Không xoá được ${f.name}',
        message: message,
        actions: [
          OmniAlertAction(
            key: const ValueKey('nk-fwd-del-ok'),
            label: 'Đã hiểu',
            strong: !canStop,
            onPressed: () => Navigator.of(dialog).pop(false),
          ),
          if (canStop)
            OmniAlertAction(
              key: const ValueKey('nk-fwd-del-stop'),
              label: 'Ngừng dùng',
              strong: true,
              onPressed: () => Navigator.of(dialog).pop(true),
            ),
        ],
      ),
    );
    if (stop == true && mounted) {
      setState(() => _off = true);
      await _save();
    }
  }

  Future<void> _delete(NkForwarder f) async {
    if (_busy) return;
    final block = nkFwdDeleteBlock(f);
    if (block != null) return _blocked(f, block);
    final ok = await showOmniConfirm(
      context: context,
      title: 'Xóa ${f.name}?',
      message: 'Đơn vị chưa gắn với lô nào. Xóa xong không khôi phục được.',
      confirmLabel: 'Xóa',
      destructive: true,
    );
    if (!ok || !mounted) return;
    setState(() {
      _busy = true;
      _formError = null;
    });
    try {
      await ref.read(nkActionsProvider).deleteForwarder(f.id);
      if (!mounted) return;
      setState(() => _done = true);
      showOmniToast(context, 'Đã xóa.');
      Navigator.of(context).pop<NkFwdFormResult>((saved: null, deleted: true));
    } on ValidationException catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      final msg = e.firstFor('id');
      if (msg == null) {
        setState(() => _formError = nkErrorText(e));
      } else {
        await _blocked(f, msg);
      }
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _formError = nkErrorText(e);
      });
    }
  }

  Future<void> _editPerson(int? i) async {
    final r = await showOmniSheet<({NkFwdPerson? person})>(
      context: context,
      builder: (_) => _PersonSheet(person: i == null ? null : _people[i]),
    );
    if (r == null || !mounted) return;
    setState(() {
      final p = r.person;
      if (i == null) {
        if (p != null && !p.blank) _people = [..._people, p];
      } else if (p == null || p.blank) {
        _people = [..._people]..removeAt(i);
      } else {
        _people = [..._people]..[i] = p;
      }
    });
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
    List<TextInputFormatter> format = const [],
    TextCapitalization caps = TextCapitalization.none,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return OmniGroupField(
      key: ValueKey('nk-fwd-f-$key'),
      label: label,
      required: required,
      error: _errors[key],
      child: TextField(
        key: ValueKey('nk-fwd-$key-input'),
        controller: c,
        readOnly: _busy,
        keyboardType: multiline ? TextInputType.multiline : keyboard,
        textCapitalization: caps,
        minLines: multiline ? 2 : 1,
        maxLines: multiline ? null : 1,
        inputFormatters: [LengthLimitingTextInputFormatter(max), ...format],
        textInputAction: multiline ? null : TextInputAction.next,
        style: OmniType.body.copyWith(color: scheme.onSurface),
        decoration: omniBareDecoration(InputDecoration(hintText: hint)),
        onChanged: (_) {
          _clear(key);
          setState(() {});
        },
      ),
    );
  }

  List<Widget> _acctSection(int i) {
    final a = _accts[i];
    final p = 'accts.$i';
    final last = i == _accts.length - 1;
    final canAdd = last && _accts.length < NkFwdLimits.accts && !_busy;
    return [
      const SizedBox(height: OmniGroupSection.gap),
      OmniGroupSection(
        key: ValueKey('nk-fwd-acct-$i'),
        title: 'Tài khoản ${i + 1}',
        dividerIndent: 14,
        trailingTitle: canAdd
            ? TextButton(
                key: const ValueKey('nk-fwd-acct-add'),
                onPressed: () =>
                    setState(() => _accts.add(_Acct(const KhoAcctDraft()))),
                child: const Text('Thêm tài khoản'),
              )
            : null,
        children: [
          Padding(
            padding: const EdgeInsets.all(OmniSpacing.sm),
            child: OmniSegmented(
              key: ValueKey('nk-fwd-acct-$i-kind'),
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
            max: 160,
            caps: TextCapitalization.words,
          ),
          _field(
            '$p.owner',
            'Tên chủ tài khoản',
            a.owner,
            max: 120,
            caps: TextCapitalization.characters,
          ),
          _field(
            '$p.no',
            'Số tài khoản',
            a.no,
            max: 60,
            keyboard: TextInputType.visiblePassword,
          ),
          _field(
            '$p.swift',
            'Mã SWIFT',
            a.swift,
            max: 20,
            caps: TextCapitalization.characters,
          ),
          if (_accts.length > 1)
            OmniGroupRow(
              key: ValueKey('nk-fwd-acct-$i-remove'),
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
    final f = widget.forwarder;
    final perms = ref.watch(nkPermsProvider);
    final ready = _name.text.trim().isNotEmpty && !_busy;
    final canSave = ready && (_isNew || _dirty);
    final legacy = f != null && f.accts.isEmpty ? f.bank : null;
    final dock = OmniBottomDock(
      key: const ValueKey('nk-fwd-form-dock'),
      action: FilledButton(
        key: const ValueKey('nk-fwd-save'),
        onPressed: canSave ? _save : null,
        child: Text(_busy ? 'Đang lưu…' : 'Lưu', maxLines: 1, softWrap: false),
      ),
    );
    return PopScope(
      canPop: _done || _busy || !_dirty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmLeave();
      },
      child: Scaffold(
        appBar: OmniAppBar(
          title: f == null ? 'Thêm đại lý hải quan' : 'Sửa ${f.name}',
          showAccount: false,
          close: true,
        ),
        body: OmniDockLayer(
          dock: dock,
          body: ListView(
            key: const ValueKey('nk-fwd-form'),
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
                  key: const ValueKey('nk-fwd-form-error'),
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
                    'Tên đơn vị',
                    _name,
                    max: NkFwdLimits.name,
                    hint: 'Ví dụ: Công ty TNHH Dịch vụ Hải quan ABC',
                    required: true,
                    caps: TextCapitalization.words,
                  ),
                  _field(
                    'short',
                    'Tên viết tắt',
                    _short,
                    max: NkFwdLimits.short,
                    hint: 'Ví dụ: Phương Linh · hiện ở các bảng',
                    caps: TextCapitalization.words,
                  ),
                  _field('tax', 'Mã số thuế', _tax, max: NkFwdLimits.tax),
                  _field(
                    'contact',
                    'Người liên hệ chính',
                    _contact,
                    max: NkFwdLimits.contact,
                    caps: TextCapitalization.words,
                  ),
                  _field(
                    'phone',
                    'Điện thoại',
                    _phone,
                    max: NkFwdLimits.phone,
                    keyboard: TextInputType.phone,
                  ),
                  _field(
                    'email',
                    'Email',
                    _email,
                    max: NkFwdLimits.email,
                    keyboard: TextInputType.emailAddress,
                  ),
                  _field(
                    'ports',
                    'Cảng làm hàng',
                    _ports,
                    max: NkFwdLimits.ports,
                    hint: 'Cát Lái, Hải Phòng…',
                    caps: TextCapitalization.words,
                  ),
                  _field(
                    'address',
                    'Địa chỉ',
                    _address,
                    max: NkFwdLimits.address,
                    keyboard: TextInputType.streetAddress,
                  ),
                ],
              ),
              if (legacy != null) ...[
                const SizedBox(height: OmniGroupSection.gap),
                OmniBanner(
                  key: const ValueKey('nk-fwd-bank-legacy'),
                  tone: OmniBannerTone.warning,
                  message:
                      'Tài khoản ghi kiểu cũ: “$legacy”. Nhập lại vào các ô '
                      'Ngân hàng, Tên chủ tài khoản, Số tài khoản bên dưới; '
                      'lưu xong dòng cũ được bỏ.',
                ),
              ],
              for (var i = 0; i < _accts.length; i++) ..._acctSection(i),
              const SizedBox(height: OmniGroupSection.gap),
              OmniGroupSection(
                dividerIndent: 14,
                children: [
                  _field(
                    'staff',
                    'Số nhân sự công ty',
                    _staff,
                    max: 6,
                    hint: 'Ví dụ: 25',
                    keyboard: TextInputType.number,
                    format: [FilteringTextInputFormatter.digitsOnly],
                  ),
                  _field(
                    'biz',
                    'Nghiệp vụ, lĩnh vực hoạt động',
                    _biz,
                    max: NkFwdLimits.biz,
                    hint:
                        'Ví dụ: khai báo hải quan hàng nhập, kéo container '
                        'cảng Cát Lái, xin C/O…',
                    multiline: true,
                    caps: TextCapitalization.sentences,
                  ),
                ],
              ),
              const SizedBox(height: OmniGroupSection.gap),
              OmniGroupSection(
                key: const ValueKey('nk-fwd-people'),
                title: 'Nhân sự làm việc · ${_people.length}',
                dividerIndent: 14,
                trailingTitle: _people.length < NkFwdLimits.people && !_busy
                    ? TextButton(
                        key: const ValueKey('nk-fwd-person-add'),
                        onPressed: () => _editPerson(null),
                        child: const Text('Thêm người'),
                      )
                    : null,
                children: [
                  for (var i = 0; i < _people.length; i++)
                    OmniGroupRow(
                      key: ValueKey('nk-fwd-person-$i'),
                      title: _people[i].name.isEmpty
                          ? 'Chưa ghi tên'
                          : _people[i].name,
                      subtitle: [
                        _people[i].role,
                        _people[i].phone,
                        if (_people[i].zalo.isNotEmpty) 'Zalo',
                      ].where((x) => x.isNotEmpty).join(' · '),
                      onTap: _busy ? null : () => _editPerson(i),
                    ),
                  if (_people.isEmpty)
                    const OmniGroupRow(
                      title: 'Chưa ghi người nào.',
                      chevron: false,
                    ),
                ],
              ),
              const SizedBox(height: OmniGroupSection.gap),
              OmniGroupSection(
                key: const ValueKey('nk-fwd-services'),
                title: 'Dịch vụ cho công ty',
                dividerIndent: 14,
                children: [
                  for (final e in nkFwdServices.entries)
                    OmniGroupRow(
                      key: ValueKey('nk-fwd-svc-${e.key}'),
                      leading: OmniCheckMark(
                        checked: _services.contains(e.key),
                      ),
                      title: e.value,
                      chevron: false,
                      onTap: _busy
                          ? null
                          : () => setState(
                              () => _services = _services.contains(e.key)
                                  ? [
                                      for (final s in _services)
                                        if (s != e.key) s,
                                    ]
                                  : [..._services, e.key],
                            ),
                    ),
                ],
              ),
              const SizedBox(height: OmniGroupSection.gap),
              OmniGroupSection(
                dividerIndent: 14,
                children: [
                  _field(
                    'note',
                    'Ghi chú (bảng giá, điều kiện thanh toán…)',
                    _note,
                    max: NkFwdLimits.note,
                    multiline: true,
                    caps: TextCapitalization.sentences,
                  ),
                  if (f != null)
                    OmniGroupRow(
                      key: const ValueKey('nk-fwd-off'),
                      title: 'Ngừng dùng',
                      subtitle: 'Ẩn khỏi danh sách chọn ở lô, giữ lịch sử',
                      chevron: false,
                      trailing: Switch.adaptive(
                        value: _off,
                        onChanged: _busy
                            ? null
                            : (v) => setState(() => _off = v),
                      ),
                      onTap: _busy ? null : () => setState(() => _off = !_off),
                    ),
                ],
              ),
              if (f != null && perms.fwdDelete) ...[
                const SizedBox(height: OmniSpacing.sm),
                Center(
                  child: TextButton(
                    key: const ValueKey('nk-fwd-delete'),
                    onPressed: _busy ? null : () => _delete(f),
                    style: TextButton.styleFrom(
                      foregroundColor: OmniColors.dangerTextOf(context),
                    ),
                    child: const Text('Xoá đại lý'),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Sửa / thêm một người làm việc với công ty (web hàng nhân sự của
/// `ForwarderDialog`): họ tên, chức vụ, điện thoại, email, Zalo, ghi chú.
/// Trả `person: null` = bỏ người này.
class _PersonSheet extends StatefulWidget {
  const _PersonSheet({this.person});

  final NkFwdPerson? person;

  @override
  State<_PersonSheet> createState() => _PersonSheetState();
}

class _PersonSheetState extends State<_PersonSheet> {
  late final _name = TextEditingController(text: widget.person?.name);
  late final _role = TextEditingController(text: widget.person?.role);
  late final _phone = TextEditingController(text: widget.person?.phone);
  late final _email = TextEditingController(text: widget.person?.email);
  late final _zalo = TextEditingController(text: widget.person?.zalo);
  late final _note = TextEditingController(text: widget.person?.note);

  @override
  void dispose() {
    for (final c in [_name, _role, _phone, _email, _zalo, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  NkFwdPerson get _value => NkFwdPerson(
    name: _name.text,
    role: _role.text,
    phone: _phone.text,
    email: _email.text,
    zalo: _zalo.text,
    note: _note.text,
  ).trimmed();

  Widget _f(
    String key,
    String label,
    TextEditingController c,
    int max, {
    TextInputType? keyboard,
    TextCapitalization caps = TextCapitalization.none,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return OmniGroupField(
      label: label,
      child: TextField(
        key: ValueKey('nk-fwd-person-$key'),
        controller: c,
        keyboardType: keyboard,
        textCapitalization: caps,
        inputFormatters: [LengthLimitingTextInputFormatter(max)],
        textInputAction: TextInputAction.next,
        style: OmniType.body.copyWith(color: scheme.onSurface),
        decoration: omniBareDecoration(),
        onChanged: (_) => setState(() {}),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final blank = _value.blank;
    return OmniSheetBody(
      header: OmniSheetHeader(
        title: widget.person == null ? 'Thêm người' : 'Nhân sự làm việc',
        subtitle: 'Cần họ tên, điện thoại hoặc email',
      ),
      footer: FilledButton(
        key: const ValueKey('nk-fwd-person-done'),
        onPressed: blank
            ? null
            : () => Navigator.of(context).pop((person: _value)),
        child: const Text('Xong'),
      ),
      children: [
        OmniGroupSection(
          dividerIndent: 14,
          children: [
            _f(
              'name',
              'Họ tên',
              _name,
              NkFwdLimits.personName,
              caps: TextCapitalization.words,
            ),
            _f(
              'role',
              'Chức vụ, nghiệp vụ phụ trách',
              _role,
              NkFwdLimits.personRole,
            ),
            _f(
              'phone',
              'Điện thoại',
              _phone,
              NkFwdLimits.personPhone,
              keyboard: TextInputType.phone,
            ),
            _f(
              'email',
              'Email',
              _email,
              NkFwdLimits.personEmail,
              keyboard: TextInputType.emailAddress,
            ),
            _f(
              'zalo',
              'Zalo',
              _zalo,
              NkFwdLimits.personZalo,
              keyboard: TextInputType.phone,
            ),
            _f('note', 'Ghi chú', _note, NkFwdLimits.personNote),
          ],
        ),
        if (widget.person != null) ...[
          const SizedBox(height: OmniGroupSection.sheetGap),
          OmniGroupSection(
            children: [
              OmniGroupRow(
                key: const ValueKey('nk-fwd-person-remove'),
                icon: LucideIcons.userMinus,
                title: 'Bỏ người này',
                destructive: true,
                chevron: false,
                onTap: () => Navigator.of(context).pop((person: null)),
              ),
            ],
          ),
        ],
      ],
    );
  }
}
