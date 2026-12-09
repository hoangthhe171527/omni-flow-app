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
import '../application/kho_providers.dart';
import '../domain/inventory_format.dart';
import '../domain/kho_models.dart';
import '../routes.dart';
import 'kho_adjust_new_page.dart';
import 'widgets/inventory_ui.dart';
import 'widgets/kho_catalog_ui.dart';
import 'widgets/kho_ui.dart';

part 'kho_count_actions.dart';
part 'kho_count_page.dart';
part 'kho_count_sheets.dart';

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
    final perms = ref.watch(khoPermsProvider);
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
