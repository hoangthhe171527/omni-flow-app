import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

/// Quyền camera trước khi mở khung quét.
enum BarcodeCameraAccess {
  /// Đã cho phép: mở thẳng khung quét.
  granted,

  /// Chưa hỏi (hoặc Android — không phân biệt "chưa hỏi"): hiện màn mồi rồi
  /// mới để hệ thống hỏi.
  notAsked,

  /// Đã từ chối hẳn (iOS chỉ hỏi một lần): báo + "Mở Cài đặt" + gõ tay.
  denied,

  /// Máy không có / không mở được camera cho việc quét (máy tính, Windows):
  /// chỉ còn lối gõ tay.
  unsupported,
}

/// Vì sao khung quét đang chạy phải dừng.
enum BarcodeCameraFailure { denied, unsupported }

/// Một lượt mở camera: khung xem trước, đèn, đổi camera. Mỗi lần mở khung quét
/// một phiên; đóng khung thì [dispose].
abstract interface class BarcodeCameraSession {
  /// Khung xem trước; chỉ đọc mã nằm trong [scanWindow] (toạ độ của chính
  /// khung) khi có.
  Widget buildPreview(BuildContext context, {Rect? scanWindow});

  /// Đèn: `null` = máy / camera này không có đèn.
  ValueListenable<bool?> get torch;

  /// Có hơn một camera (trước / sau) để đổi.
  ValueListenable<bool> get canSwitch;

  Future<void> toggleTorch();
  Future<void> switchCamera();
  Future<void> dispose();
}

/// Cổng camera đọc mã vạch / QR — tách sau giao diện để test bơm bản giả
/// (test không mở camera thật). Bản thật: [MobileBarcodeCamera] (gói
/// `mobile_scanner`).
abstract interface class BarcodeCamera {
  /// Hỏi trạng thái quyền KHÔNG bật hộp thoại hệ thống.
  Future<BarcodeCameraAccess> access();

  /// Mở camera. [onCode] nhận mỗi mã đọc được (đã cắt khoảng trắng, khác
  /// rỗng); [onFailure] khi bị từ chối quyền / không mở được. Hộp thoại quyền
  /// của hệ thống bật lúc khung xem trước dựng lần đầu.
  BarcodeCameraSession open({
    required ValueChanged<String> onCode,
    required ValueChanged<BarcodeCameraFailure> onFailure,
  });

  /// Mở được trang quyền của app trong Cài đặt (web: không).
  bool get canOpenSettings;
  Future<void> openSettings();
}

/// Camera dùng cho mọi khung quét; test ghi đè bằng bản giả.
final barcodeCameraProvider = Provider<BarcodeCamera>(
  (ref) => const MobileBarcodeCamera(),
);

/// Bản thật trên `mobile_scanner` (BSD-3, Android CameraX + ML Kit, iOS
/// AVFoundation + Vision, web ZXing).
class MobileBarcodeCamera implements BarcodeCamera {
  const MobileBarcodeCamera();

  /// Kênh nội bộ của `mobile_scanner` (ghim 7.5.0 trong pubspec): `state` trả
  /// 0 chưa hỏi · 1 cho phép · 2 từ chối mà KHÔNG bật hộp thoại. Gói không mở
  /// hàm công khai cho việc này; lên bản gói phải kiểm lại tên kênh.
  static const _channel = MethodChannel(
    'dev.steenbakker.mobile_scanner/scanner/method',
  );

  static bool get _apple =>
      defaultTargetPlatform == TargetPlatform.iOS ||
      defaultTargetPlatform == TargetPlatform.macOS;

  @override
  Future<BarcodeCameraAccess> access() async {
    if (kIsWeb) return BarcodeCameraAccess.notAsked;
    final supported = _apple || defaultTargetPlatform == TargetPlatform.android;
    if (!supported) return BarcodeCameraAccess.unsupported;
    try {
      final raw = await _channel.invokeMethod<int>('state');
      return switch (raw) {
        1 => BarcodeCameraAccess.granted,
        // Android báo 2 cả khi chưa từng hỏi — vẫn hỏi được, nên mồi trước.
        2 when _apple => BarcodeCameraAccess.denied,
        _ => BarcodeCameraAccess.notAsked,
      };
    } on Object {
      return BarcodeCameraAccess.notAsked;
    }
  }

  @override
  BarcodeCameraSession open({
    required ValueChanged<String> onCode,
    required ValueChanged<BarcodeCameraFailure> onFailure,
  }) => _MobileScannerSession(onCode: onCode, onFailure: onFailure);

  @override
  bool get canOpenSettings => !kIsWeb;

  /// Trang quyền của app (gói `geolocator` đã có cho Chấm công; mở đúng
  /// trang của app trên cả hai hệ).
  @override
  Future<void> openSettings() async {
    try {
      await Geolocator.openAppSettings();
    } on Object {
      // Không mở được thì người dùng vẫn còn lối gõ tay.
    }
  }
}

class _MobileScannerSession implements BarcodeCameraSession {
  _MobileScannerSession({required this.onCode, required this.onFailure}) {
    _controller.addListener(_onState);
  }

  final ValueChanged<String> onCode;
  final ValueChanged<BarcodeCameraFailure> onFailure;

  final _controller = MobileScannerController(
    // Cùng một mã nằm yên trong khung chỉ báo một lần.
    detectionSpeed: DetectionSpeed.noDuplicates,
  );
  final _torch = ValueNotifier<bool?>(null);
  final _canSwitch = ValueNotifier<bool>(false);
  bool _failed = false;

  void _onState() {
    final v = _controller.value;
    _torch.value = switch (v.torchState) {
      TorchState.unavailable => null,
      TorchState.on => true,
      TorchState.off || TorchState.auto => false,
    };
    // iOS không báo số camera (null): điện thoại nào cũng có trước + sau.
    _canSwitch.value = v.isRunning && (v.availableCameras ?? 2) > 1;
    final error = v.error;
    if (error != null && !_failed) {
      _failed = true;
      onFailure(
        error.errorCode == MobileScannerErrorCode.permissionDenied
            ? BarcodeCameraFailure.denied
            : BarcodeCameraFailure.unsupported,
      );
    }
  }

  void _onDetect(BarcodeCapture capture) {
    for (final b in capture.barcodes) {
      final v = (b.rawValue ?? b.displayValue ?? '').trim();
      if (v.isNotEmpty) {
        onCode(v);
        return;
      }
    }
  }

  @override
  Widget buildPreview(BuildContext context, {Rect? scanWindow}) =>
      MobileScanner(
        controller: _controller,
        onDetect: _onDetect,
        scanWindow: scanWindow,
        // Lỗi do khung quét của app tự vẽ (qua [onFailure]).
        errorBuilder: (_, _) => const SizedBox.expand(),
      );

  @override
  ValueListenable<bool?> get torch => _torch;

  @override
  ValueListenable<bool> get canSwitch => _canSwitch;

  @override
  Future<void> toggleTorch() async {
    try {
      await _controller.toggleTorch();
    } on Object {
      // Máy không bật được đèn: bỏ qua, nút vẫn ở trạng thái cũ.
    }
  }

  @override
  Future<void> switchCamera() async {
    try {
      await _controller.switchCamera();
    } on Object {
      // Không đổi được camera: giữ camera đang chạy.
    }
  }

  @override
  Future<void> dispose() async {
    _controller.removeListener(_onState);
    _torch.dispose();
    _canSwitch.dispose();
    await _controller.dispose();
  }
}
