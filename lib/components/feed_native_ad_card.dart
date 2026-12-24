import 'dart:io';
import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import '../config/palette_tokens.dart';
import '../data/local/session_store.dart';
import '../engine/ads_coordinator.dart';
import '../engine/telemetry_tracker.dart';

class FeedNativeAdCard extends StatefulWidget {
  final String pageKey;
  final double? height;
  final bool compact;
  final EdgeInsetsGeometry? margin;

  const FeedNativeAdCard({
    super.key,
    required this.pageKey,
    this.height,
    this.compact = true,
    this.margin,
  });

  @override
  State<FeedNativeAdCard> createState() => _FeedNativeAdCardState();
}

class _FeedNativeAdCardState extends State<FeedNativeAdCard> {
  NativeAd? _nativeAd;
  bool _loaded = false;
  bool _loading = false;
  String? _loadedUnitId;
  String? _requestedUnitId;

  /// Custom native ad factory XIBs (`mcCompactNative` / `mcFeaturedNative`) are
  /// registered on Android only for now; guard iOS cleanly so enabling iOS ads
  /// never crashes with a missing NativeAdFactory exception.
  static bool get _platformSupportsNativeFactory => !Platform.isIOS;

  @override
  void initState() {
    super.initState();
    if (!_platformSupportsNativeFactory) return;
    SessionStore.adFreeState.addListener(_onAdStateChanged);
    SessionStore.guestModeState.addListener(_onAdStateChanged);
    AdsCoordinator.configVersionNotifier.addListener(_onAdStateChanged);
    _fetchNativeAd();
  }

  @override
  void didUpdateWidget(covariant FeedNativeAdCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_platformSupportsNativeFactory) return;
    if (oldWidget.pageKey != widget.pageKey || oldWidget.compact != widget.compact) {
      _fetchNativeAd();
    }
  }

  void _onAdStateChanged() {
    final shouldShow = !AdsCoordinator.shared.isAdsSuppressedForSession &&
        AdsCoordinator.shared.canRequestAds &&
        AdsCoordinator.shared.adsEnabled &&
        AdsCoordinator.shared.isSlotEnabled('native_ad');

    if (!shouldShow) {
      _nativeAd?.dispose();
      _nativeAd = null;
      _loadedUnitId = null;
      _requestedUnitId = null;
      _loading = false;
      if (mounted) setState(() => _loaded = false);
      return;
    }

    final nextUnit = AdsCoordinator.shared.resolveNativeUnit(widget.pageKey);
    if (nextUnit.isEmpty) {
      _nativeAd?.dispose();
      _nativeAd = null;
      _loadedUnitId = null;
      _requestedUnitId = null;
      _loading = false;
      if (mounted) setState(() => _loaded = false);
      return;
    }
    if (_loading && _requestedUnitId == nextUnit) return;
    if (_nativeAd == null || _loadedUnitId != nextUnit) {
      _fetchNativeAd();
    }
  }

  Future<void> _fetchNativeAd() async {
    if (AdsCoordinator.shared.isAdsSuppressedForSession ||
        !AdsCoordinator.shared.canRequestAds ||
        !AdsCoordinator.shared.adsEnabled ||
        !AdsCoordinator.shared.isSlotEnabled('native_ad')) {
      return;
    }

    if (AdsCoordinator.shared.isBooted && !AdsCoordinator.shared.isSdkReady) {
      await AdsCoordinator.shared.onSdkReady;
    }
    if (!mounted || AdsCoordinator.shared.isAdsSuppressedForSession || !AdsCoordinator.shared.canRequestAds) return;

    final unit = AdsCoordinator.shared.resolveNativeUnit(widget.pageKey);
    if (unit.isEmpty) return;
    if (_loading && _requestedUnitId == unit) return;

    final rendererId = widget.compact ? 'mcCompactNative' : 'mcFeaturedNative';

    final previous = _nativeAd;
    _nativeAd = null;
    _loadedUnitId = null;
    _requestedUnitId = unit;
    _loading = true;
    if (mounted && _loaded) setState(() => _loaded = false);
    previous?.dispose();

    final adInstance = NativeAd(
      adUnitId: unit,
      factoryId: rendererId,
      request: const AdRequest(),
      listener: NativeAdListener(
        onAdLoaded: (ad) {
          if (!mounted || AdsCoordinator.shared.isAdsSuppressedForSession || !identical(ad, _nativeAd)) {
            ad.dispose();
            return;
          }
          _loading = false;
          setState(() {
            _nativeAd = ad as NativeAd;
            _loadedUnitId = unit;
            _loaded = true;
          });
        },
        onAdFailedToLoad: (ad, _) {
          ad.dispose();
          if (identical(_nativeAd, ad)) {
            _nativeAd = null;
            _loading = false;
            _requestedUnitId = null;
          }
          if (mounted) {
            setState(() {
              _loaded = false;
            });
          }
        },
        onAdImpression: (_) {
          TelemetryTracker.shared.recordAdImpression(
            adFormat: 'native',
            placement: widget.pageKey,
          );
        },
        onPaidEvent: (ad, micros, precision, iso) {
          final network = ad.responseInfo?.loadedAdapterResponseInfo?.adSourceName;
          TelemetryTracker.shared.recordAdRevenue(
            value: micros / 1000000.0,
            currency: iso,
            adFormat: 'native',
            adUnitId: unit,
            placement: widget.pageKey,
            precision: precision.name.toUpperCase(),
            adSource: network,
          );
        },
      ),
    );

    _nativeAd = adInstance;
    await adInstance.load();
  }

  @override
  void dispose() {
    SessionStore.adFreeState.removeListener(_onAdStateChanged);
    SessionStore.guestModeState.removeListener(_onAdStateChanged);
    AdsCoordinator.configVersionNotifier.removeListener(_onAdStateChanged);
    _nativeAd?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_platformSupportsNativeFactory) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: Listenable.merge([
        SessionStore.adFreeState,
        SessionStore.guestModeState,
        AdsCoordinator.configVersionNotifier,
      ]),
      builder: (_, _) {
        if (AdsCoordinator.shared.isAdsSuppressedForSession ||
            !AdsCoordinator.shared.canRequestAds ||
            !AdsCoordinator.shared.adsEnabled ||
            !AdsCoordinator.shared.isSlotEnabled('native_ad') ||
            !_loaded ||
            _nativeAd == null) {
          return const SizedBox.shrink();
        }

        final boxHeight = widget.height ?? (widget.compact ? 66.0 : 316.0);
        return RepaintBoundary(
          child: Container(
            width: double.infinity,
            height: boxHeight,
            margin: widget.margin ?? const EdgeInsets.symmetric(vertical: 8),
            decoration: BoxDecoration(
              color: PaletteTokens.card,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: PaletteTokens.outline),
            ),
            child: AdWidget(key: ValueKey(_nativeAd), ad: _nativeAd!),
          ),
        );
      },
    );
  }
}
