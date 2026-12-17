import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/nav/shell_bar_inset.dart';
import '../../../core/utils/formatters.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../../security/session/session_controller.dart';
import '../../customers/customers.dart';
import '../../inventory/inventory.dart';
import '../../orders/routes.dart';
import '../../tasks/routes.dart';
import '../../tasks/tasks.dart';
import '../application/warranty_providers.dart';
import '../domain/warranty.dart';
import '../routes.dart';
import 'widgets/claim_sheets.dart';
import 'widgets/warranty_ui.dart';

/// Chi tiết yêu cầu bảo hành (artifact đợt 4, duyệt 17/12/2026): lỗi khách
/// báo, thợ + hẹn, phí thợ và tiền thu khách, nhật ký; nút đáy theo trạng thái.
class ClaimPage extends ConsumerWidget {
  const ClaimPage({super.key, required this.claimId});

  final String claimId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = warrantyClaimProvider(claimId);
    final res = ref.watch(provider);
    final c = res.valueOrNull;
    final dock = c == null ? null : _dock(context, c);
    final body = c != null
        ? _content(context, ref, c)
        : [
            if (res.hasError)
              OmniErrorView(
                error: InvUi.error(res.error!),
                onRetry: () => ref.invalidate(provider),
              )
            else
              const InvSkeleton(count: 4, height: 64),
          ];
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: OmniAppBar(
        title: c?.code ?? 'Bảo hành',
        showAccount: false,
        fallbackBack: () =>
            GoRouter.maybeOf(context)?.go(WarrantyRoutes.listPath),
      ),
      body: OmniDockLayer(
        dock: dock,
        body: RefreshIndicator(
          onRefresh: () => ref.refresh(provider.future),
          child: ListView(
            key: const ValueKey('claim-scroll'),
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

  List<Widget> _content(
    BuildContext context,
    WidgetRef ref,
    WarrantyClaimDetail c,
  ) {
    final today = ref.watch(inventoryTodayProvider);
    final due = c.dueOn;
    return [
      if (c.late && due != null)
        OmniBanner(
          key: const ValueKey('claim-late'),
          tone: OmniBannerTone.danger,
          message:
              'Quá hẹn ${WarrantyUi.date(due)}, ${WarrantyUi.due(due, today).toLowerCase()}',
        ),
      _Head(c),
      ?_actions(context, ref, c),
      OmniGroupSection(
        title: 'Lỗi khách báo',
        dividerIndent: 14,
        children: [
          _Paragraph(c.description),
          for (final f in c.files)
            KhoFileRow(file: f, onTap: () => _openFile(context, c, f)),
        ],
      ),
      if (c.result case final text?)
        OmniGroupSection(
          title: 'Kết quả',
          trailingTitle: _HeadNote('Xong ${WarrantyUi.date(c.closedOn)}'),
          children: [_Paragraph(text)],
        ),
      if (c.status == ClaimStatus.rejected)
        OmniGroupSection(
          title: 'Lý do từ chối',
          trailingTitle: _HeadNote(WarrantyUi.date(c.closedOn)),
          children: [_Paragraph(c.rejectReason ?? '—')],
        ),
      OmniGroupSection(
        key: const ValueKey('claim-work'),
        title: 'Xử lý',
        dividerIndent: 14,
        children: [
          OmniGroupRow(title: 'Thợ', value: c.assigneeName ?? 'Chưa giao'),
          OmniGroupRow(
            title: 'Hẹn xong',
            value: due == null ? 'Chưa hẹn' : WarrantyUi.date(due),
          ),
          if (c.fee case final fee?)
            _moneyRow(
              key: const ValueKey('claim-fee-row'),
              title: 'Phí trả thợ',
              amount: fee,
              due: c.feeDue,
              paid: c.feePaid,
              yes: 'Đã trả',
              no: 'Chưa trả',
            ),
          if (c.inWarranty)
            const OmniGroupRow(
              title: 'Thu khách',
              value: 'Không thu, còn bảo hành',
            )
          else
            _moneyRow(
              key: const ValueKey('claim-charge-row'),
              title: 'Thu khách',
              amount: c.charge,
              due: c.chargeDue,
              paid: c.chargePaid,
              yes: 'Đã thu',
              no: 'Chưa thu',
            ),
        ],
      ),
      _UnitAndCustomer(c),
      if (c.events.isNotEmpty)
        OmniGroupSection(
          key: const ValueKey('claim-log'),
          title: 'Nhật ký',
          dividerIndent: 14,
          children: [for (final e in c.events) _event(e)],
        ),
    ];
  }

  /// Số tiền, kèm đã trả ngày nào vào đâu hoặc còn nợ.
  static Widget _moneyRow({
    required Key key,
    required String title,
    required int amount,
    required int due,
    required ClaimPaid? paid,
    required String yes,
    required String no,
  }) => OmniMoneyRow(
    key: key,
    title: title,
    amount: InvUi.vnd(amount),
    subtitle: paid == null
        ? null
        : Text([WarrantyUi.date(paid.date), ?paid.accountName].join(', ')),
    subtitleMaxLines: 2,
    status: paid != null
        ? OmniStatusLabel(label: yes, tone: OmniTone.success)
        : due > 0
        ? OmniStatusLabel(label: no, tone: OmniTone.warning)
        : null,
  );

  static Widget _event(ClaimEvent e) {
    final amount = e.amount;
    final at = e.at;
    final due = e.dueOn;
    return OmniMoneyRow(
      title: e.label,
      amount: amount == null || amount <= 0 ? null : InvUi.vnd(amount),
      subtitle: Text(
        [
          [
            ?e.assigneeName,
            if (due != null) 'hẹn ${WarrantyUi.date(due)}',
          ].join(', '),
          e.note ?? '',
          [
            if (at != null) '${Formatters.date(at)} ${Formatters.time(at)}',
            ?e.byName,
          ].join(' · '),
        ].where((s) => s.isNotEmpty).join('\n'),
      ),
      subtitleMaxLines: 20,
    );
  }

  void _openFile(BuildContext context, WarrantyClaimDetail c, KhoFile f) {
    if (!f.isImage) {
      openKhoFile(context, f);
      return;
    }
    final images = [
      for (final i in c.files)
        if (i.isImage) i,
    ];
    openOmniImageViewer(
      context,
      images: [
        for (final i in images)
          OmniViewerImage(url: i.resolvedUrl, name: i.name),
      ],
      initialIndex: images.indexOf(f),
    );
  }

  static Widget? _actions(
    BuildContext context,
    WidgetRef ref,
    WarrantyClaimDetail c,
  ) {
    final phone = c.customerPhone?.trim() ?? '';
    final name = c.customerName;
    void sheet(ClaimCommand command) => showClaimSheet(context, c, command);
    final buttons = [
      if (phone.isNotEmpty)
        OmniActTile(
          key: const ValueKey('claim-call'),
          icon: LucideIcons.phone,
          label: 'Gọi khách',
          onTap: () => callPhone(context, phone),
        ),
      if (name != null && ref.watch(taskAccessProvider).canCreate)
        OmniActTile(
          key: const ValueKey('claim-remind'),
          icon: LucideIcons.calendarClock,
          label: 'Nhắc hẹn',
          onTap: () => GoRouter.maybeOf(context)?.pushNamed(
            TaskRoutes.create,
            extra: CreateTaskArgs(initialTitle: 'Liên hệ $name'),
          ),
        ),
      if (c.status == ClaimStatus.inProgress && c.can.assign)
        OmniActTile(
          key: const ValueKey('claim-reassign'),
          icon: LucideIcons.userCog,
          label: 'Hẹn lại',
          onTap: () => sheet(ClaimCommand.assign),
        ),
      if (c.can.reject)
        OmniActTile(
          key: const ValueKey('claim-reject'),
          icon: LucideIcons.circleX,
          label: 'Từ chối',
          onTap: () => sheet(ClaimCommand.reject),
        ),
      // Còn tiền phải thu / trả thì nút đáy dành cho tiền.
      if (c.can.reopen && (c.can.collect || c.can.payFee))
        OmniActTile(
          key: const ValueKey('claim-reopen'),
          icon: LucideIcons.rotateCcw,
          label: 'Mở lại',
          onTap: () => sheet(ClaimCommand.reopen),
        ),
    ];
    return buttons.isEmpty ? null : OmniActRow(buttons: buttons);
  }

  static OmniBottomDock? _dock(BuildContext context, WarrantyClaimDetail c) {
    Widget button(ClaimCommand command, String label, {bool main = true}) {
      void open() => showClaimSheet(context, c, command);
      final key = ValueKey('claim-do-${command.name}');
      return main
          ? FilledButton(key: key, onPressed: open, child: Text(label))
          : OutlinedButton(key: key, onPressed: open, child: Text(label));
    }

    final can = c.can;
    final action = c.status == ClaimStatus.fresh && can.assign
        ? button(ClaimCommand.assign, 'Nhận xử lý')
        : can.complete
        ? button(ClaimCommand.complete, 'Hoàn tất')
        : can.collect && can.payFee
        ? Row(
            children: [
              Expanded(
                child: button(ClaimCommand.payFee, 'Trả thợ', main: false),
              ),
              const SizedBox(width: 10),
              Expanded(child: button(ClaimCommand.collect, 'Thu tiền')),
            ],
          )
        : can.collect
        ? button(ClaimCommand.collect, 'Thu tiền')
        : can.payFee
        ? button(ClaimCommand.payFee, 'Trả thợ')
        : can.reopen
        ? button(ClaimCommand.reopen, 'Mở lại', main: false)
        : null;
    return action == null
        ? null
        : OmniBottomDock(
            key: const ValueKey('claim-dock'),
            action: OmniTintedButtons(child: action),
          );
  }
}

class _UnitAndCustomer extends ConsumerWidget {
  const _UnitAndCustomer(this.c);

  final WarrantyClaimDetail c;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final policy = ref.watch(accessProvider);
    VoidCallback? to(String route, String param, String? id, bool allowed) =>
        id == null || !allowed
        ? null
        : () => GoRouter.maybeOf(
            context,
          )?.pushNamed(route, pathParameters: {param: id});
    return OmniGroupSection(
      title: '${Vocab.unitCap} và khách',
      dividerIndent: 14,
      children: [
        OmniGroupRow(
          title: 'Bảo hành đến',
          value: WarrantyUi.date(c.unitUntil),
        ),
        if (c.serial case final serial?)
          OmniGroupRow(
            title: 'Số serial',
            value: serial,
            onTap: to(
              InventoryRoutes.khoUnit,
              'unitId',
              c.unitId,
              policy.can(InventoryPermissions.read),
            ),
          ),
        if (c.orderCode case final code?)
          OmniGroupRow(
            key: const ValueKey('claim-order'),
            title: 'Đơn hàng',
            value: code,
            onTap: to(
              OrdersRoutes.detail,
              'orderId',
              c.orderId,
              policy.can('orders.read'),
            ),
          ),
        if (c.customerName case final name?)
          OmniGroupRow(
            title: 'Khách hàng',
            value: name,
            onTap: to(
              CustomerRoutes.detail,
              'id',
              c.customerId,
              ref.watch(customerAccessProvider).canRead,
            ),
          ),
        if (c.customerAddress case final address?)
          OmniGroupRow(title: 'Địa chỉ', subtitle: address),
      ],
    );
  }
}

/// Cây · serial · khách + nhãn trạng thái.
class _Head extends StatelessWidget {
  const _Head(this.c);

  final WarrantyClaimDetail c;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final who = [?c.serial, ?c.customerName].join(' · ');
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            c.unitLabel,
            style: OmniType.title.copyWith(color: scheme.onSurface),
          ),
          if (who.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                who,
                style: OmniType.body.copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              WarrantyUi.claim(c, key: const ValueKey('claim-status')),
              OmniStatusLabel(
                label: c.inWarranty ? 'Còn bảo hành' : 'Hết bảo hành',
                tone: c.inWarranty ? OmniTone.success : OmniTone.neutral,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _HeadNote extends StatelessWidget {
  const _HeadNote(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: OmniType.caption.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    ),
  );
}

class _Paragraph extends StatelessWidget {
  const _Paragraph(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    child: Text(
      text,
      style: OmniType.body.copyWith(
        color: Theme.of(context).colorScheme.onSurface,
      ),
    ),
  );
}
