import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/utils/decimal_input.dart';
import '../../../core/utils/fx_money.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/error/app_exception.dart';
import '../../../core/nav/shell_bar_inset.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../../security/session/session_controller.dart';
import '../../import/routes.dart';
import '../application/inventory_providers.dart';
import '../application/kho_moi_providers.dart';
import '../domain/inventory_format.dart';
import '../domain/kho_lot_models.dart';
import '../routes.dart';
import 'widgets/inventory_ui.dart';
import 'widgets/kho_files_ui.dart';
import 'widgets/kho_moi_ui.dart';

/// Trang con của mục lục lô (`/kho/lots/:lotId/:part`).
enum KhoLotPart {
  info('info'),
  units('units'),
  news('news'),
  costs('costs'),
  presale('presale');

  const KhoLotPart(this.wire);
  final String wire;

  /// Tiêu đề — getter vì có từ vựng ngành (Vocab), không để trong đối số hằng.
  String get title => switch (this) {
    info => 'Thông tin lô',
    units => Vocab.unitCap,
    news => 'Hàng mới',
    costs => 'Chi phí',
    presale => 'Mở bán trước',
  };

  static KhoLotPart parse(String? raw) =>
      values.where((p) => p.wire == raw).firstOrNull ?? info;
}

/// Chi tiết lô — Kho mới (câu 25; artifact `nhap-khau.html` › App › Chi tiết
/// lô; khối tiền theo artifact app-0412 › Tệp lô): tiền hàng ¥ + đã trả +
/// tỉ lệ ngay đầu; mục lục kiểu Cài đặt mở trang con
/// (Thông tin lô · Cây · Hàng mới · Chi phí · Mở bán trước); Giá vốn; khoản
/// còn chặn chốt có hạn trả; "Chốt giá vốn" ghim đáy. Nhập / sửa lô, khoản chi
/// làm trên web (câu 24).
///
/// Thiếu `kho.cost`: API bỏ mọi tiền của lô — màn bỏ khối tiền, Giá vốn, Chi
/// phí, chỉ còn số cây.
class KhoLotPage extends ConsumerWidget {
  const KhoLotPage({super.key, required this.lotId});
  final String lotId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final res = ref.watch(khoLotProvider(lotId));
    final perms = ref.watch(khoMoiPermsProvider);
    final lot = res.valueOrNull;
    final canClose =
        lot != null &&
        lot.waitingClose &&
        perms.close &&
        perms.cost &&
        // API bỏ tỉ lệ khi thiếu quyền — có tỉ lệ mới chốt được.
        lot.costs != null;
    // Lối sang Theo dõi lô (app Nhập khẩu) khi công ty dùng NK.
    final s = ref.watch(sessionProvider);
    final canTrack =
        s.featureEnabled('nhap_khau') &&
        s.apiSupports('nhap_khau') &&
        s.policy.can('nk.read');

    final dock = canClose
        ? OmniBottomDock(
            key: const ValueKey('kho-lot-dock'),
            action: OmniTintedButtons(
              child: FilledButton(
                key: const ValueKey('kho-lot-close'),
                onPressed: () => openKhoCloseSheet(context, lot),
                child: const Text('Chốt giá vốn'),
              ),
            ),
          )
        : null;

    final List<Widget> body = switch (res) {
      AsyncValue(:final error?) when lot == null => [
        OmniErrorView(
          error: error,
          onRetry: () => ref.invalidate(khoLotProvider(lotId)),
        ),
      ],
      _ when lot == null => [const InvSkeleton(count: 5, height: 64)],
      _ => _content(context, ref, lot, perms),
    };

