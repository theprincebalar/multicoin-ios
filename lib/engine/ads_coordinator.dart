import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:app_tracking_transparency/app_tracking_transparency.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fluttertoast/fluttertoast.dart';
import '../config/palette_tokens.dart';
import '../data/remote/endpoint_registry.dart';
import '../data/local/session_store.dart';
import 'telemetry_tracker.dart';

enum RewardedAdAttemptOutcome {
  earned,
  dismissedEarly,
  failed,
}

typedef AdAttemptOverride = Future<RewardedAdAttemptOutcome> Function(
  String unitId,
  String slot,
);

class AdsCoordinator with WidgetsBindingObserver {
  static final AdsCoordinator shared = AdsCoordinator._();
  factory AdsCoordinator() => shared;
  AdsCoordinator._();

  static const String _cachePrefsKey = 'cached_ad_config_mc_v1';
  static const bool _previewIosConfig = bool.fromEnvironment('PREVIEW_IOS_CONFIG', defaultValue: false);
  static bool get _useIosDefaults => Platform.isIOS || _previewIosConfig;
  static final ValueNotifier<bool> plansInStockNotifier = ValueNotifier<bool>(true);
  static final ValueNotifier<bool> showWalletTabNotifier = ValueNotifier<bool>(false);
  static final ValueNotifier<bool> showOnboardingNotifier = ValueNotifier<bool>(false);
  static final ValueNotifier<bool> showUsdEstimatesNotifier = ValueNotifier<bool>(false);
  static final ValueNotifier<bool> allowGuestModeNotifier = ValueNotifier<bool>(_useIosDefaults);
  static final ValueNotifier<bool> showMarketToolsTabNotifier = ValueNotifier<bool>(_useIosDefaults);
  static final ValueNotifier<bool> showFleetAnalyticsNotifier = ValueNotifier<bool>(_useIosDefaults);
  static final ValueNotifier<int> configVersionNotifier = ValueNotifier<int>(0);

  @visibleForTesting
  AdAttemptOverride? rewardedAdAttemptOverride;

  @visibleForTesting
  AdAttemptOverride? rewardedInterAttemptOverride;

  @visibleForTesting
  AdAttemptOverride? interstitialAttemptOverride;

  @visibleForTesting
  Future<bool> Function(String format, String unitId, String placement)? clickAdShowOverride;

  Map<String, dynamic> _remoteSettings = {};
  DateTime _lastRemoteSyncAt = DateTime.fromMillisecondsSinceEpoch(0);
  int _tapCounter = 0;
  DateTime _lastInterstitialAt = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastDismissedAt = DateTime.fromMillisecondsSinceEpoch(0);

  AppOpenAd? _cachedAppOpen;
  DateTime? _appOpenLoadedAt;
  bool _loadingAppOpen = false;
  bool _showingAppOpen = false;
  Timer? _appOpenRetryTimer;
  int _appOpenRetryCount = 0;

  @visibleForTesting
  VoidCallback? resumeAppOpenShowOverride;

  InterstitialAd? _cachedInterstitial;
  bool _loadingInterstitial = false;

  RewardedInterstitialAd? _cachedRewardedInter;
  bool _loadingRewardedInter = false;

  Timer? _clickAdRetryTimer;
  int _clickAdRetryCount = 0;

  bool _fullscreenActive = false;
  Timer? _fullscreenCloseTimer;
  bool _evaluatingClickAd = false;
  bool _skipNextResume = false;
  bool _wasBackgrounded = false;
  bool _booted = false;
  bool _sdkReady = false;
  bool _canRequestAds = true;
  bool _umpQueried = false;
  bool _attQueried = false;
  bool _splashInProgress = true;
  DateTime? _appOpenMutedUntil;

  final Completer<void> _sdkReadySignal = Completer<void>();
  final Completer<void> _remoteConfigSignal = Completer<void>();
  Future<void>? _remoteFetchTask;
  bool get isBooted => _booted;
  bool get isSdkReady => _sdkReadySignal.isCompleted;
  bool get canRequestAds => _canRequestAds;
  Future<void> get onSdkReady => _sdkReadySignal.future;

  void completeSplashPhase() {
    _splashInProgress = false;
  }

  void pauseAppOpenResume([
    Duration duration = const Duration(seconds: 15),
    bool force = false,
  ]) {
    final target = DateTime.now().add(duration);
    if (force || _appOpenMutedUntil == null || target.isAfter(_appOpenMutedUntil!)) {
      _appOpenMutedUntil = target;
    }
  }

  bool get isAppOpenPaused =>
      _appOpenMutedUntil != null && DateTime.now().isBefore(_appOpenMutedUntil!);

  bool get _isAppOpenExpired =>
      _appOpenLoadedAt != null &&
      DateTime.now().difference(_appOpenLoadedAt!) >= const Duration(hours: 4);

  bool get _wasJustDismissed =>
      DateTime.now().difference(_lastDismissedAt).inMilliseconds < 1200;

  void _onFullscreenOpened() {
    _fullscreenCloseTimer?.cancel();
    _fullscreenCloseTimer = null;
    _fullscreenActive = true;
    _skipNextResume = true;
  }

  void _onFullscreenClosed() {
    _lastDismissedAt = DateTime.now();
    _fullscreenCloseTimer?.cancel();
    _fullscreenCloseTimer = Timer(const Duration(milliseconds: 1200), () {
      _fullscreenActive = false;
      _skipNextResume = false;
    });
  }

  void _wireRevenueCallback(Ad ad, String format, String slot) {
    try {
      if (ad is AdWithoutView) {
        ad.onPaidEvent = (instance, micros, precision, currency) {
          final network = instance.responseInfo?.loadedAdapterResponseInfo?.adSourceName;
          TelemetryTracker.shared.recordAdRevenue(
            value: micros / 1000000.0,
            currency: currency,
            adFormat: format,
            adUnitId: instance.adUnitId,
            placement: slot,
            precision: precision.name.toUpperCase(),
            adSource: network,
          );
        };
      }
    } catch (_) {}
  }

  Future<void> boot() async {
    if (_booted) return;
    _booted = true;

    await _hydrateCachedConfig();
    await SessionStore.refreshAdFreeNotifier();
    WidgetsBinding.instance.addObserver(this);
    SessionStore.adFreeState.addListener(_onVipStateChanged);
    SessionStore.guestModeState.addListener(_onVipStateChanged);

    if (isAdsSuppressedForSession) {
      await _initializeMobileAds();
      return;
    }

    _requestUmpAndBootSdk();
  }

  void _onVipStateChanged() {
    if (isAdsSuppressedForSession) {
      _clickAdRetryTimer?.cancel();
      _clickAdRetryTimer = null;
      _clickAdRetryCount = 0;
      _appOpenRetryTimer?.cancel();
      _appOpenRetryTimer = null;
      _appOpenRetryCount = 0;
      _cachedAppOpen?.dispose();
      _cachedAppOpen = null;
      _appOpenLoadedAt = null;
      _cachedInterstitial?.dispose();
      _cachedInterstitial = null;
      _cachedRewardedInter?.dispose();
      _cachedRewardedInter = null;
      return;
    }

    if (!_umpQueried) {
      _requestUmpAndBootSdk();
    } else if (_sdkReady && adsEnabled) {
      warmAppOpenAd();
      if (preloadEnabled) _warmClickAd();
    }
  }

