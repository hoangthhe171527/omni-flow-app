import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/error/app_exception.dart';
import '../../../core/network/active_tenant.dart';
import '../../../core/utils/formatters.dart';
import '../../../security/session/session_controller.dart';
import '../../customers/customers.dart';
import '../data/order_draft_api.dart';
import '../domain/order_draft.dart';
import '../domain/presale.dart';
import '../domain/price_warning.dart';
import '../domain/sell_item.dart';
import 'inventory_providers.dart';

export '../data/order_draft_api.dart' show draftConflict, draftInUse;
export '../domain/order_draft.dart';
export '../domain/presale.dart';
export '../domain/sell_item.dart';

/// Giỏ đang hiện: bản máy chủ gần nhất + thao tác chưa gửi.
@immutable
class OrderDraftState {
  const OrderDraftState({
    this.server,
    this.fields = const DraftFields(),
    this.rows = const [],
    this.dirty = false,
    this.error,
    this.moved,
    this.placed,
  });

  /// null = chưa tải.
  final OrderDraft? server;
  final DraftFields fields;
  final List<DraftRow> rows;

  /// Còn thao tác máy chủ chưa nhận: số tiền đang cũ.
  final bool dirty;

  /// Lỗi tải hoặc lỗi gửi gần nhất.
  final Object? error;

  /// Các dòng máy khác vừa đổi; null = không có gì để báo.
  final Set<String>? moved;

  /// Đơn đã tạo từ chính giỏ này ở máy khác.
  final List<DraftPlacedOrder>? placed;

  bool get loading => server == null && error == null;

  /// Máy chủ không nhận nội dung vừa gửi: thao tác đã bị bỏ.
  bool get refused => server != null && error != null && isRefused(error!);

  /// Chưa gửi được (mất mạng, máy chủ lỗi): thao tác còn giữ, sẽ gửi lại.
  bool get unsaved => dirty && error != null && !isRefused(error!);

  static bool isRefused(Object e) =>
      e is ValidationException ||
      e is ForbiddenException ||
      e is NotFoundException ||
      e is RequestRejectedException;

  Set<String> get sources => {for (final l in fields.lines) l.source};
}

/// Khách của giỏ nhìn từ một danh sách hàng: bảng giá, chiết khấu.
final draftBuyerProvider = Provider<Buyer>((ref) {
  final s = ref.watch(orderDraftProvider);
  return Buyer.ofDraft(s.server, s.fields);
});

/// Khách của một đơn hoặc báo giá đã có: bảng giá theo chứng từ, chiết khấu
/// theo khách.
Buyer buyerOf(Customer? c, String? priceMode) => Buyer(
  level: priceMode == DraftPrice.wholesale.name
      ? DraftPrice.wholesale
      : DraftPrice.retail,
  dealer: c?.isDealer ?? false,
  discountPct: (c?.discountPct ?? 0).toDouble(),
);

/// Hàng của lô chưa về còn bán trước được.
final presaleLotsProvider = FutureProvider.autoDispose<List<PresaleLot>>((ref) {
  watchInventoryUnits(ref);
  return ref.watch(inventoryApiProvider).presaleLots();
});

/// Thêm hàng vào đơn đang mở, giá như đang hiện ở sheet chọn. Trả câu cảnh báo
/// giá (nếu có). Hỏng cũng đọc lại: món vừa bị đơn khác giữ.
Future<String?> addToOpenOrder(
  WidgetRef ref, {
  required String customerId,
  required String orderId,
  required List<DraftPick> picks,
}) async {
  final revision = ref.read(inventoryRevisionProvider.notifier);
  try {
    final warnings = await ref
        .read(inventoryApiProvider)
        .addToOrder(
          appendOrderBody(
            customerId: customerId,
            orderId: orderId,
            lines: [
              for (final p in picks)
                p.line.copyWith(unitPrice: () => p.hint.suggestedPrice),
            ],
          ),
        );
    return priceWarningText(warnings, Formatters.money);
  } finally {
    revision.state++;
  }
}

final orderDraftProvider =
    NotifierProvider<OrderDraftController, OrderDraftState>(
      OrderDraftController.new,
    );

/// Đồng bộ giỏ với máy chủ, cùng cách làm với web `order-draft-sync.ts`: thao
/// tác hiện ngay, gom [saveDelay] rồi gửi cả giỏ kèm `rev`. Máy khác vừa đổi
/// (409) → lấy giỏ mới rồi áp lại thao tác chưa gửi, nên không bên nào mất dòng.
///
/// Không tự huỷ: rời màn Tạo đơn khi đang gom thì lượt gửi vẫn đi. Đổi người
/// hoặc đổi công ty thì dựng lại từ đầu.
class OrderDraftController extends Notifier<OrderDraftState> {
  static const saveDelay = Duration(milliseconds: 400);