    return Scaffold(
      appBar: OmniAppBar(
        title: lot?.code ?? 'Lô hàng',
        subtitle: lot?.supplierName,
        fallbackBack: () =>
            GoRouter.maybeOf(context)?.goNamed(InventoryRoutes.khoLots),
        actions: [
          if (lot != null && canTrack)
            IconButton(
              key: const ValueKey('kho-lot-more'),
              tooltip: 'Thêm thao tác',
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints.tightFor(width: 44, height: 44),
              onPressed: () => _more(context, lot),
              icon: Icon(
                LucideIcons.ellipsis,
                size: OmniIconSize.md,
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
        ],
      ),
      body: OmniDockLayer(
        dock: dock,
        body: RefreshIndicator(
          onRefresh: () => ref.refresh(khoLotProvider(lotId).future),
          child: ListView(
            key: const ValueKey('kho-lot-scroll'),
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(
              16,
              8,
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
        ),
      ),
    );
  }

  Future<void> _more(BuildContext context, KhoLot lot) async {
    final go = await showOmniSheet<bool>(
      context: context,
      builder: (sheet) => OmniSheetBody(
        header: OmniSheetHeader(title: 'Lô ${lot.code}'),
        children: [
          OmniGroupSection(
            children: [
              OmniGroupRow(
                key: const ValueKey('kho-lot-open-track'),
                icon: LucideIcons.ship,
                title: 'Theo dõi lô',
                onTap: () => Navigator.of(sheet).pop(true),
              ),
            ],
          ),
        ],
      ),
    );
    if (go == true && context.mounted) {
      context.pushNamed(ImportRoutes.track, queryParameters: {'lot': lot.id});
    }
  }

  List<Widget> _content(
    BuildContext context,
    WidgetRef ref,
    KhoLot l,
    KhoMoiPerms perms,
  ) {
    final t = l.totals;
    final money = perms.cost && l.costs != null;
    void open(KhoLotPart p) => context.pushNamed(
      InventoryRoutes.khoLotPart,
      pathParameters: {'lotId': l.id, 'part': p.wire},
    );
    final today = ref.watch(khoTodayProvider);
    final late = l.lateDays(today);
    // Chứng từ của lô (Nhập khẩu Đợt 4, NK-14; duyệt 04/12/2026 artifact
    // app-0412 › Tệp lô). API cũ thiếu `nk.dot4` → không có nhóm.
    final session = ref.watch(sessionProvider);
    final showFiles = ref.watch(nkDot4Provider);
    final canFiles =
        session.policy.can('kho.write') || session.policy.can('nk.write');
    final info = [
      if (l.inco != null) [l.inco, l.incoPlace].whereType<String>().join(' '),
    ].firstOrNull;

    return [
      if (money)
        // Khối tiền ¥ (artifact app-0412 › Tệp lô, duyệt 04/12/2026): số
        // chính là tiền hàng của lô; Đã trả + tỉ lệ ₫/¥ ở hàng dưới. Còn trả
        // từng lô xem ở danh sách Lô hàng và khối "Còn chặn chốt".
        OmniTotalCard(
          key: const ValueKey('kho-lot-hero'),
          label: 'Tiền hàng',
          amount: KhoUi.fx(t.goodsYen, l.fxCurrency),
          stats: [
            OmniTotalStat(
              value: KhoUi.fx(t.paidYen, l.fxCurrency),
              label: 'Đã trả',
            ),
            if (l.closed)
              OmniTotalStat(
                value: KhoUi.rate(l.closedRate),
                label: 'Chốt ${FxMoney.rateUnit(l.fxCurrency)}',
              )
            else
              OmniTotalStat(
                value: KhoUi.rate(t.suggestedRate ?? l.rateInUse),
                label: t.suggestedRate != null
                    ? 'Gợi ý ${FxMoney.rateUnit(l.fxCurrency)}'
                    : 'Tạm ${FxMoney.rateUnit(l.fxCurrency)}',
              ),
          ],
        )
      else
        OmniTotalCard(
          key: const ValueKey('kho-lot-hero'),
          label: 'Hàng trong lô',
          amount: KhoUi.units(t.units),
          stats: [
            OmniTotalStat(value: KhoUi.units(t.received), label: 'Đã nhận'),
            OmniTotalStat(value: KhoUi.units(t.pre), label: 'Đặt trước'),
          ],
        ),
      Wrap(
        key: const ValueKey('kho-lot-pills'),
        spacing: OmniSpacing.sm,
        runSpacing: OmniSpacing.sm,
        children: [
          if (l.arrived)
            OmniStatusLabel(
              label: 'Về kho ${InventoryFormat.dmy(l.receivedAt)}',
            )
          else
            OmniStatusLabel(
              label: late > 0
                  ? '${l.stage.label} · trễ $late ngày'
                  : l.stage.label,
              tone: late > 0 ? OmniTone.danger : OmniTone.neutral,
            ),
          if (l.arrived)
            OmniStatusLabel(
              label: l.closed ? 'Đã chốt giá vốn' : 'Chờ chốt giá vốn',
              tone: l.closed ? OmniTone.neutral : OmniTone.warning,
            ),
        ],
      ),
      OmniGroupSection(
        title: 'Lô',
        dividerIndent: 14,
        children: [
          OmniGroupRow(
            key: const ValueKey('kho-lot-part-info'),
            title: KhoLotPart.info.title,
            value: info ?? l.invoice,
            onTap: () => open(KhoLotPart.info),
          ),
          OmniGroupRow(
            key: const ValueKey('kho-lot-part-units'),
            title: KhoLotPart.units.title,
            value: t.pre > 0
                ? '${InventoryFormat.number(t.units)} · đặt trước ${t.pre}'
                : InventoryFormat.number(t.units),
            onTap: () => open(KhoLotPart.units),
          ),
          if (l.news.isNotEmpty)
            OmniGroupRow(
              key: const ValueKey('kho-lot-part-news'),
              title: KhoLotPart.news.title,
              value: InventoryFormat.number(t.newsQty),
              onTap: () => open(KhoLotPart.news),
            ),
          if (money)
            OmniGroupRow(
              key: const ValueKey('kho-lot-part-costs'),
              title: KhoLotPart.costs.title,
              value: KhoUi.vnd(t.costBasisVnd),
              onTap: () => open(KhoLotPart.costs),
            ),
          if (l.presaleItems.isNotEmpty)
            OmniGroupRow(
              key: const ValueKey('kho-lot-part-presale'),
              title: KhoLotPart.presale.title,
              value: KhoUi.units(l.presaleItems.length),
              onTap: () => open(KhoLotPart.presale),
            ),
        ],
      ),
      if (showFiles) _LotFiles(lot: l, canEdit: canFiles),
      if (money)
        OmniGroupSection(
          key: const ValueKey('kho-lot-cost-basis'),
          title: 'Giá vốn',
          dividerIndent: 14,
          children: [
            if (l.closed)
              OmniGroupRow(
                title: 'Tỉ lệ chốt',
                value: KhoUi.rate(l.closedRate),
                chevron: false,
              )
            else ...[
              OmniGroupRow(
                title: 'Tỉ lệ tạm',
                value: KhoUi.rate(l.appliedRate ?? l.rate),
                chevron: false,
              ),
              if (t.suggestedRate != null)
                OmniGroupRow(
                  title: 'Tỉ lệ gợi ý',
                  value: KhoUi.rate(t.suggestedRate),
                  chevron: false,
                ),
            ],
            OmniGroupRow(
              title: 'Giá vốn lô',
              value: KhoUi.vnd(t.costBasisVnd),
              chevron: false,
            ),
            if ((t.vatDeductibleVnd ?? 0) != 0)
              OmniGroupRow(
                title: 'VAT NK khấu trừ',
                value: KhoUi.vnd(t.vatDeductibleVnd),
                chevron: false,
              ),
          ],
        ),
      if (money && l.waitingClose && l.closeBlocked)
        _Blocking(
          key: const ValueKey('kho-lot-blocking'),
          lot: l,
          today: today,
        ),
    ];
  }
}

/// Nhóm "Chứng từ · n/4" của lô: mỗi tệp tên, "PDF · 210 KB · 12/11", nhãn
/// loại; bốn loại bắt buộc (Hợp đồng · Invoice · Packing list · B/L) còn
/// thiếu hiện dòng "Thiếu". "Thêm" → chọn / chụp tệp → chọn loại → tải →
/// `PUT /kho/lots/{id}/files` (thay cả danh sách). Chạm tệp: người sửa được
/// chọn Mở / Xoá (hỏi lại khi xoá), người khác mở luôn.
class _LotFiles extends ConsumerStatefulWidget {
  const _LotFiles({required this.lot, required this.canEdit});

  final KhoLot lot;
  final bool canEdit;

  @override
  ConsumerState<_LotFiles> createState() => _LotFilesState();
}

class _LotFilesState extends ConsumerState<_LotFiles> {
  bool _busy = false;

  KhoLot get _l => widget.lot;

  Future<void> _save(List<KhoFile> files, String done) async {
    try {
      await ref.read(khoDot4ActionsProvider).saveLotFiles(_l.id, files);
      if (mounted) InvUi.toast(context, done);
    } catch (e) {
      if (mounted) InvUi.toast(context, InvUi.error(e));
    }
  }

  Future<void> _add() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final source = await showKhoFileSource(context);
      if (source == null || !mounted) return;
      final picked = await pickKhoFile(context, ref, source);
      if (picked == null || !mounted) return;
      final have = {for (final f in _l.files) f.type};
      final missing = KhoLotFileType.required
          .where((t) => !have.contains(t))
          .firstOrNull;
      final type = (await showInvOptions<KhoLotFileType>(
        context: context,
        title: 'Loại chứng từ',
        selected: missing,
        options: [for (final t in KhoLotFileType.values) (t, t.longLabel)],
      ))?.value;
      if (type == null || !mounted) return;
      final f = await uploadKhoFile(context, ref, picked);
      if (f == null || !mounted) return;
      await _save([..._l.files, f.withType(type)], 'Đã thêm ${f.name}.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _tap(KhoFile f) async {
    if (!widget.canEdit) return openKhoFile(context, f);
    final r = await showInvOptions<String>(
      context: context,
      title: f.name,
      options: const [('open', 'Mở tệp'), ('remove', 'Xoá tệp')],
    );
    if (!mounted) return;
    switch (r?.value) {
      case 'open':
        await openKhoFile(context, f);
      case 'remove':
        final ok = await showOmniConfirm(
          context: context,
          title: 'Xoá tệp ${f.name}?',
          message: 'Tệp bỏ khỏi chứng từ lô ${_l.code}.',
          confirmLabel: 'Xoá tệp',
          destructive: true,
        );
        if (!ok || !mounted || _busy) return;
        setState(() => _busy = true);
        try {
          await _save([
            for (final x in _l.files)
              if (x.id != f.id) x,
          ], 'Đã xoá ${f.name}.');
        } finally {
          if (mounted) setState(() => _busy = false);
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final files = _l.files;
    final have = {for (final f in files) f.type ?? KhoLotFileType.other};
    final req = KhoLotFileType.required;
    final n = req.where(have.contains).length;
    return OmniGroupSection(
      key: const ValueKey('kho-lot-files'),
      title: 'Chứng từ · $n/${req.length}',
      trailingTitle: widget.canEdit
          ? KhoGroupAction(
              key: const ValueKey('kho-lot-file-add'),
              label: 'Thêm',
              onPressed: _busy || files.length >= 20 ? null : _add,
            )
          : null,
      children: [
        for (final f in files)
          KhoFileRow(
            key: ValueKey('kho-lot-file-${f.id}'),
            file: f,
            withDate: true,
            typeLabel: (f.type ?? KhoLotFileType.other).label,
            onTap: () => _tap(f),
          ),
        for (final t in req)
          if (!have.contains(t))
            KhoMissingFileRow(
              key: ValueKey('kho-lot-file-missing-${t.wire}'),
              label: t.longLabel,
            ),
      ],
    );
  }
}

/// "Còn chặn chốt": tiền hàng còn nợ NCC + khoản chưa trả, có hạn trả.
class _Blocking extends StatelessWidget {
  const _Blocking({super.key, required this.lot, required this.today});

  final KhoLot lot;
  final String today;

  @override
  Widget build(BuildContext context) {
    final open = lot.openCosts;
    final due = lot.totals.dueYen ?? 0;
    // Tiền hàng còn nợ mà chưa có khoản ¥ nào ghi hạn: một dòng riêng.
    final owesUnlisted = due > 0 && !open.any((c) => c.jpy > 0);
    final rows = <Widget>[
      if (owesUnlisted)
        OmniMoneyRow(
          key: const ValueKey('kho-lot-owe'),
          title: 'Tiền hàng còn nợ',
          amount: KhoUi.fx(due, lot.fxCurrency),
          subtitle: Text(lot.supplierName ?? 'Nhà cung cấp'),
          status: const OmniStatusLabel(
            label: 'Còn nợ',
            tone: OmniTone.warning,
          ),
        ),
      for (final c in open)
        OmniMoneyRow(
          key: ValueKey('kho-lot-block-${c.cid}'),
          title: c.name,
          amount: c.jpy > 0
              ? KhoUi.fx(c.jpy, lot.fxCurrency)
              : KhoUi.vnd(c.vnd),
          subtitle: Text(
            [
              if (c.dueDate != null)
                'Hạn ${InventoryFormat.dmy(c.dueDate)}'
              else
                c.status.label,
              if (c.perUnit) 'chia đều ${KhoUi.units(lot.totals.received)}',
            ].join(' · '),
          ),
          status: _dueLabel(c),
        ),
    ];
    return OmniGroupSection(
      title: 'Còn chặn chốt',
      trailingTitle: Text('${rows.length}', style: invMuted(context)),
      dividerIndent: 16,
      children: rows,
    );
  }

  Widget _dueLabel(KhoLotCost c) {
    final d = c.dueDate;
    final a = d == null ? null : DateTime.tryParse(d);
    final b = DateTime.tryParse(today);
    if (a == null || b == null) {
      return OmniStatusLabel(label: c.status.label);
    }
    final n = a.difference(b).inDays;
    if (n < 0) {
      return OmniStatusLabel(
        label: 'Quá hạn ${-n} ngày',
        tone: OmniTone.danger,
      );
    }
    return OmniStatusLabel(
      label: n == 0 ? 'Hạn hôm nay' : 'Còn $n ngày',
      tone: OmniTone.warning,
    );
  }
}

/// Trang con của mục lục lô — cùng đọc `/kho/lots/{id}`.
class KhoLotPartPage extends ConsumerWidget {
  const KhoLotPartPage({super.key, required this.lotId, required this.part});

  final String lotId;
  final KhoLotPart part;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final res = ref.watch(khoLotProvider(lotId));
    final lot = res.valueOrNull;
    final perms = ref.watch(khoMoiPermsProvider);
    final List<Widget> body = switch (res) {
      AsyncValue(:final error?) when lot == null => [
        OmniErrorView(
          error: error,
          onRetry: () => ref.invalidate(khoLotProvider(lotId)),
        ),
      ],
      _ when lot == null => [const InvSkeleton(count: 5, height: 56)],
      _ => switch (part) {
        KhoLotPart.info => _info(lot),
        KhoLotPart.units => _units(context, lot, lot.items),
        KhoLotPart.news => _news(lot),
        KhoLotPart.costs => _costs(lot, perms),
        KhoLotPart.presale => _units(context, lot, lot.presaleItems),
      },
    };
    return Scaffold(
      appBar: OmniAppBar(
        title: part.title,
        subtitle: lot?.code,
        fallbackBack: () => GoRouter.maybeOf(
          context,
        )?.goNamed(InventoryRoutes.khoLot, pathParameters: {'lotId': lotId}),
      ),
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(khoLotProvider(lotId).future),
        child: ListView(
          key: ValueKey('kho-lot-${part.wire}'),
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            16,
            8,
            16,
            ShellBarInset.coveredBottom(context) + 24,
          ),
          children: [
            for (var i = 0; i < body.length; i++) ...[
              if (i > 0) const SizedBox(height: OmniGroupSection.gap),
              body[i],
            ],
          ],
        ),
      ),
    );
  }

  static OmniGroupRow _kv(String title, String? value) => OmniGroupRow(
    title: title,
    value: value == null || value.isEmpty ? '—' : value,
    chevron: false,
  );

  static String? _days(List<String?> ds) {
    final v = [
      for (final d in ds)
        if (d != null) InventoryFormat.dmy(d),
    ];
    return v.isEmpty ? null : v.join(' · ');
  }

  List<Widget> _info(KhoLot l) => [
    OmniGroupSection(
      dividerIndent: 14,
      children: [
        _kv('Nhà cung cấp', l.supplierName),
        _kv('Invoice', l.invoice),
        _kv(
          'Ngày đặt',
          l.orderedAt == null ? null : InventoryFormat.dmy(l.orderedAt),
        ),
        _kv(
          'Điều kiện giao',
          [l.inco, l.incoPlace].whereType<String>().join(' '),
        ),
        _kv('ETD · ETA', _days([l.etd, l.eta])),
        _kv('ATA · Về kho', _days([l.ata, l.receivedAt])),
        _kv(
          'Container · Seal',
          [l.container, l.seal].whereType<String>().join(' · '),
        ),
        if (l.vatIntoCost != null || l.totals.vatIntoCost)
          _kv(
            'VAT NK',
            (l.vatIntoCost ?? l.totals.vatIntoCost)
                ? 'Không được khấu trừ — vào giá vốn'
                : 'Khấu trừ',
          ),
        if (l.closeOverride case final r?) _kv('Chốt khi còn nợ', r),
      ],
    ),
  ];

  List<Widget> _units(BuildContext context, KhoLot l, List<KhoLotItem> items) {
    if (items.isEmpty) {
      return [
        OmniEmptyState(
          compact: true,
          icon: LucideIcons.package,
          title: 'Không có ${Vocab.unit}',
        ),
      ];
    }
    final router = GoRouter.maybeOf(context);
    return [
      OmniGroupSection(
        dividerIndent: 16,
        children: [
          for (final i in items)
            OmniMoneyRow(
              key: ValueKey('kho-lot-item-${i.iid}'),
              title: i.name,
              amount: i.yen == null ? null : KhoUi.fx(i.yen, l.fxCurrency),
              subtitle: Text(
                [
                  if (i.serial.isEmpty) 'Chưa có serial' else i.serial,
                  if (i.hasPre) 'đặt trước',
                  if (i.extra) 'thừa',
                ].join(' · '),
              ),
              status: OmniStatusLabel(
                label: i.status.label,
                tone: switch (i.status) {
                  KhoLotItemStatus.received => OmniTone.success,
                  KhoLotItemStatus.missing => OmniTone.danger,
                  KhoLotItemStatus.pending => OmniTone.neutral,
                },
              ),
              // Cây đã vào kho: mở chi tiết cây (Bán / Đặt trước ở đó).
              onTap: i.unitId == null || router == null
                  ? null
                  : () => router.pushNamed(
                      InventoryRoutes.khoUnit,
                      pathParameters: {'unitId': i.unitId!},
                    ),
            ),
        ],
      ),
    ];
  }

  List<Widget> _news(KhoLot l) => [
    OmniGroupSection(
      dividerIndent: 16,
      children: [
        for (final n in l.news)
          OmniMoneyRow(
            key: ValueKey('kho-lot-news-${n.nid}'),
            title: n.name,
            amount: '${InventoryFormat.number(n.qty)} chiếc',
            subtitle: Text(
              [
                if (n.brand.isNotEmpty) n.brand,
                if (n.color.isNotEmpty) n.color,
                'đã nhận ${n.receivedQty}',
                if (n.yen != null) '${KhoUi.fx(n.yen, l.fxCurrency)}/chiếc',
              ].join(' · '),
            ),
          ),
      ],
    ),
  ];

  List<Widget> _costs(KhoLot l, KhoMoiPerms perms) {
    final costs = l.costs;
    if (!perms.cost || costs == null) {
      return [
        const OmniEmptyState(
          compact: true,
          icon: LucideIcons.lock,
          title: 'Chưa có quyền xem chi phí',
        ),
      ];
    }
    if (costs.isEmpty) {
      return [
        const OmniEmptyState(
          compact: true,
          icon: LucideIcons.receipt,
          title: 'Chưa có khoản chi',
          message: 'Thêm khoản chi trên web.',
        ),
      ];
    }
    return [
      OmniGroupSection(
        dividerIndent: 16,
        children: [
          for (final c in costs)
            OmniMoneyRow(
              key: ValueKey('kho-lot-cost-${c.cid}'),
              title: c.refund ? '${c.name} (hoàn)' : c.name,
              amount: KhoUi.vnd(c.refund ? -c.vnd : c.vnd),
              subtitle: Text(
                [
                  if (c.jpy > 0) KhoUi.fx(c.jpy, l.fxCurrency),
                  if (c.status == KhoCostStatus.paid && c.date != null)
                    InventoryFormat.dmy(c.date)
                  else if (c.dueDate != null)
                    'hạn ${InventoryFormat.dmy(c.dueDate)}',
                  if (c.perUnit) 'chia đều theo ${Vocab.unit}',
                ].join(' · '),
              ),
              status: OmniStatusLabel(
                label: c.status.label,
                tone: c.open ? OmniTone.warning : OmniTone.neutral,
              ),
            ),
        ],
      ),
    ];
  }
}

/// Khay "Chốt giá vốn" (web `CloseDialog`): tỉ lệ chốt (mặc định gợi ý), phép
/// tính; lô còn nợ NCC / khoản Dự kiến thì phải bật "Ghi đè" + lý do (API
/// #173 — thiếu lý do trả 422 `override_reason`).
Future<void> openKhoCloseSheet(BuildContext context, KhoLot lot) =>
    showOmniSheet<void>(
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
  late final TextEditingController _rate;
  final _reason = TextEditingController();
  bool _override = false;
  bool _saving = false;
  String? _rateErr;
  String? _reasonErr;

  KhoLot get _lot => widget.lot;

  @override
  void initState() {
    super.initState();
    final s = _lot.totals.suggestedRate ?? _lot.rateInUse;
    _rate = TextEditingController(
      text: s == null ? '' : KhoUi.rate(s).replaceAll('.', ''),
    );
  }

  @override
  void dispose() {
    _rate.dispose();
    _reason.dispose();
    super.dispose();
  }

  double? get _value => parseDecimalInput(_rate.text);

  /// Hôm nay thuộc tháng đã khoá sổ: API chặn ghi phiếu GV (`assertOpen`).
  bool get _periodLocked => khoMonthLocked(
    ref.read(khoTodayProvider),
    ref.read(khoMetaProvider).valueOrNull?.lockedThrough,
  );

  bool get _ready {
    final v = _value;
    if (v == null || v <= 0 || _saving || _periodLocked) return false;
    return !_lot.closeBlocked || (_override && _reason.text.trim().isNotEmpty);
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _rateErr = null;
      _reasonErr = null;
    });
    try {
      await ref
          .read(khoLotActionsProvider)
          .close(
            _lot.id,
            rate: _value!,
            reason: _lot.closeBlocked && _override ? _reason.text : null,
          );
      bumpInventory(ref);
      if (!mounted) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      Navigator.of(context).pop();
      showOmniToast(null, 'Đã chốt giá vốn ${_lot.code}', messenger: messenger);
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        if (e is ValidationException) {
          _rateErr = e.firstFor('rate');
          _reasonErr = e.firstFor('override_reason');
          // Server chặn mà màn chưa biết (số liệu đổi): mở ô ghi đè.
          if (_reasonErr != null) _override = true;
        }
      });
      if (_rateErr == null && _reasonErr == null) {
        showOmniToast(context, InvUi.error(e));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = _lot;
    final t = l.totals;
    final due = t.dueYen ?? 0;
    final blocked = l.closeBlocked || _reasonErr != null;
    final goodsDue = l.nextGoodsDue;
    final locked = ref.watch(khoMetaProvider).valueOrNull?.lockedThrough;
    final periodLocked = khoMonthLocked(ref.watch(khoTodayProvider), locked);
    final recYen = [
      for (final i in l.items)
        if (i.status == KhoLotItemStatus.received) i.yen ?? 0,
      for (final n in l.news) n.receivedQty * (n.yen ?? 0),
    ].fold<double>(0, (s, v) => s + v);
    final perUnit = t.perUnitVnd ?? 0;
    final applied = l.appliedRate ?? l.rate ?? 0;
    // Đa ngành Đợt 4: ₫ = round(fx × tỉ lệ ÷ 10^exponent) (JPY như cũ).
    final exp = l.fxExponent;
    final prov = FxMoney.vndRaw(recYen, applied, exp).round() + perUnit;
    final v = _value ?? 0;
    final atSuggested =
        t.suggestedRate != null && (v - t.suggestedRate!).abs() < 0.005;
    final next = atSuggested
        ? (t.costBasisVnd ?? 0)
        : FxMoney.vndRaw(recYen, v, exp).round() + perUnit;
    final diff = next - prov;

    return OmniSheetBody(
      header: OmniSheetHeader(
        title: 'Chốt giá vốn · ${l.code}',
        subtitle:
            '${KhoUi.units(t.received)} + ${l.newsReceived} hàng mới · '
            '${KhoUi.fx(recYen, l.fxCurrency)}',
      ),
      footer: FilledButton(
        key: const ValueKey('kho-close-save'),
        onPressed: _ready ? _save : null,
        child: Text(_saving ? 'Đang chốt…' : 'Chốt giá vốn'),
      ),
      children: [
        // Hôm nay thuộc tháng đã khoá sổ: API không ghi phiếu GV (khoá nút).
        if (periodLocked && locked != null)
          OmniBanner(
            key: const ValueKey('kho-close-locked'),
            tone: OmniBannerTone.warning,
            message: khoPeriodLockedText(locked),
          ),
        if (blocked)
          OmniBanner(
            key: const ValueKey('kho-close-blocked'),
            tone: OmniBannerTone.danger,
            title: 'Chưa đủ điều kiện chốt',
            message: [
              if (due > 0)
                'Còn nợ ${l.supplierName ?? 'NCC'} ${KhoUi.fx(due, l.fxCurrency)}'
                    '${goodsDue == null ? '' : ' · hạn ${InventoryFormat.dmy(goodsDue)}'}',
              if (t.plannedCosts > 0)
                '${t.plannedCosts} khoản dự kiến · ${KhoUi.vnd(t.plannedVnd)}',
              // Web `lots.closeBlock.yenNoVnd`.
              if (t.yenWithoutVnd > 0)
                '${t.yenWithoutVnd} khoản đã trả có '
                    '${FxMoney.symbol(l.fxCurrency)} nhưng chưa ghi số ₫',
            ].join('\n'),
          ),
        OmniGroupSection(
          dividerIndent: 14,
          children: [
            OmniGroupField(
              label: 'Tỉ lệ chốt (${FxMoney.rateUnit(l.fxCurrency)})',
              required: true,
              error: _rateErr,
              child: TextField(
                key: const ValueKey('kho-close-rate'),
                controller: _rate,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                ],
                textAlign: TextAlign.right,
                style: OmniType.body.copyWith(fontFeatures: OmniType.tabular),
                decoration: omniBareDecoration(),
                onChanged: (_) => setState(() {}),
              ),
            ),
          ],
        ),
        OmniGroupSection(
          key: const ValueKey('kho-close-calc'),
          dividerIndent: 14,
          children: [
            OmniGroupRow(
              title: 'Chi phí vào giá vốn',
              value: KhoUi.vnd(t.costBasisVnd),
              chevron: false,
            ),
            if (perUnit != 0)
              OmniGroupRow(
                title: 'Trong đó chia đều theo ${Vocab.unit}',
                value: KhoUi.vnd(perUnit),
                chevron: false,
              ),
            OmniGroupRow(
              title: '÷ Tiền hàng đã nhận',
              value: KhoUi.fx(recYen, l.fxCurrency),
              chevron: false,
            ),
            OmniGroupRow(
              title: 'Gợi ý',
              value: KhoUi.rate(t.suggestedRate),
              chevron: false,
            ),
            OmniGroupRow(
              title: 'Giá vốn tạm (${KhoUi.rate(applied)})',
              value: KhoUi.vnd(prov),
              chevron: false,
            ),
            OmniGroupRow(
              key: const ValueKey('kho-close-diff'),
              title: 'Chênh ghi sổ hôm nay',
              value: '${diff > 0 ? '+' : ''}${KhoUi.vnd(diff)}',
              chevron: false,
            ),
          ],
        ),
        if (blocked)
          OmniGroupSection(
            dividerIndent: 14,
            children: [
              OmniGroupRow(
                title: 'Ghi đè, chốt khi còn nợ',
                chevron: false,
                trailing: Switch.adaptive(
                  key: const ValueKey('kho-close-override'),
                  value: _override,
                  onChanged: (v) => setState(() => _override = v),
                ),
              ),
              if (_override)
                OmniGroupField(
                  label: 'Lý do ghi đè',
                  required: true,
                  error: _reasonErr,
                  hint: _reasonErr == null
                      ? 'Lưu trên lô cùng số nợ lúc chốt.'
                      : null,
                  child: TextField(
                    key: const ValueKey('kho-close-reason'),
                    controller: _reason,
                    maxLength: 500,
                    minLines: 2,
                    maxLines: 4,
                    decoration: omniBareDecoration(
                      const InputDecoration(counterText: ''),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
            ],
          ),
      ],
    );
  }
}
