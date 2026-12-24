import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../config/brand_copy.dart';
import '../config/palette_tokens.dart';
import '../data/remote/endpoint_registry.dart';
import '../data/remote/http_gateway.dart';
import '../engine/ads_coordinator.dart';
import '../engine/billing_controller.dart';
import '../engine/telemetry_tracker.dart';
import 'gradient_cta_button.dart';
import 'policy_viewer_sheet.dart';
import 'surface_panel.dart';

/// Signature Auto Miner Command Card rendered on the Mining Hub.
/// Uses a stacked two-tier editorial layout so titles, subtitles, and CTA labels
/// never get cramped or cut off on any phone screen width.
class AutoMinerBannerCard extends StatefulWidget {
  final String coinTicker;
  final String coinName;
  final bool coinUnlocked;
  final bool autoMineActive;
  final double estCycleUsd;
  final bool tabVisible;
  final VoidCallback onTap;

  const AutoMinerBannerCard({
    super.key,
    required this.coinTicker,
    required this.coinName,
    required this.coinUnlocked,
    required this.autoMineActive,
    required this.estCycleUsd,
    this.tabVisible = true,
    required this.onTap,
  });

  @override
  State<AutoMinerBannerCard> createState() => _AutoMinerBannerCardState();
}

class _AutoMinerBannerCardState extends State<AutoMinerBannerCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _orbitCtrl;

  @override
  void initState() {
    super.initState();
    _orbitCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 4200),
    );
    _syncAnimation();
  }

  @override
  void didUpdateWidget(covariant AutoMinerBannerCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tabVisible != widget.tabVisible) {
      _syncAnimation();
    }
  }

  void _syncAnimation() {
    if (widget.tabVisible) {
      if (!_orbitCtrl.isAnimating) _orbitCtrl.repeat();
    } else {
      if (_orbitCtrl.isAnimating) _orbitCtrl.stop();
    }
  }

  @override
  void dispose() {
    _orbitCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sym = widget.coinTicker.toUpperCase();
    final sku = 'auto_miner_${sym.toLowerCase()}';
    final hasCachedPrice = BillingController.shared.hasPriceDisplayCached(sku);
    final localPrice = hasCachedPrice ? BillingController.shared.displayPrice(29.99, sku: sku) : null;

    if (!widget.coinUnlocked) {
      return GestureDetector(
        key: const Key('auto_miner_banner_locked'),
        onTap: widget.onTap,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: PaletteTokens.orangeTint,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: PaletteTokens.solarOrange.withValues(alpha: 0.35)),
          ),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: PaletteTokens.solarOrange.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: const Icon(
                  Icons.all_inclusive_rounded,
                  color: PaletteTokens.solarOrange,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$sym 24/7 Auto Miner',
                      style: const TextStyle(
                        color: PaletteTokens.inkPrimary,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Unlock $sym first to enable automatic 12h cycle restarts.',
                      style: const TextStyle(
                        color: PaletteTokens.inkSecondary,
                        fontSize: 11.2,
                        fontWeight: FontWeight.w500,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              const Icon(Icons.lock_outline_rounded, color: PaletteTokens.solarOrange, size: 18),
            ],
          ),
        ),
      );
    }

    if (widget.autoMineActive) {
      return Container(
        key: const Key('auto_miner_banner_active'),
        padding: const EdgeInsets.all(15),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFF064E3B), Color(0xFF047857), Color(0xFF0F766E)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: const Color(0x6634D399), width: 1.2),
          boxShadow: const [
            BoxShadow(
              color: Color(0x2A059669),
              blurRadius: 16,
              offset: Offset(0, 6),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                SizedBox(
                  width: 44,
                  height: 44,
                  child: AnimatedBuilder(
                    animation: _orbitCtrl,
                    builder: (_, _) => CustomPaint(
                      painter: _OrbitalBadgePainter(
                        phase: _orbitCtrl.value,
                        primary: const Color(0xFF34D399),
                        secondary: const Color(0xFF67E8F9),
                      ),
                      child: const Center(
                        child: Icon(Icons.all_inclusive_rounded, color: Colors.white, size: 20),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 7,
                        runSpacing: 4,
                        children: [
                          Text(
                            '$sym Auto Miner',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 15,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                            decoration: BoxDecoration(
                              color: const Color(0xFF34D399).withValues(alpha: 0.24),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: const Color(0xFF6EE7B7)),
                            ),
                            child: const Text(
                              '24/7 ACTIVE',
                              style: TextStyle(
                                color: Color(0xFFA7F3D0),
                                fontSize: 9,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 0.5,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        'Every 12-hour $sym cycle restarts automatically — zero manual taps required.',
                        style: const TextStyle(
                          color: Color(0xFFD1FAE5),
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    }

    // Available to Activate — Flagship Dark Cosmic Autopilot Command Card (stacked 2-tier layout)
    return GestureDetector(
      key: const Key('auto_miner_banner_cta'),
      onTap: widget.onTap,
      child: Container(
        padding: const EdgeInsets.all(15),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFF14112A), Color(0xFF281B54), Color(0xFF132E47)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: const Color(0x5538BDF8), width: 1.2),
          boxShadow: const [
            BoxShadow(
              color: Color(0x2E4F46E5),
              blurRadius: 18,
              offset: Offset(0, 7),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                SizedBox(
                  width: 46,
                  height: 46,
                  child: AnimatedBuilder(
                    animation: _orbitCtrl,
                    builder: (_, _) => CustomPaint(
                      painter: _OrbitalBadgePainter(
                        phase: _orbitCtrl.value,
                        primary: const Color(0xFF38BDF8),
                        secondary: const Color(0xFFA78BFA),
                      ),
                      child: const Center(
                        child: Icon(Icons.all_inclusive_rounded, color: Colors.white, size: 21),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 7,
                        runSpacing: 4,
                        children: [
                          Text(
                            '$sym Auto Miner',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 15,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                colors: [Color(0xFF06B6D4), Color(0xFF8B5CF6)],
                              ),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: const Text(
                              '24/7 AUTO',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 8.8,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 0.5,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        'Starts a new 12-hour $sym cycle automatically nonstop — never restart manually again.',
                        style: const TextStyle(
                          color: Color(0xFFC4BFE0),
                          fontSize: 11.4,
                          fontWeight: FontWeight.w500,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              height: 40,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF06B6D4), Color(0xFF6C3BFF)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(12),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x4006B6D4),
                    blurRadius: 10,
                    offset: Offset(0, 3),
                  ),
                ],
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.bolt_rounded, color: Colors.white, size: 16),
                    const SizedBox(width: 6),
                    Text(
                      localPrice != null
                          ? 'Activate $sym Auto Miner • $localPrice'
                          : 'Enable $sym 24/7 Auto Miner',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.2,
                      ),
                    ),
                    const SizedBox(width: 6),
                    const Icon(Icons.arrow_forward_rounded, color: Colors.white, size: 15),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Opens the flagship Auto Miner Activation Modal Sheet for a specific coin.
/// Returns the backend response `data` map on successful purchase & activation, or null if dismissed.
Future<Map<String, dynamic>?> showAutoMinerSheet(
  BuildContext context, {
  required String coinId,
  required String coinTicker,
  required String coinName,
  required double hashSpeed,
  required double estCycleUsd,
}) {
  return showModalBottomSheet<Map<String, dynamic>?>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    constraints: const BoxConstraints(maxWidth: 520),
    backgroundColor: Colors.transparent,
    builder: (_) => AutoMinerActivationSheet(
      coinId: coinId,
      coinTicker: coinTicker,
      coinName: coinName,
      hashSpeed: hashSpeed,
      estCycleUsd: estCycleUsd,
    ),
  );
}

class AutoMinerActivationSheet extends StatefulWidget {
  final String coinId;
  final String coinTicker;
  final String coinName;
  final double hashSpeed;
  final double estCycleUsd;

  const AutoMinerActivationSheet({
    super.key,
    required this.coinId,
    required this.coinTicker,
    required this.coinName,
    required this.hashSpeed,
    required this.estCycleUsd,
  });

  @override
  State<AutoMinerActivationSheet> createState() => _AutoMinerActivationSheetState();
}

class _AutoMinerActivationSheetState extends State<AutoMinerActivationSheet>
    with SingleTickerProviderStateMixin {
  late final AnimationController _heroSpin;
  bool _loadingPrice = true;
  bool _purchasing = false;
  String _busyStatus = 'Connecting to ${BrandCopy.storePlatformName}...';

  String get _sku => 'auto_miner_${widget.coinTicker.toLowerCase()}';

  @override
  void initState() {
    super.initState();
    _heroSpin = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 5200),
    )..repeat();
    BillingController.shared.priceVersion.addListener(_onPriceChanged);
    _prefetchLocalPrice();
  }

  void _onPriceChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _prefetchLocalPrice() async {
    try {
      await BillingController.shared
          .prefetchProducts([_sku])
          .timeout(const Duration(milliseconds: 6000), onTimeout: () {});
    } catch (_) {}
    if (mounted) {
      setState(() => _loadingPrice = false);
    }
  }

  @override
  void dispose() {
    BillingController.shared.priceVersion.removeListener(_onPriceChanged);
    _heroSpin.dispose();
    super.dispose();
  }

  Future<void> _handleActivate() async {
    if (_purchasing || _loadingPrice) return;
    if (!AdsCoordinator.shared.plansInStock) {
      await AdsCoordinator.showOutOfStockDialog(context);
      return;
    }

    setState(() {
      _purchasing = true;
      _busyStatus = 'Connecting to ${BrandCopy.storePlatformName}...';
    });

    try {
      final bought = await BillingController.shared.checkoutSku(_sku);
      if (!bought) {
        if (BillingController.shared.alreadyOwnedLastAttempt) {
          if (mounted) {
            setState(() => _busyStatus = 'Syncing existing Auto Miner purchase...');
          }
        } else {
          if (mounted) setState(() => _purchasing = false);
          final err = BillingController.shared.lastFailureText;
          if (err != null && err.isNotEmpty) {
            HttpGateway.showNotice(err);
          }
          return;
        }
      }

      if (mounted && bought) {
        setState(() => _busyStatus = 'Starting 12h ${widget.coinTicker.toUpperCase()} Autopilot...');
      }

      final txId = BillingController.shared.recentOrderId;
      final res = await HttpGateway.postJson(
        EndpointRegistry.activateAutoMiner,
        payload: <String, dynamic>{
          if (widget.coinId.isNotEmpty && !widget.coinId.startsWith('mc_')) 'coinId': widget.coinId,
          'coinSymbol': widget.coinTicker.toUpperCase(),
          'storeProductId': _sku,
          'isSync': !bought,
          if (txId != null && txId.isNotEmpty) 'transactionId': txId,
        },
        authenticated: true,
        notifyOnError: false,
      );

      if (res == null || res['ResponseCode'] != 1) {
        BillingController.shared.discardPendingMetrics();
        if (mounted) setState(() => _purchasing = false);
        HttpGateway.showNotice(
          (res?['ResponseMessage'] ??
                  res?['ResponseMsg'] ??
                  res?['message'] ??
                  'Auto Miner verification failed. Please retry.')
              .toString(),
        );
        return;
      }

      final data = res['data'] is Map ? Map<String, dynamic>.from(res['data'] as Map) : <String, dynamic>{};
      await BillingController.shared.flushVerifiedPurchaseMetrics(
        isSandbox: data['isSandbox'] == true,
        confirmedOrderId: data['transactionId']?.toString(),
      );

      TelemetryTracker.shared.recordRigActivated(
        rigId: _sku,
        rigName: '${widget.coinTicker.toUpperCase()} Auto Miner',
        tierType: 'auto_miner_consumable',
        price: 29.99,
        asset: widget.coinTicker.toUpperCase(),
        days: 3650,
        currency: BillingController.shared.currencyCode.value,
      );

      HttpGateway.broadcastStateRefresh();
      HttpGateway.showNotice(
        '${widget.coinTicker.toUpperCase()} Auto Miner Activated! 12h cycle started automatically.',
        positive: true,
      );

      if (mounted) {
        setState(() => _purchasing = false);
        Navigator.pop(context, data);
      }
    } catch (_) {
      if (mounted) setState(() => _purchasing = false);
      HttpGateway.showNotice('Unable to activate Auto Miner right now. Please try again.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final sym = widget.coinTicker.toUpperCase();
    final displayPrice = BillingController.shared.displayPrice(29.99, sku: _sku);

    return PopScope(
      canPop: !_purchasing,
      child: Container(
        decoration: const BoxDecoration(
          color: PaletteTokens.canvas,
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            18,
            12,
            18,
            MediaQuery.of(context).viewInsets.bottom + 20,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Drag Handle
              Center(
                child: Container(
                  width: 44,
                  height: 4.5,
                  decoration: BoxDecoration(
                    color: PaletteTokens.outlineStrong,
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // Cosmic Autopilot Hero Card
              Container(
                padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF130F28), Color(0xFF281A56), Color(0xFF0F2C44)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: const Color(0x4D38BDF8), width: 1.2),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x3D4F46E5),
                      blurRadius: 24,
                      offset: Offset(0, 10),
                    ),
                  ],
                ),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: const Color(0xFF06B6D4).withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: const Color(0xFF38BDF8).withValues(alpha: 0.6)),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.auto_awesome_rounded,
                                  size: 12, color: Color(0xFF67E8F9)),
                              const SizedBox(width: 5),
                              Text(
                                '$sym AUTOPILOT CORE',
                                style: const TextStyle(
                                  color: Color(0xFF67E8F9),
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: 0.7,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          key: const Key('auto_miner_sheet_close'),
                          onPressed: _purchasing ? null : () => Navigator.pop(context),
                          icon: const Icon(Icons.close_rounded, color: Colors.white70, size: 20),
                          constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                          padding: EdgeInsets.zero,
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),

                    // Animated Quantum Orbital Reactor Emblem
                    SizedBox(
                      width: 104,
                      height: 104,
                      child: AnimatedBuilder(
                        animation: _heroSpin,
                        builder: (_, _) => CustomPaint(
                          painter: _OrbitalHeroPainter(phase: _heroSpin.value),
                          child: Center(
                            child: Container(
                              width: 54,
                              height: 54,
                              decoration: const BoxDecoration(
                                gradient: LinearGradient(
                                  colors: [Color(0xFF06B6D4), Color(0xFF6C3BFF)],
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                ),
                                shape: BoxShape.circle,
                                boxShadow: [
                                  BoxShadow(
                                    color: Color(0x7706B6D4),
                                    blurRadius: 18,
                                  ),
                                ],
                              ),
                              child: const Icon(
                                Icons.all_inclusive_rounded,
                                color: Colors.white,
                                size: 30,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),

                    Text(
                      '${widget.coinName} Auto Miner',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 21,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      'Starts a fresh 12-hour $sym cycle immediately & auto-restarts 24/7 forever.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Color(0xFFC4BFE0),
                        fontSize: 12,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 16),

                    // 3-Step Auto-Loop Timeline Strip
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.06),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
                      ),
                      child: Row(
                        children: [
                          _stepNode(Icons.bolt_rounded, 'Instant Start', 'Starts 12h now',
                              const Color(0xFF38BDF8)),
                          const Icon(Icons.chevron_right_rounded, color: Colors.white38, size: 16),
                          _stepNode(Icons.savings_rounded, 'Auto-Credit', 'Every 12 hours',
                              const Color(0xFF34D399)),
                          const Icon(Icons.chevron_right_rounded, color: Colors.white38, size: 16),
                          _stepNode(Icons.all_inclusive_rounded, 'Auto-Loop', 'Nonstop 24/7',
                              const Color(0xFFA78BFA)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // Key Advantages
              SurfacePanel(
                padding: const EdgeInsets.all(14),
                child: Column(
                  children: [
                    _benefitRow(
                      Icons.play_circle_filled_rounded,
                      const Color(0xFF0284C7),
                      'Immediate 12-Hour Launch',
                      'Starts your $sym cloud cycle automatically the second you purchase.',
                    ),
                    const Divider(height: 18, color: PaletteTokens.outline),
                    _benefitRow(
                      Icons.nights_stay_rounded,
                      PaletteTokens.brandViolet,
                      'Mine While You Sleep',
                      'Cloud servers restart your ${widget.hashSpeed.toStringAsFixed(0)} TH/s node every 12h with zero downtime.',
                    ),
                    const Divider(height: 18, color: PaletteTokens.outline),
                    _benefitRow(
                      Icons.verified_user_rounded,
                      PaletteTokens.mintJade,
                      'Dedicated to $sym Permanently',
                      'One-time purchase — no recurring subscription fees.',
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // Zero-Flash Local Price CTA Area
              if (_loadingPrice)
                Container(
                  key: const Key('auto_miner_price_loading'),
                  height: 54,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: PaletteTokens.surfaceTint,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.3,
                          color: PaletteTokens.brandViolet,
                        ),
                      ),
                      SizedBox(width: 10),
                      Text(
                        'Loading local store price...',
                        style: TextStyle(
                          color: PaletteTokens.inkSecondary,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                )
              else
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    GradientCtaButton(
                      key: const Key('auto_miner_confirm_cta'),
                      height: 54,
                      label: _purchasing
                          ? _busyStatus
                          : 'Activate $sym Auto Miner • $displayPrice',
                      leadingIcon: Icons.all_inclusive_rounded,
                      fillGradient: const LinearGradient(
                        colors: [Color(0xFF06B6D4), Color(0xFF6C3BFF)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      busy: _purchasing,
                      onPressed: _handleActivate,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _purchasing
                          ? _busyStatus
                          : 'Secured by ${BrandCopy.storePlatformName} • Instant $sym 12h cycle ignition',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: PaletteTokens.inkMuted,
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      alignment: WrapAlignment.center,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 12,
                      runSpacing: 4,
                      children: [
                        GestureDetector(
                          onTap: _purchasing
                              ? null
                              : () async {
                                  setState(() {
                                    _purchasing = true;
                                    _busyStatus = 'Restoring purchases...';
                                  });
                                  final restored =
                                      await BillingController.shared.restoreStorePurchases();
                                  if (!mounted) return;
                                  setState(() => _purchasing = false);
                                  HttpGateway.showNotice(
                                    restored
                                        ? 'Purchases restored successfully!'
                                        : 'No previous Auto Miner purchase found.',
                                    positive: restored,
                                  );
                                },
                          child: const Text(
                            'Restore Purchases',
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
                            'Terms',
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
                            'Privacy',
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
            ],
          ),
        ),
      ),
    );
  }

  Widget _stepNode(IconData icon, String title, String sub, Color accent) {
    return Expanded(
      child: Column(
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.18),
              shape: BoxShape.circle,
              border: Border.all(color: accent.withValues(alpha: 0.65)),
            ),
            child: Icon(icon, color: accent, size: 15),
          ),
          const SizedBox(height: 5),
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 10.5,
              fontWeight: FontWeight.w800,
            ),
          ),
          Text(
            sub,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Color(0xFFB3ADD2),
              fontSize: 9,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }

  Widget _benefitRow(IconData icon, Color tint, String title, String desc) {
    return Row(
      children: [
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: tint.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(11),
          ),
          child: Icon(icon, color: tint, size: 20),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  color: PaletteTokens.inkPrimary,
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 1.5),
              Text(
                desc,
                style: const TextStyle(
                  color: PaletteTokens.inkSecondary,
                  fontSize: 11.2,
                  height: 1.35,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _OrbitalBadgePainter extends CustomPainter {
  final double phase;
  final Color primary;
  final Color secondary;

  _OrbitalBadgePainter({
    required this.phase,
    required this.primary,
    required this.secondary,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final r = size.width / 2 - 2;

    canvas.drawCircle(
      center,
      r - 2,
      Paint()..color = primary.withValues(alpha: 0.14),
    );

    final angle = phase * 2 * math.pi;
    final arcPaint1 = Paint()
      ..color = primary
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round;

    final arcPaint2 = Paint()
      ..color = secondary.withValues(alpha: 0.8)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;

    final rect = Rect.fromCircle(center: center, radius: r);
    canvas.drawArc(rect, angle, math.pi * 0.85, false, arcPaint1);
    canvas.drawArc(rect, angle + math.pi, math.pi * 0.75, false, arcPaint2);

    final dotOffset = Offset(
      center.dx + r * math.cos(angle),
      center.dy + r * math.sin(angle),
    );
    canvas.drawCircle(dotOffset, 2.8, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(covariant _OrbitalBadgePainter oldDelegate) =>
      oldDelegate.phase != phase ||
      oldDelegate.primary != primary ||
      oldDelegate.secondary != secondary;
}

class _OrbitalHeroPainter extends CustomPainter {
  final double phase;

  _OrbitalHeroPainter({required this.phase});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final outerR = size.width / 2 - 3;
    final innerR = outerR - 10;

    // Soft radial aura
    final aura = Paint()
      ..shader = RadialGradient(
        colors: [
          const Color(0xFF06B6D4).withValues(alpha: 0.32),
          const Color(0xFF6C3BFF).withValues(alpha: 0.12),
          Colors.transparent,
        ],
      ).createShader(Rect.fromCircle(center: center, radius: outerR));
    canvas.drawCircle(center, outerR, aura);

    final a1 = phase * 2 * math.pi;
    final a2 = -phase * 2 * math.pi * 1.4;

    canvas.drawCircle(
      center,
      outerR,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.08)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );

    canvas.drawArc(
      Rect.fromCircle(center: center, radius: outerR),
      a1,
      math.pi * 0.9,
      false,
      Paint()
        ..color = const Color(0xFF38BDF8)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round,
    );

    canvas.drawArc(
      Rect.fromCircle(center: center, radius: innerR),
      a2,
      math.pi * 0.85,
      false,
      Paint()
        ..color = const Color(0xFFA78BFA)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round,
    );

    // Orbiting energy particles
    final p1 = Offset(center.dx + outerR * math.cos(a1), center.dy + outerR * math.sin(a1));
    final p2 = Offset(center.dx + innerR * math.cos(a2), center.dy + innerR * math.sin(a2));
    canvas.drawCircle(p1, 3.6, Paint()..color = const Color(0xFF67E8F9));
    canvas.drawCircle(p2, 3.0, Paint()..color = const Color(0xFFC4B5FD));
  }

  @override
  bool shouldRepaint(covariant _OrbitalHeroPainter oldDelegate) => oldDelegate.phase != phase;
}
