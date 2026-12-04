import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/error/app_exception.dart';
import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../application/kho_moi_providers.dart';
import '../../domain/inventory_format.dart';
import '../../domain/inventory_models.dart' show MoneyAccount;
import '../../domain/kho_moi_models.dart';
import 'inventory_ui.dart';
import 'kho_files_ui.dart';
import 'kho_moi_ui.dart';
import 'money_keypad_sheet.dart';

/// Sheet "Thanh lý" một cây (Kho Đợt 4 KH-33, duyệt 04/12/2026 artifact
/// app-0412 › Thanh lý): Tiền thu về · Tài khoản · Ngày phiếu · Người mua,
/// Chụp biên bản / Đính kèm tệp, nút "Thanh lý · số tiền". Sheet là màn
/// xem lại (nút mang số tiền) nên không hỏi lại. Ghi ngay trong sheet: lỗi
/// của máy chủ hiện trong sheet, sheet ở lại; đang ghi thì nút khoá. Trả
/// `status` của phiếu (`posted` | `pending`) hoặc null khi đóng.
Future<String?> showKhoLiquidateSheet(
  BuildContext context, {
  required KhoUnit unit,
  required bool propose,
}) => showOmniSheet<String>(
  context: context,
  builder: (_) => KhoLiquidateSheet(unit: unit, propose: propose),
);

class KhoLiquidateSheet extends ConsumerStatefulWidget {
  const KhoLiquidateSheet({
    super.key,
    required this.unit,
    required this.propose,
  });

  final KhoUnit unit;

  /// Người lập không duyệt được → phiếu Chờ duyệt ("Gửi đề xuất").
  final bool propose;

  @override
  ConsumerState<KhoLiquidateSheet> createState() => _KhoLiquidateSheetState();
}

class _KhoLiquidateSheetState extends ConsumerState<KhoLiquidateSheet> {
  int? _amount;
  List<MoneyAccount>? _accounts;
  MoneyAccount? _account;
  late DateTime _today;
  late DateTime _date;
  final _buyer = TextEditingController();
  final _files = <KhoFile>[];
  int _uploading = 0;
  bool _busy = false;
  String? _error;

  /// Trần tệp của một phiếu (`Attachments::MAX`).
  static const _maxFiles = 20;

  @override
  void initState() {
    super.initState();
    final t = DateTime.tryParse(ref.read(khoTodayProvider)) ?? DateTime.now();
    _today = DateTime(t.year, t.month, t.day);
    _date = _today;
    khoMoneyAccounts(ref).then((list) {
      if (!mounted) return;
      setState(() {
        _accounts = list;
        if (list.length == 1) _account = list.single;
      });
    });
  }

  @override
  void dispose() {
    _buyer.dispose();
    super.dispose();
  }

  bool get _needsAccount =>
      (_amount ?? 0) > 0 && (_accounts?.isNotEmpty ?? false);

  bool get _ready =>
      !_busy &&
      _uploading == 0 &&
      _amount != null &&
      _accounts != null &&
      (!_needsAccount || _account != null);

  String get _dateLabel {
    final d =
        '${_date.day.toString().padLeft(2, '0')}/'
        '${_date.month.toString().padLeft(2, '0')}';
    return _date == _today ? 'Hôm nay, $d' : '$d/${_date.year}';
  }

  Future<void> _pickAmount() async {
    final v = await showMoneyKeypad(
      context: context,
      title: 'Tiền thu về',
      subtitle: widget.unit.name,
      initial: _amount,
    );
    if (v == null || !mounted) return;
    setState(() {
      _amount = v;
      _error = null;
    });
  }

  Future<void> _pickAccount() async {
    final list = _accounts ?? const <MoneyAccount>[];
    if (list.length < 2) return;
    final r = await showInvOptions<String>(
      context: context,
      title: 'Tài khoản nhận',
      selected: _account?.id,
      options: [for (final a in list) (a.id, a.name)],
    );
    final id = r?.value;
    if (id == null || !mounted) return;
    setState(() => _account = list.firstWhere((a) => a.id == id));
  }

  Future<void> _pickDate() async {
    final d = await pickOmniDate(
      context: context,
      initialDate: _date,
      firstDate: DateTime(_today.year - 2, _today.month, _today.day),
      // Ngày phiếu không sau hôm nay (API `KhoRules::pastDate`).
      lastDate: _today,
      helpText: 'Ngày phiếu',
    );
    if (d == null || !mounted) return;
    setState(() {
      _date = DateTime(d.year, d.month, d.day);
      _error = null;
    });
  }

  Future<void> _attach(KhoPickSource source) async {
    if (_files.length + _uploading >= _maxFiles) return;
    setState(() => _uploading++);
    final f = await pickAndUploadKhoFile(context, ref, source);
    if (!mounted) return;
    setState(() {
      _uploading--;
      if (f != null) _files.add(f);
    });
  }

