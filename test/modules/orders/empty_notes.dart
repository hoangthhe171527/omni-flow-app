import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:omni_app/modules/orders/application/order_notes_providers.dart';
import 'package:omni_app/modules/orders/domain/order_note.dart';

/// Màn đơn không có ghi chú: test không nhắm tới ghi chú khỏi gọi mạng thật.
final emptyOrderNotes = <Override>[
  orderNotesProvider.overrideWith(_EmptyNotes.new),
  orderNotePeopleProvider.overrideWith((ref, id) async => const []),
];

class _EmptyNotes extends OrderNotesController {
  @override
  Future<OrderNotes> build(String arg) async => const OrderNotes([], null);
}
