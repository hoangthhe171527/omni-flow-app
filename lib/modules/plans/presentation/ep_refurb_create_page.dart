import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/domain/industry_vocabulary.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../tasks/application/tasks_providers.dart';
import '../application/ep_refurb_providers.dart';
import '../domain/ep_refurb.dart';
import 'widgets/ep_sheets.dart';

/// "Tạo việc đàn điện" (artifact viec-dien-tao, duyệt 07/12/2026; web
/// `ep-create-dialog.tsx`): nguồn Từ đơn hàng / Từ tồn kho · tìm hãng, model,
/// serial hoặc QUÉT serial · yêu cầu mặc định khi tích chọn · cây gom theo
/// đơn ("Chọn cả đơn"), yêu cầu từng cây chạm để đổi · cây đã có việc mờ,
/// ghi "đã có việc" · Hạn (tuỳ chọn) · "Tạo việc cho n cây". Chỉ quản lý
/// (`tasks.projects.manage.all`, `EpRefurbWork::assertManager`).
class EpRefurbCreatePage extends ConsumerStatefulWidget {
  const EpRefurbCreatePage({super.key});

  @override
  ConsumerState<EpRefurbCreatePage> createState() => _EpRefurbCreatePageState();
}

class _EpRefurbCreatePageState extends ConsumerState<EpRefurbCreatePage> {
  bool _fromStock = false;
  String _q = '';
  EpRequest _def = EpRequest.dung;
  DateTime? _due;
  final _sel = <String, EpRequest>{};
  bool _busy = false;

  /// Đổi khi quét: dựng lại ô tìm với chữ vừa quét (gõ tay thì giữ ô).
  int _scanGen = 0;

  void _toggle(EpCandidate u) => setState(() {
    if (_sel.remove(u.id) == null) _sel[u.id] = u.request ?? _def;
  });

  Future<void> _scan(List<EpCandidate> all) async {
    final code = await showOmniBarcodeScanner(
      context,
      title: 'Quét serial ${Vocab.unit}',
      manualTitle: 'Nhập serial',
      manualHint: 'Serial ${Vocab.unit} đàn',
    );
    if (code == null || code.trim().isEmpty || !mounted) return;
    final s = code.trim();
    // Khớp đúng một cây còn chọn được thì tích luôn.
    final hit = all
        .where((u) => (u.serial ?? '').toLowerCase() == s.toLowerCase())
        .toList();
    setState(() {
      _q = s;
      _scanGen++;
      _fromStock = true;
      if (hit.length == 1 && !hit.first.locked) {
        _sel[hit.first.id] = hit.first.request ?? _def;
      }
    });
  }

  Future<void> _pickRequest(EpCandidate u) async {
    final picked = await showEpRequestSheet(
      context,
      count: 1,
      current: _sel[u.id],
    );
    if (picked != null && mounted) setState(() => _sel[u.id] = picked);
  }

