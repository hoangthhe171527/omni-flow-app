import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/device/barcode_camera.dart';
import '../platform/omni_dialogs.dart';
import '../theme/omni_theme.dart';
import '../tokens/tokens.dart';
import 'omni_glass.dart';

/// Mở khung quét mã vạch / serial bằng camera (toàn màn, nền tối) → mã đọc
/// được, hoặc null khi đóng. Rung nhẹ khi đọc được rồi đóng ngay.
///
/// Xin quyền đúng lúc (chuẩn Mobile UI, 07 "Quyền hệ điều hành"): chưa hỏi
/// thì màn mồi một câu lợi ích + MỘT nút mở hộp thoại hệ thống (không ✕ trước
/// hộp thoại); bị từ chối thì báo + "Mở Cài đặt" + "Nhập tay"; máy không có
/// camera thì chỉ "Nhập tay". Camera lấy từ [barcodeCameraProvider] (test bơm
/// bản giả).
Future<String?> showOmniBarcodeScanner(
  BuildContext context, {
  String title = 'Quét mã vạch',
  String manualTitle = 'Nhập mã',
  String manualHint = 'Serial hoặc mã vạch',
}) => Navigator.of(context).push<String>(
  MaterialPageRoute(
    fullscreenDialog: true,
    builder: (_) => OmniBarcodeScanner(
      title: title,
      manualTitle: manualTitle,
      manualHint: manualHint,
    ),
  ),
);

enum _Stage { checking, primer, camera, denied, unsupported }

class OmniBarcodeScanner extends ConsumerStatefulWidget {
  const OmniBarcodeScanner({
    super.key,
    this.title = 'Quét mã vạch',
    this.manualTitle = 'Nhập mã',
    this.manualHint = 'Serial hoặc mã vạch',
  });

  final String title;
  final String manualTitle;
  final String manualHint;

  @override
  ConsumerState<OmniBarcodeScanner> createState() => _OmniBarcodeScannerState();
}

class _OmniBarcodeScannerState extends ConsumerState<OmniBarcodeScanner> {
  late final BarcodeCamera _camera = ref.read(barcodeCameraProvider);
  late final AppLifecycleListener _life;
  BarcodeCameraSession? _session;
  _Stage _stage = _Stage.checking;
  bool _done = false;
  bool _manualOpen = false;

  @override
  void initState() {
    super.initState();
    // Quay lại từ Cài đặt sau khi bật camera: mở luôn khung quét.
    _life = AppLifecycleListener(
      onResume: () {
        if (_stage == _Stage.denied) unawaited(_check(fromSettings: true));
      },
    );
    unawaited(_check());
  }

  @override
  void dispose() {
    _life.dispose();
    unawaited(_session?.dispose());
    super.dispose();
  }

  Future<void> _check({bool fromSettings = false}) async {
    final access = await _camera.access();
    if (!mounted) return;
    switch (access) {
      case BarcodeCameraAccess.granted:
        _startCamera();
      case BarcodeCameraAccess.notAsked:
        // Từ Cài đặt về mà vẫn chưa bật: giữ màn báo từ chối.
        if (!fromSettings) setState(() => _stage = _Stage.primer);
      case BarcodeCameraAccess.denied:
        setState(() => _stage = _Stage.denied);
      case BarcodeCameraAccess.unsupported:
        setState(() => _stage = _Stage.unsupported);
    }
  }

  void _startCamera() {
    unawaited(_session?.dispose());
    _session = _camera.open(onCode: _onCode, onFailure: _onFailure);
    setState(() => _stage = _Stage.camera);
  }

  void _onFailure(BarcodeCameraFailure f) {
    if (!mounted) return;
    setState(
      () => _stage = f == BarcodeCameraFailure.denied
          ? _Stage.denied
          : _Stage.unsupported,
    );
  }

  void _onCode(String code) {
    if (_done || _manualOpen || !mounted) return;
    final v = code.trim();
    if (v.isEmpty) return;
    _done = true;
    unawaited(HapticFeedback.lightImpact());
    Navigator.of(context).pop(v);
  }

