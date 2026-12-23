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
import '../application/kho_providers.dart';
import '../domain/inventory_format.dart';
import '../domain/kho_lot_models.dart';
import '../domain/kho_models.dart';
import '../routes.dart';
import 'widgets/inventory_ui.dart';
import 'widgets/kho_files_ui.dart';
import 'widgets/kho_ui.dart';

part 'kho_lot_widgets.dart';
part 'kho_lot_part_page.dart';
part 'kho_lot_close_sheet.dart';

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
    final perms = ref.watch(khoPermsProvider);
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

    // Header sạch (duyệt 09/12/2026): ⋮ ở thẻ đầu lô.
    final Widget? more = lot != null && canTrack
        ? IconButton(
            key: const ValueKey('kho-lot-more'),
            tooltip: 'Thêm thao tác',
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 44, height: 44),
            onPressed: () => _more(context, lot),
            icon: OmniMoreIcon(
              vertical: true,
              size: OmniIconSize.md,
              color: Theme.of(context).colorScheme.onSurface,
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
      _ => _content(context, ref, lot, perms, more),
    };

    return Scaffold(
      appBar: OmniAppBar(
        title: lot?.code ?? 'Lô hàng',
        subtitle: lot?.supplierName,
        fallbackBack: () =>
            GoRouter.maybeOf(context)?.goNamed(InventoryRoutes.khoLots),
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
    KhoPerms perms,
    Widget? more,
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
          more: more,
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
          more: more,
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
