import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_core/firebase_core.dart';
import 'components/brand_app_bar.dart';
import 'components/dock_banner_slot.dart';
import 'components/responsive_frame.dart';
import 'components/sign_in_required_dialog.dart';
import 'config/brand_copy.dart';
import 'config/palette_tokens.dart';
import 'data/local/session_store.dart';
import 'data/remote/http_gateway.dart';
import 'engine/ads_coordinator.dart';
import 'engine/billing_controller.dart';
import 'engine/push_dispatcher.dart';
import 'engine/telemetry_tracker.dart';
import 'pages/access/access_portal_page.dart';
import 'pages/account/account_center_page.dart';
import 'pages/intel/market_intel_page.dart';
import 'pages/launch/launch_splash_page.dart';
import 'pages/mining/mining_hub_page.dart';
import 'pages/store/rig_store_page.dart';
import 'pages/vip/ad_free_pass_page.dart';
import 'pages/walkthrough/intro_walkthrough_page.dart';
import 'pages/wallet/asset_ledger_page.dart';

void main() async {
  if (kReleaseMode) {
    debugPrint = (String? message, {int? wrapWidth}) {};
  }
  WidgetsFlutterBinding.ensureInitialized();
  final firstView = WidgetsBinding.instance.platformDispatcher.views.firstOrNull;
  final shortestLogicalSide = firstView != null && firstView.devicePixelRatio > 0
      ? firstView.physicalSize.shortestSide / firstView.devicePixelRatio
      : 400.0;
  if (shortestLogicalSide < 600.0) {
    await SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
    ]);
  } else {
    // Allow all orientations cleanly on iPad / tablet windows (Apple Split View compliance)
    await SystemChrome.setPreferredOrientations(DeviceOrientation.values);
  }
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.dark,
      statusBarBrightness: Brightness.light,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarIconBrightness: Brightness.dark,
      systemNavigationBarContrastEnforced: false,
    ),
  );

  try {
    await Firebase.initializeApp();
    await TelemetryTracker.shared.boot();
  } catch (e) {
    if (kDebugMode) debugPrint("Firebase safe fallback: $e");
  }

  unawaited(BillingController.shared.boot().catchError((e) {
    if (kDebugMode) debugPrint("Billing safe fallback: $e");
  }));

  unawaited(PushDispatcher.shared.boot().catchError((e) {
    if (kDebugMode) debugPrint("Push safe fallback: $e");
  }));

  unawaited(AdsCoordinator.shared.boot().then((_) {
    AdsCoordinator.shared.fetchRemoteConfig();
  }).catchError((e) {
    if (kDebugMode) debugPrint("AdsCoordinator safe fallback: $e");
  }));

  runApp(const MultiCoinRootApp());
}

class MultiCoinRootApp extends StatelessWidget {
  const MultiCoinRootApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: BrandCopy.brandTitle,
      debugShowCheckedModeBanner: false,
      theme: PaletteTokens.buildTheme(),
      navigatorObservers: [TelemetryTracker.shared.routeObserver],
      home: const SessionRouterGate(),
    );
  }
}

class SessionRouterGate extends StatefulWidget {
  const SessionRouterGate({super.key});

  @override
  State<SessionRouterGate> createState() => _SessionRouterGateState();
}

class _SessionRouterGateState extends State<SessionRouterGate> {
  bool _showSplash = true;
  bool _introFinished = false;
  bool _signedIn = false;
  bool _guestMode = false;
  String _handle = "Miner";

  @override
  void initState() {
    super.initState();
    HttpGateway.sessionExpiredSignal.addListener(_handleSessionExpiry);
    _syncSessionState(bindServices: true);
  }

  @override
  void dispose() {
    HttpGateway.sessionExpiredSignal.removeListener(_handleSessionExpiry);
    super.dispose();
  }

  void _handleSessionExpiry() {
    if (!mounted) return;
    setState(() {
      _signedIn = false;
      _guestMode = false;
      _showSplash = false;
    });
  }

