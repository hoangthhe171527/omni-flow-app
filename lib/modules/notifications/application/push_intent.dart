part of 'push_notifications.dart';

/// The kind of screen a push wants opened.
enum PushTarget {
  conversation,
  task,
  // Nhắn tin nội bộ (omni-flow-docs/api/chat-noi-bo CN-4): [PushIntent.id] là phòng,
  // [PushIntent.messageId] là tin được nhắc (cuộn tới).
  chatRoom,
  // Góp ý và báo lỗi (08-GOP-Y §2.6): `{type: feedback, ticket_id, …}`.
  // [PushIntent.id] là góp ý. Đứng TRƯỚC `hrClock` — [isHr] so chỉ số.
  feedback,
  // Kết nối Claude (MCP Đợt 3, `03-KHOA-VA-DUYET.md` §4): đề xuất chờ duyệt /
  // sắp hết hạn / đã xử lý — `{type: mcp_de_xuat, de_xuat_id, kind}`;
  // [PushIntent.id] là đề xuất, mở sheet duyệt.
  mcpProposal,
  // Khoá kết nối sắp hết hạn — `{type: mcp_khoa, khoa_id}`: mở màn Kết nối
  // Claude (gia hạn / tạo khoá ở web). [PushIntent.id] là khoá (không bắt buộc).
  mcpKey,
  // Đơn hàng (Bản Chính đợt 3): chờ duyệt, đã duyệt / từ chối, tới hạn thu, hết
  // hạn giữ, hẹn giao, lô về — `{type: order, order_id}`.
  order,
  // Yêu cầu gộp đơn: `{type: order_merge_request, merge_request_id}`, mở tấm xử
  // lý.
  mergeRequest,
  // Yêu cầu bảo hành vừa giao cho mình / vừa đóng (Bản Chính đợt 4):
  // `{type: kho_warranty, claim_id}`.
  warranty,
  // Nhân sự (nhan-su-kpi/00 §9). [PushIntent.id] là ngày (`hrDay`), mã đơn
  // (`hrRequest`), kỳ lương (`hrPayslip`); các loại khác không cần id.
  hrClock,
  hrDay,
  hrRequest,
  // Đơn CỦA TÔI vừa được duyệt / từ chối (chỉ phân biệt được trong chuông,
  // nhờ `notification_type`; push `hr_request` không phân biệt).
  hrMyRequest,
  hrWorkshopToday,
  hrPayslip,
  hrKpi,
  // Thưởng / phạt KPI ghi cho mình (`KPI_ADJUSTMENT`, API #161): mở "KPI của
  // tôi" đúng kỳ. [PushIntent.id] là kỳ `YYYY-MM` (trống → tháng này). Đứng
  // sau `hrClock` nên đi kênh "Công việc", không bắt buộc id như Nhân sự.
  kpiPlan;

  /// Đích thuộc Nhân sự: không bắt buộc id, đi kênh "Công việc".
  bool get isHr => index >= PushTarget.hrClock.index;

  /// Đi kênh "Công việc" và làm mới chuông trong app (việc, góp ý, đơn hàng,
  /// Nhân sự).
  bool get worksChannel =>
      this == PushTarget.task ||
      this == PushTarget.feedback ||
      isOrder ||
      this == PushTarget.warranty ||
      isMcp ||
      isHr;

  /// Đơn hàng và yêu cầu gộp đơn.
  bool get isOrder =>
      this == PushTarget.order || this == PushTarget.mergeRequest;

  /// Kết nối Claude (đề xuất, khoá).
  bool get isMcp => this == PushTarget.mcpProposal || this == PushTarget.mcpKey;
}

/// A deliberately small, routing-only payload. Notification text is for the
/// lock screen; navigation always uses an id and reloads the data.
///
/// This is a trust boundary: the payload is written by the server and handed
/// over by the OS, sometimes to a process that is still starting. Anything
/// unrecognised, or recognised but incomplete, resolves to null — a tap that
/// does nothing is the correct outcome, and far better than a crash on launch
/// or a route to a screen that does not exist.
class PushIntent {
  const PushIntent({
    required this.target,
    required this.id,
    this.messageId,
    this.seq,
    this.chat,
    this.callBack = false,
  });

  final PushTarget target;

  /// Bấm "Gọi lại" trên push "Cuộc gọi nhỡ": mở phòng VÀ gọi lại.
  final bool callBack;

  /// Tin cần cuộn tới (dòng chuông `CHAT_MENTION`), kèm [seq] để nạp tin cũ.
  final String? messageId;
  final int? seq;

  /// Dữ liệu đủ của push Nhắn tin (`type = chat_message`).
  final ChatPush? chat;

