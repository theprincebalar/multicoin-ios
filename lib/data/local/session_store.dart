import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../engine/billing_controller.dart';
import '../../engine/telemetry_tracker.dart';
import '../../engine/push_dispatcher.dart';
import '../remote/http_gateway.dart';
import '../remote/endpoint_registry.dart';

class SessionStore {
  SessionStore._();

  static const String _kAuthToken = "mc_auth_token";
  static const String _kAccountId = "mc_account_id";
  static const String _kHandle = "mc_handle";
  static const String _kEmail = "mc_email";
  static const String _kDeviceId = "mc_device_id";
  static const String _kPushToken = "mc_push_token";
  static const String _kUnlockedAssets = "mc_unlocked_assets";
  static const String _kAdFreeFlag = "mc_ad_free_pass";
  static const String _kIntroFinished = "mc_intro_finished";
  static const String _kHasLaunchedBefore = "mc_has_launched_before";
  static const String _kStorePriceMap = "mc_store_price_map";
  static const String _kCurrencyCode = "mc_currency_code";
  static const String _kCurrencySymbol = "mc_currency_symbol";
  static const String _kBoostReviewDone = "mc_boost_review_done";
  static const String _kBoostReviewStars = "mc_boost_review_stars";
  static const String _kBoostReviewDisabled = "mc_boost_review_disabled";
  static const String _kNotifPrompted = "mc_notif_permission_prompted";
  static const String _kNotifStartReprompted = "mc_notif_start_reprompted";
  static const String _kAchievements = "mc_unlocked_achievements";
  static const String _kGuestExploreMode = "mc_guest_explore_mode";
  static const String _kSelectedCloudNode = "mc_selected_cloud_node";

  static final ValueNotifier<bool> adFreeState = ValueNotifier<bool>(false);
  static final ValueNotifier<bool> guestModeState = ValueNotifier<bool>(false);
  static final ValueNotifier<String> selectedCloudNodeNotifier =
      ValueNotifier<String>('iceland_hydro');
  static final ValueNotifier<Set<String>> achievementsNotifier =
      ValueNotifier<Set<String>>(<String>{});

