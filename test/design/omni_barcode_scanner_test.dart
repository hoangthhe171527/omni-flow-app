import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/core/device/barcode_camera.dart';
import 'package:omni_app/design/components/components.dart';

import '../support/fake_barcode_camera.dart';

/// Khung quét mã vạch dùng chung (`showOmniBarcodeScanner`) với camera giả:
/// màn mồi một nút, đọc được mã → rung nhẹ + trả mã, bị từ chối → "Mở Cài
/// đặt" + gõ tay, máy không có camera → chỉ gõ tay.
void main() {
  late List<MethodCall> platformCalls;

  setUp(() {
    platformCalls = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          platformCalls.add(call);
          return null;
        });
  });

  tearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null),
  );

  /// Mở khung quét từ một nút; [result] nhận giá trị trả về khi khung đóng.
  Future<List<String?>> pumpHost(WidgetTester t, FakeBarcodeCamera cam) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final results = <String?>[];
    await t.pumpWidget(
      ProviderScope(
        overrides: [barcodeCameraProvider.overrideWithValue(cam)],
        child: MaterialApp(
          home: Builder(
            builder: (c) => Scaffold(
              body: TextButton(
                key: const ValueKey('open'),
                onPressed: () async =>
                    results.add(await showOmniBarcodeScanner(c)),
                child: const Text('Mở'),
              ),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.byKey(const ValueKey('open')));
    await t.pumpAndSettle();
    return results;
  }

  testWidgets('đã cho phép: mở thẳng camera, đọc được mã → rung + trả mã', (
    t,
  ) async {
    final cam = FakeBarcodeCamera();
    final results = await pumpHost(t, cam);
    expect(find.byKey(const ValueKey('omni-scan-primer')), findsNothing);
    expect(find.byKey(const ValueKey('fake-camera-preview')), findsOneWidget);
    expect(find.text('Đưa serial hoặc mã vạch vào khung'), findsOneWidget);
    expect(find.byKey(const ValueKey('omni-scan-close')), findsOneWidget);

    // Đèn + đổi camera.
    await t.tap(find.byKey(const ValueKey('omni-scan-torch')));
    await t.pump();
    expect(cam.session!.torch.value, isTrue);
    expect(find.byTooltip('Tắt đèn'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('omni-scan-switch')));
    expect(cam.session!.switched, 1);

    cam.session!.read('  4410023 ');
    // Mã thứ hai tới ngay sau (cùng khung hình) không pop thêm lần nữa.
    cam.session!.read('4410024');
    await t.pumpAndSettle();
    expect(results, ['4410023']);
    expect(find.byKey(const ValueKey('omni-scan')), findsNothing);
    expect(
      platformCalls.where((c) => c.method == 'HapticFeedback.vibrate'),
      hasLength(1),
    );
    expect(cam.session!.disposed, isTrue);
  });

  testWidgets('chưa hỏi: màn mồi một nút, không ✕; Tiếp tục → camera', (
    t,
  ) async {
    final cam = FakeBarcodeCamera(initial: BarcodeCameraAccess.notAsked);
    await pumpHost(t, cam);
    expect(find.byKey(const ValueKey('omni-scan-primer')), findsOneWidget);
    expect(find.byKey(const ValueKey('omni-scan-close')), findsNothing);
    expect(find.byKey(const ValueKey('omni-scan-manual')), findsNothing);
    expect(cam.opened, 0);

    await t.tap(find.byKey(const ValueKey('omni-scan-allow')));
    await t.pumpAndSettle();
    expect(cam.opened, 1);
    expect(find.byKey(const ValueKey('omni-scan-camera')), findsOneWidget);

    // Hệ thống từ chối ở hộp thoại → màn báo + Mở Cài đặt + gõ tay.
    cam.session!.fail(BarcodeCameraFailure.denied);
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('omni-scan-denied')), findsOneWidget);
    expect(find.byKey(const ValueKey('omni-scan-settings')), findsOneWidget);
    expect(find.byKey(const ValueKey('omni-scan-manual')), findsOneWidget);
  });

  testWidgets('đã từ chối: Mở Cài đặt; Nhập tay → trả chữ đã gõ', (t) async {
    final cam = FakeBarcodeCamera(initial: BarcodeCameraAccess.denied);
    final results = await pumpHost(t, cam);
    expect(find.byKey(const ValueKey('omni-scan-denied')), findsOneWidget);
    expect(cam.opened, 0);

    await t.tap(find.byKey(const ValueKey('omni-scan-settings')));
    expect(cam.settingsOpened, 1);

    await t.tap(find.byKey(const ValueKey('omni-scan-manual')));
    await t.pumpAndSettle();
    await t.enterText(
      find.byKey(const ValueKey('omni-scan-manual-field')),
      ' SN-77 ',
    );
    await t.pump();
    await t.tap(find.text('Xong'));
    await t.pumpAndSettle();
    expect(results, ['SN-77']);
  });

  testWidgets('máy không có camera (web không camera): chỉ còn Nhập tay', (
    t,
  ) async {
    final cam = FakeBarcodeCamera(
      initial: BarcodeCameraAccess.unsupported,
      canOpenSettings: false,
    );
    final results = await pumpHost(t, cam);
    expect(find.byKey(const ValueKey('omni-scan-unsupported')), findsOneWidget);
    expect(find.byKey(const ValueKey('omni-scan-settings')), findsNothing);

    await t.tap(find.byKey(const ValueKey('omni-scan-close')));
    await t.pumpAndSettle();
    expect(results, [null]);
  });

  testWidgets('đang gõ tay trên khung camera: mã đọc được bị bỏ qua', (
    t,
  ) async {
    final cam = FakeBarcodeCamera();
    final results = await pumpHost(t, cam);
    await t.tap(find.byKey(const ValueKey('omni-scan-manual')));
    await t.pumpAndSettle();
    cam.session!.read('9999');
    await t.pumpAndSettle();
    // Hộp gõ tay vẫn mở, khung chưa đóng.
    expect(
      find.byKey(const ValueKey('omni-scan-manual-field')),
      findsOneWidget,
    );
    expect(results, isEmpty);

    await t.tap(find.text('Huỷ'));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('omni-scan-camera')), findsOneWidget);
  });
}
