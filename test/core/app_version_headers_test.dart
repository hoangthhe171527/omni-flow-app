import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/core/config/app_config.dart';
import 'package:omni_app/core/network/dio_provider.dart';

/// Máy chủ dựa vào hai header này để chặn bản quá cũ (426 `APP_TOO_OLD`).
void main() {
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  for (final (platform, name) in [
    (TargetPlatform.iOS, 'ios'),
    (TargetPlatform.android, 'android'),
  ]) {
    test('gửi phiên bản và nền tảng trên $name', () {
      debugDefaultTargetPlatformOverride = platform;
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final headers = container.read(dioProvider).options.headers;
      expect(headers['X-App-Version'], AppConfig.appVersion);
      expect(headers['X-App-Platform'], name);
    });
  }

  test('nền tảng khác không gửi', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    expect(appVersionHeaders(), isEmpty);
  });
}
