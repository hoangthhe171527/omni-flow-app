import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_app/app/update/app_update_gate.dart';
import 'package:omni_app/core/network/active_tenant.dart';
import 'package:omni_app/core/network/app_outdated.dart';
import 'package:omni_app/core/network/dio_provider.dart';
import 'package:omni_app/core/storage/token_store.dart';
import 'package:omni_app/design/theme/omni_theme.dart';
import 'package:omni_app/modules/chat/chat.dart';

/// Ảnh chụp để nhìn bằng mắt:
///   flutter test test/app/update --dart-define=UPDATE_SHOTS=D:/anh --update-goldens
const _shots = String.fromEnvironment('UPDATE_SHOTS');

void main() {
  group('lượt gọi API', () {
    late _Adapter adapter;
    late ProviderContainer container;
    late Dio dio;

    setUp(() {
      adapter = _Adapter();
      container = ProviderContainer(
        overrides: [tokenStoreProvider.overrideWithValue(_MemoryTokenStore())],
      );
      addTearDown(container.dispose);
      container.read(activeTenantIdProvider.notifier).state = 't1';
      dio = container.read(dioProvider)..httpClientAdapter = adapter;
    });

    Future<void> get(String path) =>
        dio.get<Object>(path).then((_) {}, onError: (_) {});

    test('426 APP_TOO_OLD bật màn cập nhật kèm liên kết cửa hàng', () async {
      adapter.reply(426, {
        'message': 'Bản cũ',
        'error_code': 'APP_TOO_OLD',
        'store_url': 'https://play.google.com/store/apps/details?id=x',
      });
      await get('/api/v1/orders');
      expect(
        container.read(appOutdatedProvider)?.storeUrl?.host,
        'play.google.com',
      );
    });

    test('426 khác, hoặc lỗi khác mang cùng mã, thì không bật', () async {
      adapter.reply(426, {'message': 'Upgrade'});
      await get('/api/v1/orders');
      adapter.reply(409, {'error_code': 'APP_TOO_OLD'});
      await get('/api/v1/orders');
      expect(container.read(appOutdatedProvider), isNull);
    });

    test('liên kết không phải https thì bỏ', () async {
      for (final bad in ['javascript:alert(1)', 'http://a.vn', '', null, 5]) {
        adapter.reply(426, {'error_code': 'APP_TOO_OLD', 'store_url': bad});
        container.read(appOutdatedProvider.notifier).state = null;
        await get('/api/v1/orders');
        expect(container.read(appOutdatedProvider), isNotNull);
        expect(container.read(appOutdatedProvider)!.storeUrl, isNull);
      }
    });

    test('máy chủ nhận lại bản này thì gỡ; /auth/ không tính', () async {
      adapter.reply(426, {'error_code': 'APP_TOO_OLD'});
      await get('/api/v1/orders');
      adapter.reply(200, {'data': <Object>[]});
      await get('/api/v1/auth/refresh');
      expect(container.read(appOutdatedProvider), isNotNull);
      await get('/api/v1/orders');
      expect(container.read(appOutdatedProvider), isNull);
    });
  });

  group('màn', () {
    late _Launcher launcher;
    setUpAll(_loadFonts);
    setUp(() => launcher = _Launcher()..install());

    Future<ProviderContainer> pump(
      WidgetTester tester, {
      ThemeData? theme,
      bool calling = false,
      double textScale = 1,
      Size size = const Size(390, 844),
    }) async {
      tester.view.physicalSize = size * 2;
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      final container = ProviderContainer(
        overrides: [chatCallInProgressProvider.overrideWithValue(calling)],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: theme ?? OmniTheme.light(),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(textScale)),
              child: AppUpdateGate(child: child!),
            ),
            home: const Scaffold(body: TextField()),
          ),
        ),
      );
      return container;
    }

    final store = Uri.parse('https://play.google.com/store/apps/details?id=x');

    testWidgets('phủ app, giữ nguyên chữ đang gõ, gỡ được', (tester) async {
      final container = await pump(tester);
      await tester.enterText(find.byType(TextField), 'đang gõ');
      expect(find.byType(AppUpdatePage), findsNothing);

      container.read(appOutdatedProvider.notifier).state = AppOutdated(
        storeUrl: store,
      );
      await tester.pump();
      expect(find.text('Cần cập nhật Viomni'), findsOneWidget);
      expect(tester.testTextInput.isVisible, isFalse);

      container.read(appOutdatedProvider.notifier).state = null;
      await tester.pump();
      expect(find.byType(AppUpdatePage), findsNothing);
      expect(find.text('đang gõ'), findsOneWidget);
    });

    testWidgets('nút mở đúng cửa hàng; mở hỏng thì chỉ cách tìm', (
      tester,
    ) async {
      final container = await pump(tester);
      container.read(appOutdatedProvider.notifier).state = AppOutdated(
        storeUrl: store,
      );
      await tester.pump();
      await tester.tap(find.text('Mở Google Play'));
      await tester.pump();
      expect(launcher.opened, [store.toString()]);
      expect(find.textContaining('Cập nhật xong'), findsOneWidget);

      launcher.result = false;
      await tester.tap(find.text('Mở Google Play'));
      await tester.pump();
      await tester.pump();
      expect(
        find.text(
          'Tìm Viomni trên Google Play để cập nhật.',
          findRichText: true,
        ),
        findsOneWidget,
      );
    });

    testWidgets('đang gọi thoại thì chưa phủ', (tester) async {
      final container = await pump(tester, calling: true);
      container.read(appOutdatedProvider.notifier).state = const AppOutdated();
      await tester.pump();
      expect(find.byType(AppUpdatePage), findsNothing);
    });

    for (final (name, theme, url, platform, scale, size) in [
      ('sang', OmniTheme.light(), store, TargetPlatform.android, 1.0, null),
      ('toi-ios', OmniTheme.dark(), store, TargetPlatform.iOS, 1.0, null),
      ('khong-lien-ket', OmniTheme.dark(), null, TargetPlatform.iOS, 1.0, null),
      (
        'nho-chu-lon',
        OmniTheme.light(),
        store,
        TargetPlatform.android,
        1.3,
        const Size(320, 480),
      ),
    ]) {
      testWidgets('không tràn: $name', (tester) async {
        debugDefaultTargetPlatformOverride = platform;
        final container = await pump(
          tester,
          theme: theme,
          textScale: scale,
          size: size ?? const Size(390, 844),
        );
        container.read(appOutdatedProvider.notifier).state = AppOutdated(
          storeUrl: url,
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(
          find.byType(FilledButton),
          url == null ? findsNothing : findsOneWidget,
        );
        if (_shots.isNotEmpty) {
          await expectLater(
            find.byType(MaterialApp),
            matchesGoldenFile(Uri.file('$_shots/$name.png', windows: true)),
          );
        }
        debugDefaultTargetPlatformOverride = null;
      });
    }
  });
}

