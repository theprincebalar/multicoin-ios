import 'package:flutter/material.dart';
import '../../components/feed_native_ad_card.dart';
import '../../components/gradient_cta_button.dart';
import '../../components/responsive_frame.dart';
import '../../components/sign_in_required_dialog.dart';
import '../../components/surface_panel.dart';
import '../../config/brand_copy.dart';
import '../../config/palette_tokens.dart';
import '../../data/remote/endpoint_registry.dart';
import '../../data/remote/http_gateway.dart';
import '../../engine/ads_coordinator.dart';
import '../../engine/billing_controller.dart';
import '../../engine/telemetry_tracker.dart';
import 'rig_overview_page.dart';

class RigStorePage extends StatefulWidget {
  final bool isGuest;
  final VoidCallback? onRequireSignIn;

  const RigStorePage({
    super.key,
    this.isGuest = false,
    this.onRequireSignIn,
  });

  @override
  State<RigStorePage> createState() => _RigStorePageState();
}

class _RigStorePageState extends State<RigStorePage> {
  bool _loading = false;
  List<dynamic> _catalog = [];
  List<dynamic> _visibleUnits = [];
  String _activeFilter = "ALL";
  num _fleetSpeed = 5280;
  num _mySpeed = 36;

  static const List<String> _filters = ["ALL", "BTC", "USDT", "ETH", "LTC", "XMR"];
  final Set<String> _proAssets = {'LTC', 'XMR'};
  final Map<String, bool> _unlockedMap = {
    "BTC": true,
    "USDT": true,
    "ETH": true,
    "LTC": false,
    "XMR": false,
  };

  @override
  void initState() {
    super.initState();
    HttpGateway.assetUnlockSignal.addListener(_syncUnlockFlags);
    HttpGateway.dataSyncSignal.addListener(_onGlobalSync);
    _seedFallbackUnits();
    _filterUnits();
    if (!widget.isGuest) {
      _loadCatalog(silent: true);
    }
  }

  @override
  void dispose() {
    HttpGateway.assetUnlockSignal.removeListener(_syncUnlockFlags);
    HttpGateway.dataSyncSignal.removeListener(_onGlobalSync);
    super.dispose();
  }

  void _onGlobalSync() {
    if (!mounted) return;
    _syncUnlockFlags();
    _loadCatalog(bypassCache: true, silent: true);
  }

  void _syncUnlockFlags() {
    if (!mounted) return;
    setState(() {
      for (final s in HttpGateway.unlockedAssets) {
        _unlockedMap[s] = true;
      }
      for (final m in _catalog) {
        if (m is Map) {
          final sym = _extractTicker(m);
          if (HttpGateway.isAssetUnlocked(sym)) m['isCoinUnlocked'] = true;
        }
      }
      _filterUnits();
    });
  }

  String _fmt(num v) {
    final d = v.toDouble();
    return d == d.roundToDouble() ? d.toInt().toString() : d.toStringAsFixed(1);
  }

  String _extractTicker(dynamic unit) {
    final s = (unit['coinSymbol'] ?? '').toString().toUpperCase();
    if (s.isNotEmpty) return s;
    final name = (unit['name'] ?? '').toString().toUpperCase();
    for (final c in ["USDT", "BTC", "ETH", "LTC", "XMR"]) {
      if (name.contains("($c)") || name.contains(" $c")) return c;
    }
    return "BTC";
  }

  double _unlockCost(dynamic unit, String sym) {
    if (unit['unlockPrice'] is num && (unit['unlockPrice'] as num) > 0) {
      return (unit['unlockPrice'] as num).toDouble();
    }
    if (sym == "LTC") return 9.99;
    if (sym == "XMR") return 14.99;
    return 0.0;
  }

  bool _isLockedProUnit(dynamic unit) {
    final sym = _extractTicker(unit);
    if (sym == 'BTC' || sym == 'USDT' || sym == 'ETH') return false;
    if (HttpGateway.isAssetUnlocked(sym) || _unlockedMap[sym] == true) return false;
    final paid = (unit['coinType']?.toString().toLowerCase() == 'premium') ||
        _proAssets.contains(sym);
    if (!paid) return false;
    if (unit['isCoinUnlocked'] is bool) return !(unit['isCoinUnlocked'] as bool);
    return true;
  }

