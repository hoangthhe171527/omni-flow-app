import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_envelope.dart';
import '../../../core/network/paged_list.dart';
import '../../../security/session/session_controller.dart';
import '../../inventory/inventory.dart';
import '../data/quotes_api.dart';
import '../domain/quote.dart';
import '../domain/quote_permissions.dart';

export '../data/quotes_api.dart' show QuotesApi, quotesApiProvider;

final quoteAccessProvider = Provider<QuoteAccess>(
  (ref) => QuoteAccess.of(ref.watch(accessProvider)),
);

/// Tăng sau mỗi lượt ghi báo giá — danh sách, số đếm và chi tiết đọc lại.
final quoteRevisionProvider = StateProvider<int>((ref) => 0);

void bumpQuotes(WidgetRef ref) =>
    ref.read(quoteRevisionProvider.notifier).state++;

/// Danh sách theo trạng thái (null = tất cả), mới nhất trước; tải thêm khi
/// cuộn. Kho đổi thì tình trạng món cũng đổi nên đọc lại.
class QuotesListController extends PagedListController<Quote, QuoteStatus?> {
  @override
  void watchChanges() {
    ref.watch(quoteRevisionProvider);
    ref.watch(inventoryRevisionProvider);
  }

  @override
  Future<Paged<Quote>> fetch(int page) => ref
      .read(quotesApiProvider)
      .list(status: arg, page: page, perPage: PagedListController.pageSize);

  @override
  String idOf(Quote row) => row.id;
}

final quotesListProvider = AsyncNotifierProvider.autoDispose
    .family<QuotesListController, PagedListState<Quote>, QuoteStatus?>(
      QuotesListController.new,
    );

/// Số báo giá mỗi trạng thái + tổng tiền đang chờ khách trả lời.
typedef QuoteStats = ({
  Map<QuoteStatus, int> counts,

  /// null = nhiều hơn một trang, không cộng từ phần đã tải.
  double? waiting,
});

final quoteStatsProvider = FutureProvider.autoDispose<QuoteStats>((ref) async {
  ref.watch(quoteRevisionProvider);
  ref.watch(inventoryRevisionProvider);
  final api = ref.watch(quotesApiProvider);
  final pages = await Future.wait([
    for (final s in QuoteStatus.values)
      api.list(status: s, perPage: s == QuoteStatus.sent ? 100 : 1),
  ]);
  final sent = pages[QuoteStatus.sent.index];
  return (
    counts: {
      for (final s in QuoteStatus.values) s: pages[s.index].pagination.total,
    },
    waiting: sent.hasMore
        ? null
        : sent.items.fold<double>(0, (a, q) => a + q.total),
  );
});

final quoteProvider = FutureProvider.autoDispose.family<Quote, String>((
  ref,
  id,
) {
  ref.watch(quoteRevisionProvider);
  ref.watch(inventoryRevisionProvider);
  return ref.watch(quotesApiProvider).get(id);
});

/// Tìm báo giá trên máy chủ ở mọi trạng thái.
Future<List<Quote>> searchQuotes(WidgetRef ref, String text) async =>
    (await ref.read(quotesApiProvider).list(search: text.trim())).items;

/// Lệnh ghi của báo giá; màn gọi qua đây rồi [bumpQuotes] để đọc lại.
Future<Quote> updateQuote(
  WidgetRef ref,
  String id,
  Map<String, Object?> body,
) => ref.read(quotesApiProvider).update(id, body);

Future<Quote> copyQuote(WidgetRef ref, Quote from) =>
    ref.read(quotesApiProvider).create(from.copyBody());

Future<Quote> approveQuote(WidgetRef ref, String id) =>
    ref.read(quotesApiProvider).approve(id);

Future<Quote> rejectQuote(WidgetRef ref, String id, String reason) =>
    ref.read(quotesApiProvider).reject(id, reason);

Future<void> deleteQuote(WidgetRef ref, String id) =>
    ref.read(quotesApiProvider).delete(id);

/// Lên đơn rồi báo Kho + Đơn hàng đọc lại (hàng vừa giữ cho đơn). Hỏng cũng
/// đọc lại: món vừa bị đơn khác giữ.
Future<({List<String> orderIds, bool created})> convertQuote(
  WidgetRef ref,
  String id,
) async {
  final stock = ref.read(inventoryRevisionProvider.notifier);
  try {
    return await ref.read(quotesApiProvider).convert(id);
  } finally {
    stock.state++;
  }
}
