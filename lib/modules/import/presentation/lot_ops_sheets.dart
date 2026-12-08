import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/domain/industry_vocabulary.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../inventory/domain/kho_lot_models.dart';
import '../../inventory/inventory.dart' show showMoneyKeypad;
import '../../orders/routes.dart';
import '../application/nk_actions.dart';
import '../application/nk_providers.dart';
import '../domain/nk_format.dart';
import '../domain/nk_lot_ops.dart';
import 'widgets/nk_fields.dart';

/// Khay thao tác trên lô của app Nhập khẩu (NK-3, artifact nk-rcvdate ·
/// nk-reopen · nk-close · nk-close-override · nk-presale · nk-pre-edit ·
/// nk-lot-undo, duyệt 07/12/2026). Mỗi khay tự ghi qua [NkActions] (khoá
/// `Idempotency-Key`), nút khoá khi đang gửi, 422 hiện dưới đúng ô; xong trả
/// `true` (màn tải lại vì [nkRevisionProvider] đổi).

/// Lỗi có ô trên khay → dưới ô; lỗi khác → băng đầu khay.
(Map<String, String>, String?) _split(Object e, Set<String> shown) {
  final errs = nkFieldErrors(e);
  if (errs.isEmpty) return (const {}, nkErrorText(e));
  final other = errs.entries.where((x) => !shown.contains(x.key));
  return (errs, other.isEmpty ? null : other.first.value);
}

/// Đóng khay rồi báo một câu (toast ở màn bên dưới).
void _doneWith(BuildContext context, String message, {bool result = true}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  Navigator.of(context).pop(result);
  showOmniToast(null, message, messenger: messenger);
}

Widget? _errorBanner(String? e) => e == null
    ? null
    : Padding(
        padding: const EdgeInsets.only(bottom: OmniSpacing.md),
        child: OmniBanner(
          key: const ValueKey('nk-op-error'),
          tone: OmniBannerTone.danger,
          message: e,
        ),
      );

Widget _hint(BuildContext context, String text) => Padding(
  padding: const EdgeInsets.fromLTRB(
    OmniSpacing.xs,
    OmniSpacing.sm,
    OmniSpacing.xs,
    0,
  ),
  child: Text(
    text,
    style: OmniType.caption.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    ),
  ),
);

/// Ô chữ nhiều dòng trong nhóm (lý do mở chốt, lý do ghi đè).
Widget _area({
  required Key key,
  required String label,
  required TextEditingController controller,
  required int maxLength,
  String? hint,
  String? error,
  bool required = false,
  bool enabled = true,
  ValueChanged<String>? onChanged,
}) => OmniGroupField(
  label: label,
  required: required,
  error: error,
  child: TextField(
    key: key,
    controller: controller,
    enabled: enabled,
    maxLength: maxLength,
    minLines: 2,
    maxLines: 4,
    onChanged: onChanged,
    decoration: omniBareDecoration(
      InputDecoration(counterText: '', hintText: hint),
    ),
  ),
);

// ===================================================================== ngày nhận

/// Sửa ngày nhận hàng (web `ReceivedAtDialog`, `PUT …/received-at`): không sau
/// hôm nay; ngày cũ hoặc ngày mới trong tháng đã khoá sổ → khoá nút, nêu câu
/// của API.
Future<bool?> showNkReceivedAtSheet(
  BuildContext context, {
  required KhoLot lot,
}) => showOmniSheet<bool>(
  context: context,
  builder: (_) => _ReceivedAtSheet(lot: lot),
);

class _ReceivedAtSheet extends ConsumerStatefulWidget {
  const _ReceivedAtSheet({required this.lot});
  final KhoLot lot;

  @override
  ConsumerState<_ReceivedAtSheet> createState() => _ReceivedAtSheetState();
}