  Future<void> _submit() async {
    if (!_ready) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final status = await adjustKhoUnits(
        ref,
        [widget.unit.id],
        'liquidated',
        amount: _amount,
        accountId: (_amount ?? 0) > 0 ? _account?.id : null,
        date: InventoryFormat.isoDay(_date),
        buyer: _buyer.text,
        files: List.of(_files),
      );
      if (mounted) Navigator.of(context).pop(status);
    } on ValidationException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error =
            e.firstFor('date') ??
            e.errors.values.expand((v) => v).firstOrNull ??
            e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = InvUi.error(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final u = widget.unit;
    final scheme = Theme.of(context).colorScheme;
    final money = _amount == null
        ? null
        : (_amount! > 0 ? KhoUi.vnd(_amount) : null);
    final verb = widget.propose ? 'Gửi đề xuất' : 'Thanh lý';
    final full = _files.length + _uploading >= _maxFiles;
    return OmniSheetBody(
      header: OmniSheetHeader(
        title: 'Thanh lý',
        subtitle: [u.name, if (u.serial.isNotEmpty) u.serial].join(' · '),
      ),
      footer: FilledButton(
        key: const ValueKey('kho-liq-save'),
        onPressed: _ready ? _submit : null,
        child: Text(money == null ? verb : '$verb · $money'),
      ),
      children: [
        OmniGroupSection(
          dividerIndent: 14,
          children: [
            OmniGroupRow(
              key: const ValueKey('kho-liq-amount'),
              title: 'Tiền thu về',
              value: _amount == null ? 'Nhập số tiền' : KhoUi.vnd(_amount),
              onTap: _busy ? null : _pickAmount,
            ),
            if (_needsAccount)
              OmniGroupRow(
                key: const ValueKey('kho-liq-account'),
                title: 'Tài khoản',
                value: _account?.name ?? 'Chọn tài khoản',
                chevron: (_accounts?.length ?? 0) > 1,
                onTap: _busy || (_accounts?.length ?? 0) < 2
                    ? null
                    : _pickAccount,
              ),
            OmniGroupRow(
              key: const ValueKey('kho-liq-date'),
              title: 'Ngày phiếu',
              value: _dateLabel,
              onTap: _busy ? null : _pickDate,
            ),
            OmniGroupRow(
              key: const ValueKey('kho-liq-buyer'),
              title: 'Người mua',
              trailing: SizedBox(
                width: 190,
                child: TextField(
                  key: const ValueKey('kho-liq-buyer-input'),
                  controller: _buyer,
                  readOnly: _busy,
                  maxLength: 160,
                  textAlign: TextAlign.end,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.done,
                  style: OmniType.body,
                  decoration: omniBareDecoration(
                    const InputDecoration(
                      hintText: 'Nhập tên',
                      counterText: '',
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        OmniGroupSection(
          key: const ValueKey('kho-liq-files'),
          children: [
            for (final f in _files)
              OmniGroupRow(
                key: ValueKey('kho-liq-file-${f.id}'),
                icon: f.isImage ? LucideIcons.image : LucideIcons.fileText,
                title: f.name,
                subtitle: f.meta(),
                chevron: false,
                trailing: IconButton(
                  tooltip: 'Bỏ tệp ${f.name}',
                  constraints: const BoxConstraints.tightFor(
                    width: 44,
                    height: 44,
                  ),
                  onPressed: _busy
                      ? null
                      : () => setState(() => _files.remove(f)),
                  icon: Icon(
                    LucideIcons.x,
                    size: OmniIconSize.sm,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            if (_uploading > 0)
              const OmniGroupRow(
                key: ValueKey('kho-liq-uploading'),
                leading: SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                title: 'Đang tải tệp…',
                chevron: false,
              ),
            OmniGroupRow(
              key: const ValueKey('kho-liq-camera'),
              icon: LucideIcons.camera,
              title: 'Chụp biên bản',
              accent: true,
              chevron: false,
              onTap: _busy || full ? null : () => _attach(KhoPickSource.camera),
            ),
            OmniGroupRow(
              key: const ValueKey('kho-liq-attach'),
              icon: LucideIcons.paperclip,
              title: 'Đính kèm tệp',
              accent: true,
              chevron: false,
              onTap: _busy || full ? null : () => _attach(KhoPickSource.file),
            ),
          ],
        ),
        if (_error case final e?)
          Text(
            e,
            key: const ValueKey('kho-liq-error'),
            style: OmniType.bodySm.copyWith(
              color: OmniColors.dangerTextOf(context),
            ),
          ),
      ],
    );
  }
}
