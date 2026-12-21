import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/error/app_exception.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../team/team.dart' show TeamMember, teamMembersProvider;
import '../application/kho_catalog_providers.dart';
import '../application/kho_providers.dart';
import '../application/kho_report_providers.dart';
import '../domain/kho_models.dart';
import '../routes.dart';
import 'widgets/inventory_ui.dart';
import 'widgets/kho_catalog_ui.dart';
import 'widgets/kho_ui.dart';
import 'widgets/kho_report_ui.dart';

/// Danh sách kho (KHO-7, artifact kho-warehouses + kho-wh-edit + kho-wh-more
/// + kho-wh-sellers + kho-confirm-del2; web `warehouses-page.tsx`): mỗi kho
/// một dòng — tên, giá vốn tồn (cây + hàng mới, `kho.cost`), số cây · số chiếc
/// · địa chỉ, trạng thái. Người có `kho.settings`: khay "Thêm kho", chạm kho mở
/// Thao tác (Sửa tên và địa chỉ · Ngừng dùng / Dùng lại · Xoá kho). Kho mặc
/// định không ngừng / xoá được; kho còn hàng không ngừng dùng / xoá được (như
/// API `KhoSetup`, 422 khi lệch). Từ 2 kho đang dùng: người bán × kho.
class KhoWarehousesPage extends ConsumerWidget {
  const KhoWarehousesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final perms = ref.watch(khoPermsProvider);
    final settings = ref.watch(khoSettingsPermProvider);
    final appBar = khoReportAppBar(
      context,
      title: 'Danh sách kho',
      routeName: InventoryRoutes.khoWarehouses,
    );
    if (!perms.read) {
      return Scaffold(
        appBar: appBar,
        body: const OmniEmptyState(
          key: ValueKey('kho-wh-denied'),
          icon: LucideIcons.lock,
          tone: OmniEmptyTone.neutral,
          title: 'Chưa có quyền xem Kho',
          message: 'Quản trị cấp quyền ở Cài đặt › Vai trò.',
        ),
      );
    }
    final res = ref.watch(khoWarehousesProvider);
    final list = res.valueOrNull;
    final stats = ref.watch(khoStatsProvider).valueOrNull;
    final active = [
      for (final w in list ?? const <KhoWarehouse>[])
        if (!w.off) w,
    ];

    final dock = settings
        ? OmniBottomDock(
            key: const ValueKey('kho-wh-dock'),
            action: FilledButton(
              key: const ValueKey('kho-wh-add'),
              onPressed: () => showKhoWarehouseEdit(context),
              child: const Text('Thêm kho', maxLines: 1),
            ),
          )
        : null;

    final Widget content = switch (res) {
      AsyncValue(:final error?) when list == null => OmniErrorView(
        error: error,
        onRetry: () => ref.invalidate(khoWarehousesProvider),
      ),
      _ when list == null => const InvSkeleton(count: 3, height: 64),
      _ => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OmniGroupSection(
            key: const ValueKey('kho-wh-list'),
            dividerIndent: 16,
            children: [
              for (final w in list)
                _WarehouseRow(
                  w: w,
                  stat: stats?.statOf(w.id),
                  cost: perms.cost,
                  onTap: settings
                      ? () => _more(context, ref, w, stats?.statOf(w.id))
                      : null,
                ),
            ],
          ),
          if (settings && active.length >= 2) ...[
            const SizedBox(height: OmniGroupSection.gap),
            const _TransferConfirm(),
            const SizedBox(height: OmniGroupSection.gap),
            _Sellers(warehouses: active),
          ],
        ],
      ),
    };

    return Scaffold(
      appBar: appBar,
      body: OmniDockLayer(
        dock: dock,
        body: RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(khoStatsProvider);
            ref.invalidate(khoSellerWarehousesProvider);
            ref.invalidate(khoWarehousesProvider);
            await ref.read(khoWarehousesProvider.future);
          },
          child: ListView(
            key: const ValueKey('kho-wh-scroll'),
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(
              16,
              8,
              16,
              OmniDockLayer.listBottom(context),
            ),
            children: [content],
          ),
        ),
      ),
    );
  }

  Future<void> _more(
    BuildContext context,
    WidgetRef ref,
    KhoWarehouse w,
    KhoWarehouseStat? s,
  ) async {
    final pick = await showOmniSheet<String>(
      context: context,
      builder: (_) => _WarehouseMoreSheet(
        w: w,
        stat: s,
        cost: ref.read(khoPermsProvider).cost,
      ),
    );
    if (pick == null || !context.mounted) return;
    final actions = ref.read(khoWarehouseActionsProvider);
    switch (pick) {
      case 'edit':
        await showKhoWarehouseEdit(context, warehouse: w);
      case 'toggle':
        await _run(
          context,
          () => actions.setOff(w.id, off: !w.off),
          w.off ? 'Đã dùng lại ${w.name}' : 'Đã ngừng dùng ${w.name}',
        );
      case 'delete':
        final ok = await showOmniConfirm(
          context: context,
          title: 'Xoá kho ${w.name}?',
          message: w.off ? 'Kho trống, đang ngừng dùng.' : 'Kho trống.',
          confirmLabel: 'Xoá kho',
          destructive: true,
        );
        if (!ok || !context.mounted) return;
        await _run(context, () => actions.delete(w.id), 'Đã xoá ${w.name}');
    }
  }

  static Future<void> _run(
    BuildContext context,
    Future<Object?> Function() send,
    String done,
  ) async {
    try {
      await send();
      if (context.mounted) InvUi.toast(context, done);
    } on ValidationException catch (e) {
      if (!context.mounted) return;
      final f = khoFieldErrors(e);
      InvUi.toast(context, f.values.firstOrNull ?? e.message);
    } on Object catch (e) {
      if (context.mounted) InvUi.toast(context, InvUi.error(e));
    }
  }
}

