/// Chữ của gọi thoại — dòng nhật ký trong luồng (tin `kind=call`), xem trước
/// danh sách phòng, trạng thái màn gọi. Theo VAI người xem (bảng "Chữ trên
/// dòng nhật ký" của thiết kế đã duyệt). Thuần, test được.
library;

import 'call_machine.dart';
import 'chat_call.dart';

class CallLogView {
  const CallLogView({
    required this.label,
    required this.danger,
    required this.outbound,
    this.durationS,
  });

  final String label;

  /// Cuộc gọi nhỡ (người nhận): chữ + icon đỏ.
  final bool danger;

  /// Tôi là người gọi.
  final bool outbound;

  /// Chỉ khi đã nói được (> 0).
  final int? durationS;

  /// "Cuộc gọi thoại · 3:42" / "Cuộc gọi nhỡ" — dòng xem trước danh sách.
  String get preview =>
      durationS == null ? label : '$label · ${formatCallDuration(durationS!)}';
}

CallLogView callLogView(ChatCallLog? log, String? meId) {
  final outbound = log != null && log.callerId == meId;
  if (log == null || !ChatCallStatus.known.contains(log.status)) {
    return CallLogView(
      label: 'Cuộc gọi thoại',
      danger: false,
      outbound: outbound,
    );
  }
  final role = outbound ? CallRole.caller : CallRole.callee;
  final dur = log.durationS > 0 ? log.durationS : null;
  final outcome = callOutcomeOf(log.status, log.endReason, role);
  return switch (outcome) {
    CallOutcome.ended => CallLogView(
      label: 'Cuộc gọi thoại',
      danger: false,
      outbound: outbound,
      durationS: dur,
    ),
    CallOutcome.network => CallLogView(
      label: 'Mất kết nối',
      danger: false,
      outbound: outbound,
      durationS: dur,
    ),
    CallOutcome.missed => CallLogView(
      label: 'Cuộc gọi nhỡ',
      danger: true,
      outbound: outbound,
    ),
    _ => CallLogView(
      label: callOutcomeText(outcome),
      danger: false,
      outbound: outbound,
    ),
  };
}

/// Chữ ngắn của một kết cục (màn gọi lúc kết thúc, dòng nhật ký).
String callOutcomeText(CallOutcome o) => switch (o) {
  CallOutcome.ended => 'Đã kết thúc',
  CallOutcome.noAnswer => 'Không trả lời',
  CallOutcome.missed => 'Cuộc gọi nhỡ',
  CallOutcome.rejected => 'Đã từ chối',
  CallOutcome.cancelled => 'Đã huỷ',
  CallOutcome.busy => 'Máy bận',
  CallOutcome.selfBusy => 'Bạn đang trong cuộc gọi khác',
  CallOutcome.network => 'Mất kết nối',
  CallOutcome.failed => 'Chưa gọi được, thử lại sau',
  CallOutcome.notDirect => 'Chỉ gọi được trong trò chuyện 1-1',
  CallOutcome.featureOff => 'Gọi thoại chưa bật',
  CallOutcome.forbidden => 'Bạn không có quyền gọi',
  CallOutcome.rateLimited => 'Gọi quá nhiều, thử lại sau ít phút',
  CallOutcome.answeredElsewhere => 'Đang nói ở máy khác',
};

/// 222 → "3:42"; 3725 → "1:02:05".
String formatCallDuration(int totalS) {
  final s = totalS < 0 ? 0 : totalS;
  final h = s ~/ 3600;
  final m = (s % 3600) ~/ 60;
  final sec = (s % 60).toString().padLeft(2, '0');
  return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$sec' : '$m:$sec';
}

/// Đồng hồ màn gọi: "03:42" (mm:ss, có giờ thì h:mm:ss).
String formatCallClock(int totalS) {
  final s = totalS < 0 ? 0 : totalS;
  final h = s ~/ 3600;
  final mm = ((s % 3600) ~/ 60).toString().padLeft(2, '0');
  final ss = (s % 60).toString().padLeft(2, '0');
  return h > 0 ? '$h:$mm:$ss' : '$mm:$ss';
}
