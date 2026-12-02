import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../design/components/components.dart';
import '../../application/call/call_controller.dart';
import '../../domain/call_log.dart';
import '../../domain/call_machine.dart';

/// Màu màn gọi (thiết kế "Gọi thoại" 2b): nền đen kiểu iOS, nút xám, Kết thúc
/// đỏ, Nhận xanh lá — quy ước gọi điện của iOS/Android, ngoại lệ có chủ đích
/// với "một màu nhấn". Cùng một bộ ở Sáng và Tối (màn gọi luôn tối).
abstract final class CallColors {
  static const canvas = Color(0xFF000000);
  static const key = Color(0xFF2C2C2E);
  static const keyOn = Color(0xFFFFFFFF);
  static const hang = Color(0xFFE5372C);
  static const answer = Color(0xFF1E9E4A);
  static const label = Color(0xFFD1D1D6);
  static const status = Color(0xFFAEAEB2);
  static const warnFill = Color(0xFF3A2E0F);
  static const warnInk = Color(0xFFFFD60A);

  /// Thanh "Chạm để quay lại" khi thu nhỏ.
  static const bar = answer;
}

/// Giây đã nói tính từ [since] (đồng hồ máy).
int callElapsed(DateTime? since, DateTime now) {
  if (since == null) return 0;
  final s = now.difference(since).inSeconds;
  return s < 0 ? 0 : s;
}

/// Dựng lại mỗi giây (đồng hồ mm:ss, đếm ngược kết nối lại).
class CallTicker extends StatefulWidget {
  const CallTicker({super.key, required this.builder});

  final Widget Function(BuildContext context, DateTime now) builder;

  @override
  State<CallTicker> createState() => _CallTickerState();
}

class _CallTickerState extends State<CallTicker> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, DateTime.now());
}

/// Chữ trạng thái dưới tên (màn gọi) — `null` khi là đồng hồ đang chạy.
String? callStatusText(CallState s) => switch (s.phase) {
  CallPhase.dialing => 'Đang gọi…',
  CallPhase.ringing => 'Đổ chuông…',
  CallPhase.incoming => 'Cuộc gọi thoại · Viomni',
  CallPhase.connecting => s.answeredAt == null ? 'Đang kết nối…' : null,
  CallPhase.active || CallPhase.reconnecting => null,
  CallPhase.micBlocked => 'Cần micro để gọi',
  CallPhase.elsewhere => 'Đang nói ở máy khác',
  CallPhase.ended => switch (s.outcome) {
    CallOutcome.ended || null =>
      s.durationS > 0
          ? 'Đã kết thúc · ${formatCallDuration(s.durationS)}'
          : 'Đã kết thúc',
    CallOutcome.network =>
      s.durationS > 0
          ? 'Mất kết nối · ${formatCallDuration(s.durationS)}'
          : 'Mất kết nối',
    final o => callOutcomeText(o),
  },
  CallPhase.idle => null,
};

/// Màn gọi toàn màn hình (thiết kế 2b): ⌄ thu nhỏ · avatar + tên + trạng thái
/// · Tắt tiếng / Loa ngoài / Kết thúc; cuộc đến: Từ chối / Nhận.
class ChatCallScreen extends StatelessWidget {
  const ChatCallScreen({
    super.key,
    required this.view,
    required this.onHangup,
    required this.onAccept,
    required this.onMute,
    required this.onSpeaker,
    required this.onMinimize,
  });

  final CallView view;
  final VoidCallback onHangup;
  final VoidCallback onAccept;
  final VoidCallback onMute;
  final VoidCallback onSpeaker;
  final VoidCallback onMinimize;

