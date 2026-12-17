import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/error/app_exception.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../inventory/inventory.dart' show showInvOptions, showMoneyKeypad;
import '../application/nk_actions.dart';
import '../application/nk_providers.dart';
import '../domain/nk_customs.dart';
import '../domain/nk_format.dart';
import '../domain/nk_lot_ops.dart' show nkParseRate;
import '../domain/nk_models.dart';
import '../domain/nk_pay.dart' show nkMonthOf;
import 'lot_ops_sheets.dart';
import 'widgets/nk_fields.dart';

/// Tờ khai hải quan của một lô (artifact nk-customs-form, duyệt 07/12/2026;
/// web `CustomsDialog`) — màn đẩy, đủ ô web gửi (`NkCustomsRequest`): tình
/// trạng; số tờ khai, ngày đăng ký, mẫu và số C/O; tỉ giá, thuế suất NK / VAT,
/// trị giá, thuế NK, VAT NK, phí hải quan lưu bãi; hạn nộp, số giấy và ngày
/// nộp thuế. "Kiểm tra số trên tờ khai" so trị giá, VAT với invoice (khớp /
/// lệch, sai số max(1.000đ; 0,5%)). "Đưa thuế, VAT và phí vào chi phí lô
/// (Dự kiến)". Lô đã chốt giá vốn (lệch 4): tờ khai đã vào chi phí thì khoá ô
/// thuế, VAT, phí (API 422 `nk_cus_lot_closed`); băng nêu lý do + "Mở chốt
/// lô" (`kho.close` + `kho.cost`, khay Mở chốt NK-3). Khoản thuế, phí đã trả
/// trong tháng khoá sổ: khoá ô tiền. Lưu: `PUT /nk/lots/{id}/customs`
/// (Idempotency-Key), 422 dưới đúng ô. Sửa cần `nk.write` + `kho.cost`.
class NkCustomsFormPage extends ConsumerStatefulWidget {
  const NkCustomsFormPage({super.key, required this.lotId});

  final String lotId;

  @override
  ConsumerState<NkCustomsFormPage> createState() => _NkCustomsFormPageState();
}

class _NkCustomsFormPageState extends ConsumerState<NkCustomsFormPage> {
  bool _ready = false;
  NkCustoms? _orig;

  String? _no;
  String? _date;
  String _status = 'none';
  double? _fx;
  double? _dutyRate;
  double? _vatRate;
  int? _value;
  int? _duty;
  int? _vat;
  int? _fee;
  String? _coForm;
  String? _coNo;
  String? _payNo;
  String? _payDate;
  String? _due;
  bool _add = false;

  bool _busy = false;
  bool _saved = false;
  Map<String, String> _errors = const {};
  String? _formError;

  void _init(NkLot lot) {
    _ready = true;
    final c = lot.customs;
    _orig = c;
    final d = NkCustomsDraft.of(c);
    _no = d.no;
    _date = d.date;
    _status = d.status;
    _fx = d.fx;
    _dutyRate = d.dutyRate;
    _vatRate = d.vatRate;
    _value = d.value;
    _duty = d.duty;
    _vat = d.vat;
    _fee = d.fee;
    _coForm = d.coForm;
    _coNo = d.coNo;
    _payNo = d.payNo;
    _payDate = d.payDate;
    _due = d.due;
    _add = !(c?.costAdded ?? false) && !lot.closed;
  }

  NkCustomsDraft get _draft => NkCustomsDraft(
    no: _no,
    date: _date,
    status: _status,
    fx: _fx,
    dutyRate: _dutyRate,
    vatRate: _vatRate,
    value: _value,
    duty: _duty,
    vat: _vat,
    fee: _fee,
    coForm: _coForm,
    coNo: _coNo,
    payNo: _payNo,
    payDate: _payDate,
    due: _due,
  );

  bool get _costAdded => _orig?.costAdded ?? false;

  bool get _dirty =>
      _ready &&
      (_add && !_costAdded ||
          jsonEncode(_draft.body(addToCosts: false)) !=
              jsonEncode(NkCustomsDraft.of(_orig).body(addToCosts: false)));

  void _set(String field, VoidCallback change) => setState(() {
    change();
    if (_errors.containsKey(field)) _errors = {..._errors}..remove(field);
  });

