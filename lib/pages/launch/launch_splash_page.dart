import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../config/brand_copy.dart';
import '../../config/palette_tokens.dart';
import '../../data/local/session_store.dart';
import '../../engine/ads_coordinator.dart';
import '../../engine/telemetry_tracker.dart';
import '../../main.dart';
import '../access/access_portal_page.dart';
import '../walkthrough/intro_walkthrough_page.dart';

class LaunchSplashPage extends StatefulWidget {
  final VoidCallback? onReady;

  const LaunchSplashPage({super.key, this.onReady});

  @override
  State<LaunchSplashPage> createState() => _LaunchSplashPageState();
}

class _LaunchSplashPageState extends State<LaunchSplashPage>
    with TickerProviderStateMixin {
  late final AnimationController _orbitCtrl;
  late final AnimationController _pulseCtrl;
  late final AnimationController _entranceCtrl;
  late final AnimationController _bootCtrl;

  late final Animation<double> _pulseAnim;
  late final Animation<double> _logoScale;
  late final Animation<double> _contentFade;
  late final Animation<Offset> _contentSlide;
  late final Animation<double> _bootCurve;

  String _stageCaption = "Connecting to MultiCoin nodes...";
  bool _launched = false;

  static const List<Map<String, dynamic>> _supportedChips = [
    {'sym': 'BTC', 'color': Color(0xFFF59E0B)},
    {'sym': 'ETH', 'color': Color(0xFF6C3BFF)},
    {'sym': 'USDT', 'color': Color(0xFF10B981)},
    {'sym': 'LTC', 'color': Color(0xFF3B82F6)},
    {'sym': 'XMR', 'color': Color(0xFFFF6B2C)},
  ];

  @override
  void initState() {
    super.initState();
    TelemetryTracker.shared.recordScreen('launch_splash');

    _orbitCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 14),
    )..repeat();

    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1900),
    )..repeat(reverse: true);

    _pulseAnim = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _pulseCtrl, curve: Curves.easeInOutSine),
    );

    _entranceCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 750),
    )..forward();

    _logoScale = Tween<double>(begin: 0.86, end: 1.0).animate(
      CurvedAnimation(parent: _entranceCtrl, curve: Curves.easeOutBack),
    );

    _contentFade = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _entranceCtrl,
        curve: const Interval(0.18, 1.0, curve: Curves.easeOut),
      ),
    );

    _contentSlide = Tween<Offset>(
      begin: const Offset(0, 0.14),
      end: Offset.zero,
    ).animate(
      CurvedAnimation(
        parent: _entranceCtrl,
        curve: const Interval(0.18, 1.0, curve: Curves.easeOutCubic),
      ),
    );

    _bootCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1950),
    );

    _bootCurve = CurvedAnimation(parent: _bootCtrl, curve: Curves.easeInOutCubic)
      ..addListener(() {
        if (!mounted) return;
        final p = _bootCurve.value;
        final next = p < 0.28
            ? "Connecting to MultiCoin nodes..."
            : (p < 0.62
                ? "Calibrating 5-asset cloud hashrate..."
                : (p < 0.90
                    ? "Verifying encrypted ledger session..."
                    : "MultiCoin Cloud Ready"));
        if (next != _stageCaption) {
          setState(() => _stageCaption = next);
        }
      });

    _runBootSequence();
  }

  Future<void> _runBootSequence() async {
    if (_launched) return;
    _launched = true;

    final introFuture = SessionStore.hasCompletedIntro();
    final authedFuture = SessionStore.hasActiveSession();
    final handleFuture = SessionStore.readHandle();
    final launchedBeforeFuture = SessionStore.hasLaunchedBefore();

    await Future.wait([
      _bootCtrl.forward(),
      Future.delayed(const Duration(milliseconds: 1950)),
      AdsCoordinator.shared.ensureRemoteConfigLoaded(
        timeout: const Duration(milliseconds: 3000),
      ),
    ]);

    if (!mounted) return;

    final launchedBefore = await launchedBeforeFuture;
    final isFirstLaunch = !launchedBefore;
    await SessionStore.markAppLaunched();

    await AdsCoordinator.shared.presentSplashAppOpen(isFirstLaunch: isFirstLaunch);
    if (!mounted) return;
    AdsCoordinator.shared.completeSplashPhase();

    if (widget.onReady != null) {
      widget.onReady!();
      return;
    }

    final introDone = await introFuture;
    final authed = await authedFuture;
    final handle = await handleFuture;
    if (!mounted) return;

    if (!introDone && AdsCoordinator.shared.showOnboarding) {
      _replaceWith(IntroWalkthroughPage(onFinish: _continuePostIntro));
    } else if (authed) {
      _replaceWith(
        CoinDeckShell(
          handle: handle,
          onSignOut: () async {
            await SessionStore.wipeSession();
            if (!mounted) return;
            Navigator.pushAndRemoveUntil(
              context,
              MaterialPageRoute(
                builder: (_) => AccessPortalPage(onSignedIn: _runBootSequence),
              ),
              (_) => false,
            );
          },
        ),
      );
    } else {
      _replaceWith(AccessPortalPage(onSignedIn: _runBootSequence));
    }
  }

  Future<void> _continuePostIntro() async {
    await SessionStore.markIntroCompleted(true);
    final authed = await SessionStore.hasActiveSession();
    final handle = await SessionStore.readHandle();
    if (!mounted) return;
    if (authed) {
      _replaceWith(
        CoinDeckShell(
          handle: handle,
          onSignOut: () async {
            await SessionStore.wipeSession();
            if (!mounted) return;
            _replaceWith(AccessPortalPage(onSignedIn: _runBootSequence));
          },
        ),
      );
    } else {
      _replaceWith(AccessPortalPage(onSignedIn: _runBootSequence));
    }
  }

  void _replaceWith(Widget page) {
    Navigator.of(context).pushReplacement(
      PageRouteBuilder(
        pageBuilder: (_, _, _) => page,
        transitionsBuilder: (_, anim, _, child) => FadeTransition(opacity: anim, child: child),
        transitionDuration: const Duration(milliseconds: 360),
      ),
    );
  }

  @override
  void dispose() {
    _orbitCtrl.dispose();
    _pulseCtrl.dispose();
    _entranceCtrl.dispose();
    _bootCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
        statusBarBrightness: Brightness.light,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: Brightness.dark,
      ),
      child: Scaffold(
        backgroundColor: const Color(0xFFF6F5FF),
        body: Stack(
          fit: StackFit.expand,
          children: [
            // 1. Luminous Porcelain Daylight Mesh Backdrop
            Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Color(0xFFFFFFFF),
                    Color(0xFFF5F3FF),
                    Color(0xFFECEEFF),
                  ],
                ),
              ),
            ),
            // Soft Ambient Daylight Color Orbs
            Positioned(
              top: -90,
              right: -70,
              child: Container(
                width: 280,
                height: 280,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      PaletteTokens.brandViolet.withValues(alpha: 0.16),
                      PaletteTokens.brandViolet.withValues(alpha: 0.0),
                    ],
                  ),
                ),
              ),
            ),
            Positioned(
              bottom: 60,
              left: -95,
              child: Container(
                width: 260,
                height: 260,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      PaletteTokens.solarOrange.withValues(alpha: 0.13),
                      PaletteTokens.solarOrange.withValues(alpha: 0.0),
                    ],
                  ),
                ),
              ),
            ),
            Positioned(
              top: 240,
              right: -60,
              child: Container(
                width: 190,
                height: 190,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      PaletteTokens.jadeBright.withValues(alpha: 0.10),
                      PaletteTokens.jadeBright.withValues(alpha: 0.0),
                    ],
                  ),
                ),
              ),
            ),

            // 2. Main Foreground Content
            SafeArea(
              child: LayoutBuilder(
                builder: (context, viewport) => SingleChildScrollView(
                  physics: const ClampingScrollPhysics(),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: viewport.maxHeight),
                    child: IntrinsicHeight(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
                        child: Column(
                  children: [
                    // Subtle Top Network Status Pill
                    FadeTransition(
                      opacity: _contentFade,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.85),
                          borderRadius: BorderRadius.circular(30),
                          border: Border.all(color: PaletteTokens.outline),
                          boxShadow: const [
                            BoxShadow(
                              color: PaletteTokens.shadowSoft,
                              blurRadius: 14,
                              offset: Offset(0, 4),
                            ),
                          ],
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            AnimatedBuilder(
                              animation: _pulseAnim,
                              builder: (_, _) => Container(
                                width: 8,
                                height: 8,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: PaletteTokens.jadeBright,
                                  boxShadow: [
                                    BoxShadow(
                                      color: PaletteTokens.jadeBright
                                          .withValues(alpha: 0.25 + 0.45 * _pulseAnim.value),
                                      blurRadius: 8,
                                      spreadRadius: 2 * _pulseAnim.value,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Text(
                              "CLOUD ENGINE ONLINE • V1.0",
                              style: TextStyle(
                                color: PaletteTokens.inkSecondary,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 1.0,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                    const Spacer(flex: 2),

                    // 3. Centerpiece Animated Orbital Rings + Floating Royal Violet Logo
                    ScaleTransition(
                      scale: _logoScale,
                      child: SizedBox(
                        width: 248,
                        height: 248,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            // Smooth rotating architectural rings & nodes
                            AnimatedBuilder(
                              animation: _orbitCtrl,
                              builder: (_, _) => CustomPaint(
                                size: const Size(248, 248),
                                painter: _DaylightOrbitPainter(
                                  angle: _orbitCtrl.value * math.pi * 2,
                                ),
                              ),
                            ),
                            // Soft pulsing violet halo behind icon
                            AnimatedBuilder(
                              animation: _pulseAnim,
                              builder: (_, _) => Container(
                                width: 132 + (_pulseAnim.value * 14),
                                height: 132 + (_pulseAnim.value * 14),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(38),
                                  color: PaletteTokens.brandViolet
                                      .withValues(alpha: 0.11 - (_pulseAnim.value * 0.05)),
                                ),
                              ),
                            ),
                            // Elevated Frosted Porcelain Frame + Full-Bleed Option B Square Icon
                            Container(
                              width: 118,
                              height: 118,
                              padding: const EdgeInsets.all(6),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(32),
                                border: Border.all(
                                  color: PaletteTokens.brandViolet.withValues(alpha: 0.16),
                                  width: 1.4,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: PaletteTokens.brandViolet.withValues(alpha: 0.28),
                                    blurRadius: 34,
                                    spreadRadius: 2,
                                    offset: const Offset(0, 14),
                                  ),
                                  const BoxShadow(
                                    color: Color(0x14181326),
                                    blurRadius: 14,
                                    offset: Offset(0, 4),
                                  ),
                                ],
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(26),
                                child: Image.asset(
                                  'assets/brand/multicoin_icon_512.webp',
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, _, _) => Container(
                                    decoration: const BoxDecoration(
                                      gradient: PaletteTokens.brandGradient,
                                    ),
                                    alignment: Alignment.center,
                                    child: const Text(
                                      'M',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 42,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                    const SizedBox(height: 14),

                    // 4. Crisp Editorial Wordmark + Multi-Coin Asset Strip
                    FadeTransition(
                      opacity: _contentFade,
                      child: SlideTransition(
                        position: _contentSlide,
                        child: Column(
                          children: [
                            RichText(
                              text: const TextSpan(
                                style: TextStyle(
                                  fontFamily: 'Poppins',
                                  fontSize: 34,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: -0.8,
                                ),
                                children: [
                                  TextSpan(
                                    text: 'Multi',
                                    style: TextStyle(color: PaletteTokens.inkPrimary),
                                  ),
                                  TextSpan(
                                    text: 'Coin',
                                    style: TextStyle(color: PaletteTokens.brandViolet),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 6),
                            const Text(
                              BrandCopy.brandMotto,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: PaletteTokens.inkSecondary,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            const SizedBox(height: 18),
                            // Sleek 5-Coin Micro Chips
                            Wrap(
                              spacing: 7,
                              runSpacing: 7,
                              alignment: WrapAlignment.center,
                              children: _supportedChips.map((chip) {
                                final accent = chip['color'] as Color;
                                return Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.9),
                                    borderRadius: BorderRadius.circular(20),
                                    border: Border.all(color: PaletteTokens.outline),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Container(
                                        width: 6.5,
                                        height: 6.5,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: accent,
                                        ),
                                      ),
                                      const SizedBox(width: 5),
                                      Text(
                                        chip['sym'] as String,
                                        style: const TextStyle(
                                          color: PaletteTokens.inkPrimary,
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w800,
                                          letterSpacing: 0.3,
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              }).toList(),
                            ),
                          ],
                        ),
                      ),
                    ),

                    const Spacer(flex: 3),

                    // 5. Elevated Porcelain Telemetry Boot Card
                    FadeTransition(
                      opacity: _contentFade,
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(22),
                          border: Border.all(color: PaletteTokens.outline),
                          boxShadow: [
                            BoxShadow(
                              color: PaletteTokens.brandViolet.withValues(alpha: 0.08),
                              blurRadius: 24,
                              offset: const Offset(0, 10),
                            ),
                          ],
                        ),
                        child: AnimatedBuilder(
                          animation: _bootCurve,
                          builder: (_, _) {
                            final pct = (_bootCurve.value * 100).round();
                            return Column(
                              children: [
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Flexible(
                                      child: Text(
                                        _stageCaption,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: PaletteTokens.inkPrimary,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        color: PaletteTokens.violetTint,
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Text(
                                        "$pct%",
                                        style: const TextStyle(
                                          color: PaletteTokens.brandViolet,
                                          fontSize: 11,
                                          fontWeight: FontWeight.w900,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 11),
                                LayoutBuilder(
                                  builder: (_, constraints) {
                                    final maxW = constraints.maxWidth.isFinite && constraints.maxWidth > 0
                                        ? constraints.maxWidth
                                        : 0.0;
                                    final minW = math.min(10.0, maxW);
                                    final fillW = (maxW * _bootCurve.value).clamp(minW, maxW);
                                    return Container(
                                      height: 8,
                                      width: double.infinity,
                                      decoration: BoxDecoration(
                                        color: PaletteTokens.surfaceTint,
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      alignment: Alignment.centerLeft,
                                      child: Container(
                                        height: 8,
                                        width: fillW,
                                        decoration: BoxDecoration(
                                          gradient: const LinearGradient(
                                            colors: [
                                              PaletteTokens.brandViolet,
                                              PaletteTokens.brandVioletSoft,
                                              PaletteTokens.solarOrange,
                                            ],
                                          ),
                                          borderRadius: BorderRadius.circular(10),
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ],
                            );
                          },
                        ),
                      ),
                    ),

                    const SizedBox(height: 14),
                    const Text(
                      "ENCRYPTED CLOUD TELEMETRY • ZERO BATTERY DRAIN",
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: PaletteTokens.inkMuted,
                        fontSize: 9.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.0,
                      ),
                    ),
                  ],
                ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DaylightOrbitPainter extends CustomPainter {
  final double angle;

  _DaylightOrbitPainter({required this.angle});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);

    // Outer faint solid architectural ring
    final outerRadius = size.width * 0.47;
    final outerPaint = Paint()
      ..color = PaletteTokens.brandViolet.withValues(alpha: 0.11)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    canvas.drawCircle(center, outerRadius, outerPaint);

    // Middle dashed ring rotating clockwise
    final midRadius = size.width * 0.37;
    final dashPaint = Paint()
      ..color = PaletteTokens.brandViolet.withValues(alpha: 0.22)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;

    const dashCount = 24;
    const sweepStep = (math.pi * 2) / dashCount;
    for (int i = 0; i < dashCount; i++) {
      final start = angle + i * sweepStep;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: midRadius),
        start,
        sweepStep * 0.45,
        false,
        dashPaint,
      );
    }

    // Orbiting accent nodes (Royal Violet, Solar Tangerine, Mint Jade)
    void drawNode(double radius, double theta, Color color, double dotR) {
      final pt = Offset(
        center.dx + radius * math.cos(theta),
        center.dy + radius * math.sin(theta),
      );
      canvas.drawCircle(
        pt,
        dotR + 3.5,
        Paint()..color = color.withValues(alpha: 0.20),
      );
      canvas.drawCircle(pt, dotR, Paint()..color = color);
    }

    drawNode(outerRadius, angle - math.pi * 0.35, PaletteTokens.brandViolet, 4.2);
    drawNode(outerRadius, angle + math.pi * 0.65, PaletteTokens.solarOrange, 4.0);
    drawNode(midRadius, -angle * 1.4 + math.pi * 0.15, PaletteTokens.jadeBright, 3.4);
  }

  @override
  bool shouldRepaint(covariant _DaylightOrbitPainter oldDelegate) =>
      oldDelegate.angle != angle;
}
