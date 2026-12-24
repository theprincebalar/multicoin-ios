import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import '../../components/gradient_cta_button.dart';
import '../../components/policy_viewer_sheet.dart';
import '../../components/responsive_frame.dart';
import '../../components/sign_in_required_dialog.dart';
import '../../components/surface_panel.dart';
import '../../config/brand_copy.dart';
import '../../config/palette_tokens.dart';
import '../../data/local/session_store.dart';
import '../../data/remote/endpoint_registry.dart';
import '../../data/remote/http_gateway.dart';
import '../../engine/ads_coordinator.dart';
import '../../engine/billing_controller.dart';
import '../../engine/telemetry_tracker.dart';

String formatUsdYield(double amount) {
  final safe = amount.isFinite && amount >= 0 ? amount : 0.0;
  final fixed = safe.toStringAsFixed(2);
  final parts = fixed.split('.');
  final intPart = parts[0].replaceAllMapped(
    RegExp(r'(\d)(?=(\d{3})+(?!\d))'),
    (m) => '${m[1]},',
  );
  return '~\$$intPart.${parts[1]} USDT';
}

double resolveRigMonthlyOutputUsd(dynamic unit) {
  if (unit is Map) {
    final m = unit['monthlyOutputUsd'];
    final parsed = m is num ? m.toDouble() : double.tryParse((m ?? '').toString());
    if (parsed != null && parsed > 0) return parsed;

    final c = unit['cycleYieldUsd'];
    final parsedCycle = c is num ? c.toDouble() : double.tryParse((c ?? '').toString());
    if (parsedCycle != null && parsedCycle > 0) {
      return double.parse((parsedCycle * 60).toStringAsFixed(2));
    }

    final spd = unit['basePointsPerHour'];
    final parsedSpd = spd is num ? spd.toDouble() : double.tryParse((spd ?? '60').toString()) ?? 60.0;
    return double.parse((parsedSpd * 0.50).toStringAsFixed(2));
  }
  return 0.0;
}

double resolveRigWeeklyOutputUsd(dynamic unit) {
  if (unit is Map) {
    final w = unit['weeklyOutputUsd'];
    final parsed = w is num ? w.toDouble() : double.tryParse((w ?? '').toString());
    if (parsed != null && parsed > 0) return parsed;

    final m = unit['monthlyOutputUsd'];
    final parsedMo = m is num ? m.toDouble() : double.tryParse((m ?? '').toString());
    if (parsedMo != null && parsedMo > 0) {
      return double.parse(((parsedMo * 7) / 30).toStringAsFixed(2));
    }

    final c = unit['cycleYieldUsd'];
    final parsedCycle = c is num ? c.toDouble() : double.tryParse((c ?? '').toString());
    if (parsedCycle != null && parsedCycle > 0) {
      return double.parse((parsedCycle * 14).toStringAsFixed(2));
    }

    final spd = unit['basePointsPerHour'];
    final parsedSpd = spd is num ? spd.toDouble() : double.tryParse((spd ?? '60').toString()) ?? 60.0;
    return double.parse((parsedSpd * (7.0 / 60.0)).toStringAsFixed(2));
  }
  return 0.0;
}

String resolveUnitAssetPath(dynamic unit) {
  if (unit is! Map) return 'assets/hardware/unit_1.webp';
  final iconUrl = (unit['iconUrl'] ?? '').toString().toLowerCase();
  final name = (unit['name'] ?? '').toString().toLowerCase();
  final num speed = (unit['basePointsPerHour'] is num)
      ? unit['basePointsPerHour'] as num
      : num.tryParse((unit['basePointsPerHour'] ?? '0').toString()) ?? 0;

  for (int i = 1; i <= 8; i++) {
    if (iconUrl.contains('rig_$i') || iconUrl.contains('unit_$i')) {
      return 'assets/hardware/unit_$i.webp';
    }
  }
  if (name.contains('s21 xp') || speed >= 400) return 'assets/hardware/unit_8.webp';
  if (name.contains('s21 hydro') || (speed >= 300 && speed < 400)) return 'assets/hardware/unit_7.webp';
  if (name.contains('s21 air') || (speed >= 220 && speed < 300)) return 'assets/hardware/unit_6.webp';
  if (name.contains('s19 xp') || (speed >= 175 && speed < 220)) return 'assets/hardware/unit_5.webp';
  if (name.contains('avalon') || name.contains('a1366') || (speed >= 135 && speed < 175)) {
    return 'assets/hardware/unit_4.webp';
  }
  if (name.contains('s19j') || (speed >= 100 && speed < 135)) return 'assets/hardware/unit_3.webp';
  if (name.contains('whatsminer') || name.contains('m30s') || (speed >= 70 && speed < 100)) {
    return 'assets/hardware/unit_2.webp';
  }
  return 'assets/hardware/unit_1.webp';
}

