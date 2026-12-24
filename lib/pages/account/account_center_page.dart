import 'package:flutter/material.dart';
import '../../components/feed_native_ad_card.dart';
import '../../components/gradient_cta_button.dart';
import '../../components/policy_viewer_sheet.dart';
import '../../components/responsive_frame.dart';
import '../../components/surface_panel.dart';
import '../../config/feedback_copy.dart';
import '../../config/palette_tokens.dart';
import '../../data/local/session_store.dart';
import '../../data/remote/endpoint_registry.dart';
import '../../data/remote/http_gateway.dart';
import '../../engine/ads_coordinator.dart';
import '../../engine/billing_controller.dart';
import '../../engine/telemetry_tracker.dart';
import '../vip/ad_free_pass_page.dart';

class AccountCenterPage extends StatefulWidget {
  final VoidCallback onSignOut;
  final bool isGuest;
  final VoidCallback? onSignInRequested;

  const AccountCenterPage({
    super.key,
    required this.onSignOut,
    this.isGuest = false,
    this.onSignInRequested,
  });

  @override
  State<AccountCenterPage> createState() => _AccountCenterPageState();
}

class _AccountCenterPageState extends State<AccountCenterPage> {
  String _handle = "Miner";
  String _email = "";
  String _installId = "";
  bool _actionBusy = false;
  String _actionCaption = "";

  @override
  void initState() {
    super.initState();
    _loadAccount();
  }

  Future<void> _loadAccount() async {
    final dev = await SessionStore.readDeviceId();
    if (widget.isGuest) {
      if (mounted) {
        setState(() {
          _handle = "Guest Explorer";
          _email = "Explore live network stats & global cloud nodes";
          _installId = dev;
        });
      }
      return;
    }

    final name = await SessionStore.readHandle();
    final mail = await SessionStore.readEmail();

    if (mounted) {
      setState(() {
        _handle = name.isNotEmpty ? name : "Miner";
        _email = mail;
        _installId = dev;
      });
    }

    try {
      final res = await HttpGateway.postJson(
        EndpointRegistry.accountProfile,
        authenticated: true,
        notifyOnError: false,
      );
      if (res != null && res['data'] != null && mounted) {
        final d = res['data'];
        final user = d['user'] ?? d;
        final srvHandle = user['username']?.toString();
        final srvMail = user['email']?.toString();
        if (srvHandle != null && srvHandle.isNotEmpty) {
          setState(() {
            _handle = srvHandle;
            if (srvMail != null && srvMail.isNotEmpty) _email = srvMail;
          });
        }
        if (user is Map && user.containsKey('boostReviewDisabled')) {
          await SessionStore.writeBoostReviewDisabled(user['boostReviewDisabled'] == true);
        }
        final srvVip = user['ad'] == true || user['is_ad_free'] == true;
        if (srvVip) {
          await SessionStore.writeAdFreeStatus(true);
        } else {
          final storeVip = await BillingController.shared.hasActiveVipEntitlement();
          await SessionStore.writeAdFreeStatus(storeVip);
        }
      }
    } catch (_) {}
  }

  Future<void> _restoreAllPurchases() async {
    setState(() {
      _actionBusy = true;
      _actionCaption = "Restoring purchases...";
    });
    try {
      final restored = await BillingController.shared.restoreStorePurchases();
      if (!mounted) return;
      HttpGateway.showNotice(
        restored
            ? "Your purchases have been restored!"
            : "No previous purchases found on this account.",
        positive: restored,
      );
    } catch (_) {
      if (mounted) {
        HttpGateway.showNotice("Could not restore purchases right now. Please try again.");
      }
    } finally {
      if (mounted) setState(() => _actionBusy = false);
    }
  }

