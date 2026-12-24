import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:firebase_analytics/firebase_analytics.dart';

/// Centralized MultiCoin telemetry, funnel analytics, and ROAS attribution tracker.
class TelemetryTracker {
  static final TelemetryTracker _singleton = TelemetryTracker._();
  factory TelemetryTracker() => _singleton;
  TelemetryTracker._();

  static TelemetryTracker get shared => _singleton;

  FirebaseAnalytics? _faClient;
  FirebaseAnalytics? get _client {
    if (_faClient != null) return _faClient;
    try {
      _faClient = FirebaseAnalytics.instance;
      return _faClient;
    } catch (_) {
      return null;
    }
  }

  NavigatorObserver? _routeObserver;
  NavigatorObserver get routeObserver {
    if (_routeObserver != null) return _routeObserver!;
    try {
      final client = _client;
      if (client != null) {
        _routeObserver = FirebaseAnalyticsObserver(analytics: client);
        return _routeObserver!;
      }
    } catch (_) {}
    return _NoOpRouteObserver();
  }

  bool _ready = false;

  @visibleForTesting
  void Function(String name, Map<String, Object> params)? eventObserverForTest;

  Future<void> boot() async {
    if (_ready) return;
    try {
      await _client?.setAnalyticsCollectionEnabled(true);
      _ready = true;
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[TelemetryTracker] Firebase Analytics fallback: $e');
      }
    }
  }

  static String normalizeCurrency(String? raw) {
    if (raw == null || raw.trim().isEmpty) return 'USD';
    final trimmed = raw.trim();
    if (trimmed.contains('₹')) return 'INR';
    if (trimmed.contains('€')) return 'EUR';
    if (trimmed.contains('£')) return 'GBP';
    if (trimmed.contains('¥')) return 'JPY';
    if (trimmed.contains(r'$')) return 'USD';
    final alpha = trimmed.replaceAll(RegExp(r'[^a-zA-Z]'), '').trim().toUpperCase();
    return alpha.length == 3 ? alpha : 'USD';
  }

  static double normalizeAmount(dynamic raw) {
    if (raw == null) return 0.0;
    double parsed = 0.0;
    if (raw is num) {
      parsed = raw.toDouble();
    } else {
      parsed = double.tryParse(raw.toString().replaceAll(RegExp(r'[^0-9.]'), '')) ?? 0.0;
    }
    if (parsed.isNaN || parsed.isInfinite || parsed < 0.0) return 0.0;
    return double.parse(parsed.toStringAsFixed(6));
  }

  static Map<String, Object> cleanParams(Map<String, Object?>? input) {
    if (input == null || input.isEmpty) return {};
    final output = <String, Object>{};
    input.forEach((key, value) {
      if (value != null) {
        final safeKey = key.trim().replaceAll(RegExp(r'[^a-zA-Z0-9_]'), '_');
        if (safeKey.isNotEmpty) {
          if (value is num || value is bool) {
            output[safeKey] = value;
          } else {
            final str = value.toString().trim();
            output[safeKey] = str.length > 100 ? str.substring(0, 100) : str;
          }
        }
      }
    });
    return output;
  }

  Future<void> setUserId(String? uid) async {
    try {
      await _client?.setUserId(id: uid != null && uid.isNotEmpty ? uid : null);
    } catch (_) {}
  }

  Future<void> setUserTrait({required String name, required String? value}) async {
    try {
      final safeName = name.trim().replaceAll(RegExp(r'[^a-zA-Z0-9_]'), '_');
      final safeVal = value != null && value.isNotEmpty
          ? (value.length > 36 ? value.substring(0, 36) : value)
          : null;
      await _client?.setUserProperty(name: safeName, value: safeVal);
    } catch (_) {}
  }

  Future<void> updateAdFreeTrait(bool isAdFree) =>
      setUserTrait(name: 'ad_free', value: isAdFree ? 'true' : 'false');

  Future<void> updateAuthMethodTrait(String method) =>
      setUserTrait(name: 'login_method', value: method);

  Future<void> recordPurchase({
    required double value,
    required String currency,
    String? transactionId,
    String? itemId,
    String? itemName,
    String? itemCategory,
    int quantity = 1,
  }) async {
    final amount = normalizeAmount(value);
    final iso = normalizeCurrency(currency);
    final txId = transactionId != null && transactionId.isNotEmpty
        ? transactionId
        : 'mc_tx_${DateTime.now().millisecondsSinceEpoch}';
    final sku = itemId ?? 'iap_item';
    final label = itemName ?? sku;
    final category = itemCategory ?? 'in_app_purchase';

    final purchaseParams = cleanParams({
      'value': amount,
      'currency': iso,
      'transaction_id': txId,
      'item_id': sku,
      'item_name': label,
      'item_category': category,
      'quantity': quantity,
    });
    eventObserverForTest?.call('purchase', purchaseParams);
    try {
      await _client?.logPurchase(
        currency: iso,
        value: amount,
        transactionId: txId,
        items: [
          AnalyticsEventItem(
            itemId: sku,
            itemName: label,
            itemCategory: category,
            price: amount,
            quantity: quantity,
          ),
        ],
      );
      await trackEvent('in_app_purchase_success', purchaseParams);
      unawaited(setUserTrait(name: 'payer_status', value: amount >= 20.0 ? 'whale' : 'minnow'));
    } catch (_) {}
  }

  Future<void> recordSubscription({
    required double value,
    required String currency,
    String? transactionId,
    required String subscriptionId,
    required String planName,
    String billingPeriod = 'monthly',
  }) async {
    final amount = normalizeAmount(value);
    final iso = normalizeCurrency(currency);
    final txId = transactionId ?? 'mc_sub_${DateTime.now().millisecondsSinceEpoch}';

    await recordPurchase(
      value: amount,
      currency: iso,
      transactionId: txId,
      itemId: subscriptionId,
      itemName: planName,
      itemCategory: 'subscription',
    );
    await trackEvent('subscribe', {
      'value': amount,
      'currency': iso,
      'transaction_id': txId,
      'subscription_id': subscriptionId,
      'plan_name': planName,
      'billing_period': billingPeriod,
    });
    unawaited(setUserTrait(name: 'membership_tier', value: 'vip'));
  }

  Future<void> recordBeginCheckout({
    required double value,
    required String currency,
    required String itemId,
    String? itemName,
    String? itemCategory,
  }) async {
    final amount = normalizeAmount(value);
    final iso = normalizeCurrency(currency);
    final label = itemName ?? itemId;
    final checkoutParams = cleanParams({
      'value': amount,
      'currency': iso,
      'item_id': itemId,
      'item_name': label,
      'item_category': itemCategory ?? 'in_app_purchase',
    });
    eventObserverForTest?.call('begin_checkout', checkoutParams);
    try {
      await _client?.logBeginCheckout(
        value: amount,
        currency: iso,
        items: [
          AnalyticsEventItem(
            itemId: itemId,
            itemName: label,
            itemCategory: itemCategory ?? 'in_app_purchase',
            price: amount,
            quantity: 1,
          ),
        ],
      );
      await trackEvent('checkout_initiated', checkoutParams);
    } catch (_) {}
  }

  Future<void> recordPaywallSeen({
    required String paywallType,
    String source = 'unknown',
    double? price,
    String? currency,
  }) async {
    await trackEvent('paywall_viewed', {
      'paywall_type': paywallType,
      'source': source,
      if (price != null) 'price': normalizeAmount(price),
      if (currency != null) 'currency': normalizeCurrency(currency),
    });
  }

  static String _shortFormatSlug(String adFormat) {
    switch (adFormat.trim().toLowerCase()) {
      case 'app_open':
        return 'app_open';
      case 'banner':
      case 'adaptive_banner':
        return 'banner';
      case 'native':
      case 'native_ad':
        return 'native';
      case 'interstitial':
        return 'inter';
      case 'rewarded_interstitial':
        return 'rew_inter';
      case 'rewarded':
        return 'rew';
      default:
        return adFormat
            .trim()
            .toLowerCase()
            .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
            .replaceAll(RegExp(r'^_+|_+$'), '');
    }
  }

  /// Firebase-safe (<= 40 chars) format-level revenue event name.
  static String formatRevenueEventName(String adFormat) {
    switch (adFormat.trim().toLowerCase()) {
      case 'app_open':
        return 'ad_rev_app_open';
      case 'banner':
      case 'adaptive_banner':
        return 'ad_rev_banner';
      case 'native':
      case 'native_ad':
        return 'ad_rev_native';
      case 'interstitial':
        return 'ad_rev_interstitial';
      case 'rewarded_interstitial':
        return 'ad_rev_rewarded_inter';
      case 'rewarded':
        return 'ad_rev_rewarded';
      default:
        final slug = _shortFormatSlug(adFormat);
        final raw = slug.isEmpty ? 'ad_rev_other' : 'ad_rev_$slug';
        return raw.length > 40 ? raw.substring(0, 40) : raw;
    }
  }

  /// Firebase-safe (<= 40 chars) specific per-ad / per-placement revenue event name.
  static String placementRevenueEventName({
    required String adFormat,
    required String placement,
  }) {
    final fmt = _shortFormatSlug(adFormat);
    var p = placement
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');

    if (p.isEmpty || p == 'default') {
      return formatRevenueEventName(adFormat);
    }

    // Normalize verbose placement prefixes into crisp, readable event suffixes
    if (fmt == 'app_open') {
      p = p.replaceFirst(RegExp(r'^app_open_'), '');
      p = p.replaceFirst(RegExp(r'^app_'), '');
    } else if (fmt == 'inter' || fmt == 'rew_inter') {
      if (p == 'interstitial_click') p = 'click';
    }
    p = p.replaceFirst('start_mining_', 'start_');
    p = p.replaceFirst('boost_2x_', 'boost_');

    final candidate = fmt.isEmpty ? 'ad_rev_$p' : 'ad_rev_${fmt}_$p';
    return candidate.length > 40 ? candidate.substring(0, 40) : candidate;
  }

  Future<void> recordAdRevenue({
    required double value,
    required String currency,
    required String adFormat,
    required String adUnitId,
    String placement = 'default',
    String precision = 'ESTIMATED',
    String? adSource,
  }) async {
    final amount = normalizeAmount(value);
    final iso = normalizeCurrency(currency);
    final safeFormat = adFormat.trim().toLowerCase();
    final safePlacement = placement.trim().isEmpty ? 'default' : placement.trim();
    final safeSource =
        (adSource != null && adSource.trim().isNotEmpty) ? adSource.trim() : 'AdMob';

    // 1) Standard Google Ads / GA4 tROAS event (logged ONCE per paid impression — never duplicated)
    final troasParams = cleanParams({
      'value': amount,
      'currency': iso,
      'ad_platform': 'AdMob',
      'ad_source': safeSource,
      'ad_format': safeFormat,
      'ad_unit_name': adUnitId,
      'placement': safePlacement,
      'precision': precision,
    });
    eventObserverForTest?.call('ad_impression', troasParams);
    try {
      await _client?.logEvent(name: 'ad_impression', parameters: troasParams);
    } catch (_) {}

    final detailParams = <String, Object?>{
      'value': amount,
      'currency': iso,
      'ad_platform': 'AdMob',
      'ad_source': safeSource,
      'ad_format': safeFormat,
      'ad_unit_id': adUnitId,
      'placement': safePlacement,
      'precision': precision,
    };

    // 2) Aggregate custom revenue event
    await trackEvent('ad_revenue_earned', detailParams);

    // 3) Per-format revenue event (e.g. ad_rev_banner, ad_rev_native, ad_rev_rewarded, ad_rev_app_open)
    final formatEvent = formatRevenueEventName(safeFormat);
    await trackEvent(formatEvent, detailParams);

    // 4) Specific per-ad / per-placement revenue event
    //    (e.g. ad_rev_banner_mining, ad_rev_rew_start_btc, ad_rev_rew_inter_boost_usdt, ad_rev_app_open_splash)
    final placementEvent = placementRevenueEventName(
      adFormat: safeFormat,
      placement: safePlacement,
    );
    if (placementEvent != formatEvent) {
      await trackEvent(placementEvent, detailParams);
    }
  }

  Future<void> recordAdImpression({required String adFormat, String placement = 'default'}) =>
      trackEvent('ad_impression_shown', {'ad_type': adFormat, 'placement': placement});

  Future<void> recordRewardCompleted({
    required String rewardType,
    num amount = 1,
    String placement = 'default',
  }) =>
      trackEvent('rewarded_ad_completed', {
        'reward_type': rewardType,
        'amount': amount,
        'placement': placement,
      });

  Future<void> recordScreen(String routeName) async {
    try {
      await _client?.logScreenView(screenName: routeName, screenClass: routeName);
      await trackEvent('screen_opened', {'screen_name': routeName});
    } catch (_) {}
  }

  Future<void> recordSignIn({String method = 'email', String? userId}) async {
    if (userId != null && userId.isNotEmpty) await setUserId(userId);
    await updateAuthMethodTrait(method);
    await trackEvent('user_signed_in', {'method': method});
  }

  Future<void> recordSignUp({String method = 'email', String? userId}) async {
    if (userId != null && userId.isNotEmpty) await setUserId(userId);
    await updateAuthMethodTrait(method);
    await trackEvent('account_created', {'method': method});
  }

  Future<void> recordSignOut() async {
    await trackEvent('user_logged_out');
    await setUserId(null);
  }

  Future<void> recordAccountDeletion(String reason) async {
    await trackEvent('account_deleted', {'reason': reason});
    await setUserId(null);
  }

  Future<void> recordIntroStarted() => trackEvent('onboarding_started');
  Future<void> recordIntroSlide(int idx, String title) =>
      trackEvent('onboarding_step', {'step_index': idx, 'title': title});
  Future<void> recordIntroSkipped(int idx) =>
      trackEvent('onboarding_skipped', {'step_index': idx});
  Future<void> recordIntroDone() => trackEvent('onboarding_completed');

  Future<void> recordCycleStart({required String asset, required double speed}) =>
      trackEvent('mining_cycle_started', {'coin': asset, 'hash_rate': speed, 'duration_hours': 12});

  Future<void> recordTurboBoost({required String asset, double factor = 2.0}) =>
      trackEvent('boost_activated', {'coin': asset, 'multiplier': factor});

  Future<void> recordAssetSwitch(String asset) async {
    await setUserTrait(name: 'selected_coin', value: asset);
    await trackEvent('coin_switched', {'selected_coin': asset});
  }

  Future<void> recordRigFilterChanged(String filter) =>
      trackEvent('rig_filter_changed', {'filter': filter});

  Future<void> recordWalletCoinSwitched(String asset) =>
      trackEvent('wallet_coin_switched', {'coin': asset});

  Future<void> recordPolicyViewed(String policyType) =>
      trackEvent('policy_viewed', {'policy_type': policyType});

  Future<void> recordAdConsentOpened() => trackEvent('ad_consent_opened');

  Future<void> recordRigViewed({
    required String rigId,
    required String rigName,
    String? asset,
    double? speed,
  }) =>
      trackEvent('machine_detail_viewed', {
        'machine_id': rigId,
        'machine_name': rigName,
        'coin_symbol': ?asset,
        'hash_rate': ?speed,
      });

  Future<void> recordRigActivated({
    required String rigId,
    required String rigName,
    required String tierType,
    required double price,
    String? asset,
    int? days,
    String currency = 'USD',
  }) =>
      trackEvent('machine_rented', {
        'machine_id': rigId,
        'machine_name': rigName,
        'plan_type': tierType,
        'price': normalizeAmount(price),
        'currency': normalizeCurrency(currency),
        'coin_symbol': ?asset,
        'contract_days': ?days,
      });

  Future<void> recordAssetUnlocked({
    required String asset,
    required double price,
    String currency = 'USD',
  }) =>
      trackEvent('coin_unlocked', {
        'coin_symbol': asset,
        'price': normalizeAmount(price),
        'currency': normalizeCurrency(currency),
      });

  Future<void> recordWithdrawalOpened({required String asset, required double balance}) =>
      trackEvent('withdraw_modal_opened', {'coin': asset, 'balance': normalizeAmount(balance)});

  Future<void> recordWithdrawalSubmitted({
    required String asset,
    required double amount,
    required String address,
    String? network,
  }) =>
      trackEvent('withdrawal_requested', {
        'coin': asset,
        'amount': normalizeAmount(amount),
        'network': network ?? 'default',
        'address_preview': address.length > 8 ? address.substring(0, 8) : address,
      });

  Future<void> recordPurchaseAttempt({required String sku, required String price}) =>
      trackEvent('iap_purchase_attempt', {'product_id': sku, 'price': price});

  Future<void> recordPurchaseSuccess({
    required String sku,
    required String price,
    required String currency,
  }) =>
      trackEvent('iap_purchase_success', {
        'product_id': sku,
        'price': price,
        'currency': normalizeCurrency(currency),
      });

  Future<void> recordPurchaseFailure({required String sku, required String reason}) =>
      trackEvent('iap_purchase_failed', {'product_id': sku, 'error': reason});

  Future<void> recordRestoreOutcome(bool adFree) async {
    await trackEvent('iap_purchase_restored', {'is_ad_free': adFree.toString()});
    if (adFree) {
      unawaited(updateAdFreeTrait(true));
      unawaited(setUserTrait(name: 'vip_status', value: 'vip'));
    }
  }

  Future<void> recordBoostReviewAction({
    required String action,
    required String asset,
    int? rating,
  }) =>
      trackEvent('boost_review_prompt', {
        'action': action,
        'asset': asset.toUpperCase(),
        'rating': ?rating,
      });

  Future<void> trackEvent(String name, [Map<String, Object?>? params]) async {
    final sanitized = cleanParams(params);
    eventObserverForTest?.call(name, sanitized);
    try {
      await _client?.logEvent(
        name: name,
        parameters: sanitized.isNotEmpty ? sanitized : null,
      );
    } catch (_) {}
  }
}

class _NoOpRouteObserver extends NavigatorObserver {}
