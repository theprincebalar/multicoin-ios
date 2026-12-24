import 'package:flutter/material.dart';
import '../../components/gradient_cta_button.dart';
import '../../components/policy_viewer_sheet.dart';
import '../../components/responsive_frame.dart';
import '../../components/surface_panel.dart';
import '../../config/brand_copy.dart';
import '../../config/palette_tokens.dart';
import '../../data/local/session_store.dart';
import '../../data/remote/http_gateway.dart';
import '../../engine/ads_coordinator.dart';
import '../../engine/billing_controller.dart';
import '../../engine/telemetry_tracker.dart';

class AdFreePassPage extends StatefulWidget {
  const AdFreePassPage({super.key});

  @override
  State<AdFreePassPage> createState() => _AdFreePassPageState();
}

class _AdFreePassPageState extends State<AdFreePassPage> {
  bool _hasVip = false;
  bool _loading = true;
  bool _processing = false;

  String get _priceLabel => BillingController.shared.vipDisplayPrice.value;

  @override
  void initState() {
    super.initState();
    TelemetryTracker.shared.recordScreen('ad_free_vip');
    TelemetryTracker.shared.recordPaywallSeen(
      paywallType: 'lifetime_ad_free_vip',
      source: 'ad_free_pass_page',
      price: BillingController.shared.vipPackage?.storeProduct.price ?? 2.99,
      currency: BillingController.shared.vipPackage?.storeProduct.currencyCode ?? 'USD',
    );
    BillingController.shared.vipDisplayPrice.addListener(_refreshUi);
    _syncStatus();
  }

