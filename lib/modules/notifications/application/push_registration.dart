part of 'push_notifications.dart';

extension _PushRegistration on PushNotifications {
  Future<void> _initializeLocalNotifications() async {
    // Icon nhỏ một màu (drawable/ic_stat_viomni), cùng icon với thông báo FCM
    // khai trong AndroidManifest. Icon app nhiều màu ở đây sẽ thành ô vuông trắng.
    const android = AndroidInitializationSettings('ic_stat_viomni');
    final ios = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
      // Push "Cuộc gọi nhỡ": máy chủ gửi `aps.category`; nhấn giữ có
      // "Gọi lại" (mở app — cần micro + màn gọi).
      notificationCategories: [
        DarwinNotificationCategory(
          chatCallMissedCategory,
          actions: [
            DarwinNotificationAction.plain(
              chatCallBackAction,
              'Gọi lại',
              options: {DarwinNotificationActionOption.foreground},
            ),
          ],
        ),
      ],
    );
    await _local.initialize(
      InitializationSettings(android: android, iOS: ios),
      onDidReceiveNotificationResponse: (response) =>
          _openFromLocalNotificationPayload(
            response.payload,
            action: response.actionId,
          ),
    );
    await _local
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.createNotificationChannel(_androidChannel);
    await _local
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.createNotificationChannel(_taskChannel);
    final launchDetails = await _local.getNotificationAppLaunchDetails();
    if (launchDetails?.didNotificationLaunchApp ?? false) {
      _openFromLocalNotificationPayload(
        launchDetails?.notificationResponse?.payload,
        action: launchDetails?.notificationResponse?.actionId,
      );
    }
  }

  Future<void> _register(String token) async {
    final platform = _runtimePushPlatform;
    if (!_started || platform == null) return;
    _token = token;
    if (_registering) return;
    _registering = true;
    final generation = _lifecycleGeneration;
    final registeringToken = token;
    try {
      // iOS: token PushKit VoIP đi cùng lần đăng ký (gọi thoại Đợt 3). Chưa
      // có token → không gửi khoá (máy chủ giữ nguyên), không gửi rỗng (rỗng
      // = tắt VoIP máy này). Android: không gửi.
      final voipToken = platform == 'ios'
          ? await _ref.read(chatVoipTokenProvider)()
          : null;
      await _ref
          .read(pushApiProvider)
          .register(registeringToken, platform, voipToken: voipToken);
      if (!_isActive(generation)) {
        await _unregisterSafely(
          registeringToken,
          reason: 'registration completed after stop',
        );
        return;
      }
      _registrationAttempts = 0;
      _registrationRetry?.cancel();
      _registrationRetry = null;
      _lastRegisteredToken = registeringToken;
      _lastRegisteredAt = DateTime.now();
      if (kDebugMode) {
        debugPrint('Push token registered with Viomni [$platform].');
      }
    } catch (error, stackTrace) {
      // Token refresh must never break the authenticated session. Retry with a
      // capped backoff: this covers an API deploy/restart and flaky mobile data.
      if (kDebugMode) {
        debugPrint(
          'Push token registration failed [$platform]: $error\n$stackTrace',
        );
      }
      if (_isActive(generation)) _scheduleRegistrationRetry();
    } finally {
      _registering = false;
      final latestToken = _token;
      final lifecycleChanged = generation != _lifecycleGeneration;
      if (_started &&
          latestToken != null &&
          (lifecycleChanged || latestToken != registeringToken)) {
        unawaited(_register(latestToken));
      }
    }
  }

  /// Repairs registrations created before background push was enabled.
  ///
  /// FCM may keep accepting an obsolete token for a short period after an app
  /// update even though that installation no longer receives messages. Rotate
  /// it once for this migration, unregister the old value, then let the normal
  /// refresh listener maintain it from that point forward.
  Future<String?> _refreshStaleTokenOnce(String platform) async {
    final preferences = await SharedPreferences.getInstance();
    if ((preferences.getInt(_tokenRefreshGenerationKey) ?? 0) >=
        _tokenRefreshGeneration) {
      return _getFcmToken(platform);
    }

    final previous = await _getFcmToken(platform);
    if (previous != null && previous.isNotEmpty) {
      await _unregisterSafely(previous, reason: 'stale token rotation');
    }

    await FirebaseMessaging.instance.deleteToken();
    final replacement = await _getFcmToken(platform);
    if (replacement == null || replacement.isEmpty) {
      throw StateError('FCM did not issue a replacement token.');
    }
    await preferences.setInt(
      _tokenRefreshGenerationKey,
      _tokenRefreshGeneration,
    );
    return replacement;
  }

  Future<String?> _getFcmToken(String platform) async {
    if (platform == 'ios') {
      await waitForApnsToken(
        readToken: FirebaseMessaging.instance.getAPNSToken,
      );
    }
    return FirebaseMessaging.instance.getToken();
  }

  void _scheduleRegistrationRetry() {
    _registrationRetry?.cancel();
    final seconds = switch (_registrationAttempts++) {
      0 => 15,
      1 => 60,
      _ => 300,
    };
    _registrationRetry = Timer(Duration(seconds: seconds), () {
      final token = _token;
      if (_started && token != null) unawaited(_register(token));
    });
  }
}