  Future<void> _pickDue() async {
    final now = DateTime.now();
    final picked = await pickOmniDate(
      context: context,
      initialDate: _due ?? now,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 2),
      helpText: 'Hạn (tuỳ chọn)',
    );
    if (picked != null && mounted) setState(() => _due = picked);
  }

  Future<void> _submit() async {
    if (_busy || _sel.isEmpty) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final d = _due;
    try {
      final res = await ref
          .read(epRefurbActionsProvider)
          .create(
            Map.of(_sel),
            _def,
            dueDate: d == null
                ? null
                : '${d.year.toString().padLeft(4, '0')}-'
                      '${d.month.toString().padLeft(2, '0')}-'
                      '${d.day.toString().padLeft(2, '0')}',
          );
      showOmniToast(
        null,
        [
          'Đã tạo việc cho ${res.created} ${Vocab.unit}.',
          if (res.extra.isNotEmpty) res.extra,
        ].join(' '),
        messenger: messenger,
      );
      if (mounted) context.pop();
    } on Object catch (e) {
      showOmniToast(null, epFailText(e), messenger: messenger);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final manager = ref.watch(taskAccessProvider).isAssigner;
    if (!manager) {
      return const Scaffold(
        appBar: OmniAppBar(
          title: 'Tạo việc đàn điện',
          showAccount: false,
          close: true,
        ),
        body: OmniEmptyState(
          icon: LucideIcons.lock,
          title: 'Chỉ admin hoặc quản lý mới làm được việc này.',
        ),
      );
    }
    final cands = ref.watch(epCandidatesProvider(_q));
    // Cây đang có việc chưa xong trên bảng: khoá như web (`busyUnitIds`), kèm
    // tình trạng việc đang mở ("Đang Chờ duyệt").
    final openByUnit = {
      for (final r
          in ref.watch(epListProvider(false)).valueOrNull?.rows ??
              const <EpRow>[])
        if (!r.done && r.unitId != null) r.unitId!: r,
    };
    final all = cands.valueOrNull ?? const <EpCandidate>[];
    final n = _sel.length;

    final body = ListView(
      padding: EdgeInsets.fromLTRB(
        OmniSpacing.lg,
        OmniSpacing.sm,
        OmniSpacing.lg,
        OmniDockLayer.listBottom(context),
      ),
      children: [
        OmniSegmented(
          key: const ValueKey('ep-create-source'),
          labels: const ['Từ đơn hàng', 'Từ tồn kho'],
          index: _fromStock ? 1 : 0,
          onChanged: (i) => setState(() => _fromStock = i == 1),
        ),
        const SizedBox(height: OmniSpacing.md),
        OmniSearchField(
          key: ValueKey('ep-create-search-$_scanGen'),
          hint: 'Tìm hãng, model, serial',
          initialValue: _q,
          onChanged: (v) => setState(() => _q = v.trim()),
          trailing: IconButton(
            key: const ValueKey('ep-create-scan'),
            tooltip: 'Quét serial',
            onPressed: () => _scan(all),
            icon: const Icon(LucideIcons.scanLine),
          ),
        ),
        const Padding(
          padding: EdgeInsets.only(top: OmniSpacing.lg),
          child: OmniGroupHeader(title: 'Yêu cầu mặc định khi tích chọn'),
        ),
        OmniChoiceTiles(
          key: const ValueKey('ep-create-default'),
          columns: 3,
          tiles: [
            for (final r in EpRequest.values)
              OmniChoiceTile(r.short, key: ValueKey('ep-def-${r.name}')),
          ],
          selected: EpRequest.values.indexOf(_def),
          onSelected: (i) => setState(() => _def = EpRequest.values[i]),
        ),
        ...switch (cands) {
          AsyncError(:final error) => [
            const SizedBox(height: OmniSpacing.lg),
            OmniErrorView(
              error: error,
              onRetry: () => ref.invalidate(epCandidatesProvider(_q)),
            ),
          ],
          AsyncData() => _list(all, openByUnit),
          _ => [
            const SizedBox(height: OmniSpacing.lg),
            const OmniSkeletonList(inline: true, count: 4, height: 56),
          ],
        },
        const SizedBox(height: OmniSpacing.md),
        OmniGroupSection(
          children: [
            OmniGroupRow(
              key: const ValueKey('ep-create-due'),
              icon: LucideIcons.calendar,
              title: 'Hạn (tuỳ chọn)',
              value: _due == null
                  ? 'Chưa đặt'
                  : '${_due!.day.toString().padLeft(2, '0')}/'
                        '${_due!.month.toString().padLeft(2, '0')}/${_due!.year}',
              onTap: _pickDue,
            ),
          ],
        ),
      ],
    );

    return Scaffold(
      appBar: const OmniAppBar(
        title: 'Tạo việc đàn điện',
        showAccount: false,
        close: true,
      ),
      body: OmniDockLayer(
        body: body,
        dock: OmniBottomDock(
          key: const ValueKey('ep-create-dock'),
          action: FilledButton(
            key: const ValueKey('ep-create-submit'),
            onPressed: _busy || n == 0 ? null : _submit,
            child: Text(
              n == 0 ? 'Tạo việc' : 'Tạo việc cho $n ${Vocab.unit}',
              maxLines: 1,
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _list(List<EpCandidate> all, Map<String, EpRow> openByUnit) {
    bool locked(EpCandidate u) => u.locked || openByUnit.containsKey(u.id);
    String? lockText(EpCandidate u) =>
        u.lockText ?? (openByUnit.containsKey(u.id) ? 'đã có việc' : null);

    Widget row(EpCandidate u, {required String subtitle}) {
      final lock = locked(u);
      final on = _sel.containsKey(u.id);
      final open = openByUnit[u.id];
      final name = [u.name, ?u.serial].join(' · ');
      return Opacity(
        opacity: lock ? .55 : 1,
        child: OmniGroupRow(
          key: ValueKey('ep-cand-${u.id}'),
          leading: OmniCheckMark(checked: on, enabled: !lock),
          title: name,
          subtitle: lock && open != null
              ? 'Đang ${open.done ? 'Sẵn sàng' : open.mark.label}'
              : subtitle,
          chevron: false,
          trailing: lock
              ? Text(
                  lockText(u) ?? '',
                  style: OmniType.caption.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                )
              : on
              ? InkWell(
                  key: ValueKey('ep-cand-req-${u.id}'),
                  onTap: () => _pickRequest(u),
                  borderRadius: OmniRadius.smAll,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 44),
                    child: Center(
                      widthFactor: 1,
                      child: Text(
                        _sel[u.id]!.short,
                        style: OmniType.bodyStrong.copyWith(
                          color: Theme.of(context).colorScheme.primary,
                        ),
                      ),
                    ),
                  ),
                )
              : null,
          onTap: lock ? null : () => _toggle(u),
        ),
      );
    }

    String dm(String? ymd) => ymd == null || ymd.length < 10
        ? ''
        : '${ymd.substring(8, 10)}/${ymd.substring(5, 7)}';

    if (!_fromStock) {
      final orders = epGroupByOrder(all);
      if (orders.isEmpty) {
        return [
          const SizedBox(height: OmniSpacing.lg),
          OmniEmptyState(
            compact: true,
            icon: LucideIcons.receiptText,
            title: 'Không có đơn nào còn ${Vocab.unit} chưa tạo việc.',
          ),
        ];
      }
      return [
        for (final o in orders) ...[
          const SizedBox(height: OmniSpacing.lg),
          OmniGroupHeader(
            title: [
              o.code ?? 'Đơn chưa có mã',
              if (o.customer != null) shortCustomerName(o.customer),
            ].join(' · '),
            trailing: Builder(
              builder: (_) {
                final free = o.units.where((u) => !locked(u)).toList();
                final allOn =
                    free.isNotEmpty &&
                    free.every((u) => _sel.containsKey(u.id));
                return OmniSheetTextAction(
                  key: ValueKey('ep-order-all-${o.orderId}'),
                  label: allOn ? 'Bỏ chọn đơn' : 'Chọn cả đơn',
                  onPressed: free.isEmpty
                      ? null
                      : () => setState(() {
                          for (final u in free) {
                            if (allOn) {
                              _sel.remove(u.id);
                            } else {
                              _sel[u.id] = u.request ?? _def;
                            }
                          }
                        }),
                );
              },
            ),
          ),
          OmniGroupSection(
            dividerIndent: 50,
            children: [
              for (final u in o.units)
                row(
                  u,
                  subtitle: u.deliverOn == null
                      ? (u.request?.short ?? 'Theo yêu cầu mặc định')
                      : 'Hẹn khách ${dm(u.deliverOn)}',
                ),
            ],
          ),
        ],
      ];
    }
    if (all.isEmpty) {
      return [
        const SizedBox(height: OmniSpacing.lg),
        OmniEmptyState(
          compact: true,
          icon: LucideIcons.package,
          title: 'Không có ${Vocab.unit} nào trong kho khớp.',
        ),
      ];
    }
    return [
      const SizedBox(height: OmniSpacing.md),
      OmniGroupSection(
        dividerIndent: 50,
        children: [
          for (final u in all)
            row(
              u,
              subtitle: [
                ?u.lotCode,
                if (u.customerName != null || u.orderCode != null)
                  [
                    u.customerName == null
                        ? 'Đã bán'
                        : 'khách ${u.customerName}',
                    ?u.orderCode,
                  ].join(' · ')
                else
                  'Hàng chưa bán',
              ].join(' · '),
            ),
        ],
      ),
    ];
  }
}
