import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/utils/fx_money.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../inventory/domain/kho_lot_models.dart';
import '../../inventory/domain/kho_moi_models.dart';
import '../../inventory/inventory.dart' show showInvOptions, showMoneyKeypad;
import '../application/nk_actions.dart';
import '../application/nk_providers.dart';
import '../domain/nk_format.dart';
import '../domain/nk_lot_ops.dart';
import 'widgets/nk_fields.dart';

/// Nhập kho (artifact nk-receive, duyệt 07/12/2026; web `ReceiveDialog`,
/// `lot-page.tsx:1804-2209`): ngày nhận (không sau hôm nay, không tháng khoá
/// sổ; trước ETD thì hỏi lại), kho nhận (công ty nhiều kho), tích cây — bỏ
/// tích = báo thiếu, chạm cây sửa model / serial thực tế; tìm, "Chỉ hiện cây
/// chưa xác nhận"; cây thừa ngoài list (model + giá ¥ thoả thuận ≥ 1, ghi
/// chú). Lô đã về mà còn cây báo thiếu: "Nhập kho bổ sung". Hàng mới đi chung
/// lô tự vào Hàng mới. Gửi `POST /kho/lots/{id}/receive` (Idempotency-Key).
class NkReceivePage extends ConsumerStatefulWidget {
  const NkReceivePage({super.key, required this.lotId});

  final String lotId;

  @override
  ConsumerState<NkReceivePage> createState() => _NkReceivePageState();
}

class _NkReceivePageState extends ConsumerState<NkReceivePage> {
  KhoLot? _lot;
  Map<String, NkReceivePick> _picked = const {};
  List<NkReceiveExtra> _extras = const [];
  late String _date = ref.read(nkTodayProvider);
  String? _warehouseId;
  String _q = '';
  bool _onlyOpen = false;
  bool _tried = false;
  bool _busy = false;
  bool _done = false;
  Map<String, String> _errors = const {};
  String? _banner;

  void _init(KhoLot lot) {
    _lot = lot;
    _picked = nkReceiveDefaults(lot);
  }

  bool get _dirty =>
      _extras.isNotEmpty ||
      _picked.entries.any((e) {
        final i = _lot?.items.where((x) => x.iid == e.key).firstOrNull;
        return !e.value.on ||
            (i != null &&
                (e.value.model != i.model || e.value.serial != i.serial));
      });

  void _set(String iid, NkReceivePick p) =>
      setState(() => _picked = {..._picked, iid: p});

  void _setAll(bool on) => setState(
    () => _picked = {
      for (final e in _picked.entries) e.key: e.value.copyWith(on: on),
    },
  );

  Future<void> _editItem(KhoLotItem i) async {
    final cur = _picked[i.iid]!;
    final next = await showOmniSheet<NkReceivePick>(
      context: context,
      builder: (_) => _ActualSheet(item: i, pick: cur),
    );
    if (next != null && mounted) _set(i.iid, next);
  }

  Future<void> _editExtra(int? n, NkKinds kinds) async {
    final res = await showOmniSheet<({NkReceiveExtra row, bool delete})>(
      context: context,
      expand: true,
      builder: (_) => _ExtraSheet(
        row: n == null ? NkReceiveExtra(kindId: kinds.unitDefault) : _extras[n],
        isNew: n == null,
        kinds: kinds,
        tried: _tried,
        currency: _lot?.fxCurrency ?? 'JPY',
        errors: n == null
            ? const {}
            : {
                for (final f in const ['model', 'yen'])
                  f: ?_errors['extras.$n.$f'],
                // Đa ngành Đợt 4: lỗi có thể nằm ở khoá chung `fx`.
                if (_errors['extras.$n.yen'] == null &&
                    _errors['extras.$n.fx'] != null)
                  'yen': _errors['extras.$n.fx']!,
              },
      ),
    );
    if (res == null || !mounted) return;
    setState(() {
      final list = [..._extras];
      if (n == null) {
        if (!res.delete) list.add(res.row);
      } else if (res.delete) {
        list.removeAt(n);
      } else {
        list[n] = res.row;
      }
      _extras = list;
      // Lỗi theo chỉ số dòng cũ không còn đúng sau khi sửa danh sách.
      _errors = {
        for (final e in _errors.entries)
          if (!e.key.startsWith('extras.')) e.key: e.value,
      };
    });
  }

