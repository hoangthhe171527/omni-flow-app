import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../inventory/inventory.dart' show showMoneyKeypad;
import '../application/nk_actions.dart';
import '../application/nk_providers.dart';
import '../domain/nk_format.dart';
import '../domain/nk_models.dart';
import '../domain/nk_pay.dart';
import '../routes.dart';
import 'pay_line_page.dart';
import 'widgets/nk_fields.dart';
import 'widgets/nk_nav.dart';

/// Thanh toán lô (artifact nk-pay · nk-pay-add · nk-pay-states, duyệt
/// 07/12/2026; web `lot-pay-page.tsx` + `pay-grid.ts`): Cần thanh toán là số
/// chính; ô "Giá trên invoice (¥)"; dòng mẫu `PAY_ROWS` + dòng theo điều kiện
/// giao; Tiền hàng NCC (¥) và Chi phí (₫) với nhãn Đã trả / Dự kiến; tổng chân
/// "Đã trả X · dự kiến Y"; "Chưa nhập" cho dòng mẫu chưa có số. Chạm khoản mở
/// màn Sửa khoản (màn đẩy); khoản khoá (bảng kê, trừ cược, chia nhiều lô) chỉ
/// báo nơi sửa; khoản đã trả trong tháng khoá sổ chỉ xem.
///
/// Bản Chính (artifact app "Khoản thanh toán", duyệt 14/12/2026): tên màn
/// "Khoản thanh toán", tỉ lệ tạm ở dòng phụ; số phụ Tiền hàng · Tổng chi phí;
/// băng "Còn X tiền hàng chưa trả" khi còn nợ NCC; hai nhóm "Tiền hàng trả NCC"
/// và "Chi phí lô"; dòng mẫu chưa nhập nằm ngay trong nhóm của nó, nhãn "Chưa
/// có" (web `pay.status.none`).
class NkPayPage extends ConsumerStatefulWidget {
  const NkPayPage({super.key, required this.lotId});

  final String lotId;

  @override
  ConsumerState<NkPayPage> createState() => _NkPayPageState();
}

class _NkPayPageState extends ConsumerState<NkPayPage> {
  NkLot? _local;
  NkLot? _localFor;
  bool _busy = false;