  /// Mất mạng hoặc máy khác đang tạo đơn: thử lại sau ngần này.
  static const retryDelay = Duration(seconds: 3);

  /// Trần số lần áp lại liên tiếp khi giỏ cứ bị đổi.
  static const maxReplays = 5;

  late OrderDraftApi _api;
  OrderDraft? _server;
  List<DraftOp> _ops = [];
  final Map<String, DraftHint> _hints = {};
  Timer? _timer;
  Future<void>? _sending;
  Future<void>? _loading;
  Object? _error;
  Set<String>? _moved;
  List<DraftPlacedOrder>? _placed;

  /// Tăng khi đổi người / công ty: câu trả lời của phiên cũ bị bỏ.
  int _epoch = 0;

  @override
  OrderDraftState build() {
    ref.watch(activeTenantIdProvider);
    ref.watch(sessionProvider.select((s) => s.user?.id));
    _api = ref.watch(orderDraftApiProvider);
    _epoch++;
    _server = null;
    _ops = [];
    _hints.clear();
    _sending = null;
    _loading = null;
    _error = null;
    _moved = null;
    _placed = null;
    ref.onDispose(() {
      _epoch++;
      _timer?.cancel();
      _timer = null;
    });
    return const OrderDraftState();
  }

  /// Đọc lại giỏ (mở màn, quay lại app). Đang có thao tác chưa gửi thì bản gửi
  /// tự biết giỏ đã đổi.
  Future<void> load() => _loading ??= _load(_epoch);

  Future<void> _load(int epoch) async {
    try {
      final s = await _api.get();
      if (epoch != _epoch) return;
      _error = null;
      if (_sending == null) _adopt(s, notice: _server != null);
    } catch (e) {
      if (epoch == _epoch) _error = e;
    } finally {
      if (epoch == _epoch) {
        _loading = null;
        _emit();
      }
    }
  }

  void apply(DraftOp op) {
    final before = _fields;
    if (before.sameAs(op(before))) return;
    _ops.add(op);
    _error = null;
    _emit();
    _schedule(saveDelay);
  }

  void add(List<DraftPick> picks) {
    if (picks.isEmpty) return;
    for (final p in picks) {
      _hints[p.line.key] = p.hint;
    }
    apply(DraftOps.add([for (final p in picks) p.line]));
  }

  /// Gợi ý cho dòng đổi sang cây khác (máy chủ chưa trả lời).
  void swapUnit(String key, DraftPick next) {
    _hints[key] = next.hint;
    _server = _server == null ? null : _withoutInfo(_server!, key);
    apply(
      DraftOps.patch(
        key,
        (l) => l.copyWith(unitId: next.line.unitId, unitPrice: () => null),
      ),
    );
  }

  /// Gửi hết thao tác đang chờ; ném lỗi nếu máy chủ không nhận.
  Future<OrderDraft> flush() async {
    _cancelTimer();
    if (_server == null) await load();
    for (var i = 0; _ops.isNotEmpty && i <= maxReplays; i++) {
      await _send();
      if (_error case final e?) throw e;
    }
    final s = _server;
    if (s == null) throw _error ?? const NetworkException('Không tải được.');
    return s;
  }

  Future<void> clear() async {
    _cancelTimer();
    await _sending;
    _ops = [];
    final epoch = _epoch;
    final s = await _api.clear();
    if (epoch != _epoch) return;
    _hints.clear();
    _adopt(s, notice: false);
    _emit();
  }

  /// Tạo đơn từ giỏ: gửi nốt thao tác đang chờ rồi tạo. Giỏ vừa đổi ở máy khác
  /// → không tạo, giỏ mới hiện trên màn; đã ra đơn ở máy khác →
  /// [OrderDraftState.placed]. Cả hai trả null.
  Future<List<DraftPlacedOrder>?> place({
    String? owner,
    Map<String, int?>? lineWarranties,
  }) async {
    final movedBefore = _moved != null;
    final rev = (await flush()).rev;
    if (_placed != null || (_moved != null && !movedBefore)) return null;
    try {
      final orders = await _api.place(
        rev,
        owner: owner,
        lineWarranties: lineWarranties,
      );
      ref.read(inventoryRevisionProvider.notifier).state++;
      dismiss();
      await load();
      dismiss();
      return orders;
    } catch (e) {
      ref.read(inventoryRevisionProvider.notifier).state++;
      if (draftConflict(e) case final c?) {
        _replace(c.data, orders: c.orders, elsewhere: true);
        return null;
      }
      // Hỏng (cây vừa bị giữ): giỏ đang xem đã cũ.
      unawaited(load());
      rethrow;
    }
  }

  /// Lưu giỏ thành báo giá rồi xoá giỏ.
  Future<({String id, String no})> saveAsQuote() async {
    final saved = await ref
        .read(inventoryApiProvider)
        .createQuote(quoteFromDraft(await flush()));
    ref.read(inventoryRevisionProvider.notifier).state++;
    try {
      await clear();
    } catch (_) {
      // Báo giá đã lưu; giỏ chưa xoá được thì người bán tự xoá.
      unawaited(load());
    }
    return saved;
  }