/// Số cây · số chiếc · loại kho · địa chỉ của một kho.
String _statLine(KhoWarehouse w, KhoWarehouseStat? s) => [
  KhoUi.units(s?.units ?? 0),
  KhoUi.pieces(s?.items ?? 0),
  if (w.warehouseType != 'physical') w.warehouseTypeLabel,
  if (w.addr != null && w.addr!.trim().isNotEmpty) w.addr!.trim(),
].join(' · ');

class _WarehouseRow extends StatelessWidget {
  const _WarehouseRow({
    required this.w,
    required this.stat,
    required this.cost,
    this.onTap,
  });

  final KhoWarehouse w;
  final KhoWarehouseStat? stat;
  final bool cost;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final (label, tone) = w.off
        ? ('Ngừng dùng', OmniTone.neutral)
        : w.isDefault
        ? ('Mặc định', OmniTone.info)
        : ('Đang dùng', OmniTone.success);
    return OmniMoneyRow(
      key: ValueKey('kho-wh-${w.id}'),
      title: w.name,
      amount: cost ? KhoUi.vnd(stat?.value ?? 0) : null,
      amountColor: w.off
          ? Theme.of(context).colorScheme.onSurfaceVariant
          : null,
      subtitle: Text(_statLine(w, stat)),
      subtitleMaxLines: 2,
      status: OmniStatusLabel(label: label, tone: tone),
      onTap: onTap,
    );
  }
}

/// Thao tác một kho (artifact kho-wh-more).
class _WarehouseMoreSheet extends StatelessWidget {
  const _WarehouseMoreSheet({
    required this.w,
    required this.stat,
    required this.cost,
  });

  final KhoWarehouse w;
  final KhoWarehouseStat? stat;
  final bool cost;

  @override
  Widget build(BuildContext context) {
    final s = stat;
    final hasStock = s != null && (s.units > 0 || s.items > 0);
    final canToggle = !w.isDefault && (w.off || !hasStock);
    final canDelete = !w.isDefault && !hasStock;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return OmniSheetBody(
      header: OmniSheetHeader(
        title: w.name,
        subtitle: [
          KhoUi.units(s?.units ?? 0),
          KhoUi.pieces(s?.items ?? 0),
          if (cost) KhoUi.vnd(s?.value ?? 0),
        ].join(' · '),
      ),
      children: [
        OmniGroupSection(
          dividerIndent: 16,
          children: [
            OmniGroupRow(
              key: const ValueKey('kho-wh-more-edit'),
              title: 'Sửa tên và địa chỉ',
              icon: LucideIcons.pencil,
              onTap: () => Navigator.of(context).pop('edit'),
            ),
            if (!w.isDefault)
              OmniGroupRow(
                key: const ValueKey('kho-wh-more-toggle'),
                title: w.off ? 'Dùng lại' : 'Ngừng dùng',
                icon: w.off ? LucideIcons.circlePlay : LucideIcons.circlePause,
                chevron: false,
                onTap: canToggle
                    ? () => Navigator.of(context).pop('toggle')
                    : null,
              ),
            if (!w.isDefault)
              OmniGroupRow(
                key: const ValueKey('kho-wh-more-delete'),
                title: 'Xoá kho',
                icon: LucideIcons.trash2,
                destructive: canDelete,
                value: canDelete ? null : 'chỉ kho trống',
                chevron: false,
                onTap: canDelete
                    ? () => Navigator.of(context).pop('delete')
                    : null,
              ),
          ],
        ),
        if (w.isDefault || (!w.off && hasStock)) ...[
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              w.isDefault
                  ? 'Kho mặc định không ngừng dùng, không xoá được.'
                  : 'Chuyển hết hàng sang kho khác trước khi ngừng dùng',
              style: OmniType.caption.copyWith(color: muted),
            ),
          ),
        ],
      ],
    );
  }
}