  Future<void> _manual() async {
    _manualOpen = true;
    final v = await showOmniPrompt(
      context: context,
      title: widget.manualTitle,
      confirmLabel: 'Xong',
      hintText: widget.manualHint,
      fieldKey: const ValueKey('omni-scan-manual-field'),
    );
    _manualOpen = false;
    if (!mounted || _done || v == null || v.trim().isEmpty) return;
    _done = true;
    Navigator.of(context).pop(v.trim());
  }

  /// Khung quét là màn TỐI cố định (như khung xem ảnh): nút, chữ luôn sáng
  /// trên nền camera, kể cả khi app đang ở chế độ Sáng.
  @override
  Widget build(BuildContext context) => Theme(
    data: OmniTheme.dark(Theme.of(context).platform),
    child: Builder(builder: _body),
  );

  Widget _body(BuildContext context) {
    final session = _session;
    return Scaffold(
      key: const ValueKey('omni-scan'),
      backgroundColor: Colors.black,
      body: switch (_stage) {
        _Stage.checking => _Frame(title: widget.title, child: const SizedBox()),
        _Stage.primer => _Notice(
          key: const ValueKey('omni-scan-primer'),
          icon: LucideIcons.scanBarcode,
          title: 'Quét mã bằng camera',
          message:
              'Viomni chỉ dùng camera khi bạn mở khung quét, để đọc serial '
              'và mã vạch trên hàng.',
          actions: [
            FilledButton(
              key: const ValueKey('omni-scan-allow'),
              onPressed: _startCamera,
              child: const Text('Tiếp tục', maxLines: 1),
            ),
          ],
        ),
        _Stage.camera when session != null => _CameraView(
          title: widget.title,
          session: session,
          onManual: _manual,
        ),
        _Stage.denied || _Stage.camera => _Frame(
          title: widget.title,
          child: _Notice(
            key: const ValueKey('omni-scan-denied'),
            icon: LucideIcons.cameraOff,
            title: 'Chưa cho phép dùng camera',
            message: _camera.canOpenSettings
                ? 'Bật camera cho Viomni trong Cài đặt, hoặc nhập mã bằng tay.'
                : 'Cho phép camera trong trình duyệt, hoặc nhập mã bằng tay.',
            actions: [
              if (_camera.canOpenSettings)
                FilledButton(
                  key: const ValueKey('omni-scan-settings'),
                  onPressed: () => unawaited(_camera.openSettings()),
                  child: const Text('Mở Cài đặt', maxLines: 1),
                ),
              _ManualButton(
                strong: !_camera.canOpenSettings,
                onPressed: _manual,
              ),
            ],
          ),
        ),
        _Stage.unsupported => _Frame(
          title: widget.title,
          child: _Notice(
            key: const ValueKey('omni-scan-unsupported'),
            icon: LucideIcons.cameraOff,
            title: 'Không mở được camera',
            message: 'Máy này chưa quét được bằng camera. Nhập mã bằng tay.',
            actions: [_ManualButton(strong: true, onPressed: _manual)],
          ),
        ),
      },
    );
  }
}

/// Thanh trên của khung quét: ✕ · tiêu đề · nút phải.
class _TopBar extends StatelessWidget {
  const _TopBar({required this.title, this.trailing = const []});