  /// Đưa báo giá vào giỏ.
  Future<void> takeQuote(String quoteId, {bool replace = false}) async {
    await _sending;
    _replace(await _api.fromQuote(quoteId, replace: replace));
  }

  /// Đóng các báo "vừa đổi", "đã tạo ở máy khác".
  void dismiss() {
    _moved = null;
    _placed = null;
    _emit();
  }

  // ---------------- trong ----------------

  DraftFields get _fields =>
      _ops.fold(_server?.fields ?? const DraftFields(), (f, op) => op(f));

  void _replace(
    OrderDraft s, {
    List<DraftPlacedOrder> orders = const [],
    bool elsewhere = false,
  }) {
    _cancelTimer();
    _ops = [];
    if (orders.isNotEmpty) _placed = orders;
    _adopt(s, notice: elsewhere && orders.isEmpty);
    _emit();
  }

  void _adopt(OrderDraft next, {required bool notice}) {
    final old = _server;
    if (notice && old != null && old.rev != next.rev) {
      if (!old.fields.sameAs(next.fields)) {
        _moved = {...?_moved, ...old.fields.changedKeys(next.fields)};
      }
    }
    _server = next;
  }

  void _schedule(Duration after) {
    _cancelTimer();
    _timer = Timer(after, () => unawaited(_send()));
  }

  void _cancelTimer() {
    _timer?.cancel();
    _timer = null;
  }

  Future<void> _send() => _sending ??= _sendAll(_epoch);

  Future<void> _sendAll(int epoch) async {
    try {
      await _pump(epoch);
    } finally {
      if (epoch == _epoch) {
        _sending = null;
        if (_ops.isNotEmpty && _timer == null && _error == null) {
          _schedule(saveDelay);
        }
        _emit();
      }
    }
  }

  Future<void> _pump(int epoch) async {
    if (_server == null) {
      try {
        final s = await _api.get();
        if (epoch != _epoch) return;
        _server = s;
      } catch (e) {
        if (epoch == _epoch) _failed(e);
        return;
      }
    }
    for (var replay = 0; _ops.isNotEmpty; replay++) {
      final sent = _ops.length;
      final fields = _fields;
      if (fields.sameAs(_server!.fields)) {
        _ops = [];
        return;
      }
      try {
        final next = await _api.put(_server!.rev, fields);
        if (epoch != _epoch) return;
        _ops = _ops.sublist(sent);
        _adopt(next, notice: false);
        _error = null;
        _emit();
      } catch (e) {
        if (epoch != _epoch) return;
        final conflict = draftConflict(e);
        if (conflict == null) {
          // Máy chủ không nhận nội dung: bỏ các thao tác vừa gửi, giỏ về bản
          // cuối cùng máy chủ giữ.
          if (OrderDraftState.isRefused(e)) {
            _ops = _ops.sublist(sent);
            _error = e;
          } else {
            _failed(e);
          }
          return;
        }
        if (conflict.orders.isNotEmpty) {
          _ops = [];
          _placed = conflict.orders;
          _adopt(conflict.data, notice: false);
          return;
        }
        _adopt(conflict.data, notice: true);
        _emit();
        if (conflict.data.placing || replay >= maxReplays) {
          _failed(e);
          return;
        }
      }
    }
  }

  void _failed(Object e) {
    _error = e;
    if (_ops.isNotEmpty) _schedule(retryDelay);
  }

  void _emit() => state = OrderDraftState(
    server: _server,
    fields: _fields,
    rows: [for (final l in _fields.lines) _row(l)],
    dirty: _ops.isNotEmpty,
    error: _error,
    moved: _moved,
    placed: _placed,
  );

  DraftRow _row(DraftLine l) {
    final info = _server?.infos[l.key] ?? _hints[l.key];
    final suggested = info?.suggestedPrice;
    return DraftRow(
      l,
      info ?? const DraftLineInfo(),
      suggested: suggested,
      // Vừa gõ giá mà máy chủ chưa trả lời: dùng giá đang gõ.
      price: l.unitPrice ?? suggested ?? info?.price ?? 0,
    );
  }

  static OrderDraft _withoutInfo(OrderDraft s, String key) => OrderDraft(
    rev: s.rev,
    fields: s.fields,
    placing: s.placing,
    infos: {
      for (final e in s.infos.entries)
        if (e.key != key) e.key: e.value,
    },
    customer: s.customer,
    priceLevel: s.priceLevel,
    groups: s.groups,
    totals: s.totals,
    creditLimit: s.creditLimit,
    creditDebt: s.creditDebt,
    creditAfter: s.creditAfter,
    warnings: s.warnings,
  );
}
