import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/domain/industry_vocabulary.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../inventory/inventory.dart';
import '../application/nk_actions.dart';
import '../application/nk_providers.dart';
import '../domain/nk_customs.dart';
import '../domain/nk_format.dart';
import '../domain/nk_models.dart';
import '../routes.dart';
import '../domain/nk_lot_form.dart' show nkPresaleModes;
import 'deposit_sheets.dart';
import 'customs_page.dart' show nkCustomsTone;
import 'lot_form_page.dart';
import 'lot_ops_sheets.dart';
import 'track_page.dart' show NkStageBar;
import 'widgets/nk_fields.dart';
import 'widgets/nk_nav.dart';

/// Chi tiết lô nhập khẩu — màn đẩy (artifact nk-lot, duyệt 07/12/2026): Còn
/// trả NCC là số chính; băng "Lô cần chốt lại giá vốn"; quy trình GỌN (bước
/// hiện tại + việc sót của bước trước, "Cả N bước" mở đủ); Hành trình (ghép
/// ETD · ETA · ATA, Tàu · B/L, Container · seal, Đại lý · cảng, Ghi chú); Tiền
/// của lô (Thanh toán lô, Tờ khai, Phí dịch vụ hải quan); Cược vỏ container;
/// Lô Kho (cây, Mở bán trước, Tệp đính kèm, Lịch sử); nút đáy "Nhập kho" khi
/// lô Đang thông quan (lô ở chặng trước: báo chưa nhập được; "Nhập bổ sung N
/// cây" khi lô đã về còn cây báo thiếu), "Chốt giá vốn" / "Chốt lại giá vốn" khi lô về kho chưa chốt. Sửa lô ở đáy; ⋯ của
/// lô (Bản Chính): Tờ khai hải quan, In phiếu; lô chưa về — Xóa lô; lô đã về —
/// Xem cây trong Tồn kho, Biên bản kiểm đếm, Sửa ngày nhận, Mở chốt giá vốn,
/// Bỏ nhập kho (đỏ, cuối).
///
/// Mỗi thay đổi ghi NGAY (một dòng một lần gửi), không gom "Lưu".
class NkLotPage extends ConsumerStatefulWidget {
  const NkLotPage({super.key, required this.lotId});

  final String lotId;

  @override
  ConsumerState<NkLotPage> createState() => _NkLotPageState();
}

class _NkLotPageState extends ConsumerState<NkLotPage> {
  /// Lô server trả sau lần ghi gần nhất — hiện ngay trong lúc tải lại.
  NkLot? _local;

  /// Giá trị provider lúc ghi: provider đổi khác giá trị này là đã tải lại.
  NkLot? _localFor;
  bool _busy = false;
  bool _allSteps = false;

  void _keep(NkLot next) => setState(() {
    _localFor = ref.read(nkLotProvider(widget.lotId)).valueOrNull;
    _local = next;
  });

