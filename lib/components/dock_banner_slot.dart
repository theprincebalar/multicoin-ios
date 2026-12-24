import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import '../config/palette_tokens.dart';
import '../data/local/session_store.dart';
import '../engine/ads_coordinator.dart';
import '../engine/telemetry_tracker.dart';

class DockBannerSlot extends StatefulWidget {
  final String pageKey;
  final EdgeInsetsGeometry margin;

  const DockBannerSlot({
    super.key,
    required this.pageKey,
    this.margin = EdgeInsets.zero,
  });

  @override
  State<DockBannerSlot> createState() => _DockBannerSlotState();
}

class _DockBannerSlotState extends State<DockBannerSlot> {
  BannerAd? _banner;
  bool _ready = false;
  bool _loading = false;
  Orientation? _orientation;
  String? _loadedUnitId;
  String? _requestedUnitId;
  int _requestSeq = 0;

  @override
  void initState() {
    super.initState();
    SessionStore.adFreeState.addListener(_onAdStateChanged);
    SessionStore.guestModeState.addListener(_onAdStateChanged);
    AdsCoordinator.configVersionNotifier.addListener(_onAdStateChanged);
  }

  void _onAdStateChanged() {
    final shouldShow = !AdsCoordinator.shared.isAdsSuppressedForSession &&
        AdsCoordinator.shared.canRequestAds &&
        AdsCoordinator.shared.adsEnabled &&
        AdsCoordinator.shared.isSlotEnabled('adaptive_banner');

    if (!shouldShow) {
      _requestSeq++;
      _banner?.dispose();
      _banner = null;
      _loadedUnitId = null;
      _requestedUnitId = null;
      _loading = false;
      if (mounted) setState(() => _ready = false);
      return;
    }

    final nextUnit = AdsCoordinator.shared.resolveBannerUnit(widget.pageKey);
    if (nextUnit.isEmpty) {
      _requestSeq++;
      _banner?.dispose();
      _banner = null;
      _loadedUnitId = null;
      _requestedUnitId = null;
      _loading = false;
      if (mounted) setState(() => _ready = false);
      return;
    }
    if (_loading && _requestedUnitId == nextUnit) return;
    if (_banner == null || _loadedUnitId != nextUnit) {
      _requestBanner();
    }
  }

  @override
  void didUpdateWidget(covariant DockBannerSlot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pageKey != widget.pageKey) {
      final prev = AdsCoordinator.shared.resolveBannerUnit(oldWidget.pageKey);
      final next = AdsCoordinator.shared.resolveBannerUnit(widget.pageKey);
      if (prev != next) _requestBanner();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final orient = MediaQuery.of(context).orientation;
    if (_orientation != orient) {
      _orientation = orient;
      _requestBanner();
    }
  }

  Future<void> _requestBanner() async {
    if (AdsCoordinator.shared.isAdsSuppressedForSession ||
        !AdsCoordinator.shared.canRequestAds ||
        !AdsCoordinator.shared.adsEnabled ||
        !AdsCoordinator.shared.isSlotEnabled('adaptive_banner')) {
      return;
    }

    final int seq = ++_requestSeq;

    if (AdsCoordinator.shared.isBooted && !AdsCoordinator.shared.isSdkReady) {
      await AdsCoordinator.shared.onSdkReady;
    }
    if (!mounted ||
        seq != _requestSeq ||
        AdsCoordinator.shared.isAdsSuppressedForSession ||
        !AdsCoordinator.shared.canRequestAds) {
      return;
    }

    final unit = AdsCoordinator.shared.resolveBannerUnit(widget.pageKey);
    if (unit.isEmpty) return;
    if (_loading && _requestedUnitId == unit) return;
    _loading = true;
    _requestedUnitId = unit;

    final width = MediaQuery.of(context).size.width.truncate();
    if (width <= 0) {
      _loading = false;
      _requestedUnitId = null;
      return;
    }

    final orientation = MediaQuery.of(context).orientation;
    AdSize adSize = AdSize.banner;
    try {
      // ignore: deprecated_member_use
      final adaptive = await AdSize.getCurrentOrientationAnchoredAdaptiveBannerAdSize(width);
      if (adaptive != null) adSize = adaptive;
    } catch (_) {
      final alt = await AdSize.getLargeAnchoredAdaptiveBannerAdSizeWithOrientation(
        orientation,
        width,
      );
      if (alt != null) adSize = alt;
    }

    if (!mounted || seq != _requestSeq || AdsCoordinator.shared.isAdsSuppressedForSession) {
      if (seq == _requestSeq) {
        _loading = false;
        _requestedUnitId = null;
      }
      return;
    }

    final banner = BannerAd(
      adUnitId: unit,
      size: adSize,
      request: const AdRequest(),
      listener: BannerAdListener(
        onAdLoaded: (ad) {
          if (!mounted || seq != _requestSeq || AdsCoordinator.shared.isAdsSuppressedForSession) {
            ad.dispose();
            return;
          }
          _loading = false;
          final previous = _banner;
          setState(() {
            _banner = ad as BannerAd;
            _loadedUnitId = unit;
            _ready = true;
          });
          previous?.dispose();
        },
        onAdFailedToLoad: (ad, _) {
          ad.dispose();
          if (seq == _requestSeq) {
            _loading = false;
            _requestedUnitId = null;
          }
          if (mounted && seq == _requestSeq && _banner == null) setState(() => _ready = false);
        },
        onAdImpression: (_) {
          TelemetryTracker.shared.recordAdImpression(
            adFormat: 'banner',
            placement: widget.pageKey,
          );
        },
        onPaidEvent: (ad, micros, precision, iso) {
          final network = ad.responseInfo?.loadedAdapterResponseInfo?.adSourceName;
          TelemetryTracker.shared.recordAdRevenue(
            value: micros / 1000000.0,
            currency: iso,
            adFormat: 'banner',
            adUnitId: unit,
            placement: widget.pageKey,
            precision: precision.name.toUpperCase(),
            adSource: network,
          );
        },
      ),
    );
    await banner.load();
  }

  @override
  void dispose() {
    _requestSeq++;
    SessionStore.adFreeState.removeListener(_onAdStateChanged);
    SessionStore.guestModeState.removeListener(_onAdStateChanged);
    AdsCoordinator.configVersionNotifier.removeListener(_onAdStateChanged);
    _banner?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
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
            !AdsCoordinator.shared.isSlotEnabled('adaptive_banner') ||
            !_ready ||
            _banner == null) {
          return const SizedBox.shrink();
        }

        final h = _banner!.size.height.toDouble();
        return RepaintBoundary(
          child: Container(
            width: double.infinity,
            height: h,
            margin: widget.margin,
            alignment: Alignment.center,
            color: PaletteTokens.card,
            child: SizedBox(
              width: double.infinity,
              height: h,
              child: AdWidget(key: ValueKey(_banner), ad: _banner!),
            ),
          ),
        );
      },
    );
  }
}
