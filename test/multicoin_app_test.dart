import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:purchases_flutter/purchases_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:multicoin_app/config/brand_copy.dart';
import 'package:multicoin_app/config/palette_tokens.dart';
import 'package:multicoin_app/data/local/session_store.dart';
import 'package:multicoin_app/data/remote/endpoint_registry.dart';
import 'package:multicoin_app/data/remote/http_gateway.dart';
import 'package:multicoin_app/data/remote/market_intel_service.dart';
import 'package:multicoin_app/engine/ads_coordinator.dart';
import 'package:multicoin_app/engine/billing_controller.dart';
import 'package:multicoin_app/engine/push_dispatcher.dart';
import 'package:multicoin_app/engine/telemetry_tracker.dart';
import 'package:multicoin_app/components/auto_miner_sheet.dart';
import 'package:multicoin_app/components/boost_review_dialog.dart';
import 'package:multicoin_app/components/brand_app_bar.dart';
import 'package:multicoin_app/components/in_app_browser_page.dart';
import 'package:multicoin_app/components/mining_reactor_panel.dart';
import 'package:multicoin_app/components/notification_permission_dialog.dart';
import 'package:multicoin_app/components/rotating_cloud_globe.dart';
import 'package:multicoin_app/pages/access/access_portal_page.dart';
import 'package:multicoin_app/pages/intel/market_intel_page.dart';
import 'package:multicoin_app/pages/mining/mining_hub_page.dart';
import 'package:multicoin_app/pages/vip/ad_free_pass_page.dart';
import 'package:multicoin_app/pages/walkthrough/intro_walkthrough_page.dart';
import 'package:multicoin_app/pages/store/rig_overview_page.dart';
import 'package:multicoin_app/pages/store/rig_store_page.dart';
import 'package:multicoin_app/pages/wallet/asset_ledger_page.dart';
import 'package:multicoin_app/main.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('BrandCopy and EndpointRegistry match MultiCoin production config', () {
    expect(BrandCopy.brandTitle, 'MultiCoin');
    expect(BrandCopy.androidPackageId, 'com.multicoin.bitcoin.miner.btc.mining.app');
    expect(EndpointRegistry.apiOrigin, 'https://multicoin-api.genxappstudio.cloud');
    expect(BillingController.vipProductSku, 'multicoin_adfree_lifetime');
  });

  test('TelemetryTracker sanitizes currency symbols and values', () {
    expect(TelemetryTracker.normalizeCurrency('₹249'), 'INR');
    expect(TelemetryTracker.normalizeCurrency('€4.99'), 'EUR');
    expect(TelemetryTracker.normalizeCurrency(r'$9.99'), 'USD');
    expect(TelemetryTracker.normalizeAmount(-5), 0.0);
    expect(TelemetryTracker.normalizeAmount('19.99'), 19.99);
  });

  test('AdsCoordinator returns empty unit IDs when unconfigured (no test ID fallback) and reads admin panel units strictly', () {
    AdsCoordinator.shared.applySettingsForTest({});
    expect(AdsCoordinator.shared.resolveAppOpenUnit(), '');
    expect(AdsCoordinator.shared.resolveInterstitialUnit(), '');
    expect(AdsCoordinator.shared.resolveRewardedInterUnit(), '');
    for (final coin in ['BTC', 'USDT', 'ETH', 'LTC', 'XMR']) {
      expect(AdsCoordinator.shared.resolveAssetStartRewardUnit(coin), '');
      expect(AdsCoordinator.shared.resolveAssetBoostRewardUnit(coin), '');
    }
    for (final key in ['mining', 'store', 'wallet', 'account']) {
      expect(AdsCoordinator.shared.resolveBannerUnit(key), '');
      expect(AdsCoordinator.shared.resolveNativeUnit(key), '');
    }

    AdsCoordinator.shared.applySettingsForTest({
      'global_ad_units': {
        'app_open': 'admin_app_open',
        'interstitial': 'admin_inter',
        'rewarded_interstitial': 'admin_rewarded_inter',
      },
      'coin_rewarded_mining_units': {'btc': 'admin_btc_mine'},
      'coin_rewarded_boost_units': {'btc': 'admin_btc_boost'},
      'screenwise_ad_units': {
        'adaptive_banners': {'mining': 'admin_banner_mining'},
        'custom_native_ads': {'mining': 'admin_native_mining'},
      },
    });
    expect(AdsCoordinator.shared.resolveAppOpenUnit(), 'admin_app_open');
    expect(AdsCoordinator.shared.resolveInterstitialUnit(), 'admin_inter');
    expect(AdsCoordinator.shared.resolveRewardedInterUnit(), 'admin_rewarded_inter');
    expect(AdsCoordinator.shared.resolveAssetStartRewardUnit('BTC'), 'admin_btc_mine');
    expect(AdsCoordinator.shared.resolveAssetStartRewardUnit('USDT'), '');
    expect(AdsCoordinator.shared.resolveAssetBoostRewardUnit('BTC'), 'admin_btc_boost');
    expect(AdsCoordinator.shared.resolveBannerUnit('mining'), 'admin_banner_mining');
    expect(AdsCoordinator.shared.resolveBannerUnit('wallet'), '');
    expect(AdsCoordinator.shared.resolveNativeUnit('mining'), 'admin_native_mining');
    expect(AdsCoordinator.shared.resolveNativeUnit('wallet'), '');

    AdsCoordinator.shared.applySettingsForTest({});
  });

  test('AdsCoordinator honors is_splash_ad and is_first_show across launches', () async {
    SessionStore.adFreeState.value = false;

    // 1. is_splash_ad = false -> never show splash ad (even if is_first_show is true)
    AdsCoordinator.shared.applySettingsForTest({
      'is_ads_enabled': true,
      'is_splash_ad': false,
      'is_first_show': true,
      'placements': {'app_open': true},
    });
    expect(AdsCoordinator.shared.shouldShowSplashAd(isFirstLaunch: true), false);
    expect(AdsCoordinator.shared.shouldShowSplashAd(isFirstLaunch: false), false);

    // 2. is_splash_ad = true, is_first_show = false -> skip 1st open, show from 2nd open
    AdsCoordinator.shared.applySettingsForTest({
      'is_ads_enabled': true,
      'is_splash_ad': true,
      'is_first_show': false,
      'placements': {'app_open': true},
    });
    expect(AdsCoordinator.shared.shouldShowSplashAd(isFirstLaunch: true), false);
    expect(AdsCoordinator.shared.shouldShowSplashAd(isFirstLaunch: false), true);

    // 3. is_splash_ad = true, is_first_show = true -> show on both 1st and 2nd opens
    AdsCoordinator.shared.applySettingsForTest({
      'is_ads_enabled': true,
      'is_splash_ad': true,
      'is_first_show': true,
      'placements': {'app_open': true},
    });
    expect(AdsCoordinator.shared.shouldShowSplashAd(isFirstLaunch: true), true);
    expect(AdsCoordinator.shared.shouldShowSplashAd(isFirstLaunch: false), true);

    // 4. SessionStore tracks first launch flag across restarts
    expect(await SessionStore.hasLaunchedBefore(), false);
    await SessionStore.markAppLaunched();
    expect(await SessionStore.hasLaunchedBefore(), true);

    AdsCoordinator.shared.applySettingsForTest({});
  });

  test('Rig SKU resolver maps asset paths into assets/hardware/unit_*.webp', () {
    final path = resolveUnitAssetPath({
      'name': 'Antminer S21 Hydro (BTC)',
      'iconUrl': 'uploads/machines/rig_7.png',
      'basePointsPerHour': 420,
    });
    expect(path, 'assets/hardware/unit_7.webp');
  });

  test('resolveUnitSkuSlug maps all 10 new flagship rigs and existing siblings without collisions', () {
    final expected = <String, String>{
      'Antminer S21 Hydro (BTC)': 'btc_s21_hydro',
      'Antminer S21 XP Immersion (BTC)': 'btc_s21_immersion',
      'Bitmain Quantum Rack Pod (BTC)': 'btc_quantum_pod',
      'WhatsMiner M63S Hydro (USDT)': 'usdt_m63s_hydro',
      'WhatsMiner M66S Immersion (USDT)': 'usdt_m66s_immersion',
      'WhatsMiner M66S Quantum Pod (USDT)': 'usdt_m66s_pod',
      'Antminer E11 Hydro (ETH)': 'eth_e11_hydro',
      'Antminer E11 Pro Immersion (ETH)': 'eth_e11_immersion',
      'Jasminer X44 Quantum Pod (ETH)': 'eth_x44_pod',
      'Antminer L9 Hydro (LTC)': 'ltc_l9_hydro',
      'Antminer L9 Pro Immersion (LTC)': 'ltc_l9_immersion',
      'VolcMiner D1 Quantum Pod (LTC)': 'ltc_d1_pod',
      'Antminer S21 XP Hydro (XMR)': 'xmr_s21_hydro',
      'Antminer X9 Pro Immersion (XMR)': 'xmr_x9_immersion',
      'Bitmain X99 Quantum Pod (XMR)': 'xmr_x99_pod',
    };
    expected.forEach((name, slug) {
      expect(resolveUnitSkuSlug({'name': name}), slug, reason: 'Failed for $name');
    });
  });

  testWidgets('IntroWalkthroughPage renders slides and advances cleanly', (tester) async {
    bool finished = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: PaletteTokens.buildTheme(),
        home: IntroWalkthroughPage(onFinish: () => finished = true),
      ),
    );
    expect(find.textContaining('Zero Battery Drain'), findsOneWidget);
    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();
    expect(finished, true);
  });

  testWidgets('AccessPortalPage switches between Sign In and Create Account', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: PaletteTokens.buildTheme(),
        home: AccessPortalPage(onSignedIn: () {}),
      ),
    );
    expect(find.text('Sign In to MultiCoin'), findsOneWidget);
    await tester.tap(find.text('Create Account'));
    await tester.pumpAndSettle();
    expect(find.text('Create Free Account'), findsOneWidget);
    expect(find.textContaining('Invite Code'), findsNothing);
  });

  testWidgets('MiningReactorPanel displays hashrate and responds to core tap', (tester) async {
    bool tapped = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: PaletteTokens.buildTheme(),
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: MiningReactorPanel(
              hashSpeed: 120,
              cycleRunning: false,
              countdownLabel: '12:00:00',
              assetTicker: 'BTC',
              assetName: 'Bitcoin',
              onCoreTap: () => tapped = true,
            ),
          ),
        ),
      ),
    );
    expect(find.text('120'), findsOneWidget);
    expect(find.text('START'), findsOneWidget);
    await tester.tap(find.text('START'));
    expect(tapped, true);
  });

  testWidgets('CoinDeckShell hides Wallet tab by default and toggles cleanly via show_wallet_tab', (tester) async {
    AdsCoordinator.shared.applySettingsForTest({});
    await tester.pumpWidget(
      MaterialApp(
        theme: PaletteTokens.buildTheme(),
        home: CoinDeckShell(handle: 'Alex', onSignOut: () {}),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Mine'), findsOneWidget);
    expect(find.text('Rigs'), findsOneWidget);
    expect(find.text('Invites'), findsNothing);
    expect(find.text('Wallet'), findsNothing);
    expect(find.text('Account'), findsOneWidget);

    await tester.tap(find.text('Account'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('MEMBERSHIP & LEGAL'), findsOneWidget);

    // Turning show_wallet_tab ON reveals Wallet tab live
    AdsCoordinator.shared.applySettingsForTest({'show_wallet_tab': true});
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Wallet'), findsOneWidget);

    await tester.tap(find.text('Wallet'));
    await tester.pump(const Duration(milliseconds: 200));

    // Turning show_wallet_tab OFF hides Wallet tab and bounces back to Mine
    AdsCoordinator.shared.applySettingsForTest({'show_wallet_tab': false});
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Wallet'), findsNothing);
  });

  testWidgets('InAppBrowserPage falls back to offline document cleanly in test env', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: PaletteTokens.buildTheme(),
        home: const InAppBrowserPage(
          heading: 'Privacy Policy',
          targetUrl: EndpointRegistry.privacyDocUrl,
          offlineCopy: 'MultiCoin offline privacy text.',
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Privacy Policy'), findsOneWidget);
    expect(find.textContaining('MultiCoin offline privacy text.'), findsOneWidget);
  });

  testWidgets('plans_in_stock false hides AD-FREE button and blocks AdFreePassPage purchase CTA', (tester) async {
    SessionStore.adFreeState.value = false;
    AdsCoordinator.shared.applySettingsForTest({'plans_in_stock': false});

    await tester.pumpWidget(
      MaterialApp(
        theme: PaletteTokens.buildTheme(),
        home: const Scaffold(body: BrandAppBar(handle: 'Alex', hasVipPass: false)),
      ),
    );
    expect(find.text('AD-FREE'), findsNothing);

    // Flipping back to in stock immediately restores AD-FREE pill
    AdsCoordinator.shared.applySettingsForTest({'plans_in_stock': true});
    await tester.pump();
    expect(find.text('AD-FREE'), findsOneWidget);

    // AdFreePassPage hides purchase CTA when plans_in_stock is false
    AdsCoordinator.shared.applySettingsForTest({'plans_in_stock': false});
    await tester.pumpWidget(
      MaterialApp(
        theme: PaletteTokens.buildTheme(),
        home: const AdFreePassPage(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(find.textContaining('Unlock Lifetime VIP'), findsNothing);
    expect(find.textContaining('Rigs are out of stock'), findsOneWidget);

    AdsCoordinator.shared.applySettingsForTest({});
  });

  testWidgets('MiningHubPage isolates per-coin balances across swaps, fallback IDs, and out-of-order responses',
      (tester) async {
    final futureEnd = DateTime.now().add(const Duration(hours: 10)).toIso8601String();
    final delayedUsdtCompleter = Completer<Map<String, dynamic>?>();
    final List<Map<String, dynamic>?> cyclePayloads = [];
    bool delayNextUsdt = false;
    bool simulateWrongBtcForEth = false;

    HttpGateway.resetMemoryCache();
    HttpGateway.postOverrideForTest = (endpoint, payload) async {
      if (endpoint == EndpointRegistry.dashboardOverview) {
        return {
          'ResponseCode': 1,
          'data': {
            'coins': [
              {
                '_id': '6b18e58215ef280f44fbc760',
                'symbol': 'BTC',
                'name': 'Bitcoin',
                'coinType': 'free',
                'isUnlocked': true,
                'basePointsPerHour': 36,
                'pointsPerUnit': 14000000,
                'coinBalance': 0.00000832,
                'isMiningActive': true,
                'miningEndTime': futureEnd,
              },
              {
                '_id': '6b18e58315ef280f44fbc764',
                'symbol': 'USDT',
                'name': 'Tether',
                'coinType': 'free',
                'isUnlocked': true,
                'basePointsPerHour': 38,
                'pointsPerUnit': 200,
                'coinBalance': 0.56254055,
                'isMiningActive': true,
                'miningEndTime': futureEnd,
              },
              {
                '_id': '6b18e58315ef280f44fbc768',
                'symbol': 'ETH',
                'name': 'Ethereum',
                'coinType': 'free',
                'isUnlocked': true,
                'basePointsPerHour': 40,
                'pointsPerUnit': 700000,
                'coinBalance': 0.0,
                'isMiningActive': false,
                'miningEndTime': null,
              },
            ],
          },
        };
      }
      if (endpoint == EndpointRegistry.cycleTelemetry) {
        cyclePayloads.add(payload);
        final sym = (payload?['coinSymbol'] ?? 'BTC').toString().toUpperCase();
        if (sym == 'USDT' && delayNextUsdt) {
          delayNextUsdt = false;
          return delayedUsdtCompleter.future;
        }
        if (sym == 'ETH' && simulateWrongBtcForEth) {
          // Simulate a rogue/legacy server returning BTC when ETH was requested
          return {
            'ResponseCode': 1,
            'data': {
              'coinId': '6b18e58215ef280f44fbc760',
              'coinSymbol': 'BTC',
              'totalPoint': 0.00000832,
              'isActive': true,
              'miningEndTime': futureEnd,
              'coinBasePoint': 36,
              'machines': [],
            },
          };
        }
        if (sym == 'USDT') {
          return {
            'ResponseCode': 1,
            'data': {
              'coinId': '6b18e58315ef280f44fbc764',
              'coinSymbol': 'USDT',
              'totalPoint': 0.56254055,
              'isActive': true,
              'miningEndTime': futureEnd,
              'coinBasePoint': 38,
              'machines': [],
            },
          };
        }
        if (sym == 'ETH') {
          return {
            'ResponseCode': 1,
            'data': {
              'coinId': '6b18e58315ef280f44fbc768',
              'coinSymbol': 'ETH',
              'totalPoint': 0.0,
              'isActive': false,
              'miningEndTime': null,
              'coinBasePoint': 40,
              'machines': [],
            },
          };
        }
        return {
          'ResponseCode': 1,
          'data': {
            'coinId': '6b18e58215ef280f44fbc760',
            'coinSymbol': 'BTC',
            'totalPoint': 0.00000832,
            'isActive': true,
            'miningEndTime': futureEnd,
            'coinBasePoint': 36,
            'machines': [],
          },
        };
      }
      return null;
    };

    try {
      tester.view.physicalSize = const Size(430, 932);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          theme: PaletteTokens.buildTheme(),
          home: Scaffold(
            body: MiningHubPage(onSyncRequested: () {}, tabActive: true),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));

      // BTC shows its own balance
      expect(find.text('0.00000832 BTC'), findsOneWidget);

      // Swap to USDT -> shows USDT balance (not BTC)
      await tester.tap(find.text('USDT'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('0.56254055 USDT'), findsOneWidget);
      expect(find.text('0.00000832 USDT'), findsNothing);

      // Swap back to BTC, then rapidly USDT (delayed) -> ETH (rogue BTC reply)
      await tester.tap(find.text('BTC'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('0.00000832 BTC'), findsOneWidget);

      delayNextUsdt = true;
      simulateWrongBtcForEth = true;
      await tester.tap(find.text('USDT'));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(find.text('ETH'));
      await tester.pump(const Duration(milliseconds: 100));

      // Now complete the stale USDT request while ETH is selected
      delayedUsdtCompleter.complete({
        'ResponseCode': 1,
        'data': {
          'coinId': '6b18e58315ef280f44fbc764',
          'coinSymbol': 'USDT',
          'totalPoint': 0.56254055,
          'isActive': true,
          'miningEndTime': futureEnd,
          'coinBasePoint': 38,
          'machines': [],
        },
      });
      await tester.pump(const Duration(milliseconds: 200));

      // ETH MUST STILL show 0.00000000 ETH (neither stale USDT nor mismatched BTC leaked!)
      expect(find.text('0.00000000 ETH'), findsOneWidget);
      expect(find.text('0.56254055 ETH'), findsNothing);
      expect(find.text('0.00000832 ETH'), findsNothing);

      // Every cycle request included coinSymbol explicitly
      expect(cyclePayloads.every((p) => p != null && (p['coinSymbol']?.toString().isNotEmpty ?? false)), true);
    } finally {
      HttpGateway.postOverrideForTest = null;
      HttpGateway.resetMemoryCache();
    }
  });

  testWidgets('Rewarded ad fallback chain tries Rewarded -> Rewarded Interstitial -> Interstitial -> proceed, and Ad-Free VIP skips start mining ads only while keeping boost ads',
      (tester) async {
    SessionStore.adFreeState.value = false;
    AdsCoordinator.shared.applySettingsForTest({
      'is_ads_enabled': true,
      'placements': {
        'rewarded_mining': true,
        'rewarded_boost': true,
        'rewarded_interstitial': true,
        'interstitial': true,
      },
      'global_ad_units': {
        'rewarded_interstitial': 'unit_rewarded_inter',
        'interstitial': 'unit_interstitial',
      },
      'coin_rewarded_mining_units': {'btc': 'unit_btc_mine'},
      'coin_rewarded_boost_units': {'btc': 'unit_btc_boost'},
    });

    late BuildContext capturedCtx;
    await tester.pumpWidget(
      MaterialApp(
        theme: PaletteTokens.buildTheme(),
        home: Builder(
          builder: (ctx) {
            capturedCtx = ctx;
            return const Scaffold(body: SizedBox.shrink());
          },
        ),
      ),
    );

    final List<String> trace = [];
    int grantedCount = 0;

    try {
      // 1) Rewarded fails -> Rewarded Interstitial succeeds -> proceeds without Interstitial
      AdsCoordinator.shared.rewardedAdAttemptOverride = (unit, _) async {
        trace.add('rewarded:$unit');
        return RewardedAdAttemptOutcome.failed;
      };
      AdsCoordinator.shared.rewardedInterAttemptOverride = (unit, _) async {
        trace.add('rewarded_inter:$unit');
        return RewardedAdAttemptOutcome.earned;
      };
      AdsCoordinator.shared.interstitialAttemptOverride = (unit, _) async {
        trace.add('interstitial:$unit');
        return RewardedAdAttemptOutcome.earned;
      };

      await AdsCoordinator.shared.runCycleStartSponsorAd(
        context: capturedCtx,
        ticker: 'BTC',
        onRewardGranted: () => grantedCount++,
      );
      await tester.pump();
      expect(trace, ['rewarded:unit_btc_mine', 'rewarded_inter:unit_rewarded_inter']);
      expect(grantedCount, 1);

      // 2) Rewarded fails -> Rewarded Interstitial fails -> Interstitial succeeds -> proceeds
      trace.clear();
      AdsCoordinator.shared.rewardedInterAttemptOverride = (unit, _) async {
        trace.add('rewarded_inter:$unit');
        return RewardedAdAttemptOutcome.failed;
      };
      await AdsCoordinator.shared.runCycleStartSponsorAd(
        context: capturedCtx,
        ticker: 'BTC',
        onRewardGranted: () => grantedCount++,
      );
      await tester.pump();
      expect(trace, [
        'rewarded:unit_btc_mine',
        'rewarded_inter:unit_rewarded_inter',
        'interstitial:unit_interstitial',
      ]);
      expect(grantedCount, 2);

      // 3) All 3 ad formats fail -> STILL proceeds to start mining / apply boost
      trace.clear();
      AdsCoordinator.shared.interstitialAttemptOverride = (unit, _) async {
        trace.add('interstitial:$unit');
        return RewardedAdAttemptOutcome.failed;
      };
      await AdsCoordinator.shared.runCycleStartSponsorAd(
        context: capturedCtx,
        ticker: 'BTC',
        onRewardGranted: () => grantedCount++,
      );
      await tester.pump();
      expect(trace, [
        'rewarded:unit_btc_mine',
        'rewarded_inter:unit_rewarded_inter',
        'interstitial:unit_interstitial',
      ]);
      expect(grantedCount, 3);

      // 4) User dismissed Rewarded ad early -> does NOT fallback and does NOT start mining
      trace.clear();
      AdsCoordinator.shared.rewardedAdAttemptOverride = (unit, _) async {
        trace.add('rewarded:$unit');
        return RewardedAdAttemptOutcome.dismissedEarly;
      };
      await AdsCoordinator.shared.runCycleStartSponsorAd(
        context: capturedCtx,
        ticker: 'BTC',
        onRewardGranted: () => grantedCount++,
      );
      await tester.pump();
      expect(trace, ['rewarded:unit_btc_mine']);
      expect(grantedCount, 3);

      // 5) Ad-Free VIP user -> Start Mining skips ALL ads, but 2x Boost STILL runs the full ad chain!
      trace.clear();
      await SessionStore.writeAdFreeStatus(true);
      AdsCoordinator.shared.rewardedAdAttemptOverride = (unit, _) async {
        trace.add('rewarded:$unit');
        return RewardedAdAttemptOutcome.failed;
      };
      await AdsCoordinator.shared.runCycleStartSponsorAd(
        context: capturedCtx,
        ticker: 'BTC',
        onRewardGranted: () => grantedCount++,
      );
      await tester.pump();
      expect(trace, isEmpty);
      expect(grantedCount, 4);

      await AdsCoordinator.shared.runTurboBoostSponsorAd(
        context: capturedCtx,
        ticker: 'BTC',
        onRewardGranted: () => grantedCount++,
      );
      await tester.pump();
      expect(trace, [
        'rewarded:unit_btc_boost',
        'rewarded_inter:unit_rewarded_inter',
        'interstitial:unit_interstitial',
      ]);
      expect(grantedCount, 5);
    } finally {
      await SessionStore.writeAdFreeStatus(false);
      AdsCoordinator.shared.rewardedAdAttemptOverride = null;
      AdsCoordinator.shared.rewardedInterAttemptOverride = null;
      AdsCoordinator.shared.interstitialAttemptOverride = null;
      AdsCoordinator.shared.applySettingsForTest({});
    }
  });

  test('TelemetryTracker logs tROAS ad_impression once plus per-format and per-ad revenue events for every ad placement',
      () async {
    final validFirebaseEvent = RegExp(r'^[a-z][a-z0-9_]{0,39}$');
    final expectedMappings = <List<String>>[
      ['app_open', 'app_open_splash', 'ad_rev_app_open', 'ad_rev_app_open_splash'],
      ['app_open', 'app_resume', 'ad_rev_app_open', 'ad_rev_app_open_resume'],
      ['banner', 'mining', 'ad_rev_banner', 'ad_rev_banner_mining'],
      ['banner', 'store', 'ad_rev_banner', 'ad_rev_banner_store'],
      ['banner', 'wallet', 'ad_rev_banner', 'ad_rev_banner_wallet'],
      ['banner', 'account', 'ad_rev_banner', 'ad_rev_banner_account'],
      ['native', 'mining', 'ad_rev_native', 'ad_rev_native_mining'],
      ['native', 'store', 'ad_rev_native', 'ad_rev_native_store'],
      ['native', 'wallet', 'ad_rev_native', 'ad_rev_native_wallet'],
      ['native', 'account', 'ad_rev_native', 'ad_rev_native_account'],
      ['interstitial', 'interstitial_click', 'ad_rev_interstitial', 'ad_rev_inter_click'],
      ['interstitial', 'tab_switch', 'ad_rev_interstitial', 'ad_rev_inter_tab_switch'],
      ['interstitial', 'coin_switch', 'ad_rev_interstitial', 'ad_rev_inter_coin_switch'],
      ['interstitial', 'rig_open', 'ad_rev_interstitial', 'ad_rev_inter_rig_open'],
      ['interstitial', 'rig_filter', 'ad_rev_interstitial', 'ad_rev_inter_rig_filter'],
      ['interstitial', 'vip_open', 'ad_rev_interstitial', 'ad_rev_inter_vip_open'],
      ['interstitial', 'wallet_coin', 'ad_rev_interstitial', 'ad_rev_inter_wallet_coin'],
      ['interstitial', 'withdraw_open', 'ad_rev_interstitial', 'ad_rev_inter_withdraw_open'],
      ['rewarded_interstitial', 'interstitial_click', 'ad_rev_rewarded_inter', 'ad_rev_rew_inter_click'],
      ['rewarded_interstitial', 'withdraw_open', 'ad_rev_rewarded_inter', 'ad_rev_rew_inter_withdraw_open'],
      ['rewarded', 'start_mining_BTC', 'ad_rev_rewarded', 'ad_rev_rew_start_btc'],
      ['rewarded', 'start_mining_USDT', 'ad_rev_rewarded', 'ad_rev_rew_start_usdt'],
      ['rewarded', 'boost_2x_ETH', 'ad_rev_rewarded', 'ad_rev_rew_boost_eth'],
      ['rewarded_interstitial', 'start_mining_USDT', 'ad_rev_rewarded_inter', 'ad_rev_rew_inter_start_usdt'],
      ['rewarded_interstitial', 'boost_2x_XMR', 'ad_rev_rewarded_inter', 'ad_rev_rew_inter_boost_xmr'],
      ['interstitial', 'start_mining_LTC', 'ad_rev_interstitial', 'ad_rev_inter_start_ltc'],
      ['interstitial', 'boost_2x_BTC', 'ad_rev_interstitial', 'ad_rev_inter_boost_btc'],
    ];

    for (final row in expectedMappings) {
      final fmt = row[0];
      final slot = row[1];
      final expectedFmtEv = row[2];
      final expectedSlotEv = row[3];
      final fmtEv = TelemetryTracker.formatRevenueEventName(fmt);
      final slotEv = TelemetryTracker.placementRevenueEventName(adFormat: fmt, placement: slot);

      expect(fmtEv, expectedFmtEv);
      expect(slotEv, expectedSlotEv);
      expect(validFirebaseEvent.hasMatch(fmtEv), true, reason: 'Invalid Firebase event: $fmtEv');
      expect(validFirebaseEvent.hasMatch(slotEv), true, reason: 'Invalid Firebase event: $slotEv');
    }

    final logged = <MapEntry<String, Map<String, Object>>>[];
    TelemetryTracker.shared.eventObserverForTest = (name, params) {
      logged.add(MapEntry(name, params));
    };

    try {
      await TelemetryTracker.shared.recordAdRevenue(
        value: 0.014523,
        currency: 'USD',
        adFormat: 'rewarded',
        adUnitId: 'ca-app-pub-111/222',
        placement: 'start_mining_BTC',
        precision: 'PRECISE',
        adSource: 'Google AdMob',
      );

      final names = logged.map((e) => e.key).toList();
      expect(names, [
        'ad_impression',
        'ad_revenue_earned',
        'ad_rev_rewarded',
        'ad_rev_rew_start_btc',
      ]);
      // tROAS ad_impression emitted exactly once (never double-counted)
      expect(names.where((n) => n == 'ad_impression').length, 1);

      for (final entry in logged) {
        expect(entry.value['value'], 0.014523);
        expect(entry.value['currency'], 'USD');
        expect(entry.value['ad_source'], 'Google AdMob');
        expect(entry.value['ad_format'], 'rewarded');
        expect(entry.value['placement'], 'start_mining_BTC');
      }
      expect(logged.last.value['ad_unit_id'], 'ca-app-pub-111/222');
    } finally {
      TelemetryTracker.shared.eventObserverForTest = null;
    }
  });

  test('TelemetryTracker logs tROAS purchase & subscribe events cleanly for one-time IAP and subscriptions',
      () async {
    final logged = <MapEntry<String, Map<String, Object>>>[];
    TelemetryTracker.shared.eventObserverForTest = (name, params) {
      logged.add(MapEntry(name, params));
    };

    try {
      // 1) One-time In-App Purchase (Ad-Free VIP / Coin Unlock / Permanent Rig)
      await TelemetryTracker.shared.recordPurchase(
        value: 9.99,
        currency: 'USD',
        transactionId: 'GPA.1234-5678-9012-34567',
        itemId: 'unlock_coin_ltc',
        itemName: 'Unlock Litecoin',
        itemCategory: 'one_time',
      );
      expect(logged.map((e) => e.key).toList(), ['purchase', 'in_app_purchase_success']);
      expect(logged.first.value['value'], 9.99);
      expect(logged.first.value['currency'], 'USD');
      expect(logged.first.value['transaction_id'], 'GPA.1234-5678-9012-34567');

      // 2) Subscription (Weekly / Monthly Rig Plan)
      logged.clear();
      await TelemetryTracker.shared.recordSubscription(
        value: 39.99,
        currency: 'USD',
        transactionId: 'GPA.9876-5432-1098-76543',
        subscriptionId: 'monthly_miner_btc_t17e:monthly-plan',
        planName: 'Monthly Lease',
        billingPeriod: 'monthly',
      );
      expect(logged.map((e) => e.key).toList(), ['purchase', 'in_app_purchase_success', 'subscribe']);
      expect(logged.where((e) => e.key == 'purchase').length, 1);
      expect(logged.last.value['value'], 39.99);
      expect(logged.last.value['currency'], 'USD');
      expect(logged.last.value['billing_period'], 'monthly');
      expect(logged.last.value['subscription_id'], 'monthly_miner_btc_t17e:monthly-plan');
    } finally {
      TelemetryTracker.shared.eventObserverForTest = null;
    }
  });

  testWidgets('registerActionTap enforces click threshold, cooldown, format toggle, VIP bypass, and empty-unit safety',
      (tester) async {
    SessionStore.adFreeState.value = false;
    AdsCoordinator.shared.resetClickStateForTest();
    AdsCoordinator.shared.applySettingsForTest({
      'is_ads_enabled': true,
      'is_inter_reward': false,
      'is_preload': true,
      'click_count_threshold': 3,
      'time_gap_seconds': 30,
      'placements': {
        'interstitial': true,
        'rewarded_interstitial': true,
      },
      'global_ad_units': {
        'interstitial': 'unit_inter_live',
        'rewarded_interstitial': 'unit_rew_inter_live',
      },
    });

    late BuildContext capturedCtx;
    await tester.pumpWidget(
      MaterialApp(
        theme: PaletteTokens.buildTheme(),
        home: Builder(
          builder: (ctx) {
            capturedCtx = ctx;
            return const Scaffold(body: SizedBox.shrink());
          },
        ),
      ),
    );

    final shown = <String>[];
    int continued = 0;

    try {
      AdsCoordinator.shared.clickAdShowOverride = (format, unitId, placement) async {
        shown.add('$format:$unitId:$placement');
        return true;
      };

      // Taps 1 & 2 pass through immediately without ad; Tap 3 triggers interstitial
      AdsCoordinator.shared.registerActionTap(
        context: capturedCtx,
        placement: 'tab_switch',
        onContinue: () => continued++,
      );
      AdsCoordinator.shared.registerActionTap(
        context: capturedCtx,
        placement: 'coin_switch',
        onContinue: () => continued++,
      );
      expect(shown, isEmpty);
      expect(continued, 2);

      AdsCoordinator.shared.registerActionTap(
        context: capturedCtx,
        placement: 'rig_open',
        onContinue: () => continued++,
      );
      await tester.pump();
      expect(shown, ['interstitial:unit_inter_live:rig_open']);
      expect(continued, 3);

      // Inside 30s cooldown: even 3 more taps must NOT show another interstitial
      for (int i = 0; i < 3; i++) {
        AdsCoordinator.shared.registerActionTap(
          context: capturedCtx,
          placement: 'wallet_coin',
          onContinue: () => continued++,
        );
      }
      await tester.pump();
      expect(shown.length, 1);
      expect(continued, 6);

      // Once cooldown has elapsed and Admin Panel switches to Rewarded Interstitial:
      AdsCoordinator.shared.resetClickStateForTest(
        tapCounter: 2,
        lastInterstitialAt: DateTime.now().subtract(const Duration(seconds: 45)),
      );
      AdsCoordinator.shared.applySettingsForTest({
        'is_ads_enabled': true,
        'is_inter_reward': true,
        'is_preload': false,
        'click_count_threshold': 3,
        'time_gap_seconds': 30,
        'placements': {
          'interstitial': true,
          'rewarded_interstitial': true,
        },
        'global_ad_units': {
          'interstitial': 'unit_inter_live',
          'rewarded_interstitial': 'unit_rew_inter_live',
        },
      });
      AdsCoordinator.shared.registerActionTap(
        context: capturedCtx,
        placement: 'withdraw_open',
        onContinue: () => continued++,
      );
      await tester.pump();
      expect(shown.last, 'rewarded_interstitial:unit_rew_inter_live:withdraw_open');
      expect(continued, 7);

      // Empty ad unit ID -> never falls back to hardcoded test unit
      AdsCoordinator.shared.resetClickStateForTest(tapCounter: 2);
      AdsCoordinator.shared.applySettingsForTest({
        'is_ads_enabled': true,
        'is_inter_reward': false,
        'click_count_threshold': 3,
        'time_gap_seconds': 0,
        'placements': {'interstitial': true},
        'global_ad_units': {'interstitial': ''},
      });
      AdsCoordinator.shared.registerActionTap(
        context: capturedCtx,
        placement: 'tab_switch',
        onContinue: () => continued++,
      );
      await tester.pump();
      expect(shown.length, 2);
      expect(continued, 8);

      // Ad-Free VIP user -> always skips interstitials
      await SessionStore.writeAdFreeStatus(true);
      AdsCoordinator.shared.resetClickStateForTest(tapCounter: 2);
      AdsCoordinator.shared.applySettingsForTest({
        'is_ads_enabled': true,
        'is_inter_reward': false,
        'click_count_threshold': 3,
        'time_gap_seconds': 0,
        'placements': {'interstitial': true},
        'global_ad_units': {'interstitial': 'unit_inter_live'},
      });
      AdsCoordinator.shared.registerActionTap(
        context: capturedCtx,
        placement: 'vip_open',
        onContinue: () => continued++,
      );
      await tester.pump();
      expect(shown.length, 2);
      expect(continued, 9);
    } finally {
      await SessionStore.writeAdFreeStatus(false);
      AdsCoordinator.shared.clickAdShowOverride = null;
      AdsCoordinator.shared.resetClickStateForTest();
      AdsCoordinator.shared.applySettingsForTest({});
    }
  });

  testWidgets('AccessPortalPage creates account via /api/register, persists session, and calls onSignedIn',
      (tester) async {
    await SessionStore.wipeSession(callSignOutApi: false);
    String? postedUrl;
    Map<String, dynamic>? postedBody;
    bool signedInCalled = false;

    HttpGateway.postOverrideForTest = (url, payload) async {
      postedUrl = url;
      postedBody = payload;
      return {
        'ResponseCode': 1,
        'ResponseMsg': 'Account created successfully! Welcome to MultiCoin.',
        'data': {
          'token': 'jwt_signup_test_token',
          'user': {
            '_id': 'uid_new_123',
            'username': payload?['username'] ?? 'NewMiner',
            'email': payload?['email'] ?? 'newminer@example.com',
            'ad': false,
          },
        },
      };
    };

    try {
      await tester.pumpWidget(
        MaterialApp(
          theme: PaletteTokens.buildTheme(),
          home: AccessPortalPage(onSignedIn: () => signedInCalled = true),
        ),
      );

      // Switch to Create Account tab
      await tester.tap(find.text(BrandCopy.signUpTab));
      await tester.pumpAndSettle();

      // Fill Username, Email, Password and accept Privacy/Terms checkbox
      final fields = find.byType(TextField);
      expect(fields, findsNWidgets(3));
      await tester.enterText(fields.at(0), 'PrinceNew');
      await tester.enterText(fields.at(1), 'princenew@example.com');
      await tester.enterText(fields.at(2), 'Secret123!');
      await tester.tap(find.byType(Checkbox));
      await tester.pump();

      await tester.tap(find.text('Create Free Account'));
      await tester.pumpAndSettle();

      expect(postedUrl, EndpointRegistry.signUp);
      expect(postedBody?['username'], 'PrinceNew');
      expect(postedBody?['email'], 'princenew@example.com');
      expect(postedBody?['password'], 'Secret123!');
      expect(signedInCalled, true);
      expect(await SessionStore.readAuthToken(), 'jwt_signup_test_token');
      expect(await SessionStore.readAccountId(), 'uid_new_123');
      expect(await SessionStore.readHandle(), 'PrinceNew');
    } finally {
      HttpGateway.postOverrideForTest = null;
      await SessionStore.wipeSession(callSignOutApi: false);
    }
  });

  test('BillingController keeps hasLiveProduct false across restart with persisted prices, deduplicates boot, replays queued userId, and retries categories',
      () async {
    BillingController.shared.resetForTest();
    try {
      // Simulate persisted display prices from a prior app session in SharedPreferences
      await SessionStore.mergeCachedPrices({
        'monthly_miner_btc_t17e': '₹3,399.00',
        'monthly_miner_btc_t17e:monthly-plan': '₹3,399.00',
        'unlock_coin_ltc': '₹849.00',
      });

      int configureCalls = 0;
      final loggedInUsers = <String>[];
      final queryLog = <String>[];
      final configGate = Completer<void>();

      BillingController.shared.configureOverrideForTest = (_) async {
        configureCalls++;
        await configGate.future;
      };
      BillingController.shared.logInOverrideForTest = (uid) async {
        loggedInUsers.add(uid);
      };
      BillingController.shared.getProductsOverrideForTest = (ids, category) async {
        queryLog.add('${category.name}:${ids.join(",")}');
        // Force subscription retry path for unlock_coin_ltc (return empty on nonSubscription, return product on subscription)
        if (category == ProductCategory.subscription &&
            ids.contains('monthly_miner_btc_t17e:monthly-plan')) {
          return [
            const StoreProduct(
              'monthly_miner_btc_t17e:monthly-plan',
              'Monthly BTC Cloud Rig',
              'Antminer T17e Monthly',
              39.99,
              '\$39.99',
              'USD',
              productCategory: ProductCategory.subscription,
              subscriptionPeriod: 'P1M',
            ),
          ];
        }
        if (category == ProductCategory.subscription && ids.contains('unlock_coin_ltc')) {
          return [
            const StoreProduct(
              'unlock_coin_ltc',
              'Unlock LTC',
              'Unlock Litecoin',
              9.99,
              '\$9.99',
              'USD',
              productCategory: ProductCategory.nonSubscription,
            ),
          ];
        }
        return [];
      };

      // Queue account binding BEFORE boot completes, and invoke boot() twice concurrently
      unawaited(BillingController.shared.bindAccount('uid_restart_42'));
      final b1 = BillingController.shared.boot();
      final b2 = BillingController.shared.boot();
      configGate.complete();
      await Future.wait([b1, b2]);

      // Deduplicated configure + replayed pending accountId
      expect(configureCalls, 1);
      expect(loggedInUsers, ['uid_restart_42']);

      // Persisted price strings ARE hydrated for instant display, but hasLiveProduct MUST stay false!
      expect(BillingController.shared.hasPriceDisplayCached('monthly_miner_btc_t17e'), true);
      expect(BillingController.shared.hasPriceDisplayCached('unlock_coin_ltc'), true);
      expect(
        BillingController.shared.displayPrice(39.99, sku: 'monthly_miner_btc_t17e'),
        '₹3,399.00',
      );
      expect(BillingController.shared.hasLiveProduct('monthly_miner_btc_t17e'), false);
      expect(BillingController.shared.hasLiveProduct('monthly_miner_btc_t17e:monthly-plan'), false);
      expect(BillingController.shared.hasLiveProduct('unlock_coin_ltc'), false);

      // prefetchProducts MUST NOT skip fetching just because persisted price strings exist
      await BillingController.shared.prefetchProducts([
        'monthly_miner_btc_t17e',
        'unlock_coin_ltc',
      ]);

      // Base-plan ID expanded AND cross-category retry executed for unlock_coin_ltc
      expect(
        queryLog.any((q) => q.startsWith('subscription:') && q.contains('monthly_miner_btc_t17e:monthly-plan')),
        true,
      );
      expect(
        queryLog.any((q) => q.startsWith('nonSubscription:') && q.contains('unlock_coin_ltc')),
        true,
      );
      expect(
        queryLog.any((q) => q.startsWith('subscription:') && q.contains('unlock_coin_ltc')),
        true,
      );

      // Live StoreProducts are now cached in memory and display prices updated
      expect(BillingController.shared.hasLiveProduct('monthly_miner_btc_t17e'), true);
      expect(BillingController.shared.hasLiveProduct('monthly_miner_btc_t17e:monthly-plan'), true);
      expect(BillingController.shared.hasLiveProduct('unlock_coin_ltc'), true);
      expect(
        BillingController.shared.displayPrice(39.99, sku: 'monthly_miner_btc_t17e'),
        '\$39.99',
      );
    } finally {
      BillingController.shared.resetForTest();
    }
  });

  test('BillingController.checkoutSku fetches on-demand across base-plan IDs and both categories when live cache is empty after restart',
      () async {
    BillingController.shared.resetForTest();
    try {
      await SessionStore.mergeCachedPrices({'weekly_miner_btc_t17e': '₹1,299.00'});

      final queryLog = <String>[];
      BillingController.shared.configureOverrideForTest = (_) async {};
      BillingController.shared.getProductsOverrideForTest = (ids, category) async {
        queryLog.add('${category.name}:${ids.join(",")}');
        return [];
      };

      // Do NOT call boot() or prefetchProducts() first: checkoutSku must await _ensureReady(),
      // expand :weekly-plan, query subscription then retry nonSubscription before reporting not found.
      final ok = await BillingController.shared.checkoutSku('weekly_miner_btc_t17e');
      expect(ok, false);
      expect(BillingController.shared.isReadyForTest, true);
      expect(BillingController.shared.hasPriceDisplayCached('weekly_miner_btc_t17e'), true);
      expect(BillingController.shared.hasLiveProduct('weekly_miner_btc_t17e'), false);
      expect(queryLog, [
        'subscription:weekly_miner_btc_t17e,weekly_miner_btc_t17e:weekly-plan',
        'nonSubscription:weekly_miner_btc_t17e,weekly_miner_btc_t17e:weekly-plan',
      ]);
      expect(
        BillingController.shared.lastFailureText,
        'Product not found in Google Play (weekly_miner_btc_t17e).',
      );
    } finally {
      BillingController.shared.resetForTest();
    }
  });

  testWidgets(
      'BoostReviewDialog (iOS Guideline 5.6.1) never blocks before boost and triggers native Apple review ONCE after boost while honoring global and per-user switches',
      (tester) async {
    int nativeReviewCalls = 0;
    BoostReviewDialog.requestNativeReviewOverrideForTest = () async {
      nativeReviewCalls++;
    };
    AdsCoordinator.shared.applySettingsForTest({'is_boost_review_enabled': true});

    late BuildContext capturedCtx;
    await tester.pumpWidget(
      MaterialApp(
        theme: PaletteTokens.buildTheme(),
        home: Builder(
          builder: (ctx) {
            capturedCtx = ctx;
            return const Scaffold(body: SizedBox.shrink());
          },
        ),
      ),
    );

    try {
      // 1) Pre-boost gate is disabled on iOS -> returns true immediately with zero custom dialog
      expect(await BoostReviewDialog.ensureReviewedBeforeBoost(capturedCtx, ticker: 'BTC'), true);
      expect(find.text('Enjoying MultiCoin?'), findsNothing);
      expect(nativeReviewCalls, 0);

      // 2) Post-boost call invokes native StoreKit review ONCE and persists locally
      expect(await BoostReviewDialog.requestPostBoostNativeReview(ticker: 'BTC'), true);
      expect(nativeReviewCalls, 1);
      expect(await SessionStore.hasCompletedBoostReview(), true);

      // 3) Second post-boost call never asks again
      expect(await BoostReviewDialog.requestPostBoostNativeReview(ticker: 'ETH'), false);
      expect(nativeReviewCalls, 1);

      // 4) Global Admin Panel iOS toggle OFF skips native review
      SharedPreferences.setMockInitialValues({});
      AdsCoordinator.shared.applySettingsForTest({'is_boost_review_enabled': false});
      expect(await BoostReviewDialog.requestPostBoostNativeReview(ticker: 'XMR'), false);
      expect(nativeReviewCalls, 1);

      // 5) Per-user override OFF skips native review even while global toggle is ON
      AdsCoordinator.shared.applySettingsForTest({'is_boost_review_enabled': true});
      await SessionStore.writeBoostReviewDisabled(true);
      expect(await BoostReviewDialog.requestPostBoostNativeReview(ticker: 'BTC'), false);
      expect(nativeReviewCalls, 1);
    } finally {
      BoostReviewDialog.requestNativeReviewOverrideForTest = null;
      AdsCoordinator.shared.applySettingsForTest({});
    }
  });

  testWidgets(
      'RigStorePage shows dynamic Monthly Output and RigOverviewPage switches between Weekly and Monthly Output by plan selection',
      (WidgetTester tester) async {
    HttpGateway.postOverrideForTest = (url, payload) async {
      if (url == EndpointRegistry.dashboardOverview) {
        return {
          'ResponseCode': 1,
          'data': {
            'coins': [
              {'symbol': 'BTC', 'coinType': 'free', 'isUnlocked': true},
            ],
          },
        };
      }
      if (url == EndpointRegistry.hardwareCatalog) {
        return {
          'ResponseCode': 1,
          'data': {
            'totalPH': 5280,
            'userPH': 36,
            'miners': [
              {
                '_id': 'rig_test_btc_1',
                'name': 'Antminer T17e Cloud Node (BTC)',
                'coinSymbol': 'BTC',
                'coinType': 'free',
                'isCoinUnlocked': true,
                'basePointsPerHour': 60,
                'power': 2900,
                'efficiency': 48.0,
                'MinerType': 'premium',
                'iconUrl': 'uploads/machines/rig_1.png',
                'cycleYieldUsd': 5.83,
                'weeklyOutputUsd': 81.67,
                'monthlyOutputUsd': 350.0,
              },
            ],
          },
        };
      }
      if (url == EndpointRegistry.rigTierPlans) {
        return {
          'ResponseCode': 1,
          'data': {
            'miner': {
              '_id': 'rig_test_btc_1',
              'monthlyOutputUsd': 420.0,
              'weeklyOutputUsd': 98.0,
            },
            'plans': [
              {
                '_id': 'wk_1',
                'android_id': 'weekly_miner_btc_t17e:weekly-plan',
                'name': 'Weekly Lease',
                'contractDays': 7,
                'ownershipType': 'rent',
                'price': 14.99,
              },
              {
                '_id': 'mo_1',
                'android_id': 'monthly_miner_btc_t17e:monthly-plan',
                'name': 'Monthly Lease',
                'contractDays': 30,
                'ownershipType': 'rent',
                'price': 39.99,
              },
              {
                '_id': 'own_1',
                'android_id': 'perm_buy_btc_t17e',
                'name': 'Permanent Ownership',
                'contractDays': 3650,
                'ownershipType': 'own',
                'price': 119.99,
              },
            ],
          },
        };
      }
      return null;
    };

    try {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      // 0) By default (show_usd_estimates: false), USD output bars are hidden
      AdsCoordinator.shared.applySettingsForTest({});
      await tester.pumpWidget(const MaterialApp(home: Scaffold(body: RigStorePage())));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('rig_card_monthly_output_rig_test_btc_1')), findsNothing);
      expect(find.text('Est. Monthly Output'), findsNothing);

      // 1) When show_usd_estimates: true, RigStorePage renders dynamic monthlyOutputUsd from Admin Panel config
      AdsCoordinator.shared.applySettingsForTest({'show_usd_estimates': true});
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('rig_card_monthly_output_rig_test_btc_1')), findsOneWidget);
      expect(find.text('Est. Monthly Output'), findsOneWidget);
      expect(find.text('~\$350.00 USDT / mo'), findsOneWidget);

      // 2) RigOverviewPage loads fresh server estimates (420/mo, 98/wk) and switches cleanly by tier selection
      await tester.pumpWidget(
        const MaterialApp(
          home: RigOverviewPage(
            unit: {
              '_id': 'rig_test_btc_1',
              'name': 'Antminer T17e Cloud Node (BTC)',
              'coinSymbol': 'BTC',
              'basePointsPerHour': 60,
              'power': 2900,
              'efficiency': 48.0,
              'MinerType': 'premium',
              'monthlyOutputUsd': 350.0,
              'weeklyOutputUsd': 81.67,
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Default selection is Monthly Lease -> shows Monthly Output from refreshed server response
      expect(find.byKey(const Key('rig_detail_output_label')), findsOneWidget);
      expect(find.text('Est. Monthly Output'), findsOneWidget);
      expect(find.text('~\$420.00 USDT / mo'), findsOneWidget);

      // Tap Weekly Lease -> switches to Weekly Output
      await tester.ensureVisible(find.text('Weekly Lease'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Weekly Lease'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('rig_detail_output_card')));
      await tester.pumpAndSettle();
      expect(find.text('Est. Weekly Output'), findsOneWidget);
      expect(find.text('~\$98.00 USDT / wk'), findsOneWidget);

      // Tap Permanent Ownership -> switches back to Monthly Output
      await tester.scrollUntilVisible(
        find.text('Permanent Ownership'),
        120,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Permanent Ownership'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const Key('rig_detail_output_card')),
        -120,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.text('Est. Monthly Output'), findsOneWidget);
      expect(find.text('~\$420.00 USDT / mo'), findsOneWidget);
    } finally {
      HttpGateway.postOverrideForTest = null;
    }
  });

  testWidgets(
      'AssetLedgerPage hides minimum withdrawal until any single coin reaches \$50 and blocks withdraw without leaking min',
      (WidgetTester tester) async {
    int withdrawApiCalls = 0;
    bool usdtAtFifty = false;

    HttpGateway.postOverrideForTest = (url, payload) async {
      if (url == EndpointRegistry.dashboardOverview) {
        return {
          'ResponseCode': 1,
          'data': {
            'user': {'showMinWithdraw': usdtAtFifty},
            'coins': [
              {
                'symbol': 'BTC',
                'price': '\$70,000.00',
                'priceUsd': 70000.0,
                'minWithdrawAmount': 0.1,
                'coinBalance': 0.0004, // $28 (< $50)
                'coinBalanceUsd': 28.0,
                'coinType': 'free',
              },
              {
                'symbol': 'USDT',
                'price': '\$1.00',
                'priceUsd': 1.0,
                'minWithdrawAmount': 7000.0,
                'coinBalance': usdtAtFifty ? 50.0 : 45.0,
                'coinBalanceUsd': usdtAtFifty ? 50.0 : 45.0,
                'coinType': 'free',
              },
            ],
          },
        };
      }
      if (url == EndpointRegistry.ledgerHistory) {
        return {
          'ResponseCode': 1,
          'data': [
            {
              'title': 'Withdrawal request - BTC',
              'type': 'withdraw',
              'sign': '-',
              'coinSymbol': 'BTC',
              'points': 3428516,
              'coinAmount': 0.244894,
              'createdAt': '2026-12-10T10:00:00.000Z',
              'metadata': {'requestedAmount': 0.244894, 'conversionRate': 14000000},
            },
          ],
        };
      }
      if (url == EndpointRegistry.submitWithdrawal) {
        withdrawApiCalls++;
        return {'ResponseCode': 0, 'ResponseMsg': 'Blocked'};
      }
      return null;
    };

    try {
      // 1) Below $50 on every single coin ($28 BTC + $45 USDT): min withdrawal MUST be hidden everywhere
      await tester.pumpWidget(const MaterialApp(home: Scaffold(body: AssetLedgerPage())));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('wallet_card_min_withdraw_badge')), findsNothing);
      expect(find.textContaining('Min:'), findsNothing);
      expect(find.text('-0.244894 BTC'), findsOneWidget);

      // Open withdrawal sheet -> min label & min hint still hidden
      await tester.tap(find.text(BrandCopy.withdrawCta));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('wallet_drawer_min_withdraw_label')), findsNothing);
      expect(find.textContaining('Min:'), findsNothing);
      expect(find.text('Enter amount in BTC'), findsOneWidget);

      // Try submitting withdrawal -> blocked locally with friendly message, never hits API
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), 'bc1qtestaddress123456789');
      await tester.enterText(fields.at(1), '0.0002');
      await tester.ensureVisible(find.text('Confirm Withdrawal'));
      await tester.tap(find.text('Confirm Withdrawal'));
      await tester.pumpAndSettle();
      expect(withdrawApiCalls, 0);

      // Close withdrawal drawer cleanly
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pumpAndSettle();

      // 2) Reach $50 on a single coin (USDT = $50) -> min withdrawal now revealed on both card & drawer
      usdtAtFifty = true;
      await tester.pumpWidget(const MaterialApp(key: ValueKey('wallet_50'), home: Scaffold(body: AssetLedgerPage())));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('wallet_card_min_withdraw_badge')), findsOneWidget);
      expect(find.text('Min: 0.1 BTC'), findsOneWidget);

      await tester.tap(find.text(BrandCopy.withdrawCta));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('wallet_drawer_min_withdraw_label')), findsOneWidget);
      expect(find.text('e.g. 0.1'), findsOneWidget);
    } finally {
      HttpGateway.postOverrideForTest = null;
    }
  });

  testWidgets(
      'RigOverviewPage hides bottom CTA while loading and reveals direct local Play Store price with zero USD flash',
      (WidgetTester tester) async {
    BillingController.shared.resetForTest();
    final storeGate = Completer<void>();

    BillingController.shared.configureOverrideForTest = (_) async {};
    BillingController.shared.getProductsOverrideForTest = (ids, category) async {
      await storeGate.future;
      if (category == ProductCategory.subscription) {
        return const [
          StoreProduct(
            'weekly_miner_btc_s21_immersion:weekly-plan',
            'Weekly BTC Immersion',
            'Antminer S21 XP Immersion Weekly',
            1550.0,
            '₹1,550.00',
            'INR',
            productCategory: ProductCategory.subscription,
            subscriptionPeriod: 'P1W',
          ),
          StoreProduct(
            'monthly_miner_btc_s21_immersion:monthly-plan',
            'Monthly BTC Immersion',
            'Antminer S21 XP Immersion Monthly',
            4400.0,
            '₹4,400.00',
            'INR',
            productCategory: ProductCategory.subscription,
            subscriptionPeriod: 'P1M',
          ),
        ];
      }
      return const [
        StoreProduct(
          'perm_buy_btc_s21_immersion',
          'Lifetime BTC Immersion',
          'Antminer S21 XP Immersion Lifetime',
          12600.0,
          '₹12,600.00',
          'INR',
          productCategory: ProductCategory.nonSubscription,
        ),
      ];
    };

    HttpGateway.postOverrideForTest = (url, payload) async {
      if (url == EndpointRegistry.rigTierPlans) {
        return {
          'ResponseCode': 1,
          'data': {
            'miner': {
              'monthlyOutputUsd': 360.0,
              'weeklyOutputUsd': 84.0,
            },
            'plans': [
              {
                '_id': 'p_wk',
                'android_id': 'weekly_miner_btc_s21_immersion',
                'contractDays': 7,
                'ownershipType': 'rent',
                'price': 21.99,
              },
              {
                '_id': 'p_mo',
                'android_id': 'monthly_miner_btc_s21_immersion',
                'contractDays': 30,
                'ownershipType': 'rent',
                'price': 64.99,
              },
              {
                '_id': 'p_own',
                'android_id': 'perm_buy_btc_s21_immersion',
                'contractDays': 3650,
                'ownershipType': 'own',
                'price': 179.99,
              },
            ],
          },
        };
      }
      return null;
    };

    try {
      await tester.pumpWidget(
        const MaterialApp(
          home: RigOverviewPage(
            unit: {
              '_id': 'rig_immersion_test',
              'name': 'Antminer S21 XP Immersion (BTC)',
              'coinSymbol': 'BTC',
              'basePointsPerHour': 720,
              'power': 6400,
              'efficiency': 11.5,
              'MinerType': 'premium',
              'monthlyOutputUsd': 360.0,
              'weeklyOutputUsd': 84.0,
            },
          ),
        ),
      );
      await tester.pump();

      // While Play Store local prices are still loading:
      // Bottom CTA must NOT be visible and NO USD fallback price should flash!
      expect(find.byKey(const Key('rig_detail_bottom_cta')), findsNothing);
      expect(find.textContaining('\$64.99'), findsNothing);
      expect(find.textContaining('\$21.99'), findsNothing);
      expect(find.textContaining('\$179.99'), findsNothing);
      expect(find.text('Loading plans & local prices...'), findsOneWidget);

      // Release Play Store local prices -> both cards and bottom CTA appear with ₹ directly
      storeGate.complete();
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('rig_detail_bottom_cta')), findsOneWidget);
      expect(find.text('Monthly Lease • ₹4,400.00'), findsOneWidget);
      expect(find.text('₹1,550.00'), findsOneWidget);
      await tester.drag(find.byType(ListView), const Offset(0, -350));
      await tester.pumpAndSettle();
      expect(find.text('₹4,400.00'), findsOneWidget);
      expect(find.text('₹12,600.00'), findsOneWidget);
      expect(find.textContaining('\$64.99'), findsNothing);
    } finally {
      HttpGateway.postOverrideForTest = null;
      BillingController.shared.resetForTest();
    }
  });

  testWidgets(
      'AutoMinerActivationSheet queries consumable nonSubscription SKU without USD flash and MiningReactorPanel displays Autopilot 24/7',
      (WidgetTester tester) async {
    BillingController.shared.resetForTest();
    final storeGate = Completer<void>();
    ProductCategory? queriedCategory;

    BillingController.shared.configureOverrideForTest = (_) async {};
    BillingController.shared.getProductsOverrideForTest = (ids, category) async {
      queriedCategory = category;
      await storeGate.future;
      return const [
        StoreProduct(
          'auto_miner_btc',
          'BTC Auto Miner - 24/7 Autopilot',
          'Nonstop 12h BTC autopilot',
          2100.0,
          '₹2,100.00',
          'INR',
          productCategory: ProductCategory.nonSubscription,
        ),
      ];
    };

    try {
      // 1) AutoMinerActivationSheet hides price until Play Store local price arrives
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: AutoMinerActivationSheet(
              coinId: '6b18e58215ef280f44fbc760',
              coinTicker: 'BTC',
              coinName: 'Bitcoin',
              hashSpeed: 420,
              estCycleUsd: 12.0,
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.byKey(const Key('auto_miner_price_loading')), findsOneWidget);
      expect(find.byKey(const Key('auto_miner_confirm_cta')), findsNothing);
      expect(find.textContaining('\$29.99'), findsNothing);
      expect(queriedCategory, ProductCategory.nonSubscription);

      storeGate.complete();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byKey(const Key('auto_miner_confirm_cta')), findsOneWidget);
      expect(find.text('Activate BTC Auto Miner • ₹2,100.00'), findsOneWidget);
      expect(find.textContaining('24H NON-STOP OUTPUT'), findsNothing);
      expect(find.textContaining('30-DAY CONTINUOUS'), findsNothing);

      // 1B) AutoMinerBannerCard renders cleanly on a narrow 320px phone without text clipping or output numbers
      tester.view.physicalSize = const Size(320, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: AutoMinerBannerCard(
                coinTicker: 'BTC',
                coinName: 'Bitcoin',
                coinUnlocked: true,
                autoMineActive: false,
                estCycleUsd: 12.0,
                tabVisible: false,
                onTap: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('BTC Auto Miner'), findsOneWidget);
      expect(find.text('24/7 AUTO'), findsOneWidget);
      expect(find.text('Activate BTC Auto Miner • ₹2,100.00'), findsOneWidget);
      expect(find.textContaining('USDT / day'), findsNothing);

      // 2) MiningReactorPanel shows AUTOPILOT 24/7 & ∞ AUTO when autoMineActive is true
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MiningReactorPanel(
              hashSpeed: 420,
              cycleRunning: true,
              autoMineActive: true,
              countdownLabel: '11:59:59',
              assetTicker: 'BTC',
              assetName: 'Bitcoin',
              onCoreTap: () {},
              tabVisible: false,
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('AUTOPILOT 24/7'), findsOneWidget);
      expect(find.text('∞ AUTO'), findsOneWidget);
      expect(find.text('Auto-restarts next 12h cycle'), findsOneWidget);
    } finally {
      BillingController.shared.resetForTest();
    }
  });

  test('AdsCoordinator shortens 5m billing mute via force=true and triggers App Open on paused->resumed', () async {
    SessionStore.adFreeState.value = false;
    AdsCoordinator.shared.resetClickStateForTest();
    AdsCoordinator.shared.completeSplashPhase();
    AdsCoordinator.shared.applySettingsForTest({
      'is_ads_enabled': true,
      'placements': {'app_open': true},
      'global_ad_units': {'app_open': 'unit_app_open_live'},
    });

    int resumeShowCount = 0;
    AdsCoordinator.shared.resumeAppOpenShowOverride = () => resumeShowCount++;

    try {
      // 1) Simulate BillingController locking 5m mute during checkout, then shortening on cancel/close
      AdsCoordinator.shared.pauseAppOpenResume(const Duration(minutes: 5));
      expect(AdsCoordinator.shared.isAppOpenPaused, true);

      // Without force=true, shorter duration does not shorten an active longer mute
      AdsCoordinator.shared.pauseAppOpenResume(const Duration(milliseconds: 50));
      expect(AdsCoordinator.shared.isAppOpenPaused, true);

      // With force=true (used by BillingController.finally), it replaces the 5m lock immediately
      AdsCoordinator.shared.pauseAppOpenResume(const Duration(milliseconds: 50), true);
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(AdsCoordinator.shared.isAppOpenPaused, false);

      // 2) Resuming without prior backgrounding (e.g. notification shade flicker) does NOT trigger App Open
      AdsCoordinator.shared.didChangeAppLifecycleState(AppLifecycleState.inactive);
      AdsCoordinator.shared.didChangeAppLifecycleState(AppLifecycleState.resumed);
      expect(resumeShowCount, 0);

      // 3) True background (paused) -> foreground (resumed) triggers App Open cleanly
      AdsCoordinator.shared.didChangeAppLifecycleState(AppLifecycleState.paused);
      AdsCoordinator.shared.didChangeAppLifecycleState(AppLifecycleState.resumed);
      expect(resumeShowCount, 1);

      // 4) VIP users never see resume App Open ads
      SessionStore.adFreeState.value = true;
      AdsCoordinator.shared.didChangeAppLifecycleState(AppLifecycleState.paused);
      AdsCoordinator.shared.didChangeAppLifecycleState(AppLifecycleState.resumed);
      expect(resumeShowCount, 1);
    } finally {
      SessionStore.adFreeState.value = false;
      AdsCoordinator.shared.resetClickStateForTest();
      AdsCoordinator.shared.applySettingsForTest({});
    }
  });

  testWidgets(
      'MiningHubPage shows custom notification permission dialog on Home once and requests OS permission only on Enable',
      (WidgetTester tester) async {
    int osPermissionRequests = 0;
    PushDispatcher.shared.needsPermissionOverrideForTest = () async => true;
    PushDispatcher.shared.requestPermissionOverrideForTest = () async {
      osPermissionRequests++;
      return true;
    };

    try {
      // 1) Maybe Later dismisses cleanly without requesting OS permission
      bool? maybeLaterResult;
      await tester.pumpWidget(
        MaterialApp(
          theme: PaletteTokens.buildTheme(),
          home: Builder(
            builder: (ctx) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  maybeLaterResult = await showNotificationPermissionDialog(ctx);
                },
                child: const Text('OpenNotifModal'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('OpenNotifModal'));
      await tester.pumpAndSettle();
      expect(
        find.text('Enable notifications to get notified when your mining session ends.'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('notif_dialog_later_btn')));
      await tester.pumpAndSettle();
      expect(maybeLaterResult, false);
      expect(osPermissionRequests, 0);

      // 2) MiningHubPage triggers custom dialog after settling, Enable invokes OS request & persists once
      await tester.pumpWidget(
        MaterialApp(
          theme: PaletteTokens.buildTheme(),
          home: Scaffold(
            body: MiningHubPage(onSyncRequested: () {}, tabActive: true),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 800));
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.byKey(const Key('notification_permission_dialog')), findsOneWidget);
      expect(
        find.text('Enable notifications to get notified when your mining session ends.'),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('notif_dialog_enable_btn')));
      await tester.pump(const Duration(milliseconds: 200));

      expect(osPermissionRequests, 1);
      expect(await SessionStore.hasPromptedNotificationPermission(), true);
      expect(await SessionStore.hasStartMiningNotifReprompted(), true);
    } finally {
      PushDispatcher.shared.needsPermissionOverrideForTest = null;
      PushDispatcher.shared.requestPermissionOverrideForTest = null;
    }
  });

  testWidgets(
      'MiningHubPage re-prompts notification dialog once AFTER mining starts following Maybe Later if still disabled',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    SharedPreferences.setMockInitialValues({});
    AdsCoordinator.shared.applySettingsForTest({'is_ads_enabled': false});
    int osPermissionRequests = 0;
    PushDispatcher.shared.needsPermissionOverrideForTest = () async => true;
    PushDispatcher.shared.requestPermissionOverrideForTest = () async {
      osPermissionRequests++;
      return true;
    };

    final startCycleGate = Completer<Map<String, dynamic>?>();
    int startCalls = 0;
    HttpGateway.postOverrideForTest = (url, payload) async {
      if (url == EndpointRegistry.initiateCycle) {
        startCalls++;
        if (startCalls == 1) {
          return startCycleGate.future;
        }
        return {'ResponseCode': 1, 'ResponseMsg': 'Mining started'};
      }
      return null;
    };

    try {
      await tester.pumpWidget(
        MaterialApp(
          theme: PaletteTokens.buildTheme(),
          home: Scaffold(
            body: MiningHubPage(onSyncRequested: () {}, tabActive: true),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 800));
      await tester.pump(const Duration(milliseconds: 200));

      // 1) Initial Home prompt -> user taps Maybe Later
      expect(find.byKey(const Key('notification_permission_dialog')), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('notif_dialog_later_btn')));
      await tester.tap(find.byKey(const Key('notif_dialog_later_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const Key('notification_permission_dialog')), findsNothing);
      expect(osPermissionRequests, 0);
      expect(await SessionStore.hasPromptedNotificationPermission(), true);
      expect(await SessionStore.hasStartMiningNotifReprompted(), false);

      // 2) Tap Start Mining -> MUST NOT prompt BEFORE mining starts
      final startBtn = find.text('Start Mining');
      await tester.ensureVisible(startBtn);
      await tester.tap(startBtn);
      await tester.pump(const Duration(milliseconds: 100));
      expect(startCalls, 1);
      expect(find.byKey(const Key('notification_permission_dialog')), findsNothing);

      // 3) Mining cycle API succeeds -> re-prompts ONCE AFTER mining has started
      startCycleGate.complete({'ResponseCode': 1, 'ResponseMsg': 'Mining started'});
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.byKey(const Key('notification_permission_dialog')), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('notif_dialog_enable_btn')));
      await tester.tap(find.byKey(const Key('notif_dialog_enable_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(osPermissionRequests, 1);
      expect(await SessionStore.hasStartMiningNotifReprompted(), true);

      // 4) Switch to USDT and start mining a 2nd time -> never re-prompts again
      await tester.tap(find.text('USDT').first);
      await tester.pump(const Duration(milliseconds: 200));
      final startUsdt = find.text('Start Mining');
      await tester.ensureVisible(startUsdt);
      await tester.tap(startUsdt);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(startCalls, 2);
      expect(find.byKey(const Key('notification_permission_dialog')), findsNothing);
      expect(osPermissionRequests, 1);
    } finally {
      HttpGateway.postOverrideForTest = null;
      HttpGateway.resetMemoryCache();
      PushDispatcher.shared.needsPermissionOverrideForTest = null;
      PushDispatcher.shared.requestPermissionOverrideForTest = null;
    }
  });

  testWidgets(
      'show_onboarding and show_usd_estimates default OFF and IntroWalkthroughPage hides payout slide when wallet tab is OFF',
      (WidgetTester tester) async {
    AdsCoordinator.shared.applySettingsForTest({});
    expect(AdsCoordinator.shared.showOnboarding, false);
    expect(AdsCoordinator.shared.showUsdEstimates, false);
    expect(AdsCoordinator.shared.showWalletTab, false);

    // MiningReactorPanel hides USDT / 12h pill when show_usd_estimates is OFF, reveals when ON
    await tester.pumpWidget(
      MaterialApp(
        theme: PaletteTokens.buildTheme(),
        home: Scaffold(
          body: MiningReactorPanel(
            hashSpeed: 36,
            cycleRunning: false,
            assetLocked: false,
            unlockCostUsd: 0,
            countdownLabel: '12:00:00',
            assetTicker: 'BTC',
            assetName: 'Bitcoin',
            estCycleUsd: 0.30,
            onCoreTap: () {},
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byKey(const Key('reactor_est_cycle_usd_pill')), findsNothing);

    AdsCoordinator.shared.applySettingsForTest({'show_usd_estimates': true});
    await tester.pump();
    expect(find.byKey(const Key('reactor_est_cycle_usd_pill')), findsOneWidget);

    // IntroWalkthroughPage omits Slide 4 (DIRECT PAYOUTS) when show_wallet_tab is OFF
    AdsCoordinator.shared.applySettingsForTest({'show_onboarding': true, 'show_wallet_tab': false});
    bool finished = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: PaletteTokens.buildTheme(),
        home: IntroWalkthroughPage(onFinish: () => finished = true),
      ),
    );
    await tester.pumpAndSettle();
    // Advance through 3 slides: 0 -> 1 -> 2 -> finish (never showing DIRECT PAYOUTS)
    for (int i = 0; i < 3; i++) {
      expect(find.text('DIRECT PAYOUTS'), findsNothing);
      final cta = i < 2 ? find.text('Continue') : find.text('Enter MultiCoin');
      await tester.tap(cta);
      await tester.pumpAndSettle();
    }
    expect(finished, true);
  });

  test('CloudNodeDirectory computes deterministic latencies, selects fastest region, and resolves clusters cleanly', () {
    final latencies = CloudNodeDirectory.computeLatencies(measuredBaseMs: 30);
    expect(latencies.length, CloudNodeDirectory.clusters.length);
    for (final ms in latencies.values) {
      expect(ms, greaterThanOrEqualTo(18));
    }
    final bestId = CloudNodeDirectory.fastestClusterId(latencies);
    expect(bestId, 'zurich_alpine'); // lowest baseOffsetMs (11ms)
    expect(CloudNodeDirectory.byId(bestId).zoneCode, 'EU-CENT-1');
  });

  testWidgets('MarketIntelPage renders live network stats, switches to Global Cloud Nodes and persists selected region cleanly',
      (WidgetTester tester) async {
    MarketIntelService.shared.httpGetOverrideForTest = (_) async {
      throw Exception('offline_test');
    };
    RotatingCloudGlobe.disableContinuousSpinForTest = true;
    try {
      await tester.pumpWidget(
        MaterialApp(
          theme: PaletteTokens.buildTheme(),
          home: const Scaffold(body: MarketIntelPage()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('MULTI-COIN LIVE WATCHLIST'), findsOneWidget);
      expect(find.text('Bitcoin'), findsOneWidget);

      // Switch to Cloud Nodes segment
      await tester.tap(find.byKey(const Key('intel_segment_1')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('cloud_nodes_hero_card')), findsOneWidget);
      expect(find.byKey(const Key('rotating_cloud_globe')), findsOneWidget);
      expect(find.text('SELECT CLOUD REGION'), findsOneWidget);

      // Tap Singapore Optical Core -> becomes active region and persists locally
      final sgCard = find.byKey(const Key('cloud_node_card_singapore_edge'));
      await tester.drag(find.byType(ListView).first, const Offset(0, -850));
      await tester.pumpAndSettle();
      await tester.ensureVisible(sgCard);
      await tester.pumpAndSettle();
      await tester.tap(sgCard);
      await tester.pumpAndSettle();
      expect(await SessionStore.readSelectedCloudNodeId(), 'singapore_edge');
      expect(SessionStore.selectedCloudNodeNotifier.value, 'singapore_edge');

      // Switch to Academy segment
      await tester.drag(find.byType(ListView).first, const Offset(0, 950));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('intel_segment_2')));
      await tester.pumpAndSettle();
      expect(find.text('MINING ACADEMY & GLOSSARY'), findsOneWidget);
    } finally {
      RotatingCloudGlobe.disableContinuousSpinForTest = false;
      MarketIntelService.shared.httpGetOverrideForTest = null;
      await SessionStore.saveSelectedCloudNodeId('iceland_hydro');
    }
  });

  testWidgets('AccessPortalPage displays Explore as Guest when allow_guest_mode is enabled and CoinDeckShell toggles Intel tab',
      (WidgetTester tester) async {
    bool enteredGuest = false;
    AdsCoordinator.shared.applySettingsForTest({
      'allow_guest_mode': true,
      'show_market_tools_tab': true,
      'show_fleet_analytics': true,
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: PaletteTokens.buildTheme(),
        home: AccessPortalPage(
          onSignedIn: () {},
          onContinueAsGuest: () => enteredGuest = true,
        ),
      ),
    );
    await tester.pump();
    final guestBtn = find.byKey(const Key('guest_explore_btn'));
    expect(guestBtn, findsOneWidget);
    await tester.ensureVisible(guestBtn);
    await tester.tap(guestBtn);
    expect(enteredGuest, true);

    await tester.pumpWidget(
      MaterialApp(
        theme: PaletteTokens.buildTheme(),
        home: CoinDeckShell(
          handle: 'Guest Explorer',
          isGuest: true,
          onSignOut: () {},
          onRequireSignIn: () {},
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Intel'), findsOneWidget);
    expect(find.text('Mine'), findsOneWidget);
    expect(find.text('Rigs'), findsOneWidget);
    expect(find.text('Account'), findsOneWidget);
    expect(find.text('Wallet'), findsNothing);

    // Tapping a login-gated action in Guest Mode shows contextual Sign-In dialog instead of abrupt redirect
    int signInRedirectCount = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: PaletteTokens.buildTheme(),
        home: Scaffold(
          body: MiningHubPage(
            onSyncRequested: () {},
            tabActive: true,
            isGuest: true,
            onRequireSignIn: () => signInRedirectCount++,
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));
    final startBtn = find.text('Start Mining');
    await tester.ensureVisible(startBtn);
    await tester.tap(startBtn);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byKey(const Key('sign_in_required_dialog')), findsOneWidget);
    expect(find.text('Sign In to Start BTC Mining'), findsOneWidget);
    expect(signInRedirectCount, 0);

    // Tapping Continue Exploring dismisses dialog without redirecting
    await tester.tap(find.byKey(const Key('signin_dialog_later_btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('sign_in_required_dialog')), findsNothing);
    expect(signInRedirectCount, 0);

    // Tapping Start Mining again and choosing Sign In triggers redirect cleanly
    await tester.tap(startBtn);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const Key('signin_dialog_proceed_btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(signInRedirectCount, 1);

    AdsCoordinator.shared.applySettingsForTest({});
  });

  testWidgets('disable_ads_in_guest_mode suppresses ads in Guest Mode and restores them when OFF or signed in',
      (WidgetTester tester) async {
    SessionStore.adFreeState.value = false;
    SessionStore.guestModeState.value = true;
    AdsCoordinator.shared.resetClickStateForTest(tapCounter: 2);
    AdsCoordinator.shared.applySettingsForTest({
      'is_ads_enabled': true,
      'disable_ads_in_guest_mode': true,
      'click_count_threshold': 3,
      'time_gap_seconds': 0,
      'placements': {'interstitial': true, 'app_open': true},
      'global_ad_units': {'interstitial': 'unit_ios_inter'},
    });

    late BuildContext capturedCtx;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (ctx) {
            capturedCtx = ctx;
            return const Scaffold(body: SizedBox.shrink());
          },
        ),
      ),
    );

    int shown = 0;
    int continued = 0;
    try {
      AdsCoordinator.shared.clickAdShowOverride = (_, _, _) async {
        shown++;
        return true;
      };

      // Guest mode + disable_ads_in_guest_mode: true -> ads suppressed
      expect(AdsCoordinator.shared.isAdsSuppressedForSession, true);
      expect(AdsCoordinator.shared.shouldShowSplashAd(isFirstLaunch: false), false);
      AdsCoordinator.shared.registerActionTap(
        context: capturedCtx,
        placement: 'tab_switch',
        onContinue: () => continued++,
      );
      await tester.pump();
      expect(shown, 0);
      expect(continued, 1);

      // Flipping disable_ads_in_guest_mode: false -> ads active even in Guest Mode
      AdsCoordinator.shared.resetClickStateForTest(tapCounter: 2);
      AdsCoordinator.shared.applySettingsForTest({
        'is_ads_enabled': true,
        'disable_ads_in_guest_mode': false,
        'click_count_threshold': 3,
        'time_gap_seconds': 0,
        'placements': {'interstitial': true, 'app_open': true},
        'global_ad_units': {'interstitial': 'unit_ios_inter'},
      });
      expect(AdsCoordinator.shared.isAdsSuppressedForSession, false);
      AdsCoordinator.shared.registerActionTap(
        context: capturedCtx,
        placement: 'tab_switch',
        onContinue: () => continued++,
      );
      await tester.pump();
      expect(shown, 1);
      expect(continued, 2);

      // Exiting Guest Mode (signed in) restores ads even when disable_ads_in_guest_mode is true
      SessionStore.guestModeState.value = false;
      AdsCoordinator.shared.applySettingsForTest({
        'is_ads_enabled': true,
        'disable_ads_in_guest_mode': true,
      });
      expect(AdsCoordinator.shared.isAdsSuppressedForSession, false);
    } finally {
      SessionStore.guestModeState.value = false;
      AdsCoordinator.shared.clickAdShowOverride = null;
      AdsCoordinator.shared.applySettingsForTest({});
    }
  });

  test('formatBrandSafeRigName removes third-party hardware trademarks while preserving model codes', () {
    expect(
      formatBrandSafeRigName('Antminer S21 Hydro (BTC)'),
      'MultiCore S21 Hydro (BTC)',
    );
    expect(
      formatBrandSafeRigName('WhatsMiner M63S Hydro (USDT)'),
      'HyperNode M63S Hydro (USDT)',
    );
    expect(
      formatBrandSafeRigName('Bitmain Quantum Rack Pod (BTC)'),
      'MultiCoin Quantum Rack Pod (BTC)',
    );
    expect(
      formatBrandSafeRigName('Jasminer X44 Quantum Pod (ETH)'),
      'OptiCore X44 Quantum Pod (ETH)',
    );
    expect(
      formatBrandSafeRigName('VolcMiner D1 Quantum Pod (LTC)'),
      'PulseCore D1 Quantum Pod (LTC)',
    );
    expect(
      formatBrandSafeRigName('Avalon A1366 Pro (LTC)'),
      'CloudBlade A1366 Pro (LTC)',
    );
    expect(
      formatBrandSafeRigName('AvalonMiner A1246 Node (ETH)'),
      'CloudBlade A1246 Node (ETH)',
    );
  });

  testWidgets(
      'iPad Landscape (1180x820) and Portrait (768x1024) render adaptive side rail and 2-column layouts with zero overflows',
      (WidgetTester tester) async {
    RotatingCloudGlobe.disableContinuousSpinForTest = true;
    MarketIntelService.shared.httpGetOverrideForTest = (_) async {
      throw Exception('offline_test');
    };
    AdsCoordinator.shared.applySettingsForTest({
      'allow_guest_mode': true,
      'show_market_tools_tab': true,
      'show_fleet_analytics': true,
      'show_wallet_tab': false,
    });

    try {
      // 1) iPad Landscape (1180x820) -> Side Navigation Rail + 2-column Mining Hub + 2-column Cloud Nodes + 2-column Rig Store
      tester.view.physicalSize = const Size(1180, 820);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: PaletteTokens.buildTheme(),
          home: CoinDeckShell(
            handle: 'iPad Reviewer',
            isGuest: true,
            onSignOut: () {},
            onRequireSignIn: () {},
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.byKey(const Key('ipad_side_nav_rail')), findsOneWidget);
      expect(find.byKey(const Key('mining_hub_tablet_layout')), findsOneWidget);

      // Switch to Intel -> Cloud Nodes on iPad Landscape
      await tester.tap(find.text('Intel'));
      await tester.pump(const Duration(milliseconds: 250));
      await tester.tap(find.byKey(const Key('intel_segment_1')));
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.byKey(const Key('rotating_cloud_globe')), findsOneWidget);
      expect(find.byKey(const Key('cloud_nodes_hero_card')), findsOneWidget);

      // Switch to Rigs on iPad Landscape -> renders 2-column grid
      await tester.tap(find.text('Rigs'));
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.byKey(const Key('rig_store_tablet_grid')), findsOneWidget);
      expect(find.textContaining('Antminer'), findsNothing);
      expect(find.textContaining('WhatsMiner'), findsNothing);

      // 2) iPad Portrait (768x1024) -> bottom bar + 2-column Mining Hub cleanly without overflow
      tester.view.physicalSize = const Size(768, 1024);
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.byKey(const Key('ipad_side_nav_rail')), findsNothing);
      expect(find.byKey(const Key('rig_store_tablet_grid')), findsOneWidget);
    } finally {
      RotatingCloudGlobe.disableContinuousSpinForTest = false;
      MarketIntelService.shared.httpGetOverrideForTest = null;
      AdsCoordinator.shared.applySettingsForTest({});
    }
  });
}