  Future<void> _confirmSignOut() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: PaletteTokens.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text(
          "Sign Out",
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
        ),
        content: const Text(
          "Are you sure you want to sign out of your MultiCoin account?",
          style: TextStyle(color: PaletteTokens.inkSecondary, fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text("Cancel", style: TextStyle(color: PaletteTokens.inkMuted)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: PaletteTokens.brandViolet,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text("Sign Out"),
          ),
        ],
      ),
    );

    if (ok == true && mounted) {
      setState(() {
        _actionBusy = true;
        _actionCaption = "Signing out...";
      });
      try {
        await SessionStore.wipeSession();
        TelemetryTracker.shared.recordSignOut();
        HttpGateway.showNotice(FeedbackCopy.signedOutOk, positive: true);
      } finally {
        if (mounted) widget.onSignOut();
      }
    }
  }

  Future<void> _confirmDeleteAccount() async {
    String selected = "No longer using the app";
    const reasons = [
      "No longer using the app",
      "Starting fresh with a new account",
      "Privacy or security preferences",
      "Temporary break from cloud mining",
      "Other reason",
    ];

    final reason = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (_, setDlgState) => AlertDialog(
          backgroundColor: PaletteTokens.card,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Row(
            children: [
              Icon(Icons.warning_amber_rounded, color: PaletteTokens.crimson, size: 22),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  "Delete Account",
                  style: TextStyle(
                    color: PaletteTokens.crimson,
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                "This permanently erases your MultiCoin balances, active contracts, and mining history.",
                style: TextStyle(color: PaletteTokens.inkSecondary, fontSize: 12.5, height: 1.4),
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: PaletteTokens.surfaceTint,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: PaletteTokens.outline),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    isExpanded: true,
                    value: selected,
                    items: reasons
                        .map((r) => DropdownMenuItem(
                              value: r,
                              child: Text(r, style: const TextStyle(fontSize: 12.5)),
                            ))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setDlgState(() => selected = v);
                    },
                  ),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text("Cancel", style: TextStyle(color: PaletteTokens.inkMuted)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: PaletteTokens.crimson,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              onPressed: () => Navigator.pop(ctx, selected),
              child: const Text("Permanently Delete"),
            ),
          ],
        ),
      ),
    );

    if (reason == null || !mounted) return;

    setState(() {
      _actionBusy = true;
      _actionCaption = "Deleting account...";
    });

    try {
      final res = await HttpGateway.postJson(
        EndpointRegistry.eraseAccount,
        payload: {'reason': reason},
        authenticated: true,
      );
      final ok = res != null &&
          (res['ResponseCode'] == 1 ||
              res['status'] == 1 ||
              res['Result'] == 'true' ||
              res['Result'] == true);
      if (ok) {
        await SessionStore.wipeSession(callSignOutApi: false);
        TelemetryTracker.shared.recordAccountDeletion(reason);
        HttpGateway.showNotice(FeedbackCopy.accountRemovedOk, positive: true);
        if (mounted) widget.onSignOut();
      } else if (mounted) {
        setState(() => _actionBusy = false);
      }
    } catch (_) {
      if (mounted) setState(() => _actionBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final letter = _handle.isNotEmpty ? _handle[0].toUpperCase() : "M";

    return PopScope(
      canPop: !_actionBusy,
      child: Stack(
        children: [
          ResponsiveCenterBox(
            maxWidth: 740,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
              children: [
              // User Identity Banner
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  gradient: PaletteTokens.heroGradient,
                  borderRadius: BorderRadius.circular(22),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 56,
                      height: 56,
                      decoration: const BoxDecoration(
                        gradient: PaletteTokens.solarGradient,
                        shape: BoxShape.circle,
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        letter,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 24,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _handle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _email.isNotEmpty ? _email : "Verified MultiCoin Miner",
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: PaletteTokens.inkOnDarkMuted,
                              fontSize: 12,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: PaletteTokens.jadeBright.withValues(alpha: 0.2),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              widget.isGuest ? "GUEST EXPLORER" : "CLOUD SYNC ACTIVE",
                              style: const TextStyle(
                                color: PaletteTokens.jadeBright,
                                fontSize: 9.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // Grouped Security & Platform Section
              _sectionTitle("SECURITY & CLOUD"),
              SurfacePanel(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    _rowTile(
                      icon: Icons.verified_user_outlined,
                      tint: PaletteTokens.brandViolet,
                      title: "Encrypted Session",
                      subtitle: "TLS 1.3 HTTPS Cloud Sync",
                    ),
                    const Divider(height: 1, indent: 60, color: PaletteTokens.outline),
                    _rowTile(
                      icon: Icons.cloud_done_outlined,
                      tint: PaletteTokens.mintJade,
                      title: "MultiCoin Cloud Network",
                      subtitle: "Connected & Operational",
                    ),
                    const Divider(height: 1, indent: 60, color: PaletteTokens.outline),
                    _rowTile(
                      icon: Icons.smartphone_rounded,
                      tint: PaletteTokens.inkSecondary,
                      title: "Device Identifier",
                      subtitle: _installId.length > 20
                          ? "${_installId.substring(0, 18)}..."
                          : (_installId.isNotEmpty ? _installId : "Assigned"),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // Grouped Preferences & Legal Section
              _sectionTitle("MEMBERSHIP & LEGAL"),
              SurfacePanel(
                padding: EdgeInsets.zero,
                child: ListenableBuilder(
                  listenable: Listenable.merge([
                    AdsCoordinator.plansInStockNotifier,
                    SessionStore.adFreeState,
                  ]),
                  builder: (context, _) {
                    final showAdFreeRow =
                        AdsCoordinator.plansInStockNotifier.value || SessionStore.adFreeState.value;
                    return Column(
                      children: [
                        if (showAdFreeRow) ...[
                          _rowTile(
                            icon: Icons.workspace_premium_rounded,
                            tint: PaletteTokens.solarOrange,
                            title: "Ad-Free VIP Pass",
                            subtitle: "Remove banners, launch & mining ads",
                            chevron: true,
                            onTap: () {
                              AdsCoordinator.shared.registerActionTap(
                                context: context,
                                placement: 'vip_open',
                                onContinue: () {
                                  if (!mounted) return;
                                  Navigator.push(
                                    context,
                                    MaterialPageRoute(builder: (_) => const AdFreePassPage()),
                                  );
                                },
                              );
                            },
                          ),
                          const Divider(height: 1, indent: 60, color: PaletteTokens.outline),
                        ],
                        _rowTile(
                          icon: Icons.restore_rounded,
                          tint: PaletteTokens.solarOrange,
                          title: "Restore Purchases",
                          subtitle: "Sync prior App Store & cloud rig upgrades",
                          chevron: true,
                          onTap: _restoreAllPurchases,
                        ),
                        const Divider(height: 1, indent: 60, color: PaletteTokens.outline),
                        _rowTile(
                          icon: Icons.privacy_tip_outlined,
                          tint: PaletteTokens.brandViolet,
                          title: "Privacy Policy",
                          subtitle: "How MultiCoin safeguards your data",
                          chevron: true,
                          onTap: () {
                            TelemetryTracker.shared.recordPolicyViewed('privacy_policy');
                            PolicyViewerSheet.openPrivacyPolicy(context);
                          },
                        ),
                        const Divider(height: 1, indent: 60, color: PaletteTokens.outline),
                        _rowTile(
                          icon: Icons.description_outlined,
                          tint: PaletteTokens.brandIndigo,
                          title: "Terms & Conditions",
                          subtitle: "Service guidelines & usage terms",
                          chevron: true,
                          onTap: () {
                            TelemetryTracker.shared.recordPolicyViewed('terms_and_conditions');
                            PolicyViewerSheet.openTerms(context);
                          },
                        ),
                        const Divider(height: 1, indent: 60, color: PaletteTokens.outline),
                        _rowTile(
                          icon: Icons.tune_rounded,
                          tint: PaletteTokens.mintJade,
                          title: "Ad Privacy & Consent (EU/EEA)",
                          subtitle: "Review regional advertising preferences",
                          chevron: true,
                          onTap: () {
                            TelemetryTracker.shared.recordAdConsentOpened();
                            AdsCoordinator.shared.openPrivacyConsentSheet(context);
                          },
                        ),
                      ],
                    );
                  },
                ),
              ),

              const SizedBox(height: 10),
              const FeedNativeAdCard(pageKey: 'account'),
              const SizedBox(height: 14),

              // Account Actions
              _sectionTitle("ACCOUNT ACTIONS"),
              if (widget.isGuest)
                GradientCtaButton(
                  key: const Key('guest_account_signin_btn'),
                  height: 48,
                  label: "Sign In or Create Cloud Account",
                  leadingIcon: Icons.login_rounded,
                  fillGradient: PaletteTokens.brandGradient,
                  onPressed: widget.onSignInRequested,
                )
              else ...[
                GradientCtaButton(
                  height: 46,
                  label: "Sign Out",
                  leadingIcon: Icons.logout_rounded,
                  outlined: true,
                  onPressed: _confirmSignOut,
                ),
                const SizedBox(height: 10),
                Center(
                  child: TextButton.icon(
                    onPressed: _confirmDeleteAccount,
                    icon: const Icon(Icons.delete_forever_outlined,
                        size: 17, color: PaletteTokens.crimson),
                    label: const Text(
                      "Delete My Account",
                      style: TextStyle(
                        color: PaletteTokens.crimson,
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ),
              ],
            ],
            ),
          ),

          if (_actionBusy)
            Positioned.fill(
              child: Container(
                color: Colors.black54,
                alignment: Alignment.center,
                child: SurfacePanel(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const CircularProgressIndicator(color: PaletteTokens.brandViolet),
                      const SizedBox(height: 14),
                      Text(
                        _actionCaption,
                        style: const TextStyle(
                          color: PaletteTokens.inkPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _sectionTitle(String text) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        text,
        style: const TextStyle(
          color: PaletteTokens.inkMuted,
          fontSize: 11,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.8,
        ),
      ),
    );
  }

  Widget _rowTile({
    required IconData icon,
    required Color tint,
    required String title,
    required String subtitle,
    bool chevron = false,
    VoidCallback? onTap,
  }) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: tint.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: tint, size: 19),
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
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: PaletteTokens.inkSecondary,
                      fontSize: 11.5,
                    ),
                  ),
                ],
              ),
            ),
            if (chevron)
              const Icon(Icons.chevron_right_rounded, color: PaletteTokens.inkMuted, size: 20),
          ],
        ),
      ),
    );
  }
}
