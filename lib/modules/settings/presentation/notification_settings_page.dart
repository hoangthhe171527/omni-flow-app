import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/error/app_exception.dart';
import '../../../design/components/components.dart';
import '../../../design/tokens/tokens.dart';
import '../../chat/chat.dart' show chatPermsProvider, chatSoundEnabledProvider;
import '../../notifications/notifications.dart';

/// Tuỳ chọn thông báo của chính người đang đăng nhập.
///
/// Mới đúng MỘT công tắc lưu ở tài khoản, và cố ý chưa làm bảng tổng quát cho
/// mọi loại thông báo: hình dạng đúng của bảng đó chỉ lộ ra khi có loại thứ
/// hai cần tắt. Nhóm "Nhắn tin" (khi dùng được Nhắn tin) là cài đặt THEO MÁY:
/// "Âm thanh tin nhắn", mặc định bật.
class NotificationSettingsPage extends ConsumerStatefulWidget {
  const NotificationSettingsPage({super.key});

  @override
  ConsumerState<NotificationSettingsPage> createState() =>
      _NotificationSettingsPageState();
}

class _NotificationSettingsPageState
    extends ConsumerState<NotificationSettingsPage> {
  bool? _enabled;
  Object? _loadError;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final value = await ref.read(pushApiProvider).taskProgressPush();
      if (mounted) setState(() => _enabled = value);
    } catch (error) {
      if (mounted) setState(() => _loadError = error);
    }
  }

  Future<void> _set(bool value) async {
    HapticFeedback.selectionClick();
    final previous = _enabled;
    // Gạt ngay rồi mới gọi mạng: một công tắc đứng im nửa giây đọc như hỏng.
    setState(() {
      _enabled = value;
      _saving = true;
    });

    try {
      await ref.read(pushApiProvider).setTaskProgressPush(value);
    } on AppException catch (error) {
      // Trả công tắc về chỗ cũ VÀ nói ra. Một công tắc gạt xong rồi lặng lẽ
      // không lưu là tệ hơn hẳn một công tắc báo lỗi: lần sau mở lại thấy nó
      // ở vị trí cũ mà không hiểu vì sao.
      if (!mounted) return;
      setState(() => _enabled = previous);
      showOmniToast(context, error.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const OmniAppBar(title: 'Thông báo'),
      body: switch ((_enabled, _loadError)) {
        (_, final Object error?) => OmniErrorView(
          error: error,
          onRetry: () {
            setState(() => _loadError = null);
            _load();
          },
        ),
        (null, _) => const Center(child: CircularProgressIndicator.adaptive()),
        (final bool value, _) => ListView(
          padding: const EdgeInsets.fromLTRB(
            16,
            12,
            16,
            OmniSpacing.bottomSafe,
          ),
          children: [
            OmniGroupSection(
              children: [
                OmniGroupRow(
                  icon: LucideIcons.bell,
                  title: 'Báo khi có công đoạn xong',
                  trailing: Switch.adaptive(
                    value: value,
                    onChanged: _saving ? null : _set,
                  ),
                ),
              ],
            ),
            if (ref.watch(chatPermsProvider).canUse) ...[
              const SizedBox(height: OmniGroupSection.gap * 2),
              OmniGroupSection(
                title: 'Nhắn tin',
                footer: 'Khi đang mở app. Máy để im lặng thì không kêu.',
                children: [
                  OmniGroupRow(
                    icon: LucideIcons.volume2,
                    title: 'Âm thanh tin nhắn',
                    trailing: Switch.adaptive(
                      key: const Key('chat-sound-switch'),
                      value: ref.watch(chatSoundEnabledProvider),
                      onChanged: (on) {
                        HapticFeedback.selectionClick();
                        ref.read(chatSoundEnabledProvider.notifier).set(on);
                      },
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      },
    );
  }
}