  /// Id of the thing to open — a conversation or a task, per [target].
  final String id;

  /// [action]: nút đã bấm trên thông báo (`actionIdentifier` iOS /
  /// `actionId` Android); null = chạm vào thân thông báo.
  static PushIntent? fromData(Map<String, dynamic> data, {String? action}) {
    final target = switch (data['type']) {
      'inbox_message' => PushTarget.conversation,
      // Nhắn tin nội bộ (01-api §6.1): push gộp theo phòng, mở đúng phòng
      // (tin mới nhất ở đáy — không cần cuộn).
      'chat_message' => PushTarget.chatRoom,
      // Every task push opens the task itself. A stage is not a screen of its
      // own, and the worker needs the surrounding work to act on it anyway.
      'task_assigned' ||
      // Việc mới trong kế hoạch, và thợ báo vấn đề (bug sheet 12/11/2026):
      // thiếu ở đây thì push vẫn hiện, chạm vào không đi đâu.
      'task_created' ||
      'task_issue' ||
      'task_stage_open' ||
      'task_completed' ||
      'task_overdue' ||
      'task_due_soon' ||
      // Thiếu hai dòng này thì push bình luận/nhắc tên vẫn hiện trên màn hình
      // khoá nhưng chạm vào không mở được cây đàn, chuông trong app không tự
      // cập nhật, và ở tiền cảnh nó rơi nhầm sang kênh tin nhắn khách hàng.
      'task_commented' ||
      // Thiếu dòng này thì push tiến độ hiện trên màn khoá mà chạm vào không
      // mở được cây đàn — đúng lỗi đã xảy ra hai lần ngay trên, với
      // `task_commented` và `task_mentioned`. Danh sách này là HỢP ĐỒNG với
      // `NotificationType` bên API; thêm loại ở đó mà quên ở đây thì thông báo
      // vẫn hiện, chỉ là chạm vào không đi đâu cả.
      'task_progress' ||
      // Nhắc việc theo giờ tự chọn (`SendTaskRemindersCommand`).
      'task_reminder' ||
      'task_mentioned' => PushTarget.task,
      // Nhân sự (nhan-su-kpi/00 §9): nhắc chấm, thiếu chấm, đơn, tăng ca chưa
      // đăng ký, phiếu lương, chốt KPI đội.
      'hr_clock' => PushTarget.hrClock,
      'hr_day' => PushTarget.hrDay,
      'hr_request' => PushTarget.hrRequest,
      'hr_workshop_today' => PushTarget.hrWorkshopToday,
      'hr_payslip' => PushTarget.hrPayslip,
      'hr_kpi' => PushTarget.hrKpi,
      // KPI dùng chung: `{type: kpi_plan, plan_id, period, adjustment_id,
      // kind}` (`KpiPlanService::notifyAdjustment`).
      'kpi_plan' => PushTarget.kpiPlan,
      // Góp ý: đổi trạng thái / trả lời mới mở chi tiết góp ý.
      'feedback' => PushTarget.feedback,
      // Kết nối Claude: đề xuất mở sheet duyệt, khoá mở màn trạng thái.
      'mcp_de_xuat' => PushTarget.mcpProposal,
      'mcp_khoa' => PushTarget.mcpKey,
      'order' => PushTarget.order,
      'order_merge_request' => PushTarget.mergeRequest,
      'kho_warranty' => PushTarget.warranty,
      _ => null,
    };
    if (target == null) return null;

    final key = switch (target) {
      PushTarget.conversation => 'conversation_id',
      PushTarget.chatRoom => 'room_id',
      PushTarget.task => 'task_id',
      PushTarget.feedback => 'ticket_id',
      PushTarget.mcpProposal => 'de_xuat_id',
      PushTarget.mcpKey => 'khoa_id',
      PushTarget.order => 'order_id',
      PushTarget.mergeRequest => 'merge_request_id',
      PushTarget.warranty => 'claim_id',
      PushTarget.hrDay => 'date',
      PushTarget.hrRequest => 'request_id',
      PushTarget.hrPayslip => 'period',
      PushTarget.kpiPlan => 'period',
      _ => null,
    };
    var id = key == null ? '' : data[key]?.toString().trim() ?? '';
    // Kỳ sai dạng → mở tháng này thay vì một kỳ không tồn tại.
    if (target == PushTarget.kpiPlan && !_isPeriod(id)) id = '';

    // Màn Nhân sự mở được cả khi thiếu id (mở danh sách thay vì chi tiết).
    if (target.isHr || target == PushTarget.mcpKey) {
      return PushIntent(target: target, id: id);
    }
    if (target == PushTarget.chatRoom) {
      final chat = ChatPush.fromData(data);
      return chat == null
          ? null
          : PushIntent(
              target: target,
              id: chat.roomId,
              chat: chat,
              callBack: action == chatCallBackAction && chat.missedCall,
            );
    }
    return id.isEmpty ? null : PushIntent(target: target, id: id);
  }