  Future<void> _write(Future<NkLot> Function(NkActions a) run) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final next = await run(ref.read(nkActionsProvider));
      if (mounted) _keep(next);
    } on Object catch (e) {
      if (mounted) showOmniToast(context, nkErrorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// ⋯ của lô (artifact nk-lot-more): ≤ 7 mục, phá huỷ cuối màu đỏ; mục chỉ
  /// hiện khi đủ quyền API. Lô chưa về: Sửa chi tiết lô · Xóa lô
  /// (`kho.settings`, mở form để hỏi lại như web). Lô đã về: thêm Xem cây
  /// trong Tồn kho · Biên bản kiểm đếm · Sửa ngày nhận (`kho.close`) · Mở chốt
  /// giá vốn (`kho.close` + `kho.cost`, lô đã chốt) · Bỏ nhập kho (`kho.close`).
  List<(String, IconData, String, bool)> _moreItems(
    NkLot lot,
    KhoLot? kho,
    NkPerms perms,
  ) {
    final received = lot.stage == NkStage.received;
    return [
      // Tờ khai hải quan mở từ ⋯ (Bản Chính: Hải quan rời menu).
      if (perms.read) ('customs', LucideIcons.stamp, 'Tờ khai hải quan', false),
      // Biên bản kiểm đếm ở mọi chặng khi lô có hàng (như web #320).
      if (kho != null && kho.items.isNotEmpty)
        ('print', LucideIcons.printer, 'Biên bản kiểm đếm', false),
      if (!received && perms.settings)
        ('delete', LucideIcons.trash2, 'Xóa lô', true),
      if (received && kho != null) ...[
        (
          'stock',
          LucideIcons.package,
          'Xem ${Vocab.unit} của lô trong Tồn kho',
          false,
        ),
        if (perms.close)
          ('rcvdate', LucideIcons.calendarDays, 'Sửa ngày nhận', false),
        if (perms.closeCost && kho.closed)
          ('reopen', LucideIcons.lockOpen, 'Mở chốt giá vốn', false),
        if (perms.close && !kho.closed)
          ('unreceive', LucideIcons.packageX, 'Bỏ nhập kho', true),
      ],
    ];
  }

  Future<void> _more(NkLot lot, KhoLot? kho, NkPerms perms) async {
    final items = _moreItems(lot, kho, perms);
    final pick = await showOmniSheet<String>(
      context: context,
      builder: (sheet) => OmniSheetBody(
        header: OmniSheetHeader(title: 'Lô ${lot.code}'),
        children: [
          OmniGroupSection(
            children: [
              for (final (key, icon, title, red) in items)
                OmniGroupRow(
                  key: ValueKey('nk-lot-more-$key'),
                  icon: icon,
                  title: title,
                  destructive: red,
                  chevron: !red,
                  onTap: () => Navigator.of(sheet).pop(key),
                ),
            ],
          ),
        ],
      ),
    );
    if (pick == null || !mounted) return;
    switch (pick) {
      case 'customs':
        await nkPushSub<void>(context, ImportRoutes.lotCustomsPath);
      case 'delete':
        final res = await GoRouter.of(context).pushNamed<Object?>(
          ImportRoutes.lotEdit,
          pathParameters: {'lotId': lot.id},
        );
        if (res == nkLotDeleted && mounted) Navigator.of(context).maybePop();
      case 'stock':
        // Tồn kho lọc sẵn theo lô (KHO-1) — thay trang cây của lô tạm dùng.
        await GoRouter.of(context).pushNamed(
          InventoryRoutes.khoStockLot,
          pathParameters: {'lotId': lot.id},
        );
      case 'print':
        await nkPushSub<void>(context, ImportRoutes.lotPrintPath);
      case 'rcvdate':
        await showNkReceivedAtSheet(context, lot: kho!);
      case 'reopen':
        await showNkReopenSheet(context, lot: kho!);
      case 'unreceive':
        await confirmNkUnreceive(context, ref, lot: kho!);
    }
  }

  Future<void> _close(KhoLot kho) => showNkCloseSheet(context, lot: kho);

  Future<void> _edit(NkLot lot) async {
    final res = await GoRouter.of(context).pushNamed<Object?>(
      ImportRoutes.lotEdit,
      pathParameters: {'lotId': lot.id},
    );
    if (res == nkLotDeleted && mounted) Navigator.of(context).maybePop();
  }

  /// Nhập kho: lô chưa tới "Đang thông quan" thì báo lý do (như web), không
  /// mở màn nhận hàng.
  Future<void> _receive(NkLot lot) async {
    if (lot.stage != NkStage.received && !lot.toReceive) {
      await showOmniNotice(
        context: context,
        title: 'Chưa nhập kho được · ${lot.code}',
        message:
            'Lô đang ở chặng ${lot.stageLabel}. Nhập kho chỉ làm được khi '
            'lô đã tới chặng ${NkStage.clearing.label}. Cập nhật chặng của lô '
            'rồi nhập kho.',
      );
      return;
    }
    await nkPushSub<void>(context, ImportRoutes.receivePath);
  }

  void _openKhoLot(NkLot lot) => GoRouter.of(
    context,
  ).pushNamed(InventoryRoutes.khoLot, pathParameters: {'lotId': lot.id});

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
        appBar: const OmniAppBar(title: 'Lô hàng'),
        body: OmniAsyncView<NkLot>(
          value: async,
          onRetry: () => ref.invalidate(nkLotProvider(widget.lotId)),
          loading: const OmniSkeletonList(count: 6, height: 52),
          data: (_) => const SizedBox.shrink(),
        ),
      );
    }
    final perms = ref.watch(nkPermsProvider);
    // Lô dạng Kho (cây, tệp, mở bán trước, tổng để chốt) — cùng `GET
    // /kho/lots/{id}`; chưa tải xong thì các mục cần nó tạm ẩn.
    final kho = ref.watch(nkKhoLotProvider(widget.lotId)).valueOrNull;
    final received = lot.stage == NkStage.received;
    final missing = kho?.totals.missing ?? 0;
    // Nhận hàng cần `kho.write` (POST /kho/lots/{id}/receive): lô ở cảng /
    // thông quan có hàng, hoặc lô đã về còn cây báo thiếu (web `canReceive`).
    final hasGoods = kho == null || kho.items.length + kho.news.length > 0;
    // Nhập kho cần `kho.write` (POST /kho/lots/{id}/receive). Lô chưa về:
    // nút hiện khi lô có hàng; chưa tới "Đang thông quan" thì bấm ra lời báo
    // (Bản Chính). Lô đã về còn cây báo thiếu: nhập bổ sung.
    final canReceive = perms.createLot && (received ? missing > 0 : hasGoods);
    final canClose = received && !lot.closed && perms.closeCost && kho != null;
    final moreItems = _moreItems(lot, kho, perms);
    final scheme = Theme.of(context).colorScheme;
    final mainLabel = canReceive
        ? (received ? 'Nhập bổ sung $missing ${Vocab.unit}' : 'Nhập kho')
        : canClose
        ? (lot.reclose != null ? 'Chốt lại giá vốn' : 'Chốt giá vốn')
        : null;
    final side = [
      if (perms.lotWrite) _dockEditLabel,
      if (lot.hasMoney) _dockCostLabel,
    ];
    final main = mainLabel == null
        ? null
        : FilledButton(
            key: ValueKey(canReceive ? 'nk-lot-receive' : 'nk-lot-close'),
            onPressed: _busy
                ? null
                : canReceive
                ? () => _receive(lot)
                : () => _close(kho!),
            style: _dockButtonStyle,
            child: Text(mainLabel, textAlign: TextAlign.center),
          );
    final sideButtons = <Widget>[
      if (perms.lotWrite)
        OutlinedButton(
          key: const ValueKey('nk-lot-edit'),
          onPressed: _busy ? null : () => _edit(lot),
          style: _dockButtonStyle,
          child: const Text(_dockEditLabel),
        ),
      if (lot.hasMoney)
        OutlinedButton(
          key: const ValueKey('nk-lot-costs'),
          onPressed: () => nkPushSub<void>(context, ImportRoutes.payPath),
          style: _dockButtonStyle,
          child: const Text(_dockCostLabel),
        ),
    ];
    final more = moreItems.isEmpty
        ? null
        : IconButton(
            key: const ValueKey('nk-lot-more'),
            tooltip: 'Thêm thao tác',
            constraints: const BoxConstraints.tightFor(width: 44, height: 44),
            onPressed: () => _more(lot, kho, perms),
            icon: OmniMoreIcon(size: OmniIconSize.md, color: scheme.onSurface),
          );
    // Khay đáy (Bản Chính): Sửa lô · Chi phí · việc chính · ⋯. Chữ nút luôn đủ:
    // không vừa một hàng (nhãn dài, máy hẹp, chữ lớn) thì việc chính xuống hàng
    // riêng dưới cùng.
    final stacked =
        main != null &&
        sideButtons.isNotEmpty &&
        !_dockFitsOneRow(context, [...side, mainLabel!], more != null);
    Widget spread(List<Widget> buttons) => Row(
      children: [
        for (final (i, b) in buttons.indexed) ...[
          if (i > 0) const SizedBox(width: _dockGap),
          // Một hàng: nút phụ rộng theo chữ, việc chính chiếm phần còn lại.
          if (!stacked && main != null && i < buttons.length - 1)
            b
          else
            Expanded(child: b),
        ],
        if (more != null) ...[const SizedBox(width: 4), more],
      ],
    );
    final dock = main == null && sideButtons.isEmpty && more == null
        ? null
        : OmniBottomDock(
            key: const ValueKey('nk-lot-dock'),
            extra: [if (stacked) spread(sideButtons)],
            action: stacked ? main : spread([...sideButtons, ?main]),
          );
    return Scaffold(
      appBar: OmniAppBar(
        title: 'Lô ${lot.code}',
        subtitle: [
          ?lot.supplierName,
          if (lot.units > 0) '${NkFormat.number(lot.units)} ${Vocab.unit}',
        ].join(' · '),
      ),
      body: OmniDockLayer(
        dock: dock,
        body: RefreshIndicator.adaptive(
          onRefresh: () => ref.refresh(nkLotProvider(widget.lotId).future),
          child: _Body(
            lot: lot,
            kho: kho,
            onClose: canClose ? () => _close(kho) : null,
            busy: _busy,
            write: _write,
            keep: _keep,
            allSteps: _allSteps,
            onAllSteps: () => setState(() => _allSteps = !_allSteps),
            bottom: dock == null
                ? OmniFabLayer.listBottom(context, hasFab: false)
                : OmniDockLayer.listBottom(context, rows: stacked ? 2 : 1),
            openKhoLot: () => _openKhoLot(lot),
          ),
        ),
      ),
    );
  }
}