  void _refreshUi() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    BillingController.shared.vipDisplayPrice.removeListener(_refreshUi);
    super.dispose();
  }

  Future<void> _syncStatus() async {
    final activeFuture = SessionStore.readAdFreeStatus();
    final priceFuture = BillingController.shared.catalogReady.value
        ? Future<void>.value()
        : BillingController.shared
            .refreshOfferings()
            .timeout(const Duration(milliseconds: 4000), onTimeout: () {})
            .catchError((_) {});
    final active = await activeFuture;
    if (!active) {
      await priceFuture;
    }
    if (mounted) {
      setState(() {
        _hasVip = active;
        _loading = false;
      });
    }
  }

  Future<void> _buyPass() async {
    if (!AdsCoordinator.shared.plansInStock) {
      await AdsCoordinator.showOutOfStockDialog(context);
      return;
    }
    setState(() => _processing = true);
    try {
      final ok = await BillingController.shared.buyLifetimeVipPass();
      if (!mounted) return;
      if (ok) {
        setState(() {
          _hasVip = true;
          _processing = false;
        });
        HttpGateway.showNotice("MultiCoin Lifetime VIP Activated!", positive: true);
      } else {
        setState(() => _processing = false);
        final err = BillingController.shared.lastFailureText;
        if (err != null && err.isNotEmpty) {
          HttpGateway.showNotice(err);
        }
      }
    } catch (_) {
      if (mounted) {
        setState(() => _processing = false);
        HttpGateway.showNotice("Purchase could not be completed. Please try again.");
      }
    }
  }

  Future<void> _restorePass() async {
    setState(() => _processing = true);
    final active = await BillingController.shared.restoreStorePurchases();
    if (mounted) {
      setState(() {
        _hasVip = active;
        _processing = false;
      });
      HttpGateway.showNotice(
        active ? "Lifetime VIP Pass restored." : "No prior Ad-Free purchase found.",
        positive: active,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: PaletteTokens.canvas,
      appBar: AppBar(
        backgroundColor: PaletteTokens.card,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18),
          onPressed: () => Navigator.pop(context, _hasVip),
        ),
        title: const Text(
          "MultiCoin VIP Pass",
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
        ),
        actions: [
          TextButton(
            onPressed: _processing ? null : _restorePass,
            child: const Text(
              "Restore",
              style: TextStyle(
                color: PaletteTokens.brandViolet,
                fontWeight: FontWeight.w700,
                fontSize: 12.5,
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: _loading
            ? const Center(
                child: CircularProgressIndicator(color: PaletteTokens.brandViolet),
              )
            : ResponsiveCenterBox(
                maxWidth: 680,
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                  // Flagship Plum-Indigo VIP Hero Banner
                  Container(
                    padding: const EdgeInsets.all(24),
                    decoration: BoxDecoration(
                      gradient: PaletteTokens.heroGradient,
                      borderRadius: BorderRadius.circular(24),
                      boxShadow: const [
                        BoxShadow(
                          color: PaletteTokens.shadowViolet,
                          blurRadius: 24,
                          offset: Offset(0, 10),
                        ),
                      ],
                    ),
                    child: Column(
                      children: [
                        Container(
                          width: 68,
                          height: 68,
                          decoration: BoxDecoration(
                            gradient: PaletteTokens.solarGradient,
                            borderRadius: BorderRadius.circular(22),
                          ),
                          child: const Icon(
                            Icons.workspace_premium_rounded,
                            color: Colors.white,
                            size: 38,
                          ),
                        ),
                        const SizedBox(height: 16),
                        const Text(
                          "Pure, Ad-Free Mining",
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 22,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          "Remove all banners, interstitials, and launch ads forever with a single one-time lifetime upgrade.",
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: PaletteTokens.inkOnDarkMuted,
                            fontSize: 13,
                            height: 1.5,
                          ),
                        ),
                        const SizedBox(height: 16),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                          decoration: BoxDecoration(
                            color: (_hasVip
                                    ? PaletteTokens.jadeBright
                                    : PaletteTokens.solarOrange)
                                .withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: _hasVip
                                  ? PaletteTokens.jadeBright
                                  : PaletteTokens.solarOrange,
                            ),
                          ),
                          child: Text(
                            _hasVip ? "VIP STATUS ACTIVE" : "ONE-TIME LIFETIME PASS • $_priceLabel",
                            style: TextStyle(
                              color: _hasVip ? PaletteTokens.jadeBright : Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.6,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),

                  // Perks List
                  SurfacePanel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          "INCLUDED BENEFITS",
                          style: TextStyle(
                            color: PaletteTokens.inkMuted,
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.8,
                          ),
                        ),
                        const SizedBox(height: 12),
                        _perkRow(Icons.block_flipped, PaletteTokens.crimson,
                            "100% Zero Banner & Interstitial Ads",
                            "Uninterrupted navigation across every MultiCoin tab."),
                        const Divider(height: 20, color: PaletteTokens.outline),
                        _perkRow(Icons.speed_rounded, PaletteTokens.brandViolet,
                            "Instant Cloud Sync",
                            "Direct server polling with zero ad-loading delays."),
                        const Divider(height: 20, color: PaletteTokens.outline),
                        _perkRow(Icons.verified_rounded, PaletteTokens.mintJade,
                            "VIP Pro Emblem",
                            "Exclusive Pro badge displayed in your app header."),
                        const Divider(height: 20, color: PaletteTokens.outline),
                        _perkRow(Icons.all_inclusive_rounded, PaletteTokens.solarOrange,
                            "Pay Once, Keep Forever",
                            "No recurring billing — secured by ${BrandCopy.storePlatformName}."),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),

                  if (!_hasVip)
                    ValueListenableBuilder<bool>(
                      valueListenable: AdsCoordinator.plansInStockNotifier,
                      builder: (context, inStock, _) {
                        if (!inStock) {
                          return SurfacePanel(
                            fillColor: PaletteTokens.orangeTint,
                            strokeColor: PaletteTokens.solarOrange.withValues(alpha: 0.35),
                            child: const Row(
                              children: [
                                Icon(Icons.inventory_2_outlined,
                                    color: PaletteTokens.solarOrange, size: 26),
                                SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    "Rigs are out of stock and we will notify you whenever it's available.",
                                    style: TextStyle(
                                      color: PaletteTokens.inkPrimary,
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        }
                        return Column(
                          children: [
                            GradientCtaButton(
                              height: 52,
                              label: "Unlock Lifetime VIP • $_priceLabel",
                              leadingIcon: Icons.workspace_premium_rounded,
                              fillGradient: PaletteTokens.solarGradient,
                              busy: _processing,
                              onPressed: _buyPass,
                            ),
                            const SizedBox(height: 10),
                            Center(
                              child: Text(
                                "One-time purchase • Verified via ${BrandCopy.storePlatformName}",
                                style: const TextStyle(color: PaletteTokens.inkMuted, fontSize: 11),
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
                                  onTap: _processing ? null : _restorePass,
                                  child: const Text(
                                    "Restore Purchases",
                                    style: TextStyle(
                                      color: PaletteTokens.brandViolet,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                GestureDetector(
                                  onTap: () => PolicyViewerSheet.openTerms(context),
                                  child: const Text(
                                    "Terms",
                                    style: TextStyle(color: PaletteTokens.inkSecondary, fontSize: 11.5),
                                  ),
                                ),
                                GestureDetector(
                                  onTap: () => PolicyViewerSheet.openPrivacyPolicy(context),
                                  child: const Text(
                                    "Privacy",
                                    style: TextStyle(color: PaletteTokens.inkSecondary, fontSize: 11.5),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        );
                      },
                    )
                  else
                    SurfacePanel(
                      fillColor: PaletteTokens.jadeTint,
                      strokeColor: PaletteTokens.mintJade.withValues(alpha: 0.4),
                      child: const Row(
                        children: [
                          Icon(Icons.check_circle_rounded,
                              color: PaletteTokens.mintJade, size: 30),
                          SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  "Lifetime VIP Pass Active",
                                  style: TextStyle(
                                    color: PaletteTokens.inkPrimary,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 14,
                                  ),
                                ),
                                SizedBox(height: 2),
                                Text(
                                  "Thank you for supporting MultiCoin! Ads are permanently disabled on your account.",
                                  style: TextStyle(
                                    color: PaletteTokens.inkSecondary,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
                ),
              ),
      ),
    );
  }

  Widget _perkRow(IconData icon, Color tint, String title, String subtitle) {
    return Row(
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: tint.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(12),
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
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: const TextStyle(
                  color: PaletteTokens.inkSecondary,
                  fontSize: 11.5,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
