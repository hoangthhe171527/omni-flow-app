import '../../../core/utils/formatters.dart';
import '../../../core/utils/json.dart';

/// Kết nối Claude trên app (MCP Đợt 4 — hợp đồng
/// `omni-flow-docs/api/mcp/03-KHOA-VA-DUYET.md` §4–§5). App KHÔNG có cài đặt
/// quản trị: chỉ báo đề xuất, duyệt / từ chối, và một dòng trạng thái ở Tài
/// khoản. Khoá, giới hạn cho AI, nhật ký, tắt khẩn cấp ở web.
abstract final class McpPermissions {
  static const use = 'mcp.use';
  static const manage = 'mcp.manage';
  static const any = [use, manage];
}

/// Trạng thái một đề xuất (`McpProposal.trang_thai`).
abstract final class McpProposalStatus {
  static const cho = 'cho';
  static const dangChay = 'dang_chay';
  static const daDuyet = 'da_duyet';
  static const tuChoi = 'tu_choi';
  static const hetHan = 'het_han';
  static const daDoi = 'da_doi';
  static const loi = 'loi';
  static const huy = 'huy';

  static const labels = {
    cho: 'Chờ duyệt',
    dangChay: 'Đang chạy',
    daDuyet: 'Đã duyệt',
    tuChoi: 'Đã từ chối',
    hetHan: 'Hết hạn',
    daDoi: 'Bản ghi đã đổi',
    loi: 'Chạy lỗi',
    huy: 'Đã huỷ',
  };

  static String labelOf(String key) => labels[key] ?? key;
}

/// Tên miền (đoạn đầu mã thao tác) cho người đọc; miền lạ giữ nguyên mã.
String mcpDomainLabel(String mien) => switch (mien) {
  'finance' => 'Tài chính',
  'inventory' || 'kho' => 'Kho',
  'import' || 'imports' => 'Nhập khẩu',
  'inbox' || 'conversations' || 'channels' => 'Hộp thư',
  'chat' => 'Nhắn tin',
  'tasks' || 'projects' || 'plans' => 'Công việc',
  'sales' || 'orders' => 'Bán hàng',
  'customers' || 'crm' || 'opportunities' => 'Khách hàng',
  'hr' => 'Nhân sự',
  'kpi' => 'KPI',
  'feedback' => 'Góp ý',
  'authorization' ||
  'membership' ||
  'tenant' ||
  'identity' ||
  'organization' ||
  'feature_flag' ||
  'system_option' ||
  'mcp' => 'Quản trị',
  _ => mien,
};

class McpPerson {
  const McpPerson({required this.id, this.name});

  static McpPerson? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final j = raw.cast<String, dynamic>();
    final id = j.str('id');
    return id == null ? null : McpPerson(id: id, name: j.str('ten'));
  }

  final String id;
  final String? name;
}

/// Một dòng tham số để hiện (đã che theo API: `xem_truoc.tham_so`).
class McpParam {
  const McpParam(this.key, this.label, this.value);

  final String key;
  final String label;
  final String value;
}

/// Kết quả lượt duyệt (`ket_qua{ma, id?, thong_bao?, loi_truong?}`).
class McpResult {
  const McpResult({required this.code, this.message, this.fieldErrors = ''});

  static McpResult? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final j = raw.cast<String, dynamic>();
    final code = j.str('ma');
    if (code == null) return null;
    final fields = j['loi_truong'];
    return McpResult(
      code: code,
      message: j.str('thong_bao'),
      fieldErrors: fields is Map
          ? [
              for (final e in fields.entries)
                '${e.key}: ${e.value is List ? (e.value as List).join(', ') : e.value}',
            ].join('\n')
          : '',
    );
  }

  final String code;
  final String? message;
  final String fieldErrors;

  bool get ok => code == 'ok';
}

/// Một đề xuất (`McpProposal`, §4).
class McpProposal {
  const McpProposal({
    required this.id,
    required this.status,
    required this.operationId,
    required this.description,
    required this.rank,
    required this.domain,
    this.params = const [],
    this.amount,
    this.reason,
    this.proposer,
    this.keyId,
    this.mode = 'chat',
    this.expiresAt,
    this.createdAt,
    this.approver,
    this.decidedAt,
    this.rejectReason,
    this.result,
    this.canApprove = false,
    this.link,
  });

