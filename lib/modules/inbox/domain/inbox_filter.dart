import '../../../core/domain/channel.dart';
import '../../../core/utils/json.dart';
import 'conversation.dart';

/// The quick filters along the top of the inbox.
enum InboxQuickFilter {
  all,
  unread,
  mine,
  unassigned,
  urgent,
  closed,

  /// Hội thoại đã chặn (`blocked=1`). Chỉ hiện chip khi `access.canBlock`;
  /// facet không đếm nên chip không có số.
  blocked;

  String get label => switch (this) {
    InboxQuickFilter.all => 'Tất cả',
    InboxQuickFilter.unread => 'Chưa đọc',
    InboxQuickFilter.mine => 'Của tôi',
    InboxQuickFilter.unassigned => 'Chưa gán',
    InboxQuickFilter.urgent => 'Khẩn',
    InboxQuickFilter.closed => 'Đã đóng',
    InboxQuickFilter.blocked => 'Đã chặn',
  };
}

class InboxFilter {
  const InboxFilter({
    this.quick = InboxQuickFilter.all,
    this.search = '',
    this.channel,
    this.connectionId,
    this.label,
  });

  final InboxQuickFilter quick;
  final String search;
  final Channel? channel;

  /// A specific OA / Page / personal account, narrower than [channel].
  final String? connectionId;

  final String? label;

  InboxFilter copyWith({
    InboxQuickFilter? quick,
    String? search,
    Object? channel = _unset,
    Object? connectionId = _unset,
    Object? label = _unset,
  }) {
    return InboxFilter(
      quick: quick ?? this.quick,
      search: search ?? this.search,
      channel: channel == _unset ? this.channel : channel as Channel?,
      connectionId: connectionId == _unset
          ? this.connectionId
          : connectionId as String?,
      label: label == _unset ? this.label : label as String?,
    );
  }

  static const _unset = Object();

  /// Số trên nút bộ lọc. Ô tìm có chỗ riêng nên không tính.
  int get activeCount =>
      (quick == InboxQuickFilter.all ? 0 : 1) +
      (channel == null ? 0 : 1) +
      (connectionId == null ? 0 : 1) +
      (label == null ? 0 : 1);

  /// Lọc nhanh nằm ngoài dạng VIÊN dưới ô tìm (duyệt 02/12/2026); các lựa
  /// chọn còn lại của [quick] nằm trong nút phễu.
  static const pillQuick = [
    InboxQuickFilter.all,
    InboxQuickFilter.unread,
    InboxQuickFilter.mine,
  ];

  /// Số trên nút phễu: chỉ những gì nằm TRONG menu (kênh, tài khoản, nhãn,
  /// Chưa gán / Khẩn / Đã lưu trữ / Đã chặn) — viên ngoài đã tự hiện trạng thái.
  int get menuCount =>
      (pillQuick.contains(quick) ? 0 : 1) +
      (channel == null ? 0 : 1) +
      (connectionId == null ? 0 : 1) +
      (label == null ? 0 : 1);

  /// Translated into the query the API understands. `mine` needs the caller's
  /// user id, which the filter itself doesn't know.
  Map<String, dynamic> toQuery({required String? currentUserId}) {
    return {
      if (search.isNotEmpty) 'search': search,
      if (channel != null) 'channel': channel!.slug,
      if (connectionId != null) 'connection_id': connectionId,
      if (label != null) 'label': label,
      ...switch (quick) {
        InboxQuickFilter.all => const {'status': 'open'},
        InboxQuickFilter.unread => const {'status': 'open', 'unread': 1},
        InboxQuickFilter.mine => {'status': 'open', 'assignee': currentUserId},
        InboxQuickFilter.unassigned => const {
          'status': 'open',
          // Sentinel server hiểu là "chưa ai phụ trách"
          // (`MongoInboxRepository::applyFilters`). `none` bị so như một id
          // người dùng — tab "Chưa gán" luôn rỗng.
          'assignee': 'unassigned',
        },
        InboxQuickFilter.urgent => const {
          'status': 'open',
          'priority': 'urgent',
        },
        InboxQuickFilter.closed => const {'status': 'closed'},
        // Không kèm `status`: hội thoại đã chặn ở trạng thái nào cũng hiện.
        InboxQuickFilter.blocked => const {'blocked': '1'},
      },
    };
  }

