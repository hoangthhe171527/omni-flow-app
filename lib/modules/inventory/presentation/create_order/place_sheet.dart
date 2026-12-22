import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../design/components/components.dart';
import '../../../../design/tokens/tokens.dart';
import '../../../../security/session/sales_policy.dart';
import '../../../../security/session/session_controller.dart';
import '../../../team/team.dart' show TeamMember, teamMembersProvider;
import '../../application/inventory_providers.dart';
import '../../application/order_draft_sync.dart';
import '../../domain/inventory_format.dart';
import '../widgets/inventory_ui.dart';
import '../widgets/kho_ui.dart';
import 'draft_ui.dart';

/// Mã đặc biệt ghi đơn cho công ty (khớp API `OrderCheckout::COMPANY_OWNER`).
const companyOrderOwner = '__company__';

/// Xem lại lần cuối rồi tạo (artifact app `a1-tao` + Nhóm 1): cảnh báo, chọn
/// Sale bán đơn / Đơn công ty (khi bật `shared`), chỉnh BH từng dòng (khi bật
/// `per_order_line`), các đơn sẽ tạo.
Future<List<DraftPlacedOrder>?> showPlaceSheet(
  BuildContext context,
  OrderDraft draft,
) => showOmniSheet<List<DraftPlacedOrder>>(
  context: context,
  builder: (_) => _PlaceSheet(draft),
);

class _PlaceSheet extends ConsumerStatefulWidget {
  const _PlaceSheet(this.draft);

  final OrderDraft draft;

  @override
  ConsumerState<_PlaceSheet> createState() => _PlaceSheetState();
}

class _PlaceSheetState extends ConsumerState<_PlaceSheet> {
  bool _busy = false;
  String? _ownerId;
  late final Map<String, int?> _lineWarranties = {
    for (final l in widget.draft.fields.lines)
      if (widget.draft.infos[l.key]?.kind != DraftKind.free)
        l.key:
            l.warrantyMonths ??
            widget.draft.infos[l.key]?.defaultWarrantyMonths,
  };

  @override
  void initState() {
    super.initState();
    _ownerId = ref.read(sessionProvider).user?.id;
  }

  Future<void> _pickWarranty(String lineKey, String label) async {
    final current = _lineWarranties[lineKey];
    final next = await _showWarrantyPickerSheet(
      context,
      label: label,
      initialMonths: current,
    );
    if (next == null || !mounted) return;
    setState(() => _lineWarranties[lineKey] = next);
  }