  /// Dòng chuông Nhắn tin (01-api §6.2): `notification_type = CHAT_MENTION`
  /// và `metadata = {type: chat_mention, room_id, message_id, seq}`. Thiếu /
  /// sai một phần → null (không điều hướng tới phòng rỗng).
  static PushIntent? chatFromInApp({
    String? wireType,
    String? entityType,
    String? entityId,
    Map<String, dynamic> metadata = const {},
  }) {
    if (wireType != 'CHAT_MENTION') return null;
    if (metadata['type'] != 'chat_mention') return null;
    final room = _str(metadata['room_id']);
    if (room == null) return null;
    return PushIntent(
      target: PushTarget.chatRoom,
      id: room,
      messageId:
          _str(metadata['message_id']) ??
          (entityType == 'chat_message' ? _str(entityId) : null),
      seq: _int(metadata['seq']),
    );
  }

  /// Dòng chuông Góp ý (08-GOP-Y §2.6): `FEEDBACK_STATUS` /
  /// `FEEDBACK_REPLY`, `metadata = {type: feedback, ticket_id, …}`; thiếu
  /// `ticket_id` thì lấy `related_entity_id`. Không phải góp ý → null.
  static PushIntent? feedbackFromInApp({
    String? wireType,
    String? entityType,
    String? entityId,
    Map<String, dynamic> metadata = const {},
  }) {
    final isFeedback =
        wireType == 'FEEDBACK_STATUS' ||
        wireType == 'FEEDBACK_REPLY' ||
        metadata['type'] == 'feedback' ||
        entityType == 'feedback';
    if (!isFeedback) return null;
    final id =
        _str(metadata['ticket_id']) ??
        (entityType == null || entityType == 'feedback'
            ? _str(entityId)
            : null);
    return id == null ? null : PushIntent(target: PushTarget.feedback, id: id);
  }

  /// Dòng chuông Kết nối Claude: `MCP_PROPOSAL` (`metadata = {type:
  /// mcp_de_xuat, de_xuat_id, kind}`, `related_entity_type = mcp_de_xuat`) →
  /// sheet duyệt; `MCP_KEY_EXPIRING` (`mcp_khoa`) → màn Kết nối Claude.
  /// Thiếu id đề xuất → null (không mở sheet rỗng).
  static PushIntent? mcpFromInApp({
    String? wireType,
    String? entityType,
    String? entityId,
    Map<String, dynamic> metadata = const {},
  }) {
    final type = metadata['type'];
    if (wireType == 'MCP_KEY_EXPIRING' ||
        type == 'mcp_khoa' ||
        entityType == 'mcp_khoa') {
      return PushIntent(
        target: PushTarget.mcpKey,
        id: _str(metadata['khoa_id']) ?? _str(entityId) ?? '',
      );
    }
    final isProposal =
        wireType == 'MCP_PROPOSAL' ||
        type == 'mcp_de_xuat' ||
        entityType == 'mcp_de_xuat';
    if (!isProposal) return null;
    final id =
        _str(metadata['de_xuat_id']) ??
        (entityType == null || entityType == 'mcp_de_xuat'
            ? _str(entityId)
            : null);
    return id == null
        ? null
        : PushIntent(target: PushTarget.mcpProposal, id: id);
  }

  /// Dòng chuông Đơn hàng: `metadata = {type: order, order_id}`,
  /// `{type: order_merge_request, merge_request_id}` hoặc bảo hành
  /// `{type: kho_warranty, claim_id}`; thiếu thì lấy
  /// `related_entity_*`. Không phải đơn hàng hoặc thiếu id → null.
  static PushIntent? orderFromInApp({
    String? entityType,
    String? entityId,
    Map<String, dynamic> metadata = const {},
  }) {
    final (target, key) = switch (_str(metadata['type']) ?? entityType) {
      'order' => (PushTarget.order, 'order_id'),
      'order_merge_request' => (PushTarget.mergeRequest, 'merge_request_id'),
      'kho_warranty' => (PushTarget.warranty, 'claim_id'),
      _ => (null, ''),
    };
    if (target == null) return null;
    final id = _str(metadata[key]) ?? _str(entityId);
    return id == null ? null : PushIntent(target: target, id: id);
  }

  static String? _str(Object? v) {
    final s = v?.toString().trim() ?? '';
    return s.isEmpty ? null : s;
  }

