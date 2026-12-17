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
import '../domain/nk_lot_ops.dart';
import 'widgets/nk_fields.dart';

/// Nhập kho (Bản Chính đợt 5, artifact A5-5 `nk/nhap-kho` · `a5-xn-cay` ·
/// `a5-quet` · `a5-xn-nhap`, duyệt 16/12/2026; web `LotReceivePage`): nhập
/// đủ cả lô. Mỗi cây phải được xác nhận (đủ model, có serial, không trùng);
/// quét serial để điền / xác nhận. Cây không có trong container: người có
/// giá vốn xoá khỏi lô (`/drop`), người kho báo thiếu cho kế toán
/// (`/report-missing`). Xác nhận đủ → sheet Xem lại → `POST …/receive`.
class NkReceivePage extends ConsumerStatefulWidget {
  const NkReceivePage({super.key, required this.lotId});

  final String lotId;

  @override
  ConsumerState<NkReceivePage> createState() => _NkReceivePageState();
}

class _NkReceivePageState extends ConsumerState<NkReceivePage> {
  KhoLot? _lot;
  Map<String, NkReceivePick> _picked = const {};
  late String _date = ref.read(nkTodayProvider);
  String? _warehouseId;
  String _q = '';
  bool _onlyOpen = true;
  bool _busy = false;
  bool _done = false;
  Map<String, String> _errors = const {};
  String? _banner;

  void _init(KhoLot lot) {
    _lot = lot;
    _picked = nkReceiveDefaults(lot);
  }

  bool get _dirty => _picked.entries.any((e) {
    final i = _lot?.items.where((x) => x.iid == e.key).firstOrNull;
    return e.value.on ||
        (i != null && (e.value.model != i.model || e.value.serial != i.serial));
  });

  void _set(String iid, NkReceivePick p) =>
      setState(() => _picked = {..._picked, iid: p});

  /// Chọn tất cả cây đã đủ (có serial, không trùng, có model).
  void _confirmAll() {
    final dups = nkReceiveDups(_picked);
    setState(
      () => _picked = {
        for (final e in _picked.entries)
          e.key: nkReceiveProblem(e.value, dups) == null
              ? e.value.copyWith(on: true)
              : e.value,
      },
    );
  }

  Future<void> _openItem(KhoLotItem i) async {
    final lot = _lot!;
    final res = await showOmniSheet<_ItemResult>(
      context: context,
      builder: (_) => _ItemSheet(
        lot: lot,
        item: i,
        pick: _picked[i.iid]!,
        others: {
          for (final e in _picked.entries)
            if (e.key != i.iid) e.key: e.value,
        },
        canDrop: ref.read(nkPermsProvider).cost,
      ),
    );
    if (res == null || !mounted) return;
    switch (res) {
      case _Confirmed(:final pick):
        // Dòng đổi sang đã tích là đủ phản hồi; không toast che nút đáy.
        _set(i.iid, pick);
      case _Drop():
        await _drop(i);
      case _Report():
        await _report(i);
    }
  }

