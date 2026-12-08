import '../../../core/domain/industry_vocabulary.dart';
import '../../../core/utils/json.dart';
import 'nk_models.dart';

/// Một dòng nhật ký hệ thống của lô (`GET /audit/logs?target_type=kho_lot`).
class NkAuditEntry {
  const NkAuditEntry({
    required this.id,
    required this.action,
    required this.at,
    this.fields = const [],
    this.line,
  });

  factory NkAuditEntry.fromJson(Map<String, dynamic> j) {
    final p = j.child('payload');
    return NkAuditEntry(
      id: j.strOr('id', ''),
      action: j.strOr('action', ''),
      at: j.strOr('created_at', ''),
      fields: p.child('fields').keys.toList(),
      line: p.child('line_change').str('description'),
    );
  }

  final String id;
  final String action;

  /// ISO có giờ (UTC).
  final String at;
  final List<String> fields;

  /// Câu có sẵn của nhật ký (sửa giá đặt trước…).
  final String? line;
}

/// Một dòng Lịch sử lô: [at] là ngày `YYYY-MM-DD` (mốc của lô) hoặc ISO có
/// giờ (nhật ký).
class NkHistoryRow {
  const NkHistoryRow({required this.key, required this.at, required this.text});

  final String key;
  final String at;
  final String text;

  bool get hasTime => at.length > 10;
}

/// Tên trường trong "Sửa lô X: …" (web `kho.json` `lotNk.field`). Getter vì
/// có từ vựng ngành (Vocab đổi theo công ty).
Map<String, String> get _fieldNames => {
  'code': 'mã lô',
  'supplier_name': 'nhà cung cấp',
  'invoice': 'số invoice',
  'invoice_fx': 'giá invoice',
  // Nhật ký cũ (trước đa ngành Đợt 4) ghi tên trường ¥.
  'invoice_yen': 'giá invoice',
  'status': 'trạng thái',
  'ordered_at': 'ngày đặt',
  'delivered_at': 'ngày giao hàng',
  'eta': 'dự kiến về',
  'rate': 'tỉ lệ',
  'inco': 'điều kiện giao',
  'inco_place': 'địa điểm giao',
  'container': 'số container',
  'seal': 'số seal',
  'note': 'ghi chú',
  'vat_into_cost': 'VAT',
  'presale_mode': 'mở bán trước',
  'units': 'số ${Vocab.unit}',
  'news_qty': 'hàng mới',
};

/// Số dòng tối đa (web `HISTORY_ROWS`).
const nkHistoryRows = 12;

/// Gộp mốc có sẵn trong lô (đặt hàng, đổi chặng, nhập kho) với nhật ký hệ
/// thống (chỉ người xem được nhật ký) — mới nhất trước, tối đa 12 dòng. Như
/// web `LotHistoryCard` (`lot-nk-panels.tsx`).
List<NkHistoryRow> nkLotHistory(NkLot lot, List<NkAuditEntry> audit) {
  final out = <NkHistoryRow>[
    if (lot.orderedAt case final d?)
      NkHistoryRow(key: 'ordered', at: d, text: 'Đặt hàng'),
    for (final (i, e) in lot.shipLog.indexed)
      if (e.stage != NkStage.ordered)
        NkHistoryRow(
          key: 'stage$i',
          at: e.at,
          text: 'Chuyển chặng: ${e.stage.labelFor(lot.originJp)}',
        ),
    if (lot.receivedAt case final d?)
      NkHistoryRow(key: 'received', at: d, text: 'Nhập kho lô ${lot.code}'),
    for (final a in audit)
      NkHistoryRow(
        key: a.id,
        at: a.at,
        text: a.action == 'created'
            ? 'Tạo lô ${lot.code}'
            : (a.line ??
                  'Sửa lô ${lot.code}: ${a.fields.map((f) => _fieldNames[f] ?? f).join(', ')}'),
      ),
  ]..sort((a, b) => b.at.compareTo(a.at));
  return out.take(nkHistoryRows).toList();
}
