import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/error/app_exception.dart';
import '../../../core/nav/shell_bar_inset.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../../security/session/session_controller.dart';
import '../application/kho_moi_providers.dart';
import '../domain/inventory_format.dart';
import '../domain/kho_moi_models.dart';
import '../routes.dart';
import 'kho_adjust_new_page.dart';
import 'widgets/inventory_ui.dart';
import 'widgets/kho_catalog_ui.dart';
import 'widgets/kho_moi_ui.dart';

/// Phân đoạn của danh sách Kiểm kê.
enum _ListTab { counting, done, all }

/// Kiểm kê (KHO-5, artifact kho-counts-list; web `counts-page.tsx`): phiếu
/// `KK` (bỏ phiếu đã bỏ như web), phân đoạn Đang kiểm · Đã xong · Tất cả;
/// dòng "KK-0007 · Kho chính" · Có / theo sổ · ngày · người lập · không thấy /
/// chưa kiểm (hoặc hàng mới lệch). Khay "Mở phiếu kiểm kê" (`kho.adjust`):
/// chọn kho — kho đang có phiếu mở bị mờ, nêu mã phiếu (một phiếu đang mở
/// mỗi kho, API 422). Chạm phiếu → màn kiểm (màn con, giữ tab).
class KhoCountsPage extends ConsumerStatefulWidget {
  const KhoCountsPage({super.key});

  @override
  ConsumerState<KhoCountsPage> createState() => _KhoCountsPageState();
}

class _KhoCountsPageState extends ConsumerState<KhoCountsPage> {
  _ListTab _tab = _ListTab.all;
  bool _opening = false;

  void _push(String id) {
    final router = GoRouter.maybeOf(context);
    if (router == null) return;
    // Mở tương đối (màn con của Kiểm kê): bản sao tab `/a/kho/counts` giữ mục.
    khoPushSub<void>(context, id);
  }

  Future<void> _open(KhoMeta meta, List<KhoCount> open) async {
    final active = [
      for (final w in meta.warehouses)
        if (!w.off) w,
    ];
    KhoCount? c;
    if (active.length > 1) {
      c = await showOmniSheet<KhoCount>(
        context: context,
        builder: (_) => _OpenCountSheet(warehouses: active, open: open),
      );
    } else {
      setState(() => _opening = true);
      try {
        c = await ref
            .read(khoCountActionsProvider)
            .open(warehouseId: active.firstOrNull?.id);
      } catch (e) {
        if (mounted) InvUi.toast(context, InvUi.error(e));
      } finally {
        if (mounted) setState(() => _opening = false);
      }
    }
    if (c == null || !mounted) return;
    ref.invalidate(khoCountsProvider);
    _push(c.id);
  }

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(khoMoiPermsProvider);
    if (!perms.read) {
      return const Scaffold(
        appBar: OmniAppBar(title: 'Kiểm kê'),
        body: OmniEmptyState(
          icon: LucideIcons.lock,
          title: 'Chưa có quyền xem Kho',
          message: 'Quản trị cấp quyền ở Cài đặt › Vai trò.',
        ),
      );
    }
    final meta = ref.watch(khoMetaProvider).valueOrNull ?? const KhoMeta();
    final res = ref.watch(khoCountsProvider);
    final counts = res.valueOrNull;
    final open = [
      for (final c in counts ?? const <KhoCount>[])
        if (c.counting) c,
    ];
    final done = [
      for (final c in counts ?? const <KhoCount>[])
        if (!c.counting) c,
    ];
    final active = [
      for (final w in meta.warehouses)
        if (!w.off) w,
    ];
    // Mỗi kho một phiếu đang kiểm: hết kho trống thì không mở thêm.
    final canOpen =
        perms.adjust &&
        counts != null &&
        (active.isEmpty ||
            active.any((w) => !open.any((c) => c.warehouseId == w.id)));
    final dock = canOpen
        ? OmniBottomDock(
            key: const ValueKey('kho-counts-dock'),
            action: FilledButton(
              key: const ValueKey('kho-count-open'),
              onPressed: _opening ? null : () => _open(meta, open),
              child: const Text('Mở phiếu kiểm kê', maxLines: 1),
            ),
          )
        : null;