  Future<void> _write(Future<NkLot> Function(NkActions a) run) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final next = await run(ref.read(nkActionsProvider));
      if (!mounted) return;
      setState(() {
        _localFor = ref.read(nkLotProvider(widget.lotId)).valueOrNull;
        _local = next;
      });
    } on Object catch (e) {
      if (!mounted) return;
      final errs = nkFieldErrors(e);
      final field = errs['invoice_fx'];
      showOmniToast(context, field ?? nkErrorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _line(NkLot lot, {String? cid, NkCostPreset? preset}) => nkPushSub<void>(
    context,
    'cost/${cid ?? ImportRoutes.newCost}',
    query: preset?.toQuery() ?? const {},
  );

  Future<void> _add(NkLot lot, List<NkPayRow> rows) async {
    final outName = nextOutsideName(rows);
    final kind = await showOmniSheet<String>(
      context: context,
      builder: (sheet) => OmniSheetBody(
        header: OmniSheetHeader(
          title: 'Thêm khoản',
          subtitle: 'Lô ${lot.code}',
        ),
        children: [
          OmniGroupSection(
            children: [
              OmniGroupRow(
                key: const ValueKey('nk-pay-add-out'),
                icon: LucideIcons.japaneseYen,
                title: 'Thanh toán ngoài',
                subtitle: '$outName · ${NkFormat.fxSymbol(lot.fxCurrency)}',
                onTap: () => Navigator.of(sheet).pop('out'),
              ),
              OmniGroupRow(
                key: const ValueKey('nk-pay-add-other'),
                icon: LucideIcons.receipt,
                title: 'Khoản khác',
                subtitle: 'Chi phí của lô · ₫',
                onTap: () => Navigator.of(sheet).pop('other'),
              ),
              OmniGroupRow(
                key: const ValueKey('nk-pay-add-ref'),
                icon: LucideIcons.undo2,
                title: 'Giảm giá, hoàn tiền',
                subtitle:
                    'NCC giảm giá (${NkFormat.fxSymbol(lot.fxCurrency)}) hoặc '
                    'hoàn tiền (₫)',
                onTap: () => Navigator.of(sheet).pop('ref'),
              ),
            ],
          ),
        ],
      ),
    );
    if (kind == null || !mounted) return;
    _line(
      lot,
      preset: switch (kind) {
        'out' => NkCostPreset(name: outName, yen: true, cat: 'goods'),
        'ref' => const NkCostPreset(
          name: 'Nhà cung cấp giảm giá, hoàn tiền',
          yen: true,
          refund: true,
        ),
        _ => const NkCostPreset(),
      },
    );
  }

  Future<void> _editInvoice(NkLot lot) async {
    final v = await showMoneyKeypad(
      context: context,
      title: 'Giá trên invoice (${NkFormat.fxSymbol(lot.fxCurrency)})',
      subtitle: 'Phần tiền hàng ghi trên invoice',
      initial: lot.invoiceYen,
      unit: NkFormat.fxUnit(lot.fxCurrency),
      decimals: lot.fxExponent,
    );
    if (v == null || !mounted) return;
    final next = v == 0 ? null : v;
    if (next == lot.invoiceYen) return;
    await _write(
      (a) => a.saveCostGrid(
        lot.id,
        cids: [for (final c in lot.costs) c.cid],
        setInvoice: true,
        invoiceYen: next,
      ),
    );
  }

  Future<void> _tap(NkLot lot, NkPayRow r, String? locked) async {
    final c = r.cost;
    if (c == null) {
      _line(
        lot,
        preset: NkCostPreset(name: r.name, yen: r.yen, cat: r.cat),
      );
      return;
    }
    if (c.lock case final lock?) {
      showOmniToast(context, lock.hint);
      return;
    }
    if (c.lockedBy(locked)) {
      await showNkNotice(
        context,
        title: 'Tháng ${nkMonthOf(locked!)} đã khoá sổ.',
        message:
            'Khoản đã trả trong tháng này chỉ xem. Muốn sửa, nhờ kế toán mở '
            'khoá tháng ở Tài chính.',
      );
      return;
    }
    _line(lot, cid: c.cid);
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(nkLotProvider(widget.lotId));
    final fresh = async.valueOrNull;
    if (_local != null && fresh != null && !identical(fresh, _localFor)) {
      _local = null;
    }
    final lot = _local ?? fresh;
    if (lot == null) {
      return Scaffold(
        appBar: const OmniAppBar(title: 'Khoản thanh toán'),
        body: OmniAsyncView<NkLot>(
          value: async,
          onRetry: () => ref.invalidate(nkLotProvider(widget.lotId)),
          loading: const OmniSkeletonList(count: 6, height: 60),
          data: (_) => const SizedBox.shrink(),
        ),
      );
    }
    final perms = ref.watch(nkPermsProvider);
    final tpl = ref.watch(nkPayTemplateProvider).valueOrNull;
    final rows = buildPayRows(lot, tpl);
    final edit = perms.payEdit && !_busy;
    return Scaffold(
      appBar: OmniAppBar(
        title: 'Khoản thanh toán',
        subtitle: [
          'Lô ${lot.code}',
          if (lot.rate case final r?) 'tỉ lệ tạm ${NkFormat.rate(r)}',
        ].join(' · '),
      ),
      body: !lot.hasMoney
          ? const OmniEmptyState(
              icon: LucideIcons.lock,
              title: 'Cần quyền xem giá vốn để xem số tiền.',
            )
          : OmniDockLayer(
              // Header sạch (duyệt 09/12/2026): Thêm khoản ở đáy.
              dock: !perms.payEdit
                  ? null
                  : OmniBottomDock(
                      action: FilledButton(
                        key: const ValueKey('nk-pay-add'),
                        onPressed: edit ? () => _add(lot, rows) : null,
                        child: const Text('Thêm khoản', maxLines: 1),
                      ),
                    ),
              body: RefreshIndicator.adaptive(
                onRefresh: () =>
                    ref.refresh(nkLotProvider(widget.lotId).future),
                child: _body(context, lot, rows, edit, perms),
              ),
            ),
    );
  }

  Widget _body(
    BuildContext context,
    NkLot lot,
    List<NkPayRow> rows,
    bool edit,
    NkPerms perms,
  ) {
    final locked = ref.watch(nkLockedThroughProvider);
    final fx = ref.watch(nkFxRateProvider(lot.fxCurrency)).valueOrNull;
    final estRate = fx ?? lastYenPayRate(lot.costs);
    final goods = [
      for (final r in rows)
        if (r.yenRow) r,
    ];
    final fees = [
      for (final r in rows)
        if (!r.yenRow) r,
    ];
    final tot = NkPayTotals.of(rows);
    int sum(Iterable<NkPayRow> rs, int Function(NkCost) of) =>
        rs.fold(0, (s, r) {
          final c = r.cost;
          if (c == null) return s;
          return s + (c.refund ? -of(c) : of(c));
        });
    final lockedMonth =
        locked != null && lot.costs.any((c) => c.lockedBy(locked));
    final scheme = Theme.of(context).colorScheme;

    Widget costRow(NkPayRow r) => !r.filled
        ? _BlankRow(
            key: ValueKey('nk-blank-${r.name}'),
            row: r,
            onTap: edit && r.cat != 'duty' && r.cat != 'vat'
                ? () => _tap(lot, r, locked)
                : null,
          )
        : _CostRow(
            key: ValueKey('nk-cost-${r.cost!.cid}'),
            row: r,
            locked: locked,
            estRate: estRate,
            currency: lot.fxCurrency,
            onTap: edit || r.cost!.lock != null || r.cost!.lockedBy(locked)
                ? () => _tap(lot, r, locked)
                : null,
          );

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(
        16,
        4,
        16,
        perms.payEdit
            ? OmniDockLayer.listBottom(context)
            : OmniFabLayer.listBottom(context, hasFab: false),
      ),
      children: [
        _hero(lot, tot),
        if (perms.payGrid) ...[
          const SizedBox(height: OmniGroupSection.gap),
          OmniGroupSection(
            children: [
              OmniGroupRow(
                key: const ValueKey('nk-pay-invoice'),
                title:
                    'Giá trên invoice (${NkFormat.fxSymbol(lot.fxCurrency)})',
                value: lot.invoiceYen == null
                    ? (edit ? null : 'Chưa có')
                    : NkFormat.fx(lot.invoiceYen!, lot.fxCurrency),
                trailing: lot.invoiceYen == null && edit
                    ? const NkAddText()
                    : null,
                onTap: edit ? () => _editInvoice(lot) : null,
              ),
            ],
          ),
        ],
        if ((lot.dueYen ?? 0) > 0) ...[
          const SizedBox(height: OmniGroupSection.gap),
          OmniBanner(
            key: const ValueKey('nk-pay-due-warn'),
            tone: OmniBannerTone.warning,
            message:
                'Còn ${NkFormat.fx(lot.dueYen!, lot.fxCurrency)} tiền hàng chưa '
                'trả, nên tỉ lệ giá vốn chưa đúng.',
          ),
        ],
        if (lockedMonth) ...[
          const SizedBox(height: OmniGroupSection.gap),
          OmniBanner(
            key: const ValueKey('nk-pay-locked'),
            tone: OmniBannerTone.warning,
            icon: LucideIcons.lock,
            title: 'Tháng ${nkMonthOf(locked)} đã khoá sổ.',
            message:
                'Khoản đã trả trong tháng này chỉ xem. Các khoản khác vẫn sửa '
                'được. Muốn sửa khoản đã khoá, nhờ kế toán mở khoá tháng ở Tài '
                'chính.',
          ),
        ],
        const SizedBox(height: OmniGroupSection.gap),
        OmniGroupSection(
          key: const ValueKey('nk-pay-goods'),
          title: 'Tiền hàng trả NCC',
          trailingTitle: _Sum(
            NkFormat.fx(sum(goods, (c) => c.jpy), lot.fxCurrency),
          ),
          children: [
            for (final r in goods) costRow(r),
            if (goods.isEmpty)
              const OmniGroupRow(title: 'Chưa có khoản', chevron: false),
          ],
        ),
        const SizedBox(height: OmniGroupSection.gap),
        OmniGroupSection(
          key: const ValueKey('nk-pay-fees'),
          title: 'Chi phí lô',
          trailingTitle: _Sum(NkFormat.vnd(sum(fees, (c) => c.vnd))),
          children: [
            for (final r in fees) costRow(r),
            if (fees.isEmpty)
              const OmniGroupRow(title: 'Chưa có khoản', chevron: false),
          ],
        ),
        Padding(
          key: const ValueKey('nk-pay-total'),
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
          child: Text(
            tot.count == 0
                ? 'Chưa có khoản nào'
                : 'Đã trả ${NkFormat.vnd(tot.paidVnd)} · dự kiến '
                      '${NkFormat.vnd(tot.openVnd)}',
            style: OmniType.caption.copyWith(
              color: scheme.onSurfaceVariant,
              fontWeight: FontWeight.w600,
              fontFeatures: OmniType.tabular,
            ),
          ),
        ),
      ],
    );
  }

  /// Cần thanh toán (web `pay.sum.need`): còn nợ NCC là số chính; dòng nhỏ:
  /// đợt tiền hàng sắp tới hạn; số phụ Tiền hàng · Tổng chi phí (Bản Chính).
  Widget _hero(NkLot l, NkPayTotals tot) {
    final due = l.dueYen!;
    final next = [
      for (final c in l.costs)
        if (!c.paid && c.yen && c.dueDate != null) c,
    ]..sort((a, b) => a.dueDate!.compareTo(b.dueDate!));
    final lan = next.isEmpty
        ? null
        : RegExp(r'lần\s*(\d+)').firstMatch(next.first.name)?.group(1);
    final trailing = next.isNotEmpty
        ? [
            if (lan != null) 'Lần $lan',
            'hạn ${NkFormat.dayMonth(next.first.dueDate!)}',
          ].join(' · ')
        : l.costOpen > 0
        ? '${l.costOpen} khoản dự kiến'
        : null;
    return OmniTotalCard(
      key: const ValueKey('nk-pay-hero'),
      label: 'Cần thanh toán',
      trailingLabel: trailing,
      amount: due > 0
          ? NkFormat.fx(due, l.fxCurrency)
          : due < 0
          ? 'Trả trước ${NkFormat.fx(-due, l.fxCurrency)}'
          : 'Đã trả đủ',
      stats: [
        if (l.goodsYen case final g?)
          OmniTotalStat(
            value: NkFormat.fx(g, l.fxCurrency),
            label: 'Tiền hàng',
          ),
        if (tot.count > 0)
          OmniTotalStat(value: NkFormat.vnd(tot.vnd), label: 'Tổng chi phí'),
      ],
    );
  }
}