  Future<void> _syncSessionState({bool bindServices = false}) async {
    final intro = await SessionStore.hasCompletedIntro();
    final authed = await SessionStore.hasActiveSession();
    final name = await SessionStore.readHandle();
    final uid = await SessionStore.readAccountId();
    if (bindServices && authed && uid != null && uid.isNotEmpty) {
      unawaited(TelemetryTracker.shared.setUserId(uid));
      unawaited(BillingController.shared.bindAccount(uid));
      unawaited(PushDispatcher.shared.syncTokenWithServer());
    }
    if (!mounted) return;
    setState(() {
      _introFinished = intro;
      _signedIn = authed;
      if (authed) {
        _guestMode = false;
        _handle = name;
      } else if (!_guestMode) {
        _handle = name;
      }
    });
  }

  Future<void> _enterGuestMode() async {
    SessionStore.guestModeState.value = true;
    if (!mounted) return;
    setState(() {
      _guestMode = true;
      _handle = "Guest Explorer";
    });
  }

  Future<void> _exitGuestForSignIn() async {
    SessionStore.guestModeState.value = false;
    if (!mounted) return;
    setState(() {
      _guestMode = false;
    });
  }

  Future<void> _onSplashDone() async {
    await _syncSessionState(bindServices: false);
    if (mounted) setState(() => _showSplash = false);
  }

  Future<void> _onIntroDone() async {
    await SessionStore.markIntroCompleted(true);
    await _syncSessionState(bindServices: false);
    if (mounted) setState(() => _introFinished = true);
  }

  @override
  Widget build(BuildContext context) {
    if (_showSplash) {
      return LaunchSplashPage(onReady: _onSplashDone);
    }
    if (!_introFinished && AdsCoordinator.shared.showOnboarding) {
      return IntroWalkthroughPage(onFinish: _onIntroDone);
    }
    if (!_signedIn && !_guestMode) {
      return AccessPortalPage(
        onSignedIn: () => _syncSessionState(bindServices: true),
        onContinueAsGuest: _enterGuestMode,
      );
    }
    return CoinDeckShell(
      handle: _handle,
      isGuest: !_signedIn && _guestMode,
      onRequireSignIn: _exitGuestForSignIn,
      onSignOut: () async {
        if (await SessionStore.hasActiveSession()) {
          await SessionStore.wipeSession();
        }
        await SessionStore.setGuestMode(false);
        if (mounted) {
          setState(() {
            _signedIn = false;
            _guestMode = false;
          });
        }
      },
    );
  }
}

class CoinDeckShell extends StatefulWidget {
  final String handle;
  final VoidCallback onSignOut;
  final bool isGuest;
  final VoidCallback? onRequireSignIn;

  const CoinDeckShell({
    super.key,
    required this.handle,
    required this.onSignOut,
    this.isGuest = false,
    this.onRequireSignIn,
  });

  @override
  State<CoinDeckShell> createState() => _CoinDeckShellState();
}

class _CoinDeckShellState extends State<CoinDeckShell> {
  int _tabIdx = 0;
  int _intelInitialSection = 0;
  bool _vipActive = false;
  bool _showWalletTab = AdsCoordinator.shared.showWalletTab;
  bool _showIntelTab = AdsCoordinator.shared.showMarketToolsTab;
  final Set<int> _mountedTabs = {0};

  static const List<String> _pageKeys = [
    'mining',
    'intel',
    'store',
    'wallet',
    'account',
  ];

  @override
  void initState() {
    super.initState();
    SessionStore.adFreeState.addListener(_onVipChanged);
    AdsCoordinator.showWalletTabNotifier.addListener(_onTabVisibilityChanged);
    AdsCoordinator.showMarketToolsTabNotifier.addListener(_onTabVisibilityChanged);
    _checkVip();
    TelemetryTracker.shared.recordScreen(_pageKeys[_tabIdx]);
  }

  @override
  void dispose() {
    SessionStore.adFreeState.removeListener(_onVipChanged);
    AdsCoordinator.showWalletTabNotifier.removeListener(_onTabVisibilityChanged);
    AdsCoordinator.showMarketToolsTabNotifier.removeListener(_onTabVisibilityChanged);
    super.dispose();
  }