    Widget row(KhoCount c) {
      final seen = c.count(KhoCountMark.seen);
      final missing = c.count(KhoCountMark.missing);
      final pending = c.count(KhoCountMark.pending);
      return OmniMoneyRow(
        key: ValueKey('kho-count-${c.id}'),
        title: [c.code, ?meta.warehouseName(c.warehouseId)].join(' · '),
        amount: '$seen / ${c.lines.length}',
        subtitle: Text(
          [
            KhoUi.dayMonth(c.date),
            if ((c.byName ?? '').isNotEmpty) c.byName!,
            if (c.counting) ...[
              'không thấy $missing',
              'chưa kiểm $pending',
            ] else ...[
              if (missing > 0) 'không thấy $missing',
              if (c.qtyDiffText case final d?)
                'hàng mới lệch $d'
              else if (missing == 0)
                'không lệch',
            ],
          ].join(' · '),
          maxLines: 2,
        ),
        subtitleMaxLines: 2,
        status: c.counting
            ? const OmniStatusLabel(label: 'Đang kiểm', tone: OmniTone.info)
            : const OmniStatusLabel(label: 'Đã xong'),
        onTap: () => _push(c.id),
      );
    }

    final List<Widget> body = switch (res) {
      AsyncValue(:final error?) when counts == null => [
        OmniErrorView(
          error: error,
          onRetry: () => ref.invalidate(khoCountsProvider),
        ),
      ],
      _ when counts == null => [const InvSkeleton(count: 3, height: 64)],
      _ when counts.isEmpty => [
        const OmniEmptyState(
          key: ValueKey('kho-counts-empty'),
          compact: true,
          icon: LucideIcons.clipboardCheck,
          tone: OmniEmptyTone.neutral,
          title: 'Chưa có phiếu kiểm kê',
        ),
      ],
      _ => [
        if (_tab != _ListTab.done && open.isNotEmpty)
          OmniGroupSection(
            key: const ValueKey('kho-counts-open'),
            title: _tab == _ListTab.all ? 'Đang kiểm' : null,
            dividerIndent: 16,
            children: [for (final c in open) row(c)],
          ),
        if (_tab != _ListTab.counting && done.isNotEmpty)
          OmniGroupSection(
            key: const ValueKey('kho-counts-done'),
            title: _tab == _ListTab.all ? 'Đã xong' : null,
            dividerIndent: 16,
            children: [for (final c in done) row(c)],
          ),
        if ((_tab == _ListTab.counting && open.isEmpty) ||
            (_tab == _ListTab.done && done.isEmpty))
          const OmniEmptyState(
            compact: true,
            icon: LucideIcons.clipboardCheck,
            tone: OmniEmptyTone.neutral,
            title: 'Không có phiếu nào',
          ),
      ],
    };

