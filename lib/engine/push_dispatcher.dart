import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import '../data/local/session_store.dart';
import '../data/remote/http_gateway.dart';
import '../data/remote/endpoint_registry.dart';
import 'ads_coordinator.dart';

@pragma('vm:entry-point')
Future<void> multiCoinBackgroundPushHandler(RemoteMessage message) async {
  if (kDebugMode) {
    debugPrint('[PushDispatcher] Background push: ${message.messageId}');
  }
}

class PushDispatcher {
  static final PushDispatcher _singleton = PushDispatcher._();
  factory PushDispatcher() => _singleton;
  PushDispatcher._();

  static PushDispatcher get shared => _singleton;

  static const MethodChannel _localNotifChannel =
      MethodChannel('com.multicoin.notifications/local');

  String? _deviceToken;
  String? get deviceToken => _deviceToken;

  @visibleForTesting
  Future<bool> Function()? needsPermissionOverrideForTest;

  @visibleForTesting
  Future<bool> Function()? requestPermissionOverrideForTest;

  FirebaseMessaging? get _messaging {
    try {
      return FirebaseMessaging.instance;
    } catch (_) {
      return null;
    }
  }

  /// Initializes Firebase Messaging listeners WITHOUT popping the OS permission prompt during splash.
  /// Permission is requested via a friendly custom prompt on the Home screen instead.
  Future<void> boot() async {
    try {
      final fcm = _messaging;
      if (fcm == null) return;

      FirebaseMessaging.onBackgroundMessage(multiCoinBackgroundPushHandler);

      await fcm.setForegroundNotificationPresentationOptions(
        alert: true,
        badge: true,
        sound: true,
      );

      _deviceToken = await fcm.getToken();
      if (_deviceToken != null && _deviceToken!.isNotEmpty) {
        await SessionStore.savePushToken(_deviceToken!);
        unawaited(syncTokenWithServer());
      }

      fcm.onTokenRefresh.listen((freshToken) async {
        _deviceToken = freshToken;
        await SessionStore.savePushToken(freshToken);
        unawaited(syncTokenWithServer());
      });

      FirebaseMessaging.onMessage.listen((RemoteMessage msg) async {
        final title = msg.notification?.title ?? msg.data['title']?.toString() ?? "MultiCoin Alert";
        final body = msg.notification?.body ?? msg.data['body']?.toString() ?? "";
        try {
          await _localNotifChannel.invokeMethod('showForegroundNotification', {
            'title': title,
            'body': body.isNotEmpty ? body : title,
          });
        } catch (_) {
          if (body.isNotEmpty) {
            HttpGateway.showNotice("$title\n$body", positive: true);
          } else if (title.isNotEmpty) {
            HttpGateway.showNotice(title, positive: true);
          }
        }
        HttpGateway.broadcastStateRefresh();
      });

      FirebaseMessaging.onMessageOpenedApp.listen((_) {
        HttpGateway.broadcastStateRefresh();
      });
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[PushDispatcher] Safe fallback (Firebase not configured): $e');
      }
    }
  }

  /// Returns true only when system notification permission is not yet granted.
  Future<bool> needsPermissionPrompt() async {
    if (needsPermissionOverrideForTest != null) {
      return needsPermissionOverrideForTest!();
    }
    try {
      final fcm = _messaging;
      if (fcm == null) return false;
      final settings = await fcm.getNotificationSettings();
      return settings.authorizationStatus != AuthorizationStatus.authorized &&
          settings.authorizationStatus != AuthorizationStatus.provisional;
    } catch (_) {
      return false;
    }
  }

  /// Launches the native OS notification permission dialog and syncs the FCM token if granted.
  Future<bool> requestSystemPermission() async {
    if (requestPermissionOverrideForTest != null) {
      return requestPermissionOverrideForTest!();
    }
    try {
      final fcm = _messaging;
      if (fcm == null) return false;

      // Avoid triggering a resume App Open ad when returning from the OS permission popup
      AdsCoordinator.shared.pauseAppOpenResume(const Duration(seconds: 20));
      try {
        final settings = await fcm.requestPermission(
          alert: true,
          badge: true,
          sound: true,
        );
        final granted = settings.authorizationStatus == AuthorizationStatus.authorized ||
            settings.authorizationStatus == AuthorizationStatus.provisional;
        if (granted) {
          _deviceToken = await fcm.getToken();
          if (_deviceToken != null && _deviceToken!.isNotEmpty) {
            await SessionStore.savePushToken(_deviceToken!);
            unawaited(syncTokenWithServer());
          }
        }
        return granted;
      } finally {
        AdsCoordinator.shared.pauseAppOpenResume(const Duration(seconds: 2), true);
      }
    } catch (_) {
      return false;
    }
  }

  Future<String?> fetchToken() async {
    if (_deviceToken != null && _deviceToken!.isNotEmpty) return _deviceToken;
    try {
      final future = _messaging?.getToken();
      if (future != null) {
        _deviceToken = await future.timeout(const Duration(seconds: 2));
      }
      if (_deviceToken != null && _deviceToken!.isNotEmpty) {
        await SessionStore.savePushToken(_deviceToken!);
      }
    } catch (_) {}
    return _deviceToken;
  }

  Future<void> syncTokenWithServer() async {
    try {
      final token = await fetchToken();
      if (token == null || token.isEmpty) return;
      final signedIn = await SessionStore.hasActiveSession();
      if (!signedIn) return;

      await HttpGateway.postJson(
        EndpointRegistry.registerPushToken,
        payload: {'fcmToken': token},
        authenticated: true,
        notifyOnError: false,
      );
    } catch (_) {}
  }

  Future<void> revokeToken() async {
    try {
      _deviceToken = null;
      await _messaging?.deleteToken();
    } catch (_) {}
  }
}
