import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/order_note.dart';
import 'orders_providers.dart';

/// Ghi chú nội bộ của đơn, mới nhất trước; trang cũ hơn tải khi bấm.
class OrderNotesController
    extends AutoDisposeFamilyAsyncNotifier<OrderNotes, String> {
  @override
  Future<OrderNotes> build(String arg) {
    // Gộp đơn mang ghi chú sang đơn mới.
    ref.watch(orderRevisionProvider);
    return ref.watch(ordersApiProvider).notes(arg);
  }

  Future<void> loadOlder() async {
    final cur = state.valueOrNull;
    final cursor = cur?.next;
    if (cur == null || cursor == null) return;
    final more = await ref.read(ordersApiProvider).notes(arg, cursor: cursor);
    // Danh sách đã đọc lại trong lúc chờ: bỏ trang vừa tải.
    if (!identical(state.valueOrNull, cur)) return;
    final seen = {for (final n in cur.rows) n.id};
    state = AsyncData(
      OrderNotes([
        ...cur.rows,
        for (final n in more.rows)
          if (seen.add(n.id)) n,
      ], more.next),
    );
  }

  /// Trả về người được nhắc mà không xem được đơn (không được báo).
  Future<List<NotePerson>> add(String body, List<String> mentions) async {
    final api = ref.read(ordersApiProvider);
    final skipped = await api.addNote(arg, body, mentions);
    ref.invalidateSelf();
    return skipped;
  }

  Future<void> remove(String noteId) async {
    await ref.read(ordersApiProvider).removeNote(arg, noteId);
    ref.invalidateSelf();
  }
}

final orderNotesProvider = AsyncNotifierProvider.autoDispose
    .family<OrderNotesController, OrderNotes, String>(OrderNotesController.new);

/// Người xem được đơn, để nhắc tên.
final orderNotePeopleProvider = FutureProvider.autoDispose
    .family<List<NotePerson>, String>(
      (ref, orderId) => ref.watch(ordersApiProvider).notePeople(orderId),
    );
