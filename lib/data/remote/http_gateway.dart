import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:fluttertoast/fluttertoast.dart';
import '../../config/feedback_copy.dart';
import '../../config/palette_tokens.dart';
import '../local/session_store.dart';

class HttpGateway {
  HttpGateway._();

  static final Map<String, Map<String, dynamic>> _memoryCache = {};
  static final Map<String, Future<Map<String, dynamic>?>> _activeRequests = {};
  static int _cacheEpoch = 0;

  @visibleForTesting
  static Future<Map<String, dynamic>?> Function(String endpoint, Map<String, dynamic>? payload)?
      postOverrideForTest;

  /// Reactive set of unlocked cryptocurrency tickers across MiningHubPage & RigStorePage.
  static final Set<String> unlockedAssets = {'BTC', 'USDT', 'ETH'};
  static final ValueNotifier<int> assetUnlockSignal = ValueNotifier<int>(0);

  /// Global state bus that refreshes mounted tabs after purchases, unlocks, or cycle mutations.
  static final ValueNotifier<int> dataSyncSignal = ValueNotifier<int>(0);

  /// Fires when an authenticated endpoint returns 401 or ResponseCode 9.
  static final ValueNotifier<int> sessionExpiredSignal = ValueNotifier<int>(0);
  static bool _isHandlingExpiry = false;

  static bool isAssetUnlocked(String ticker) {
    final code = ticker.toUpperCase();
    if (code == 'BTC' || code == 'USDT' || code == 'ETH') return true;
    return unlockedAssets.contains(code);
  }

  static Future<void> restoreUnlockedAssets() async {
    final persisted = await SessionStore.readUnlockedAssets();
    final int previousCount = unlockedAssets.length;
    unlockedAssets.addAll(persisted);
    if (unlockedAssets.length != previousCount) {
      assetUnlockSignal.value++;
    }
  }

  static void broadcastStateRefresh() {
    evictCacheMatching([
      '/api/home',
      '/api/mining/cycles',
      '/api/list-miners',
      '/api/mining-farm/plans',
      '/api/get-my-mining-ring',
      '/api/get-mining-history',
      '/api/streak/gifts',
      '/api/get-profile',
    ]);
    assetUnlockSignal.value++;
    dataSyncSignal.value++;
  }

  static Future<void> unlockAssetLocally(String ticker) async {
    final code = ticker.toUpperCase();
    unlockedAssets.add(code);
    await SessionStore.addUnlockedAsset(code);
    broadcastStateRefresh();
  }

  static Future<void> lockAssetLocally(String ticker) async {
    final code = ticker.toUpperCase();
    if (code == 'BTC' || code == 'USDT' || code == 'ETH') return;
    unlockedAssets.remove(code);
    await SessionStore.removeUnlockedAsset(code);
    broadcastStateRefresh();
  }

  static const List<String> _cacheableRoutes = [
    '/api/home',
    '/api/mining/cycles',
    '/api/list-miners',
    '/api/mining-farm/plans',
    '/api/get-my-mining-ring',
    '/api/leader-board',
    '/api/get-mining-history',
    '/api/streak/gifts',
    '/api/get-profile',
  ];

  static const List<String> _mutatingRoutes = [
    '/api/mining/start',
    '/api/boost/apply',
    '/api/mining/purchase-plan',
    '/api/mining/unlock-coin',
    '/api/wallet/withdraw',
    '/api/streak/open-gift',
    '/api/update-profile',
  ];

  static bool _canCache(String endpoint) => _cacheableRoutes.any((p) => endpoint.endsWith(p));
  static bool _isWritePath(String endpoint) => _mutatingRoutes.any((p) => endpoint.endsWith(p));

  static String _buildCacheKey(String endpoint, Map<String, dynamic>? payload) {
    if (payload == null || payload.isEmpty) return endpoint;
    final orderedKeys = payload.keys.toList()..sort();
    final canonical = {for (final k in orderedKeys) k: payload[k]};
    return '$endpoint::${jsonEncode(canonical)}';
  }

