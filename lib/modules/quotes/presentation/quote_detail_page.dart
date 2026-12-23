import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/domain/item_specs.dart';
import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/error/app_exception.dart';
import '../../../core/nav/shell_bar_inset.dart';
import '../../../core/utils/formatters.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../../security/session/session_controller.dart';
import '../../customers/customers.dart';
import '../../inventory/inventory.dart';
import '../../orders/orders.dart';
import '../application/quotes_providers.dart';
import '../domain/quote.dart';
import '../routes.dart';
import 'print/quote_print_page.dart';
import 'widgets/quote_sheets.dart';
import 'widgets/quote_ui.dart';

part 'quote_detail_actions.dart';

/// Chi tiết báo giá (artifact Bản Chính app › Chi tiết báo giá, duyệt
/// 16/12/2026): trạng thái + ⋮, băng món không còn bán, hàng, tổng cộng, thời
/// hạn; nút đáy theo trạng thái (Gửi khách → Chuyển thành đơn → Mở đơn; hết hạn thì Gia
/// hạn, từ chối thì Soạn lại). Đã có đơn thì chỉ xem, in, sao bản mới.
class QuoteDetailPage extends ConsumerStatefulWidget {
  const QuoteDetailPage({super.key, required this.quoteId});

  final String quoteId;

  @override
  ConsumerState<QuoteDetailPage> createState() => _QuoteDetailPageState();
}

class _QuoteDetailPageState extends ConsumerState<QuoteDetailPage> {
  /// Đang ghi: khoá nút đáy + ⋮ để không gửi hai lần.
  bool _busy = false;

  void _setBusy(bool v) => setState(() => _busy = v);