const _dockEditLabel = 'Sửa lô';
const _dockCostLabel = 'Chi phí';
const _dockGap = 8.0;
const _dockPad = 12.0;

/// Nút khay đáy của lô: rộng theo chữ (theme đặt `Size.fromHeight` = rộng hết
/// hàng, trong Row sẽ vỡ khung).
const _dockButtonStyle = ButtonStyle(
  // Cùng kiểu chữ với phép đo ở [_dockFitsOneRow].
  textStyle: WidgetStatePropertyAll(OmniType.bodyStrong),
  minimumSize: WidgetStatePropertyAll(Size(0, OmniTintedButtons.dockHeight)),
  padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: _dockPad)),
);

/// Mọi nhãn (kèm ⋯) có đứng đủ chữ trên một hàng của khay đáy không.
bool _dockFitsOneRow(BuildContext context, List<String> labels, bool more) {
  // Khay cách mép 12, đệm trong 10 mỗi bên.
  var room = MediaQuery.sizeOf(context).width - 44 - (more ? 48 : 0);
  final scaler = MediaQuery.textScalerOf(context);
  for (final (i, label) in labels.indexed) {
    final painter = TextPainter(
      text: TextSpan(text: label, style: OmniType.bodyStrong),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    // +2: viền nút phụ.
    room -= painter.width + 2 * _dockPad + 2 + (i > 0 ? _dockGap : 0);
    painter.dispose();
  }
  return room >= 0;
}

typedef _Write = Future<void> Function(Future<NkLot> Function(NkActions a) run);

class _Body extends ConsumerWidget {
  const _Body({
    required this.lot,
    required this.kho,
    required this.onClose,
    required this.busy,
    required this.write,
    required this.keep,
    required this.allSteps,
    required this.onAllSteps,
    required this.bottom,
    required this.openKhoLot,
  });

  final NkLot lot;

  /// Lô dạng Kho (null khi chưa tải).
  final KhoLot? kho;

  /// "Chốt lại giá vốn" ở băng Cần chốt lại (null = không đủ quyền / chưa
  /// tải).
  final VoidCallback? onClose;
  final bool busy;
  final _Write write;
  final ValueChanged<NkLot> keep;
  final bool allSteps;
  final VoidCallback onAllSteps;
  final double bottom;
  final VoidCallback openKhoLot;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final perms = ref.watch(nkPermsProvider);
    final steps = ref.watch(nkStepsProvider).valueOrNull ?? const <NkStep>[];
    final fwds =
        ref.watch(nkForwardersProvider).valueOrNull ?? const <NkForwarder>[];
    final w = perms.write && !busy;
    final l = lot;
    final received = l.stage == NkStage.received;
    final fwd = l.forwarderId == null
        ? null
        : fwds.where((f) => f.id == l.forwarderId).firstOrNull;
    final fwdName = fwd?.name ?? l.forwarderName;
    final edit = _Edit(context, ref, lot, write);
    String day(String? v) => v == null ? '—' : NkFormat.dayMonth(v);
    String join(List<String?> parts) => parts.every((p) => p == null)
        ? ''
        : parts.map((p) => p ?? '—').join(' · ');

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(16, 4, 16, bottom),
      children: [
        _hero(l),
        if (!received) ...[
          const SizedBox(height: OmniGroupSection.gap),
          _stageBar(context, l, ref.watch(nkTodayProvider)),
        ],
        if (l.reclose case final r?) ...[
          const SizedBox(height: OmniGroupSection.gap),
          OmniBanner(
            key: const ValueKey('nk-lot-reclose'),
            tone: OmniBannerTone.warning,
            title: 'Lô cần chốt lại giá vốn',
            actionLabel: onClose == null ? null : 'Chốt lại giá vốn',
            onAction: onClose,
            message: [
              r.reasonLabel,
              if (r.at != null) 'mở chốt ${NkFormat.date(r.at!)}',
              if (r.closedRate case final rate?)
                'Tỉ lệ đã chốt trước: ${NkFormat.rate(rate)}',
            ].join(' · '),
          ),
        ],
        if (l.proc.items.isNotEmpty) ...[
          const SizedBox(height: OmniGroupSection.gap),
          ..._proc(steps, w),
        ],
        const SizedBox(height: OmniGroupSection.gap),
        OmniGroupSection(
          title: 'Hành trình',
          children: [
            OmniGroupRow(
              key: const ValueKey('nk-lot-stage'),
              title: 'Chặng',
              value: l.stageLabel,
              onTap: w && !received ? edit.stage : null,
              chevron: w && !received,
            ),
            edit.valueRow(
              key: 'dates',
              title: 'ETD · ETA · ATA',
              value: join([
                l.etd == null ? null : day(l.etd),
                l.eta == null ? null : day(l.eta),
                l.ata == null ? null : day(l.ata),
              ]),
              w: w,
              onTap: () => edit.parts('ETD · ETA · ATA', [
                ('etd', 'Ngày xuất cảng (ETD)', day(l.etd)),
                ('eta', 'Ngày dự kiến về (ETA)', day(l.eta)),
                ('ata', 'Ngày về cảng thực tế (ATA)', day(l.ata)),
              ], fwds),
            ),
            edit.valueRow(
              key: 'vessel',
              title: 'Tàu · B/L',
              value: join([l.vessel, l.bl]),
              w: w,
              onTap: () => edit.parts('Tàu · B/L', [
                ('vessel', 'Tên tàu, chuyến', l.vessel ?? '—'),
                ('bl', 'Số vận đơn (B/L)', l.bl ?? '—'),
              ], fwds),
            ),
            edit.valueRow(
              key: 'container',
              title: 'Container · seal',
              value: join([l.container, l.seal]),
              w: w,
              onTap: () => edit.parts('Container · seal', [
                ('container', 'Số container', l.container ?? '—'),
                ('seal', 'Số seal', l.seal ?? '—'),
              ], fwds),
            ),
            edit.valueRow(
              key: 'forwarder',
              title: 'Đại lý · cảng',
              value: join([fwdName, l.port]),
              w: w,
              onTap: () => edit.parts('Đại lý · cảng', [
                ('forwarder_id', 'Đại lý hải quan', fwdName ?? 'Chưa gán'),
                ('port', 'Cảng đến', l.port ?? '—'),
              ], fwds),
            ),
            edit.valueRow(
              key: 'note',
              title: 'Ghi chú',
              value: l.note ?? '',
              w: w,
              onTap: () =>
                  edit.text('note', 'Ghi chú', l.note, maxLength: 1000),
            ),
          ],
        ),
        if (kho?.totals case final t?
            when l.hasMoney && t.goodsYen != null) ...[
          const SizedBox(height: OmniGroupSection.gap),
          _goods(t, kho!, l.fxCurrency),
        ],
        if (l.hasMoney) ...[
          const SizedBox(height: OmniGroupSection.gap),
          OmniGroupSection(
            title: 'Tiền của lô',
            children: [
              OmniGroupRow(
                key: const ValueKey('nk-lot-pay'),
                title: 'Thanh toán lô',
                value: l.costCount == 0
                    ? 'Chưa có khoản'
                    : [
                        '${l.costCount} khoản',
                        if (l.costOpen > 0) '${l.costOpen} dự kiến',
                      ].join(' · '),
                onTap: () => nkPushSub<void>(context, ImportRoutes.payPath),
              ),
              // Chạm mở Tờ khai hải quan của lô (artifact nk-customs-form,
              // NK-7).
              OmniGroupRow(
                key: const ValueKey('nk-lot-customs'),
                title: 'Tờ khai hải quan',
                subtitle: l.customs?.no,
                trailing: OmniStatusLabel(
                  label: nkCustomsStatuses[nkCustomsStatusOf(l)]!,
                  tone: nkCustomsTone(nkCustomsStatusOf(l)),
                ),
                onTap: () =>
                    nkPushSub<void>(context, ImportRoutes.lotCustomsPath),
              ),
              if (fwd != null)
                // Chạm mở bảng kê của đại lý (artifact nk-fwd-detail, NK-6).
                OmniGroupRow(
                  key: const ValueKey('nk-lot-fee'),
                  title: 'Phí dịch vụ hải quan',
                  onTap: () => GoRouter.of(
                    context,
                  ).push(ImportRoutes.forwarderLocation(fwd.id, bills: true)),
                  value: switch (fwd.feeByLot[l.id]) {
                    final f? when f.billed => [
                      NkFormat.vnd(f.vnd),
                      f.paid ? 'Đã trả' : 'Còn nợ',
                    ].join(' · '),
                    _ => 'Chờ đại lý báo phí',
                  },
                ),
            ],
          ),
          const SizedBox(height: OmniGroupSection.gap),
          OmniGroupSection(
            key: const ValueKey('nk-lot-deposits'),
            title: 'Cược vỏ container',
            trailingTitle: perms.deposit && !busy
                ? TextButton(
                    key: const ValueKey('nk-deposit-add'),
                    onPressed: () => _addDeposit(context, ref, fwdName),
                    child: const Text('Thêm'),
                  )
                : null,
            children: [
              for (final d in l.deposits)
                _DepositRow(
                  key: ValueKey('nk-deposit-${d.id}'),
                  deposit: d,
                  onTap: perms.deposit && !busy && d.held
                      ? () => _returnDeposit(context, ref, d)
                      : null,
                ),
              if (l.deposits.isEmpty)
                const OmniGroupRow(title: 'Lô chưa có cược.', chevron: false),
            ],
          ),
        ],
        const SizedBox(height: OmniGroupSection.gap),
        OmniGroupSection(
          title: 'Lô Kho',
          children: [
            OmniGroupRow(
              key: const ValueKey('nk-lot-open-kho'),
              title: '${Vocab.unitCap} trong lô',
              value: [
                NkFormat.number(l.units),
                if (l.preCount > 0) 'đặt trước ${l.preCount}',
              ].join(' · '),
              // Lô chưa về kho: Hàng của lô (sửa cây, dán Excel — NK-2); đã về:
              // cây trong lô Kho.
              onTap: received
                  ? openKhoLot
                  : () => GoRouter.of(context).pushNamed(
                      ImportRoutes.lotItems,
                      pathParameters: {'lotId': lot.id},
                    ),
            ),
            if (!received && kho != null)
              OmniGroupRow(
                key: const ValueKey('nk-lot-presale'),
                title: 'Mở bán trước',
                value: nkPresaleModes[kho!.presaleMode ?? 'none'] ?? 'Không mở',
                chevron: perms.lotWrite,
                onTap: perms.lotWrite && !busy
                    ? () => showNkPresaleSheet(context, lot: kho!)
                    : null,
              ),
            if (kho != null && (perms.lotFiles || kho!.files.isNotEmpty))
              OmniGroupRow(
                key: const ValueKey('nk-lot-files'),
                title: 'Tệp đính kèm',
                value: kho!.files.isEmpty
                    ? 'Chưa có'
                    : '${kho!.files.length} tệp',
                onTap: () =>
                    nkPushSub<void>(context, ImportRoutes.lotFilesPath),
              ),
            OmniGroupRow(
              key: const ValueKey('nk-lot-history'),
              title: 'Lịch sử',
              onTap: () => nkPushSub<void>(context, ImportRoutes.historyPath),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _addDeposit(
    BuildContext context,
    WidgetRef ref,
    String? holder,
  ) async {
    final next = await showNkDepositAddSheet(
      context,
      lot: lot,
      today: ref.read(nkTodayProvider),
      holder: holder,
    );
    if (next != null) keep(next);
  }

  Future<void> _returnDeposit(
    BuildContext context,
    WidgetRef ref,
    NkDeposit d,
  ) async {
    final next = await showNkDepositReturnSheet(
      context,
      lot: lot,
      deposit: d,
      today: ref.read(nkTodayProvider),
    );
    if (next != null) keep(next);
  }

  /// Tiền hàng (Bản Chính): tiền hàng, đã trả theo invoice / ngoài invoice
  /// ("đã trả / cần trả"; API cũ: một dòng Đã trả), còn phải trả, chi phí vào
  /// giá vốn, tỉ lệ.
  Widget _goods(KhoLotTotals t, KhoLot k, String cur) {
    String fx(num? n) => NkFormat.fx(n ?? 0, cur);
    String of(num? done, num? target) =>
        '${NkFormat.fx(done ?? 0, cur)} / ${fx(target)}';
    final rate = k.closed ? k.closedRate : (k.rate ?? k.appliedRate);
    return OmniGroupSection(
      key: const ValueKey('nk-lot-goods'),
      title: 'Tiền hàng',
      children: [
        OmniGroupRow(title: 'Tiền hàng', value: fx(t.goodsYen), chevron: false),
        if (t.paidInvoiceYen != null) ...[
          OmniGroupRow(
            key: const ValueKey('nk-lot-paid-invoice'),
            title: 'Đã trả theo invoice',
            value: of(t.paidInvoiceYen, t.invoiceTargetYen),
            chevron: false,
          ),
          OmniGroupRow(
            key: const ValueKey('nk-lot-paid-outside'),
            title: 'Đã trả ngoài invoice',
            value: of(t.paidOutsideYen, t.outsideTargetYen),
            chevron: false,
          ),
        ] else
          OmniGroupRow(title: 'Đã trả', value: fx(t.paidYen), chevron: false),
        if (t.dueYen case final d?)
          OmniGroupRow(
            title: d < 0 ? 'Trả trước' : 'Còn phải trả',
            value: fx(d.abs()),
            chevron: false,
          ),
        if ((t.missingYen ?? 0) > 0) ...[
          OmniGroupRow(
            key: const ValueKey('nk-lot-missing-fx'),
            title: 'Hàng báo thiếu',
            value: fx(t.missingYen!),
            chevron: false,
          ),
          if (t.netDueYen case final nd?)
            OmniGroupRow(
              key: const ValueKey('nk-lot-net-due-fx'),
              title: 'Còn nợ ròng',
              value: fx(nd),
              chevron: false,
            ),
        ],
        if (t.costBasisVnd case final v?)
          OmniGroupRow(
            title: 'Chi phí vào giá vốn',
            value: NkFormat.vnd(v),
            chevron: false,
          ),
        if (rate != null)
          OmniGroupRow(
            title: k.closed ? 'Tỉ lệ đã chốt' : 'Tỉ lệ tạm tính',
            value: '${NkFormat.rate(rate)} ${NkFormat.perFx(cur)}',
            chevron: false,
          ),
      ],
    );
  }

  /// Vạch 6 chặng (Bản Chính): "Chặng 4/6 · trễ 17 ngày" trái, chặng kế phải.
  /// Tên chặng đang đứng đã ở góc khối tổng và Hành trình nên không lặp; lô đã
  /// về kho không có vạch (không còn chặng kế).
  Widget _stageBar(BuildContext context, NkLot l, String today) {
    const all = NkStage.values;
    final at = l.stage.index;
    final days = l.lateDays(today);
    final scheme = Theme.of(context).colorScheme;
    final muted = OmniType.caption.copyWith(color: scheme.onSurfaceVariant);
    return Padding(
      key: const ValueKey('nk-lot-stage-bar'),
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          NkStageBar(stage: l.stage, late: days > 0),
          const SizedBox(height: 6),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 12,
            children: [
              Text.rich(
                TextSpan(
                  text: 'Chặng ${at + 1}/${all.length}',
                  children: [
                    if (days > 0)
                      TextSpan(
                        text: ' · trễ $days ngày',
                        style: TextStyle(
                          color: OmniColors.dangerTextOf(context),
                        ),
                      ),
                  ],
                ),
                style: muted,
              ),
              Text('Tiếp: ${all[at + 1].short}', style: muted),
            ],
          ),
        ],
      ),
    );
  }

  /// Còn trả NCC là số chính (artifact); thiếu `kho.cost` thì chặng + việc.
  Widget _hero(NkLot l) {
    final date = l.stage == NkStage.received ? l.receivedAt : l.eta;
    final where = [
      l.stage.short,
      if (date != null) NkFormat.dayMonth(date),
    ].join(' · ');
    final procStat = OmniTotalStat(
      key: const ValueKey('nk-lot-proc'),
      value: '${l.proc.done}/${l.proc.total}',
      label: 'Việc đã xong',
    );
    if (!l.hasMoney) {
      return OmniTotalCard(
        key: const ValueKey('nk-lot-hero'),
        label: 'Chặng',
        trailingLabel: date == null ? null : NkFormat.date(date),
        amount: l.stageLabel,
        stats: [procStat],
      );
    }
    final due = l.dueYen!;
    return OmniTotalCard(
      key: const ValueKey('nk-lot-hero'),
      label: due < 0 ? 'Trả trước NCC' : 'Còn trả NCC',
      trailingLabel: where,
      amount: due == 0 ? 'Đã trả đủ' : NkFormat.fx(due.abs(), l.fxCurrency),
      stats: [
        if (l.goodsYen case final g?)
          OmniTotalStat(
            value: NkFormat.fx(g, l.fxCurrency),
            label: 'Tiền hàng',
          ),
        if (l.rate case final r?)
          OmniTotalStat(value: NkFormat.rate(r), label: 'Tỉ lệ tạm tính'),
        procStat,
      ],
    );
  }

  /// Quy trình gọn (artifact): bước hiện tại + việc còn sót của bước trước
  /// (đỏ "Sót · bước k"); "Cả N bước" mở đủ các bước như trước.
  List<Widget> _proc(List<NkStep> settings, bool w) {
    final l = lot;
    final steps = _stepsOf(settings, l.proc.items);
    final at = steps.indexWhere((s) => s.id == l.proc.currentStep);
    int stepNo(String stepId) => steps.indexWhere((s) => s.id == stepId) + 1;
    Widget row(NkProcItem item) => _ProcRow(
      key: ValueKey('nk-proc-${item.key}'),
      item: item,
      missingStep: l.proc.missing.contains(item.key)
          ? stepNo(item.stepId)
          : null,
      onTap: w && !item.auto
          ? () => write((api) => api.markProc(l.id, item.key, !item.done))
          : null,
    );
    final toggle = TextButton(
      key: const ValueKey('nk-lot-proc-all'),
      onPressed: onAllSteps,
      child: Text(allSteps ? 'Thu gọn' : 'Cả ${steps.length} bước'),
    );
    if (!allSteps) {
      final current = at >= 0 ? steps[at] : null;
      final missing = [
        for (final i in l.proc.items)
          if (l.proc.missing.contains(i.key)) i,
      ];
      final now = [
        for (final i in l.proc.items)
          if (current != null && i.stepId == current.id) i,
      ];
      return [
        OmniGroupSection(
          key: const ValueKey('nk-lot-proc-now'),
          title: current == null
              ? 'Việc theo quy trình · ${l.proc.done}/${l.proc.total}'
              : 'Bước ${at + 1} · ${current.name}',
          trailingTitle: toggle,
          children: [
            for (final i in missing) row(i),
            for (final i in now)
              if (!missing.contains(i)) row(i),
            if (missing.isEmpty && now.isEmpty)
              const OmniGroupRow(
                title: 'Không còn việc ở bước này',
                chevron: false,
              ),
          ],
        ),
      ];
    }
    return [
      for (final (i, step) in steps.indexed) ...[
        if (i > 0) const SizedBox(height: OmniGroupSection.sheetGap),
        OmniGroupSection(
          key: ValueKey('nk-lot-step-${step.id}'),
          title: [
            '${i + 1}. ${step.name}',
            if (step.id == l.proc.currentStep) 'đang ở bước này',
          ].join(' · '),
          trailingTitle: i == 0 ? toggle : null,
          children: [
            for (final item in l.proc.items)
              if (item.stepId == step.id) row(item),
          ],
        ),
      ],
    ];
  }

  /// Bước có việc trên lô, theo thứ tự quy trình; bước không còn trong cài đặt
  /// (đã đổi tên) vẫn hiện bằng mã bước.
  static List<NkStep> _stepsOf(List<NkStep> steps, List<NkProcItem> items) {
    final ids = <String>[];
    for (final i in items) {
      if (!ids.contains(i.stepId)) ids.add(i.stepId);
    }
    return [
      for (final id in ids)
        steps.where((s) => s.id == id).firstOrNull ??
            NkStep(id: id, stage: NkStage.ordered, name: id),
    ];
  }
}

/// Sửa từng dòng của chi tiết lô — mỗi lần chọn là một lần ghi
/// (`PUT /nk/lots/{id}/ship`, tên khoá đúng `NkShipRequest`).
class _Edit {
  _Edit(this.context, this.ref, this.lot, this.write);

  final BuildContext context;
  final WidgetRef ref;
  final NkLot lot;
  final _Write write;

  Future<void> _ship(Map<String, Object?> changes) =>
      write((api) => api.updateShip(lot.id, changes));

  Future<void> stage() async {
    final picked = await showOmniSheet<NkStage>(
      context: context,
      builder: (sheet) => OmniSheetBody(
        header: const OmniSheetHeader(title: 'Đang ở bước'),
        children: [
          OmniGroupSection(
            children: [
              // "Đã về kho" chỉ do Nhận lô của Kho đặt.
              for (final s in NkStage.values)
                if (s != NkStage.received)
                  OmniGroupRow(
                    key: ValueKey('nk-lot-stage-${s.key}'),
                    title: s.labelFor(lot.originJp),
                    selected: s == lot.stage,
                    chevron: false,
                    onTap: () => Navigator.of(sheet).pop(s),
                  ),
            ],
          ),
        ],
      ),
    );
    if (picked != null && picked != lot.stage) {
      await _ship({'stage': picked.key});
    }
  }

  /// Dòng ghép nhiều ô (ETD · ETA · ATA…): chọn ô rồi sửa ô đó.
  Future<void> parts(
    String title,
    List<(String, String, String)> fields,
    List<NkForwarder> fwds,
  ) async {
    final key = await showOmniSheet<String>(
      context: context,
      builder: (sheet) => OmniSheetBody(
        header: OmniSheetHeader(title: title),
        children: [
          OmniGroupSection(
            children: [
              for (final (k, label, value) in fields)
                OmniGroupRow(
                  key: ValueKey('nk-lot-pick-$k'),
                  title: label,
                  value: value,
                  onTap: () => Navigator.of(sheet).pop(k),
                ),
            ],
          ),
        ],
      ),
    );
    if (key == null || !context.mounted) return;
    final label = fields.firstWhere((f) => f.$1 == key).$2;
    switch (key) {
      case 'etd':
        await date('etd', label, lot.etd);
      case 'eta':
        await date('eta', label, lot.eta);
      case 'ata':
        await date('ata', label, lot.ata);
      case 'vessel':
        await text('vessel', label, lot.vessel, maxLength: 120);
      case 'bl':
        await text('bl', label, lot.bl);
      case 'container':
        await text('container', label, lot.container, maxLength: 40);
      case 'seal':
        await text('seal', label, lot.seal, maxLength: 40);
      case 'port':
        await text('port', label, lot.port, maxLength: 80);
      case 'forwarder_id':
        await forwarder(fwds);
    }
  }

  Future<void> date(String key, String label, String? original) async {
    final today = NkFormat.parse(ref.read(nkTodayProvider)) ?? DateTime.now();
    final d = await pickOmniDate(
      context: context,
      initialDate: NkFormat.parse(original) ?? today,
      firstDate: DateTime(today.year - 2),
      lastDate: DateTime(today.year + 2, 12, 31),
      helpText: label,
    );
    if (d == null) return;
    final v = NkFormat.ymd(d);
    if (v != original) await _ship({key: v});
  }

  Future<void> text(
    String key,
    String label,
    String? original, {
    int maxLength = 60,
  }) async {
    final v = await showOmniPrompt(
      context: context,
      title: label,
      confirmLabel: 'Lưu',
      initialValue: original ?? '',
      maxLength: maxLength,
      optional: true,
      fieldKey: ValueKey('nk-lot-input-$key'),
    );
    if (v == null) return;
    final t = v.trim();
    final next = t.isEmpty ? null : t;
    if (next != original) await _ship({key: next});
  }

  Future<void> forwarder(List<NkForwarder> all) async {
    const none = '';
    final current = lot.forwarderId;
    final picked = await showOmniSheet<String>(
      context: context,
      builder: (sheet) => OmniSheetBody(
        header: const OmniSheetHeader(title: 'Đại lý hải quan'),
        children: [
          OmniGroupSection(
            children: [
              for (final f in all)
                if (!f.off || f.id == current)
                  OmniGroupRow(
                    key: ValueKey('nk-lot-fwd-${f.id}'),
                    title: f.name,
                    selected: f.id == current,
                    chevron: false,
                    onTap: () => Navigator.of(sheet).pop(f.id),
                  ),
              OmniGroupRow(
                key: const ValueKey('nk-lot-fwd-none'),
                title: 'Chưa gán',
                selected: current == null,
                chevron: false,
                onTap: () => Navigator.of(sheet).pop(none),
              ),
            ],
          ),
        ],
      ),
    );
    if (picked == null) return;
    final next = picked == none ? null : picked;
    if (next != current) await _ship({'forwarder_id': next});
  }

  /// Dòng có giá trị → chữ xám + ›; trống → "Thêm" màu hành động (sửa được)
  /// hoặc "Chưa có" (chỉ xem).
  Widget valueRow({
    required String key,
    required String title,
    required String value,
    required bool w,
    required VoidCallback onTap,
  }) {
    final empty = value.isEmpty;
    return OmniGroupRow(
      key: ValueKey('nk-lot-$key'),
      title: title,
      value: empty ? (w ? null : 'Chưa có') : value,
      trailing: empty && w ? const NkAddText() : null,
      onTap: w ? onTap : null,
      chevron: w && !empty,
    );
  }
}

/// Một cược: bên giữ · ngày; số tiền; ghi chú / hoàn, trừ; nhãn Chờ hoàn /
/// Đã hoàn (web `dep.status`).
class _DepositRow extends StatelessWidget {
  const _DepositRow({super.key, required this.deposit, required this.onTap});

  final NkDeposit deposit;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final d = deposit;
    final title = [?d.holder, NkFormat.dayMonth(d.date)].join(' · ');
    final sub = d.held
        ? d.note
        : [
            'Hoàn ${NkFormat.vnd(d.returned ?? 0)}',
            if (d.deducted > 0) 'trừ ${NkFormat.vnd(d.deducted)}',
          ].join(' · ');
    final status = d.held ? 'Chờ hoàn' : 'Đã hoàn';
    return OmniGroupRow(
      title: title,
      subtitle: sub,
      chevron: onTap != null,
      onTap: onTap,
      semanticsLabel: [
        'Cược $title',
        NkFormat.vnd(d.amount),
        ?sub,
        status,
      ].join(', '),
      trailing: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            NkFormat.vnd(d.amount),
            style: OmniType.bodyStrong.copyWith(
              color: Theme.of(context).colorScheme.onSurface,
              fontFeatures: OmniType.tabular,
            ),
          ),
          const SizedBox(height: 2),
          OmniStatusLabel(
            label: status,
            tone: d.held ? OmniTone.warning : OmniTone.success,
          ),
        ],
      ),
    );
  }
}