  Future<void> _loadCatalog({bool bypassCache = false, bool silent = false}) async {
    if (widget.isGuest) return;
    if (!silent && _catalog.isEmpty) setState(() => _loading = true);
    try {
      await HttpGateway.restoreUnlockedAssets();
      for (final s in HttpGateway.unlockedAssets) {
        _unlockedMap[s] = true;
      }

      final responses = await Future.wait([
        HttpGateway.postJson(
          EndpointRegistry.dashboardOverview,
          authenticated: true,
          notifyOnError: false,
          bypassCache: bypassCache,
        ),
        HttpGateway.postJson(
          EndpointRegistry.hardwareCatalog,
          authenticated: true,
          notifyOnError: false,
          bypassCache: bypassCache,
        ),
      ]);

      final home = responses[0];
      final catalogRes = responses[1];

      if (home != null && home['data'] is Map && home['data']['coins'] is List) {
        for (final c in (home['data']['coins'] as List)) {
          final sym = (c['symbol'] ?? '').toString().toUpperCase();
          final kind = (c['coinType'] ?? '').toString().toLowerCase();
          final paid = kind.isNotEmpty ? kind == 'premium' : (sym == 'LTC' || sym == 'XMR');
          if (sym.isEmpty) continue;
          if (paid) {
            _proAssets.add(sym);
          } else {
            _proAssets.remove(sym);
          }
          if (c['isUnlocked'] == true) {
            _unlockedMap[sym] = true;
            HttpGateway.unlockedAssets.add(sym);
          } else if (c['isUnlocked'] == false && paid && !HttpGateway.isAssetUnlocked(sym)) {
            _unlockedMap[sym] = false;
            HttpGateway.unlockedAssets.remove(sym);
          } else if (!paid) {
            _unlockedMap[sym] = true;
          }
        }
      }

      if (catalogRes != null && catalogRes['data'] != null) {
        final d = catalogRes['data'];
        List<dynamic> list = [];
        if (d is Map<String, dynamic>) {
          list = (d['miners'] ?? []) as List;
          _fleetSpeed = d['totalPH'] ?? _fleetSpeed;
          _mySpeed = d['userPH'] ?? _mySpeed;
        } else if (d is List) {
          list = d;
        }
        for (final m in list) {
          if (m is Map) {
            final sym = _extractTicker(m);
            final paid = (m['coinType']?.toString().toLowerCase() == 'premium') ||
                _proAssets.contains(sym);
            m['isCoinUnlocked'] =
                paid ? (_unlockedMap[sym] == true || HttpGateway.isAssetUnlocked(sym)) : true;
          }
        }
        if (mounted) {
          setState(() {
            _catalog = list;
            _filterUnits();
          });
          BillingController.shared
              .prefetchProducts(['unlock_coin_ltc', 'unlock_coin_xmr', 'unlock_coin_eth'])
              .then((_) {
            if (mounted) setState(() {});
          });
        }
      }
    } catch (_) {
      if (_catalog.isEmpty && mounted) {
        setState(() {
          _seedFallbackUnits();
          _filterUnits();
        });
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _seedFallbackUnits() {
    _catalog = [
      {
        "name": "Antminer T17e Cloud Node (BTC)",
        "coinSymbol": "BTC",
        "coinType": "free",
        "isCoinUnlocked": true,
        "basePointsPerHour": 60,
        "power": 2900,
        "efficiency": 48.0,
        "MinerType": "premium",
        "iconUrl": "uploads/machines/rig_1.png",
      },
      {
        "name": "Antminer S19j Pro+ (BTC)",
        "coinSymbol": "BTC",
        "coinType": "free",
        "isCoinUnlocked": true,
        "basePointsPerHour": 130,
        "power": 3355,
        "efficiency": 27.5,
        "MinerType": "premium",
        "iconUrl": "uploads/machines/rig_3.png",
      },
      {
        "name": "WhatsMiner M50S Pro (USDT)",
        "coinSymbol": "USDT",
        "coinType": "free",
        "isCoinUnlocked": true,
        "basePointsPerHour": 150,
        "power": 3300,
        "efficiency": 26.0,
        "MinerType": "premium",
        "iconUrl": "uploads/machines/rig_4.png",
      },
      {
        "name": "Antminer E9 Pro Cloud (ETH)",
        "coinSymbol": "ETH",
        "coinType": "free",
        "isCoinUnlocked": true,
        "basePointsPerHour": 165,
        "power": 3400,
        "efficiency": 24.0,
        "MinerType": "premium",
        "iconUrl": "uploads/machines/rig_5.png",
      },
      {
        "name": "Antminer L9 Hydro (LTC)",
        "coinSymbol": "LTC",
        "coinType": "premium",
        "unlockPrice": 9.99,
        "isCoinUnlocked": _unlockedMap["LTC"] ?? false,
        "basePointsPerHour": 500,
        "power": 5550,
        "efficiency": 13.0,
        "MinerType": "premium",
        "iconUrl": "uploads/machines/rig_8.png",
      },
      {
        "name": "Antminer S21 XP Hydro (XMR)",
        "coinSymbol": "XMR",
        "coinType": "premium",
        "unlockPrice": 14.99,
        "isCoinUnlocked": _unlockedMap["XMR"] ?? false,
        "basePointsPerHour": 540,
        "power": 5676,
        "efficiency": 12.0,
        "MinerType": "premium",
        "iconUrl": "uploads/machines/rig_7.png",
      },
    ];
  }

  void _filterUnits() {
    if (_activeFilter == "ALL") {
      _visibleUnits = List.from(_catalog);
    } else {
      _visibleUnits = _catalog.where((m) => _extractTicker(m) == _activeFilter).toList();
      if (_visibleUnits.isEmpty) _visibleUnits = List.from(_catalog);
    }
  }

  Future<bool> _unlockCoinBeforeInspect(dynamic unit) async {
    final sym = _extractTicker(unit);
    if (widget.isGuest) {
      await showSignInRequiredDialog(
        context,
        actionTitle: 'Sign In to Unlock $sym Hardware',
        actionMessage:
            'Sign in or create a free MultiCoin account to unlock $sym cloud rigs and save them to your fleet.',
        icon: Icons.memory_rounded,
        onSignIn: widget.onRequireSignIn,
      );
      return false;
    }
    if (sym == 'BTC' || sym == 'USDT' || sym == 'ETH') return true;
    if (!AdsCoordinator.shared.plansInStock) {
      await AdsCoordinator.showOutOfStockDialog(context);
      return false;
    }
    final sku = 'unlock_coin_${sym.toLowerCase()}';
    final bought = await BillingController.shared.checkoutSku(sku);
    if (!bought && !BillingController.shared.alreadyOwnedLastAttempt) {
      final err = BillingController.shared.lastFailureText;
      if (err != null && err.isNotEmpty) HttpGateway.showNotice(err);
      return false;
    }

    final coinVal = unit['coinId'] is Map
        ? (unit['coinId']['_id'] ?? '').toString()
        : (unit['coinId'] ?? '').toString();
    final txId = BillingController.shared.recentOrderId;

    final res = await HttpGateway.postJson(
      EndpointRegistry.unlockAsset,
      payload: {
        if (coinVal.isNotEmpty) 'coinId': coinVal,
        'coinSymbol': sym,
        if (!bought && BillingController.shared.alreadyOwnedLastAttempt) 'isSync': true,
        if (txId != null && txId.isNotEmpty) 'transactionId': txId,
      },
      authenticated: true,
      notifyOnError: false,
    );
    if (res == null || res['ResponseCode'] != 1) {
      BillingController.shared.discardPendingMetrics();
      HttpGateway.showNotice(
        (res?['ResponseMsg'] ??
                res?['ResponseMessage'] ??
                res?['message'] ??
                'Verification failed. Please check your connection and try again.')
            .toString(),
      );
      return false;
    }
    final data = res['data'] is Map ? res['data'] as Map : null;
    await BillingController.shared.flushVerifiedPurchaseMetrics(
      isSandbox: data?['isSandbox'] == true,
      confirmedOrderId: data?['transactionId']?.toString(),
    );

    await HttpGateway.unlockAssetLocally(sym);
    TelemetryTracker.shared.recordAssetUnlocked(
      asset: sym,
      price: _unlockCost(unit, sym),
      currency: BillingController.shared.currencyCode.value,
    );
    if (mounted) {
      setState(() {
        _unlockedMap[sym] = true;
        for (final m in _catalog) {
          if (m is Map && _extractTicker(m) == sym) m['isCoinUnlocked'] = true;
        }
        _filterUnits();
      });
    }
    return true;
  }

  Future<void> _openUnit(dynamic unit) async {
    if (_isLockedProUnit(unit)) {
      final ok = await _unlockCoinBeforeInspect(unit);
      if (!ok || !mounted) return;
    }

    final unitMap = unit is Map<String, dynamic> ? unit : Map<String, dynamic>.from(unit as Map);
    unitMap['isCoinUnlocked'] = true;

    AdsCoordinator.shared.registerActionTap(
      context: context,
      placement: 'rig_open',
      onContinue: () async {
        if (!mounted) return;
        final bought = await Navigator.push<bool>(
          context,
          MaterialPageRoute(
            builder: (_) => RigOverviewPage(
              unit: unitMap,
              isGuest: widget.isGuest,
              onRequireSignIn: widget.onRequireSignIn,
            ),
          ),
        );
        if (bought == true && mounted) {
          final num spd = (unitMap['basePointsPerHour'] is num) ? unitMap['basePointsPerHour'] : 60;
          setState(() {
            _mySpeed += spd;
            if (unit is Map) unit['isPurchased'] = true;
            _filterUnits();
          });
          HttpGateway.broadcastStateRefresh();
          _loadCatalog(bypassCache: true, silent: true);
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final totalItems = _visibleUnits.length >= 2 ? _visibleUnits.length + 1 : _visibleUnits.length;

    return _loading && _catalog.isEmpty
        ? const Center(child: CircularProgressIndicator(color: PaletteTokens.brandViolet))
        : LayoutBuilder(
            builder: (context, constraints) {
              final isTablet = ResponsiveLayout.isTabletWidth(constraints.maxWidth);
              final pairedRows = (_visibleUnits.length / 2).ceil();

              return ResponsiveCenterBox(
                maxWidth: 1080,
                child: RefreshIndicator(
                  onRefresh: () => _loadCatalog(bypassCache: true),
                  color: PaletteTokens.brandViolet,
                  child: CustomScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    slivers: [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                  sliver: SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Plum-Indigo Fleet Banner
                        Container(
                          padding: const EdgeInsets.all(18),
                          decoration: BoxDecoration(
                            gradient: PaletteTokens.heroGradient,
                            borderRadius: BorderRadius.circular(22),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                BrandCopy.storeHeading,
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 18,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                              const SizedBox(height: 4),
                              const Text(
                                BrandCopy.storeLead,
                                style: TextStyle(
                                  color: PaletteTokens.inkOnDarkMuted,
                                  fontSize: 12,
                                ),
                              ),
                              const SizedBox(height: 14),
                              Row(
                                children: [
                                  Expanded(
                                    child: _bannerStat(
                                      "YOUR SPEED",
                                      "${_fmt(_mySpeed)} TH/s",
                                      PaletteTokens.jadeBright,
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: _bannerStat(
                                      "GLOBAL FLEET",
                                      "${_fmt(_fleetSpeed)} TH/s",
                                      PaletteTokens.solarAmber,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),

                        // Filter Chips
                        SizedBox(
                          height: 38,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            itemCount: _filters.length,
                            separatorBuilder: (_, _) => const SizedBox(width: 8),
                            itemBuilder: (_, idx) {
                              final label = _filters[idx];
                              final active = label == _activeFilter;
                              return GestureDetector(
                                onTap: () {
                                  if (_activeFilter == label) return;
                                  AdsCoordinator.shared.registerActionTap(
                                    context: context,
                                    placement: 'rig_filter',
                                    onContinue: () {
                                      if (!mounted) return;
                                      setState(() {
                                        _activeFilter = label;
                                        _filterUnits();
                                      });
                                      TelemetryTracker.shared.recordRigFilterChanged(label);
                                    },
                                  );
                                },
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 160),
                                  padding: const EdgeInsets.symmetric(horizontal: 16),
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: active
                                        ? PaletteTokens.brandViolet
                                        : PaletteTokens.card,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: active
                                          ? PaletteTokens.brandViolet
                                          : PaletteTokens.outline,
                                    ),
                                  ),
                                  child: Text(
                                    label,
                                    style: TextStyle(
                                      color: active ? Colors.white : PaletteTokens.inkSecondary,
                                      fontWeight: FontWeight.w800,
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  sliver: isTablet
                      ? SliverList.builder(
                          key: const Key('rig_store_tablet_grid'),
                          itemCount: pairedRows,
                          itemBuilder: (_, rowIdx) {
                            final leftIdx = rowIdx * 2;
                            final rightIdx = leftIdx + 1;
                            return Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(child: _unitCard(_visibleUnits[leftIdx])),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: rightIdx < _visibleUnits.length
                                      ? _unitCard(_visibleUnits[rightIdx])
                                      : const SizedBox.shrink(),
                                ),
                              ],
                            );
                          },
                        )
                      : SliverList.builder(
                          itemCount: totalItems,
                          itemBuilder: (_, idx) {
                            if (_visibleUnits.length >= 2) {
                              if (idx == 2) {
                                return const FeedNativeAdCard(pageKey: 'store');
                              }
                              final unit = idx < 2 ? _visibleUnits[idx] : _visibleUnits[idx - 1];
                              return _unitCard(unit);
                            }
                            return _unitCard(_visibleUnits[idx]);
                          },
                        ),
                ),
                const SliverToBoxAdapter(child: SizedBox(height: 18)),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _bannerStat(String label, String val, Color tint) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              color: PaletteTokens.inkOnDarkMuted,
              fontSize: 9.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 3),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              val,
              style: TextStyle(color: tint, fontSize: 16, fontWeight: FontWeight.w900),
            ),
          ),
        ],
      ),
    );
  }

  Widget _unitCard(dynamic unit) {
    final name = unit['name']?.toString() ?? 'Cloud ASIC Rig';
    final num spd = unit['basePointsPerHour'] ?? 60;
    final isFree = (unit['MinerType']?.toString() ?? 'premium') == 'free';
    final owned = unit['isPurchased'] == true;
    final num eff = unit['efficiency'] ?? 20;
    final num pwr = unit['power'] ?? 3200;
    final img = resolveUnitAssetPath(unit);
    final sym = _extractTicker(unit);
    final locked = _isLockedProUnit(unit);
    final monthlyUsd = resolveRigMonthlyOutputUsd(unit);

    final unlockLabel = BillingController.shared.displayPrice(
      _unlockCost(unit, sym).toStringAsFixed(2),
      sku: 'unlock_coin_${sym.toLowerCase()}',
    );

    return SurfacePanel(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(14),
      strokeColor: locked
          ? PaletteTokens.solarOrange.withValues(alpha: 0.45)
          : (owned ? PaletteTokens.mintJade.withValues(alpha: 0.5) : PaletteTokens.outline),
      onTap: () => _openUnit(unit),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              // Soft Violet Tinted Hardware Image Stage
              Container(
                width: 84,
                height: 84,
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: locked ? PaletteTokens.orangeTint : PaletteTokens.violetTint,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Hero(
                  tag: 'mc_unit_${unit['_id'] ?? name}',
                  child: Image.asset(
                    img,
                    fit: BoxFit.contain,
                    cacheWidth: 180,
                    cacheHeight: 180,
                    errorBuilder: (_, _, _) => const Icon(
                      Icons.dns_rounded,
                      color: PaletteTokens.brandViolet,
                      size: 38,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: locked
                                ? PaletteTokens.orangeTint
                                : (owned ? PaletteTokens.jadeTint : PaletteTokens.violetTint),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            locked ? "LOCKED $sym" : (owned ? "ACTIVE UNIT" : sym),
                            style: TextStyle(
                              color: locked
                                  ? PaletteTokens.solarOrange
                                  : (owned ? PaletteTokens.mintJade : PaletteTokens.brandViolet),
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      formatBrandSafeRigName(name),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: PaletteTokens.inkPrimary,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        _miniSpec("${_fmt(spd)} TH/s", PaletteTokens.mintJade),
                        const SizedBox(width: 6),
                        _miniSpec(isFree ? "0 W" : "${_fmt(pwr)} W", PaletteTokens.brandViolet),
                        const SizedBox(width: 6),
                        _miniSpec("${_fmt(eff)} J/TH", PaletteTokens.inkSecondary),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          ValueListenableBuilder<bool>(
            valueListenable: AdsCoordinator.showUsdEstimatesNotifier,
            builder: (_, showUsd, _) {
              if (!showUsd) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Container(
                  key: Key('rig_card_monthly_output_${unit['_id'] ?? name}'),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: PaletteTokens.jadeTint,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: PaletteTokens.mintJade.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.trending_up_rounded,
                        size: 16,
                        color: PaletteTokens.mintJade,
                      ),
                      const SizedBox(width: 7),
                      const Expanded(
                        child: Text(
                          "Est. Monthly Output",
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: PaletteTokens.inkSecondary,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerRight,
                          child: Text(
                            "${formatUsdYield(monthlyUsd)} / mo",
                            style: const TextStyle(
                              color: PaletteTokens.mintJade,
                              fontSize: 13,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 10),
          GradientCtaButton(
            height: 42,
            label: locked
                ? "Unlock $sym ($unlockLabel)"
                : (isFree || owned ? "Active Unit • View Specs" : "Deploy Cloud Unit"),
            leadingIcon: locked
                ? Icons.lock_rounded
                : (owned ? Icons.check_circle_rounded : Icons.bolt_rounded),
            fillGradient: locked
                ? PaletteTokens.solarGradient
                : (isFree || owned ? PaletteTokens.jadeGradient : PaletteTokens.brandGradient),
            onPressed: () => _openUnit(unit),
          ),
        ],
      ),
    );
  }

  Widget _miniSpec(String text, Color tint) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 4),
        decoration: BoxDecoration(
          color: PaletteTokens.surfaceTint,
          borderRadius: BorderRadius.circular(8),
        ),
        alignment: Alignment.center,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            text,
            style: TextStyle(
              color: tint,
              fontSize: 11,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ),
    );
  }
}
