import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/nav/shell_bar_inset.dart';
import '../../../core/nav/shell_tab_routes.dart';
import '../../../core/search/omni_fold.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../application/kho_moi_providers.dart';
import '../domain/kho_lot_models.dart';
import '../routes.dart';
import 'widgets/inventory_ui.dart';
import 'widgets/kho_moi_ui.dart';
import 'widgets/supplier_edit_sheet.dart';

/// Nhà cung cấp (Kho mới, `/kho/suppliers`): danh sách mã · tên · loại, nút +
/// thêm nhanh (quyền `kho.write`). Sổ cũ `/inventory/suppliers` đã gỡ ngày
/// 03/12/2026; công nợ NCC xem ở web (báo cáo Nhập khẩu).
class SuppliersPage extends ConsumerStatefulWidget {
  const SuppliersPage({super.key});

  @override
  ConsumerState<SuppliersPage> createState() => _SuppliersPageState();
}

class _SuppliersPageState extends ConsumerState<SuppliersPage> {
  String _q = '';

  /// Nút + (Chuẩn Mobile UI — Fab): hỏi tên → tạo → toast.
  Future<void> _create() async {
    final name = await showOmniPrompt(
      context: context,
      title: 'Thêm nhà cung cấp',
      confirmLabel: 'Lưu',
      hintText: 'Tên nhà cung cấp',
      fieldKey: const ValueKey('inv-sup-new-name'),
    );
    if (name == null || name.isEmpty || !mounted) return;
    try {
      await ref.read(khoMoiApiProvider).createSupplier(name);
      ref.invalidate(khoSuppliersProvider);
      if (mounted) showOmniToast(context, 'Đã thêm nhà cung cấp $name');
    } catch (e) {
      if (mounted) InvUi.toast(context, InvUi.error(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final read = ref.watch(khoMoiPermsProvider).read;
    final canWrite = ref.watch(khoCanWriteProvider);
    final bottom = ShellBarInset.coveredBottom(context) + 24;
    final subPage = !ShellTabRoutes.reachable(
      context,
      InventoryRoutes.khoSuppliers,
    );
    return Scaffold(
      appBar: OmniAppBar(
        title: 'Nhà cung cấp',
        showAccount: !subPage,
        fallbackBack: subPage
            ? () => GoRouter.maybeOf(context)?.go(InventoryRoutes.khoLotsPath)
            : null,
        bottom: read
            ? OmniSearchBottom(
                fieldKey: const ValueKey('inv-sup-search'),
                hint: 'Tìm mã, tên',
                onChanged: (v) => setState(() => _q = v),
              )
            : null,
      ),
      body: !read
          ? const OmniEmptyState(
              icon: LucideIcons.lock,
              title: 'Chưa có màn nhà cung cấp',
            )
          : OmniAsyncView<List<KhoSupplier>>(
              value: ref.watch(khoSuppliersProvider),
              onRetry: () => ref.invalidate(khoSuppliersProvider),
              loading: const OmniSkeletonList(count: 5, height: 64),
              data: (all) {
                final q = _q.trim().toLowerCase();
                final rows = [
                  for (final s in all)
                    if (omniMatches('${s.code} ${s.name}', q)) s,
                ];
                return OmniFabLayer(
                  fab: canWrite
                      ? OmniLiquidFab(
                          key: const ValueKey('inv-sup-create'),
                          tooltip: 'Thêm nhà cung cấp',
                          onPressed: (_) => _create(),
                        )
                      : null,
                  body: RefreshIndicator(
                    onRefresh: () => ref.refresh(khoSuppliersProvider.future),
                    // Sliver: hàng chỉ dựng khi cuộn tới, danh sách dài không
                    // dựng hết.
                    child: CustomScrollView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      slivers: [
                        SliverPadding(
                          padding: EdgeInsets.fromLTRB(
                            16,
                            4,
                            16,
                            canWrite
                                ? OmniFabLayer.listBottom(context, hasFab: true)
                                : bottom,
                          ),
                          sliver: rows.isEmpty
                              ? const SliverToBoxAdapter(
                                  child: OmniGroupSection(
                                    key: ValueKey('inv-sup-list'),
                                    dividerIndent: 16,
                                    children: [
                                      InvMutedRow('Chưa có nhà cung cấp'),
                                    ],
                                  ),
                                )
                              : OmniSliverGroup(
                                  key: const ValueKey('inv-sup-list'),
                                  dividerIndent: 16,
                                  itemCount: rows.length,
                                  itemBuilder: (context, i) {
                                    final s = rows[i];
                                    return OmniGroupRow(
                                      key: ValueKey('inv-sup-${s.id}'),
                                      title: s.code.isEmpty ? s.name : s.code,
                                      subtitle: [
                                        if (s.code.isNotEmpty &&
                                            s.name.trim().isNotEmpty)
                                          s.name.trim(),
                                        s.typeLabel,
                                        if (s.off) 'Ngừng giao dịch',
                                      ].join(' · '),
                                      chevron: true,
                                      onTap: () => context.pushNamed(
                                        InventoryRoutes.khoSupplier,
                                        pathParameters: {'supplierId': s.id},
                                      ),
                                    );
                                  },
                                ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }
}

/// Hồ sơ một nhà cung cấp (Kho mới): hồ sơ, tài khoản (chạm để chép số), lô
/// của NCC (chạm để mở lô). Nút "Sửa" (quyền `kho.write`) mở sheet sửa bản
/// gọn (duyệt 04/12/2026); điều khoản nhập khẩu sửa trên web.
class SupplierDetailPage extends ConsumerWidget {
  const SupplierDetailPage({super.key, required this.supplierId});

  final String supplierId;

  Future<void> _copy(BuildContext context, String number) async {
    await Clipboard.setData(ClipboardData(text: number));
    if (context.mounted) InvUi.toast(context, 'Đã chép số tài khoản.');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final read = ref.watch(khoMoiPermsProvider).read;
    final async = ref.watch(khoSupplierProvider(supplierId));
    final s = async.valueOrNull;
    final canWrite = ref.watch(khoCanWriteProvider);
    final bottom = ShellBarInset.coveredBottom(context) + 24;
    return Scaffold(
      appBar: OmniAppBar(
        // Tên trên, mã dưới (artifact app-0412 › Sửa NCC).
        title: s == null
            ? 'Nhà cung cấp'
            : (s.name.trim().isEmpty ? s.code : s.name),
        subtitle: s != null && s.name.trim().isNotEmpty && s.code.isNotEmpty
            ? s.code
            : null,
        showAccount: false,
        actions: [
          if (s != null && read && canWrite)
            TextButton(
              key: const ValueKey('inv-sup-edit'),
              onPressed: () async {
                if (await showSupplierEditSheet(context, s) &&
                    context.mounted) {
                  InvUi.toast(context, 'Đã lưu ${s.name}.');
                }
              },
              child: const Text('Sửa'),
            ),
        ],
        fallbackBack: () =>
            GoRouter.maybeOf(context)?.go(InventoryRoutes.khoSuppliersPath),
      ),
      body: !read
          ? const OmniEmptyState(
              icon: LucideIcons.lock,
              title: 'Chưa có màn nhà cung cấp',
            )
          : s == null
          ? OmniAsyncView<KhoSupplier>(
              value: async,
              onRetry: () => ref.invalidate(khoSupplierProvider(supplierId)),
              loading: const OmniSkeletonList(count: 4, height: 56),
              data: (_) => const SizedBox.shrink(),
            )
          : RefreshIndicator(
              onRefresh: () =>
                  ref.refresh(khoSupplierProvider(supplierId).future),
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.fromLTRB(16, 12, 16, bottom),
                children: _body(
                  context,
                  s,
                  ref.watch(khoSupplierLotsProvider(supplierId)).valueOrNull ??
                      const <KhoLot>[],
                ),
              ),
            ),
    );
  }

  List<Widget> _body(BuildContext context, KhoSupplier s, List<KhoLot> lots) {
    final profile = <Widget>[
      if (s.name.trim().isNotEmpty) OmniGroupRow(title: 'Tên', value: s.name),
      OmniGroupRow(title: 'Loại', value: [s.typeLabel, ?s.country].join(' · ')),
      OmniGroupRow(title: 'Tiền tệ', value: s.currency),
      if ((s.contact ?? '').isNotEmpty)
        OmniGroupRow(title: 'Liên hệ', value: s.contact),
      if ((s.phone ?? '').isNotEmpty)
        OmniGroupRow(title: 'Điện thoại', value: s.phone),
      if ((s.email ?? '').isNotEmpty)
        OmniGroupRow(title: 'Email', value: s.email),
      if ((s.address ?? '').isNotEmpty)
        OmniGroupRow(title: 'Địa chỉ', subtitle: s.address),
      if (s.off) const OmniGroupRow(title: 'Ngừng giao dịch'),
      if ((s.note ?? '').isNotEmpty)
        OmniGroupRow(title: 'Ghi chú', subtitle: s.note),
    ];
    return [
      OmniGroupSection(
        key: const ValueKey('inv-sup-profile'),
        title: 'Hồ sơ',
        dividerIndent: 14,
        children: profile,
      ),
      if (s.accounts.isNotEmpty) ...[
        const SizedBox(height: OmniGroupSection.gap),
        OmniGroupSection(
          key: const ValueKey('inv-sup-banks'),
          title: 'Tài khoản',
          dividerIndent: 14,
          children: [
            for (final b in s.accounts)
              OmniGroupRow(
                title: b.no,
                subtitle: [?b.bank, ?b.owner].join(' · '),
                trailing: Text(
                  'Chép',
                  style: OmniType.body.copyWith(
                    color: Theme.of(context).colorScheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                onTap: () => _copy(context, b.no),
              ),
          ],
        ),
      ],
      if (lots.isNotEmpty) ...[
        const SizedBox(height: OmniGroupSection.gap),
        OmniGroupSection(
          key: const ValueKey('inv-sup-lots'),
          title: 'Lô hàng',
          dividerIndent: 14,
          children: [
            for (final l in lots)
              OmniGroupRow(
                key: ValueKey('inv-sup-lot-${l.id}'),
                title: l.code,
                subtitle: l.receivedAt != null
                    ? 'Về kho ${KhoUi.dayMonth(l.receivedAt)}'
                    : l.stage.label,
                chevron: true,
                onTap: () => context.pushNamed(
                  InventoryRoutes.khoLot,
                  pathParameters: {'lotId': l.id},
                ),
              ),
          ],
        ),
      ],
    ];
  }
}