  static int? _int(Object? v) =>
      v is num ? v.toInt() : int.tryParse(v?.toString() ?? '');

  static bool _isPeriod(String v) =>
      RegExp(r'^\d{4}-(0[1-9]|1[0-2])$').hasMatch(v);

  /// Dòng Nhân sự trong chuông / trang Thông báo → màn cần mở. Đọc
  /// `notification_type` (API `NotificationType`), `related_entity_id` và —
  /// với thưởng / phạt KPI — `metadata.period`.
  static PushIntent? hrFromInApp({
    String? wireType,
    String? entityId,
    Map<String, dynamic> metadata = const {},
  }) {
    if (wireType == 'KPI_ADJUSTMENT') {
      final period = _str(metadata['period']) ?? '';
      return PushIntent(
        target: PushTarget.kpiPlan,
        id: _isPeriod(period) ? period : '',
      );
    }
    final target = switch (wireType) {
      'ATTENDANCE_REMIND_IN' || 'ATTENDANCE_REMIND_OUT' => PushTarget.hrClock,
      'ATTENDANCE_MISSING' => PushTarget.hrDay,
      'REQUEST_SUBMITTED' => PushTarget.hrRequest,
      'REQUEST_DECIDED' => PushTarget.hrMyRequest,
      'OT_UNREGISTERED' => PushTarget.hrWorkshopToday,
      'PAYSLIP_PUBLISHED' => PushTarget.hrPayslip,
      'KPI_CLOSED' => PushTarget.hrKpi,
      _ => null,
    };
    if (target == null) return null;
    final withId = const {
      PushTarget.hrDay,
      PushTarget.hrRequest,
      PushTarget.hrPayslip,
    };
    return PushIntent(
      target: target,
      id: withId.contains(target) ? (entityId ?? '') : '',
    );
  }
}

final pushIntentProvider = StateProvider<PushIntent?>((ref) => null);

/// `data` của push Nhắn tin (01-api §6.1) — mọi giá trị là chuỗi:
/// `{type: chat_message, tenant_id, room_id, seq, message_id, count, mention,
/// is_group, collapse_key}`. Thiếu `room_id` hoặc sai `type` → null.
class ChatPush {
  const ChatPush({
    required this.roomId,
    this.seq,
    this.messageId,
    this.count = 1,
    this.mention = false,
    this.isGroup = false,
    this.collapseKey,
    this.category,
    this.callId,
    this.callerId,
  });

  static ChatPush? fromData(Map<String, dynamic> data) {
    if (data['type'] != 'chat_message') return null;
    final room = data['room_id']?.toString().trim() ?? '';
    if (room.isEmpty) return null;
    String? str(String k) {
      final v = data[k]?.toString().trim() ?? '';
      return v.isEmpty ? null : v;
    }

    final count = int.tryParse(str('count') ?? '') ?? 1;
    return ChatPush(
      roomId: room,
      seq: int.tryParse(str('seq') ?? ''),
      messageId: str('message_id'),
      count: count < 1 ? 1 : count,
      mention: str('mention') == '1',
      isGroup: str('is_group') == '1',
      collapseKey: str('collapse_key'),
      category: str('category'),
      callId: str('call_id'),
      callerId: str('caller_id'),
    );
  }

  final String roomId;

  /// Seq tin mới nhất được báo.
  final int? seq;
  final String? messageId;

  /// Số tin gộp trong push ("3 tin mới").
  final int count;

  /// Trong các tin có @nhắc mình.
  final bool mention;
  final bool isGroup;

  /// Khoá gộp theo phòng (`chat-<sha1(room_id)>`): push sau thay push trước.
  final String? collapseKey;

  /// `CHAT_CALL_MISSED` cho push "Cuộc gọi nhỡ" (kèm [callId], [callerId]).
  final String? category;
  final String? callId;
  final String? callerId;

  bool get missedCall => category == chatCallMissedCategory;
}

/// Push Nhắn tin tới khi app ở tiền cảnh mà người dùng đang mở đúng phòng đó
/// → không hiện gì (họ đang đọc chính các tin này). Đang nhìn danh sách Nhắn
/// tin ([inChatList]) → cũng không: dòng phòng đã nhảy lên đầu + chấm đỏ +
/// tiếng "ting" (thiết kế "Tương tác Nhắn tin", bảng Âm thanh · push).
bool shouldSuppressForegroundPush(
  PushIntent? intent,
  String? openChatRoom, {
  bool inChatList = false,
}) =>
    intent?.target == PushTarget.chatRoom &&
    (inChatList || (openChatRoom != null && intent!.id == openChatRoom));
