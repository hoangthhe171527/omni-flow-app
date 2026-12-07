import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../inventory/domain/kho_lot_models.dart';
import '../../inventory/inventory.dart'
    show InventoryRoutes, KhoLotsAccess, KhoLotsView;
import '../application/nk_providers.dart';
import '../routes.dart';

/// Lô hàng của Nhập khẩu (artifact nk-lots · nk-filter, duyệt 07/12/2026):
/// cùng màn danh sách với Lô hàng của Kho ([KhoLotsView]) như web — chạm lô
/// mở Chi tiết lô Nhập khẩu (thiếu `nk.read` thì lô Kho); "Tạo đơn mua" mở
/// form Lô hàng mới rồi mở lô vừa tạo.
class NkLotsPage extends ConsumerWidget {
  const NkLotsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final perms = ref.watch(nkPermsProvider);
    void open(BuildContext c, KhoLot l) => perms.read
        ? c.pushNamed(ImportRoutes.lot, pathParameters: {'lotId': l.id})
        : c.pushNamed(InventoryRoutes.khoLot, pathParameters: {'lotId': l.id});
    return KhoLotsView(
      lots: ref.watch(nkKhoLotsProvider),
      access: KhoLotsAccess(read: perms.lotsRead, cost: perms.cost),
      onRetry: () => ref.invalidate(nkKhoLotsProvider),
      onRefresh: () => ref.refresh(nkKhoLotsProvider.future),
      onOpen: open,
      onCreate: perms.lotWrite
          ? (c) async {
              final made = await c.pushNamed<Object?>(ImportRoutes.lotNew);
              if (made is KhoLot && c.mounted) open(c, made);
            }
          : null,
    );
  }
}
