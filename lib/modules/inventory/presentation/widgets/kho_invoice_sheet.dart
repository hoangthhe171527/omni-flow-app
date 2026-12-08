import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/error/app_exception.dart';
import '../../../../core/utils/decimal_input.dart';
import '../../../../core/utils/fx_money.dart';
import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../application/kho_moi_providers.dart';
import '../../application/kho_out_providers.dart';
import '../../domain/inventory_format.dart';
import '../../domain/kho_moi_models.dart';
import 'inventory_ui.dart';
import 'kho_catalog_ui.dart';
import 'kho_moi_ui.dart';
import 'money_keypad_sheet.dart';

/// Cây mở sheet "Tình trạng xuất hóa đơn" (artifact kho-vat; web
/// `InvoiceDialog`).
@immutable
class KhoInvoiceTarget {
  const KhoInvoiceTarget({
    required this.unitId,
    required this.caption,
    required this.invoice,
    this.full = true,
    this.rate,
    this.lotRate,
    this.hasJpy = true,
    this.fxCurrency,
  });

  final String unitId;

  /// "YAMAHA W106 · W3006104".
  final String caption;
  final KhoUnitInvoice invoice;

  /// Đã biết giá xuất / thuế suất / ghi chú đang có (màn VAT, trang cây có
  /// `kho.cost`). false (dòng Hàng đã giao) → ô trống ghi "Giữ như đã ghi".
  final bool full;

  /// Tỉ giá xuất hóa đơn đã điền (null = theo tỉ lệ lô [lotRate]).
  final double? rate;
  final double? lotRate;

  /// Cây có giá Invoice / giá Yên — không có thì không có ô tỉ giá (web).
  final bool hasJpy;

  /// Ngoại tệ của giá cây (đa ngành Đợt 4; null = ¥): đơn vị của tỉ giá.
  final String? fxCurrency;
}

/// Mở sheet; `true` khi đã lưu.
Future<bool> showKhoInvoiceSheet(
  BuildContext context,
  KhoInvoiceTarget target,
) async =>
    await showOmniSheet<bool>(
      context: context,
      builder: (_) => _InvoiceSheet(target: target),
    ) ??
    false;

class _InvoiceSheet extends ConsumerStatefulWidget {
  const _InvoiceSheet({required this.target});

  final KhoInvoiceTarget target;

  @override
  ConsumerState<_InvoiceSheet> createState() => _InvoiceSheetState();
}

class _InvoiceSheetState extends ConsumerState<_InvoiceSheet> {
  late final KhoInvoiceDraft _init = KhoInvoiceDraft.of(
    widget.target.invoice,
    rate: widget.target.rate,
  );
  late KhoInvoiceDraft _f = _init;
  late final _no = TextEditingController(text: _init.no);
  late final _note = TextEditingController(text: _init.note);
  late final _rate = TextEditingController(text: _init.rate);
  bool _saving = false;
  Map<String, String> _errors = const {};

  @override
  void dispose() {
    _no.dispose();
    _note.dispose();
    _rate.dispose();
    super.dispose();
  }

  void _set(KhoInvoiceDraft next, [String? field]) => setState(() {
    _f = next;
    if (field != null) _errors = {..._errors}..remove(field);
  });

  Future<void> _pickDate(String today) async {
    final t = DateTime.parse(today);
    final cur = DateTime.tryParse(_f.date.isEmpty ? today : _f.date) ?? t;
    final d = await pickOmniDate(
      context: context,
      initialDate: cur,
      firstDate: DateTime(t.year - 3),
      lastDate: DateTime(t.year + 1, 12, 31),
      helpText: 'Ngày hóa đơn',
    );
    if (d == null || !mounted) return;
    _set(_f.copyWith(date: InventoryFormat.isoDay(d)), 'date');
  }

  Future<void> _pickPrice() async {
    final v = await showMoneyKeypad(
      context: context,
      title: 'Giá xuất hóa đơn',
      initial: _f.price,
    );
    if (v == null || !mounted) return;
    _set(_f.copyWith(price: v <= 0 ? null : v), 'price');
  }

  Future<void> _pickVr() async {
    final r = await showInvOptions<String>(
      context: context,
      title: 'Thuế suất',
      options: khoVatRates,
      selected: _f.vr.isEmpty ? null : _f.vr,
    );
    if (r?.value == null || !mounted) return;
    _set(_f.copyWith(vr: r!.value), 'vr');
  }