  Future<void> _save(NkLot lot) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _errors = const {};
      _formError = null;
    });
    try {
      final res = await ref
          .read(nkActionsProvider)
          .saveCustoms(lot.id, _draft.body(addToCosts: _add && !_costAdded));
      if (!mounted) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      setState(() => _saved = true);
      Navigator.of(context).pop();
      showOmniToast(
        null,
        ['Đã lưu tờ khai lô ${lot.code}', ...res.notes].join('\n'),
        messenger: messenger,
      );
    } on Object catch (e) {
      if (!mounted) return;
      final errs = nkFieldErrors(e);
      // Lô vừa bị chốt ở nơi khác: tải lại để hiện băng "Mở chốt lô".
      if (e is ValidationException &&
          errs.keys.any(
            (k) => const {'add_to_costs', 'duty', 'vat', 'fee'}.contains(k),
          )) {
        ref.invalidate(nkLotProvider(widget.lotId));
      }
      setState(() {
        _busy = false;
        _errors = errs;
        _formError = errs.isEmpty ? nkErrorText(e) : errs.values.first;
      });
    }
  }

  /// "Mở chốt lô" (web NK-08): khay Mở chốt giá vốn của NK-3, lý do điền sẵn
  /// "Sửa tờ khai hải quan". Xong thì bật sẵn "Đưa vào chi phí" như web.
  Future<void> _reopen(NkLot lot) async {
    setState(() => _busy = true);
    try {
      final kho = await ref.read(nkKhoLotProvider(lot.id).future);
      if (!mounted) return;
      setState(() => _busy = false);
      final ok = await showNkReopenSheet(
        context,
        lot: kho,
        note: 'Sửa tờ khai hải quan',
        reason: 'cost',
      );
      if (ok == true && mounted) {
        setState(() {
          _add = !_costAdded;
          _errors = const {};
          _formError = null;
        });
      }
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      showOmniToast(context, nkErrorText(e));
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

  Future<void> _pickMoney(
    String field,
    String title,
    int? current,
    ValueChanged<int> apply,
  ) async {
    final v = await showMoneyKeypad(
      context: context,
      title: title,
      initial: current,
    );
    if (v != null && mounted) _set(field, () => apply(v));
  }

  /// Ô số thập phân (tỉ giá, thuế suất): phẩy là thập phân; trống = bỏ số.
  Future<void> _pickDecimal(
    String field,
    String title,
    double? current,
    ValueChanged<double?> apply, {
    double? max,
    String hint = '',
    String Function(double v)? show,
  }) async {
    final v = await showOmniPrompt(
      context: context,
      title: title,
      confirmLabel: 'Xong',
      initialValue: current == null ? '' : (show ?? nkPercent)(current),
      hintText: hint,
      maxLength: 12,
      optional: true,
      fieldKey: ValueKey('nk-cus-$field-input'),
    );
    if (v == null || !mounted) return;
    if (v.trim().isEmpty) {
      _set(field, () => apply(null));
      return;
    }
    final n = nkParseRate(v);
    if (n == null || n < 0 || (max != null && n > max)) {
      setState(
        () => _errors = {
          ..._errors,
          field: max == null
              ? 'Nhập số không âm.'
              : 'Nhập số từ 0 đến ${NkFormat.number(max)}.',
        },
      );
      return;
    }
    _set(field, () => apply(n));
  }

  Future<void> _pickCo() async {
    final legacy = _coForm != null && !_coKnown.contains(_coForm)
        ? _coForm
        : null;
    final picked = await showInvOptions<String?>(
      context: context,
      title: 'Mẫu C/O',
      options: [
        (null, 'Không có'),
        for (final f in nkCoForms) (f, f),
        (nkCoOther, 'Khác'),
        if (legacy != null) (legacy, legacy),
      ],
      selected: _coForm,
    );
    if (picked == null || !mounted) return;
    _set('co_form', () {
      _coForm = picked.value;
      if (_coForm == null) _coNo = null;
    });
  }

  Future<void> _pickStatus() async {
    final picked = await showInvOptions<String>(
      context: context,
      title: 'Tình trạng',
      options: [for (final e in nkCustomsStatuses.entries) (e.key, e.value)],
      selected: _status,
    );
    if (picked == null || !mounted) return;
    _set('status', () => _status = picked.value ?? _status);
  }

  static const _coKnown = {...nkCoForms, nkCoOther};

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(nkLotProvider(widget.lotId));
    final lot = async.valueOrNull;
    if (!_ready && lot != null) _init(lot);
    if (lot == null) {
      return Scaffold(
        appBar: const OmniAppBar(title: 'Tờ khai hải quan'),
        body: async.hasError
            ? OmniEmptyState(
                icon: LucideIcons.circleAlert,
                tone: OmniEmptyTone.neutral,
                title: 'Không tải được tờ khai của lô',
                message: 'Máy chủ đang bận hoặc mất kết nối.',
                actionLabel: 'Thử lại',
                onAction: () => ref.invalidate(nkLotProvider(widget.lotId)),
              )
            : const OmniSkeletonList(count: 8, height: 52),
      );
    }
    final perms = ref.watch(nkPermsProvider);
    final yen = nkCustomsInvoiceYen(lot);
    return PopScope(
      canPop: _saved || !_dirty || _busy,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmLeave();
      },
      child: Scaffold(
        appBar: OmniAppBar(
          title: 'Tờ khai hải quan',
          subtitle: [
            'Lô ${lot.code}',
            ?lot.supplierName,
            if (perms.cost && yen > 0)
              'invoice ${NkFormat.fx(yen, lot.fxCurrency)}',
          ].join(' · '),
        ),
        body: _form(context, lot, perms),
      ),
    );
  }

  Widget _form(BuildContext context, NkLot lot, NkPerms perms) {
    final today = ref.watch(nkTodayProvider);
    final locked = ref.watch(nkLockedThroughProvider);
    final ro = !perms.customsEdit || _busy;
    final lockedMonth = nkCustomsLockedMonth(lot, locked);
    // Lô đã chốt mà tờ khai đã vào khoản chi: API 422 `nk_cus_lot_closed` khi
    // đổi thuế / VAT / phí — khoá ba ô, mở chốt lô trước (web W8).
    final moneyLocked = lot.closed && _costAdded || lockedMonth;
    final checks = perms.cost
        ? nkCustomsCheck(
            lot,
            fx: _fx,
            value: _value,
            duty: _duty,
            vat: _vat,
            vatRate: _vatRate,
          )
        : const <NkCustomsCheckLine>[];
    String money(int? v) => v == null ? '' : NkFormat.vnd(v);
    final dock = perms.customsEdit
        ? OmniBottomDock(
            key: const ValueKey('nk-cus-dock'),
            action: FilledButton(
              key: const ValueKey('nk-cus-save'),
              onPressed: _busy || !_dirty ? null : () => _save(lot),
              child: Text(_busy ? 'Đang lưu…' : 'Lưu tờ khai'),
            ),
          )
        : null;

    OmniGroupRow moneyRow(
      String field,
      String title,
      int? v,
      ValueChanged<int> apply, {
      bool lockable = false,
    }) {
      final off = ro || (lockable && moneyLocked);
      return OmniGroupRow(
        key: ValueKey('nk-cus-$field'),
        title: title,
        value: v != null ? money(v) : (off ? '—' : null),
        trailing: v == null && !off ? const NkAddText() : null,
        error: _errors[field],
        onTap: off ? null : () => _pickMoney(field, title, v, apply),
      );
    }

    OmniGroupRow decimalRow(
      String field,
      String title,
      double? v,
      ValueChanged<double?> apply, {
      double? max,
      String hint = '',
      String Function(double v)? show,
    }) => OmniGroupRow(
      key: ValueKey('nk-cus-$field'),
      title: title,
      value: v != null ? (show ?? nkPercent)(v) : (ro ? '—' : null),
      trailing: v == null && !ro ? const NkAddText() : null,
      error: _errors[field],
      onTap: ro
          ? null
          : () => _pickDecimal(
              field,
              title,
              v,
              apply,
              max: max,
              hint: hint,
              show: show,
            ),
    );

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
              key: const ValueKey('nk-cus-error'),
              tone: OmniBannerTone.danger,
              title: 'Chưa lưu được',
              message: e,
            ),
            const SizedBox(height: OmniSpacing.md),
          ],
          if (!perms.customsEdit) ...[
            const OmniBanner(
              key: ValueKey('nk-cus-readonly'),
              tone: OmniBannerTone.info,
              icon: LucideIcons.lock,
              message:
                  'Chỉ xem. Sửa tờ khai cần quyền “Ghi hành trình lô, việc quy '
                  'trình, tờ khai…” kèm “Xem giá Yên, giá vốn”.',
            ),
            const SizedBox(height: OmniSpacing.md),
          ],
          if (lockedMonth) ...[
            OmniBanner(
              key: const ValueKey('nk-cus-locked'),
              tone: OmniBannerTone.warning,
              icon: LucideIcons.lock,
              title: 'Tháng ${nkMonthOf(locked!)} đã khoá sổ.',
              message:
                  'Sổ đã khóa đến hết tháng ${nkMonthOf(locked)}. Nhờ admin mở '
                  'khóa ở Tài chính › Khóa sổ nếu cần sửa thuế, VAT, phí.',
            ),
            const SizedBox(height: OmniSpacing.md),
          ],
          const SizedBox(height: OmniGroupSection.gap),
          OmniGroupSection(
            title: 'Tờ khai',
            children: [
              // Tình trạng: dòng chọn thay phân đoạn — 3 ô chia đều cắt
              // "Đã thông quan" ở khổ 390 (không cắt trạng thái).
              OmniGroupRow(
                key: const ValueKey('nk-cus-status'),
                title: 'Tình trạng',
                value: nkCustomsStatuses[_status],
                error: _errors['status'],
                onTap: ro ? null : _pickStatus,
              ),
              NkTextRow(
                keyName: 'nk-cus-no',
                title: 'Số tờ khai',
                value: _no,
                maxLength: 40,
                enabled: !ro,
                error: _errors['no'],
                onChanged: (v) => _set('no', () => _no = v),
              ),
              NkDateRow(
                keyName: 'nk-cus-date',
                title: 'Ngày đăng ký',
                value: _date ?? '',
                today: today,
                enabled: !ro,
                error: _errors['date'],
                onPicked: (v) => _set('date', () => _date = v),
              ),
              OmniGroupRow(
                key: const ValueKey('nk-cus-co'),
                title: 'Mẫu C/O',
                value: _coForm == null ? 'Không có' : nkCoLabel(_coForm!),
                error: _errors['co_form'],
                onTap: ro ? null : _pickCo,
              ),
              NkTextRow(
                keyName: 'nk-cus-co-no',
                title: 'Số C/O',
                value: _coNo,
                maxLength: 60,
                enabled: !ro && _coForm != null,
                error: _errors['co_no'],
                onChanged: (v) => _set('co_no', () => _coNo = v),
              ),
            ],
          ),
          if (perms.cost) ...[
            const SizedBox(height: OmniGroupSection.gap),
            OmniGroupSection(
              title: 'Thuế',
              children: [
                decimalRow(
                  'fx',
                  'Tỉ giá tính thuế (${NkFormat.perFx(lot.fxCurrency)})',
                  _fx,
                  (v) => _fx = v,
                  hint: '168,52',
                  show: NkFormat.rate,
                ),
                decimalRow(
                  'duty_rate',
                  'Thuế suất NK (%)',
                  _dutyRate,
                  (v) => _dutyRate = v,
                  max: 100,
                ),
                decimalRow(
                  'vat_rate',
                  'Thuế suất VAT (%)',
                  _vatRate,
                  (v) => _vatRate = v,
                  max: 100,
                ),
                moneyRow(
                  'value',
                  'Trị giá tính thuế (₫)',
                  _value,
                  (v) => _value = v,
                ),
                moneyRow(
                  'duty',
                  'Thuế nhập khẩu',
                  _duty,
                  (v) => _duty = v,
                  lockable: true,
                ),
                moneyRow(
                  'vat',
                  'VAT nhập khẩu',
                  _vat,
                  (v) => _vat = v,
                  lockable: true,
                ),
                moneyRow(
                  'fee',
                  'Phí hải quan, lưu bãi',
                  _fee,
                  (v) => _fee = v,
                  lockable: true,
                ),
              ],
            ),
            if (checks.isNotEmpty) ...[
              const SizedBox(height: OmniGroupSection.gap),
              OmniGroupSection(
                key: const ValueKey('nk-cus-check'),
                title: 'Kiểm tra số trên tờ khai',
                children: [
                  for (final (i, c) in checks.indexed)
                    OmniGroupRow(
                      key: ValueKey('nk-cus-check-$i'),
                      title: c.text,
                      maxTitleLines: 3,
                      chevron: false,
                      trailing: OmniStatusLabel(
                        label: c.ok
                            ? 'khớp'
                            : 'lệch ${NkFormat.number(c.diff)} ₫',
                        tone: c.ok ? OmniTone.success : OmniTone.danger,
                      ),
                    ),
                ],
              ),
            ],
            const SizedBox(height: OmniGroupSection.gap),
            ..._costsBlock(lot, perms, ro),
          ],
          const SizedBox(height: OmniGroupSection.gap),
          OmniGroupSection(
            title: 'Nộp thuế',
            children: [
              NkDateRow(
                keyName: 'nk-cus-due',
                title: 'Hạn nộp thuế',
                value: _due ?? '',
                today: today,
                enabled: !ro,
                error: _errors['due'],
                onPicked: (v) => _set('due', () => _due = v),
              ),
              NkTextRow(
                keyName: 'nk-cus-pay-no',
                title: 'Số giấy nộp thuế',
                value: _payNo,
                maxLength: 60,
                enabled: !ro,
                error: _errors['pay_no'],
                onChanged: (v) => _set('pay_no', () => _payNo = v),
              ),
              NkDateRow(
                keyName: 'nk-cus-pay-date',
                title: 'Ngày nộp thuế',
                value: _payDate ?? '',
                today: today,
                enabled: !ro,
                error: _errors['pay_date'],
                onPicked: (v) => _set('pay_date', () => _payDate = v),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Khối chi phí lô: lô đã chốt → băng lý do (lời API / web) + "Mở chốt
  /// lô"; chưa đưa vào → công tắc "Đưa … vào chi phí lô"; đã đưa → một dòng.
  List<Widget> _costsBlock(NkLot lot, NkPerms perms, bool ro) {
    if (lot.closed) {
      return [
        OmniBanner(
          key: const ValueKey('nk-cus-closed'),
          tone: OmniBannerTone.warning,
          icon: LucideIcons.lock,
          message: _costAdded
              ? 'Tờ khai đã đưa vào khoản chi và lô đã chốt giá vốn. Mở chốt '
                    'lô trước rồi mới sửa số thuế, phí.'
              : 'Lô đã chốt giá vốn — mở chốt lô rồi mới đưa thuế vào chi phí, '
                    'sau đó chốt lại.',
          actionLabel: perms.customsEdit && perms.closeCost
              ? 'Mở chốt lô'
              : null,
          onAction: perms.customsEdit && perms.closeCost && !_busy
              ? () => _reopen(lot)
              : null,
        ),
        if (_errors['add_to_costs'] case final e?)
          Padding(
            padding: const EdgeInsets.only(top: OmniSpacing.xs),
            child: Text(
              e,
              style: OmniType.caption.copyWith(
                color: OmniColors.dangerTextOf(context),
              ),
            ),
          ),
      ];
    }
    if (_costAdded) {
      return [
        const OmniGroupSection(
          children: [
            OmniGroupRow(
              key: ValueKey('nk-cus-added'),
              title: 'Chi phí lô',
              value: 'Đã đưa vào',
              chevron: false,
            ),
          ],
        ),
      ];
    }
    if (!perms.customsEdit) return const [];
    return [
      OmniGroupSection(
        children: [
          OmniGroupRow(
            key: const ValueKey('nk-cus-add'),
            title: 'Đưa thuế, VAT và phí vào chi phí lô (khoản "Dự kiến")',
            maxTitleLines: 3,
            error: _errors['add_to_costs'],
            chevron: false,
            trailing: Switch.adaptive(
              key: const ValueKey('nk-cus-add-switch'),
              value: _add,
              onChanged: ro
                  ? null
                  : (v) => _set('add_to_costs', () => _add = v),
            ),
          ),
        ],
      ),
    ];
  }
}