  static Map<String, dynamic> _deepCopy(Map<String, dynamic> source) {
    return jsonDecode(jsonEncode(source)) as Map<String, dynamic>;
  }

  static void resetMemoryCache() {
    _cacheEpoch++;
    _memoryCache.clear();
    _activeRequests.clear();
    unlockedAssets
      ..clear()
      ..addAll({'BTC', 'USDT', 'ETH'});
    assetUnlockSignal.value++;
  }

  static void evictCacheMatching(List<String> fragments) {
    _memoryCache.removeWhere(
      (key, _) => fragments.any((frag) => key.contains(frag)),
    );
  }

  static Future<Map<String, String>> _composeHeaders({bool authenticated = true}) async {
    final installId = await SessionStore.readDeviceId();
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json',
      'versioncode': '2',
      'devicetype': Platform.isIOS ? 'ios' : 'android',
      'deviceid': installId,
    };
    if (authenticated) {
      final jwt = await SessionStore.readAuthToken();
      if (jwt != null && jwt.isNotEmpty) {
        headers['Authorization'] = 'Bearer $jwt';
      }
    }
    return headers;
  }

  static Future<Map<String, dynamic>?> postJson(
    String endpoint, {
    Map<String, dynamic>? payload,
    bool authenticated = true,
    bool notifyOnError = true,
    bool bypassCache = false,
  }) async {
    if (postOverrideForTest != null) {
      return postOverrideForTest!(endpoint, payload);
    }
    final bool cacheable = _canCache(endpoint);
    final String cacheKey = _buildCacheKey(endpoint, payload);
    final int requestEpoch = _cacheEpoch;

    if (cacheable && !bypassCache) {
      final cached = _memoryCache[cacheKey];
      if (cached != null) return _deepCopy(cached);

      final pending = _activeRequests[cacheKey];
      if (pending != null) {
        final result = await pending;
        return result != null ? _deepCopy(result) : null;
      }
    }

    final future = _dispatchPost(
      endpoint,
      payload: payload,
      authenticated: authenticated,
      notifyOnError: notifyOnError,
      cacheable: cacheable,
      cacheKey: cacheKey,
      requestEpoch: requestEpoch,
    );

    if (cacheable) _activeRequests[cacheKey] = future;

    try {
      return await future;
    } finally {
      if (cacheable && identical(_activeRequests[cacheKey], future)) {
        _activeRequests.remove(cacheKey);
      }
    }
  }

  static Future<Map<String, dynamic>?> _dispatchPost(
    String endpoint, {
    Map<String, dynamic>? payload,
    required bool authenticated,
    required bool notifyOnError,
    required bool cacheable,
    required String cacheKey,
    required int requestEpoch,
  }) async {
    try {
      final headers = await _composeHeaders(authenticated: authenticated);
      final isVerificationCall = endpoint.contains('/purchase-plan') ||
          endpoint.contains('/unlock-coin') ||
          endpoint.contains('/verify-adfree');
      final response = await http
          .post(
            Uri.parse(endpoint),
            headers: headers,
            body: jsonEncode(payload ?? const <String, dynamic>{}),
          )
          .timeout(Duration(seconds: isVerificationCall ? 18 : 6));

      if (response.statusCode == 200 || response.statusCode == 201) {
        final decoded = jsonDecode(response.body);
        Map<String, dynamic> envelope;
        if (decoded is Map<String, dynamic>) {
          if (authenticated && decoded['ResponseCode'] == 9) {
            await _expireSession(notifyOnError: notifyOnError);
            return null;
          }
          if (decoded['ResponseCode'] == 26) {
            if (notifyOnError) {
              final msg = decoded['ResponseMsg'] ?? decoded['message'] ?? 'Please update MultiCoin to the latest version.';
              showNotice(msg.toString());
            }
            return null;
          }
          if (decoded['ResponseCode'] == 0 && notifyOnError) {
            final msg = decoded['ResponseMsg'] ?? decoded['message'];
            if (msg != null && msg.toString().isNotEmpty) {
              showNotice(msg.toString());
            }
          }
          envelope = decoded;
        } else {
          envelope = {'data': decoded};
        }

        final bool isSilentSync =
            payload != null && (payload['isSync'] == true || payload['isSync'] == 'true');
        final bool isSuccessCode = envelope['ResponseCode'] == null || envelope['ResponseCode'] == 1;
        if (cacheable && isSuccessCode && requestEpoch == _cacheEpoch) {
          _memoryCache[cacheKey] = _deepCopy(envelope);
        } else if (!isSilentSync && _isWritePath(endpoint) && isSuccessCode && requestEpoch == _cacheEpoch) {
          broadcastStateRefresh();
        }
        return envelope;
      } else if (authenticated && response.statusCode == 401) {
        await _expireSession(notifyOnError: notifyOnError);
        return null;
      } else {
        final err = _parseErrorBody(response.body);
        if (notifyOnError) showNotice(err);
        return null;
      }
    } catch (_) {
      if (notifyOnError) showNotice(FeedbackCopy.connectionFailed);
      return null;
    }
  }

  static Future<Map<String, dynamic>?> getJson(
    String endpoint, {
    bool authenticated = true,
    bool notifyOnError = true,
  }) async {
    try {
      final headers = await _composeHeaders(authenticated: authenticated);
      final response = await http
          .get(Uri.parse(endpoint), headers: headers)
          .timeout(const Duration(seconds: 6));

      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic>) {
          if (authenticated && decoded['ResponseCode'] == 9) {
            await _expireSession(notifyOnError: notifyOnError);
            return null;
          }
          if (decoded['ResponseCode'] == 26) {
            if (notifyOnError) {
              final msg = decoded['ResponseMsg'] ?? decoded['message'] ?? 'Please update MultiCoin to the latest version.';
              showNotice(msg.toString());
            }
            return null;
          }
          if (decoded['ResponseCode'] == 0 && notifyOnError) {
            final msg = decoded['ResponseMsg'] ?? decoded['message'];
            if (msg != null && msg.toString().isNotEmpty) {
              showNotice(msg.toString());
            }
          }
          return decoded;
        }
        return {'data': decoded};
      } else if (authenticated && response.statusCode == 401) {
        await _expireSession(notifyOnError: notifyOnError);
        return null;
      } else {
        final err = _parseErrorBody(response.body);
        if (notifyOnError) showNotice(err);
        return null;
      }
    } catch (_) {
      if (notifyOnError) showNotice(FeedbackCopy.connectionFailed);
      return null;
    }
  }

  static Future<void> _expireSession({bool notifyOnError = true}) async {
    if (_isHandlingExpiry) return;
    _isHandlingExpiry = true;
    try {
      final token = await SessionStore.readAuthToken();
      if (token == null || token.isEmpty) return;
      await SessionStore.wipeSession(callSignOutApi: false);
      if (notifyOnError) {
        showNotice(FeedbackCopy.sessionTimedOut);
      }
      sessionExpiredSignal.value++;
    } finally {
      _isHandlingExpiry = false;
    }
  }

  static String _parseErrorBody(String rawBody) {
    try {
      final decoded = jsonDecode(rawBody);
      if (decoded is Map && decoded.containsKey('ResponseMsg')) {
        return decoded['ResponseMsg'].toString();
      }
      if (decoded is Map && decoded.containsKey('message')) {
        return decoded['message'].toString();
      }
    } catch (_) {}
    return FeedbackCopy.connectionFailed;
  }

  static void showNotice(String message, {bool positive = false}) {
    try {
      Fluttertoast.showToast(
        msg: message,
        toastLength: Toast.LENGTH_SHORT,
        gravity: ToastGravity.BOTTOM,
        backgroundColor: positive ? PaletteTokens.mintJade : PaletteTokens.heroDark,
        textColor: Colors.white,
        fontSize: 13.0,
      );
    } catch (_) {}
  }
}
