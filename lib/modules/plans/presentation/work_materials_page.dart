import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/utils/formatters.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../application/work_materials_providers.dart';
import '../application/work_services_providers.dart' show workTodayProvider;
import '../domain/work_materials.dart';
import '../routes.dart';
import 'widgets/ep_sheets.dart' show epPushSub;
import 'widgets/material_edit_sheet.dart';

/// Màn "Vật tư xưởng" (artifact viec-vattu + viec-vattu-gan-day, duyệt
/// 07/12/2026; web `/work/materials` `MaterialsPage`): ô tìm vật tư · hai ô
/// tiền (Giá trị tồn, Đã dùng tháng này — chỉ `kho.cost`) · phân đoạn Tất cả
/// · Sắp hết (số cạnh tab = Loại vật tư, Sắp hết của web) · Gần đây (40 lượt
/// nhập, xuất theo ngày). Dòng vật tư: tồn đỏ khi ≤ tối thiểu, tối thiểu, giá
/// vốn bình quân, giá trị tồn. Chạm dòng (`kho.write`) → Sửa vật tư (Nhập
/// thêm). Khay đáy (`kho.write`): Nhập vật tư · Xuất vật tư.
class WorkMaterialsPage extends ConsumerStatefulWidget {
  const WorkMaterialsPage({super.key});

  @override
  ConsumerState<WorkMaterialsPage> createState() => _WorkMaterialsPageState();
}

class _WorkMaterialsPageState extends ConsumerState<WorkMaterialsPage> {
  MaterialsTab _tab = MaterialsTab.all;
  MaterialSort _sort = MaterialSort.standard;
  String _q = '';

  Future<void> _pickSort(MaterialPerms perms) async {
    final picked = await showOmniSheet<MaterialSort>(
      context: context,
      builder: (sheet) => OmniSheetBody(
        header: const OmniSheetHeader(title: 'Sắp xếp'),
        children: [
          OmniGroupSection(
            dividerIndent: 16,
            children: [
              for (final s in MaterialSort.values)
                if (!s.money || perms.cost)
                  OmniGroupRow(
                    key: ValueKey('mat-sort-${s.name}'),
                    title: s.label,
                    selected: s == _sort,
                    onTap: () => Navigator.of(sheet).pop(s),
                  ),
            ],
          ),
        ],
      ),
    );
    if (picked != null && mounted) setState(() => _sort = picked);
  }

  Future<void> _edit(WorkMaterial m) async {
    final r = await showMaterialEditSheet(context, m);
    if (r == MaterialEditResult.receive && mounted) {
      await epPushSub(context, PlanRoutes.materialInPath, query: {'id': m.id});
    }
  }

  void _out(WorkMaterialsData? data) {
    if (data != null && data.inStock.isEmpty) {
      showOmniToast(context, 'Chưa có vật tư còn tồn.');
      return;
    }
    epPushSub(context, PlanRoutes.materialOutPath);
  }

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(materialPermsProvider);
    if (!perms.read) {
      return const Scaffold(
        appBar: OmniAppBar(title: 'Vật tư xưởng'),
        body: OmniEmptyState(
          key: ValueKey('mat-denied'),
          icon: LucideIcons.lock,
          tone: OmniEmptyTone.neutral,
          title: 'Chưa có quyền xem Kho',
          message: 'Quản trị cấp quyền ở Cài đặt › Vai trò.',
        ),
      );
    }
    final async = ref.watch(workMaterialsProvider);
    final data = async.valueOrNull;
    final s = data?.stats;
    final today = ref.watch(workTodayProvider);
    final bottom = perms.write
        ? OmniDockLayer.listBottom(context)
        : OmniFabLayer.listBottom(context, hasFab: false);

