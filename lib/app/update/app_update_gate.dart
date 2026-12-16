import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/config/app_config.dart';
import '../../core/network/app_outdated.dart';
import '../../design/tokens/tokens.dart';
import '../../modules/chat/chat.dart';

/// Phủ màn "Cần cập nhật" lên cả app khi máy chủ từ chối bản này (duyệt
/// 16/12/2026). Màn bên dưới vẫn còn nguyên: máy chủ hạ mức tối thiểu thì lượt
/// gọi kế tiếp thành công và lớp phủ tự gỡ. Đang gọi thoại thì đợi gọi xong —
/// phủ lên là mất nút cúp máy.
class AppUpdateGate extends ConsumerWidget {
  const AppUpdateGate({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final outdated = ref.watch(appOutdatedProvider);
    final blocked = outdated != null && !ref.watch(chatCallInProgressProvider);
    return Stack(
      fit: StackFit.expand,
      children: [
        ExcludeFocus(
          excluding: blocked,
          child: ExcludeSemantics(excluding: blocked, child: child),
        ),
        if (blocked) AppUpdatePage(storeUrl: outdated.storeUrl),
      ],
    );
  }
}

/// Màn "Cần cập nhật": một nút mở đúng cửa hàng. Không có liên kết (hoặc không
/// mở được) thì chỉ cách tìm trên cửa hàng.
class AppUpdatePage extends StatefulWidget {
  const AppUpdatePage({super.key, required this.storeUrl});

  final Uri? storeUrl;

  @override
  State<AppUpdatePage> createState() => _AppUpdatePageState();
}

class _AppUpdatePageState extends State<AppUpdatePage> {
  bool _openFailed = false;

  String get _store =>
      defaultTargetPlatform == TargetPlatform.iOS ? 'App Store' : 'Google Play';

  Future<void> _open(Uri url) async {
    var opened = false;
    try {
      opened = await launchUrl(url, mode: LaunchMode.externalApplication);
    } catch (_) {
      opened = false;
    }
    if (mounted) setState(() => _openFailed = !opened);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final muted = OmniType.body.copyWith(color: scheme.onSurfaceVariant);
    final url = widget.storeUrl;
    final byHand = url == null || _openFailed;

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: Center(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.symmetric(
                        horizontal: OmniSpacing.xl,
                        vertical: OmniSpacing.lg,
                      ),
                      child: Column(
                        children: [
                          const _UpdateHero(),
                          const SizedBox(height: OmniSpacing.sm),
                          Semantics(
                            header: true,
                            child: Text(
                              'Cần cập nhật Viomni',
                              textAlign: TextAlign.center,
                              style: OmniType.displayLg.copyWith(
                                fontWeight: FontWeight.w700,
                                color: scheme.onSurface,
                              ),
                            ),
                          ),
                          const SizedBox(height: OmniSpacing.sm),
                          Text(
                            'Bản ${AppConfig.appVersion} đã ngừng hỗ trợ.',
                            textAlign: TextAlign.center,
                            style: muted,
                          ),
                          Semantics(
                            liveRegion: _openFailed,
                            child: Text.rich(
                              byHand
                                  ? TextSpan(
                                      text: 'Tìm ',
                                      children: [
                                        TextSpan(
                                          text: 'Viomni',
                                          style: OmniType.bodyStrong.copyWith(
                                            color: scheme.onSurface,
                                          ),
                                        ),
                                        TextSpan(
                                          text: ' trên $_store để cập nhật.',
                                        ),
                                      ],
                                    )
                                  : const TextSpan(
                                      text:
                                          'Cập nhật xong bạn vẫn đăng nhập '
                                          'sẵn.',
                                    ),
                              textAlign: TextAlign.center,
                              style: muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (url != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      OmniSpacing.lg,
                      OmniSpacing.sm,
                      OmniSpacing.lg,
                      OmniSpacing.sm,
                    ),
                    child: FilledButton(
                      onPressed: () => _open(url),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(52),
                      ),
                      child: Text('Mở $_store'),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Ô xanh có mũi tên tải xuống giữa ba vòng mờ — cùng kiểu ô phong bì của màn
/// Quên mật khẩu, nhưng đứng yên: màn này không có gì đang chạy.
class _UpdateHero extends StatelessWidget {
  const _UpdateHero();

  static const _rings = [(136.0, 0.34), (158.0, 0.2), (180.0, 0.1)];

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: 180,
        child: Stack(
          alignment: Alignment.center,
          children: [
            for (final (size, alpha) in _rings)
              Container(
                width: size,
                height: size,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    width: 1.5,
                    color: accent.withValues(alpha: alpha),
                  ),
                ),
              ),
            Container(
              width: 104,
              height: 104,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(30),
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Color(0xFF4C8DFF),
                    Color(0xFF1D4FD1),
                    Color(0xFF13388F),
                  ],
                  stops: [0, 0.55, 1],
                ),
              ),
              child: const Icon(
                LucideIcons.download,
                size: OmniIconSize.hero,
                color: Colors.white,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
