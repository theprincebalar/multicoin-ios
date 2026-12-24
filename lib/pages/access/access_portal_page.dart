import 'package:flutter/material.dart';
import '../../components/gradient_cta_button.dart';
import '../../components/policy_viewer_sheet.dart';
import '../../components/responsive_frame.dart';
import '../../components/surface_panel.dart';
import '../../config/brand_copy.dart';
import '../../config/feedback_copy.dart';
import '../../config/palette_tokens.dart';
import '../../data/local/session_store.dart';
import '../../data/remote/endpoint_registry.dart';
import '../../data/remote/http_gateway.dart';
import '../../engine/ads_coordinator.dart';
import '../../engine/push_dispatcher.dart';
import '../../engine/telemetry_tracker.dart';

class AccessPortalPage extends StatefulWidget {
  final VoidCallback onSignedIn;
  final VoidCallback? onContinueAsGuest;

  const AccessPortalPage({
    super.key,
    required this.onSignedIn,
    this.onContinueAsGuest,
  });

  @override
  State<AccessPortalPage> createState() => _AccessPortalPageState();
}

class _AccessPortalPageState extends State<AccessPortalPage> {
  bool _signInView = true;
  bool _submitting = false;
  bool _acceptedPolicies = false;
  bool _obscurePassword = true;