  Future<void> _requestIosAttIfNeeded() async {
    if (!Platform.isIOS || _attQueried) return;
    _attQueried = true;
    try {
      final status = await AppTrackingTransparency.trackingAuthorizationStatus
          .timeout(const Duration(seconds: 2), onTimeout: () => TrackingStatus.notSupported);
      if (status == TrackingStatus.notDetermined) {
        // Wait briefly so iOS 17/18 UIApplication state is fully active before presenting ATT
        await Future<void>.delayed(const Duration(milliseconds: 1000));
        await AppTrackingTransparency.requestTrackingAuthorization()
            .timeout(const Duration(seconds: 15), onTimeout: () => TrackingStatus.denied);
      }
    } catch (_) {}
  }

  void _requestUmpAndBootSdk() {
    if (_umpQueried) return;
    _umpQueried = true;

    Future<void> startUmp() async {
      ConsentInformation.instance.requestConsentInfoUpdate(
        ConsentRequestParameters(),
        () async {
          ConsentForm.loadAndShowConsentFormIfRequired((FormError? err) async {
            await _requestIosAttIfNeeded();
            final allowed = await ConsentInformation.instance.canRequestAds();
            _canRequestAds = allowed;
            if (allowed) {
              await _initializeMobileAds();
            } else if (!_sdkReadySignal.isCompleted) {
              _sdkReadySignal.complete();
            }
            configVersionNotifier.value++;
          });
        },
        (FormError err) async {
          await _requestIosAttIfNeeded();
          _canRequestAds = true;
          await _initializeMobileAds();
          configVersionNotifier.value++;
        },
      );
    }

    unawaited(startUmp());
  }

  Future<void> _initializeMobileAds() async {
    if (!_sdkReady) {
      try {
        await MobileAds.instance.initialize();
        _sdkReady = true;
      } catch (_) {}
    }
    if (!_sdkReadySignal.isCompleted) {
      _sdkReadySignal.complete();
    }

    if (!isAdsSuppressedForSession && adsEnabled) {
      warmAppOpenAd();
      if (preloadEnabled) _warmClickAd();
    }
  }