class _Sum extends StatelessWidget {
  const _Sum(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: OmniType.caption.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
      fontWeight: FontWeight.w600,
      fontFeatures: OmniType.tabular,
    ),
  );
}

/// Một khoản: tên; dòng nhỏ (ngày trả · số ₫ · tệp / hạn / nguồn / khoá sổ /
/// ước ₫); số tiền + nhãn Đã trả / Dự kiến bên phải; khoản khoá có ổ khoá.
class _CostRow extends StatelessWidget {
  const _CostRow({
    super.key,
    required this.row,
    required this.locked,
    required this.estRate,
    required this.onTap,
    this.currency = 'JPY',
  });

  final NkPayRow row;
  final String? locked;
  final double? estRate;
  final VoidCallback? onTap;

  /// Ngoại tệ của lô (đa ngành Đợt 4; JPY như cũ).
  final String currency;

  @override
  Widget build(BuildContext context) {
    final c = row.cost!;
    final scheme = Theme.of(context).colorScheme;
    final yen = row.yenRow;
    final amount = yen ? NkFormat.fx(c.jpy, currency) : NkFormat.vnd(c.vnd);
    final monthLocked = c.lockedBy(locked);
    final est = yen
        ? estVnd(
            jpy: c.jpy,
            vnd: c.vnd,
            paid: c.paid,
            refund: c.refund,
            rate: estRate,
            exponent: c.fxExponent,
          )
        : null;
    final sub = [
      if (c.paid && c.date != null) 'Trả ${NkFormat.dayMonth(c.date!)}',
      if (yen && c.paid && c.vnd > 0) NkFormat.vnd(c.vnd),
      if (monthLocked) 'đã khoá sổ',
      if (!c.paid && c.dueDate != null) 'Hạn ${NkFormat.dayMonth(c.dueDate!)}',
      if (row.inco != null) 'thêm vì mua theo ${row.inco}',
      if (c.lock case final l?) l.label,
      if (c.lock == null && c.fromCustoms) 'Từ tờ khai',
      if (est != null)
        '≈ ${NkFormat.vnd(est)} theo tỉ giá lần trả gần nhất '
            '${NkFormat.rate(estRate!)}',
      if (c.files.isNotEmpty) '${c.files.length} tệp',
    ].join(' · ');
    final (label, tone) = c.paid
        ? ('Đã trả', OmniTone.success)
        : ('Dự kiến', OmniTone.warning);
    final ro = c.lock != null || monthLocked;
    return OmniGroupRow(
      title: c.name,
      subtitle: sub.isEmpty ? null : sub,
      chevron: onTap != null && !ro,
      onTap: onTap,
      semanticsLabel: [
        c.name,
        '${c.refund ? 'trừ ' : ''}$amount',
        if (sub.isNotEmpty) sub,
        label,
        if (ro) 'đã khoá',
      ].join(', '),
      trailing: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (ro) ...[
                Icon(
                  LucideIcons.lock,
                  size: OmniIconSize.xs,
                  color: scheme.onSurfaceVariant,
                ),
                const SizedBox(width: 4),
              ],
              Text(
                '${c.refund ? '−' : ''}$amount',
                style: OmniType.bodyStrong.copyWith(
                  color: scheme.onSurface,
                  fontFeatures: OmniType.tabular,
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          OmniStatusLabel(label: label, tone: tone),
        ],
      ),
    );
  }
}

/// Dòng mẫu chưa nhập (Bản Chính): nằm trong nhóm của nó, số "—" + nhãn "Chưa
/// có"; thuế / VAT nhập khẩu ghi "Từ tờ khai" (nhập ở Tờ khai, không ở đây).
class _BlankRow extends StatelessWidget {
  const _BlankRow({super.key, required this.row, required this.onTap});

  final NkPayRow row;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fromCustoms = row.cat == 'duty' || row.cat == 'vat';
    final sub = [
      if (fromCustoms) 'Từ tờ khai',
      if (row.inco != null) 'Thêm vì lô mua theo ${row.inco}',
    ].join(' · ');
    return OmniGroupRow(
      title: row.name,
      subtitle: sub.isEmpty ? null : sub,
      chevron: onTap != null,
      onTap: onTap,
      semanticsLabel: [row.name, if (sub.isNotEmpty) sub, 'chưa có'].join(', '),
      trailing: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '—',
            style: OmniType.bodyStrong.copyWith(
              color: scheme.onSurfaceVariant,
              fontFeatures: OmniType.tabular,
            ),
          ),
          const SizedBox(height: 2),
          const OmniStatusLabel(label: 'Chưa có', tone: OmniTone.neutral),
        ],
      ),
    );
  }
}