  Future<void> _submit(KhoLot lot, NkKinds kinds) async {
    if (_extras.any((x) => x.bad)) {
      setState(() => _tried = true);
      return;
    }
    if (nkReceiveBeforeEtd(lot, _date)) {
      final ok = await showOmniConfirm(
        context: context,
        title:
            'Ngày nhận hàng trước ngày xuất cảng '
            '(${NkFormat.date(lot.etd!.substring(0, 10))})?',
        message: 'Kiểm tra lại năm, tháng của ngày nhận trước khi nhập kho.',
        confirmLabel: 'Vẫn nhập kho',
      );
      if (!ok || !mounted) return;
    }
    setState(() {
      _busy = true;
      _errors = const {};
      _banner = null;
    });
    try {
      final res = await ref
          .read(nkActionsProvider)
          .receive(
            lot.id,
            nkReceiveBody(
              lot: lot,
              picked: _picked,
              date: _date,
              warehouseId: _warehouseId,
              extras: _extras,
              fallbackKind: kinds.unitDefault,
            ),
          );
      if (!mounted) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      setState(() => _done = true);
      Navigator.of(context).pop(true);
      showOmniToast(
        null,
        res.skipped.isEmpty
            ? 'Đã nhập ${res.docCode ?? lot.code}'
            : 'Đã nhập ${res.docCode ?? lot.code}. Bỏ qua serial đã có trong '
                  'kho: ${res.skipped.join(', ')}',
        messenger: messenger,
      );
    } on Object catch (e) {
      if (!mounted) return;
      final errs = nkFieldErrors(e);
      final shown = errs.keys.where(
        (k) => k == 'date' || RegExp(r'^extras\.\d+\.(yen|model)$').hasMatch(k),
      );
      final other = errs.entries.where((x) => !shown.contains(x.key));
      setState(() {
        _busy = false;
        _errors = errs;
        _banner = errs.isEmpty
            ? nkErrorText(e)
            : (other.isEmpty ? null : other.first.value);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_lot == null) {
      final async = ref.watch(nkKhoLotProvider(widget.lotId));
      final lot = async.valueOrNull;
      if (lot == null) {
        return Scaffold(
          appBar: const OmniAppBar(title: 'Nhập kho'),
          body: async.hasError
              ? OmniErrorView(
                  error: async.error!,
                  onRetry: () => ref.invalidate(nkKhoLotProvider(widget.lotId)),
                )
              : const OmniSkeletonList(count: 8, height: 56),
        );
      }
      _init(lot);
    }
    final lot = _lot!;
    final meta = ref.watch(nkKhoMetaProvider).valueOrNull ?? const KhoMeta();
    final kinds = nkKindsOf(meta);
    return PopScope(
      canPop: _done || _busy || !_dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final leave = await showOmniConfirm(
          context: context,
          title: 'Bỏ lượt nhập kho này?',
          message:
              'Các ${Vocab.unit} đã tích, ${Vocab.unit} thừa vừa thêm chưa được lưu.',
          confirmLabel: 'Bỏ',
          destructive: true,
        );
        if (leave && context.mounted) {
          setState(() => _done = true);
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        appBar: OmniAppBar(
          title: 'Nhập kho',
          subtitle:
              '${lot.code} · ${NkFormat.number(lot.items.length)} ${Vocab.unit}',
          close: true,
        ),
        body: _body(context, lot, meta, kinds),
      ),
    );
  }

  Widget _body(BuildContext context, KhoLot lot, KhoMeta meta, NkKinds kinds) {
    final today = ref.watch(nkTodayProvider);
    final locked = ref.watch(nkLockedThroughProvider);
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final open = nkReceiveOpen(lot);
    final shown = nkReceiveShown(open, _picked, q: _q, onlyOpen: _onlyOpen);
    final chosen = open.where((i) => _picked[i.iid]?.on ?? false).length;
    final missing = open.length - chosen;
    final supplementary = lot.arrived;
    final lockedDate = nkInLockedMonth(_date, locked);
    final future = _date.compareTo(today) > 0;
    final dateErr =
        _errors['date'] ??
        (future
            ? 'Ngày nhận hàng không được sau hôm nay.'
            : lockedDate
            ? nkLockedText(locked!)
            : null);
    final ready =
        !_busy &&
        !lockedDate &&
        nkReceiveReady(
          lot: lot,
          date: _date,
          today: today,
          chosen: chosen,
          extras: _extras.length,
        );
    final newsLeft = supplementary
        ? 0
        : lot.news.where((n) => n.receivedQty < n.qty).length;
    final wh = meta.multiWarehouse
        ? (meta.warehouses.where((w) => w.id == _warehouseId).firstOrNull ??
              meta.warehouses.where((w) => w.isDefault).firstOrNull ??
              meta.warehouses.firstOrNull)
        : null;
    final dock = OmniBottomDock(
      key: const ValueKey('nk-recv-dock'),
      action: FilledButton(
        key: const ValueKey('nk-recv-save'),
        onPressed: ready ? () => _submit(lot, kinds) : null,
        child: Text(
          _busy
              ? 'Đang nhập kho…'
              : nkReceiveLabel(
                  count: chosen + _extras.length,
                  missing: missing,
                  supplementary: supplementary,
                ),
        ),
      ),
    );
    return OmniDockLayer(
      dock: dock,
      body: ListView(
        key: const ValueKey('nk-recv-list'),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: EdgeInsets.fromLTRB(
          OmniSpacing.lg,
          OmniSpacing.xs,
          OmniSpacing.lg,
          OmniDockLayer.listBottom(context),
        ),
        children: [
          if (_banner case final b?) ...[
            OmniBanner(
              key: const ValueKey('nk-recv-error'),
              tone: OmniBannerTone.danger,
              title: 'Chưa nhập kho được',
              message: b,
            ),
            const SizedBox(height: OmniSpacing.md),
          ],
          OmniGroupSection(
            children: [
              NkDateRow(
                keyName: 'nk-recv-date',
                title: 'Ngày nhận hàng',
                value: _date,
                today: today,
                notAfterToday: true,
                error: dateErr,
                enabled: !_busy,
                onPicked: (v) => setState(() {
                  _date = v;
                  _errors = {..._errors}..remove('date');
                }),
              ),
              if (wh != null)
                OmniGroupRow(
                  key: const ValueKey('nk-recv-wh'),
                  title: 'Nhập vào kho',
                  value: wh.name,
                  onTap: _busy
                      ? null
                      : () async {
                          final v = await showInvOptions<String>(
                            context: context,
                            title: 'Nhập vào kho',
                            selected: wh.id,
                            options: [
                              for (final w in meta.warehouses) (w.id, w.name),
                            ],
                          );
                          if (v != null) setState(() => _warehouseId = v.value);
                        },
                ),
            ],
          ),
          if (nkReceiveBeforeEtd(lot, _date))
            Padding(
              padding: const EdgeInsets.only(top: OmniSpacing.sm),
              child: Text(
                'Ngày nhận hàng trước ngày xuất cảng '
                '(${NkFormat.date(lot.etd!.substring(0, 10))})?',
                key: const ValueKey('nk-recv-before-etd'),
                style: OmniType.caption.copyWith(
                  color: OmniColors.warningTextOf(context),
                ),
              ),
            ),
          if (open.isNotEmpty) ...[
            const SizedBox(height: OmniSpacing.md),
            OmniSearchField(
              key: const ValueKey('nk-recv-search'),
              hint: 'Tìm model, serial…',
              debounce: Duration.zero,
              value: _q,
              onChanged: (v) => setState(() => _q = v),
              // Quét serial trên cây bằng camera → lọc đúng cây đó.
              trailing: IconButton(
                key: const ValueKey('nk-recv-scan'),
                tooltip: 'Quét serial',
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(
                  width: 44,
                  height: 44,
                ),
                onPressed: () async {
                  final code = await showOmniBarcodeScanner(
                    context,
                    title: 'Quét serial',
                    manualTitle: 'Nhập serial',
                  );
                  if (!mounted || code == null) return;
                  setState(() => _q = code.trim());
                },
                icon: const Icon(
                  LucideIcons.scanBarcode,
                  size: OmniIconSize.md,
                ),
              ),
            ),
            const SizedBox(height: OmniGroupSection.gap),
            OmniGroupSection(
              key: const ValueKey('nk-recv-items'),
              title:
                  'Đã xác nhận $chosen / ${open.length} ${Vocab.unit}'
                  '${missing > 0 ? ' · báo thiếu $missing' : ''}',
              trailingTitle: TextButton(
                key: const ValueKey('nk-recv-all'),
                onPressed: _busy ? null : () => _setAll(missing > 0),
                child: Text(missing > 0 ? 'Chọn tất cả' : 'Bỏ chọn tất cả'),
              ),
              children: [
                OmniGroupRow(
                  key: const ValueKey('nk-recv-only-open'),
                  title: 'Chỉ hiện ${Vocab.unit} chưa xác nhận',
                  chevron: false,
                  trailing: Switch.adaptive(
                    value: _onlyOpen,
                    onChanged: (v) => setState(() => _onlyOpen = v),
                  ),
                ),
                for (final i in shown)
                  _TickRow(
                    key: ValueKey('nk-recv-item-${i.iid}'),
                    item: i,
                    pick: _picked[i.iid]!,
                    onToggle: _busy
                        ? null
                        : () => _set(
                            i.iid,
                            _picked[i.iid]!.copyWith(on: !_picked[i.iid]!.on),
                          ),
                    onTap: _busy ? null : () => _editItem(i),
                  ),
                if (shown.isEmpty)
                  OmniGroupRow(
                    title: 'Không có ${Vocab.unit} khớp.',
                    chevron: false,
                  ),
              ],
            ),
          ],
          const SizedBox(height: OmniGroupSection.gap),
          OmniGroupSection(
            key: const ValueKey('nk-recv-extras'),
            title: '${Vocab.unitCap} thừa ngoài list',
            trailingTitle: TextButton(
              key: const ValueKey('nk-recv-extra-add'),
              onPressed: _busy || _extras.length >= 100
                  ? null
                  : () => _editExtra(null, kinds),
              child: Text('Thêm ${Vocab.unit} thừa'),
            ),
            children: [
              for (final (n, x) in _extras.indexed)
                OmniMoneyRow(
                  key: ValueKey('nk-recv-extra-$n'),
                  title: [
                    x.name.isEmpty ? '(Chưa có model)' : x.name,
                    if (x.serial.trim().isNotEmpty) x.serial.trim(),
                  ].join(' · '),
                  amount: x.yen == null
                      ? null
                      : NkFormat.fx(x.yen!, lot.fxCurrency),
                  subtitle: Text(
                    [
                      nkAgreedPriceLabel(lot.fxCurrency),
                      if (x.note.trim().isNotEmpty) 'Ghi chú: ${x.note.trim()}',
                    ].join(' · '),
                    maxLines: 2,
                  ),
                  subtitleMaxLines: 2,
                  status: () {
                    final err =
                        _errors['extras.$n.model'] ??
                        _errors['extras.$n.yen'] ??
                        _errors['extras.$n.fx'] ??
                        (_tried && x.modelMissing
                            ? 'Nhập model ${Vocab.unit} thừa'
                            : _tried && x.yenMissing
                            ? 'Nhập ${nkAgreedPrice(lot.fxCurrency)} '
                                  'cho ${Vocab.unit} thừa'
                            : null);
                    return err == null
                        ? null
                        : OmniStatusLabel(label: err, tone: OmniTone.danger);
                  }(),
                  onTap: _busy ? null : () => _editExtra(n, kinds),
                ),
              if (_extras.isEmpty)
                OmniGroupRow(
                  title: 'Không có',
                  subtitle:
                      '${Vocab.unitCap} có trong container nhưng không có trong packing '
                      'list. Nhập ${nkAgreedPrice(lot.fxCurrency)} '
                      'với nhà cung cấp.',
                  chevron: false,
                ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(top: OmniSpacing.sm),
            child: Text(
              [
                if (newsLeft > 0)
                  '$newsLeft model hàng mới đi chung lô vào Hàng mới.',
                '${Vocab.unitCap} được chọn vào Tồn kho với giá vốn tạm tính = '
                    '${FxMoney.isLegacy(lot.fxCurrency) ? 'giá Yên' : 'giá ${lot.fxCurrency}'} × '
                    'tỉ lệ tạm của lô. ${Vocab.unitCap} không chọn ghi "Báo thiếu", nhận '
                    'bổ sung sau.',
              ].join(' '),
              style: OmniType.caption.copyWith(color: muted),
            ),
          ),
        ],
      ),
    );
  }
}

/// Một cây: dấu tích (chạm = nhận / báo thiếu), tên, dòng phụ serial · màu
/// hoặc "Thực tế: …" khi sửa khác list, "báo thiếu" khi bỏ tích. Chạm dòng
/// sửa model / serial thực tế.
class _TickRow extends StatelessWidget {
  const _TickRow({
    super.key,
    required this.item,
    required this.pick,
    required this.onToggle,
    required this.onTap,
  });

  final KhoLotItem item;
  final NkReceivePick pick;
  final VoidCallback? onToggle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final i = item;
    final changed = pick.model != i.model || pick.serial != i.serial;
    final sub = [
      if (changed)
        'Thực tế: ${pick.model} · ${pick.serial.isEmpty ? '—' : pick.serial} '
            '(list ${i.serial.isEmpty ? '—' : i.serial})'
      else ...[
        if (i.serial.isEmpty) 'Chưa có serial' else i.serial,
        ?i.color,
      ],
      if (!pick.on) 'báo thiếu',
      if (i.hasPre) 'đặt trước',
    ].join(' · ');
    return OmniGroupRow(
      leading: Semantics(
        button: true,
        checked: pick.on,
        label: 'Nhận ${i.name}',
        child: InkResponse(
          key: ValueKey('nk-recv-tick-${i.iid}'),
          onTap: onToggle,
          radius: OmniSpacing.xl,
          child: SizedBox.square(
            dimension: 44,
            child: Center(
              child: OmniCheckMark(checked: pick.on, danger: !pick.on),
            ),
          ),
        ),
      ),
      title: i.name.isEmpty ? '(Chưa có model)' : i.name,
      subtitle: sub,
      chevron: changed,
      onTap: onTap,
      semanticsLabel: [i.name, sub, pick.on ? 'nhận' : 'báo thiếu'].join(', '),
    );
  }
}

/// Sửa model / serial thực tế của một cây (web hai ô "Model thực tế",
/// "Serial thực tế"); bật / tắt nhận.
class _ActualSheet extends StatefulWidget {
  const _ActualSheet({required this.item, required this.pick});

  final KhoLotItem item;
  final NkReceivePick pick;

  @override
  State<_ActualSheet> createState() => _ActualSheetState();
}

class _ActualSheetState extends State<_ActualSheet> {
  late NkReceivePick _p = widget.pick;

  Future<String?> _text(String title, String value, int max) async =>
      (await showOmniPrompt(
        context: context,
        title: title,
        confirmLabel: 'Xong',
        initialValue: value,
        maxLength: max,
        optional: true,
        fieldKey: ValueKey('nk-recv-input-$title'),
      ))?.trim();

  @override
  Widget build(BuildContext context) {
    final i = widget.item;
    return OmniSheetBody(
      header: OmniSheetHeader(
        title: i.name.isEmpty ? '(Chưa có model)' : i.name,
        subtitle: [
          'Trong list: ${i.model}',
          if (i.serial.isNotEmpty) i.serial,
        ].join(' · '),
      ),
      footer: FilledButton(
        key: const ValueKey('nk-recv-actual-done'),
        onPressed: () => Navigator.of(context).pop(_p),
        child: const Text('Xong'),
      ),
      children: [
        OmniGroupSection(
          children: [
            OmniGroupRow(
              key: const ValueKey('nk-recv-actual-on'),
              title: 'Nhận ${Vocab.unit} này',
              subtitle: _p.on ? null : 'Không nhận = báo thiếu',
              chevron: false,
              trailing: Switch.adaptive(
                value: _p.on,
                onChanged: (v) => setState(() => _p = _p.copyWith(on: v)),
              ),
            ),
            OmniGroupRow(
              key: const ValueKey('nk-recv-actual-model'),
              title: 'Model thực tế',
              value: _p.model,
              onTap: !_p.on
                  ? null
                  : () async {
                      final v = await _text('Model thực tế', _p.model, 120);
                      if (v != null && v.isNotEmpty) {
                        setState(() => _p = _p.copyWith(model: v));
                      }
                    },
            ),
            OmniGroupRow(
              key: const ValueKey('nk-recv-actual-serial'),
              title: 'Serial thực tế',
              value: _p.serial.isEmpty ? 'Chưa có' : _p.serial,
              onTap: !_p.on
                  ? null
                  : () async {
                      final v = await _text('Serial thực tế', _p.serial, 60);
                      if (v != null) {
                        setState(() => _p = _p.copyWith(serial: v));
                      }
                    },
            ),
          ],
        ),
      ],
    );
  }
}

/// Một cây thừa ngoài list: Loại hàng, Hãng, Model (bắt buộc), Serial, Giá
/// yên thoả thuận (≥ 1, bắt buộc), Ghi chú; Xoá dòng · Xong.
class _ExtraSheet extends StatefulWidget {
  const _ExtraSheet({
    required this.row,
    required this.isNew,
    required this.kinds,
    required this.tried,
    required this.errors,
    this.currency = 'JPY',
  });

  final NkReceiveExtra row;
  final bool isNew;
  final NkKinds kinds;
  final bool tried;

  /// Ngoại tệ của lô (đa ngành Đợt 4; JPY như cũ).
  final String currency;

  /// Lỗi 422 của dòng (`model`, `yen`).
  final Map<String, String> errors;

  @override
  State<_ExtraSheet> createState() => _ExtraSheetState();
}

class _ExtraSheetState extends State<_ExtraSheet> {
  late NkReceiveExtra _r = widget.row;
  late bool _tried = widget.tried;

  void _put(NkReceiveExtra r) => setState(() => _r = r);

  Future<String?> _text(String title, String value, int max) async =>
      (await showOmniPrompt(
        context: context,
        title: title,
        confirmLabel: 'Xong',
        initialValue: value,
        maxLength: max,
        optional: true,
        fieldKey: ValueKey('nk-extra-input-$title'),
      ))?.trim();

  @override
  Widget build(BuildContext context) {
    final kindName = {for (final k in widget.kinds.unit) k.id: k.label};
    final danger = OmniColors.dangerTextOf(context);
    final modelErr =
        (_tried && _r.modelMissing ? 'Nhập model ${Vocab.unit} thừa' : null) ??
        (_r.model == widget.row.model ? widget.errors['model'] : null);
    final yenErr =
        (_tried && _r.yenMissing
            ? 'Nhập ${nkAgreedPrice(widget.currency)} '
                  'cho ${Vocab.unit} thừa'
            : null) ??
        (_r.yen == widget.row.yen ? widget.errors['yen'] : null);
    Widget? add(bool empty) => empty ? const NkAddText() : null;
    return OmniSheetBody(
      header: OmniSheetHeader(
        title: widget.isNew
            ? 'Thêm ${Vocab.unit} thừa'
            : '${Vocab.unitCap} thừa ngoài list',
        subtitle:
            '${Vocab.unitCap} có trong container nhưng không có trong packing list',
      ),
      footer: Row(
        children: [
          if (!widget.isNew) ...[
            Expanded(
              child: OutlinedButton(
                key: const ValueKey('nk-extra-delete'),
                style: OutlinedButton.styleFrom(foregroundColor: danger),
                onPressed: () => Navigator.of(context)
                    .pop<({NkReceiveExtra row, bool delete})>((
                      row: _r,
                      delete: true,
                    )),
                child: const Text('Xoá dòng'),
              ),
            ),
            const SizedBox(width: OmniSpacing.sm),
          ],
          Expanded(
            child: FilledButton(
              key: const ValueKey('nk-extra-done'),
              onPressed: () {
                if (_r.bad) {
                  setState(() => _tried = true);
                  return;
                }
                Navigator.of(context).pop<({NkReceiveExtra row, bool delete})>((
                  row: _r,
                  delete: false,
                ));
              },
              child: const Text('Xong'),
            ),
          ),
        ],
      ),
      children: [
        OmniGroupSection(
          children: [
            OmniGroupRow(
              key: const ValueKey('nk-extra-kind'),
              title: 'Loại hàng',
              value: kindName[_r.kindId] ?? 'Chưa chọn',
              onTap: () async {
                final v = await showInvOptions<String>(
                  context: context,
                  title: 'Loại hàng',
                  options: [for (final k in widget.kinds.unit) (k.id, k.label)],
                  selected: _r.kindId,
                );
                if (v?.value != null) _put(_r.copyWith(kindId: v!.value));
              },
            ),
            OmniGroupRow(
              key: const ValueKey('nk-extra-brand'),
              title: 'Hãng',
              value: _r.brand.isEmpty ? null : _r.brand,
              trailing: add(_r.brand.isEmpty),
              onTap: () async {
                final v = await _text('Hãng', _r.brand, 60);
                if (v != null) _put(_r.copyWith(brand: v));
              },
            ),
            OmniGroupRow(
              key: const ValueKey('nk-extra-model'),
              title: 'Model',
              value: _r.model.isEmpty ? null : _r.model,
              trailing: add(_r.model.isEmpty),
              error: modelErr,
              onTap: () async {
                final v = await _text('Model', _r.model, 120);
                if (v != null) _put(_r.copyWith(model: v));
              },
            ),
            OmniGroupRow(
              key: const ValueKey('nk-extra-serial'),
              title: 'Serial',
              value: _r.serial.isEmpty ? null : _r.serial,
              trailing: add(_r.serial.isEmpty),
              onTap: () async {
                final v = await _text('Serial', _r.serial, 60);
                if (v != null) _put(_r.copyWith(serial: v));
              },
            ),
            OmniGroupRow(
              key: const ValueKey('nk-extra-yen'),
              title: nkAgreedPriceLabel(widget.currency),
              value: _r.yen == null
                  ? null
                  : NkFormat.fx(_r.yen!, widget.currency),
              trailing: add(_r.yen == null),
              error: yenErr,
              onTap: () async {
                final v = await showMoneyKeypad(
                  context: context,
                  title: nkAgreedPriceLabel(widget.currency),
                  initial: _r.yen,
                  unit: NkFormat.fxUnit(widget.currency),
                  decimals: FxMoney.exponent(widget.currency),
                );
                if (v != null) _put(_r.copyWith(yen: () => v > 0 ? v : null));
              },
            ),
            OmniGroupRow(
              key: const ValueKey('nk-extra-note'),
              title: 'Ghi chú',
              value: _r.note.isEmpty ? null : _r.note,
              trailing: add(_r.note.isEmpty),
              onTap: () async {
                final v = await _text('Ghi chú', _r.note, 500);
                if (v != null) _put(_r.copyWith(note: v));
              },
            ),
          ],
        ),
      ],
    );
  }
}