/// Thêm / sửa kho (artifact kho-wh-edit; web `WarehouseDialog`): tên ≤ 60
/// (bắt buộc, duy nhất), địa chỉ ≤ 160. 422 hiện dưới đúng ô.
Future<void> showKhoWarehouseEdit(
  BuildContext context, {
  KhoWarehouse? warehouse,
}) => showOmniSheet<void>(
  context: context,
  builder: (_) => _WarehouseEditSheet(warehouse: warehouse),
);

class _WarehouseEditSheet extends ConsumerStatefulWidget {
  const _WarehouseEditSheet({this.warehouse});

  final KhoWarehouse? warehouse;

  @override
  ConsumerState<_WarehouseEditSheet> createState() =>
      _WarehouseEditSheetState();
}

class _WarehouseEditSheetState extends ConsumerState<_WarehouseEditSheet> {
  late final _name = TextEditingController(
    text: widget.warehouse?.name ?? 'Kho mới',
  );
  late final _addr = TextEditingController(text: widget.warehouse?.addr ?? '');
  late String _warehouseType = widget.warehouse?.warehouseType ?? 'physical';
  Map<String, String> _errors = const {};
  bool _saving = false;

  Future<void> _pickType() async {
    final r = await showInvOptions<String>(
      context: context,
      title: 'Loại kho',
      options: [for (final t in khoWarehouseTypes) (t.value, t.label)],
      selected: _warehouseType,
    );
    if (r?.value case final v? when mounted) {
      setState(() => _warehouseType = v);
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _addr.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (_saving || name.isEmpty) return;
    final addr = _addr.text.trim().isEmpty ? null : _addr.text.trim();
    setState(() {
      _saving = true;
      _errors = const {};
    });
    final actions = ref.read(khoWarehouseActionsProvider);
    final w = widget.warehouse;
    try {
      if (w == null) {
        await actions.create(
          name: name,
          addr: addr,
          warehouseType: _warehouseType,
        );
      } else {
        await actions.rename(
          w.id,
          name: name,
          addr: addr,
          warehouseType: _warehouseType,
        );
      }
      if (!mounted) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      Navigator.of(context).pop();
      showOmniToast(null, 'Đã lưu', messenger: messenger);
    } on ValidationException catch (e) {
      if (!mounted) return;
      final f = khoFieldErrors(e);
      setState(() {
        _saving = false;
        _errors = f;
      });
      final rest = f.entries.where((x) => x.key != 'name' && x.key != 'addr');
      if (f.isEmpty || rest.isNotEmpty) {
        InvUi.toast(context, rest.firstOrNull?.value ?? e.message);
      }
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      InvUi.toast(context, InvUi.error(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    return OmniSheetBody(
      header: OmniSheetHeader(
        title: widget.warehouse == null ? 'Thêm kho' : 'Sửa tên và địa chỉ',
      ),
      children: [
        OmniGroupSection(
          children: [
            KhoTextField(
              label: 'Tên kho',
              controller: _name,
              fieldKey: const ValueKey('kho-wh-name'),
              error: _errors['name'],
              maxLength: 60,
              required: true,
              onChanged: (_) => setState(() {}),
            ),
            KhoTextField(
              label: 'Địa chỉ',
              controller: _addr,
              fieldKey: const ValueKey('kho-wh-addr'),
              error: _errors['addr'],
              maxLength: 160,
            ),
            OmniGroupRow(
              key: const ValueKey('kho-wh-type'),
              title: 'Loại kho',
              value: khoWarehouseTypeLabel(_warehouseType),
              onTap: _saving ? null : _pickType,
            ),
          ],
        ),
        const SizedBox(height: OmniGroupSection.sheetGap),
        FilledButton(
          key: const ValueKey('kho-wh-save'),
          onPressed: _saving || _name.text.trim().isEmpty ? null : _save,
          child: Text(_saving ? 'Đang lưu…' : 'Lưu', maxLines: 1),
        ),
      ],
    );
  }
}

/// Công tắc "Chuyển kho cần kho đến xác nhận" (web `TransferConfirmSetting`,
/// Bản Chính 5B-2): bật thì phiếu chuyển chờ kho đến bấm Nhận hàng.
class _TransferConfirm extends ConsumerStatefulWidget {
  const _TransferConfirm();

  @override
  ConsumerState<_TransferConfirm> createState() => _TransferConfirmState();
}

class _TransferConfirmState extends ConsumerState<_TransferConfirm> {
  bool _saving = false;

  Future<void> _set(bool on) async {
    setState(() => _saving = true);
    try {
      await ref.read(khoWarehouseActionsProvider).setTransferConfirm(on);
      if (mounted) InvUi.toast(context, 'Đã lưu.');
    } on Object catch (e) {
      if (mounted) InvUi.toast(context, InvUi.error(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final on = ref.watch(khoTransferConfirmProvider).valueOrNull;
    return OmniGroupSection(
      children: [
        OmniGroupRow(
          key: const ValueKey('kho-wh-transfer-confirm'),
          title: 'Chuyển kho cần kho đến xác nhận',
          subtitle:
              'Bật thì hàng chỉ sang kho mới khi kho đến bấm Nhận hàng. Trong '
              'lúc chờ, hàng không bán được ở cả hai kho.',
          chevron: false,
          trailing: Switch.adaptive(
            key: const ValueKey('kho-wh-transfer-confirm-switch'),
            value: on ?? false,
            onChanged: on == null || _saving ? null : _set,
          ),
        ),
      ],
    );
  }
}

/// "Người bán được bán ở kho nào" (web `SellerMatrix`): mỗi người một dòng,
/// giá trị là các kho đã tích (trống = mọi kho); chạm mở sheet tích kho.
class _Sellers extends ConsumerWidget {
  const _Sellers({required this.warehouses});

  final List<KhoWarehouse> warehouses;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final map = ref.watch(khoSellerWarehousesProvider).valueOrNull;
    final people = ref.watch(teamMembersProvider).valueOrNull;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    if (map == null || people == null) {
      return const InvSkeleton(count: 2, height: 52);
    }
    String names(List<String> ids) {
      final n = [
        for (final w in warehouses)
          if (ids.contains(w.id)) w.name,
      ];
      return n.isEmpty ? 'Mọi kho' : n.join(', ');
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OmniGroupSection(
          key: const ValueKey('kho-wh-sellers'),
          title: 'Người bán được bán ở kho nào',
          dividerIndent: 16,
          children: [
            for (final m in people)
              OmniGroupRow(
                key: ValueKey('kho-wh-seller-${m.membershipId}'),
                title: m.name,
                value: names(map[m.membershipId] ?? const []),
                onTap: () => showOmniSheet<void>(
                  context: context,
                  builder: (_) =>
                      _SellerSheet(member: m, warehouses: warehouses, map: map),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Text(
            'Không tích kho nào thì thấy mọi kho. Người có quyền cài đặt Kho '
            'luôn thấy mọi kho.',
            style: OmniType.caption.copyWith(color: muted),
          ),
        ),
      ],
    );
  }
}

/// "Tên người bán ở kho nào" (artifact kho-wh-sellers).
class _SellerSheet extends ConsumerStatefulWidget {
  const _SellerSheet({
    required this.member,
    required this.warehouses,
    required this.map,
  });

  final TeamMember member;
  final List<KhoWarehouse> warehouses;
  final Map<String, List<String>> map;

  @override
  ConsumerState<_SellerSheet> createState() => _SellerSheetState();
}

class _SellerSheetState extends ConsumerState<_SellerSheet> {
  late final Set<String> _on = {...?widget.map[widget.member.membershipId]};
  bool _saving = false;

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    final next = {
      ...widget.map,
      widget.member.membershipId: [
        for (final w in widget.warehouses)
          if (_on.contains(w.id)) w.id,
      ],
    };
    try {
      await ref.read(khoWarehouseActionsProvider).saveSellers(next);
      if (!mounted) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      Navigator.of(context).pop();
      showOmniToast(null, 'Đã lưu', messenger: messenger);
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      InvUi.toast(
        context,
        e is ValidationException
            ? (khoFieldErrors(e).values.firstOrNull ?? e.message)
            : InvUi.error(e),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return OmniSheetBody(
      header: OmniSheetHeader(title: '${widget.member.name} bán ở kho nào'),
      children: [
        OmniGroupSection(
          dividerIndent: 16,
          children: [
            for (final w in widget.warehouses)
              OmniGroupRow(
                key: ValueKey('kho-wh-pick-${w.id}'),
                leading: OmniCheckMark(checked: _on.contains(w.id)),
                title: w.name,
                subtitle: w.addr,
                chevron: false,
                semanticsLabel: '${widget.member.name} · ${w.name}',
                onTap: () => setState(() {
                  if (!_on.remove(w.id)) _on.add(w.id);
                }),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Text(
            'Không tích kho nào thì thấy mọi kho. Người có quyền cài đặt Kho '
            'luôn thấy mọi kho.',
            style: OmniType.caption.copyWith(color: muted),
          ),
        ),
        const SizedBox(height: OmniGroupSection.sheetGap),
        FilledButton(
          key: const ValueKey('kho-wh-sellers-save'),
          onPressed: _saving ? null : _save,
          child: Text(_saving ? 'Đang lưu…' : 'Lưu', maxLines: 1),
        ),
      ],
    );
  }
}