  @override
  Widget build(BuildContext context) {
    final s = view.state;
    final name = s.peer?.name.trim().isNotEmpty ?? false
        ? s.peer!.name.trim()
        : 'Đồng nghiệp';
    final incoming = s.phase == CallPhase.incoming;
    final ended = s.phase == CallPhase.ended;
    final ticking =
        s.phase == CallPhase.active ||
        s.phase == CallPhase.reconnecting ||
        (s.phase == CallPhase.connecting && s.answeredAt != null);

    return Material(
      key: const Key('chat-call-screen'),
      color: CallColors.canvas,
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.2,
        child: SafeArea(
          child: Stack(
            children: [
              if (!incoming && !ended)
                Positioned(
                  top: 4,
                  left: 8,
                  child: Semantics(
                    button: true,
                    label: 'Thu nhỏ',
                    child: IconButton(
                      key: const Key('chat-call-minimize'),
                      onPressed: onMinimize,
                      iconSize: 28,
                      color: CallColors.label,
                      constraints: const BoxConstraints.tightFor(
                        width: 48,
                        height: 48,
                      ),
                      icon: const Icon(LucideIcons.chevronDown),
                    ),
                  ),
                ),
              Positioned.fill(
                child: Column(
                  children: [
                    const SizedBox(height: 72),
                    OmniAvatar(name: name, imageUrl: s.peer?.avatar, size: 112),
                    const SizedBox(height: 18),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: Text(
                        name,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 28,
                          height: 34 / 28,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Semantics(
                      liveRegion: true,
                      child: ticking
                          ? CallTicker(
                              builder: (_, now) => _status(
                                formatCallClock(callElapsed(s.answeredAt, now)),
                              ),
                            )
                          : _status(callStatusText(s) ?? ''),
                    ),
                    if (s.phase == CallPhase.reconnecting)
                      CallTicker(
                        builder: (_, now) {
                          final left = 15 - callElapsed(s.reconnectSince, now);
                          return _ReconnectPill(seconds: left < 0 ? 0 : left);
                        },
                      ),
                    const Spacer(),
                    if (incoming)
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          _CallKey(
                            key: const Key('chat-call-reject'),
                            icon: LucideIcons.phoneOff,
                            label: 'Từ chối',
                            fill: CallColors.hang,
                            onTap: onHangup,
                          ),
                          _CallKey(
                            key: const Key('chat-call-accept'),
                            icon: LucideIcons.phone,
                            label: 'Nhận',
                            fill: CallColors.answer,
                            onTap: onAccept,
                          ),
                        ],
                      )
                    else
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          _CallKey(
                            key: const Key('chat-call-mute'),
                            icon: LucideIcons.micOff,
                            label: 'Tắt tiếng',
                            on: view.muted,
                            onTap: ended ? null : onMute,
                          ),
                          _CallKey(
                            key: const Key('chat-call-speaker'),
                            icon: LucideIcons.volume2,
                            label: 'Loa ngoài',
                            on: view.speaker,
                            onTap: ended ? null : onSpeaker,
                          ),
                          _CallKey(
                            key: const Key('chat-call-hangup'),
                            icon: LucideIcons.phoneOff,
                            label: 'Kết thúc',
                            fill: CallColors.hang,
                            onTap: ended ? null : onHangup,
                          ),
                        ],
                      ),
                    const SizedBox(height: 48),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _status(String text) => Text(
    text,
    key: const Key('chat-call-status'),
    textAlign: TextAlign.center,
    style: const TextStyle(
      color: CallColors.status,
      fontSize: 16,
      height: 22 / 16,
      fontFeatures: [FontFeature.tabularFigures()],
    ),
  );
}

class _ReconnectPill extends StatelessWidget {
  const _ReconnectPill({required this.seconds});

  final int seconds;

  @override
  Widget build(BuildContext context) => Container(
    key: const Key('chat-call-reconnecting'),
    margin: const EdgeInsets.only(top: 16),
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
    decoration: BoxDecoration(
      color: CallColors.warnFill,
      borderRadius: BorderRadius.circular(999),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(LucideIcons.wifiOff, size: 16, color: CallColors.warnInk),
        const SizedBox(width: 8),
        Text(
          'Đang kết nối lại… $seconds s',
          style: const TextStyle(
            color: CallColors.warnInk,
            fontSize: 14,
            fontWeight: FontWeight.w500,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
      ],
    ),
  );
}

/// Nút tròn 72 + nhãn chữ bên dưới (mọi icon đều có nhãn). [on] = nền trắng.
class _CallKey extends StatelessWidget {
  const _CallKey({
    super.key,
    required this.icon,
    required this.label,
    this.fill,
    this.on = false,
    this.onTap,
  });

  final IconData icon;
  final String label;
  final Color? fill;
  final bool on;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final bg = fill ?? (on ? CallColors.keyOn : CallColors.key);
    final ink = on && fill == null ? Colors.black : Colors.white;
    return Semantics(
      button: true,
      toggled: fill == null ? on : null,
      enabled: onTap != null,
      label: label,
      excludeSemantics: true,
      child: Opacity(
        opacity: onTap == null ? .5 : 1,
        child: SizedBox(
          width: 88,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Material(
                color: bg,
                shape: const CircleBorder(),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: onTap,
                  child: SizedBox(
                    width: 72,
                    height: 72,
                    child: Icon(icon, size: 30, color: ink),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: CallColors.label, fontSize: 13),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