/// Một việc quy trình: ô đánh dấu + tên + dòng nhỏ (tự động / ngày đánh dấu);
/// việc sót của bước trước: "Sót · bước k" đỏ bên phải.
class _ProcRow extends StatelessWidget {
  const _ProcRow({
    super.key,
    required this.item,
    required this.onTap,
    this.missingStep,
  });

  final NkProcItem item;
  final VoidCallback? onTap;
  final int? missingStep;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final done = item.done;
    final at = item.at == null ? null : NkFormat.dayMonth(item.at!);
    final sub = item.auto
        ? ['tự động', ?at].join(' · ')
        : done && at != null
        ? 'đã đánh dấu · $at'
        : null;
    final Color fill;
    final Color border;
    final Color mark;
    if (item.auto) {
      fill = OmniColors.trackOf(context);
      border = OmniColors.trackOf(context);
      mark = scheme.onSurfaceVariant;
    } else if (done) {
      fill = scheme.primary;
      border = scheme.primary;
      mark = scheme.onPrimary;
    } else {
      fill = Colors.transparent;
      border = missingStep != null
          ? OmniColors.dangerTextOf(context)
          : OmniColors.controlBorderOf(context);
      mark = Colors.transparent;
    }
    return OmniGroupRow(
      title: item.doc,
      subtitle: sub,
      chevron: false,
      onTap: onTap,
      semanticsLabel: [
        item.doc,
        done ? 'đã xong' : 'chưa xong',
        if (item.auto) 'tự động từ dữ liệu lô',
        if (missingStep case final n?) 'sót ở bước $n',
      ].join(', '),
      trailing: missingStep == null
          ? null
          : Text(
              'Sót · bước $missingStep',
              style: OmniType.caption.copyWith(
                color: OmniColors.dangerTextOf(context),
                fontWeight: FontWeight.w600,
              ),
            ),
      leading: Container(
        width: 22,
        height: 22,
        decoration: BoxDecoration(
          color: fill,
          border: Border.all(color: border, width: 2),
          borderRadius: const BorderRadius.all(Radius.circular(OmniRadius.xs)),
        ),
        child: done ? Icon(LucideIcons.check, size: 14, color: mark) : null,
      ),
    );
  }
}
