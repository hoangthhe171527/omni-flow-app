import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/nav/shell_bar_inset.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../application/inventory_providers.dart';
import '../application/kho_moi_providers.dart';
import '../domain/inventory_format.dart';
import '../domain/kho_moi_models.dart';
import '../routes.dart';
import 'widgets/inventory_ui.dart';
import 'widgets/kho_moi_ui.dart';
import 'widgets/money_keypad_sheet.dart';

/// Kiểm kê Kho mới — gốc tab (artifact `kho.html` › App, thanh tab Lô hàng ·
/// Tồn kho · Kiểm kê · Đã giao): phiếu `KK` đang kiểm trên cùng, phiếu đã
/// xong dưới; "Mở phiếu kiểm" (quyền `kho.adjust`). Chạm phiếu → màn kiểm.
class KhoCountsPage extends ConsumerStatefulWidget {
  const KhoCountsPage({super.key});

  @override
  ConsumerState<KhoCountsPage> createState() => _KhoCountsPageState();
}

class _KhoCountsPageState extends ConsumerState<KhoCountsPage> {
  bool _opening = false;

  void _push(String id) => GoRouter.maybeOf(
    context,
  )?.pushNamed(InventoryRoutes.khoCount, pathParameters: {'countId': id});

  Future<void> _open(KhoMeta meta, List<KhoCount> open) async {
    final busy = {for (final c in open) c.warehouseId};
    final free = [
      for (final w in meta.warehouses)
        if (!busy.contains(w.id)) w,
    ];
    String? warehouseId;
    if (meta.multiWarehouse && free.length > 1) {
      final r = await showInvOptions<String>(
        context: context,
        title: 'Kiểm kho nào',
        options: [for (final w in free) (w.id, w.name)],
      );
      if (r == null || !mounted) return;
      warehouseId = r.value;
    } else if (free.isNotEmpty) {
      warehouseId = free.first.id;
    }
    setState(() => _opening = true);
    try {
      final c = await ref
          .read(khoCountActionsProvider)
          .open(warehouseId: warehouseId);
      bumpInventory(ref);
      if (mounted) _push(c.id);
    } catch (e) {
      if (mounted) InvUi.toast(context, InvUi.error(e));
    } finally {
      if (mounted) setState(() => _opening = false);
    }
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
    // Mỗi kho một phiếu đang kiểm: hết kho trống thì không mở thêm.
    final canOpen =
        perms.adjust &&
        counts != null &&
        (meta.warehouses.isEmpty ||
            meta.warehouses.any(
              (w) => !open.any((c) => c.warehouseId == w.id),
            ));
    final dock = canOpen
        ? OmniBottomDock(
            key: const ValueKey('kho-counts-dock'),
            action: OmniTintedButtons(
              child: FilledButton(
                key: const ValueKey('kho-count-open'),
                onPressed: _opening ? null : () => _open(meta, open),
                child: const Text('Mở phiếu kiểm'),
              ),
            ),
          )
        : null;

    Widget row(KhoCount c) {
      final seen = c.count(KhoCountMark.seen);
      final missing = c.count(KhoCountMark.missing);
      return OmniMoneyRow(
        key: ValueKey('kho-count-${c.id}'),
        title: [c.code, ?meta.warehouseName(c.warehouseId)].join(' · '),
        subtitle: Text(
          c.counting
              ? 'Đã thấy $seen / ${c.lines.length} cây'
              : '${InventoryFormat.dmy(c.date)} · thấy $seen · không thấy $missing',
        ),
        status: c.counting
            ? const OmniStatusLabel(label: 'Đang kiểm', tone: OmniTone.info)
            : const OmniStatusLabel(label: 'Xong', tone: OmniTone.success),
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
          compact: true,
          icon: LucideIcons.clipboardCheck,
          title: 'Chưa có phiếu kiểm kê',
        ),
      ],
      _ => [
        if (open.isNotEmpty)
          OmniGroupSection(
            title: 'Đang kiểm',
            dividerIndent: 16,
            children: [for (final c in open) row(c)],
          ),
        if (done.isNotEmpty)
          OmniGroupSection(
            title: 'Đã xong',
            dividerIndent: 16,
            children: [for (final c in done) row(c)],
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
              for (var i = 0; i < body.length; i++) ...[
                if (i > 0) const SizedBox(height: OmniGroupSection.gap),
                body[i],
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Màn kiểm một phiếu (artifact `kho.html` › App › Kiểm kê): gõ hoặc quét
/// serial (máy quét cầm tay gõ như bàn phím, Enter là gửi); không quét được
/// thì nút "Thấy". Khối Đã thấy / theo sổ + vạch tiến độ; phân đoạn Chưa kiểm ·
/// Đã thấy · Không thấy; hàng mới đếm số, thiếu hiện đỏ. "Hoàn tất kiểm kê":
/// cây chưa kiểm thành Không thấy, chờ duyệt trên web.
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
  int _field = 0;
  bool _busy = false;

  KhoCountActions get _api => ref.read(khoCountActionsProvider);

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
        KhoScanResult.found => 'Đã thấy ${r.name ?? ''} · $serial',
        KhoScanResult.notInList =>
          where == null
              ? 'Serial $serial không thuộc phiếu'
              : 'Serial $serial không thuộc phiếu (đang ở $where)',
        KhoScanResult.unknown => 'Không có cây mang serial $serial',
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

  Future<void> _mark(KhoCountLine l, KhoCountMark m) =>
      _run(() => _api.mark(widget.countId, l.unitId, m));

  Future<void> _countQty(KhoCountQty q) async {
    final v = await showMoneyKeypad(
      context: context,
      title: q.name,
      subtitle: 'Sổ ${InventoryFormat.number(q.book)}',
      initial: q.counted,
      unit: 'chiếc',
    );
    if (v == null || !mounted) return;
    await _run(() => _api.setCounted(widget.countId, q.itemId, v));
  }

  Future<void> _complete(KhoCount c) async {
    final pending = c.count(KhoCountMark.pending);
    final ok = await showOmniConfirm(
      context: context,
      title: 'Hoàn tất kiểm kê',
      message: pending == 0
          ? 'Thấy đủ ${c.lines.length} cây.'
          : '$pending cây chưa kiểm sẽ ghi Không thấy, chờ duyệt trên web.',
      confirmLabel: 'Hoàn tất',
    );
    if (!ok || !mounted) return;
    await _run(() => _api.complete(widget.countId), 'Đã hoàn tất kiểm kê.');
  }

  @override
  Widget build(BuildContext context) {
    final res = ref.watch(khoCountProvider(widget.countId));
    final meta = ref.watch(khoMetaProvider).valueOrNull ?? const KhoMeta();
    final perms = ref.watch(khoMoiPermsProvider);
    final c = _doc ?? res.valueOrNull;
    final live = c != null && c.counting && perms.adjust;

    final dock = live
        ? OmniBottomDock(
            key: const ValueKey('kho-count-dock'),
            action: OmniTintedButtons(
              child: FilledButton(
                key: const ValueKey('kho-count-complete'),
                onPressed: _busy ? null : () => _complete(c),
                child: const Text('Hoàn tất kiểm kê'),
              ),
            ),
          )
        : null;

    final List<Widget> body = switch (res) {
      AsyncValue(:final error?) when c == null => [
        OmniErrorView(
          error: error,
          onRetry: () => ref.invalidate(khoCountProvider(widget.countId)),
        ),
      ],
      _ when c == null => [const InvSkeleton(count: 4, height: 64)],
      _ => _content(c, live),
    };

    return Scaffold(
      appBar: OmniAppBar(
        title: 'Kiểm kê',
        subtitle: c == null
            ? null
            : [c.code, ?meta.warehouseName(c.warehouseId)].join(' · '),
        fallbackBack: () =>
            GoRouter.maybeOf(context)?.goNamed(InventoryRoutes.khoCounts),
        bottom: live
            ? OmniSearchBottom(
                key: ValueKey('kho-count-scan-$_field'),
                fieldKey: const ValueKey('kho-count-scan'),
                hint: 'Gõ hoặc quét serial',
                // Gửi khi Enter (máy quét cầm tay gõ serial rồi Enter).
                debounce: const Duration(days: 1),
                onChanged: (_) {},
                onSubmitted: (v) => _scan(v, meta),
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

  List<Widget> _content(KhoCount c, bool live) {
    final seen = c.count(KhoCountMark.seen);
    final pending = c.count(KhoCountMark.pending);
    final missing = c.count(KhoCountMark.missing);
    final total = c.lines.length;
    final lines = [
      for (final l in c.lines)
        if (l.mark == _seg) l,
    ];
    const segs = [
      (KhoCountMark.pending, 'Chưa kiểm'),
      (KhoCountMark.seen, 'Đã thấy'),
      (KhoCountMark.missing, 'Không thấy'),
    ];

    return [
      OmniTotalCard(
        key: const ValueKey('kho-count-hero'),
        label: 'Đã thấy',
        trailingLabel: 'theo sổ ${KhoUi.units(total)}',
        amount: KhoUi.units(seen),
        stats: [
          OmniTotalStat(value: KhoUi.units(pending), label: 'Chưa kiểm'),
          OmniTotalStat(
            value: KhoUi.units(missing),
            label: 'Không thấy',
            warning: missing > 0,
          ),
        ],
        child: total == 0 ? null : _Bar(value: seen / total),
      ),
      OmniPillFilter(
        key: const ValueKey('kho-count-tabs'),
        padding: EdgeInsets.zero,
        items: [
          OmniPillFilterItem(segs[0].$2, tally: pending),
          OmniPillFilterItem(segs[1].$2, tally: seen),
          OmniPillFilterItem(segs[2].$2, count: missing),
        ],
        index: segs.indexWhere((s) => s.$1 == _seg),
        onChanged: (i) => setState(() => _seg = segs[i].$1),
      ),
      if (lines.isEmpty)
        const OmniGroupSection(
          dividerIndent: 16,
          children: [OmniGroupRow(title: 'Không có cây', chevron: false)],
        )
      else
        OmniGroupSection(
          dividerIndent: 16,
          children: [
            for (final l in lines)
              OmniGroupRow(
                key: ValueKey('kho-count-line-${l.unitId}'),
                title: l.name.isEmpty ? 'Cây đàn' : l.name,
                subtitle: l.serial.isEmpty ? 'Chưa có serial' : l.serial,
                chevron: false,
                trailing: live
                    ? _MiniButton(
                        key: ValueKey('kho-count-mark-${l.unitId}'),
                        label: l.mark == KhoCountMark.seen ? 'Bỏ' : 'Thấy',
                        semantics: l.mark == KhoCountMark.seen
                            ? 'Bỏ đánh dấu thấy ${l.name}'
                            : 'Đánh dấu thấy ${l.name}',
                        onPressed: _busy
                            ? null
                            : () => _mark(
                                l,
                                l.mark == KhoCountMark.seen
                                    ? KhoCountMark.pending
                                    : KhoCountMark.seen,
                              ),
                      )
                    : null,
              ),
          ],
        ),
      if (c.qtyLines.isNotEmpty)
        OmniGroupSection(
          title: 'Hàng mới · đếm số',
          dividerIndent: 16,
          children: [
            for (final q in c.qtyLines)
              OmniMoneyRow(
                key: ValueKey('kho-count-qty-${q.itemId}'),
                title: q.name,
                amount: q.counted == null ? null : KhoUi.pieces(q.counted!),
                status: q.counted == null && live
                    ? Text(
                        'Đếm',
                        style: OmniType.listTitle.copyWith(
                          color: Theme.of(context).colorScheme.primary,
                        ),
                      )
                    : null,
                subtitle: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(text: 'Sổ ${KhoUi.pieces(q.book)}'),
                      if (q.diff case final d? when d != 0)
                        TextSpan(
                          text: d < 0 ? ' · thiếu ${-d}' : ' · thừa $d',
                          style: TextStyle(
                            color: d < 0
                                ? OmniColors.dangerTextOf(context)
                                : null,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                    ],
                  ),
                ),
                onTap: live && !_busy ? () => _countQty(q) : null,
              ),
          ],
        ),
    ];
  }
}

/// Vạch tiến độ mảnh dưới số Đã thấy.
class _Bar extends StatelessWidget {
  const _Bar({required this.value});
  final double value;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(3),
        child: LinearProgressIndicator(
          value: value.clamp(0, 1),
          minHeight: 6,
          color: OmniColors.successMarkOf(context),
          backgroundColor: scheme.outlineVariant,
        ),
      ),
    );
  }
}

/// Nút nhỏ viền trong dòng ("Thấy" / "Bỏ") — vùng chạm 44.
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
        // Nút nhỏ 32 (artifact `.mini`), vùng chạm vẫn ≥ 48 (`padded`).
        minimumSize: const Size(56, 32),
        tapTargetSize: MaterialTapTargetSize.padded,
        visualDensity: VisualDensity.compact,
        padding: const EdgeInsets.symmetric(horizontal: 12),
      ),
      onPressed: onPressed,
      child: Text(label),
    ),
  );
}