  /// Hội thoại [c] có thuộc danh sách của bộ lọc này không — cùng vị từ với
  /// [toQuery] mà server áp (`MongoInboxRepository::applyFilters`).
  ///
  /// Dùng khi vá một dòng theo `conversation.updated`: hội thoại vừa được giao
  /// phải rời tab "Chưa gán" ngay, không đợi lượt tải lại sau.
  ///
  /// Null khi client không tự đánh giá được — ô tìm kiếm (server so theo
  /// `search_tokens`), hay "Của tôi" khi chưa biết người dùng. Chỗ gọi khi đó
  /// hỏi lại server.
  bool? matches(Conversation c, {required String? currentUserId}) {
    if (search.isNotEmpty) return null;
    if (channel != null && c.channel != channel) return false;
    if (connectionId != null && c.connectionId != connectionId) return false;
    if (label != null && !c.tags.contains(label)) return false;

    // Server ẩn hội thoại đã chặn khỏi mọi danh sách trừ `blocked=1`
    // (`MongoInboxRepository::applyFilters`).
    if (quick == InboxQuickFilter.blocked) return c.isBlocked;
    if (c.isBlocked) return false;

    final open = c.status == ConversationStatus.open;
    final assignee = c.assigneeId ?? '';
    return switch (quick) {
      InboxQuickFilter.all => open,
      InboxQuickFilter.unread => open && c.unread > 0,
      InboxQuickFilter.mine =>
        (currentUserId == null || currentUserId.isEmpty)
            ? null
            : open && assignee == currentUserId,
      InboxQuickFilter.unassigned => open && assignee.isEmpty,
      InboxQuickFilter.urgent => open && c.urgent,
      InboxQuickFilter.closed => c.status == ConversationStatus.closed,
      InboxQuickFilter.blocked => c.isBlocked,
    };
  }

  @override
  bool operator ==(Object other) =>
      other is InboxFilter &&
      other.quick == quick &&
      other.search == search &&
      other.channel == channel &&
      other.connectionId == connectionId &&
      other.label == label;

  @override
  int get hashCode => Object.hash(quick, search, channel, connectionId, label);
}

/// Server-computed counts for the filter pills. Each count already reflects the
/// other active filters (the API does faceted search), so the numbers never lie
/// about what a tap will show.
class InboxFacets {
  const InboxFacets({
    this.total = 0,
    this.open = 0,
    this.pending = 0,
    this.closed = 0,
    this.unread = 0,
    this.urgent = 0,
    this.unassigned = 0,
    this.assignees = const {},
    this.channels = const {},
    this.labels = const {},
  });

  factory InboxFacets.fromJson(Map<String, dynamic> json) {
    final status = json.child('status');
    return InboxFacets(
      total: json.intOr('total'),
      open: status.intOr('open'),
      pending: status.intOr('pending'),
      closed: status.intOr('closed'),
      unread: json.intOr('unread'),
      urgent: json.intOr('urgent'),
      unassigned: json.intOr('unassigned'),
      assignees: json.countMap('assignees'),
      channels: json.countMap('channels'),
      labels: json.countMap('labels'),
    );
  }

  final int total;
  final int open;
  final int pending;
  final int closed;
  final int unread;
  final int urgent;
  final int unassigned;
  final Map<String, int> assignees;
  final Map<String, int> channels;
  final Map<String, int> labels;

  int countFor(InboxQuickFilter filter, {String? currentUserId}) =>
      switch (filter) {
        InboxQuickFilter.all => total,
        InboxQuickFilter.unread => unread,
        InboxQuickFilter.mine => assignees[currentUserId] ?? 0,
        InboxQuickFilter.unassigned => unassigned,
        InboxQuickFilter.urgent => urgent,
        InboxQuickFilter.closed => closed,
        InboxQuickFilter.blocked => 0,
      };
}