class _ReceivedAtSheetState extends ConsumerState<_ReceivedAtSheet> {
  late final String _old = (widget.lot.receivedAt ?? '').length >= 10
      ? widget.lot.receivedAt!.substring(0, 10)
      : '';
  late String _date = _old.isEmpty ? ref.read(nkTodayProvider) : _old;
  bool _busy = false;
  String? _error;
  String? _banner;

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
      _banner = null;
    });
    try {
      await ref.read(nkActionsProvider).setReceivedAt(widget.lot.id, _date);
      if (mounted) _doneWith(context, 'Đã lưu ngày nhận hàng.');
    } on Object catch (e) {
      if (!mounted) return;
      final (errs, banner) = _split(e, const {'date'});
      setState(() {
        _busy = false;
        _error = errs['date'];
        _banner = banner;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.lot;
    final today = ref.watch(nkTodayProvider);
    final locked = ref.watch(nkLockedThroughProvider);
    final lockedNow =
        locked != null &&
        (nkInLockedMonth(_old, locked) || nkInLockedMonth(_date, locked));
    final future = _date.compareTo(today) > 0;
    final error =
        _error ??
        (future
            ? 'Ngày nhận hàng không được sau hôm nay.'
            : lockedNow
            ? nkLockedText(locked)
            : null);
    final ok = !_busy && !future && !lockedNow && _date != _old;
    return OmniSheetBody(
      header: OmniSheetHeader(
        title: 'Sửa ngày nhận hàng',
        subtitle: [
          l.code,
          '${NkFormat.number(l.totals.units)} ${Vocab.unit}',
          if (_old.isNotEmpty) 'về ${NkFormat.dayMonth(_old)}',
        ].join(' · '),
      ),
      footer: FilledButton(
        key: const ValueKey('nk-rcvdate-save'),
        onPressed: ok ? _save : null,
        child: Text(_busy ? 'Đang lưu…' : 'Lưu ngày nhận'),
      ),
      children: [
        ?_errorBanner(_banner),
        OmniGroupSection(
          children: [
            NkDateRow(
              keyName: 'nk-rcvdate-date',
              title: 'Ngày nhận hàng',
              value: _date,
              today: today,
              notAfterToday: true,
              error: error,
              enabled:
                  !_busy && !(locked != null && nkInLockedMonth(_old, locked)),
              onPicked: (v) => setState(() {
                _date = v;
                _error = null;
              }),
            ),
          ],
        ),
        _hint(
          context,
          'Không sửa được khi tháng cũ hoặc tháng mới đã khoá sổ.',
        ),
      ],
    );
  }
}

// ===================================================================== mở chốt

/// Mở chốt giá vốn (web `ReopenDialog`, `POST …/reopen`): lý do không bắt
/// buộc (≤ 300); lô về "cần chốt lại giá vốn". [note] điền sẵn lý do (Tờ khai
/// hải quan: "Sửa tờ khai hải quan" như web `customs.reopenNote`).
Future<bool?> showNkReopenSheet(
  BuildContext context, {
  required KhoLot lot,
  String? note,
}) => showOmniSheet<bool>(
  context: context,
  guardInput: true,
  builder: (_) => _ReopenSheet(lot: lot, note: note),
);

class _ReopenSheet extends ConsumerStatefulWidget {
  const _ReopenSheet({required this.lot, this.note});
  final KhoLot lot;
  final String? note;

  @override
  ConsumerState<_ReopenSheet> createState() => _ReopenSheetState();
}

class _ReopenSheetState extends ConsumerState<_ReopenSheet> {
  late final _note = TextEditingController(text: widget.note ?? '');
  bool _busy = false;
  String? _error;
  String? _banner;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
      _banner = null;
    });
    try {
      final t = _note.text.trim();
      await ref
          .read(nkActionsProvider)
          .reopen(widget.lot.id, t.isEmpty ? null : t);
      if (mounted) {
        _doneWith(context, 'Đã mở chốt. Chốt lại khi chi phí đã đủ.');
      }
    } on Object catch (e) {
      if (!mounted) return;
      final (errs, banner) = _split(e, const {'note'});
      setState(() {
        _busy = false;
        _error = errs['note'];
        _banner = banner;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.lot;
    return OmniSheetBody(
      header: OmniSheetHeader(
        title: 'Mở chốt giá vốn',
        subtitle: [
          l.code,
          if (l.closedRate case final r?)
            'đã chốt ${NkFormat.rate(r)} ${NkFormat.perFx(l.fxCurrency)}',
        ].join(' · '),
      ),
      footer: FilledButton(
        key: const ValueKey('nk-reopen-save'),
        onPressed: _busy ? null : _save,
        child: Text(_busy ? 'Đang mở chốt…' : 'Mở chốt giá vốn'),
      ),
      children: [
        ?_errorBanner(_banner),
        OmniGroupSection(
          children: [
            _area(
              key: const ValueKey('nk-reopen-note'),
              label: 'Lý do mở chốt · không bắt buộc',
              hint: 'Ví dụ: sửa tờ khai, thêm phí lưu bãi…',
              controller: _note,
              maxLength: 300,
              error: _error,
              enabled: !_busy,
            ),
          ],
        ),
        _hint(
          context,
          '${Vocab.unitCap} giữ giá vốn đang có tới lần chốt sau.',
        ),
      ],
    );
  }
}

// ===================================================================== chốt

/// Chốt giá vốn (web `CloseDialog`, artifact nk-close · nk-close-override):
/// tỉ lệ là số chính (gợi ý, chạm để sửa), phép tính; còn nợ NCC / khoản chưa
/// trả / khoản ¥ chưa ghi ₫ → băng đỏ nêu số + "Ghi đè, chốt khi còn nợ" +
/// lý do bắt buộc. Chỉ lô đã về kho (API `lot_not_received`).
Future<bool?> showNkCloseSheet(BuildContext context, {required KhoLot lot}) =>
    showOmniSheet<bool>(
      context: context,
      guardInput: true,
      builder: (_) => _CloseSheet(lot: lot),
    );

class _CloseSheet extends ConsumerStatefulWidget {
  const _CloseSheet({required this.lot});
  final KhoLot lot;

  @override
  ConsumerState<_CloseSheet> createState() => _CloseSheetState();
}

class _CloseSheetState extends ConsumerState<_CloseSheet> {
  late double? _rate = nkCloseDefaultRate(widget.lot);
  final _reason = TextEditingController();
  bool _override = false;
  bool _busy = false;
  String? _rateErr;
  String? _reasonErr;
  String? _banner;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _editRate() async {
    final v = await showOmniPrompt(
      context: context,
      title: 'Tỉ lệ chốt (${NkFormat.rateUnit(widget.lot.fxCurrency)})',
      confirmLabel: 'Xong',
      initialValue: _rate == null ? '' : NkFormat.rate(_rate!),
      hintText: '212,50',
      maxLength: 12,
      fieldKey: const ValueKey('nk-close-rate-input'),
    );
    if (v == null || !mounted) return;
    final r = nkParseRate(v);
    setState(() {
      _rate = r;
      _rateErr = r == null || r <= 0 ? 'Nhập tỉ lệ lớn hơn 0.' : null;
    });
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _rateErr = null;
      _reasonErr = null;
      _banner = null;
    });
    final blocked = nkCloseBlocked(widget.lot);
    try {
      await ref
          .read(nkActionsProvider)
          .close(
            widget.lot.id,
            rate: _rate!,
            overrideReason: blocked && _override ? _reason.text : null,
          );
      if (mounted) _doneWith(context, 'Đã chốt giá vốn');
    } on Object catch (e) {
      if (!mounted) return;
      final (errs, banner) = _split(e, const {'rate', 'override_reason'});
      setState(() {
        _busy = false;
        _rateErr = errs['rate'];
        _reasonErr = errs['override_reason'];
        // Máy chủ chặn mà màn chưa biết (số liệu vừa đổi): mở ô ghi đè.
        if (_reasonErr != null) _override = true;
        _banner = banner;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.lot;
    final t = l.totals;
    final rate = _rate ?? 0;
    final calc = nkCloseCalc(l, rate);
    final blocked = nkCloseBlocked(l) || _reasonErr != null;
    final due = t.dueYen ?? 0;
    final goodsDue = l.nextGoodsDue;
    final today = ref.watch(nkTodayProvider);
    final ready =
        !_busy &&
        rate > 0 &&
        (!blocked || (_override && _reason.text.trim().isNotEmpty));
    String vnd(num v) => NkFormat.vnd(v);
    final cur = l.fxCurrency;
    final per = NkFormat.perFx(cur);
    return OmniSheetBody(
      header: OmniSheetHeader(
        title: 'Chốt giá vốn',
        subtitle: [
          l.code,
          '${NkFormat.number(t.received)} ${Vocab.unit}',
          if (l.newsReceived > 0) '${NkFormat.number(l.newsReceived)} hàng mới',
          NkFormat.fx(calc.recYen, cur),
        ].join(' · '),
      ),
      footer: FilledButton(
        key: const ValueKey('nk-close-save'),
        onPressed: ready ? _save : null,
        child: Text(
          _busy
              ? 'Đang chốt…'
              : rate > 0
              ? 'Chốt giá vốn · ${NkFormat.rate(rate)} $per'
              : 'Chốt giá vốn',
        ),
      ),
      children: [
        ?_errorBanner(_banner),
        if (blocked) ...[
          OmniBanner(
            key: const ValueKey('nk-close-blocked'),
            tone: OmniBannerTone.danger,
            title: 'Chưa đủ điều kiện chốt',
            message: [
              if (due > 0)
                'Còn nợ ${l.supplierName ?? 'NCC'} ${NkFormat.fx(due, cur)}'
                    '${goodsDue == null ? '' : ' · hạn ${NkFormat.date(goodsDue)}'}',
              if (t.plannedCosts > 0)
                '${t.plannedCosts} khoản chưa trả · ${vnd(t.plannedVnd ?? 0)}',
              if (t.yenWithoutVnd > 0)
                '${t.yenWithoutVnd} khoản đã trả có ${NkFormat.fxSymbol(cur)} '
                    'nhưng chưa ghi số ₫',
              if (_reasonErr case final e? when !_override) e,
            ].join('\n'),
          ),
        ],
        NkAmountHero(
          key: const ValueKey('nk-close-rate'),
          text: rate > 0 ? '${NkFormat.rate(rate)} $per' : 'Nhập tỉ lệ',
          empty: rate <= 0,
          caption:
              calc.suggested != null && (calc.suggested! - rate).abs() < 0.005
              ? 'Gợi ý · chạm để sửa'
              : 'Tỉ lệ chốt · chạm để sửa',
          semanticsLabel:
              'Tỉ lệ chốt ${NkFormat.rate(rate)} đồng một '
              '${NkFormat.fxSpoken(cur)}',
          error: _rateErr,
          onTap: _busy ? null : _editRate,
        ),
        OmniGroupSection(
          key: const ValueKey('nk-close-calc'),
          children: [
            OmniGroupRow(
              title: 'Chi phí vào giá vốn',
              value: vnd(calc.basis),
              chevron: false,
            ),
            if (calc.perUnit != 0)
              OmniGroupRow(
                title: 'Trong đó chia đều theo ${Vocab.unit}',
                value: vnd(calc.perUnit),
                chevron: false,
              ),
            OmniGroupRow(
              title: '÷ Tiền hàng đã nhận',
              value: NkFormat.fx(calc.recYen, cur),
              chevron: false,
            ),
            if (calc.suggested case final s?)
              OmniGroupRow(
                title: 'Gợi ý',
                value: NkFormat.rate(s),
                chevron: false,
              ),
            OmniGroupRow(
              title: 'Giá vốn tạm (${NkFormat.rate(calc.applied)})',
              value: vnd(calc.provisional),
              chevron: false,
            ),
            OmniGroupRow(
              key: const ValueKey('nk-close-diff'),
              title: 'Chênh ghi sổ ${NkFormat.dayMonth(today)}',
              value: '${calc.diff > 0 ? '+' : ''}${vnd(calc.diff)}',
              chevron: false,
            ),
          ],
        ),
        if (blocked) ...[
          const SizedBox(height: OmniGroupSection.sheetGap),
          OmniGroupSection(
            children: [
              OmniGroupRow(
                title: 'Ghi đè, chốt khi còn nợ',
                chevron: false,
                trailing: Switch.adaptive(
                  key: const ValueKey('nk-close-override'),
                  value: _override,
                  onChanged: _busy
                      ? null
                      : (v) => setState(() => _override = v),
                ),
              ),
              if (_override)
                _area(
                  key: const ValueKey('nk-close-reason'),
                  label: 'Lý do ghi đè · bắt buộc',
                  controller: _reason,
                  maxLength: 500,
                  required: true,
                  error: _reasonErr,
                  enabled: !_busy,
                  onChanged: (_) => setState(() {}),
                ),
            ],
          ),
        ],
        _hint(
          context,
          'Phần chênh giữa giá tạm và giá chốt ghi vào sổ ngày hôm nay; ${Vocab.unit} đã '
          'giao tính vào giá vốn hàng bán của kỳ này. Tháng đã khoá sổ không '
          'bị đụng.',
        ),
      ],
    );
  }
}

// ===================================================================== bỏ nhập kho

/// Hỏi lại rồi bỏ nhập kho (`POST …/unreceive`, artifact nk-lot-undo). Trả
/// `true` khi đã bỏ.
Future<bool> confirmNkUnreceive(
  BuildContext context,
  WidgetRef ref, {
  required KhoLot lot,
}) async {
  final n = lot.items
      .where((i) => i.status == KhoLotItemStatus.received)
      .length;
  final ok = await showOmniConfirm(
    context: context,
    title: 'Bỏ nhập kho lô ${lot.code}?',
    message:
        '${n > 0 ? '${NkFormat.number(n)} ${Vocab.unit}' : 'Các ${Vocab.unit}'} của lô bị xoá khỏi '
        'tồn kho, phiếu nhận và phiếu chốt giá vốn bị huỷ.',
    confirmLabel: 'Bỏ nhập kho',
    destructive: true,
  );
  if (!ok || !context.mounted) return false;
  try {
    await ref.read(nkActionsProvider).unreceive(lot.id);
    if (context.mounted) showOmniToast(context, 'Đã bỏ nhập kho ${lot.code}.');
    return true;
  } on Object catch (e) {
    // Hàng mới đang giữ cho đơn → 422 `kho.cancel_stock_held` (câu của API).
    if (context.mounted) showOmniToast(context, nkErrorText(e));
    return false;
  }
}

// ===================================================================== mở bán trước

/// Mở bán trước khi hàng về (web `LotPresaleCard`, artifact nk-presale): ba
/// mức; mức "Admin và sale" có danh sách sale (tích hết = mọi sale, cần ít
/// nhất một). Lưu ngay khi chạm (`PUT /kho/lots/{id}`).
Future<void> showNkPresaleSheet(BuildContext context, {required KhoLot lot}) =>
    showOmniSheet<void>(
      context: context,
      builder: (_) => _PresaleSheet(lot: lot),
    );

class _PresaleSheet extends ConsumerStatefulWidget {
  const _PresaleSheet({required this.lot});
  final KhoLot lot;

  @override
  ConsumerState<_PresaleSheet> createState() => _PresaleSheetState();
}

class _PresaleSheetState extends ConsumerState<_PresaleSheet> {
  static const _modes = ['none', 'admin', 'sales'];
  static const _labels = ['Không mở', 'Chỉ admin', 'Admin và sale'];
  static Map<String, String> get _help => {
    'none': '${Vocab.unitCap} chưa về không hiện cho người bán.',
    'admin': 'Chỉ admin thấy lô ở Hàng sắp về và lên đơn đặt trước.',
    'sales': 'Admin và các sale được tích thấy lô ở Hàng sắp về.',
  };

  late String _mode = _modes.contains(widget.lot.presaleMode)
      ? widget.lot.presaleMode!
      : 'none';
  late List<String> _picked = widget.lot.presaleSales;
  bool _busy = false;

  Future<void> _save(Map<String, Object?> body, String done) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await ref.read(nkActionsProvider).setPresale(widget.lot.id, body);
      if (mounted) showOmniToast(context, done);
    } on Object catch (e) {
      if (mounted) showOmniToast(context, nkErrorText(e));
      rethrow;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _setMode(int i) async {
    final m = _modes[i];
    if (m == _mode) return;
    final before = _mode;
    setState(() => _mode = m);
    try {
      await _save({
        'presale_mode': m,
      }, 'Lô ${widget.lot.code} · mở bán trước: ${_labels[i]}.');
    } on Object {
      if (mounted) setState(() => _mode = before);
    }
  }

  Future<void> _setSale(List<String> all, String id, bool on) async {
    final before = _picked;
    final next = nkTogglePresaleSale(_picked, all, id, on);
    setState(() => _picked = next);
    try {
      await _save({
        'presale_sales': next,
      }, 'Đã cập nhật sale được bán lô ${widget.lot.code}.');
    } on Object {
      if (mounted) setState(() => _picked = before);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.lot;
    final open = l.items
        .where((i) => !i.hasPre && i.status != KhoLotItemStatus.received)
        .length;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final sales = ref.watch(nkPresaleSalesProvider);
    final all = [
      for (final s in sales.valueOrNull ?? const <({String id, String name})>[])
        s.id,
    ];
    final nChecked = all.where((id) => nkPresaleChecked(_picked, id)).length;
    return OmniSheetBody(
      header: OmniSheetHeader(
        title: 'Mở bán trước khi hàng về',
        subtitle:
            '${l.code} · ${NkFormat.number(open)} ${Vocab.unit} chưa có khách',
      ),
      children: [
        OmniSegmented(
          key: const ValueKey('nk-presale-mode'),
          labels: _labels,
          index: _modes.indexOf(_mode),
          onChanged: _busy ? (_) {} : _setMode,
        ),
        _hint(context, _help[_mode]!),
        if (_mode == 'sales') ...[
          const SizedBox(height: OmniGroupSection.gap),
          OmniGroupSection(
            key: const ValueKey('nk-presale-sales'),
            title: 'Sale được bán lô này',
            children: switch (sales) {
              AsyncValue(:final error?) when sales.valueOrNull == null => [
                OmniGroupRow(
                  title: 'Không tải được danh sách sale',
                  subtitle: nkErrorText(error),
                  value: 'Thử lại',
                  onTap: () => ref.invalidate(nkPresaleSalesProvider),
                ),
              ],
              _ when sales.valueOrNull == null => [
                const OmniGroupRow(title: 'Đang tải…', chevron: false),
              ],
              _ when all.isEmpty => [
                const OmniGroupRow(title: 'Chưa có sale nào.', chevron: false),
              ],
              _ => [
                for (final s in sales.valueOrNull!)
                  _SaleRow(
                    key: ValueKey('nk-presale-sale-${s.id}'),
                    name: s.name,
                    checked: nkPresaleChecked(_picked, s.id),
                    // Cần ít nhất một sale: người cuối không bỏ tích được.
                    last: nkPresaleChecked(_picked, s.id) && nChecked == 1,
                    onTap: _busy
                        ? null
                        : () => _setSale(
                            all,
                            s.id,
                            !nkPresaleChecked(_picked, s.id),
                          ),
                  ),
              ],
            },
          ),
          Padding(
            padding: const EdgeInsets.only(top: OmniSpacing.sm),
            child: Text(
              nChecked == 1
                  ? 'Cần ít nhất một sale. Muốn đóng thì chọn “Chỉ admin”.'
                  : 'Tích hết = mọi sale, kể cả người vào sau. Lưu ngay khi '
                        'chạm.',
              style: OmniType.caption.copyWith(color: muted),
            ),
          ),
        ],
      ],
    );
  }
}

class _SaleRow extends StatelessWidget {
  const _SaleRow({
    super.key,
    required this.name,
    required this.checked,
    required this.last,
    required this.onTap,
  });

  final String name;
  final bool checked;
  final bool last;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => OmniGroupRow(
    leading: OmniCheckMark(checked: checked, enabled: !last),
    title: name,
    chevron: false,
    onTap: last ? null : onTap,
    semanticsLabel: '$name, ${checked ? 'được bán' : 'không được bán'}',
  );
}

// ===================================================================== đặt trước

/// Sửa đặt trước (web `LotPreEditDialog`, artifact nk-pre-edit): giá bán là
/// số chính (> 0, chạm để sửa), ghi chú; "Mở đơn"; "Bỏ đặt trước" hỏi lại
/// (đơn còn mở → gỡ dòng chờ; đơn huỷ / không còn → gỡ đặt trước mồ côi).
/// Trả `true` khi đã bỏ đặt trước.
Future<bool?> showNkPreEditSheet(
  BuildContext context, {
  required KhoLot lot,
  required KhoLotItem item,
}) => showOmniSheet<bool>(
  context: context,
  guardInput: true,
  builder: (_) => _PreEditSheet(lot: lot, item: item),
);

class _PreEditSheet extends ConsumerStatefulWidget {
  const _PreEditSheet({required this.lot, required this.item});

  final KhoLot lot;
  final KhoLotItem item;

  @override
  ConsumerState<_PreEditSheet> createState() => _PreEditSheetState();
}

class _PreEditSheetState extends ConsumerState<_PreEditSheet> {
  late int? _price = widget.item.prePrice?.round();
  final _note = TextEditingController();
  bool _busy = false;
  String? _priceErr;
  String? _noteErr;
  String? _banner;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  String get _label {
    final i = widget.item;
    return '${i.name} · ${i.serial.isEmpty ? '—' : i.serial}';
  }

  Future<void> _editPrice() async {
    final v = await showMoneyKeypad(
      context: context,
      title: 'Giá bán (đ)',
      initial: _price,
    );
    if (v != null && mounted) {
      setState(() {
        _price = v;
        _priceErr = null;
      });
    }
  }

  Future<void> _save(NkPreOrder? o, NkPendingLine? line) async {
    if ((_price ?? 0) <= 0) {
      setState(() => _priceErr = 'Nhập giá bán lớn hơn 0.');
      return;
    }
    if (o == null || line == null) {
      setState(
        () => _banner =
            'Không tìm thấy dòng của ${Vocab.unit} trong đơn. Mở đơn để sửa.',
      );
      return;
    }
    setState(() {
      _busy = true;
      _priceErr = null;
      _noteErr = null;
      _banner = null;
    });
    try {
      final t = _note.text.trim();
      await ref
          .read(nkActionsProvider)
          .repricePre(
            o.id,
            line.lineId,
            price: _price!,
            note: t.isEmpty ? null : t,
          );
      if (mounted) {
        _doneWith(context, 'Đã lưu giá đặt trước mới.', result: false);
      }
    } on Object catch (e) {
      if (!mounted) return;
      final (errs, banner) = _split(e, const {'unit_price', 'note'});
      setState(() {
        _busy = false;
        _priceErr = errs['unit_price'];
        _noteErr = errs['note'];
        _banner = banner;
      });
    }
  }

  Future<void> _release(NkPreOrder? o, NkPendingLine? line) async {
    final ok = await showOmniConfirm(
      context: context,
      title: 'Bỏ đặt trước ${Vocab.unit} này?',
      message: '$_label rời khỏi đơn ${o?.code ?? '—'} và mở bán lại trong lô.',
      confirmLabel: 'Bỏ đặt trước',
      destructive: true,
    );
    if (!ok || !mounted) return;
    setState(() {
      _busy = true;
      _banner = null;
    });
    try {
      await ref
          .read(nkActionsProvider)
          .releasePre(
            lotId: widget.lot.id,
            iid: widget.item.iid,
            order: o,
            line: line,
          );
      if (mounted) {
        _doneWith(context, 'Đã bỏ đặt trước. ${Vocab.unitCap} mở bán lại.');
      }
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _banner = nkErrorText(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.lot;
    final i = widget.item;
    final orderId = i.preOrderId;
    final async = orderId == null
        ? const AsyncValue<NkPreOrder?>.data(null)
        : ref.watch(nkPreOrderProvider(orderId));
    final o = async.valueOrNull;
    final line = o?.lineOf(l.id, i.iid);
    final live = o != null && !o.cancelled;
    final perms = ref.watch(nkPermsProvider);
    final cost = perms.cost;
    // Quyền theo API: sửa giá / gỡ dòng của đơn cần `orders.write` +
    // `inventory.reserve`; gỡ đặt trước mồ côi cần `kho.write`.
    final canRelease = live && line != null ? perms.preEdit : perms.lotWrite;
    final est = nkEstimateCost(l, i.yen);
    String money(num? v) => v == null ? '—' : NkFormat.vnd(v);
    return OmniSheetBody(
      header: OmniSheetHeader(title: 'Sửa đặt trước', subtitle: _label),
      footer: Row(
        children: [
          Expanded(
            child: OutlinedButton(
              key: const ValueKey('nk-pre-release'),
              style: OutlinedButton.styleFrom(
                foregroundColor: OmniColors.dangerTextOf(context),
              ),
              onPressed: _busy || !canRelease ? null : () => _release(o, line),
              child: const Text('Bỏ đặt trước'),
            ),
          ),
          const SizedBox(width: OmniSpacing.sm),
          Expanded(
            child: FilledButton(
              key: const ValueKey('nk-pre-save'),
              onPressed: _busy || !live || line == null || !perms.preEdit
                  ? null
                  : () => _save(o, line),
              child: Text(_busy ? 'Đang lưu…' : 'Lưu thay đổi'),
            ),
          ),
        ],
      ),
      children: [
        ?_errorBanner(_banner),
        OmniGroupSection(
          children: [
            OmniGroupRow(
              key: const ValueKey('nk-pre-order'),
              title: switch (async) {
                _ when o != null => [
                  o.code,
                  if (o.customerName.isNotEmpty) o.customerName,
                ].join(' · '),
                AsyncValue(:final error?) => nkErrorText(error),
                _ => 'Đang tải đơn…',
              },
              subtitle: [
                if (o?.ownerName case final s? when s.isNotEmpty) 'sale $s',
                if (o != null && o.cancelled) 'Đơn đã huỷ',
              ].join(' · ').ifEmpty,
              trailing: o == null
                  ? null
                  : Text(
                      'Mở đơn',
                      style: OmniType.body.copyWith(
                        color: Theme.of(context).colorScheme.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
              chevron: false,
              onTap: o == null
                  ? null
                  : () {
                      final router = GoRouter.of(context);
                      Navigator.of(context).pop();
                      router.pushNamed(
                        OrdersRoutes.detail,
                        pathParameters: {'orderId': o.id},
                      );
                    },
            ),
          ],
        ),
        NkAmountHero(
          key: const ValueKey('nk-pre-price'),
          text: (_price ?? 0) > 0 ? NkFormat.vnd(_price!) : 'Nhập giá bán',
          empty: (_price ?? 0) <= 0,
          caption: cost
              ? 'Vốn tạm ${money(est)} · sỉ ${money(i.ws)} · lẻ ${money(i.rt)}'
              : 'Giá bán (đ)',
          semanticsLabel: 'Giá bán ${money(_price)}',
          error: _priceErr,
          onTap: _busy || !live ? null : _editPrice,
        ),
        OmniGroupSection(
          children: [
            _area(
              key: const ValueKey('nk-pre-note'),
              label: 'Ghi chú',
              hint: 'Lý do sửa, lưu ý cho sale',
              controller: _note,
              maxLength: 200,
              error: _noteErr,
              enabled: !_busy && live,
            ),
          ],
        ),
        _hint(
          context,
          'Sale và khách thấy thay đổi ngay sau khi lưu. Đổi khách hoặc người '
          'bán thì làm ở đơn hàng.',
        ),
      ],
    );
  }
}

extension on String {
  String? get ifEmpty => isEmpty ? null : this;
}