  void _onTabVisibilityChanged() {
    final walletVisible = AdsCoordinator.showWalletTabNotifier.value;
    final intelVisible = AdsCoordinator.showMarketToolsTabNotifier.value;
    if (!mounted) return;
    setState(() {
      _showWalletTab = walletVisible;
      _showIntelTab = intelVisible;
      if (!intelVisible && _tabIdx == 1) {
        _tabIdx = 0;
        TelemetryTracker.shared.recordScreen(_pageKeys[0]);
      }
      if (!walletVisible && _tabIdx == 3) {
        _tabIdx = 0;
        TelemetryTracker.shared.recordScreen(_pageKeys[0]);
      }
    });
  }

  void _onVipChanged() {
    if (mounted) setState(() => _vipActive = SessionStore.adFreeState.value);
  }

  Future<void> _checkVip() async {
    final active = await SessionStore.readAdFreeStatus();
    if (mounted) setState(() => _vipActive = active);
  }

  void _selectTab(int next, {bool fromBack = false}) {
    if (next == 1 && !_showIntelTab) return;
    if (next == 3 && !_showWalletTab) return;
    if (_tabIdx == next) return;
    HapticFeedback.selectionClick();
    void applySwitch() {
      if (!mounted) return;
      setState(() {
        _tabIdx = next;
        _mountedTabs.add(next);
      });
      TelemetryTracker.shared.recordScreen(_pageKeys[next]);
    }

    if (fromBack) {
      applySwitch();
      return;
    }

    AdsCoordinator.shared.registerActionTap(
      context: context,
      placement: 'tab_switch',
      onContinue: applySwitch,
    );
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    final useRail = ResponsiveLayout.useSideRail(screenWidth);

    final visibleTabs = <(int, IconData, IconData, String)>[
      (0, Icons.bolt_rounded, Icons.bolt_outlined, BrandCopy.tabMining),
      if (_showIntelTab)
        (1, Icons.insights_rounded, Icons.insights_outlined, BrandCopy.tabIntel),
      (2, Icons.memory_rounded, Icons.memory_outlined, BrandCopy.tabStore),
      if (_showWalletTab)
        (
          3,
          Icons.account_balance_wallet_rounded,
          Icons.account_balance_wallet_outlined,
          BrandCopy.tabWallet,
        ),
      (4, Icons.person_rounded, Icons.person_outline_rounded, BrandCopy.tabAccount),
    ];

    final mainStack = IndexedStack(
      index: _tabIdx,
      children: [
        MiningHubPage(
          onSyncRequested: () {},
          tabActive: _tabIdx == 0,
          isGuest: widget.isGuest,
          onRequireSignIn: widget.onRequireSignIn,
          onOpenIntelTab: _showIntelTab
              ? () {
                  setState(() => _intelInitialSection = 1);
                  _selectTab(1);
                }
              : null,
        ),
        (_showIntelTab && _mountedTabs.contains(1))
            ? MarketIntelPage(initialSection: _intelInitialSection)
            : const SizedBox.shrink(),
        _mountedTabs.contains(2)
            ? RigStorePage(
                isGuest: widget.isGuest,
                onRequireSignIn: widget.onRequireSignIn,
              )
            : const SizedBox.shrink(),
        (_showWalletTab && _mountedTabs.contains(3))
            ? AssetLedgerPage(tabActive: _tabIdx == 3)
            : const SizedBox.shrink(),
        _mountedTabs.contains(4)
            ? AccountCenterPage(
                onSignOut: widget.onSignOut,
                isGuest: widget.isGuest,
                onSignInRequested: widget.onRequireSignIn,
              )
            : const SizedBox.shrink(),
      ],
    );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
        statusBarBrightness: Brightness.light,
        systemNavigationBarColor: PaletteTokens.card,
        systemNavigationBarIconBrightness: Brightness.dark,
      ),
      child: PopScope(
        canPop: _tabIdx == 0,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && _tabIdx != 0) _selectTab(0, fromBack: true);
        },
        child: Scaffold(
          backgroundColor: PaletteTokens.canvas,
          body: Column(
            children: [
              BrandAppBar(
                handle: widget.handle,
                hasVipPass: _vipActive,
                onAccountTap: () => _selectTab(4),
                onVipTap: () {
                  if (widget.isGuest) {
                    unawaited(
                      showSignInRequiredDialog(
                        context,
                        actionTitle: 'Sign In for Ad-Free VIP Pass',
                        actionMessage:
                            'Sign in or create a free MultiCoin account to unlock the Lifetime Ad-Free VIP Pass and sync it across your devices.',
                        icon: Icons.workspace_premium_rounded,
                        onSignIn: widget.onRequireSignIn,
                      ),
                    );
                    return;
                  }
                  AdsCoordinator.shared.registerActionTap(
                    context: context,
                    placement: 'vip_open',
                    onContinue: () async {
                      if (!mounted) return;
                      await Navigator.push<bool>(
                        context,
                        MaterialPageRoute(builder: (_) => const AdFreePassPage()),
                      );
                      _checkVip();
                    },
                  );
                },
              ),
              Expanded(
                child: useRail
                    ? Row(
                        children: [
                          Container(
                            key: const Key('ipad_side_nav_rail'),
                            width: 96,
                            decoration: const BoxDecoration(
                              color: PaletteTokens.card,
                              border: Border(
                                right: BorderSide(color: PaletteTokens.outline, width: 1),
                              ),
                            ),
                            child: SafeArea(
                              top: false,
                              right: false,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(vertical: 16),
                                child: Column(
                                  children: visibleTabs
                                      .map((t) => _railTab(t.$1, t.$2, t.$3, t.$4))
                                      .toList(),
                                ),
                              ),
                            ),
                          ),
                          Expanded(child: mainStack),
                        ],
                      )
                    : mainStack,
              ),
            ],
          ),
          bottomNavigationBar: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DockBannerSlot(
                key: const ValueKey('mc_bottom_banner'),
                pageKey: _pageKeys[_tabIdx],
              ),
              if (!useRail)
                Container(
                  decoration: const BoxDecoration(
                    color: PaletteTokens.card,
                    border: Border(top: BorderSide(color: PaletteTokens.outline, width: 1)),
                  ),
                  child: SafeArea(
                    top: false,
                    child: SizedBox(
                      height: 64,
                      child: Row(
                        children: visibleTabs
                            .map((t) => _navTab(t.$1, t.$2, t.$3, t.$4))
                            .toList(),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _railTab(int idx, IconData activeIcon, IconData idleIcon, String label) {
    final active = _tabIdx == idx;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => _selectTab(idx),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
          decoration: BoxDecoration(
            color: active ? PaletteTokens.violetTint : Colors.transparent,
            borderRadius: BorderRadius.circular(14),
            border: active
                ? Border.all(color: PaletteTokens.brandViolet.withValues(alpha: 0.3))
                : null,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                active ? activeIcon : idleIcon,
                size: 24,
                color: active ? PaletteTokens.brandViolet : PaletteTokens.inkMuted,
              ),
              const SizedBox(height: 5),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: active ? PaletteTokens.brandViolet : PaletteTokens.inkMuted,
                  fontSize: 11,
                  fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _navTab(int idx, IconData activeIcon, IconData idleIcon, String label) {
    final active = _tabIdx == idx;
    return Expanded(
      child: InkWell(
        onTap: () => _selectTab(idx),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: active ? 28 : 0,
              height: 3.5,
              margin: const EdgeInsets.only(bottom: 6),
              decoration: BoxDecoration(
                gradient: PaletteTokens.brandGradient,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            Icon(
              active ? activeIcon : idleIcon,
              size: 22,
              color: active ? PaletteTokens.brandViolet : PaletteTokens.inkMuted,
            ),
            const SizedBox(height: 3),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: active ? PaletteTokens.brandViolet : PaletteTokens.inkMuted,
                fontSize: 10.5,
                fontWeight: active ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