  Future<void> _place() async {
    if (_busy) return;
    final policy = ref.read(salesPolicyProvider);
    setState(() => _busy = true);
    final navigator = Navigator.of(context);
    try {
      final orders = await ref
          .read(orderDraftProvider.notifier)
          .place(
            owner: policy.isSharedCustomerPool ? _ownerId : null,
            lineWarranties: policy.isPerOrderLineWarranty
                ? _lineWarranties
                : null,
          );
      if (mounted) navigator.pop(orders);
    } catch (e) {
      if (!mounted) return;
      InvUi.toast(context, InvUi.error(e));
      navigator.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.draft;
    final f = d.fields;
    final n = d.groups.length;
    final approve = ref.watch(accessProvider).can('orders.approve');
    final policy = ref.watch(salesPolicyProvider);
    final label = DraftUi.placeLabel(n, approve: approve);
    final warnings = DraftUi.warnings(d);
    final lines = {for (final l in f.lines) l.key: l};
    final hold = holdOf(policy, f, ref.watch(inventoryTodayProvider));
    final deposit = f.deposit;
    final account = deposit == null
        ? null
        : ref
              .watch(orderMoneyAccountsProvider)
              .valueOrNull
              ?.where((a) => a.id == deposit.accountId)
              .firstOrNull;
    final members = policy.isSharedCustomerPool
        ? (ref.watch(teamMembersProvider).valueOrNull ?? const <TeamMember>[])
        : const <TeamMember>[];
    final me = ref.watch(sessionProvider).user;

    return PopScope(
      canPop: !_busy,
      child: OmniSheetBody(
        header: OmniSheetHeader(title: label, subtitle: d.customer?.name),
        footer: FilledButton(
          key: const ValueKey('place-confirm'),
          onPressed: _busy ? null : _place,
          child: _busy
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator.adaptive(strokeWidth: 2),
                )
              : Text('$label · ${KhoUi.vnd(d.totals.total)}'),
        ),
        children: [
          if (warnings.isNotEmpty)
            OmniBanner(
              key: const ValueKey('place-warnings'),
              tone: OmniBannerTone.warning,
              message: warnings.join('\n'),
            ),
          if (policy.isSharedCustomerPool)
            _SellerPickerSection(
              members: members,
              meId: me?.id,
              meName: me?.fullName,
              selectedOwnerId: _ownerId,
              canCompanyOrder: approve,
              onSelect: (id) => setState(() => _ownerId = id),
            ),
          for (final (i, g) in d.groups.indexed)
            OmniGroupSection(
              key: ValueKey('place-group-${g.lot?.id ?? 'stock'}'),
              title: n > 1
                  ? 'Đơn ${i + 1} · ${DraftUi.group(g.lot)}'
                  : DraftUi.group(g.lot),
              dividerIndent: OmniSpacing.lg,
              children: [
                for (final k in g.keys)
                  if ((lines[k], d.infos[k]) case (final l?, final info?))
                    OmniMoneyRow(
                      title: info.label,
                      amount: KhoUi.vnd(info.price * l.count),
                      subtitle: _lineSubtitle(
                        info: info,
                        count: l.count,
                        showWarranty:
                            policy.isPerOrderLineWarranty &&
                            info.kind != DraftKind.free,
                        warrantyMonths: _lineWarranties[k],
                        onTapWarranty: () => _pickWarranty(k, info.label),
                      ),
                    ),
                if (g.vat > 0)
                  OmniGroupRow(title: 'VAT', value: KhoUi.vnd(g.vat)),
                OmniGroupRow(title: 'Tổng', value: KhoUi.vnd(g.total)),
                if (g.deposit > 0)
                  OmniGroupRow(title: 'Cọc', value: KhoUi.vnd(g.deposit)),
              ],
            ),
          OmniGroupSection(
            dividerIndent: 14,
            children: [
              OmniGroupRow(
                title: 'Hẹn giao',
                value: f.deliverOn == null
                    ? 'Chưa hẹn'
                    : InventoryFormat.dmy(f.deliverOn),
              ),
              if (hold.shown && hold.value != null)
                OmniGroupRow(
                  title: 'Giữ hàng đến',
                  value: InventoryFormat.dmy(
                    InventoryFormat.isoDay(hold.value!),
                  ),
                ),
              if (deposit != null)
                OmniGroupRow(
                  title: 'Cọc ${InventoryFormat.dmy(deposit.paidOn)}',
                  value: account?.name ?? 'Chưa chọn tài khoản',
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget? _lineSubtitle({
    required DraftLineInfo info,
    required int count,
    required bool showWarranty,
    required int? warrantyMonths,
    required VoidCallback onTapWarranty,
  }) {
    final base = [
      ?info.serial,
      if (count > 1) '$count × ${KhoUi.vnd(info.price)}',
    ].join(' · ');
    if (!showWarranty) {
      return base.isEmpty ? null : Text(base);
    }
    final scheme = Theme.of(context).colorScheme;
    final bhText = warrantyMonths == null
        ? 'Chưa đặt BH'
        : 'BH $warrantyMonths tháng';
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: OmniSpacing.xs + 2,
      runSpacing: OmniSpacing.xxs,
      children: [
        if (base.isNotEmpty) Text(base),
        InkWell(
          borderRadius: OmniRadius.smAll,
          onTap: onTapWarranty,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  bhText,
                  style: OmniType.micro.copyWith(
                    fontWeight: FontWeight.w600,
                    color: scheme.primary,
                  ),
                ),
                Icon(
                  LucideIcons.chevronDown,
                  size: OmniIconSize.xs,
                  color: scheme.primary,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _SellerPickerSection extends StatelessWidget {
  const _SellerPickerSection({
    required this.members,
    required this.meId,
    required this.meName,
    required this.selectedOwnerId,
    required this.canCompanyOrder,
    required this.onSelect,
  });

  final List<TeamMember> members;
  final String? meId;
  final String? meName;
  final String? selectedOwnerId;
  final bool canCompanyOrder;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    final options = <({String id, String label})>[
      if (members.isNotEmpty)
        for (final m in members) (id: m.userId, label: m.name)
      else if (meId != null && meId!.isNotEmpty)
        (id: meId!, label: meName ?? 'Tôi'),
      if (canCompanyOrder) (id: companyOrderOwner, label: 'Đơn công ty'),
    ];
    if (options.isEmpty) return const SizedBox.shrink();

    return OmniGroupSection(
      key: const ValueKey('place-seller-section'),
      title: 'Sale bán đơn này',
      children: [
        Padding(
          padding: const EdgeInsets.all(OmniSpacing.md),
          child: Wrap(
            spacing: OmniSpacing.sm,
            runSpacing: OmniSpacing.sm,
            children: [
              for (final opt in options)
                OmniChoicePill(
                  key: ValueKey('place-seller-${opt.id}'),
                  label: opt.label,
                  selected: selectedOwnerId == opt.id,
                  onTap: () => onSelect(opt.id),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

Future<int?> _showWarrantyPickerSheet(
  BuildContext context, {
  required String label,
  required int? initialMonths,
}) => showOmniSheet<int>(
  context: context,
  builder: (sheet) =>
      _WarrantyPickerBody(label: label, initialMonths: initialMonths),
);

class _WarrantyPickerBody extends StatefulWidget {
  const _WarrantyPickerBody({required this.label, this.initialMonths});

  final String label;
  final int? initialMonths;

  @override
  State<_WarrantyPickerBody> createState() => _WarrantyPickerBodyState();
}

class _WarrantyPickerBodyState extends State<_WarrantyPickerBody> {
  static const _presets = [0, 3, 6, 12, 24];
  late final _ctrl = TextEditingController(
    text: widget.initialMonths == null ? '' : '${widget.initialMonths}',
  );

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _apply(int months) => Navigator.of(context).pop(months.clamp(0, 120));

  @override
  Widget build(BuildContext context) {
    final parsed = int.tryParse(_ctrl.text.trim());
    return OmniSheetBody(
      semanticsLabel: 'Chọn bảo hành',
      header: OmniSheetHeader(
        title: 'Bảo hành (tháng)',
        subtitle: widget.label,
      ),
      footer: FilledButton(
        key: const ValueKey('warranty-apply'),
        onPressed: parsed == null ? null : () => _apply(parsed),
        child: const Text('Áp dụng'),
      ),
      children: [
        Wrap(
          spacing: OmniSpacing.sm,
          runSpacing: OmniSpacing.sm,
          children: [
            for (final m in _presets)
              OmniChoicePill(
                label: m == 0 ? 'Không BH' : '$m tháng',
                selected: parsed == m,
                onTap: () => setState(() => _ctrl.text = '$m'),
              ),
          ],
        ),
        const SizedBox(height: OmniSpacing.md),
        TextField(
          key: const ValueKey('warranty-input'),
          controller: _ctrl,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: 'Số tháng tuỳ ý (0–120)',
          ),
          onChanged: (_) => setState(() {}),
        ),
      ],
    );
  }
}

/// "Đơn này đã tạo ở máy khác" (artifact app `d4-da-tao`). Trả các đơn để mở;
/// null = soạn đơn mới.
Future<List<DraftPlacedOrder>?> showPlacedElsewhereSheet(
  BuildContext context,
  List<DraftPlacedOrder> orders,
) => showOmniSheet<List<DraftPlacedOrder>>(
  context: context,
  builder: (sheet) => OmniSheetBody(
    header: const OmniSheetHeader(title: 'Đơn này đã tạo ở máy khác'),
    footer: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FilledButton(
          key: const ValueKey('placed-view'),
          onPressed: () => Navigator.of(sheet).pop(orders),
          child: const Text('Xem đơn'),
        ),
        TextButton(
          key: const ValueKey('placed-new'),
          onPressed: () => Navigator.of(sheet).pop(),
          child: const Text('Soạn đơn mới'),
        ),
      ],
    ),
    children: [
      OmniGroupSection(
        dividerIndent: 16,
        children: [
          for (final o in orders)
            OmniMoneyRow(
              title: o.code,
              amount: KhoUi.vnd(o.value),
              subtitle: o.waiting ? const Text('Chờ duyệt') : null,
              onTap: () => Navigator.of(sheet).pop([o]),
            ),
        ],
      ),
    ],
  ),
);