    return Scaffold(
      appBar: const OmniAppBar(title: 'Kiểm kê'),
      body: OmniDockLayer(
        dock: dock,
        body: RefreshIndicator(
          onRefresh: () => ref.refresh(khoCountsProvider.future),
          child: ListView(
            key: const ValueKey('kho-counts-list'),
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(
              16,
              8,
              16,
              dock == null
                  ? OmniFabLayer.listBottom(context, hasFab: false)
                  : OmniDockLayer.listBottom(context),
            ),
            children: [
              OmniPillFilter(
                key: const ValueKey('kho-counts-tabs'),
                padding: EdgeInsets.zero,
                items: [
                  OmniPillFilterItem('Đang kiểm', count: open.length),
                  OmniPillFilterItem('Đã xong', tally: done.length),
                  const OmniPillFilterItem('Tất cả'),
                ],
                index: _tab.index,
                onChanged: (i) => setState(() => _tab = _ListTab.values[i]),
              ),
              for (final w in body) ...[
                const SizedBox(height: OmniGroupSection.gap),
                w,
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Sheet "Mở phiếu kiểm kê" (artifact kho-count-new): một kho; kho đang có
/// phiếu mở bị mờ kèm mã phiếu. 422 `warehouse_id` hiện trong sheet.
class _OpenCountSheet extends ConsumerStatefulWidget {
  const _OpenCountSheet({required this.warehouses, required this.open});

  final List<KhoWarehouse> warehouses;
  final List<KhoCount> open;

  @override
  ConsumerState<_OpenCountSheet> createState() => _OpenCountSheetState();
}

class _OpenCountSheetState extends ConsumerState<_OpenCountSheet> {
  String? _picked;
  bool _busy = false;
  String? _error;

  KhoCount? _openAt(String warehouseId) =>
      widget.open.where((c) => c.warehouseId == warehouseId).firstOrNull;

  @override
  void initState() {
    super.initState();
    final free = [
      for (final w in widget.warehouses)
        if (_openAt(w.id) == null) w,
    ];
    _picked =
        (free.where((w) => w.isDefault).firstOrNull ?? free.firstOrNull)?.id;
  }

  Future<void> _submit() async {
    if (_picked == null || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final c = await ref
          .read(khoCountActionsProvider)
          .open(warehouseId: _picked);
      if (mounted) Navigator.of(context).pop(c);
    } on ValidationException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.firstFor('warehouse_id') ?? e.message;
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = InvUi.error(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) => OmniSheetBody(
    header: const OmniSheetHeader(title: 'Mở phiếu kiểm kê'),
    footer: FilledButton(
      key: const ValueKey('kho-count-open-save'),
      onPressed: _picked == null || _busy ? null : _submit,
      child: Text(_busy ? 'Đang mở…' : 'Mở phiếu kiểm kê', maxLines: 1),
    ),
    children: [
      OmniGroupSection(
        dividerIndent: 54,
        children: [
          for (final w in widget.warehouses)
            () {
              final busy = _openAt(w.id);
              final row = OmniGroupRow(
                key: ValueKey('kho-count-open-wh-${w.id}'),
                leading: OmniCheckMark(checked: _picked == w.id),
                title: w.name,
                subtitle: busy != null
                    ? 'đang có ${busy.code}'
                    : (w.addr ?? '').trim().isEmpty
                    ? null
                    : w.addr,
                chevron: false,
                error: _picked == w.id ? _error : null,
                onTap: busy != null || _busy
                    ? null
                    : () => setState(() {
                        _picked = w.id;
                        _error = null;
                      }),
              );
              return busy != null ? Opacity(opacity: .45, child: row) : row;
            }(),
        ],
      ),
    ],
  );
}

/// Một phiếu kiểm kê (artifact kho-counts · kho-count-serial · kho-count-done).
///
/// Đang kiểm: gõ / quét serial (máy quét cầm tay gõ rồi Enter; nút camera),
/// phân đoạn Chưa kiểm · Có · Không thấy, mỗi cây "Không thấy" / "Có" một
/// chạm; chạm cây → "Sửa serial theo thực tế" (API `kho.dot3a`); hàng mới
/// đếm bằng − / +, "Lưu số đếm" một lượt. Khay: "Đánh dấu tất cả là Có" ·
/// "Lưu số đếm" · "Hoàn tất · N cây chưa kiểm" (hỏi lại; còn số đếm chưa lưu
/// thì chưa hoàn tất được, như web). ⋯ "Bỏ phiếu" hỏi lại.
///
/// Đã xong: Có / theo sổ, Không thấy (vẫn còn trong tồn), hàng mới đã chỉnh
/// số; khay "Lập phiếu điều chỉnh" mở form với các cây không thấy.
class KhoCountPage extends ConsumerStatefulWidget {
  const KhoCountPage({super.key, required this.countId});
  final String countId;

  @override
  ConsumerState<KhoCountPage> createState() => _KhoCountPageState();
}

class _KhoCountPageState extends ConsumerState<KhoCountPage> {
  KhoCountMark _seg = KhoCountMark.pending;

  /// Bản phiếu server trả sau lượt ghi gần nhất — hiện ngay, không chờ đọc lại.
  KhoCount? _doc;

  /// Số đếm hàng mới chưa lưu (mã → số).
  final _draft = <String, int>{};
  int _field = 0;
  bool _busy = false;

  KhoCountActions get _api => ref.read(khoCountActionsProvider);

  void _back() {
    final router = GoRouter.maybeOf(context);
    if (router != null && router.canPop()) {
      router.pop();
    } else if (router != null) {
      router.goNamed(InventoryRoutes.khoCounts);
    } else {
      Navigator.of(context).maybePop();
    }
  }

  Future<void> _run(Future<KhoCount?> Function() job, [String? done]) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final doc = await job();
      if (!mounted) return;
      setState(() => _doc = doc ?? _doc);
      if (doc == null) ref.invalidate(khoCountProvider(widget.countId));
      if (done != null) InvUi.toast(context, done);
    } catch (e) {
      if (mounted) InvUi.toast(context, InvUi.error(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _scan(String raw, KhoMeta meta) async {
    final serial = raw.trim();
    if (serial.isEmpty) return;
    setState(() => _field++);
    try {
      final r = await _api.scan(widget.countId, serial);
      if (!mounted) return;
      final where = meta.warehouseName(r.warehouseId);
      final msg = switch (r.result) {
        KhoScanResult.found => 'Có: ${r.name ?? serial}',
        KhoScanResult.notInList =>
          where == null
              ? '$serial không thuộc kho này hoặc đã rời tồn.'
              : '$serial không thuộc kho này (đang ở $where).',
        KhoScanResult.unknown =>
          'Không tìm thấy serial $serial. Sai serial? Chạm ${Vocab.unit} để sửa.',
      };
      InvUi.toast(context, msg);
      if (r.result == KhoScanResult.found) {
        setState(() => _doc = null);
        ref.invalidate(khoCountProvider(widget.countId));
      }
    } catch (e) {
      if (mounted) InvUi.toast(context, InvUi.error(e));
    }
  }

  Future<void> _camera(KhoMeta meta) async {
    final code = await showOmniBarcodeScanner(
      context,
      title: 'Quét serial',
      manualTitle: 'Nhập serial',
    );
    if (code == null || !mounted) return;
    await _scan(code, meta);
  }

  Future<void> _mark(KhoCountLine l, KhoCountMark m) =>
      _run(() => _api.mark(widget.countId, l.unitId, m));

  Future<void> _markAll(KhoCount c) => _run(
    () => _api.markAll(widget.countId, [
      for (final l in c.lines)
        if (l.mark == KhoCountMark.pending) l.unitId,
    ]),
  );

  Future<void> _saveCounted() async {
    if (_draft.isEmpty) return;
    final draft = Map<String, int?>.of(_draft);
    await _run(() async {
      final c = await _api.saveCounted(widget.countId, draft);
      _draft.clear();
      return c;
    }, 'Đã lưu số đếm.');
  }

  Future<void> _complete(KhoCount c) async {
    final pending = c.count(KhoCountMark.pending);
    final ok = await showOmniConfirm(
      context: context,
      title: 'Hoàn tất ${c.code}?',
      message: pending == 0
          ? 'Hoàn tất chỉ chỉnh số hàng mới.'
          : 'Còn $pending ${Vocab.unit} chưa kiểm. Hoàn tất chỉ chỉnh số hàng mới.',
      confirmLabel: 'Hoàn tất',
      cancelLabel: 'Kiểm tiếp',
    );
    if (!ok || !mounted) return;
    await _run(() => _api.complete(widget.countId), 'Đã hoàn tất · ${c.code}');
  }

  Future<void> _discard(KhoCount c) async {
    final scanned = c.lines.length - c.count(KhoCountMark.pending);
    final ok = await showOmniConfirm(
      context: context,
      title: 'Bỏ phiếu kiểm kê ${c.code}?',
      message: scanned == 0
          ? 'Kết quả đã quét sẽ mất.'
          : 'Kết quả đã quét $scanned ${Vocab.unit} sẽ mất.',
      confirmLabel: 'Bỏ phiếu',
      cancelLabel: 'Giữ phiếu',
      destructive: true,
    );
    if (!ok || !mounted || _busy) return;
    setState(() => _busy = true);
    try {
      await _api.discard(widget.countId);
      if (!mounted) return;
      InvUi.toast(context, 'Đã bỏ phiếu ${c.code}');
      _back();
    } catch (e) {
      if (!mounted) return;
      InvUi.toast(context, InvUi.error(e));
      setState(() => _busy = false);
    }
  }

  Future<void> _more(BuildContext btn, KhoCount c) async {
    final box = btn.findRenderObject() as RenderBox?;
    if (box == null) return;
    final pick = await showOmniAnchoredMenu<String>(
      context: context,
      anchor: box.localToGlobal(Offset.zero) & box.size,
      menuKey: const ValueKey('kho-count-more-menu'),
      semanticsLabel: 'Thêm',
      builder: (menu) => OmniAnchoredMenuItem(
        key: const ValueKey('kho-count-discard'),
        icon: LucideIcons.trash2,
        label: 'Bỏ phiếu',
        destructive: true,
        onTap: () => Navigator.of(menu).pop('discard'),
      ),
    );
    if (pick == 'discard' && mounted) await _discard(c);
  }

  Future<void> _fixSerial(KhoCount c, KhoCountLine l) async {
    final next = await showOmniSheet<KhoCount>(
      context: context,
      guardInput: true,
      builder: (_) => _SerialSheet(count: c, line: l),
    );
    if (next == null || !mounted) return;
    setState(() => _doc = next);
    InvUi.toast(
      context,
      'Đã sửa serial thành ${next.lines.where((x) => x.unitId == l.unitId).firstOrNull?.serial ?? ''}.',
    );
  }

  void _toAdjust(KhoCount c) {
    final missing = [
      for (final l in c.lines)
        if (l.mark == KhoCountMark.missing)
          (id: l.unitId, name: l.name, serial: l.serial),
    ];
    openKhoAdjustNew(
      context,
      reason: 'lost',
      units: missing,
      warehouseId: c.warehouseId,
    );
  }

  @override
  Widget build(BuildContext context) {
    final res = ref.watch(khoCountProvider(widget.countId));
    final meta = ref.watch(khoMetaProvider).valueOrNull ?? const KhoMeta();
    final perms = ref.watch(khoMoiPermsProvider);
    final c = _doc ?? res.valueOrNull;
    final live = c != null && c.counting && perms.adjust;
    final pending = c?.count(KhoCountMark.pending) ?? 0;
    final dirty = _draft.isNotEmpty;

    final OmniBottomDock? dock;
    if (live) {
      dock = OmniBottomDock(
        key: const ValueKey('kho-count-dock'),
        extra: [
          Row(
            children: [
              Expanded(
                child: TextButton(
                  key: const ValueKey('kho-count-mark-all'),
                  onPressed: _busy || pending == 0 ? null : () => _markAll(c),
                  child: const Text('Đánh dấu tất cả là Có', maxLines: 1),
                ),
              ),
              if (c.qtyLines.isNotEmpty)
                TextButton(
                  key: const ValueKey('kho-count-save-qty'),
                  onPressed: _busy || !dirty ? null : _saveCounted,
                  child: const Text('Lưu số đếm', maxLines: 1),
                ),
            ],
          ),
        ],
        action: FilledButton(
          key: const ValueKey('kho-count-complete'),
          onPressed: _busy || dirty ? null : () => _complete(c),
          child: Text(
            pending == 0
                ? 'Hoàn tất'
                : 'Hoàn tất · ${KhoUi.units(pending)} chưa kiểm',
            maxLines: 1,
          ),
        ),
      );
    } else if (c != null &&
        c.done &&
        perms.adjust &&
        c.count(KhoCountMark.missing) > 0) {
      dock = OmniBottomDock(
        key: const ValueKey('kho-count-done-dock'),
        action: FilledButton(
          key: const ValueKey('kho-count-to-adjust'),
          onPressed: () => _toAdjust(c),
          child: const Text('Lập phiếu điều chỉnh', maxLines: 1),
        ),
      );
    } else {
      dock = null;
    }

    final List<Widget> body = switch (res) {
      AsyncValue(:final error?) when c == null => [
        OmniErrorView(
          error: error,
          onRetry: () => ref.invalidate(khoCountProvider(widget.countId)),
        ),
      ],
      _ when c == null => [const InvSkeleton(count: 4, height: 64)],
      _ when c.counting => _counting(c, live),
      _ => _done(c),
    };

    final where = c == null ? null : meta.warehouseName(c.warehouseId);
    return Scaffold(
      appBar: OmniAppBar(
        title: c?.code ?? 'Kiểm kê',
        subtitle: c == null
            ? null
            : [
                ?where,
                c.counting ? 'Đang kiểm' : 'Đã xong',
                if (!c.counting && (c.byName ?? '').isNotEmpty) c.byName!,
              ].join(' · '),
        showAccount: false,
        fallbackBack: _back,
        actions: [
          if (live)
            Builder(
              builder: (btn) => IconButton(
                key: const ValueKey('kho-count-more'),
                tooltip: 'Thêm: Bỏ phiếu',
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(
                  width: 44,
                  height: 44,
                ),
                onPressed: _busy ? null : () => _more(btn, c),
                icon: const Icon(LucideIcons.ellipsis, size: OmniIconSize.md),
              ),
            ),
        ],
        bottom: live
            ? OmniSearchBottom(
                key: ValueKey('kho-count-scan-$_field'),
                fieldKey: const ValueKey('kho-count-scan'),
                hint: 'Quét hoặc gõ serial',
                // Gửi khi Enter (máy quét cầm tay gõ serial rồi Enter).
                debounce: const Duration(days: 1),
                onChanged: (_) {},
                onSubmitted: (v) => _scan(v, meta),
                trailing: IconButton(
                  key: const ValueKey('kho-count-camera'),
                  tooltip: 'Quét serial',
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(
                    width: 44,
                    height: 44,
                  ),
                  onPressed: () => _camera(meta),
                  icon: const Icon(
                    LucideIcons.scanBarcode,
                    size: OmniIconSize.md,
                  ),
                ),
              )
            : null,
      ),
      body: OmniDockLayer(
        dock: dock,
        body: OmniTopBarOverlap.wrap(
          child: Builder(
            builder: (context) {
              final top = OmniTopBarOverlap.of(context);
              return RefreshIndicator(
                edgeOffset: top,
                onRefresh: () {
                  setState(() => _doc = null);
                  return ref.refresh(khoCountProvider(widget.countId).future);
                },
                child: ListView(
                  key: const ValueKey('kho-count-list'),
                  physics: const AlwaysScrollableScrollPhysics(),
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: EdgeInsets.fromLTRB(
                    16,
                    top + 4,
                    16,
                    dock == null
                        ? ShellBarInset.coveredBottom(context) + 24
                        : OmniDockLayer.listBottom(context),
                  ),
                  children: [
                    for (var i = 0; i < body.length; i++) ...[
                      if (i > 0) const SizedBox(height: OmniGroupSection.gap),
                      body[i],
                    ],
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  List<Widget> _counting(KhoCount c, bool live) {
    final seen = c.count(KhoCountMark.seen);
    final pending = c.count(KhoCountMark.pending);
    final missing = c.count(KhoCountMark.missing);
    final lines = [
      for (final l in c.lines)
        if (l.mark == _seg) l,
    ];
    final canSerial =
        live &&
        ref.watch(
          sessionProvider.select((s) => s.apiSupports(khoDot3aCapability)),
        );
    const segs = [
      KhoCountMark.pending,
      KhoCountMark.seen,
      KhoCountMark.missing,
    ];
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final diffs = [
      for (final q in c.qtyLines)
        if (((_draft[q.itemId] ?? q.counted) ?? q.book) != q.book) q,
    ];

    Widget markButtons(KhoCountLine l) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (l.mark != KhoCountMark.missing)
          _MiniButton(
            key: ValueKey('kho-count-miss-${l.unitId}'),
            label: 'Không thấy',
            semantics: 'Không thấy ${l.name}',
            onPressed: _busy ? null : () => _mark(l, KhoCountMark.missing),
          ),
        if (l.mark == KhoCountMark.pending) const SizedBox(width: 6),
        if (l.mark != KhoCountMark.seen)
          _MiniButton(
            key: ValueKey('kho-count-ok-${l.unitId}'),
            label: 'Có',
            semantics: 'Có ${l.name}',
            onPressed: _busy ? null : () => _mark(l, KhoCountMark.seen),
          ),
      ],
    );

    return [
      OmniPillFilter(
        key: const ValueKey('kho-count-tabs'),
        padding: EdgeInsets.zero,
        items: [
          OmniPillFilterItem('Chưa kiểm', count: pending),
          OmniPillFilterItem('Có', tally: seen),
          OmniPillFilterItem('Không thấy', tally: missing),
        ],
        index: segs.indexOf(_seg),
        onChanged: (i) => setState(() => _seg = segs[i]),
      ),
      if (c.lines.isEmpty)
        OmniGroupSection(
          children: [
            InvMutedRow('Kho này không có ${Vocab.unit} đàn nào theo sổ.'),
          ],
        )
      else
        OmniGroupSection(
          key: const ValueKey('kho-count-units'),
          dividerIndent: 16,
          children: [
            for (final l in lines)
              OmniGroupRow(
                key: ValueKey('kho-count-line-${l.unitId}'),
                title: l.name.isEmpty ? '${Vocab.unitCap} đàn' : l.name,
                subtitle: [
                  l.serial.isEmpty ? 'không serial' : l.serial,
                  if ((l.lotText ?? '').isNotEmpty) l.lotText!,
                  if (l.serialWas case final w?)
                    'sổ cũ ghi ${w.isEmpty ? 'không serial' : w}',
                ].join(' · '),
                chevron: false,
                semanticsLabel: canSerial ? '${l.name}, sửa serial' : null,
                onTap: canSerial && !_busy ? () => _fixSerial(c, l) : null,
                trailing: live ? markButtons(l) : null,
              ),
            if (lines.isEmpty) InvMutedRow('Không có ${Vocab.unit}'),
          ],
        ),
      if (c.qtyLines.isNotEmpty)
        OmniGroupSection(
          key: const ValueKey('kho-count-items'),
          title: 'Hàng mới · đếm số',
          trailingTitle: diffs.isEmpty
              ? null
              : Text(
                  'lệch ${diffs.length}',
                  style: OmniType.caption.copyWith(
                    color: OmniColors.dangerTextOf(context),
                  ),
                ),
          dividerIndent: 16,
          footer: _draft.isNotEmpty ? 'Lưu số đếm trước khi hoàn tất.' : null,
          children: [
            for (final q in c.qtyLines)
              () {
                final n = _draft[q.itemId] ?? q.counted;
                final d = n == null ? null : n - q.book;
                return OmniGroupRow(
                  key: ValueKey('kho-count-qty-${q.itemId}'),
                  title: q.name,
                  subtitle: [
                    'sổ ${InventoryFormat.number(q.book)}',
                    if (d case final x? when x != 0)
                      x < 0 ? 'thiếu ${-x}' : 'thừa $x',
                  ].join(' · '),
                  chevron: false,
                  trailing: !live
                      ? Text(
                          n == null ? 'Chưa đếm' : InventoryFormat.number(n),
                          style: OmniType.body.copyWith(color: muted),
                        )
                      : n == null
                      ? _MiniButton(
                          key: ValueKey('kho-count-start-${q.itemId}'),
                          label: 'Đếm',
                          semantics: 'Đếm ${q.name}',
                          onPressed: _busy
                              ? null
                              : () => setState(() => _draft[q.itemId] = q.book),
                        )
                      : InvStepper(
                          value: n,
                          min: 0,
                          max: 1000000,
                          onChanged: _busy
                              ? (_) {}
                              : (v) => setState(() => _draft[q.itemId] = v),
                        ),
                );
              }(),
          ],
        ),
    ];
  }

  List<Widget> _done(KhoCount c) {
    final seen = c.count(KhoCountMark.seen);
    final missing = [
      for (final l in c.lines)
        if (l.mark == KhoCountMark.missing) l,
    ];
    final pending = c.count(KhoCountMark.pending);
    final diffs = c.qtyDiffs;
    return [
      OmniTotalCard(
        key: const ValueKey('kho-count-hero'),
        label: 'Có',
        trailingLabel: InventoryFormat.dmy(c.doneDate ?? c.date),
        amount: '$seen / ${KhoUi.units(c.lines.length)}',
        stats: [
          OmniTotalStat(
            value: KhoUi.units(missing.length),
            label: 'Không thấy',
            warning: missing.isNotEmpty,
          ),
          OmniTotalStat(value: '${diffs.length} model', label: 'Hàng mới lệch'),
          OmniTotalStat(value: '$pending', label: 'Chưa kiểm'),
        ],
      ),
      if (missing.isNotEmpty)
        OmniBanner(
          key: const ValueKey('kho-count-missing-hint'),
          tone: OmniBannerTone.warning,
          message:
              '${KhoUi.units(missing.length)} không thấy vẫn còn trong tồn.',
        ),
      if (missing.isNotEmpty)
        OmniGroupSection(
          key: const ValueKey('kho-count-missing'),
          title: 'Không thấy',
          dividerIndent: 16,
          children: [
            for (final l in missing)
              OmniGroupRow(
                key: ValueKey('kho-count-line-${l.unitId}'),
                title: l.name.isEmpty ? '${Vocab.unitCap} đàn' : l.name,
                subtitle: [
                  l.serial.isEmpty ? 'không serial' : l.serial,
                  if ((l.lotText ?? '').isNotEmpty) l.lotText!,
                ].join(' · '),
                chevron: false,
                trailing: const OmniStatusLabel(
                  label: 'Không thấy',
                  tone: OmniTone.danger,
                ),
              ),
          ],
        ),
      if (c.qtyLines.isNotEmpty)
        OmniGroupSection(
          key: const ValueKey('kho-count-adjusted'),
          title: 'Hàng mới · đã chỉnh số',
          dividerIndent: 16,
          children: [
            for (final q in c.qtyLines)
              OmniMoneyRow(
                key: ValueKey('kho-count-qty-${q.itemId}'),
                title: q.name,
                amount: switch (q.diff) {
                  null => 'Không đếm',
                  0 => '0',
                  final d when d < 0 => '−${-d}',
                  final d => '+$d',
                },
                amountColor: (q.diff ?? 0) < 0
                    ? OmniColors.dangerTextOf(context)
                    : null,
                subtitle: Text(
                  q.counted == null
                      ? 'sổ ${InventoryFormat.number(q.book)}'
                      : 'sổ ${InventoryFormat.number(q.book)} · đếm được '
                            '${InventoryFormat.number(q.counted!)}',
                ),
              ),
          ],
        ),
      Text(
        'Hoàn tất chỉ chỉnh số hàng mới.',
        style: OmniType.caption.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    ];
  }
}

/// Sheet "Sửa serial theo thực tế" (artifact kho-count-serial; web
/// `SerialDialog`; `POST /kho/counts/{id}/serial`): Trên sổ đang ghi · Serial
/// thực tế (gõ, máy quét cầm tay, hoặc camera). Giống serial trên sổ → chặn
/// tại máy như web; 422 dưới ô. Trả phiếu mới.
class _SerialSheet extends ConsumerStatefulWidget {
  const _SerialSheet({required this.count, required this.line});

  final KhoCount count;
  final KhoCountLine line;

  @override
  ConsumerState<_SerialSheet> createState() => _SerialSheetState();
}

class _SerialSheetState extends ConsumerState<_SerialSheet> {
  final _serial = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _serial.addListener(() {
      if (mounted) setState(() => _error = null);
    });
  }

  @override
  void dispose() {
    _serial.dispose();
    super.dispose();
  }

  Future<void> _camera() async {
    final code = await showOmniBarcodeScanner(
      context,
      title: 'Quét serial thực tế',
      manualTitle: 'Nhập serial',
    );
    if (code != null && code.trim().isNotEmpty && mounted) {
      _serial.text = code.trim();
    }
  }

  Future<void> _submit() async {
    final s = _serial.text.trim();
    if (s.isEmpty || _busy) return;
    if (s == widget.line.serial) {
      setState(() => _error = 'Serial mới giống serial trên sổ.');
      return;
    }
    setState(() => _busy = true);
    try {
      final c = await ref
          .read(khoCountActionsProvider)
          .fixSerial(widget.count.id, widget.line.unitId, s);
      if (mounted) Navigator.of(context).pop(c);
    } on ValidationException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.firstFor('serial') ?? e.firstFor('unit_id') ?? e.message;
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = InvUi.error(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.line;
    return OmniSheetBody(
      header: OmniSheetHeader(
        title: 'Sửa serial theo thực tế',
        subtitle: 'Phiếu ${widget.count.code} · ${l.name}',
      ),
      footer: FilledButton(
        key: const ValueKey('kho-count-serial-save'),
        onPressed: _serial.text.trim().isEmpty || _busy ? null : _submit,
        child: Text(_busy ? 'Đang sửa…' : 'Sửa serial', maxLines: 1),
      ),
      children: [
        OmniGroupSection(
          dividerIndent: 14,
          footer:
              'Dòng ${Vocab.unit} ghi “sổ cũ ghi '
              '${l.serial.isEmpty ? 'không serial' : l.serial}”.',
          children: [
            OmniGroupRow(
              title: 'Trên sổ đang ghi',
              value: l.serial.isEmpty ? 'không serial' : l.serial,
              chevron: false,
            ),
            KhoTextField(
              label: 'Serial thực tế',
              controller: _serial,
              fieldKey: const ValueKey('kho-count-serial-input'),
              error: _error,
              maxLength: 100,
              required: true,
              enabled: !_busy,
              trailing: IconButton(
                key: const ValueKey('kho-count-serial-camera'),
                tooltip: 'Quét serial',
                onPressed: _busy ? null : _camera,
                icon: const Icon(
                  LucideIcons.scanBarcode,
                  size: OmniIconSize.sm,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Nút nhỏ viền trong dòng ("Có" / "Không thấy" / "Đếm") — vùng chạm 48.
class _MiniButton extends StatelessWidget {
  const _MiniButton({
    super.key,
    required this.label,
    required this.semantics,
    this.onPressed,
  });

  final String label;
  final String semantics;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Semantics(
    label: semantics,
    button: true,
    excludeSemantics: true,
    child: OutlinedButton(
      style: OutlinedButton.styleFrom(
        // Nút nhỏ 32 (artifact `.tbtn`), vùng chạm vẫn ≥ 48 (`padded`).
        minimumSize: const Size(44, 32),
        tapTargetSize: MaterialTapTargetSize.padded,
        visualDensity: VisualDensity.compact,
        padding: const EdgeInsets.symmetric(horizontal: 10),
      ),
      onPressed: onPressed,
      child: Text(label, maxLines: 1),
    ),
  );
}
