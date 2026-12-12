import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../design/components/components.dart';
import '../application/sales_providers.dart';
import '../domain/sales_todo.dart';
import '../routes.dart';

/// "Đơn cần xử lý" ở đầu tab Việc (artifact Bán hàng Đợt 3 `viec`, câu chốt
/// 1): Chờ duyệt · Giao hàng · Thu tiền của phạm vi người xem (sale: đơn của
/// mình; quản lý: cả đội) — cùng số với màn mở ra khi bấm "Xem". Nơi gọi chỉ
/// đặt thẻ khi [SalesAccess.todo]; tải lỗi thì nói rõ + Thử lại, không ẩn.
class SalesTodoCard extends ConsumerWidget {
  const SalesTodoCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final res = ref.watch(salesTodoProvider(null));
    final data = res.valueOrNull;
    void open() => context.pushNamed(SalesRoutes.todo);

    final Widget body;
    if (data == null && res.hasError) {
      body = OmniGroupSection(
        children: [
          OmniGroupRow(
            key: const ValueKey('sales-todo-card-error'),
            title: 'Không tải được đơn cần xử lý',
            value: 'Thử lại',
            onTap: () => ref.invalidate(salesTodoProvider(null)),
          ),
        ],
      );
    } else {
      String n(SalesTodoKind k) => data == null ? '—' : '${data.count(k)}';
      body = Semantics(
        button: true,
        child: OmniStatStrip(
          key: const ValueKey('sales-todo-card'),
          onTap: open,
          stats: [
            for (final k in const [
              SalesTodoKind.wait,
              SalesTodoKind.ship,
              SalesTodoKind.owe,
            ])
              OmniGridStat(label: k.title, value: n(k)),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OmniGroupHeader(
          title: 'Đơn cần xử lý',
          trailing: TextButton(
            key: const ValueKey('sales-todo-card-open'),
            onPressed: open,
            child: const Text('Xem'),
          ),
        ),
        body,
      ],
    );
  }
}