  Future<void> _drop(KhoLotItem i) async {
    final lot = _lot!;
    final ok = await showOmniConfirm(
      context: context,
      title: 'Bỏ ${i.name} khỏi ${lot.code}?',
      message: i.hasPre
          ? 'Khách đã đặt ${Vocab.unit} này. Đơn mất dòng giữ, sale của đơn '
                'nhận thông báo.'
          : '${Vocab.unitCap} không có trong container. Giá vốn tạm của lô '
                'chia lại cho các ${Vocab.unit} còn lại.',
      confirmLabel: 'Bỏ khỏi lô',
      destructive: true,
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    try {
      final next = await ref.read(nkActionsProvider).dropRows(lot.id, [i.iid]);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _lot = next;
        _picked = {
          for (final e in _picked.entries)
            if (e.key != i.iid) e.key: e.value,
        };
      });
      showOmniToast(context, 'Đã bỏ ${i.name} khỏi ${lot.code}.');
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      showOmniToast(context, nkErrorText(e));
    }
  }

  Future<void> _report(KhoLotItem i) async {
    final lot = _lot!;
    final note = await showOmniPrompt(
      context: context,
      title: 'Báo ${i.name} không về?',
      message: 'Người phụ trách lô nhận thông báo để bỏ khỏi lô.',
      confirmLabel: 'Báo thiếu',
      maxLength: 300,
      optional: true,
      hintText: 'Ghi chú',
      fieldKey: const ValueKey('nk-recv-report-note'),
    );
    if (note == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref.read(nkActionsProvider).reportMissing(lot.id, [
        i.iid,
      ], note.trim().isEmpty ? null : note);
      if (!mounted) return;
      setState(() => _busy = false);
      showOmniToast(context, 'Đã báo ${i.name} không về.');
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      showOmniToast(context, nkErrorText(e));
    }
  }

  /// Quét một serial: khớp cây còn mở thì xác nhận cây đó; không khớp mà
  /// còn cây thiếu serial thì chọn cây để điền.
  Future<void> _scan() async {
    final code = (await showOmniBarcodeScanner(
      context,
      title: 'Quét serial',
      manualTitle: 'Nhập serial',
    ))?.trim();
    if (!mounted || code == null || code.isEmpty) return;
    final lot = _lot!;
    final open = nkReceiveOpen(lot);
    final key = code.toUpperCase();
    final hit = open
        .where((i) => _picked[i.iid]!.serial.trim().toUpperCase() == key)
        .firstOrNull;
    if (hit != null) {
      _set(hit.iid, _picked[hit.iid]!.copyWith(on: true));
    } else {
      final free = [
        for (final i in open)
          if (_picked[i.iid]!.serial.trim().isEmpty) i,
      ];
      if (free.isEmpty) {
        showOmniToast(context, '$code không có trong lô.');
        return;
      }
      final pick = await showInvOptions<String>(
        context: context,
        title: 'Điền $code cho ${Vocab.unit}',
        options: [for (final i in free) (i.iid, i.name)],
      );
      final iid = pick?.value;
      if (iid == null || !mounted) return;
      _set(iid, _picked[iid]!.copyWith(serial: code, on: true));
    }
    if (!mounted) return;
    final left = _picked.values.where((p) => !p.on).length;
    final name = (hit ?? open.firstWhere((i) => _picked[i.iid]!.on)).name;
    showOmniToast(
      context,
      '$name · $code. ${left > 0 ? 'Còn $left ${Vocab.unit}.' : 'Đủ cả lô.'}',
    );
  }

  Future<void> _review(KhoLot lot, KhoMeta meta, String? whName) async {
    final go = await showOmniSheet<bool>(
      context: context,
      builder: (_) => _ReviewSheet(
        lot: lot,
        date: _date,
        warehouse: whName,
        showCost: ref.read(nkPermsProvider).cost,
      ),
    );
    if (go == true && mounted) await _submit(lot);
  }

  Future<void> _submit(KhoLot lot) async {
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
            ),
          );
      if (!mounted) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      setState(() => _done = true);
      Navigator.of(context).pop(true);
      showOmniToast(
        null,
        'Đã nhập kho ${lot.code}'
        '${res.docCode == null ? '' : ', phiếu ${res.docCode}'}.',
        messenger: messenger,
      );
    } on Object catch (e) {
      if (!mounted) return;
      final errs = nkFieldErrors(e);
      setState(() {
        _busy = false;
        _errors = errs;
        _banner = errs.isEmpty
            ? nkErrorText(e)
            : errs.entries.where((x) => x.key != 'date').firstOrNull?.value;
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
    return PopScope(
      canPop: _done || _busy || !_dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final leave = await showOmniConfirm(
          context: context,
          title: 'Bỏ lượt nhập kho này?',
          message: 'Các ${Vocab.unit} đã xác nhận chưa được lưu.',
          confirmLabel: 'Bỏ',
          destructive: true,
        );
        if (leave && context.mounted) {
          setState(() => _done = true);
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        appBar: OmniAppBar(title: 'Nhập kho ${lot.code}', close: true),
        body: _body(context, lot, meta),
      ),
    );
  }

  Widget _body(BuildContext context, KhoLot lot, KhoMeta meta) {
    final today = ref.watch(nkTodayProvider);
    final locked = ref.watch(nkLockedThroughProvider);
    final open = nkReceiveOpen(lot);
    final dups = nkReceiveDups(_picked);
    final shown = nkReceiveShown(open, _picked, q: _q, onlyOpen: _onlyOpen);
    final left = open.where((i) => !(_picked[i.iid]?.on ?? false)).length;
    final noSerial = open
        .where((i) => _picked[i.iid]!.serial.trim().isEmpty)
        .length;
    final canAll = open.any(
      (i) =>
          !_picked[i.iid]!.on &&
          nkReceiveProblem(_picked[i.iid]!, dups) == null,
    );
    final news = lot.news
        .where((n) => !lot.arrived && n.receivedQty < n.qty)
        .toList();
    final lockedDate = nkInLockedMonth(_date, locked);
    final dateErr =
        _errors['date'] ??
        (_date.compareTo(today) > 0
            ? 'Ngày nhận hàng không được sau hôm nay.'
            : lockedDate
            ? nkLockedText(locked!)
            : null);
    final ready =
        !_busy &&
        dateErr == null &&
        nkReceiveReady(lot: lot, picked: _picked, date: _date, today: today);
    final wh = meta.multiWarehouse
        ? (meta.warehouses.where((w) => w.id == _warehouseId).firstOrNull ??
              meta.warehouses.where((w) => w.isDefault).firstOrNull ??
              meta.warehouses.firstOrNull)
        : null;
    final dock = OmniBottomDock(
      key: const ValueKey('nk-recv-dock'),
      action: FilledButton(
        key: const ValueKey('nk-recv-save'),
        onPressed: ready ? () => _review(lot, meta, wh?.name) : null,
        child: Text(
          _busy
              ? 'Đang nhập kho…'
              : nkReceiveLabel(left: left, count: open.length),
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
                title: 'Ngày nhận',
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
                  title: 'Nhập vào',
                  value: wh.name,
                  onTap: _busy
                      ? null
                      : () async {
                          final v = await showInvOptions<String>(
                            context: context,
                            title: 'Nhập vào',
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
          if (open.isNotEmpty) ...[
            const SizedBox(height: OmniSpacing.md),
            OmniSegmented(
              key: const ValueKey('nk-recv-seg'),
              labels: const ['Chưa xác nhận', 'Tất cả'],
              counts: [left, open.length],
              index: _onlyOpen ? 0 : 1,
              onChanged: (i) => setState(() => _onlyOpen = i == 0),
            ),
            const SizedBox(height: OmniSpacing.sm),
            OmniSearchField(
              key: const ValueKey('nk-recv-search'),
              hint: 'Model, serial',
              debounce: Duration.zero,
              value: _q,
              onChanged: (v) => setState(() => _q = v),
              trailing: IconButton(
                key: const ValueKey('nk-recv-scan'),
                tooltip: 'Quét serial',
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(
                  width: 44,
                  height: 44,
                ),
                onPressed: _busy ? null : _scan,
                icon: const Icon(
                  LucideIcons.scanBarcode,
                  size: OmniIconSize.md,
                ),
              ),
            ),
            if (noSerial > 0)
              Padding(
                padding: const EdgeInsets.only(top: OmniSpacing.sm),
                child: Text(
                  '$noSerial ${Vocab.unit} thiếu serial.',
                  key: const ValueKey('nk-recv-no-serial'),
                  style: OmniType.caption.copyWith(
                    color: OmniColors.dangerTextOf(context),
                  ),
                ),
              ),
            const SizedBox(height: OmniGroupSection.gap),
            OmniGroupSection(
              key: const ValueKey('nk-recv-items'),
              title:
                  'Đã xác nhận ${open.length - left}/${open.length} '
                  '${Vocab.unit}',
              trailingTitle: canAll
                  ? TextButton(
                      key: const ValueKey('nk-recv-all'),
                      onPressed: _busy ? null : _confirmAll,
                      child: const Text('Chọn tất cả'),
                    )
                  : null,
              children: [
                for (final i in shown)
                  _ItemRow(
                    key: ValueKey('nk-recv-item-${i.iid}'),
                    item: i,
                    pick: _picked[i.iid]!,
                    problem: nkReceiveProblem(_picked[i.iid]!, dups),
                    onToggle: _busy
                        ? null
                        : () {
                            final p = _picked[i.iid]!;
                            if (!p.on && nkReceiveProblem(p, dups) != null) {
                              _openItem(i);
                            } else {
                              _set(i.iid, p.copyWith(on: !p.on));
                            }
                          },
                    onEdit: _busy ? null : () => _openItem(i),
                  ),
                if (shown.isEmpty)
                  OmniGroupRow(
                    key: const ValueKey('nk-recv-none'),
                    title: left == 0 && _q.isEmpty
                        ? 'Đã xác nhận đủ ${open.length} ${Vocab.unit}'
                        : 'Không có ${Vocab.unit} khớp',
                    chevron: false,
                  ),
              ],
            ),
          ],
          if (news.isNotEmpty) ...[
            const SizedBox(height: OmniGroupSection.gap),
            OmniGroupSection(
              key: const ValueKey('nk-recv-news'),
              title: 'Hàng đi kèm',
              children: [
                for (final n in news)
                  OmniGroupRow(
                    title: n.name,
                    value: NkFormat.number(n.qty - n.receivedQty),
                    chevron: false,
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Một cây: dấu tích (chạm = xác nhận / bỏ), tên, dòng phụ serial · đặt
/// trước, hoặc lỗi đỏ (thiếu serial, trùng); nút phải mở sheet sửa / quét.
class _ItemRow extends StatelessWidget {
  const _ItemRow({
    super.key,
    required this.item,
    required this.pick,
    required this.problem,
    required this.onToggle,
    required this.onEdit,
  });

  final KhoLotItem item;
  final NkReceivePick pick;
  final String? problem;
  final VoidCallback? onToggle;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final i = item;
    final changed =
        pick.model.trim() != i.model || pick.serial.trim() != i.serial;
    final name = changed && pick.model.trim().isNotEmpty
        ? [i.brand, pick.model.trim()].where((s) => s.isNotEmpty).join(' ')
        : i.name;
    final sub = problem == null
        ? [pick.serial.trim(), if (i.hasPre) 'đặt trước'].join(' · ')
        : null;
    return OmniGroupRow(
      leading: Semantics(
        button: true,
        checked: pick.on,
        label: 'Xác nhận $name',
        child: InkResponse(
          key: ValueKey('nk-recv-tick-${i.iid}'),
          onTap: onToggle,
          radius: OmniSpacing.xl,
          child: SizedBox.square(
            dimension: 44,
            child: Center(child: OmniCheckMark(checked: pick.on)),
          ),
        ),
      ),
      title: name.isEmpty ? '(Chưa có model)' : name,
      subtitle: sub,
      error: problem,
      chevron: false,
      trailing: IconButton(
        key: ValueKey('nk-recv-edit-${i.iid}'),
        tooltip: 'Sửa $name',
        onPressed: onEdit,
        icon: Icon(
          problem != null ? LucideIcons.scanBarcode : LucideIcons.pencil,
          size: OmniIconSize.md,
        ),
      ),
      onTap: onEdit,
      semanticsLabel: [
        name,
        ?sub,
        ?problem,
        pick.on ? 'đã xác nhận' : 'chưa xác nhận',
      ].join(', '),
    );
  }
}

sealed class _ItemResult {
  const _ItemResult();
}

class _Confirmed extends _ItemResult {
  const _Confirmed(this.pick);
  final NkReceivePick pick;
}

class _Drop extends _ItemResult {
  const _Drop();
}

class _Report extends _ItemResult {
  const _Report();
}

/// Một cây (artifact `a5-xn-cay`): model / serial thực tế, quét serial, đơn
/// đặt trước; "Xác nhận cây này"; cây không về: bỏ khỏi lô (có giá vốn) hoặc
/// báo thiếu cho kế toán.
class _ItemSheet extends StatefulWidget {
  const _ItemSheet({
    required this.lot,
    required this.item,
    required this.pick,
    required this.others,
    required this.canDrop,
  });

  final KhoLot lot;
  final KhoLotItem item;
  final NkReceivePick pick;
  final Map<String, NkReceivePick> others;
  final bool canDrop;

  @override
  State<_ItemSheet> createState() => _ItemSheetState();
}

class _ItemSheetState extends State<_ItemSheet> {
  late NkReceivePick _p = widget.pick.copyWith(on: true);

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
    final dups = nkReceiveDups({...widget.others, i.iid: _p});
    final problem = nkReceiveProblem(_p, dups);
    final serialErr = problem == null || problem == 'Thiếu model'
        ? null
        : problem;
    return OmniSheetBody(
      header: OmniSheetHeader(
        title: i.name.isEmpty ? '(Chưa có model)' : i.name,
        subtitle: widget.lot.code,
      ),
      footer: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FilledButton(
            key: const ValueKey('nk-recv-item-ok'),
            onPressed: problem == null
                ? () => Navigator.of(context).pop<_ItemResult>(_Confirmed(_p))
                : null,
            child: Text('Xác nhận ${Vocab.unit} này'),
          ),
          const SizedBox(height: OmniSpacing.xs),
          TextButton(
            key: ValueKey(
              widget.canDrop ? 'nk-recv-item-drop' : 'nk-recv-item-report',
            ),
            style: TextButton.styleFrom(
              foregroundColor: OmniColors.dangerTextOf(context),
            ),
            onPressed: () => Navigator.of(context).pop<_ItemResult>(
              widget.canDrop ? const _Drop() : const _Report(),
            ),
            child: Text(
              widget.canDrop
                  ? 'Không có trong container, xoá khỏi lô'
                  : 'Báo thiếu ${Vocab.unit} cho kế toán',
            ),
          ),
        ],
      ),
      children: [
        OmniGroupSection(
          children: [
            OmniGroupRow(
              key: const ValueKey('nk-recv-actual-model'),
              title: 'Model thực tế',
              value: _p.model.isEmpty ? null : _p.model,
              trailing: _p.model.isEmpty ? const NkAddText() : null,
              error: problem == 'Thiếu model' ? problem : null,
              onTap: () async {
                final v = await _text('Model thực tế', _p.model, 120);
                if (v != null && mounted) {
                  setState(() => _p = _p.copyWith(model: v));
                }
              },
            ),
            OmniGroupRow(
              key: const ValueKey('nk-recv-actual-serial'),
              title: 'Serial thực tế',
              value: _p.serial.isEmpty ? null : _p.serial,
              trailing: _p.serial.isEmpty ? const NkAddText() : null,
              error: serialErr,
              onTap: () async {
                final v = await _text('Serial thực tế', _p.serial, 60);
                if (v != null && mounted) {
                  setState(() => _p = _p.copyWith(serial: v));
                }
              },
            ),
            OmniGroupRow.add(
              key: const ValueKey('nk-recv-actual-scan'),
              title: 'Quét serial',
              icon: LucideIcons.scanBarcode,
              onTap: () async {
                final code = await showOmniBarcodeScanner(
                  context,
                  title: 'Quét serial',
                  manualTitle: 'Nhập serial',
                );
                if (code != null && mounted) {
                  setState(() => _p = _p.copyWith(serial: code.trim()));
                }
              },
            ),
          ],
        ),
        if (i.hasPre) ...[
          const SizedBox(height: OmniGroupSection.sheetGap),
          OmniGroupSection(
            children: [
              OmniGroupRow(
                title: 'Đặt trước',
                value: i.prePrice == null
                    ? 'Có đơn giữ'
                    : NkFormat.vnd(i.prePrice!),
                chevron: false,
              ),
            ],
          ),
        ],
      ],
    );
  }
}

/// Xem lại trước khi nhập (artifact `a5-xn-nhap`): số cây, hàng đi kèm, kho,
/// ngày, cây đặt trước; người có giá vốn thấy giá vốn tạm.
class _ReviewSheet extends StatelessWidget {
  const _ReviewSheet({
    required this.lot,
    required this.date,
    required this.warehouse,
    required this.showCost,
  });

  final KhoLot lot;
  final String date;
  final String? warehouse;
  final bool showCost;

  @override
  Widget build(BuildContext context) {
    final open = nkReceiveOpen(lot);
    final newsQty = lot.arrived
        ? 0
        : lot.news.fold(0, (a, n) => a + (n.qty - n.receivedQty));
    final pre = open.where((i) => i.hasPre).length;
    final rate = lot.rateInUse;
    final fxSum = open.fold<double>(0, (a, i) => a + (i.yen ?? 0));
    final costSum = open.fold<int>(
      0,
      (a, i) => a + (nkEstimateCost(lot, i.yen) ?? 0),
    );
    final cur = lot.fxCurrency;
    return OmniSheetBody(
      header: OmniSheetHeader(
        title: 'Nhập kho',
        subtitle: [lot.code, ?lot.supplierName].join(' · '),
      ),
      footer: FilledButton(
        key: const ValueKey('nk-recv-go'),
        onPressed: () => Navigator.of(context).pop(true),
        child: Text(nkReceiveLabel(left: 0, count: open.length)),
      ),
      children: [
        OmniGroupSection(
          key: const ValueKey('nk-recv-review'),
          children: [
            OmniGroupRow(
              title: 'Số ${Vocab.unit}',
              value: NkFormat.number(open.length),
              chevron: false,
            ),
            if (newsQty > 0)
              OmniGroupRow(
                title: 'Hàng đi kèm',
                value: NkFormat.number(newsQty),
                chevron: false,
              ),
            if (warehouse case final w?)
              OmniGroupRow(title: 'Nhập vào', value: w, chevron: false),
            OmniGroupRow(
              title: 'Ngày nhận',
              value: NkFormat.date(date),
              chevron: false,
            ),
            if (pre > 0)
              OmniGroupRow(
                title: '${Vocab.unitCap} đặt trước, giữ cho đơn',
                value: NkFormat.number(pre),
                chevron: false,
              ),
          ],
        ),
        if (showCost && rate != null) ...[
          const SizedBox(height: OmniGroupSection.sheetGap),
          OmniGroupSection(
            key: const ValueKey('nk-recv-cost'),
            title: 'Giá vốn tạm',
            children: [
              OmniGroupRow(
                title: 'Tỉ lệ tạm (${NkFormat.rateUnit(cur)})',
                value: NkFormat.rate(rate),
                chevron: false,
              ),
              OmniGroupRow(
                title: 'Tiền hàng',
                value: NkFormat.vnd(
                  FxMoney.vndRaw(fxSum, rate, lot.fxExponent).round(),
                ),
                chevron: false,
              ),
              if ((lot.totals.perUnitShare ?? 0) > 0)
                OmniGroupRow(
                  title: 'Chia đều mỗi ${Vocab.unit}',
                  value: NkFormat.vnd(lot.totals.perUnitShare!),
                  chevron: false,
                ),
              OmniGroupRow(
                title: 'Giá trị nhập kho',
                value: NkFormat.vnd(costSum),
                chevron: false,
              ),
            ],
          ),
        ],
      ],
    );
  }
}
