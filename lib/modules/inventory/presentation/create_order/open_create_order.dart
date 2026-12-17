import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../application/kho_providers.dart';
import '../../application/order_draft_sync.dart';
import '../../domain/kho_models.dart';
import '../../routes.dart';

/// Mở Tạo đơn, thêm sẵn [picks] vào đơn đang soạn.
void openCreateOrder(
  BuildContext context,
  WidgetRef ref, [
  List<DraftPick> picks = const [],
]) {
  ref.read(orderDraftProvider.notifier).add(picks);
  unawaited(
    GoRouter.maybeOf(context)?.pushNamed<void>(InventoryRoutes.createOrder),
  );
}

/// "Thêm vào đơn" từ Tồn kho và trang cây.
void openCreateOrderWithUnits(
  BuildContext context,
  WidgetRef ref,
  List<KhoUnit> units,
) {
  final meta = ref.read(khoMetaProvider).valueOrNull;
  final buyer = ref.read(draftBuyerProvider);
  openCreateOrder(context, ref, [
    for (final u in units)
      SellItem.unit(u, kindName: meta?.kindName(u.kindId)).pick(buyer),
  ]);
}