Color resolveUnitTone(dynamic unit) {
  final path = resolveUnitAssetPath(unit);
  if (path.contains('unit_8') || path.contains('unit_7')) return PaletteTokens.solarOrange;
  if (path.contains('unit_6') || path.contains('unit_5')) return PaletteTokens.brandViolet;
  if (path.contains('unit_4') || path.contains('unit_3')) return PaletteTokens.brandIndigo;
  return PaletteTokens.mintJade;
}

/// Sanitizes third-party hardware brand trademarks (Bitmain, Antminer, WhatsMiner,
/// Avalon, Jasminer, VolcMiner) into proprietary MultiCoin hardware model names
/// for Apple App Store Guideline 5.2.1 / 4.1 compliance, while preserving exact
/// backend IDs and SKU slugs.
String formatBrandSafeRigName(String rawName) {
  return rawName
      .replaceAll(RegExp(r'\bBitmain\b', caseSensitive: false), 'MultiCoin')
      .replaceAll(RegExp(r'\bAntminer\b', caseSensitive: false), 'MultiCore')
      .replaceAll(RegExp(r'\bWhatsMiner\b', caseSensitive: false), 'HyperNode')
      .replaceAll(RegExp(r'\bAvalon(?:Miner)?\b', caseSensitive: false), 'CloudBlade')
      .replaceAll(RegExp(r'\bJasminer\b', caseSensitive: false), 'OptiCore')
      .replaceAll(RegExp(r'\bVolcMiner\b', caseSensitive: false), 'PulseCore')
      .trim();
}

String resolveUnitSkuSlug(dynamic unit) {
  if (unit is! Map) return 'btc_t17e';
  final name = (unit['name'] ?? '').toString().toLowerCase();
  if (name.contains('t17e')) return 'btc_t17e';
  if (name.contains('s19j')) return 'btc_s19j';
  if (name.contains('s21 air')) return 'btc_s21_air';
  if (name.contains('s21 xp immersion')) return 'btc_s21_immersion';
  if (name.contains('quantum rack pod')) return 'btc_quantum_pod';
  if (name.contains('s21 hydro') && (name.contains('btc') || !name.contains('xmr'))) {
    return 'btc_s21_hydro';
  }
  if (name.contains('m30s')) return 'usdt_m30s';
  if (name.contains('m50s')) return 'usdt_m50s';
  if (name.contains('m60s')) return 'usdt_m60s_air';
  if (name.contains('m63s')) return 'usdt_m63s_hydro';
  if (name.contains('m66s quantum pod')) return 'usdt_m66s_pod';
  if (name.contains('m66s immersion')) return 'usdt_m66s_immersion';
  if (name.contains('a1246')) return 'eth_a1246';
  if (name.contains('e9 pro')) return 'eth_e9_pro';
  if (name.contains('s19 xp hydro') && name.contains('eth')) return 'eth_s19_hydro';
  if (name.contains('e11 pro immersion')) return 'eth_e11_immersion';
  if (name.contains('e11 hydro')) return 'eth_e11_hydro';
  if (name.contains('x44 quantum pod')) return 'eth_x44_pod';
  if (name.contains('l7 lite')) return 'ltc_l7_lite';
  if (name.contains('a1366')) return 'ltc_a1366';
  if (name.contains('l7 pro')) return 'ltc_l7_turbo';
  if (name.contains('l9 pro immersion')) return 'ltc_l9_immersion';
  if (name.contains('l9 hydro')) return 'ltc_l9_hydro';
  if (name.contains('d1 quantum pod')) return 'ltc_d1_pod';
  if (name.contains('x5')) return 'xmr_x5_node';
  if (name.contains('x30')) return 'xmr_x30_pro';
  if (name.contains('x1466')) return 'xmr_x1466_air';
  if (name.contains('x9 pro immersion')) return 'xmr_x9_immersion';
  if (name.contains('x99 quantum pod')) return 'xmr_x99_pod';
  if (name.contains('s21 xp hydro') || (name.contains('s21') && name.contains('xmr'))) {
    return 'xmr_s21_hydro';
  }
  return 'btc_t17e';
}

String resolveTierStoreSku({
  required dynamic unit,
  required Map<String, dynamic> tier,
  required bool permanent,
}) {
  final slug = resolveUnitSkuSlug(unit);
  final days = int.tryParse((tier['contractDays'] ?? (permanent ? '3650' : '30')).toString()) ?? 30;
  if (Platform.isIOS) {
    final iosFallback = permanent
        ? 'perm_buy_$slug'
        : (days <= 14 ? 'weekly_miner_$slug' : 'monthly_miner_$slug');
    var iosSku = (tier['ios_id'] ?? tier['android_id'] ?? iosFallback).toString().trim();
    if (iosSku.isEmpty) iosSku = iosFallback;
    if (iosSku.contains(':')) iosSku = iosSku.split(':').first;
    return iosSku;
  }
  final fallback = permanent
      ? 'perm_buy_$slug'
      : (days <= 14 ? 'weekly_miner_$slug:weekly-plan' : 'monthly_miner_$slug:monthly-plan');

  var sku = (tier['android_id'] ?? fallback).toString().trim();
  if (sku.isEmpty) sku = fallback;
  if (!permanent && !sku.contains(':')) {
    sku = days <= 14 ? '$sku:weekly-plan' : '$sku:monthly-plan';
  }
  return sku;
}

