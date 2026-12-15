import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../inventory/inventory.dart';
import '../application/nk_providers.dart';
import '../routes.dart';
import 'widgets/nk_hub.dart';
import 'widgets/nk_nav.dart';

/// Nhà cung cấp của Nhập khẩu (artifact nk-suppliers, NK-4): cùng màn với Kho
/// ([SuppliersPage]) như web `suppliers-page.tsx`.
class NkSuppliersPage extends StatelessWidget {
  const NkSuppliersPage({super.key});

  @override
  Widget build(BuildContext context) {
    // Trong mục "Đối tác" (Bản Chính): tên mục + bộ chọn đoạn NCC · Đại lý.
    final hub = NkHub.of(context);
    return SuppliersPage(
      tabRoute: hub?.tabRoute ?? ImportRoutes.suppliers,
      fallbackPath: ImportRoutes.lotsPath,
      title: hub?.title ?? 'Nhà cung cấp',
      header: hub?.seg,
    );
  }
}

/// Hồ sơ NCC trong Nhập khẩu: chạm lô (hoặc lô vừa tạo từ "Tạo đơn mua từ …")
/// mở Chi tiết lô Nhập khẩu ngay dưới hồ sơ — thanh tab giữ "NCC"; thiếu
/// `nk.read` thì mở lô Kho.
class NkSupplierPage extends ConsumerWidget {
  const NkSupplierPage({
    super.key,
    required this.supplierId,
    this.startNewLot = false,
  });

  final String supplierId;
  final bool startNewLot;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final read = ref.watch(nkPermsProvider).read;
    return SupplierDetailPage(
      supplierId: supplierId,
      startNewLot: startNewLot,
      onOpenLot: (c, KhoLot l) => read
          ? nkPushSub<void>(c, l.id)
          : c.pushNamed(
              InventoryRoutes.khoLot,
              pathParameters: {'lotId': l.id},
            ),
    );
  }
}