  final _emailCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  final _handleCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    TelemetryTracker.shared.recordScreen('access_portal');
  }

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passCtrl.dispose();
    _handleCtrl.dispose();
    super.dispose();
  }

  Future<void> _handleSubmit() async {
    if (_submitting) return;
    final email = _emailCtrl.text.trim();
    final password = _passCtrl.text.trim();
    final handle = _handleCtrl.text.trim();

    if (!_signInView && handle.isEmpty) {
      HttpGateway.showNotice("Please choose a username.");
      return;
    }
    if (email.isEmpty || password.isEmpty) {
      HttpGateway.showNotice("Please enter your email and password.");
      return;
    }
    if (!email.contains('@') || !email.contains('.')) {
      HttpGateway.showNotice("Please enter a valid email address.");
      return;
    }
    if (!_signInView && password.length < 6) {
      HttpGateway.showNotice("Password must be at least 6 characters.");
      return;
    }
    if (!_signInView && !_acceptedPolicies) {
      HttpGateway.showNotice("Please agree to the Privacy Policy and Terms & Conditions.");
      return;
    }

    setState(() => _submitting = true);
    try {
      final pushToken = await PushDispatcher.shared.fetchToken();

      if (_signInView) {
        final body = <String, dynamic>{
          'email': email,
          'password': password,
          if (pushToken != null && pushToken.isNotEmpty) 'fcmToken': pushToken,
        };
        final res = await HttpGateway.postJson(
          EndpointRegistry.signIn,
          payload: body,
          authenticated: false,
        );

        if (!mounted) return;
        if (res != null && (res['ResponseCode'] == 1 || res['success'] == true)) {
          final data = res['data'] ?? res;
          final jwt = (data['token'] ?? '').toString();
          if (jwt.isEmpty) {
            HttpGateway.showNotice(FeedbackCopy.connectionFailed);
            return;
          }
          final account = (data['user'] ?? {}) as Map<String, dynamic>;
          final uid = account['_id']?.toString() ?? '';

          await SessionStore.persistSession(
            token: jwt,
            accountId: uid,
            handle: account['username']?.toString() ?? 'Miner',
            email: account['email']?.toString() ?? email,
          );

          final vip = account['ad'] == true || account['is_ad_free'] == true;
          await SessionStore.writeAdFreeStatus(vip);
          await SessionStore.writeBoostReviewDisabled(account['boostReviewDisabled'] == true);

          TelemetryTracker.shared.updateAdFreeTrait(vip);
          TelemetryTracker.shared.recordSignIn(method: 'email', userId: uid);

          HttpGateway.resetMemoryCache();
          HttpGateway.showNotice(FeedbackCopy.signedInOk, positive: true);
          if (mounted) widget.onSignedIn();
        }
      } else {
        final body = <String, dynamic>{
          'email': email,
          'password': password,
          'username': handle,
          if (pushToken != null && pushToken.isNotEmpty) 'fcmToken': pushToken,
        };

        final res = await HttpGateway.postJson(
          EndpointRegistry.signUp,
          payload: body,
          authenticated: false,
        );

        if (!mounted) return;
        if (res != null && (res['ResponseCode'] == 1 || res['success'] == true)) {
          final data = res['data'] ?? res;
          final jwt = (data['token'] ?? '').toString();
          if (jwt.isEmpty) {
            HttpGateway.showNotice(FeedbackCopy.connectionFailed);
            return;
          }
          final account = (data['user'] ?? {}) as Map<String, dynamic>;
          final uid = account['_id']?.toString() ?? '';

          await SessionStore.persistSession(
            token: jwt,
            accountId: uid,
            handle: account['username']?.toString() ?? handle,
            email: account['email']?.toString() ?? email,
          );

          final vip = account['ad'] == true || account['is_ad_free'] == true;
          await SessionStore.writeAdFreeStatus(vip);
          await SessionStore.writeBoostReviewDisabled(account['boostReviewDisabled'] == true);

          TelemetryTracker.shared.updateAdFreeTrait(vip);
          TelemetryTracker.shared.recordSignUp(method: 'email', userId: uid);

          HttpGateway.resetMemoryCache();
          HttpGateway.showNotice(FeedbackCopy.accountCreatedOk, positive: true);
          if (mounted) widget.onSignedIn();
        }
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: PaletteTokens.canvas,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
          child: ResponsiveCenterBox(
            maxWidth: 480,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
              // Brand Hero Header
              Container(
                padding: const EdgeInsets.all(22),
                decoration: BoxDecoration(
                  gradient: PaletteTokens.heroGradient,
                  borderRadius: BorderRadius.circular(24),
                  boxShadow: const [
                    BoxShadow(
                      color: PaletteTokens.shadowViolet,
                      blurRadius: 24,
                      offset: Offset(0, 8),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(16),
                      child: Image.asset(
                        'assets/brand/multicoin_mark.webp',
                        width: 56,
                        height: 56,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => Container(
                          width: 56,
                          height: 56,
                          color: PaletteTokens.brandViolet,
                          alignment: Alignment.center,
                          child: const Text(
                            'MC',
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w900,
                              fontSize: 20,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            BrandCopy.brandTitle,
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 22,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _signInView
                                ? "Sign in to your cloud mining console"
                                : "Create your free MultiCoin account",
                            style: const TextStyle(
                              color: PaletteTokens.inkOnDarkMuted,
                              fontSize: 12.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              // Mode Switcher Pills
              Container(
                padding: const EdgeInsets.all(5),
                decoration: BoxDecoration(
                  color: PaletteTokens.surfaceTint,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Row(
                  children: [
                    _modeButton(BrandCopy.signInTab, _signInView, () {
                      setState(() => _signInView = true);
                    }),
                    _modeButton(BrandCopy.signUpTab, !_signInView, () {
                      setState(() => _signInView = false);
                    }),
                  ],
                ),
              ),
              const SizedBox(height: 18),

              // Form Card
              SurfacePanel(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (!_signInView) ...[
                      _fieldLabel(BrandCopy.handleFieldLabel),
                      _textField(
                        controller: _handleCtrl,
                        hint: "Choose a miner username",
                        icon: Icons.person_outline_rounded,
                      ),
                      const SizedBox(height: 14),
                    ],
                    _fieldLabel(BrandCopy.emailFieldLabel),
                    _textField(
                      controller: _emailCtrl,
                      hint: "you@example.com",
                      icon: Icons.mail_outline_rounded,
                      keyboard: TextInputType.emailAddress,
                    ),
                    const SizedBox(height: 14),
                    _fieldLabel(BrandCopy.passwordFieldLabel),
                    _textField(
                      controller: _passCtrl,
                      hint: "Enter your password",
                      icon: Icons.lock_outline_rounded,
                      obscure: _obscurePassword,
                      suffix: IconButton(
                        icon: Icon(
                          _obscurePassword
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                          color: PaletteTokens.inkMuted,
                          size: 19,
                        ),
                        onPressed: () =>
                            setState(() => _obscurePassword = !_obscurePassword),
                      ),
                    ),
                    if (!_signInView) ...[
                      const SizedBox(height: 16),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: 24,
                            height: 24,
                            child: Checkbox(
                              value: _acceptedPolicies,
                              activeColor: PaletteTokens.brandViolet,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(6),
                              ),
                              onChanged: (v) =>
                                  setState(() => _acceptedPolicies = v ?? false),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Wrap(
                              children: [
                                const Text(
                                  "I agree to the ",
                                  style: TextStyle(
                                    color: PaletteTokens.inkSecondary,
                                    fontSize: 12,
                                  ),
                                ),
                                GestureDetector(
                                  onTap: () => PolicyViewerSheet.openPrivacyPolicy(context),
                                  child: const Text(
                                    "Privacy Policy",
                                    style: TextStyle(
                                      color: PaletteTokens.brandViolet,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                const Text(
                                  " and ",
                                  style: TextStyle(
                                    color: PaletteTokens.inkSecondary,
                                    fontSize: 12,
                                  ),
                                ),
                                GestureDetector(
                                  onTap: () => PolicyViewerSheet.openTerms(context),
                                  child: const Text(
                                    "Terms & Conditions",
                                    style: TextStyle(
                                      color: PaletteTokens.brandViolet,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 22),
                    GradientCtaButton(
                      label: _signInView ? "Sign In to MultiCoin" : "Create Free Account",
                      leadingIcon: _signInView
                          ? Icons.login_rounded
                          : Icons.person_add_alt_1_rounded,
                      fillGradient: _signInView
                          ? PaletteTokens.brandGradient
                          : PaletteTokens.solarGradient,
                      busy: _submitting,
                      onPressed: _handleSubmit,
                    ),
                    if (widget.onContinueAsGuest != null)
                      ValueListenableBuilder<bool>(
                        valueListenable: AdsCoordinator.allowGuestModeNotifier,
                        builder: (context, allowGuest, _) {
                          if (!allowGuest) return const SizedBox.shrink();
                          return Padding(
                            padding: const EdgeInsets.only(top: 12),
                            child: GradientCtaButton(
                              key: const Key('guest_explore_btn'),
                              height: 46,
                              label: "Explore as Guest",
                              leadingIcon: Icons.explore_outlined,
                              outlined: true,
                              onPressed: _submitting ? null : widget.onContinueAsGuest,
                            ),
                          );
                        },
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 18),

              // Footer Legal Links
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  TextButton(
                    onPressed: () => PolicyViewerSheet.openPrivacyPolicy(context),
                    child: const Text(
                      "Privacy Policy",
                      style: TextStyle(color: PaletteTokens.inkSecondary, fontSize: 12),
                    ),
                  ),
                  const Text("•", style: TextStyle(color: PaletteTokens.inkMuted)),
                  TextButton(
                    onPressed: () => PolicyViewerSheet.openTerms(context),
                    child: const Text(
                      "Terms & Conditions",
                      style: TextStyle(color: PaletteTokens.inkSecondary, fontSize: 12),
                    ),
                  ),
                ],
              ),
            ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _modeButton(String label, bool active, VoidCallback onTap) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(vertical: 11),
          decoration: BoxDecoration(
            color: active ? PaletteTokens.card : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            boxShadow: active
                ? const [
                    BoxShadow(
                      color: PaletteTokens.shadowSoft,
                      blurRadius: 8,
                      offset: Offset(0, 2),
                    ),
                  ]
                : null,
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
              color: active ? PaletteTokens.brandViolet : PaletteTokens.inkSecondary,
              fontWeight: FontWeight.w800,
              fontSize: 13,
            ),
          ),
        ),
      ),
    );
  }

  Widget _fieldLabel(String label) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(
        label,
        style: const TextStyle(
          color: PaletteTokens.inkPrimary,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Widget _textField({
    required TextEditingController controller,
    required String hint,
    required IconData icon,
    bool obscure = false,
    TextInputType? keyboard,
    Widget? suffix,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: PaletteTokens.surfaceTint,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: PaletteTokens.outline),
      ),
      child: TextField(
        controller: controller,
        obscureText: obscure,
        keyboardType: keyboard,
        style: const TextStyle(
          color: PaletteTokens.inkPrimary,
          fontSize: 14,
          fontWeight: FontWeight.w600,
        ),
        decoration: InputDecoration(
          border: InputBorder.none,
          prefixIcon: Icon(icon, color: PaletteTokens.brandViolet, size: 19),
          suffixIcon: suffix,
          hintText: hint,
          hintStyle: const TextStyle(color: PaletteTokens.inkMuted, fontSize: 13),
          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        ),
      ),
    );
  }
}