class RigOverviewPage extends StatefulWidget {
  final Map<String, dynamic> unit;
  final bool isGuest;
  final VoidCallback? onRequireSignIn;

  const RigOverviewPage({
    super.key,
    required this.unit,
    this.isGuest = false,
    this.onRequireSignIn,
  });

  @override
  State<RigOverviewPage> createState() => _RigOverviewPageState();
}

class _RigOverviewPageState extends State<RigOverviewPage> {
  bool _fetchingTiers = true;
  bool _checkoutBusy = false;
  String _checkoutLabel = 'Connecting to ${BrandCopy.storePlatformName}...';
  List<dynamic> _tiers = [];
  int _chosenTierIdx = 1;
  late double _monthlyOutputUsd;
  late double _weeklyOutputUsd;

  @override
  void initState() {
    super.initState();
    _monthlyOutputUsd = resolveRigMonthlyOutputUsd(widget.unit);
    _weeklyOutputUsd = resolveRigWeeklyOutputUsd(widget.unit);
    final speed = (widget.unit['basePointsPerHour'] is num)
        ? (widget.unit['basePointsPerHour'] as num).toDouble()
        : double.tryParse((widget.unit['basePointsPerHour'] ?? '0').toString()) ?? 0.0;
    TelemetryTracker.shared.recordScreen('rig_overview');
    TelemetryTracker.shared.recordRigViewed(
      rigId: (widget.unit['_id'] ?? widget.unit['id'] ?? '').toString(),
      rigName: (widget.unit['name'] ?? 'Cloud Rig').toString(),
      asset: (widget.unit['coinSymbol'] ?? '').toString(),
      speed: speed,
    );
    BillingController.shared.priceVersion.addListener(_onStorePricesUpdated);
    _fetchTierCatalog();
  }