  Future<void> _save(String today) async {
    if (_saving) return;
    final raw = _rate.text.trim();
    final rate = raw.isEmpty ? null : parseDecimalInput(raw);
    if (raw.isNotEmpty && (rate == null || rate <= 0)) {
      setState(() => _errors = {..._errors, 'rate': 'Tỉ giá không hợp lệ.'});
      return;
    }
    final draft = _f.copyWith(no: _no.text, note: _note.text);
    final body = khoInvoiceChanges(
      init: _init,
      draft: draft,
      today: today,
      full: widget.target.full,
      rate: rate,
      rateChanged: raw != _init.rate,
    );
    if (body.isEmpty) {
      Navigator.of(context).pop(false);
      return;
    }
    setState(() {
      _saving = true;
      _errors = const {};
    });
    try {
      await ref
          .read(khoOutActionsProvider)
          .updateInvoice(widget.target.unitId, body);
      if (!mounted) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      Navigator.of(context).pop(true);
      showOmniToast(
        null,
        'Đã lưu tình trạng xuất hóa đơn.',
        messenger: messenger,
      );
    } on ValidationException catch (e) {
      if (!mounted) return;
      final fields = khoFieldErrors(e);
      setState(() {
        _saving = false;
        _errors = fields.isEmpty ? {'form': e.message} : fields;
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _errors = {'form': InvUi.error(e)};
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.target;
    final today = ref.watch(khoTodayProvider);
    final locked = (ref.watch(khoMetaProvider).valueOrNull ?? const KhoMeta())
        .lockedThrough;
    final date = _f.date.isEmpty ? today : _f.date;
    // API chặn khi ngày hóa đơn cũ hoặc ngày mới thuộc tháng đã khoá sổ.
    final oldLocked =
        _init.date.isNotEmpty && khoMonthLocked(_init.date, locked);
    final newLocked = _f.on && khoMonthLocked(date, locked);
    final lockText = locked == null ? null : khoPeriodLockedText(locked);
    final statusIndex = khoInvoiceStatuses.indexWhere((s) => s.$1 == _f.status);
    final keep = t.full ? null : 'Giữ như đã ghi';
    final vr = _f.vr.isEmpty && t.full && _f.on ? '10' : _f.vr;
    final ratePlaceholder = t.lotRate != null
        ? '${khoRateText(t.lotRate!)} · theo lô'
        : '+ tỉ giá';

    return OmniSheetBody(
      header: OmniSheetHeader(
        title: 'Tình trạng xuất hóa đơn',
        subtitle: t.caption,
      ),
      footer: FilledButton(
        key: const ValueKey('kho-inv-save'),
        onPressed: _saving || oldLocked || newLocked
            ? null
            : () => _save(today),
        child: Text(_saving ? 'Đang lưu…' : 'Lưu', maxLines: 1),
      ),
      children: [
        if (oldLocked && lockText != null) ...[
          OmniBanner(
            key: const ValueKey('kho-inv-locked'),
            tone: OmniBannerTone.warning,
            message: lockText,
          ),
          const SizedBox(height: OmniGroupSection.sheetGap),
        ],
        if (_errors['form'] ?? _errors['status'] case final m?) ...[
          OmniBanner(
            key: const ValueKey('kho-inv-error'),
            tone: OmniBannerTone.danger,
            message: m,
          ),
          const SizedBox(height: OmniGroupSection.sheetGap),
        ],
        OmniSegmented(
          key: const ValueKey('kho-inv-status'),
          labels: [for (final s in khoInvoiceStatuses) s.$2],
          index: statusIndex < 0 ? 0 : statusIndex,
          onChanged: _saving || oldLocked
              ? (_) {}
              : (i) => _set(
                  _f.copyWith(status: khoInvoiceStatuses[i].$1),
                  'status',
                ),
        ),
        const SizedBox(height: OmniGroupSection.sheetGap),
        OmniGroupSection(
          dividerIndent: 14,
          children: [
            if (_f.on) ...[
              KhoTextField(
                label: 'Số hóa đơn',
                controller: _no,
                fieldKey: const ValueKey('kho-inv-no'),
                placeholder: 'Không bắt buộc',
                error: _errors['no'],
                maxLength: 40,
                enabled: !_saving,
              ),
              OmniGroupRow(
                key: const ValueKey('kho-inv-date'),
                title: 'Ngày hóa đơn',
                value: InventoryFormat.dmy(date),
                error: _errors['date'] ?? (newLocked ? lockText : null),
                onTap: _saving ? null : () => _pickDate(today),
              ),
              OmniGroupRow(
                key: const ValueKey('kho-inv-price'),
                title: 'Giá xuất hóa đơn',
                value: _f.price == null
                    ? (keep ?? 'Chưa ghi')
                    : KhoUi.vnd(_f.price),
                error: _errors['price'],
                onTap: _saving ? null : _pickPrice,
              ),
              OmniGroupRow(
                key: const ValueKey('kho-inv-vr'),
                title: 'Thuế suất',
                value: vr.isEmpty ? (keep ?? 'Chọn') : khoVatRateLabel(vr),
                error: _errors['vr'],
                onTap: _saving ? null : _pickVr,
              ),
            ],
            if (t.hasJpy)
              KhoTextField(
                label: 'Tỉ giá xuất hóa đơn',
                controller: _rate,
                fieldKey: const ValueKey('kho-inv-rate'),
                placeholder: ratePlaceholder,
                hint: 'Để trống: theo tỉ lệ của lô',
                decimal: true,
                suffix: FxMoney.rateUnitD(t.fxCurrency),
                error: _errors['rate'],
                maxLength: 16,
                enabled: !_saving,
                onChanged: (_) {
                  if (_errors.containsKey('rate')) {
                    setState(() => _errors = {..._errors}..remove('rate'));
                  }
                },
              ),
            KhoTextField(
              label: 'Ghi chú hóa đơn',
              controller: _note,
              fieldKey: const ValueKey('kho-inv-note'),
              placeholder: keep ?? 'Không bắt buộc',
              error: _errors['note'],
              maxLength: 300,
              enabled: !_saving,
            ),
          ],
        ),
        const SizedBox(height: OmniSpacing.xs),
      ],
    );
  }
}
