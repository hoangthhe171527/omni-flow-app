import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:omni_app/core/device/barcode_camera.dart';

/// Camera giả cho khung quét: không mở camera thật. [access] trả [initial];
/// [session] là lượt mở gần nhất — gọi `session!.read('...')` để giả một lần
/// đọc được mã, `session!.fail(...)` để giả bị từ chối / lỗi camera.
class FakeBarcodeCamera implements BarcodeCamera {
  FakeBarcodeCamera({
    this.initial = BarcodeCameraAccess.granted,
    this.canOpenSettings = true,
  });

  BarcodeCameraAccess initial;
  FakeBarcodeSession? session;
  int opened = 0;
  int settingsOpened = 0;

  @override
  final bool canOpenSettings;

  @override
  Future<BarcodeCameraAccess> access() async => initial;

  @override
  BarcodeCameraSession open({
    required ValueChanged<String> onCode,
    required ValueChanged<BarcodeCameraFailure> onFailure,
  }) {
    opened++;
    return session = FakeBarcodeSession(onCode, onFailure);
  }

  @override
  Future<void> openSettings() async => settingsOpened++;
}

class FakeBarcodeSession implements BarcodeCameraSession {
  FakeBarcodeSession(this._onCode, this._onFailure);

  final ValueChanged<String> _onCode;
  final ValueChanged<BarcodeCameraFailure> _onFailure;
  final _torch = ValueNotifier<bool?>(false);
  final _canSwitch = ValueNotifier<bool>(true);
  int switched = 0;
  bool disposed = false;

  void read(String code) => _onCode(code);
  void fail(BarcodeCameraFailure f) => _onFailure(f);

  @override
  Widget buildPreview(BuildContext context, {Rect? scanWindow}) =>
      const SizedBox.expand(key: ValueKey('fake-camera-preview'));

  @override
  ValueListenable<bool?> get torch => _torch;

  @override
  ValueListenable<bool> get canSwitch => _canSwitch;

  @override
  Future<void> toggleTorch() async => _torch.value = !(_torch.value ?? false);

  @override
  Future<void> switchCamera() async => switched++;

  @override
  Future<void> dispose() async => disposed = true;
}