  static Future<void> persistSession({
    required String token,
    required String accountId,
    required String handle,
    required String email,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final previousId = prefs.getString(_kAccountId);
    if (previousId != accountId) {
      await prefs.remove(_kUnlockedAssets);
      await prefs.remove(_kAdFreeFlag);
      await prefs.remove(_kBoostReviewDisabled);
      adFreeState.value = false;
      if (previousId != null && previousId.isNotEmpty) {
        await prefs.remove("mc_unlocked_assets_$previousId");
        await prefs.remove("mc_ad_free_pass_$previousId");
        await prefs.remove("mc_boost_review_disabled_$previousId");
      }
    }
    await prefs.setString(_kAuthToken, token);
    await prefs.setString(_kAccountId, accountId);
    await prefs.setString(_kHandle, handle);
    await prefs.setString(_kEmail, email);
    await prefs.setBool(_kGuestExploreMode, false);
    guestModeState.value = false;
    unawaited(TelemetryTracker.shared.setUserId(accountId));
    unawaited(BillingController.shared.bindAccount(accountId));
    unawaited(PushDispatcher.shared.syncTokenWithServer());
  }

  static Future<String?> readAuthToken() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_kAuthToken);
  }

  static Future<String?> readAccountId() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_kAccountId);
  }

  static Future<String> readHandle() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_kHandle) ?? "Miner";
  }

  static Future<String> readEmail() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_kEmail) ?? "";
  }

  static Future<String> readDeviceId() async {
    final prefs = await SharedPreferences.getInstance();
    String? id = prefs.getString(_kDeviceId);
    if (id == null || id.isEmpty) {
      final suffix = math.Random().nextInt(900000) + 100000;
      id = "mc_dev_${DateTime.now().millisecondsSinceEpoch}_$suffix";
      await prefs.setString(_kDeviceId, id);
    }
    return id;
  }

  static Future<void> savePushToken(String token) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kPushToken, token);
  }

  static Future<String?> readPushToken() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_kPushToken);
  }

  static Future<bool> hasActiveSession() async {
    final token = await readAuthToken();
    return token != null && token.isNotEmpty;
  }

  static Future<String> _scopedAssetsKey() async {
    final uid = await readAccountId();
    if (uid != null && uid.isNotEmpty) {
      return "mc_unlocked_assets_$uid";
    }
    return _kUnlockedAssets;
  }

  static Future<Set<String>> readUnlockedAssets() async {
    final prefs = await SharedPreferences.getInstance();
    final key = await _scopedAssetsKey();
    final items = prefs.getStringList(key) ?? const [];
    return {'BTC', 'USDT', 'ETH', ...items.map((e) => e.toUpperCase())};
  }

  static Future<void> addUnlockedAsset(String ticker) async {
    final prefs = await SharedPreferences.getInstance();
    final key = await _scopedAssetsKey();
    final list = prefs.getStringList(key) ?? <String>[];
    final code = ticker.toUpperCase();
    if (!list.contains(code)) {
      list.add(code);
      await prefs.setStringList(key, list);
    }
  }

  static Future<void> removeUnlockedAsset(String ticker) async {
    final prefs = await SharedPreferences.getInstance();
    final key = await _scopedAssetsKey();
    final list = prefs.getStringList(key) ?? <String>[];
    final code = ticker.toUpperCase();
    if (list.contains(code)) {
      list.remove(code);
      await prefs.setStringList(key, list);
    }
  }

  static Future<void> refreshAdFreeNotifier() async {
    adFreeState.value = await readAdFreeStatus();
  }

  static Future<bool> readAdFreeStatus() async {
    final prefs = await SharedPreferences.getInstance();
    final uid = await readAccountId();
    bool flag = false;
    if (uid != null && uid.isNotEmpty) {
      flag = prefs.getBool("mc_ad_free_pass_$uid") ?? prefs.getBool(_kAdFreeFlag) ?? false;
    } else {
      flag = prefs.getBool(_kAdFreeFlag) ?? false;
    }
    if (adFreeState.value != flag) {
      adFreeState.value = flag;
    }
    return flag;
  }

  static Future<void> writeAdFreeStatus(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    final uid = await readAccountId();
    if (uid != null && uid.isNotEmpty) {
      await prefs.setBool("mc_ad_free_pass_$uid", enabled);
    }
    await prefs.setBool(_kAdFreeFlag, enabled);
    adFreeState.value = enabled;
  }

  static Future<void> wipeSession({bool callSignOutApi = true}) async {
    if (callSignOutApi) {
      try {
        final existingToken = await readAuthToken();
        if (existingToken != null && existingToken.isNotEmpty) {
          await HttpGateway.postJson(
            EndpointRegistry.signOut,
            authenticated: true,
            notifyOnError: false,
          );
        }
      } catch (_) {}
    }

    try {
      await PushDispatcher.shared.revokeToken();
    } catch (_) {}

    final prefs = await SharedPreferences.getInstance();
    final uid = prefs.getString(_kAccountId);
    final assetsKey = await _scopedAssetsKey();
    await prefs.remove(assetsKey);
    await prefs.remove(_kUnlockedAssets);
    if (uid != null && uid.isNotEmpty) {
      await prefs.remove("mc_ad_free_pass_$uid");
      await prefs.remove("mc_boost_review_disabled_$uid");
    }
    await prefs.remove(_kAdFreeFlag);
    await prefs.remove(_kBoostReviewDisabled);
    adFreeState.value = false;
    await prefs.remove(_kAuthToken);
    await prefs.remove(_kAccountId);
    await prefs.remove(_kHandle);
    await prefs.remove(_kEmail);
    await prefs.remove(_kPushToken);
    HttpGateway.resetMemoryCache();
    unawaited(TelemetryTracker.shared.setUserId(null));
    unawaited(BillingController.shared.unbindAccount());
  }

  static Future<bool> hasCompletedIntro() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_kIntroFinished) ?? false;
  }

  static Future<void> markIntroCompleted(bool completed) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kIntroFinished, completed);
  }

  static Future<bool> hasLaunchedBefore() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_kHasLaunchedBefore) ?? false;
  }

  static Future<void> markAppLaunched() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kHasLaunchedBefore, true);
  }

  static Future<Map<String, String>> readCachedPrices() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_kStorePriceMap);
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = json.decode(raw);
      if (decoded is Map) {
        return decoded.map((k, v) => MapEntry(k.toString(), v.toString()));
      }
    } catch (_) {}
    return {};
  }

  static Future<void> mergeCachedPrices(Map<String, String> prices) async {
    if (prices.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    final existing = await readCachedPrices();
    existing.addAll(prices);
    await prefs.setString(_kStorePriceMap, json.encode(existing));
  }

  static Future<void> saveCurrencyMeta(String code, String symbol) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kCurrencyCode, code);
    await prefs.setString(_kCurrencySymbol, symbol);
  }

  static Future<bool> hasCompletedBoostReview() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_kBoostReviewDone) == true) return true;
    final uid = await readAccountId();
    if (uid != null && uid.isNotEmpty && prefs.getBool("mc_boost_review_done_$uid") == true) {
      return true;
    }
    return false;
  }

  static Future<void> markBoostReviewCompleted({int? stars}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kBoostReviewDone, true);
    if (stars != null) {
      await prefs.setInt(_kBoostReviewStars, stars);
    }
    final uid = await readAccountId();
    if (uid != null && uid.isNotEmpty) {
      await prefs.setBool("mc_boost_review_done_$uid", true);
    }
  }

  static Future<bool> readBoostReviewDisabled() async {
    final prefs = await SharedPreferences.getInstance();
    final uid = await readAccountId();
    if (uid != null && uid.isNotEmpty) {
      return prefs.getBool("mc_boost_review_disabled_$uid") ??
          prefs.getBool(_kBoostReviewDisabled) ??
          false;
    }
    return prefs.getBool(_kBoostReviewDisabled) ?? false;
  }

  static Future<void> writeBoostReviewDisabled(bool disabled) async {
    final prefs = await SharedPreferences.getInstance();
    final uid = await readAccountId();
    if (uid != null && uid.isNotEmpty) {
      await prefs.setBool("mc_boost_review_disabled_$uid", disabled);
    }
    await prefs.setBool(_kBoostReviewDisabled, disabled);
  }

  static Future<Map<String, String>> readCurrencyMeta() async {
    final prefs = await SharedPreferences.getInstance();
    return {
      'code': prefs.getString(_kCurrencyCode) ?? '',
      'symbol': prefs.getString(_kCurrencySymbol) ?? '',
    };
  }

  static Future<bool> hasPromptedNotificationPermission() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_kNotifPrompted) ?? false;
  }

  static Future<void> markNotificationPrompted() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kNotifPrompted, true);
  }

  static Future<bool> hasStartMiningNotifReprompted() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_kNotifStartReprompted) ?? false;
  }

  static Future<void> markStartMiningNotifReprompted() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kNotifStartReprompted, true);
  }

  static Future<bool> readGuestMode() async {
    // Guest mode is strictly session-only; cold launches always open Login when not signed in.
    return guestModeState.value;
  }

  static Future<void> setGuestMode(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kGuestExploreMode);
    guestModeState.value = enabled;
  }

  static Future<Set<String>> readUnlockedAchievements() async {
    final prefs = await SharedPreferences.getInstance();
    final list = prefs.getStringList(_kAchievements) ?? const <String>[];
    final next = list.toSet();
    achievementsNotifier.value = next;
    return next;
  }

  static Future<void> markAchievementUnlocked(String id) async {
    if (id.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    final current = (prefs.getStringList(_kAchievements) ?? const <String>[]).toSet();
    if (current.add(id)) {
      await prefs.setStringList(_kAchievements, current.toList());
      achievementsNotifier.value = Set<String>.from(current);
    }
  }

  static Future<String> readSelectedCloudNodeId() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_kSelectedCloudNode) ?? 'iceland_hydro';
    selectedCloudNodeNotifier.value = saved;
    return saved;
  }

  static Future<void> saveSelectedCloudNodeId(String nodeId) async {
    if (nodeId.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kSelectedCloudNode, nodeId);
    selectedCloudNodeNotifier.value = nodeId;
  }
}