  @override
  Widget build(BuildContext context) {
    final provider = quoteProvider(widget.quoteId);
    final res = ref.watch(provider);
    final q = res.valueOrNull;
    final dock = q == null ? null : _dock(q);
    final body = switch (res) {
      AsyncValue(:final error?) when q == null => [
        OmniErrorView(
          error: InvUi.error(error),
          onRetry: () => ref.invalidate(provider),
        ),
      ],
      _ when q == null => [const InvSkeleton(count: 4, height: 64)],
      _ => _content(q),
    };
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: OmniAppBar(
        title: q == null
            ? 'Báo giá'
            : q.customerName.isEmpty
            ? q.no
            : q.customerName,
        subtitle: q != null && q.customerName.isNotEmpty ? q.no : null,
        showAccount: false,
        fallbackBack: () =>
            GoRouter.maybeOf(context)?.go(QuotesRoutes.listPath),
      ),
      body: OmniDockLayer(
        dock: dock,
        body: RefreshIndicator(
          onRefresh: () => ref.refresh(provider.future),
          child: ListView(
            padding: EdgeInsets.fromLTRB(
              16,
              8,
              16,
              dock == null
                  ? ShellBarInset.coveredBottom(context) + 24
                  : OmniDockLayer.listBottom(context),
            ),
            children: [
              for (final (i, w) in body.indexed) ...[
                if (i > 0) const SizedBox(height: OmniGroupSection.gap),
                w,
              ],
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _content(Quote q) {
    final can = ref.watch(quoteAccessProvider);
    final today = ref.watch(inventoryTodayProvider);
    final edit = q.editable && can.update;
    final customerId = q.customerId;
    final phone = customerId == null
        ? ''
        : ref.watch(customerProvider(customerId)).valueOrNull?.phone ?? '';
    final created = q.createdAt;
    final until = q.validUntil;
    final gone = q.editable || q.status == QuoteStatus.accepted
        ? q.gone
        : const <QuoteLine>[];
    final danger = TextStyle(color: OmniColors.dangerTextOf(context));

    return [
      OmniRowActions.trail(
        Align(
          alignment: Alignment.centerLeft,
          child: QuoteUi.status(q.status, key: const ValueKey('quote-status')),
        ),
        [
          Builder(
            builder: (btn) => IconButton(
              key: const ValueKey('quote-more'),
              tooltip: 'Thêm',
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints.tightFor(width: 44, height: 44),
              onPressed: _busy ? null : () => _more(btn, q),
              icon: OmniMoreIcon(
                vertical: true,
                size: OmniIconSize.md,
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
          ),
        ],
      ),
      if (!q.hasOrder && gone.isNotEmpty)
        OmniBanner(
          key: const ValueKey('quote-gone'),
          tone: OmniBannerTone.danger,
          message:
              '${gone.length} món không còn bán. Đổi món khác hoặc bỏ để lên đơn.',
        ),
      if (q.status == QuoteStatus.rejected && q.rejectedReason != null)
        OmniBanner(
          key: const ValueKey('quote-rejected'),
          title: 'Khách từ chối',
          message: q.rejectedReason!,
        ),
      if (q.lines.isNotEmpty || edit)
        OmniGroupSection(
          key: const ValueKey('quote-lines'),
          title: q.lines.isEmpty ? 'Hàng' : 'Hàng · ${q.lines.length}',
          dividerIndent: 16,
          children: [
            for (final (i, l) in q.lines.indexed)
              OmniMoneyRow(
                key: ValueKey('quote-line-$i'),
                title: l.name,
                amount: QuoteUi.vnd(l.amount),
                subtitleMaxLines: 4,
                subtitle: _lineNote(l, danger, showStock: !q.hasOrder),
                onTap: edit && !_busy ? () => _editLine(q, i) : null,
              ),
            if (edit)
              OmniGroupRow.add(
                key: const ValueKey('quote-line-add'),
                title: 'Thêm ${Vocab.goods}',
                onTap: _busy ? () {} : () => _addUnits(q),
              ),
          ],
        ),
      OmniGroupSection(
        key: const ValueKey('quote-total'),
        title: 'Tổng cộng',
        children: [
          if (QuoteUi.priceMode(q.priceMode) case final mode?)
            OmniGroupRow(title: 'Bảng giá', value: mode),
          if (q.vatAmount > 0) ...[
            OmniGroupRow(title: 'Tiền hàng', value: QuoteUi.vnd(q.goods)),
            OmniGroupRow(
              title: RegExp(r'^\d+$').hasMatch(q.vatMode)
                  ? 'VAT ${q.vatMode}%'
                  : 'VAT',
              value: QuoteUi.vnd(q.vatAmount),
            ),
          ],
          OmniGroupRow(
            title: 'Tổng thanh toán',
            trailing: Text(
              QuoteUi.vnd(q.total),
              key: const ValueKey('quote-total-amount'),
              style: OmniType.body.copyWith(
                fontWeight: FontWeight.w700,
                fontFeatures: OmniType.tabular,
              ),
            ),
          ),
        ],
      ),
      OmniGroupSection(
        key: const ValueKey('quote-info'),
        title: 'Báo giá',
        children: [
          if (created != null)
            OmniGroupRow(title: 'Ngày lập', value: Formatters.date(created)),
          if (until != null)
            OmniGroupRow(
              key: const ValueKey('quote-valid'),
              title: 'Có giá trị đến',
              subtitle: q.left(today),
              value: Formatters.date(until),
              onTap: edit && !_busy ? () => _pickValid(q) : null,
            ),
          if (customerId != null)
            OmniGroupRow(
              key: const ValueKey('quote-customer'),
              title: 'Khách',
              value: phone.isEmpty ? 'Mở hồ sơ' : phone,
              onTap: () => GoRouter.maybeOf(context)?.pushNamed(
                CustomerRoutes.detail,
                pathParameters: {'id': customerId},
              ),
            ),
          if (q.note case final note?)
            OmniGroupRow(title: 'Ghi chú', subtitle: note),
        ],
      ),
    ];
  }

  Widget? _lineNote(QuoteLine l, TextStyle danger, {required bool showStock}) {
    final gone = showStock ? l.goneText : null;
    final specs = itemOrderSpec(l.specs);
    final first = [
      ?l.serial,
      if (specs.isNotEmpty) specs,
      if (l.qty > 1) '${l.qty} × ${QuoteUi.vnd(l.unitPrice)}',
    ].join(' · ');
    if (first.isEmpty && gone == null) return null;
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(text: first),
          if (gone != null)
            TextSpan(text: '${first.isEmpty ? '' : '\n'}$gone', style: danger),
        ],
      ),
    );
  }

  /// Nút đáy: một việc chính theo trạng thái; không có quyền thì không hiện.
  OmniBottomDock? _dock(Quote q) {
    final can = ref.watch(quoteAccessProvider);
    final canSell = ref.watch(inventoryPermsProvider).sell;
    final (String label, String key, VoidCallback? onTap)? main = q.hasOrder
        ? (can.orders
              ? (
                  'Mở ${q.orderCode ?? 'đơn hàng'}',
                  'quote-open-order',
                  () => _openOrder(q.orderId!),
                )
              : null)
        : switch (q.status) {
            QuoteStatus.draft => ('Gửi khách', 'quote-send', () => _print(q)),
            QuoteStatus.sent || QuoteStatus.accepted
                when can.answer && canSell =>
              ('Chuyển thành đơn', 'quote-convert', () => _convert(q)),
            QuoteStatus.expired when can.update => (
              'Gia hạn 7 ngày',
              'quote-renew',
              () =>
                  _setValid(q, quoteRenewDay(ref.read(inventoryTodayProvider))),
            ),
            QuoteStatus.rejected when can.create => (
              'Soạn lại',
              'quote-redo',
              () => _copy(q),
            ),
            _ => null,
          };
    if (main == null) return null;
    final (label, key, onTap) = main;
    return OmniBottomDock(
      key: const ValueKey('quote-dock'),
      action: FilledButton(
        key: ValueKey(key),
        onPressed: _busy ? null : onTap,
        child: Text(label),
      ),
    );
  }

  void _openOrder(String orderId) => GoRouter.maybeOf(
    context,
  )?.pushNamed(OrdersRoutes.detail, pathParameters: {'orderId': orderId});
}
