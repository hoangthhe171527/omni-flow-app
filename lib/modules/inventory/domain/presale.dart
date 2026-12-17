/// Lô chưa về còn mở bán trước — `presale[]` và `presale_items[]` của
/// `GET /sales/preorders`.
library;

import 'package:flutter/foundation.dart';

import '../../../core/utils/json.dart';
import 'order_draft.dart';
import 'sell_item.dart';

/// Một dòng còn mở bán trước của lô: cây gom theo model ([iids]) hoặc một dòng
/// hàng mới chờ lô ([nid]).
@immutable
class PresaleEntry {
  const PresaleEntry({
    required this.label,
    this.iids = const [],
    this.nid,
    this.openQty = 0,
    this.ws,
    this.rt,
  });

  final String label;
  final List<String> iids;
  final String? nid;
  final int openQty;
  final double? ws;
  final double? rt;

  bool get isItem => nid != null;
  int get open => isItem ? openQty : iids.length;
}

@immutable
class PresaleLot {
  const PresaleLot({
    required this.lotId,
    this.lotCode = '',
    this.eta,
    this.entries = const [],
  });

  /// Gom theo lô, giữ thứ tự máy chủ.
  static List<PresaleLot> parse(Map<String, dynamic> j) {
    final heads = <String, (String, String?)>{};
    final byModel = <String, Map<String, List<Map<String, dynamic>>>>{};
    final items = <String, List<PresaleEntry>>{};
    void head(Map<String, dynamic> p) => heads.putIfAbsent(
      p.strOr('lot_id', ''),
      () => (p.strOr('lot_code', ''), p.str('eta')),
    );
    for (final p in j.mapList('presale')) {
      head(p);
      byModel
          .putIfAbsent(p.strOr('lot_id', ''), () => {})
          .putIfAbsent(p.strOr('model', p.strOr('brand', '')), () => [])
          .add(p);
    }
    for (final p in j.mapList('presale_items')) {
      final open = p.intOr('open_qty');
      if (open < 1) continue;
      head(p);
      items
          .putIfAbsent(p.strOr('lot_id', ''), () => [])
          .add(
            PresaleEntry(
              label: [
                p.str('brand'),
                p.str('model'),
              ].whereType<String>().where((x) => x.isNotEmpty).join(' '),
              nid: p.strOr('nid', ''),
              openQty: open,
              ws: p.dbl('ws'),
              rt: p.dbl('rt'),
            ),
          );
    }
    return [
      for (final MapEntry(key: id, value: (code, eta)) in heads.entries)
        PresaleLot(
          lotId: id,
          lotCode: code,
          eta: eta,
          entries: [
            for (final MapEntry(key: model, value: rows)
                in (byModel[id] ?? const {}).entries)
              PresaleEntry(
                label: model,
                iids: [for (final r in rows) r.strOr('iid', '')],
                ws: rows.first.dbl('ws'),
                rt: rows.first.dbl('rt'),
              ),
            ...?items[id],
          ],
        ),
    ];
  }

  final String lotId;
  final String lotCode;

  /// Y-m-d dự kiến về.
  final String? eta;

  /// Cây theo model (thứ tự gặp), rồi hàng mới.
  final List<PresaleEntry> entries;

  /// Model → số cây (chỉ cây).
  Map<String, int> get models => {
    for (final e in entries)
      if (!e.isItem) e.label: e.iids.length,
  };

  int get units =>
      entries.fold(0, (sum, e) => sum + (e.isItem ? 0 : e.iids.length));

  /// Số chiếc hàng mới còn đặt được.
  int get items => entries.fold(0, (sum, e) => sum + e.openQty);

  /// [qty] cây đầu còn chưa có trong giỏ ([taken] = `DraftLine.source`), hoặc
  /// [qty] chiếc hàng mới.
  List<DraftPick> picks(
    PresaleEntry e,
    int qty,
    Buyer buyer, {
    Set<String> taken = const {},
  }) {
    DraftPick of(DraftLine line, {int? available}) => (
      line: line,
      hint: DraftLineInfo(
        kind: DraftKind.lot,
        label: e.label,
        lot: DraftLot(id: lotId, code: lotCode, eta: eta),
        suggestedPrice: sellPrice(e.ws?.round(), e.rt?.round(), buyer),
        available: available,
        wholesale: e.ws?.round(),
        retail: e.rt?.round(),
      ),
    );
    if (e.nid case final nid?) {
      return [
        of(DraftLine.lotItem(lotId, nid, qty: qty), available: e.openQty),
      ];
    }
    return [
      for (final iid in freeIids(e, taken).take(qty))
        of(DraftLine.lotUnit(lotId, iid)),
    ];
  }

  Iterable<String> freeIids(PresaleEntry e, Set<String> taken) =>
      e.iids.where((iid) => !taken.contains('l:$lotId:$iid'));

  /// Số còn thêm được vào giỏ.
  int openFor(PresaleEntry e, Set<String> taken) => e.isItem
      ? (taken.contains('n:$lotId:${e.nid}') ? 0 : e.openQty)
      : freeIids(e, taken).length;
}