  final String title;
  final List<Widget> trailing;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          OmniSpacing.md,
          OmniSpacing.sm,
          OmniSpacing.md,
          0,
        ),
        child: SizedBox(
          height: 44,
          child: Stack(
            children: [
              // Tiêu đề giữa màn, chừa chỗ hai nút mỗi bên.
              Positioned.fill(
                left: 104,
                right: 104,
                child: Center(
                  child: Text(
                    title,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: OmniType.bodyStrong.copyWith(
                      color: scheme.onSurface,
                    ),
                  ),
                ),
              ),
              Row(
                children: [
                  _RoundButton(
                    key: const ValueKey('omni-scan-close'),
                    tooltip: 'Đóng',
                    icon: LucideIcons.x,
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                  const Spacer(),
                  for (final w in trailing) ...[
                    const SizedBox(width: OmniSpacing.sm),
                    w,
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Nút tròn kính tối trên nền camera (44×44).
class _RoundButton extends StatelessWidget {
  const _RoundButton({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.onPressed,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => OmniGlass(
    blur: false,
    radius: 22,
    child: IconButton(
      tooltip: tooltip,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 44, height: 44),
      onPressed: onPressed,
      icon: Icon(
        icon,
        size: OmniIconSize.md,
        color: Theme.of(context).colorScheme.onSurface,
      ),
    ),
  );
}

/// Màn báo (từ chối / không có camera) có ✕ ở trên.
class _Frame extends StatelessWidget {
  const _Frame({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      _TopBar(title: title),
      Expanded(child: child),
    ],
  );
}

/// Icon tròn · tiêu đề · một câu · nút ở vùng ngón cái.
class _Notice extends StatelessWidget {
  const _Notice({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    required this.actions,
  });

  final IconData icon;
  final String title;
  final String message;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          OmniSpacing.xxl,
          0,
          OmniSpacing.xxl,
          OmniSpacing.lg,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Spacer(),
            Center(
              child: Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest,
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 32, color: scheme.onSurface),
              ),
            ),
            const SizedBox(height: OmniSpacing.lg),
            Text(
              title,
              textAlign: TextAlign.center,
              style: OmniType.title.copyWith(color: scheme.onSurface),
            ),
            const SizedBox(height: OmniSpacing.sm),
            Text(
              message,
              textAlign: TextAlign.center,
              style: OmniType.body.copyWith(color: scheme.onSurfaceVariant),
            ),
            const Spacer(),
            for (final (i, a) in actions.indexed) ...[
              if (i > 0) const SizedBox(height: OmniSpacing.xs),
              SizedBox(height: 52, child: a),
            ],
          ],
        ),
      ),
    );
  }
}

class _ManualButton extends StatelessWidget {
  const _ManualButton({required this.strong, required this.onPressed});

  final bool strong;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    const label = Text('Nhập tay', maxLines: 1);
    const icon = Icon(LucideIcons.keyboard, size: OmniIconSize.md);
    return strong
        ? FilledButton.icon(
            key: const ValueKey('omni-scan-manual'),
            onPressed: onPressed,
            icon: icon,
            label: label,
          )
        : TextButton.icon(
            key: const ValueKey('omni-scan-manual'),
            onPressed: onPressed,
            icon: icon,
            label: label,
          );
  }
}

/// Camera đang chạy: khung ngắm giữa màn (ngoài khung tối đi), ✕ · đèn ·
/// đổi camera ở trên, "Nhập tay" ở đáy.
class _CameraView extends StatelessWidget {
  const _CameraView({
    required this.title,
    required this.session,
    required this.onManual,
  });

  final String title;
  final BarcodeCameraSession session;
  final VoidCallback onManual;

