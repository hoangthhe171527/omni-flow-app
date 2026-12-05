import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../design/tokens/tokens.dart';
import '../../application/call/call_controller.dart';
import '../../application/call/call_providers.dart';
import '../../domain/call_log.dart';
import '../../domain/call_machine.dart';
import '../../domain/call_ports.dart';
import 'call_screen.dart';

/// Vỏ gọi thoại, gắn MỘT lần ở vỏ app (trên router): màn gọi toàn màn hình,
/// thanh xanh "03:42 · Chạm để quay lại" khi thu nhỏ (trên mọi màn), tấm "Cần
/// micro để gọi", và khôi phục cuộc đang dở khi app về tiền cảnh.
///
/// Cây con [child] (router) luôn ở cùng một vị trí — hiện / ẩn thanh xanh
/// không dựng lại màn đang mở.
class ChatCallHost extends ConsumerStatefulWidget {
  const ChatCallHost({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<ChatCallHost> createState() => _ChatCallHostState();
}

class _ChatCallHostState extends ConsumerState<ChatCallHost>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  /// Đang cho màn gọi hiện trên màn khoá (Android).
  bool _overLock = false;
  CallLockScreen? _lock;

  /// Bật khi màn gọi mở to (che hết app), tắt khi thu nhỏ / hết cuộc.
  void _syncOverLock(bool screen) {
    if (screen == _overLock) return;
    _overLock = screen;
    unawaited(_lock!.showOverLock(screen).catchError((Object _) {}));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_overLock) unawaited(_lock?.showOverLock(false));
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Về tiền cảnh: đọc lại cuộc đang dở (cuộc đến lúc ở nền, cuộc đã kết
    // thúc ở máy kia khi socket đang tạm ngắt).
    if (state == AppLifecycleState.resumed &&
        ref.read(chatCallEnabledProvider)) {
      unawaited(ref.read(chatCallProvider.notifier).restore());
    }
  }

  @override
  Widget build(BuildContext context) {
    final enabled = ref.watch(chatCallEnabledProvider);
    final view = enabled ? ref.watch(chatCallProvider) : const CallView();
    final c = ref.read(chatCallProvider.notifier);
    final phase = view.phase;

    final screen = switch (phase) {
      CallPhase.idle || CallPhase.elsewhere || CallPhase.micBlocked => false,
      CallPhase.ended => !view.minimized,
      _ => !view.minimized || phase == CallPhase.incoming,
    };
    final bar =
        !screen &&
        (phase == CallPhase.elsewhere ||
            (view.minimized &&
                phase != CallPhase.idle &&
                phase != CallPhase.micBlocked));
    final micSheet = phase == CallPhase.micBlocked && view.state.micFor != null;
    _lock = ref.watch(chatCallLockScreenProvider);
    _syncOverLock(screen);

    final top = MediaQuery.paddingOf(context).top;
    return Stack(
      children: [
        Column(
          children: [
            _CallBarSlot(
              view: bar ? view : null,
              topInset: top,
              onTap: phase == CallPhase.elsewhere || phase == CallPhase.ended
                  ? null
                  : c.expand,
            ),
            Expanded(
              child: MediaQuery.removePadding(
                context: context,
                removeTop: bar,
                child: widget.child,
              ),
            ),
          ],
        ),
        if (screen)
          Positioned.fill(
            child: ChatCallScreen(
              view: view,
              onHangup: c.hangup,
              onAccept: () => unawaited(c.accept()),
              onMute: c.toggleMute,
              onSpeaker: c.toggleSpeaker,
              onMinimize: c.minimize,
            ),
          ),
        if (micSheet)
          Positioned.fill(
            child: CallMicSheet(
              onSettings: () => unawaited(c.openSettings()),
              onLater: c.dismiss,
              onRetry: c.retryMic,
            ),
          ),
      ],
    );
  }
}

/// Thanh xanh trên cùng (thu nhỏ). [view] null = ẩn (cao 0).
class _CallBarSlot extends StatelessWidget {
  const _CallBarSlot({
    required this.view,
    required this.topInset,
    required this.onTap,
  });

  final CallView? view;
  final double topInset;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final v = view;
    if (v == null) return const SizedBox.shrink();
    final s = v.state;
    final ticking =
        s.phase == CallPhase.active ||
        s.phase == CallPhase.reconnecting ||
        (s.phase == CallPhase.connecting && s.answeredAt != null);
    String label(DateTime now) {
      final head = switch (s.phase) {
        CallPhase.reconnecting => 'Đang kết nối lại…',
        _ when ticking => formatCallClock(callElapsed(s.answeredAt, now)),
        _ => callStatusText(s) ?? '',
      };
      if (onTap == null) return head;
      return '$head · Chạm để quay lại';
    }

    return Material(
      key: const Key('chat-call-bar'),
      color: CallColors.bar,
      child: InkWell(
        onTap: onTap,
        child: Semantics(
          button: onTap != null,
          liveRegion: true,
          child: Padding(
            padding: EdgeInsets.only(top: topInset),
            child: SizedBox(
              height: 34,
              child: Center(
                child: CallTicker(
                  builder: (_, now) => Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        LucideIcons.phone,
                        size: 15,
                        color: Colors.white,
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          label(now),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: OmniType.bodySm.copyWith(
                            color: Colors.white,
                            fontWeight: FontWeight.w600,
                            fontFeatures: OmniType.tabular,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Tấm "Cần micro để gọi · Cài đặt → Viomni → Micro" (thiết kế 2b): Mở Cài
/// đặt / Để sau. Về từ Cài đặt thì bấm "Thử lại" (nút phụ).
class CallMicSheet extends StatelessWidget {
  const CallMicSheet({
    super.key,
    required this.onSettings,
    required this.onLater,
    required this.onRetry,
  });

  final VoidCallback onSettings;
  final VoidCallback onLater;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bottom = MediaQuery.paddingOf(context).bottom;
    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            onTap: onLater,
            child: const ColoredBox(color: Color(0x8A000000)),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: Material(
            key: const Key('chat-call-mic-sheet'),
            color: scheme.surfaceContainerHigh,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
            child: Padding(
              padding: EdgeInsets.fromLTRB(16, 10, 16, 16 + bottom),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 36,
                    height: 5,
                    decoration: BoxDecoration(
                      color: scheme.outlineVariant,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Container(
                    width: 60,
                    height: 60,
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerHighest,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      LucideIcons.micOff,
                      size: 28,
                      color: scheme.error,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Cần micro để gọi',
                    style: OmniCallType.sheetTitle.copyWith(
                      color: scheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Cài đặt › Viomni › Micro',
                    style: OmniType.bodySm.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    height: 52,
                    child: FilledButton(
                      key: const Key('chat-call-mic-settings'),
                      onPressed: onSettings,
                      child: const Text('Mở Cài đặt'),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Expanded(
                        child: TextButton(
                          key: const Key('chat-call-mic-later'),
                          onPressed: onLater,
                          style: TextButton.styleFrom(
                            minimumSize: const Size.fromHeight(48),
                          ),
                          child: const Text('Để sau'),
                        ),
                      ),
                      Expanded(
                        child: TextButton(
                          key: const Key('chat-call-mic-retry'),
                          onPressed: onRetry,
                          style: TextButton.styleFrom(
                            minimumSize: const Size.fromHeight(48),
                          ),
                          child: const Text('Thử lại'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