  factory McpProposal.fromJson(Map<String, dynamic> j) {
    final op = j.child('thao_tac');
    final preview = j.child('xem_truoc');
    // Hiện bản ĐÃ CHE (`xem_truoc.tham_so`); thiếu xem trước mới dùng
    // `tham_so` (bản đủ để chạy — API vẫn che theo vai ở controller).
    final shown = preview['tham_so'] is Map
        ? preview.child('tham_so')
        : j.child('tham_so');
    final params = <McpParam>[];
    int? amount;
    for (final e in shown.entries) {
      final v = e.value;
      if (v == null) continue;
      if (amount == null && _moneyKeys.contains(e.key) && v is num) {
        amount = v.round();
        continue;
      }
      params.add(McpParam(e.key, _labelOf(e.key), _valueOf(v)));
    }
    return McpProposal(
      id: j.strOr('id', ''),
      status: j.strOr('trang_thai', McpProposalStatus.cho),
      operationId: op.strOr('id', ''),
      description: op.str('mo_ta') ?? preview.str('mo_ta') ?? '',
      rank: op.strOr('hang', ''),
      domain: op.str('mien') ?? op.strOr('id', '').split('.').first,
      params: params,
      amount: amount,
      reason: j.str('ly_do'),
      proposer: McpPerson.fromJson(j['nguoi_de_xuat']),
      keyId: j.str('khoa_id'),
      mode: j.strOr('che_do', 'chat'),
      expiresAt: DateUtilsX.parse(j['het_han']),
      createdAt: DateUtilsX.parse(j['tao_luc']),
      approver: McpPerson.fromJson(j['nguoi_duyet']),
      decidedAt: DateUtilsX.parse(j['duyet_luc']),
      rejectReason: j.str('ly_do_tu_choi'),
      result: McpResult.fromJson(j['ket_qua']),
      canApprove: j.flag('duyet_duoc'),
      link: j.str('link'),
    );
  }

  final String id;
  final String status;
  final String operationId;

  /// Mô tả thao tác (`thao_tac.mo_ta`), vd "Ghi chi phí".
  final String description;
  final String rank;
  final String domain;
  final List<McpParam> params;

  /// Số tiền tách khỏi [params] để hiện lớn (đồng, đủ số).
  final int? amount;

  /// Lý do Claude ghi kèm đề xuất.
  final String? reason;
  final McpPerson? proposer;
  final String? keyId;

  /// `chat` (trong cuộc trò chuyện) | `tu_dong` (khoá kết nối chạy tự động).
  final String mode;
  final DateTime? expiresAt;
  final DateTime? createdAt;
  final McpPerson? approver;
  final DateTime? decidedAt;
  final String? rejectReason;
  final McpResult? result;

  /// `duyet_duoc` của API: quyền tuyến + luật tự duyệt, đã tính ở máy chủ.
  final bool canApprove;
  final String? link;

  String get domainLabel => mcpDomainLabel(domain);

  bool get viaKey => mode == 'tu_dong' || keyId != null;

  /// Còn chờ VÀ chưa quá hạn theo đồng hồ máy ([now] cho test).
  bool pendingAt(DateTime now) =>
      status == McpProposalStatus.cho &&
      (expiresAt == null || expiresAt!.isAfter(now));

  /// Trạng thái để vẽ: đề xuất còn `cho` mà đã quá hạn ở máy → `het_han`
  /// (máy chủ hết hạn lười, lượt đọc sau sẽ trả đúng).
  String statusAt(DateTime now) =>
      status == McpProposalStatus.cho && !pendingAt(now)
      ? McpProposalStatus.hetHan
      : status;

  bool proposedBy(String? userId) =>
      userId != null && proposer != null && proposer!.id == userId;

  /// Nút Duyệt bật: còn chờ, chưa hết hạn, API nói duyệt được.
  bool canApproveAt(DateTime now) => pendingAt(now) && canApprove;

  /// Nút Từ chối / Rút: người duyệt được, hoặc chính người đề xuất (§4).
  bool canRejectAt(DateTime now, String? userId) =>
      pendingAt(now) && (canApprove || proposedBy(userId));

  /// "còn 68 giờ" / "còn 25 phút" / null khi không còn chờ.
  String? remainingAt(DateTime now) {
    if (!pendingAt(now) || expiresAt == null) return null;
    final left = expiresAt!.difference(now);
    if (left.inHours >= 1) return 'còn ${left.inHours} giờ';
    final minutes = left.inMinutes < 1 ? 1 : left.inMinutes;
    return 'còn $minutes phút';
  }

  McpProposal copyWithStatus(String next) => McpProposal(
    id: id,
    status: next,
    operationId: operationId,
    description: description,
    rank: rank,
    domain: domain,
    params: params,
    amount: amount,
    reason: reason,
    proposer: proposer,
    keyId: keyId,
    mode: mode,
    expiresAt: expiresAt,
    createdAt: createdAt,
    approver: approver,
    decidedAt: decidedAt,
    rejectReason: rejectReason,
    result: result,
    canApprove: canApprove,
    link: link,
  );

  static const _moneyKeys = {
    'so_tien',
    'amount',
    'tong_tien',
    'total',
    'gia_tri',
    'amount_vnd',
  };