  /// Khung chữ nhật nằm ngang (nhãn serial / mã vạch 1D), hơi trên giữa màn.
  static Rect windowFor(Size size) {
    final w = math.min(size.width - 2 * 40, 320.0);
    final h = w * 0.62;
    final center = Offset(size.width / 2, size.height * 0.42);
    return Rect.fromCenter(center: center, width: w, height: h);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, box) {
        final window = windowFor(box.biggest);
        return Stack(
          key: const ValueKey('omni-scan-camera'),
          children: [
            Positioned.fill(
              child: session.buildPreview(context, scanWindow: window),
            ),
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _ScanFramePainter(
                    window: window,
                    stroke: scheme.onSurface,
                  ),
                ),
              ),
            ),
            Positioned(
              left: OmniSpacing.xxl,
              right: OmniSpacing.xxl,
              top: window.bottom + OmniSpacing.lg,
              child: Text(
                'Đưa serial hoặc mã vạch vào khung',
                textAlign: TextAlign.center,
                style: OmniType.body.copyWith(color: scheme.onSurface),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              child: _TopBar(
                title: title,
                trailing: [
                  ValueListenableBuilder<bool?>(
                    valueListenable: session.torch,
                    builder: (_, on, _) => on == null
                        ? const SizedBox.shrink()
                        : _RoundButton(
                            key: const ValueKey('omni-scan-torch'),
                            tooltip: on ? 'Tắt đèn' : 'Bật đèn',
                            icon: on
                                ? LucideIcons.flashlightOff
                                : LucideIcons.flashlight,
                            onPressed: () => unawaited(session.toggleTorch()),
                          ),
                  ),
                  ValueListenableBuilder<bool>(
                    valueListenable: session.canSwitch,
                    builder: (_, can, _) => !can
                        ? const SizedBox.shrink()
                        : _RoundButton(
                            key: const ValueKey('omni-scan-switch'),
                            tooltip: 'Đổi camera',
                            icon: LucideIcons.switchCamera,
                            onPressed: () => unawaited(session.switchCamera()),
                          ),
                  ),
                ],
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    OmniSpacing.xl,
                    0,
                    OmniSpacing.xl,
                    OmniSpacing.lg,
                  ),
                  child: OmniGlass(
                    blur: false,
                    radius: 14,
                    child: TextButton.icon(
                      key: const ValueKey('omni-scan-manual'),
                      onPressed: onManual,
                      style: TextButton.styleFrom(
                        minimumSize: const Size.fromHeight(50),
                        foregroundColor: scheme.onSurface,
                      ),
                      icon: const Icon(
                        LucideIcons.keyboard,
                        size: OmniIconSize.md,
                      ),
                      label: const Text('Nhập tay', maxLines: 1),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Phủ tối ngoài khung ngắm + bốn góc sáng.
class _ScanFramePainter extends CustomPainter {
  const _ScanFramePainter({required this.window, required this.stroke});

  final Rect window;
  final Color stroke;

  static const _radius = 18.0;
  static const _corner = 28.0;

  @override
  void paint(Canvas canvas, Size size) {
    final hole = RRect.fromRectAndRadius(
      window,
      const Radius.circular(_radius),
    );
    canvas.drawPath(
      Path.combine(
        PathOperation.difference,
        Path()..addRect(Offset.zero & size),
        Path()..addRRect(hole),
      ),
      Paint()..color = Colors.black.withValues(alpha: 0.55),
    );
    final pen = Paint()
      ..color = stroke
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;
    final r = window;
    const k = _corner;
    const d = _radius * 2;
    // Mỗi góc: cạnh ngang · cung · cạnh dọc.
    canvas
      ..drawPath(
        Path()
          ..moveTo(r.left, r.top + k)
          ..lineTo(r.left, r.top + _radius)
          ..arcTo(
            Rect.fromLTWH(r.left, r.top, d, d),
            math.pi,
            math.pi / 2,
            false,
          )
          ..lineTo(r.left + k, r.top),
        pen,
      )
      ..drawPath(
        Path()
          ..moveTo(r.right - k, r.top)
          ..lineTo(r.right - _radius, r.top)
          ..arcTo(
            Rect.fromLTWH(r.right - d, r.top, d, d),
            -math.pi / 2,
            math.pi / 2,
            false,
          )
          ..lineTo(r.right, r.top + k),
        pen,
      )
      ..drawPath(
        Path()
          ..moveTo(r.right, r.bottom - k)
          ..lineTo(r.right, r.bottom - _radius)
          ..arcTo(
            Rect.fromLTWH(r.right - d, r.bottom - d, d, d),
            0,
            math.pi / 2,
            false,
          )
          ..lineTo(r.right - k, r.bottom),
        pen,
      )
      ..drawPath(
        Path()
          ..moveTo(r.left + k, r.bottom)
          ..lineTo(r.left + _radius, r.bottom)
          ..arcTo(
            Rect.fromLTWH(r.left, r.bottom - d, d, d),
            math.pi / 2,
            math.pi / 2,
            false,
          )
          ..lineTo(r.left, r.bottom - k),
        pen,
      );
  }

  @override
  bool shouldRepaint(_ScanFramePainter old) =>
      old.window != window || old.stroke != stroke;
}