  Future<void> openPrivacyConsentSheet(BuildContext context) async {
    ConsentForm.showPrivacyOptionsForm((FormError? err) {
      if (err != null) {
        Fluttertoast.showToast(
          msg: "Privacy options are not required for your region or currently unavailable.",
        );
      } else {
        Fluttertoast.showToast(msg: "Privacy preferences updated.");
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      if (!_fullscreenActive && !_showingAppOpen) {
        _wasBackgrounded = true;
      }
      if (!isAdsSuppressedForSession && _canRequestAds && adsEnabled && _cachedAppOpen == null) {
        unawaited(warmAppOpenAd());
      }
      return;
    }

    if (state == AppLifecycleState.resumed) {
      final shouldShowResume = _wasBackgrounded;
      _wasBackgrounded = false;

      if (DateTime.now().difference(_lastRemoteSyncAt).inSeconds >= 60) {
        unawaited(fetchRemoteConfig());
      }
      if (_splashInProgress || isAppOpenPaused) return;
      if (_skipNextResume || _fullscreenActive) {
        _skipNextResume = false;
        return;
      }
      if (!shouldShowResume) return;
      unawaited(_presentResumeAppOpen());
    }
  }

  Future<void> _hydrateCachedConfig() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_cachePrefsKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          _remoteSettings = decoded;
          plansInStockNotifier.value = plansInStock;
          showWalletTabNotifier.value = showWalletTab;
          showOnboardingNotifier.value = showOnboarding;
          showUsdEstimatesNotifier.value = showUsdEstimates;
          allowGuestModeNotifier.value = allowGuestMode;
          showMarketToolsTabNotifier.value = showMarketToolsTab;
          showFleetAnalyticsNotifier.value = showFleetAnalytics;
          configVersionNotifier.value++;
        }
      }
    } catch (_) {}
  }

  Future<void> fetchRemoteConfig() {
    if (_remoteFetchTask != null) return _remoteFetchTask!;
    _remoteFetchTask = _runFetchRemoteConfig().whenComplete(() {
      _remoteFetchTask = null;
      if (!_remoteConfigSignal.isCompleted) {
        _remoteConfigSignal.complete();
      }
    });
    return _remoteFetchTask!;
  }

  Future<void> ensureRemoteConfigLoaded({Duration timeout = const Duration(seconds: 3)}) async {
    if (_remoteConfigSignal.isCompleted) return;
    try {
      await fetchRemoteConfig().timeout(timeout);
    } catch (_) {}
  }

  Future<void> _runFetchRemoteConfig() async {
    try {
      final os = _useIosDefaults ? 'ios' : 'android';
      final uri = Uri.parse('${EndpointRegistry.remoteAdConfig}?platform=$os');
      final response = await http.get(uri).timeout(const Duration(seconds: 5));
      if (response.statusCode == 200) {
        final body = jsonDecode(response.body);
        if (body['status'] == true && body['ad_config'] != null) {
          _remoteSettings = Map<String, dynamic>.from(body['ad_config']);
          _lastRemoteSyncAt = DateTime.now();
          plansInStockNotifier.value = plansInStock;
          showWalletTabNotifier.value = showWalletTab;
          showOnboardingNotifier.value = showOnboarding;
          showUsdEstimatesNotifier.value = showUsdEstimates;
          allowGuestModeNotifier.value = allowGuestMode;
          showMarketToolsTabNotifier.value = showMarketToolsTab;
          showFleetAnalyticsNotifier.value = showFleetAnalytics;
          configVersionNotifier.value++;
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString(_cachePrefsKey, jsonEncode(_remoteSettings));
        }
      }
    } catch (_) {}

    if (_cachedAppOpen != null &&
        (_cachedAppOpen!.adUnitId != resolveAppOpenUnit() || _isAppOpenExpired)) {
      _cachedAppOpen?.dispose();
      _cachedAppOpen = null;
      _appOpenLoadedAt = null;
    }
    if (_cachedInterstitial != null && _cachedInterstitial!.adUnitId != resolveInterstitialUnit()) {
      _cachedInterstitial?.dispose();
      _cachedInterstitial = null;
    }
    if (_cachedRewardedInter != null && _cachedRewardedInter!.adUnitId != resolveRewardedInterUnit()) {
      _cachedRewardedInter?.dispose();
      _cachedRewardedInter = null;
    }
    _clickAdRetryCount = 0;
    _clickAdRetryTimer?.cancel();
    _clickAdRetryTimer = null;
    _appOpenRetryCount = 0;
    _appOpenRetryTimer?.cancel();
    _appOpenRetryTimer = null;

    if (!isAdsSuppressedForSession && _canRequestAds && adsEnabled) {
      warmAppOpenAd();
      if (preloadEnabled) _warmClickAd();
    }
  }

  @visibleForTesting
  void applySettingsForTest(Map<String, dynamic> settings) {
    _remoteSettings = Map<String, dynamic>.from(settings);
    plansInStockNotifier.value = plansInStock;
    showWalletTabNotifier.value = showWalletTab;
    showOnboardingNotifier.value = showOnboarding;
    showUsdEstimatesNotifier.value = showUsdEstimates;
    allowGuestModeNotifier.value = allowGuestMode;
    showMarketToolsTabNotifier.value = showMarketToolsTab;
    showFleetAnalyticsNotifier.value = showFleetAnalytics;
    configVersionNotifier.value++;
  }

  @visibleForTesting
  void resetClickStateForTest({
    int tapCounter = 0,
    DateTime? lastInterstitialAt,
  }) {
    _tapCounter = tapCounter;
    _lastInterstitialAt = lastInterstitialAt ?? DateTime.fromMillisecondsSinceEpoch(0);
    _fullscreenActive = false;
    _evaluatingClickAd = false;
    _skipNextResume = false;
    _wasBackgrounded = false;
    _showingAppOpen = false;
    _appOpenMutedUntil = null;
    _lastDismissedAt = DateTime.fromMillisecondsSinceEpoch(0);
    _fullscreenCloseTimer?.cancel();
    _fullscreenCloseTimer = null;
    _clickAdRetryTimer?.cancel();
    _clickAdRetryTimer = null;
    _clickAdRetryCount = 0;
    _appOpenRetryTimer?.cancel();
    _appOpenRetryTimer = null;
    _appOpenRetryCount = 0;
    resumeAppOpenShowOverride = null;
  }

  bool get adsEnabled => _remoteSettings['is_ads_enabled'] != false;
  bool get splashAdEnabled => _remoteSettings['is_splash_ad'] != false;
  bool get firstShowEnabled => _remoteSettings['is_first_show'] == true;
  bool get plansInStock => _remoteSettings['plans_in_stock'] != false;
  bool get showWalletTab => _remoteSettings['show_wallet_tab'] == true;
  bool get showOnboarding => _remoteSettings['show_onboarding'] == true;
  bool get showUsdEstimates => _remoteSettings['show_usd_estimates'] == true;
  bool get allowGuestMode => _remoteSettings.containsKey('allow_guest_mode')
      ? _remoteSettings['allow_guest_mode'] == true
      : _useIosDefaults;
  bool get disableAdsInGuestMode => _remoteSettings['disable_ads_in_guest_mode'] != false;
  bool get isAdsSuppressedForSession =>
      SessionStore.adFreeState.value ||
      (SessionStore.guestModeState.value && disableAdsInGuestMode);
  bool get showMarketToolsTab => _remoteSettings.containsKey('show_market_tools_tab')
      ? _remoteSettings['show_market_tools_tab'] == true
      : _useIosDefaults;
  bool get showFleetAnalytics => _remoteSettings.containsKey('show_fleet_analytics')
      ? _remoteSettings['show_fleet_analytics'] == true
      : _useIosDefaults;
  String get iosAppStoreId => (_remoteSettings['ios_app_store_id'] ?? '').toString().trim();
  bool get boostReviewEnabled => _remoteSettings['is_boost_review_enabled'] != false;
  bool get preloadEnabled => _remoteSettings['is_preload'] != false;

  static Future<void> showOutOfStockDialog(BuildContext context) async {
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: PaletteTokens.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        contentPadding: const EdgeInsets.fromLTRB(22, 22, 22, 16),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: PaletteTokens.orangeTint,
                borderRadius: BorderRadius.circular(18),
              ),
              child: const Icon(
                Icons.inventory_2_outlined,
                color: PaletteTokens.solarOrange,
                size: 28,
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              "Rigs Out of Stock",
              textAlign: TextAlign.center,
              style: TextStyle(
                color: PaletteTokens.inkPrimary,
                fontSize: 17,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              "Rigs are out of stock and we will notify you whenever it's available.",
              textAlign: TextAlign.center,
              style: TextStyle(
                color: PaletteTokens.inkSecondary,
                fontSize: 13,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              height: 44,
              child: ElevatedButton(
                onPressed: () => Navigator.pop(ctx),
                style: ElevatedButton.styleFrom(
                  backgroundColor: PaletteTokens.brandViolet,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                child: const Text(
                  "Got It",
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
  bool get useRewardedInterstitial => _remoteSettings['is_inter_reward'] == true;
  int get tapThreshold => (_remoteSettings['click_count_threshold'] as num?)?.toInt() ?? 3;
  int get cooldownSeconds => (_remoteSettings['time_gap_seconds'] as num?)?.toInt() ?? 30;

  bool shouldShowSplashAd({required bool isFirstLaunch}) {
    if (isAdsSuppressedForSession) return false;
    if (!adsEnabled) return false;
    if (!splashAdEnabled) return false;
    if (!isSlotEnabled('app_open')) return false;
    if (isFirstLaunch && !firstShowEnabled) return false;
    return true;
  }

  bool isSlotEnabled(String slotKey) {
    final slots = _remoteSettings['placements'] as Map<String, dynamic>?;
    if (slots != null && slots.containsKey(slotKey)) {
      return slots[slotKey] == true;
    }
    return true;
  }

  String resolveAppOpenUnit() {
    final g = _remoteSettings['global_ad_units'] as Map<String, dynamic>?;
    return (g?['app_open'] ?? '').toString().trim();
  }

  String resolveInterstitialUnit() {
    final g = _remoteSettings['global_ad_units'] as Map<String, dynamic>?;
    return (g?['interstitial'] ?? '').toString().trim();
  }

  String resolveRewardedInterUnit() {
    final g = _remoteSettings['global_ad_units'] as Map<String, dynamic>?;
    return (g?['rewarded_interstitial'] ?? '').toString().trim();
  }

  String resolveAssetStartRewardUnit(String ticker) {
    final sym = ticker.trim().toLowerCase();
    final perCoin = _remoteSettings['coin_rewarded_mining_units'] as Map<String, dynamic>?;
    return (perCoin?[sym] ?? '').toString().trim();
  }

  String resolveAssetBoostRewardUnit(String ticker) {
    final sym = ticker.trim().toLowerCase();
    final perCoin = _remoteSettings['coin_rewarded_boost_units'] as Map<String, dynamic>?;
    return (perCoin?[sym] ?? '').toString().trim();
  }

  String resolveBannerUnit(String pageKey) {
    final byScreen = _remoteSettings['screenwise_ad_units'] as Map<String, dynamic>?;
    final banners = byScreen?['adaptive_banners'] as Map<String, dynamic>?;
    return (banners?[pageKey.toLowerCase()] ?? '').toString().trim();
  }

  String resolveNativeUnit(String pageKey) {
    final byScreen = _remoteSettings['screenwise_ad_units'] as Map<String, dynamic>?;
    final natives = byScreen?['custom_native_ads'] as Map<String, dynamic>?;
    return (natives?[pageKey.toLowerCase()] ?? '').toString().trim();
  }

  Completer<AppOpenAd?>? _appOpenLoadWaiter;

  void _scheduleAppOpenRetry() {
    if (isAdsSuppressedForSession || !_canRequestAds || !adsEnabled || !isSlotEnabled('app_open')) {
      return;
    }
    if (_appOpenRetryCount >= 3) return;
    _appOpenRetryCount++;
    _appOpenRetryTimer?.cancel();
    _appOpenRetryTimer = Timer(Duration(seconds: 10 * _appOpenRetryCount), () {
      unawaited(warmAppOpenAd());
    });
  }

  Future<void> warmAppOpenAd() async {
    if (isAdsSuppressedForSession || !_canRequestAds || !adsEnabled || !isSlotEnabled('app_open')) return;
    if (!_booted && !_sdkReadySignal.isCompleted) return;
    if (!_sdkReadySignal.isCompleted) {
      try {
        await onSdkReady.timeout(const Duration(seconds: 4));
      } catch (_) {}
    }
    if (_cachedAppOpen != null && _isAppOpenExpired) {
      _cachedAppOpen?.dispose();
      _cachedAppOpen = null;
      _appOpenLoadedAt = null;
    }
    if (!_canRequestAds || _cachedAppOpen != null || _loadingAppOpen) return;

    final unit = resolveAppOpenUnit();
    if (unit.isEmpty) return;

    _loadingAppOpen = true;
    _appOpenLoadWaiter = Completer<AppOpenAd?>();
    AppOpenAd.load(
      adUnitId: unit,
      request: const AdRequest(),
      adLoadCallback: AppOpenAdLoadCallback(
        onAdLoaded: (ad) {
          _appOpenRetryCount = 0;
          _appOpenRetryTimer?.cancel();
          _appOpenRetryTimer = null;
          _wireRevenueCallback(ad, 'app_open', 'app_open_splash');
          _cachedAppOpen = ad;
          _appOpenLoadedAt = DateTime.now();
          _loadingAppOpen = false;
          if (kDebugMode) debugPrint('[AdsCoordinator] AppOpen preloaded ($unit)');
          if (_appOpenLoadWaiter != null && !_appOpenLoadWaiter!.isCompleted) {
            _appOpenLoadWaiter!.complete(ad);
          }
        },
        onAdFailedToLoad: (error) {
          _cachedAppOpen = null;
          _appOpenLoadedAt = null;
          _loadingAppOpen = false;
          if (kDebugMode) debugPrint('[AdsCoordinator] AppOpen preload failed (${error.code}): ${error.message}');
          if (_appOpenLoadWaiter != null && !_appOpenLoadWaiter!.isCompleted) {
            _appOpenLoadWaiter!.complete(null);
          }
          _scheduleAppOpenRetry();
        },
      ),
    );
  }

  Future<void> presentSplashAppOpen({bool isFirstLaunch = false}) async {
    final unit = resolveAppOpenUnit();
    if (!shouldShowSplashAd(isFirstLaunch: isFirstLaunch) || unit.isEmpty) {
      _splashInProgress = false;
      return;
    }

    if (!_sdkReadySignal.isCompleted) {
      try {
        await onSdkReady.timeout(const Duration(seconds: 4));
      } catch (_) {}
    }
    if (!_canRequestAds) {
      _splashInProgress = false;
      return;
    }

    final done = Completer<void>();
    bool settled = false;

    void settle() {
      if (!settled) {
        settled = true;
        _splashInProgress = false;
        if (!done.isCompleted) done.complete();
      }
    }

    Timer? loadLimit = Timer(const Duration(milliseconds: 8000), settle);
    Timer? showGuard;

    void showLoaded(AppOpenAd ad) {
      loadLimit?.cancel();
      loadLimit = null;
      if (settled) {
        ad.dispose();
        return;
      }

      _onFullscreenOpened();
      _showingAppOpen = true;
      _wireRevenueCallback(ad, 'app_open', 'app_open_splash');

      showGuard = Timer(const Duration(milliseconds: 5000), () {
        if (!_showingAppOpen) return;
        _showingAppOpen = false;
        _onFullscreenClosed();
        ad.dispose();
        warmAppOpenAd();
        settle();
      });

      ad.fullScreenContentCallback = FullScreenContentCallback(
        onAdShowedFullScreenContent: (_) {
          showGuard?.cancel();
          showGuard = null;
          _showingAppOpen = true;
          _onFullscreenOpened();
          TelemetryTracker.shared.recordAdImpression(
            adFormat: 'app_open',
            placement: 'app_open_splash',
          );
        },
        onAdDismissedFullScreenContent: (ad) {
          showGuard?.cancel();
          showGuard = null;
          _showingAppOpen = false;
          _onFullscreenClosed();
          pauseAppOpenResume(const Duration(seconds: 3), true);
          ad.dispose();
          unawaited(warmAppOpenAd());
          settle();
        },
        onAdFailedToShowFullScreenContent: (ad, _) {
          showGuard?.cancel();
          showGuard = null;
          _showingAppOpen = false;
          _onFullscreenClosed();
          ad.dispose();
          warmAppOpenAd();
          settle();
        },
      );

      try {
        ad.show();
      } catch (_) {
        showGuard?.cancel();
        _showingAppOpen = false;
        _onFullscreenClosed();
        ad.dispose();
        warmAppOpenAd();
        settle();
      }
    }

    if (_cachedAppOpen != null && !_isAppOpenExpired) {
      final ad = _cachedAppOpen!;
      _cachedAppOpen = null;
      _appOpenLoadedAt = null;
      showLoaded(ad);
      return done.future;
    } else if (_cachedAppOpen != null && _isAppOpenExpired) {
      _cachedAppOpen?.dispose();
      _cachedAppOpen = null;
      _appOpenLoadedAt = null;
    }

    if (_loadingAppOpen && _appOpenLoadWaiter != null) {
      _appOpenLoadWaiter!.future.then((ad) {
        if (settled) {
          if (identical(_cachedAppOpen, ad)) _cachedAppOpen = null;
          ad?.dispose();
          return;
        }
        if (ad != null) {
          if (identical(_cachedAppOpen, ad)) _cachedAppOpen = null;
          showLoaded(ad);
        } else {
          loadLimit?.cancel();
          settle();
        }
      }).catchError((_) {
        if (!settled) {
          loadLimit?.cancel();
          settle();
        }
      });
      return done.future;
    }

    _loadingAppOpen = true;
    _appOpenLoadWaiter = Completer<AppOpenAd?>();
    AppOpenAd.load(
      adUnitId: unit,
      request: const AdRequest(),
      adLoadCallback: AppOpenAdLoadCallback(
        onAdLoaded: (ad) {
          _loadingAppOpen = false;
          if (_appOpenLoadWaiter != null && !_appOpenLoadWaiter!.isCompleted) {
            _appOpenLoadWaiter!.complete(ad);
          }
          if (settled) {
            ad.dispose();
            return;
          }
          showLoaded(ad);
        },
        onAdFailedToLoad: (_) {
          _loadingAppOpen = false;
          _cachedAppOpen = null;
          if (_appOpenLoadWaiter != null && !_appOpenLoadWaiter!.isCompleted) {
            _appOpenLoadWaiter!.complete(null);
          }
          if (!settled) {
            loadLimit?.cancel();
            settle();
          }
        },
      ),
    );

    return done.future;
  }

  Future<void> _presentResumeAppOpen() async {
    if (_splashInProgress ||
        isAdsSuppressedForSession ||
        !_canRequestAds ||
        !adsEnabled ||
        !isSlotEnabled('app_open') ||
        isAppOpenPaused ||
        _showingAppOpen ||
        _fullscreenActive ||
        _wasJustDismissed) {
      return;
    }

    if (resumeAppOpenShowOverride != null) {
      resumeAppOpenShowOverride!.call();
      return;
    }

    if (_cachedAppOpen != null && _isAppOpenExpired) {
      _cachedAppOpen?.dispose();
      _cachedAppOpen = null;
      _appOpenLoadedAt = null;
    }

    if (_cachedAppOpen == null) {
      _appOpenRetryCount = 0;
      if (!_loadingAppOpen) {
        unawaited(warmAppOpenAd());
      }
      final waiter = _appOpenLoadWaiter;
      if (waiter != null && !waiter.isCompleted) {
        try {
          await waiter.future.timeout(const Duration(milliseconds: 1800));
        } catch (_) {}
      }
      if (_cachedAppOpen == null ||
          _splashInProgress ||
          isAdsSuppressedForSession ||
          isAppOpenPaused ||
          _showingAppOpen ||
          _fullscreenActive) {
        return;
      }
    }

    final ad = _cachedAppOpen!;
    _cachedAppOpen = null;
    _appOpenLoadedAt = null;
    _onFullscreenOpened();
    _showingAppOpen = true;
    _wireRevenueCallback(ad, 'app_open', 'app_resume');

    final guard = Timer(const Duration(milliseconds: 5000), () {
      if (!_showingAppOpen) return;
      _showingAppOpen = false;
      _onFullscreenClosed();
      ad.dispose();
      unawaited(warmAppOpenAd());
    });

    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdShowedFullScreenContent: (_) {
        guard.cancel();
        _showingAppOpen = true;
        _onFullscreenOpened();
        TelemetryTracker.shared.recordAdImpression(adFormat: 'app_open', placement: 'app_resume');
      },
      onAdDismissedFullScreenContent: (ad) {
        guard.cancel();
        _showingAppOpen = false;
        _onFullscreenClosed();
        pauseAppOpenResume(const Duration(seconds: 3), true);
        ad.dispose();
        unawaited(warmAppOpenAd());
      },
      onAdFailedToShowFullScreenContent: (ad, err) {
        if (kDebugMode) debugPrint('[AdsCoordinator] AppOpen resume failed to show: ${err.message}');
        guard.cancel();
        _showingAppOpen = false;
        _onFullscreenClosed();
        ad.dispose();
        unawaited(warmAppOpenAd());
      },
    );

    try {
      ad.show();
    } catch (e) {
      if (kDebugMode) debugPrint('[AdsCoordinator] AppOpen resume show exception: $e');
      guard.cancel();
      _showingAppOpen = false;
      _onFullscreenClosed();
      ad.dispose();
      unawaited(warmAppOpenAd());
    }
  }

  void _warmClickAd() {
    if (!preloadEnabled || !_canRequestAds || isAdsSuppressedForSession || !adsEnabled) return;
    if (useRewardedInterstitial) {
      unawaited(_warmRewardedInter());
    } else {
      unawaited(_warmInterstitial());
    }
  }

  void _scheduleClickAdRetry() {
    if (!preloadEnabled || !_canRequestAds || isAdsSuppressedForSession || !adsEnabled) return;
    if (_clickAdRetryCount >= 3) return;
    _clickAdRetryCount++;
    _clickAdRetryTimer?.cancel();
    _clickAdRetryTimer = Timer(Duration(seconds: 15 * _clickAdRetryCount), () {
      _warmClickAd();
    });
  }

  Future<void> _warmInterstitial() async {
    if (!preloadEnabled || !_canRequestAds || isAdsSuppressedForSession || !adsEnabled) return;
    if (!isSlotEnabled('interstitial')) return;
    if (!_booted && !_sdkReadySignal.isCompleted) return;
    if (!_sdkReadySignal.isCompleted) {
      try {
        await onSdkReady.timeout(const Duration(seconds: 4));
      } catch (_) {}
    }
    if (!preloadEnabled || !_canRequestAds || isAdsSuppressedForSession || !adsEnabled) return;
    if (!isSlotEnabled('interstitial')) return;
    if (_cachedInterstitial != null || _loadingInterstitial) return;
    final unit = resolveInterstitialUnit();
    if (unit.isEmpty) return;

    _loadingInterstitial = true;
    InterstitialAd.load(
      adUnitId: unit,
      request: const AdRequest(),
      adLoadCallback: InterstitialAdLoadCallback(
        onAdLoaded: (ad) {
          _clickAdRetryCount = 0;
          _clickAdRetryTimer?.cancel();
          _clickAdRetryTimer = null;
          _wireRevenueCallback(ad, 'interstitial', 'interstitial_click');
          _cachedInterstitial = ad;
          _loadingInterstitial = false;
          if (kDebugMode) debugPrint('[AdsCoordinator] Interstitial preloaded ($unit)');
        },
        onAdFailedToLoad: (error) {
          _cachedInterstitial = null;
          _loadingInterstitial = false;
          if (kDebugMode) debugPrint('[AdsCoordinator] Interstitial preload failed (${error.code}): ${error.message}');
          _scheduleClickAdRetry();
        },
      ),
    );
  }

  Future<void> _warmRewardedInter() async {
    if (!preloadEnabled || !_canRequestAds || isAdsSuppressedForSession || !adsEnabled) return;
    if (!isSlotEnabled('rewarded_interstitial')) return;
    if (!_booted && !_sdkReadySignal.isCompleted) return;
    if (!_sdkReadySignal.isCompleted) {
      try {
        await onSdkReady.timeout(const Duration(seconds: 4));
      } catch (_) {}
    }
    if (!preloadEnabled || !_canRequestAds || isAdsSuppressedForSession || !adsEnabled) return;
    if (!isSlotEnabled('rewarded_interstitial')) return;
    if (_cachedRewardedInter != null || _loadingRewardedInter) return;
    final unit = resolveRewardedInterUnit();
    if (unit.isEmpty) return;

    _loadingRewardedInter = true;
    RewardedInterstitialAd.load(
      adUnitId: unit,
      request: const AdRequest(),
      rewardedInterstitialAdLoadCallback: RewardedInterstitialAdLoadCallback(
        onAdLoaded: (ad) {
          _clickAdRetryCount = 0;
          _clickAdRetryTimer?.cancel();
          _clickAdRetryTimer = null;
          _wireRevenueCallback(ad, 'rewarded_interstitial', 'interstitial_click');
          _cachedRewardedInter = ad;
          _loadingRewardedInter = false;
          if (kDebugMode) debugPrint('[AdsCoordinator] Rewarded Interstitial preloaded ($unit)');
        },
        onAdFailedToLoad: (error) {
          _cachedRewardedInter = null;
          _loadingRewardedInter = false;
          if (kDebugMode) {
            debugPrint(
              '[AdsCoordinator] Rewarded Interstitial preload failed (${error.code}): ${error.message}',
            );
          }
          _scheduleClickAdRetry();
        },
      ),
    );
  }

  void registerActionTap({
    required BuildContext context,
    String placement = 'interstitial_click',
    VoidCallback? onContinue,
  }) {
    final slotKey = useRewardedInterstitial ? 'rewarded_interstitial' : 'interstitial';
    if (isAdsSuppressedForSession || !_canRequestAds || !adsEnabled || !isSlotEnabled(slotKey)) {
      onContinue?.call();
      return;
    }
    if (_fullscreenActive || _evaluatingClickAd) {
      onContinue?.call();
      return;
    }

    final unitId = useRewardedInterstitial ? resolveRewardedInterUnit() : resolveInterstitialUnit();
    if (unitId.isEmpty) {
      if (_booted && _remoteSettings.isEmpty && clickAdShowOverride == null) {
        unawaited(fetchRemoteConfig());
      }
      onContinue?.call();
      return;
    }

    _tapCounter++;
    final now = DateTime.now();
    final elapsed = now.difference(_lastInterstitialAt).inSeconds;
    if (_tapCounter < tapThreshold || elapsed < cooldownSeconds) {
      if (preloadEnabled && clickAdShowOverride == null) {
        _clickAdRetryCount = 0;
        _warmClickAd();
      }
      onContinue?.call();
      return;
    }

    final adPlacement = placement.trim().isEmpty ? 'interstitial_click' : placement.trim();

    if (clickAdShowOverride != null) {
      _tapCounter = 0;
      _lastInterstitialAt = now;
      _evaluatingClickAd = true;
      final format = useRewardedInterstitial ? 'rewarded_interstitial' : 'interstitial';
      unawaited(
        clickAdShowOverride!(format, unitId, adPlacement).whenComplete(() {
          _evaluatingClickAd = false;
          onContinue?.call();
        }),
      );
      return;
    }

    final bool canShowRewardedInter = useRewardedInterstitial && _cachedRewardedInter != null;
    final bool canShowInterstitial = !useRewardedInterstitial && _cachedInterstitial != null;

    if (!canShowRewardedInter && !canShowInterstitial) {
      if (preloadEnabled) {
        onContinue?.call();
        _clickAdRetryCount = 0;
        _warmClickAd();
        return;
      }
      _tapCounter = 0;
      _lastInterstitialAt = now;
      _evaluatingClickAd = true;
      unawaited(
        _loadAndShowClickAdOnDemand(
          context: context,
          useRewardedInter: useRewardedInterstitial,
          unitId: unitId,
          placement: adPlacement,
          onContinue: onContinue,
        ),
      );
      return;
    }

    _tapCounter = 0;
    _lastInterstitialAt = now;
    _evaluatingClickAd = true;

    bool completed = false;
    Timer? showGuard;

    void finish() {
      if (completed) return;
      completed = true;
      showGuard?.cancel();
      showGuard = null;
      _evaluatingClickAd = false;
      onContinue?.call();
    }

    if (canShowRewardedInter) {
      final ad = _cachedRewardedInter!;
      _cachedRewardedInter = null;
      _wireRevenueCallback(ad, 'rewarded_interstitial', adPlacement);
      _onFullscreenOpened();
      showGuard = Timer(const Duration(seconds: 6), () {
        if (completed) return;
        _onFullscreenClosed();
        ad.dispose();
        finish();
        if (preloadEnabled) unawaited(_warmRewardedInter());
      });
      ad.fullScreenContentCallback = FullScreenContentCallback(
        onAdShowedFullScreenContent: (_) {
          showGuard?.cancel();
          _onFullscreenOpened();
          TelemetryTracker.shared
              .recordAdImpression(adFormat: 'rewarded_interstitial', placement: adPlacement);
        },
        onAdDismissedFullScreenContent: (ad) {
          showGuard?.cancel();
          _onFullscreenClosed();
          ad.dispose();
          finish();
          if (preloadEnabled) unawaited(_warmRewardedInter());
        },
        onAdFailedToShowFullScreenContent: (ad, err) {
          if (kDebugMode) debugPrint('[AdsCoordinator] Rewarded Interstitial failed to show: ${err.message}');
          showGuard?.cancel();
          _onFullscreenClosed();
          ad.dispose();
          finish();
          if (preloadEnabled) unawaited(_warmRewardedInter());
        },
      );
      try {
        ad.show(onUserEarnedReward: (_, reward) {
          TelemetryTracker.shared.recordRewardCompleted(
            rewardType: reward.type.isNotEmpty ? reward.type : 'interstitial_reward',
            amount: reward.amount,
            placement: adPlacement,
          );
        });
      } catch (e) {
        if (kDebugMode) debugPrint('[AdsCoordinator] Rewarded Interstitial show exception: $e');
        showGuard?.cancel();
        _onFullscreenClosed();
        ad.dispose();
        finish();
        if (preloadEnabled) unawaited(_warmRewardedInter());
      }
    } else if (canShowInterstitial) {
      final ad = _cachedInterstitial!;
      _cachedInterstitial = null;
      _wireRevenueCallback(ad, 'interstitial', adPlacement);
      _onFullscreenOpened();
      showGuard = Timer(const Duration(seconds: 6), () {
        if (completed) return;
        _onFullscreenClosed();
        ad.dispose();
        finish();
        if (preloadEnabled) unawaited(_warmInterstitial());
      });
      ad.fullScreenContentCallback = FullScreenContentCallback(
        onAdShowedFullScreenContent: (_) {
          showGuard?.cancel();
          _onFullscreenOpened();
          TelemetryTracker.shared
              .recordAdImpression(adFormat: 'interstitial', placement: adPlacement);
        },
        onAdDismissedFullScreenContent: (ad) {
          showGuard?.cancel();
          _onFullscreenClosed();
          ad.dispose();
          finish();
          if (preloadEnabled) unawaited(_warmInterstitial());
        },
        onAdFailedToShowFullScreenContent: (ad, err) {
          if (kDebugMode) debugPrint('[AdsCoordinator] Interstitial failed to show: ${err.message}');
          showGuard?.cancel();
          _onFullscreenClosed();
          ad.dispose();
          finish();
          if (preloadEnabled) unawaited(_warmInterstitial());
        },
      );
      try {
        ad.show();
      } catch (e) {
        if (kDebugMode) debugPrint('[AdsCoordinator] Interstitial show exception: $e');
        showGuard?.cancel();
        _onFullscreenClosed();
        ad.dispose();
        finish();
        if (preloadEnabled) unawaited(_warmInterstitial());
      }
    }
  }

  Future<void> _loadAndShowClickAdOnDemand({
    required BuildContext context,
    required bool useRewardedInter,
    required String unitId,
    required String placement,
    VoidCallback? onContinue,
  }) async {
    if (!_sdkReadySignal.isCompleted) {
      try {
        await onSdkReady.timeout(const Duration(seconds: 4));
      } catch (_) {}
    }

    if (!context.mounted) {
      _evaluatingClickAd = false;
      onContinue?.call();
      return;
    }

    bool dialogOpen = true;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      barrierColor: Colors.black.withValues(alpha: 0.45),
      builder: (_) => const PopScope(
        canPop: false,
        child: _SponsorLoaderDialog(
          heading: "LOADING...",
          detail: "Preparing your next screen...",
        ),
      ),
    ).whenComplete(() => dialogOpen = false);

    void closeDialog() {
      if (dialogOpen && context.mounted) {
        dialogOpen = false;
        try {
          Navigator.of(context, rootNavigator: true).pop();
        } catch (_) {}
      }
    }

    try {
      if (useRewardedInter) {
        await _attemptRewardedInterstitialAd(
          unitId: unitId,
          slot: placement,
          onBeforeShow: closeDialog,
        );
      } else {
        await _attemptInterstitialAd(
          unitId: unitId,
          slot: placement,
          onBeforeShow: closeDialog,
        );
      }
    } catch (_) {
    } finally {
      closeDialog();
      _evaluatingClickAd = false;
      onContinue?.call();
    }
  }

  Future<void> runCycleStartSponsorAd({
    required BuildContext context,
    required String ticker,
    required VoidCallback onRewardGranted,
  }) async {
    final isVip = await SessionStore.readAdFreeStatus();
    if (!context.mounted) return;
    if (isVip || !_canRequestAds || !adsEnabled || !isSlotEnabled('rewarded_mining')) {
      onRewardGranted();
      return;
    }

    final bool hasTestOverride = rewardedAdAttemptOverride != null ||
        rewardedInterAttemptOverride != null ||
        interstitialAttemptOverride != null;
    if (_remoteSettings.isEmpty && !hasTestOverride) {
      await fetchRemoteConfig();
      if (!context.mounted) return;
    }

    await _showRewardedWithFallbackChain(
      context: context,
      rewardedUnitId: resolveAssetStartRewardUnit(ticker),
      heading: "ACTIVATING $ticker NODE",
      detail: "Loading sponsor video to launch your $ticker cloud cycle...",
      abortedNotice: "Sponsor video closed early. $ticker cycle was not started.",
      slot: 'start_mining_$ticker',
      onEarned: onRewardGranted,
    );
  }

  Future<void> runTurboBoostSponsorAd({
    required BuildContext context,
    required String ticker,
    required VoidCallback onRewardGranted,
  }) async {
    if (!context.mounted) return;
    // 2x Turbo Boost always shows sponsor ads with the Rewarded -> Rewarded Interstitial
    // -> Interstitial -> proceed fallback chain, even for Ad-Free VIP users.
    if (!_canRequestAds || !adsEnabled || !isSlotEnabled('rewarded_boost')) {
      onRewardGranted();
      return;
    }

    final bool hasTestOverride = rewardedAdAttemptOverride != null ||
        rewardedInterAttemptOverride != null ||
        interstitialAttemptOverride != null;
    if (_remoteSettings.isEmpty && !hasTestOverride) {
      await fetchRemoteConfig();
      if (!context.mounted) return;
    }

    await _showRewardedWithFallbackChain(
      context: context,
      rewardedUnitId: resolveAssetBoostRewardUnit(ticker),
      heading: "CHARGING 2X TURBO",
      detail: "Loading sponsor video to double $ticker speed for 1 hour...",
      abortedNotice: "Sponsor video closed early. 2x Turbo boost was not applied.",
      slot: 'boost_2x_$ticker',
      onEarned: onRewardGranted,
    );
  }

  Future<void> _showRewardedWithFallbackChain({
    required BuildContext context,
    required String rewardedUnitId,
    required String heading,
    required String detail,
    required String abortedNotice,
    required String slot,
    required VoidCallback onEarned,
  }) async {
    final rewardedInterUnitId =
        isSlotEnabled('rewarded_interstitial') ? resolveRewardedInterUnit() : '';
    final interstitialUnitId =
        isSlotEnabled('interstitial') ? resolveInterstitialUnit() : '';

    // If no ad unit IDs are configured in Admin Panel for any step of the chain,
    // proceed directly without blocking the user.
    if (rewardedUnitId.isEmpty && rewardedInterUnitId.isEmpty && interstitialUnitId.isEmpty) {
      onEarned();
      return;
    }

    final bool hasTestOverride = rewardedAdAttemptOverride != null ||
        rewardedInterAttemptOverride != null ||
        interstitialAttemptOverride != null;

    bool modalVisible = false;
    final rootNav = Navigator.of(context, rootNavigator: true);

    void showLoader() {
      if (modalVisible || !context.mounted) return;
      modalVisible = true;
      showDialog<void>(
        context: context,
        useRootNavigator: true,
        barrierDismissible: false,
        barrierColor: Colors.black54,
        builder: (_) => _SponsorLoaderDialog(heading: heading, detail: detail),
      ).then((_) => modalVisible = false);
    }

    void dismissLoader() {
      if (!modalVisible) return;
      modalVisible = false;
      try {
        if (context.mounted && rootNav.canPop()) {
          rootNav.pop();
        }
      } catch (_) {}
    }

    try {
      showLoader();

      if (!hasTestOverride && !_sdkReadySignal.isCompleted) {
        try {
          await onSdkReady.timeout(const Duration(seconds: 3));
        } catch (_) {}
      }

      // 1) Primary: Coin-specific Rewarded Ad
      if (rewardedUnitId.isNotEmpty) {
        final step1 = rewardedAdAttemptOverride != null
            ? await rewardedAdAttemptOverride!(rewardedUnitId, slot)
            : await _attemptRewardedAd(
                unitId: rewardedUnitId,
                slot: slot,
                onBeforeShow: dismissLoader,
              );
        if (step1 == RewardedAdAttemptOutcome.earned) {
          dismissLoader();
          onEarned();
          return;
        }
        if (step1 == RewardedAdAttemptOutcome.dismissedEarly) {
          dismissLoader();
          _showAbortedToast(abortedNotice);
          return;
        }
      }

      // 2) Fallback #1: Rewarded Interstitial Ad
      if (rewardedInterUnitId.isNotEmpty) {
        showLoader();
        final step2 = rewardedInterAttemptOverride != null
            ? await rewardedInterAttemptOverride!(rewardedInterUnitId, slot)
            : await _attemptRewardedInterstitialAd(
                unitId: rewardedInterUnitId,
                slot: slot,
                onBeforeShow: dismissLoader,
              );
        if (step2 == RewardedAdAttemptOutcome.earned) {
          dismissLoader();
          onEarned();
          return;
        }
        if (step2 == RewardedAdAttemptOutcome.dismissedEarly) {
          dismissLoader();
          _showAbortedToast(abortedNotice);
          return;
        }
      }

      // 3) Fallback #2: Standard Interstitial Ad
      if (interstitialUnitId.isNotEmpty) {
        showLoader();
        final step3 = interstitialAttemptOverride != null
            ? await interstitialAttemptOverride!(interstitialUnitId, slot)
            : await _attemptInterstitialAd(
                unitId: interstitialUnitId,
                slot: slot,
                onBeforeShow: dismissLoader,
              );
        if (step3 == RewardedAdAttemptOutcome.earned) {
          dismissLoader();
          onEarned();
          return;
        }
      }

      // 4) All ad stages failed or had no fill -> proceed cleanly (start mining / apply boost)
      dismissLoader();
      onEarned();
    } finally {
      dismissLoader();
    }
  }

  void _showAbortedToast(String message) {
    try {
      Fluttertoast.showToast(
        msg: message,
        backgroundColor: PaletteTokens.crimson,
        textColor: Colors.white,
      );
    } catch (_) {}
  }

  Future<RewardedAdAttemptOutcome> _attemptRewardedAd({
    required String unitId,
    required String slot,
    required VoidCallback onBeforeShow,
  }) {
    final completer = Completer<RewardedAdAttemptOutcome>();
    bool done = false;
    bool earned = false;
    Timer? watchdog;
    Timer? showGuard;

    void finish(RewardedAdAttemptOutcome outcome) {
      if (done) return;
      done = true;
      watchdog?.cancel();
      showGuard?.cancel();
      if (!completer.isCompleted) completer.complete(outcome);
    }

    watchdog = Timer(const Duration(seconds: 8), () => finish(RewardedAdAttemptOutcome.failed));

    RewardedAd.load(
      adUnitId: unitId,
      request: const AdRequest(),
      rewardedAdLoadCallback: RewardedAdLoadCallback(
        onAdLoaded: (ad) {
          watchdog?.cancel();
          if (done) {
            ad.dispose();
            return;
          }
          onBeforeShow();
          _onFullscreenOpened();
          _wireRevenueCallback(ad, 'rewarded', slot);
          showGuard = Timer(const Duration(seconds: 6), () {
            if (done) return;
            _onFullscreenClosed();
            ad.dispose();
            finish(earned ? RewardedAdAttemptOutcome.earned : RewardedAdAttemptOutcome.failed);
          });

          ad.fullScreenContentCallback = FullScreenContentCallback(
            onAdShowedFullScreenContent: (_) {
              showGuard?.cancel();
              _onFullscreenOpened();
              TelemetryTracker.shared.recordAdImpression(adFormat: 'rewarded', placement: slot);
            },
            onAdDismissedFullScreenContent: (ad) {
              showGuard?.cancel();
              _onFullscreenClosed();
              ad.dispose();
              finish(
                earned ? RewardedAdAttemptOutcome.earned : RewardedAdAttemptOutcome.dismissedEarly,
              );
            },
            onAdFailedToShowFullScreenContent: (ad, _) {
              showGuard?.cancel();
              _onFullscreenClosed();
              ad.dispose();
              finish(earned ? RewardedAdAttemptOutcome.earned : RewardedAdAttemptOutcome.failed);
            },
          );

          try {
            ad.show(onUserEarnedReward: (_, reward) {
              earned = true;
              TelemetryTracker.shared.recordRewardCompleted(
                rewardType: reward.type.isNotEmpty ? reward.type : slot,
                amount: reward.amount,
                placement: slot,
              );
            });
          } catch (_) {
            showGuard?.cancel();
            _onFullscreenClosed();
            ad.dispose();
            finish(RewardedAdAttemptOutcome.failed);
          }
        },
        onAdFailedToLoad: (_) => finish(RewardedAdAttemptOutcome.failed),
      ),
    );

    return completer.future;
  }

  Future<RewardedAdAttemptOutcome> _attemptRewardedInterstitialAd({
    required String unitId,
    required String slot,
    required VoidCallback onBeforeShow,
  }) {
    final completer = Completer<RewardedAdAttemptOutcome>();
    bool done = false;
    bool earned = false;
    Timer? watchdog;
    Timer? showGuard;

    void finish(RewardedAdAttemptOutcome outcome) {
      if (done) return;
      done = true;
      watchdog?.cancel();
      showGuard?.cancel();
      if (!completer.isCompleted) completer.complete(outcome);
    }

    void presentAd(RewardedInterstitialAd ad) {
      watchdog?.cancel();
      if (done) {
        ad.dispose();
        return;
      }
      onBeforeShow();
      _onFullscreenOpened();
      _wireRevenueCallback(ad, 'rewarded_interstitial', slot);
      showGuard = Timer(const Duration(seconds: 6), () {
        if (done) return;
        _onFullscreenClosed();
        ad.dispose();
        finish(earned ? RewardedAdAttemptOutcome.earned : RewardedAdAttemptOutcome.failed);
      });

      ad.fullScreenContentCallback = FullScreenContentCallback(
        onAdShowedFullScreenContent: (_) {
          showGuard?.cancel();
          _onFullscreenOpened();
          TelemetryTracker.shared
              .recordAdImpression(adFormat: 'rewarded_interstitial', placement: slot);
        },
        onAdDismissedFullScreenContent: (ad) {
          showGuard?.cancel();
          _onFullscreenClosed();
          ad.dispose();
          if (preloadEnabled && useRewardedInterstitial) _warmRewardedInter();
          finish(
            earned ? RewardedAdAttemptOutcome.earned : RewardedAdAttemptOutcome.dismissedEarly,
          );
        },
        onAdFailedToShowFullScreenContent: (ad, _) {
          showGuard?.cancel();
          _onFullscreenClosed();
          ad.dispose();
          finish(earned ? RewardedAdAttemptOutcome.earned : RewardedAdAttemptOutcome.failed);
        },
      );

      try {
        ad.show(onUserEarnedReward: (_, reward) {
          earned = true;
          TelemetryTracker.shared.recordRewardCompleted(
            rewardType: reward.type.isNotEmpty ? reward.type : slot,
            amount: reward.amount,
            placement: slot,
          );
        });
      } catch (_) {
        showGuard?.cancel();
        _onFullscreenClosed();
        ad.dispose();
        finish(RewardedAdAttemptOutcome.failed);
      }
    }

    if (_cachedRewardedInter != null && _cachedRewardedInter!.adUnitId == unitId) {
      final ad = _cachedRewardedInter!;
      _cachedRewardedInter = null;
      presentAd(ad);
      return completer.future;
    }

    watchdog = Timer(const Duration(seconds: 8), () => finish(RewardedAdAttemptOutcome.failed));

    RewardedInterstitialAd.load(
      adUnitId: unitId,
      request: const AdRequest(),
      rewardedInterstitialAdLoadCallback: RewardedInterstitialAdLoadCallback(
        onAdLoaded: presentAd,
        onAdFailedToLoad: (_) => finish(RewardedAdAttemptOutcome.failed),
      ),
    );

    return completer.future;
  }

  Future<RewardedAdAttemptOutcome> _attemptInterstitialAd({
    required String unitId,
    required String slot,
    required VoidCallback onBeforeShow,
  }) {
    final completer = Completer<RewardedAdAttemptOutcome>();
    bool done = false;
    Timer? watchdog;
    Timer? showGuard;

    void finish(RewardedAdAttemptOutcome outcome) {
      if (done) return;
      done = true;
      watchdog?.cancel();
      showGuard?.cancel();
      if (!completer.isCompleted) completer.complete(outcome);
    }

    void presentAd(InterstitialAd ad) {
      watchdog?.cancel();
      if (done) {
        ad.dispose();
        return;
      }
      onBeforeShow();
      _onFullscreenOpened();
      _wireRevenueCallback(ad, 'interstitial', slot);
      showGuard = Timer(const Duration(seconds: 6), () {
        if (done) return;
        _onFullscreenClosed();
        ad.dispose();
        finish(RewardedAdAttemptOutcome.failed);
      });

      ad.fullScreenContentCallback = FullScreenContentCallback(
        onAdShowedFullScreenContent: (_) {
          showGuard?.cancel();
          _onFullscreenOpened();
          TelemetryTracker.shared.recordAdImpression(adFormat: 'interstitial', placement: slot);
        },
        onAdDismissedFullScreenContent: (ad) {
          showGuard?.cancel();
          _onFullscreenClosed();
          ad.dispose();
          if (preloadEnabled && !useRewardedInterstitial) _warmInterstitial();
          finish(RewardedAdAttemptOutcome.earned);
        },
        onAdFailedToShowFullScreenContent: (ad, _) {
          showGuard?.cancel();
          _onFullscreenClosed();
          ad.dispose();
          finish(RewardedAdAttemptOutcome.failed);
        },
      );

      try {
        ad.show();
      } catch (_) {
        showGuard?.cancel();
        _onFullscreenClosed();
        ad.dispose();
        finish(RewardedAdAttemptOutcome.failed);
      }
    }

    if (_cachedInterstitial != null && _cachedInterstitial!.adUnitId == unitId) {
      final ad = _cachedInterstitial!;
      _cachedInterstitial = null;
      presentAd(ad);
      return completer.future;
    }

    watchdog = Timer(const Duration(seconds: 8), () => finish(RewardedAdAttemptOutcome.failed));

    InterstitialAd.load(
      adUnitId: unitId,
      request: const AdRequest(),
      adLoadCallback: InterstitialAdLoadCallback(
        onAdLoaded: presentAd,
        onAdFailedToLoad: (_) => finish(RewardedAdAttemptOutcome.failed),
      ),
    );

    return completer.future;
  }
}

class _SponsorLoaderDialog extends StatelessWidget {
  final String heading;
  final String detail;

  const _SponsorLoaderDialog({required this.heading, required this.detail});

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 32),
      child: Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: PaletteTokens.card,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: PaletteTokens.outline),
          boxShadow: const [
            BoxShadow(
              color: PaletteTokens.shadowViolet,
              blurRadius: 28,
              offset: Offset(0, 10),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 58,
              height: 58,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: PaletteTokens.violetTint,
              ),
              child: const Stack(
                alignment: Alignment.center,
                children: [
                  SizedBox(
                    width: 44,
                    height: 44,
                    child: CircularProgressIndicator(
                      strokeWidth: 3.2,
                      valueColor: AlwaysStoppedAnimation<Color>(PaletteTokens.brandViolet),
                      backgroundColor: PaletteTokens.outline,
                    ),
                  ),
                  Icon(Icons.flash_on_rounded, color: PaletteTokens.solarOrange, size: 22),
                ],
              ),
            ),
            const SizedBox(height: 18),
            Text(
              heading,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: PaletteTokens.inkPrimary,
                fontSize: 14,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.6,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              detail,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: PaletteTokens.inkSecondary,
                fontSize: 12,
                height: 1.4,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