Future<void> _loadFonts() async {
  final loader = FontLoader('Be Vietnam Pro');
  for (final f in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
    final bytes = File('assets/fonts/BeVietnamPro-$f.ttf').readAsBytesSync();
    loader.addFont(Future.value(ByteData.view(bytes.buffer)));
  }
  await loader.load();

  final icons = FontLoader('packages/lucide_icons_flutter/Lucide')
    ..addFont(
      rootBundle.load('packages/lucide_icons_flutter/assets/lucide.ttf'),
    );
  await icons.load();
}

/// Kênh của url_launcher: ghi lại liên kết được mở.
class _Launcher {
  final opened = <String>[];
  bool result = true;

  void install() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/url_launcher'),
          (call) async {
            opened.add((call.arguments as Map)['url'] as String);
            return result;
          },
        );
  }
}

class _MemoryTokenStore extends TokenStore {
  _MemoryTokenStore() : super(const FlutterSecureStorage());

  @override
  Future<String?> readAccessToken() async => 'tok';

  @override
  Future<String?> readRefreshToken() async => 'r1';
}

class _Adapter implements HttpClientAdapter {
  int _status = 200;
  Object _body = const <String, Object>{};

  void reply(int status, Object body) {
    _status = status;
    _body = body;
  }

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => ResponseBody.fromString(
    jsonEncode(_body),
    _status,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );

  @override
  void close({bool force = false}) {}
}