  void _onStorePricesUpdated() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    BillingController.shared.priceVersion.removeListener(_onStorePricesUpdated);
    super.dispose();
  }

  String _fmtNum(num v) {
    final d = v.toDouble();
    return d == d.roundToDouble() ? d.toInt().toString() : d.toStringAsFixed(1);
  }

  Future<void> _fetchTierCatalog() async {
    final kind = (widget.unit['MinerType'] ?? 'premium').toString().toLowerCase();
    if (kind == 'free') {
      if (mounted) setState(() => _fetchingTiers = false);
      return;
    }
    if (_tiers.isEmpty) _tiers = _defaultTiers();

    // Start Google Play local price fetch immediately in parallel with backend tier fetch
    final initialSkus = {
      resolveTierStoreSku(unit: widget.unit, tier: _pickWeekly(_tiers), permanent: false),
      resolveTierStoreSku(unit: widget.unit, tier: _pickMonthly(_tiers), permanent: false),
      resolveTierStoreSku(unit: widget.unit, tier: _pickPermanent(_tiers), permanent: true),
    }.toList();

    final initialPrefetch = BillingController.shared
        .prefetchProducts(initialSkus)
        .timeout(const Duration(milliseconds: 6000), onTimeout: () {})
        .catchError((_) {});

    final rigId = (widget.unit['_id'] ?? '').toString();
    final coinObj = widget.unit['coinId'];
    final coinId =
        coinObj is Map ? (coinObj['_id'] ?? '').toString() : (coinObj ?? '').toString();

    final serverFetch = Future<void>(() async {
      if (widget.isGuest || rigId.isEmpty) return;
      try {
        final res = await HttpGateway.postJson(
          EndpointRegistry.rigTierPlans,
          payload: {
            if (coinId.isNotEmpty) 'coinId': coinId,
            'minerId': rigId,
          },
          authenticated: true,
          notifyOnError: false,
        );
        if (res != null && res['data'] != null) {
          final data = res['data'];
          final list = (data is Map && data['plans'] is List)
              ? data['plans'] as List
              : (data is List ? data : const []);
          if (list.isNotEmpty) _tiers = list;
          if (data is Map && data['miner'] is Map) {
            final minerMap = data['miner'] as Map;
            final srvMonthly = minerMap['monthlyOutputUsd'];
            final srvWeekly = minerMap['weeklyOutputUsd'];
            if (srvMonthly is num && srvMonthly > 0) {
              _monthlyOutputUsd = srvMonthly.toDouble();
            }
            if (srvWeekly is num && srvWeekly > 0) {
              _weeklyOutputUsd = srvWeekly.toDouble();
            }
          }
        }
      } catch (_) {}
    });

    await Future.wait([serverFetch, initialPrefetch]);

    // If backend returned any different/custom SKU IDs not covered in initialSkus, fetch those before revealing prices
    final resolvedSkus = {
      resolveTierStoreSku(unit: widget.unit, tier: _pickWeekly(_tiers), permanent: false),
      resolveTierStoreSku(unit: widget.unit, tier: _pickMonthly(_tiers), permanent: false),
      resolveTierStoreSku(unit: widget.unit, tier: _pickPermanent(_tiers), permanent: true),
    }.where((sku) => !BillingController.shared.hasLiveProduct(sku)).toList();

    if (resolvedSkus.isNotEmpty) {
      try {
        await BillingController.shared
            .prefetchProducts(resolvedSkus)
            .timeout(const Duration(milliseconds: 5000), onTimeout: () {});
      } catch (_) {}
    }

    if (mounted) setState(() => _fetchingTiers = false);
  }

  List<Map<String, dynamic>> _defaultTiers() {
    final num spdNum = (widget.unit['basePointsPerHour'] is num)
        ? widget.unit['basePointsPerHour'] as num
        : num.tryParse((widget.unit['basePointsPerHour'] ?? '60').toString()) ?? 60;
    final spd = spdNum.round();
    final slug = resolveUnitSkuSlug(widget.unit);

    double wk = 1.99, mo = 5.99, own = 17.99;
    if (spd >= 1500) {
      wk = 49.99;
      mo = 139.99;
      own = 379.99;
    } else if (spd >= 1400) {
      wk = 44.99;
      mo = 124.99;
      own = 349.99;
    } else if (spd >= 1350) {
      wk = 39.99;
      mo = 114.99;
      own = 319.99;
    } else if (spd >= 1250) {
      wk = 37.99;
      mo = 109.99;
      own = 299.99;
    } else if (spd >= 1150) {
      wk = 34.99;
      mo = 99.99;
      own = 279.99;
    } else if (spd >= 900) {
      wk = 29.99;
      mo = 84.99;
      own = 239.99;
    } else if (spd >= 840) {
      wk = 27.99;
      mo = 79.99;
      own = 219.99;
    } else if (spd >= 800) {
      wk = 24.99;
      mo = 69.99;
      own = 199.99;
    } else if (spd >= 750) {
      wk = 23.99;
      mo = 69.99;
      own = 194.99;
    } else if (spd >= 700) {
      wk = 21.99;
      mo = 64.99;
      own = 179.99;
    } else if (spd >= 520) {
      wk = 18.99;
      mo = 54.99;
      own = 149.99;
    } else if (spd >= 450) {
      wk = 14.99;
      mo = 42.99;
      own = 119.99;
    } else if (spd >= 350) {
      wk = 11.99;
      mo = 34.99;
      own = 99.99;
    } else if (spd >= 260) {
      wk = 8.99;
      mo = 24.99;
      own = 69.99;
    } else if (spd >= 200) {
      wk = 6.99;
      mo = 19.99;
      own = 57.99;
    } else if (spd >= 150) {
      wk = 4.99;
      mo = 13.99;
      own = 39.99;
    } else if (spd >= 110) {
      wk = 3.99;
      mo = 11.49;
      own = 32.99;
    } else if (spd >= 75) {
      wk = 2.49;
      mo = 7.49;
      own = 21.99;
    }

    return [
      {
        '_id': 'wk_${widget.unit['_id'] ?? 'tier'}',
        'android_id': 'weekly_miner_$slug:weekly-plan',
        'name': 'Weekly Lease',
        'contractDays': 7,
        'ownershipType': 'rent',
        'netOutput': spd,
        'price': wk,
      },
      {
        '_id': 'mo_${widget.unit['_id'] ?? 'tier'}',
        'android_id': 'monthly_miner_$slug:monthly-plan',
        'name': 'Monthly Lease',
        'contractDays': 30,
        'ownershipType': 'rent',
        'netOutput': spd,
        'price': mo,
      },
      {
        '_id': 'own_${widget.unit['_id'] ?? 'tier'}',
        'android_id': 'perm_buy_$slug',
        'name': 'Lifetime Ownership',
        'contractDays': 3650,
        'ownershipType': 'own',
        'netOutput': spd,
        'price': own,
      },
    ];
  }

  Map<String, dynamic> _pickWeekly(List<dynamic> list) {
    for (final p in list) {
      if (p is Map<String, dynamic>) {
        final t = (p['ownershipType'] ?? 'rent').toString().toLowerCase();
        final d = int.tryParse((p['contractDays'] ?? '0').toString()) ?? 0;
        if (t == 'rent' && d <= 14) return p;
      }
    }
    return _defaultTiers()[0];
  }

  Map<String, dynamic> _pickMonthly(List<dynamic> list) {
    for (final p in list) {
      if (p is Map<String, dynamic>) {
        final t = (p['ownershipType'] ?? 'rent').toString().toLowerCase();
        final d = int.tryParse((p['contractDays'] ?? '0').toString()) ?? 0;
        if (t == 'rent' && d > 14 && d <= 90) return p;
      }
    }
    return _defaultTiers()[1];
  }

  Map<String, dynamic> _pickPermanent(List<dynamic> list) {
    for (final p in list) {
      if (p is Map<String, dynamic>) {
        final t = (p['ownershipType'] ?? '').toString().toLowerCase();
        final d = int.tryParse((p['contractDays'] ?? '0').toString()) ?? 0;
        if (t == 'own' || d >= 365) return p;
      }
    }
    return _defaultTiers()[2];
  }

  Future<void> _executeCheckout({
    required Map<String, dynamic> tier,
    required String label,
    required bool permanent,
    required String speedLabel,
  }) async {
    if (_checkoutBusy) return;
    if (widget.isGuest) {
      final rigName = (widget.unit['name'] ?? 'Cloud Rig').toString();
      await showSignInRequiredDialog(
        context,
        actionTitle: 'Sign In to Activate Cloud Rig',
        actionMessage:
            'Sign in or create a free MultiCoin account to add $rigName ($label) to your cloud fleet and keep your purchase synced.',
        icon: Icons.memory_rounded,
        onSignIn: () {
          if (mounted) Navigator.of(context).pop(false);
          widget.onRequireSignIn?.call();
        },
      );
      return;
    }
    if (!AdsCoordinator.shared.plansInStock) {
      await AdsCoordinator.showOutOfStockDialog(context);
      return;
    }
    final sku = resolveTierStoreSku(unit: widget.unit, tier: tier, permanent: permanent);

    setState(() {
      _checkoutBusy = true;
      _checkoutLabel = 'Connecting to ${BrandCopy.storePlatformName}...';
    });

    try {
      final bought = await BillingController.shared.checkoutSku(sku);
      if (!bought) {
        if (BillingController.shared.alreadyOwnedLastAttempt) {
          if (mounted) {
            setState(() => _checkoutLabel = 'Restoring existing ${BrandCopy.storePlatformName} plan...');
          }
        } else {
          if (mounted) setState(() => _checkoutBusy = false);
          final err = BillingController.shared.lastFailureText;
          if (err != null && err.isNotEmpty) HttpGateway.showNotice(err);
          return;
        }
      }

      if (mounted && bought) {
        setState(() => _checkoutLabel = 'Verifying order with MultiCoin Cloud...');
      }

      final rigId = widget.unit['_id'];
      final rigName = widget.unit['name'];
      final coinObj = widget.unit['coinId'];
      final assetSym = widget.unit['coinSymbol'];
      final planId = tier['_id'];
      final ownership = permanent ? 'own' : 'rent';
      final days = tier['contractDays'] ?? (permanent ? 3650 : 30);
      final priceVal = (tier['price'] is num) ? (tier['price'] as num).toDouble() : 0.0;
      final txId = BillingController.shared.recentOrderId;

      final res = await HttpGateway.postJson(
        EndpointRegistry.activateRigPlan,
        payload: <String, dynamic>{
          'minerId': rigId,
          'minerName': rigName,
          'coinId': coinObj is Map ? coinObj['_id'] : coinObj,
          'coinSymbol': assetSym,
          'planId': planId,
          'storeProductId': sku,
          'ownershipType': ownership,
          'contractDays': days,
          'isCoinUnlocked': true,
          'isSync': !bought,
          if (txId != null && txId.isNotEmpty) 'transactionId': txId,
        }..removeWhere((_, v) => v == null),
        authenticated: true,
        notifyOnError: false,
      );

      if (res == null || res['ResponseCode'] != 1) {
        BillingController.shared.discardPendingMetrics();
        if (mounted) setState(() => _checkoutBusy = false);
        HttpGateway.showNotice(
          (res?['ResponseMessage'] ??
                  res?['ResponseMsg'] ??
                  res?['message'] ??
                  'Order verification failed. Please retry.')
              .toString(),
        );
        return;
      }

      final data = res['data'] is Map ? res['data'] as Map : null;
      await BillingController.shared.flushVerifiedPurchaseMetrics(
        isSandbox: data?['isSandbox'] == true,
        confirmedOrderId: data?['transactionId']?.toString(),
      );
      unawaited(SessionStore.markAchievementUnlocked('cloud_fleet_builder'));

      HttpGateway.broadcastStateRefresh();
      TelemetryTracker.shared.recordRigActivated(
        rigId: (rigId ?? '').toString(),
        rigName: (rigName ?? 'Rig').toString(),
        tierType: ownership,
        price: priceVal,
        asset: (assetSym ?? '').toString(),
        days: days is int ? days : int.tryParse(days.toString()) ?? 30,
        currency: BillingController.shared.currencyCode.value,
      );

      HttpGateway.showNotice(
        permanent
            ? 'Rig owned permanently ($speedLabel)!'
            : '$label activated ($speedLabel)!',
        positive: true,
      );

      await Future.delayed(const Duration(milliseconds: 500));
      if (mounted) {
        setState(() => _checkoutBusy = false);
        Navigator.pop(context, true);
      }
    } catch (_) {
      if (mounted) setState(() => _checkoutBusy = false);
      HttpGateway.showNotice('Checkout verification failed. Please try again.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final u = widget.unit;
    final name = formatBrandSafeRigName((u['name'] ?? 'Cloud Rig').toString());
    final num spd = (u['basePointsPerHour'] is num)
        ? u['basePointsPerHour'] as num
        : num.tryParse((u['basePointsPerHour'] ?? '100').toString()) ?? 100;
    final unitSym = (u['speedSymbol'] ?? 'TH/s').toString();
    final power = u['power'] ?? 3200;
    final num eff = (u['efficiency'] is num)
        ? u['efficiency'] as num
        : num.tryParse((u['efficiency'] ?? '24').toString()) ?? 24;
    final isFree = (u['MinerType'] ?? 'premium').toString().toLowerCase() == 'free';

    final imgPath = resolveUnitAssetPath(u);
    final tone = resolveUnitTone(u);
    final speedStr = '${_fmtNum(spd)} $unitSym';

    final weekly = _pickWeekly(_tiers);
    final monthly = _pickMonthly(_tiers);
    final permanent = _pickPermanent(_tiers);

    final choices = [
      {
        'title': 'Weekly Lease',
        'sub': '7 Days Active Cloud Lease',
        'tag': null,
        'tier': weekly,
        'own': false,
        'period': 'week',
        'gradient': PaletteTokens.brandGradient,
      },
      {
        'title': 'Monthly Lease',
        'sub': '30 Days High-Output Lease',
        'tag': 'MOST POPULAR',
        'tier': monthly,
        'own': false,
        'period': 'month',
        'gradient': PaletteTokens.jadeGradient,
      },
      {
        'title': 'Permanent Ownership',
        'sub': 'Own Dedicated Rig Forever',
        'tag': 'BEST VALUE',
        'tier': permanent,
        'own': true,
        'period': 'month',
        'gradient': PaletteTokens.solarGradient,
      },
    ];

    final active = choices[_chosenTierIdx.clamp(0, 2)];
    final activeTier = active['tier'] as Map<String, dynamic>;
    final activeOwn = active['own'] as bool;
    final activeTitle = active['title'] as String;
    final activeGradient = active['gradient'] as Gradient;
    final isWeeklySelected = !isFree && active['period'] == 'week';
    final selectedOutputLabel = isWeeklySelected ? 'Est. Weekly Output' : 'Est. Monthly Output';
    final selectedOutputSub = isWeeklySelected
        ? '7-day projected cloud yield'
        : (activeOwn && !isFree
            ? '30-day projected cloud yield • Lifetime rig'
            : '30-day projected cloud yield');
    final selectedOutputValue = isWeeklySelected
        ? '${formatUsdYield(_weeklyOutputUsd)} / wk'
        : '${formatUsdYield(_monthlyOutputUsd)} / mo';
    final activeSku = resolveTierStoreSku(unit: u, tier: activeTier, permanent: activeOwn);
    final activePriceText = BillingController.shared.displayPrice(
      activeTier['price'] ?? '9.99',
      sku: activeSku,
    );

    return PopScope(
      canPop: !_checkoutBusy,
      child: Scaffold(
        backgroundColor: PaletteTokens.canvas,
        appBar: AppBar(
          backgroundColor: PaletteTokens.card,
          leading: IconButton(
            icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18),
            onPressed: _checkoutBusy ? null : () => Navigator.pop(context),
          ),
          title: Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
          ),
        ),
        body: Stack(
          children: [
            SafeArea(
              child: ResponsiveCenterBox(
                maxWidth: 740,
                child: Column(
                  children: [
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        // Hardware Showcase Stage
                        Container(
                          padding: const EdgeInsets.all(20),
                          decoration: BoxDecoration(
                            gradient: PaletteTokens.heroGradient,
                            borderRadius: BorderRadius.circular(24),
                          ),
                          child: Column(
                            children: [
                              Hero(
                                tag: 'mc_unit_${u['_id'] ?? name}',
                                child: Image.asset(
                                  imgPath,
                                  height: 150,
                                  fit: BoxFit.contain,
                                  errorBuilder: (_, _, _) => Icon(
                                    Icons.dns_rounded,
                                    size: 72,
                                    color: tone,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 14),
                              Text(
                                name,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 18,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                              const SizedBox(height: 14),
                              Row(
                                children: [
                                  _specChip("HASHRATE", speedStr, PaletteTokens.jadeBright),
                                  const SizedBox(width: 8),
                                  _specChip("POWER", isFree ? "0 W" : "${_fmtNum(power)} W",
                                      PaletteTokens.solarAmber),
                                  const SizedBox(width: 8),
                                  _specChip("EFFICIENCY", "${_fmtNum(eff)} J/TH",
                                      PaletteTokens.inkOnDark),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),

                        // Dynamic Estimated Output Card (controlled by show_usd_estimates admin toggle)
                        ValueListenableBuilder<bool>(
                          valueListenable: AdsCoordinator.showUsdEstimatesNotifier,
                          builder: (_, showUsd, _) {
                            if (!showUsd) return const SizedBox.shrink();
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 16),
                              child: SurfacePanel(
                                key: const Key('rig_detail_output_card'),
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                                radius: 18,
                                fillColor: PaletteTokens.jadeTint,
                                strokeColor: PaletteTokens.mintJade.withValues(alpha: 0.4),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 42,
                                      height: 42,
                                      decoration: BoxDecoration(
                                        gradient: PaletteTokens.jadeGradient,
                                        borderRadius: BorderRadius.circular(13),
                                      ),
                                      child: const Icon(
                                        Icons.trending_up_rounded,
                                        color: Colors.white,
                                        size: 22,
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Row(
                                            children: [
                                              Text(
                                                selectedOutputLabel,
                                                key: const Key('rig_detail_output_label'),
                                                style: const TextStyle(
                                                  color: PaletteTokens.inkPrimary,
                                                  fontSize: 12.5,
                                                  fontWeight: FontWeight.w800,
                                                ),
                                              ),
                                              const SizedBox(width: 6),
                                              Expanded(
                                                child: Text(
                                                  "• $selectedOutputSub",
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                    color: PaletteTokens.inkSecondary,
                                                    fontSize: 10.5,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 4),
                                          AnimatedSwitcher(
                                            duration: const Duration(milliseconds: 180),
                                            child: Align(
                                              key: ValueKey(selectedOutputValue),
                                              alignment: Alignment.centerLeft,
                                              child: FittedBox(
                                                fit: BoxFit.scaleDown,
                                                alignment: Alignment.centerLeft,
                                                child: Text(
                                                  selectedOutputValue,
                                                  style: const TextStyle(
                                                    color: PaletteTokens.mintJade,
                                                    fontSize: 17,
                                                    fontWeight: FontWeight.w900,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),

                        if (isFree)
                          const SurfacePanel(
                            fillColor: PaletteTokens.jadeTint,
                            child: Text(
                              "This starter cloud unit is included free with your MultiCoin account.",
                              style: TextStyle(
                                color: PaletteTokens.inkPrimary,
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                              ),
                            ),
                          )
                        else ...[
                          const Text(
                            "CHOOSE DEPLOYMENT PLAN",
                            style: TextStyle(
                              color: PaletteTokens.inkMuted,
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.8,
                            ),
                          ),
                          const SizedBox(height: 10),
                          if (_fetchingTiers)
                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 28, horizontal: 16),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  CircularProgressIndicator(color: PaletteTokens.brandViolet),
                                  SizedBox(height: 12),
                                  Text(
                                    'Loading plans & local prices...',
                                    style: TextStyle(
                                      color: PaletteTokens.inkSecondary,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            )
                          else
                            ...List.generate(choices.length, (i) {
                              final item = choices[i];
                              final selected = i == _chosenTierIdx;
                              final tierMap = item['tier'] as Map<String, dynamic>;
                              final isOwn = item['own'] as bool;
                              final sku = resolveTierStoreSku(
                                unit: u,
                                tier: tierMap,
                                permanent: isOwn,
                              );
                              final priceLabel = BillingController.shared.displayPrice(
                                tierMap['price'] ?? '9.99',
                                sku: sku,
                              );
                              final badge = item['tag'] as String?;

                              return SurfacePanel(
                                margin: const EdgeInsets.only(bottom: 10),
                                padding: const EdgeInsets.all(14),
                                radius: 18,
                                fillColor:
                                    selected ? PaletteTokens.violetTint : PaletteTokens.card,
                                strokeColor: selected
                                    ? PaletteTokens.brandViolet
                                    : PaletteTokens.outline,
                                onTap: () => setState(() => _chosenTierIdx = i),
                                child: Row(
                                  children: [
                                    Icon(
                                      selected
                                          ? Icons.radio_button_checked_rounded
                                          : Icons.radio_button_off_rounded,
                                      color: selected
                                          ? PaletteTokens.brandViolet
                                          : PaletteTokens.inkMuted,
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Flexible(
                                                child: Text(
                                                  item['title'] as String,
                                                  style: const TextStyle(
                                                    color: PaletteTokens.inkPrimary,
                                                    fontWeight: FontWeight.w800,
                                                    fontSize: 14,
                                                  ),
                                                ),
                                              ),
                                              if (badge != null) ...[
                                                const SizedBox(width: 6),
                                                Container(
                                                  padding: const EdgeInsets.symmetric(
                                                      horizontal: 7, vertical: 2),
                                                  decoration: BoxDecoration(
                                                    color: PaletteTokens.solarOrange,
                                                    borderRadius: BorderRadius.circular(6),
                                                  ),
                                                  child: Text(
                                                    badge,
                                                    style: const TextStyle(
                                                      color: Colors.white,
                                                      fontSize: 8.5,
                                                      fontWeight: FontWeight.w900,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ],
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            item['sub'] as String,
                                            style: const TextStyle(
                                              color: PaletteTokens.inkSecondary,
                                              fontSize: 11.5,
                                            ),
                                          ),
                                          ValueListenableBuilder<bool>(
                                            valueListenable:
                                                AdsCoordinator.showUsdEstimatesNotifier,
                                            builder: (_, showUsd, _) {
                                              if (!showUsd) return const SizedBox.shrink();
                                              return Padding(
                                                padding: const EdgeInsets.only(top: 5),
                                                child: Container(
                                                  padding: const EdgeInsets.symmetric(
                                                      horizontal: 8, vertical: 3),
                                                  decoration: BoxDecoration(
                                                    color: PaletteTokens.jadeTint,
                                                    borderRadius: BorderRadius.circular(7),
                                                    border: Border.all(
                                                      color: PaletteTokens.mintJade
                                                          .withValues(alpha: 0.3),
                                                    ),
                                                  ),
                                                  child: FittedBox(
                                                    fit: BoxFit.scaleDown,
                                                    alignment: Alignment.centerLeft,
                                                    child: Text(
                                                      item['period'] == 'week'
                                                          ? 'Est. Output: ${formatUsdYield(_weeklyOutputUsd)} / wk'
                                                          : 'Est. Output: ${formatUsdYield(_monthlyOutputUsd)} / mo',
                                                      style: const TextStyle(
                                                        color: PaletteTokens.mintJade,
                                                        fontSize: 10.5,
                                                        fontWeight: FontWeight.w800,
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              );
                                            },
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Text(
                                      priceLabel,
                                      style: const TextStyle(
                                        color: PaletteTokens.brandViolet,
                                        fontSize: 17,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            }),
                          const SizedBox(height: 10),
                          Text(
                            activeOwn
                                ? "One-time purchase billed via ${BrandCopy.storePlatformName}. Applies to your MultiCoin cloud rig fleet."
                                : "Auto-renewable plan billed via ${BrandCopy.storePlatformName}. Cancel anytime in account settings at least 24h before renewal.",
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: PaletteTokens.inkMuted,
                              fontSize: 10.5,
                              height: 1.4,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),

                  if (!isFree && !_fetchingTiers)
                    Container(
                      key: const Key('rig_detail_bottom_cta'),
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                      decoration: const BoxDecoration(
                        color: PaletteTokens.card,
                        border: Border(top: BorderSide(color: PaletteTokens.outline)),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          GradientCtaButton(
                            height: 50,
                            label: "$activeTitle • $activePriceText",
                            leadingIcon: Icons.flash_on_rounded,
                            fillGradient: activeGradient,
                            busy: _checkoutBusy,
                            onPressed: () => _executeCheckout(
                              tier: activeTier,
                              label: activeTitle,
                              permanent: activeOwn,
                              speedLabel: speedStr,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            alignment: WrapAlignment.center,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 10,
                            runSpacing: 4,
                            children: [
                              GestureDetector(
                                onTap: _checkoutBusy
                                    ? null
                                    : () async {
                                        setState(() {
                                          _checkoutBusy = true;
                                          _checkoutLabel = 'Restoring purchases...';
                                        });
                                        final ok =
                                            await BillingController.shared.restoreStorePurchases();
                                        if (!mounted) return;
                                        setState(() => _checkoutBusy = false);
                                        HttpGateway.showNotice(
                                          ok
                                              ? 'Purchases restored successfully!'
                                              : 'No active prior purchases found.',
                                          positive: ok,
                                        );
                                      },
                                child: const Text(
                                  "Restore Purchases",
                                  style: TextStyle(
                                    color: PaletteTokens.brandViolet,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              GestureDetector(
                                onTap: () => PolicyViewerSheet.openTerms(context),
                                child: const Text(
                                  "Terms",
                                  style: TextStyle(
                                    color: PaletteTokens.inkSecondary,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              GestureDetector(
                                onTap: () => PolicyViewerSheet.openPrivacyPolicy(context),
                                child: const Text(
                                  "Privacy",
                                  style: TextStyle(
                                    color: PaletteTokens.inkSecondary,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                ],
                ),
              ),
            ),

            if (_checkoutBusy)
              Positioned.fill(
                child: Container(
                  color: Colors.black54,
                  alignment: Alignment.center,
                  child: SurfacePanel(
                    margin: const EdgeInsets.symmetric(horizontal: 36),
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const CircularProgressIndicator(color: PaletteTokens.brandViolet),
                        const SizedBox(height: 16),
                        Text(
                          _checkoutLabel,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: PaletteTokens.inkPrimary,
                            fontWeight: FontWeight.w700,
                            fontSize: 13.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _specChip(String label, String val, Color valueColor) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          children: [
            Text(
              label,
              style: const TextStyle(
                color: PaletteTokens.inkOnDarkMuted,
                fontSize: 9,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 3),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                val,
                style: TextStyle(
                  color: valueColor,
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