    final body = RefreshIndicator.adaptive(
      onRefresh: () => ref.refresh(workMaterialsProvider.future),
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          if (perms.cost)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(
                OmniSpacing.lg,
                OmniSpacing.md,
                OmniSpacing.lg,
                0,
              ),
              sliver: SliverToBoxAdapter(
                child: OmniStatStrip(
                  key: const ValueKey('mat-tiles'),
                  stats: [
                    OmniGridStat(
                      key: const ValueKey('mat-tile-value'),
                      label: 'Giá trị tồn',
                      value: s == null ? '—' : Formatters.vnd(s.value ?? 0),
                    ),
                    OmniGridStat(
                      key: const ValueKey('mat-tile-used'),
                      label: 'Đã dùng tháng này',
                      value: s == null ? '—' : Formatters.vnd(s.usedMonth ?? 0),
                    ),
                  ],
                ),
              ),
            ),
          SliverPadding(
            padding: const EdgeInsets.only(top: OmniSpacing.sm),
            sliver: SliverToBoxAdapter(
              child: OmniPillFilter(
                key: const ValueKey('mat-tabs'),
                semanticsLabel: 'Lọc vật tư',
                items: [
                  for (final (i, t) in MaterialsTab.values.indexed)
                    OmniPillFilterItem(
                      t.label,
                      key: ValueKey('mat-tab-${t.name}'),
                      tally: s == null ? null : [s.count, s.low, null][i],
                    ),
                ],
                index: _tab.index,
                onChanged: (i) => setState(() => _tab = MaterialsTab.values[i]),
              ),
            ),
          ),
          ...switch (async) {
            AsyncError(:final error) when data == null => [
              SliverFillRemaining(
                hasScrollBody: false,
                child: OmniErrorView(
                  error: error,
                  onRetry: () => ref.invalidate(workMaterialsProvider),
                ),
              ),
            ],
            _ when data != null =>
              _tab == MaterialsTab.recent
                  ? _moves(context, data, today, perms)
                  : _list(context, data, perms),
            _ => [
              const SliverPadding(
                padding: EdgeInsets.all(OmniSpacing.lg),
                sliver: SliverToBoxAdapter(
                  child: OmniSkeletonList(inline: true, height: 56),
                ),
              ),
            ],
          },
          SliverPadding(padding: EdgeInsets.only(bottom: bottom)),
        ],
      ),
    );

    final OmniBottomDock? dock = perms.write
        ? OmniBottomDock(
            key: const ValueKey('mat-dock'),
            action: Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    key: const ValueKey('mat-in'),
                    onPressed: () =>
                        epPushSub(context, PlanRoutes.materialInPath),
                    child: const Text('Nhập vật tư', maxLines: 1),
                  ),
                ),
                const SizedBox(width: OmniSpacing.sm),
                Expanded(
                  child: FilledButton(
                    key: const ValueKey('mat-out'),
                    onPressed: () => _out(data),
                    child: const Text('Xuất vật tư', maxLines: 1),
                  ),
                ),
              ],
            ),
          )
        : null;

    return Scaffold(
      appBar: OmniAppBar(
        title: 'Vật tư xưởng',
        // Sắp xếp nằm TRONG ô tìm (header gọn, duyệt 09/12/2026).
        bottom: OmniSearchBottom(
          fieldKey: const ValueKey('mat-search'),
          hint: 'Tìm vật tư',
          onChanged: (v) => setState(() => _q = v.trim()),
          trailing: _tab == MaterialsTab.recent
              ? null
              : IconButton(
                  key: const ValueKey('mat-sort'),
                  tooltip: 'Sắp xếp',
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(
                    width: 44,
                    height: 44,
                  ),
                  onPressed: () => _pickSort(perms),
                  icon: const Icon(
                    LucideIcons.arrowUpDown,
                    size: OmniIconSize.md,
                  ),
                ),
        ),
      ),
      body: OmniDockLayer(body: body, dock: dock),
    );
  }

  List<Widget> _list(
    BuildContext context,
    WorkMaterialsData data,
    MaterialPerms perms,
  ) {
    final rows = filterMaterials(
      data.materials,
      q: _q,
      lowOnly: _tab == MaterialsTab.low,
      sort: _sort,
    );
    if (rows.isEmpty) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: data.materials.isEmpty
              ? OmniEmptyState(
                  key: const ValueKey('mat-empty'),
                  icon: LucideIcons.boxes,
                  title: 'Chưa có vật tư nào',
                  message: perms.write
                      ? 'Bấm Nhập vật tư để thêm loại vật tư đầu tiên.'
                      : null,
                )
              : _q.isEmpty
              ? const OmniEmptyState(
                  key: ValueKey('mat-empty-low'),
                  icon: LucideIcons.circleCheck,
                  tone: OmniEmptyTone.neutral,
                  title: 'Không có vật tư sắp hết',
                )
              : const OmniEmptyState.filtered(
                  title: 'Không có vật tư nào khớp',
                  actionLabel: null,
                ),
        ),
      ];
    }
    return [
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(
          OmniSpacing.lg,
          OmniSpacing.lg,
          OmniSpacing.lg,
          0,
        ),
        sliver: OmniSliverGroup(
          dividerIndent: 14,
          itemCount: rows.length,
          itemBuilder: (context, i) => _row(context, rows[i], perms),
        ),
      ),
    ];
  }

  Widget _row(BuildContext context, WorkMaterial m, MaterialPerms perms) {
    final scheme = Theme.of(context).colorScheme;
    final qty = materialQty(m.qty, m.unit);
    return OmniGroupRow(
      key: ValueKey('mat-${m.id}'),
      title: m.name,
      subtitle: m.detail,
      chevron: false,
      semanticsLabel: [
        m.name,
        'tồn $qty',
        if (m.low) 'sắp hết',
        m.detail,
        if (m.value != null) 'giá trị ${Formatters.vnd(m.value)}',
      ].join(', '),
      trailing: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            qty,
            key: ValueKey('mat-qty-${m.id}'),
            style: OmniType.money.copyWith(
              color: m.low
                  ? OmniColors.dangerTextOf(context)
                  : scheme.onSurface,
            ),
          ),
          if (m.value != null) ...[
            const SizedBox(height: OmniSpacing.xxs),
            Text(
              Formatters.vnd(m.value),
              style: OmniType.caption.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
        ],
      ),
      onTap: perms.write ? () => _edit(m) : null,
    );
  }

  List<Widget> _moves(
    BuildContext context,
    WorkMaterialsData data,
    String today,
    MaterialPerms perms,
  ) {
    final groups = groupMaterialMoves(data.moves, today, q: _q);
    if (groups.isEmpty) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: _q.isEmpty
              ? const OmniEmptyState(
                  key: ValueKey('mat-no-moves'),
                  icon: LucideIcons.history,
                  tone: OmniEmptyTone.neutral,
                  title: 'Chưa có lần nhập, xuất nào',
                )
              : const OmniEmptyState.filtered(
                  title: 'Không có lần nhập, xuất nào khớp',
                  actionLabel: null,
                ),
        ),
      ];
    }
    final scheme = Theme.of(context).colorScheme;
    return [
      for (final g in groups) ...[
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(
            OmniSpacing.lg,
            OmniSpacing.lg,
            OmniSpacing.lg,
            0,
          ),
          sliver: SliverToBoxAdapter(child: OmniGroupHeader(title: g.title)),
        ),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: OmniSpacing.lg),
          sliver: OmniSliverGroup(
            dividerIndent: 54,
            itemCount: g.moves.length,
            itemBuilder: (context, i) {
              final mv = g.moves[i];
              return OmniGroupRow(
                key: ValueKey('mat-move-${mv.id}'),
                leading: OmniIconTile(
                  mv.isIn
                      ? LucideIcons.arrowDownToLine
                      : LucideIcons.arrowUpFromLine,
                  color: mv.isIn
                      ? OmniColors.successTextOf(context)
                      : OmniColors.dangerTextOf(context),
                ),
                title: mv.title,
                subtitle: mv.subtitle,
                chevron: false,
                semanticsLabel: [
                  mv.isIn ? 'Nhập' : 'Xuất',
                  mv.title,
                  mv.subtitle,
                  if (perms.cost && mv.value != null) Formatters.vnd(mv.value),
                ].join(', '),
                trailing: perms.cost && mv.value != null
                    ? Text(
                        Formatters.vnd(mv.value),
                        style: OmniType.money.copyWith(color: scheme.onSurface),
                      )
                    : null,
              );
            },
          ),
        ),
      ],
    ];
  }
}