  static const _labels = {
    'lot_id': 'Lô',
    'lo': 'Lô',
    'ma_lo': 'Lô',
    'order_id': 'Đơn hàng',
    'don_hang': 'Đơn hàng',
    'customer_id': 'Khách hàng',
    'khach_hang': 'Khách hàng',
    'supplier': 'Nhà cung cấp',
    'nha_cung_cap': 'Nhà cung cấp',
    'account': 'Tài khoản',
    'tai_khoan': 'Tài khoản',
    'chung_tu': 'Chứng từ',
    'attachment': 'Chứng từ',
    'gia_von': 'Giá vốn',
    'so_luong': 'Số lượng',
    'quantity': 'Số lượng',
    'nguoi_nhan': 'Người nhận',
    'han': 'Hạn',
    'due_date': 'Hạn',
    'date': 'Ngày',
    'ngay': 'Ngày',
    'ngay_chi': 'Ngày chi',
    'note': 'Ghi chú',
    'ghi_chu': 'Ghi chú',
    'description': 'Mô tả',
    'mo_ta': 'Mô tả',
    'title': 'Tiêu đề',
    'tieu_de': 'Tiêu đề',
    'content': 'Nội dung',
    'noi_dung': 'Nội dung',
    'text': 'Nội dung',
    'category': 'Danh mục',
    'danh_muc': 'Danh mục',
    'id': 'Mã',
    'status': 'Trạng thái',
    'period': 'Kỳ',
    'ky': 'Kỳ',
  };

  static String _labelOf(String key) {
    final known = _labels[key];
    if (known != null) return known;
    final words = key.replaceAll(RegExp(r'[_\-.]+'), ' ').trim();
    if (words.isEmpty) return key;
    return words[0].toUpperCase() + words.substring(1);
  }

  static String _valueOf(Object v) => switch (v) {
    bool b => b ? 'Có' : 'Không',
    num n when n == n.roundToDouble() => Formatters.number(n),
    List<dynamic> l => l.map((e) => e is Map ? '{…}' : '$e').join(', '),
    Map<dynamic, dynamic> m =>
      m.entries.map((e) => '${e.key}: ${e.value}').join(' · '),
    _ => '$v',
  };
}

/// Một khoá kết nối (`McpConnectionKey`, §2) — chỉ đọc trên app.
class McpKey {
  const McpKey({
    required this.id,
    required this.name,
    required this.status,
    this.lastUsedAt,
  });

  factory McpKey.fromJson(Map<String, dynamic> j) => McpKey(
    id: j.strOr('id', ''),
    name: j.strOr('ten', ''),
    status: j.strOr('trang_thai', 'hoat_dong'),
    lastUsedAt: DateUtilsX.parse(j['dung_cuoi_luc']),
  );

  final String id;
  final String name;
  final String status;
  final DateTime? lastUsedAt;

  bool get active => status == 'hoat_dong';
}

/// `GET /mcp/ket-noi` — phần app cần.
class McpConnectionInfo {
  const McpConnectionInfo({
    required this.enabled,
    this.stoppedAt,
    this.mayUse = false,
    this.mayManage = false,
  });

  factory McpConnectionInfo.fromJson(Map<String, dynamic> j) {
    final quyen = j.child('quyen');
    return McpConnectionInfo(
      enabled: j.flag('ket_noi_claude'),
      stoppedAt: DateUtilsX.parse(j['tat_khan_cap_luc']),
      mayUse: quyen.flag('mcp_use'),
      mayManage: quyen.flag('mcp_manage'),
    );
  }

  final bool enabled;
  final DateTime? stoppedAt;
  final bool mayUse;
  final bool mayManage;
}

/// Trạng thái gộp cho dòng "Kết nối Claude" ở Tài khoản và màn trạng thái.
class McpStatus {
  const McpStatus({
    required this.info,
    this.keys = const [],
    this.pending = const [],
  });

  final McpConnectionInfo info;

  /// Khoá còn hiệu lực của tôi.
  final List<McpKey> keys;

  /// Đề xuất đang chờ mà tôi thấy được (của tôi + tôi duyệt được).
  final List<McpProposal> pending;

  List<McpProposal> get forMe => [
    for (final p in pending)
      if (p.canApprove) p,
  ];

  List<McpProposal> get others => [
    for (final p in pending)
      if (!p.canApprove) p,
  ];

  DateTime? get lastKeyUse {
    DateTime? last;
    for (final k in keys) {
      final at = k.lastUsedAt;
      if (at != null && (last == null || at.isAfter(last))) last = at;
    }
    return last;
  }

  /// "Đang bật · 2 khoá · 3 chờ duyệt" — phần nào bằng 0 thì bỏ.
  String get summary {
    if (info.stoppedAt != null && !info.enabled) return 'Đã tắt khẩn cấp';
    if (!info.enabled) return 'Đang tắt';
    final waiting = forMe.length;
    return [
      'Đang bật',
      if (keys.isNotEmpty) '${keys.length} khoá',
      if (waiting > 0) '$waiting chờ duyệt',
    ].join(' · ');
  }
}
