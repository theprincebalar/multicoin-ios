import 'package:flutter/material.dart';
import '../../components/gradient_cta_button.dart';
import '../../components/responsive_frame.dart';
import '../../config/brand_copy.dart';
import '../../config/palette_tokens.dart';
import '../../data/local/session_store.dart';
import '../../engine/telemetry_tracker.dart';

class IntroWalkthroughPage extends StatefulWidget {
  final VoidCallback onFinish;

  const IntroWalkthroughPage({super.key, required this.onFinish});

  @override
  State<IntroWalkthroughPage> createState() => _IntroWalkthroughPageState();
}

class _IntroWalkthroughPageState extends State<IntroWalkthroughPage> {
  final PageController _pager = PageController();
  int _activeStep = 0;

  static const List<_WalkthroughSlide> _slides = [
    _WalkthroughSlide(
      eyebrow: "CLOUD TELEMETRY ENGINE",
      headline: "Zero Battery Drain,\n100% Cloud Powered",
      body:
          "Run 12-hour remote cloud mining cycles and virtual hashrate telemetry straight from your phone—with zero device CPU usage and zero battery heat.",
      icon: Icons.cloud_done_rounded,
      tintFill: PaletteTokens.violetTint,
      accent: PaletteTokens.brandViolet,
      chips: ["0% Device CPU", "12h Cloud Cycles", "24/7 Auto Loop"],
    ),
    _WalkthroughSlide(
      eyebrow: "MULTI-COIN & LIVE INTEL",
      headline: "5 Crypto Assets &\nGlobal Cloud Nodes",
      body:
          "Track BTC, USDT, ETH, LTC, and XMR alongside live Bitcoin network stats, clean-energy global cloud regions, and interactive latency checks.",
      icon: Icons.public_rounded,
      tintFill: PaletteTokens.orangeTint,
      accent: PaletteTokens.solarOrange,
      chips: ["5 Crypto Assets", "Live BTC Network", "Global Cloud Nodes"],
    ),
    _WalkthroughSlide(
      eyebrow: "TURBO & FLEET ANALYTICS",
      headline: "2x Speed Boosts &\nCloud Rig Fleet",
      body:
          "Activate instant 2x Turbo speed boosts, upgrade your virtual cloud rig capacity, and monitor your 7-day hashrate efficiency & operator milestones.",
      icon: Icons.rocket_launch_rounded,
      tintFill: PaletteTokens.jadeTint,
      accent: PaletteTokens.mintJade,
      chips: ["2x Hourly Turbo", "Scalable Cloud Rigs", "7-Day Analytics"],
    ),
  ];

  List<_WalkthroughSlide> get _activeSlides => _slides;

  @override
  void initState() {
    super.initState();
    TelemetryTracker.shared.recordIntroStarted();
    TelemetryTracker.shared.recordIntroSlide(0, _activeSlides[0].headline);
  }

  @override
  void dispose() {
    _pager.dispose();
    super.dispose();
  }

  Future<void> _complete() async {
    await SessionStore.markIntroCompleted(true);
    await TelemetryTracker.shared.recordIntroDone();
    widget.onFinish();
  }

  Future<void> _skip() async {
    await TelemetryTracker.shared.recordIntroSkipped(_activeStep);
    await _complete();
  }

  void _advance() {
    if (_activeStep < _activeSlides.length - 1) {
      _pager.nextPage(
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
      );
    } else {
      _complete();
    }
  }

  @override
  Widget build(BuildContext context) {
    final slides = _activeSlides;
    final isLast = _activeStep >= slides.length - 1;

    return Scaffold(
      backgroundColor: PaletteTokens.canvas,
      body: SafeArea(
        child: ResponsiveCenterBox(
          maxWidth: 580,
          child: Column(
            children: [
            // Top Progress Segments + Skip
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 16, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Row(
                      children: List.generate(slides.length, (i) {
                        final filled = i <= _activeStep;
                        return Expanded(
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 250),
                            height: 5,
                            margin: EdgeInsets.only(right: i < slides.length - 1 ? 6 : 0),
                            decoration: BoxDecoration(
                              color: filled
                                  ? PaletteTokens.brandViolet
                                  : PaletteTokens.outlineStrong,
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                        );
                      }),
                    ),
                  ),
                  const SizedBox(width: 12),
                  TextButton(
                    onPressed: _skip,
                    child: const Text(
                      "Skip",
                      style: TextStyle(
                        color: PaletteTokens.inkSecondary,
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // Slides Viewport
            Expanded(
              child: PageView.builder(
                controller: _pager,
                itemCount: slides.length,
                onPageChanged: (index) {
                  setState(() => _activeStep = index);
                  TelemetryTracker.shared.recordIntroSlide(index, slides[index].headline);
                },
                itemBuilder: (_, idx) {
                  final slide = slides[idx];
                  return SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Visual Stage Card
                        Container(
                          width: double.infinity,
                          height: 220,
                          decoration: BoxDecoration(
                            color: slide.tintFill,
                            borderRadius: BorderRadius.circular(28),
                            border: Border.all(
                              color: slide.accent.withValues(alpha: 0.25),
                              width: 1.2,
                            ),
                          ),
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              Container(
                                width: 140,
                                height: 140,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: slide.accent.withValues(alpha: 0.12),
                                ),
                              ),
                              Container(
                                width: 92,
                                height: 92,
                                decoration: BoxDecoration(
                                  color: slide.accent,
                                  borderRadius: BorderRadius.circular(26),
                                  boxShadow: [
                                    BoxShadow(
                                      color: slide.accent.withValues(alpha: 0.35),
                                      blurRadius: 22,
                                      offset: const Offset(0, 10),
                                    ),
                                  ],
                                ),
                                child: Icon(slide.icon, color: Colors.white, size: 46),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 28),

                        // Eyebrow Tag
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            color: slide.tintFill,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            slide.eyebrow,
                            style: TextStyle(
                              color: slide.accent,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.0,
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),

                        Text(
                          slide.headline,
                          style: const TextStyle(
                            color: PaletteTokens.inkPrimary,
                            fontSize: 26,
                            fontWeight: FontWeight.w900,
                            height: 1.2,
                            letterSpacing: -0.4,
                          ),
                        ),
                        const SizedBox(height: 12),

                        Text(
                          slide.body,
                          style: const TextStyle(
                            color: PaletteTokens.inkSecondary,
                            fontSize: 14,
                            height: 1.6,
                          ),
                        ),
                        const SizedBox(height: 20),

                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: slide.chips
                              .map(
                                (label) => Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 12, vertical: 7),
                                  decoration: BoxDecoration(
                                    color: PaletteTokens.card,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(color: PaletteTokens.outline),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(Icons.check_circle_rounded,
                                          size: 14, color: slide.accent),
                                      const SizedBox(width: 6),
                                      Text(
                                        label,
                                        style: const TextStyle(
                                          color: PaletteTokens.inkPrimary,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              )
                              .toList(),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),

            // Bottom Action Bar
            Container(
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 20),
              decoration: const BoxDecoration(
                color: PaletteTokens.card,
                border: Border(top: BorderSide(color: PaletteTokens.outline)),
              ),
              child: Row(
                children: [
                  if (_activeStep > 0) ...[
                    SizedBox(
                      width: 52,
                      height: 52,
                      child: OutlinedButton(
                        onPressed: () => _pager.previousPage(
                          duration: const Duration(milliseconds: 280),
                          curve: Curves.easeOutCubic,
                        ),
                        style: OutlinedButton.styleFrom(
                          padding: EdgeInsets.zero,
                          side: const BorderSide(color: PaletteTokens.outlineStrong),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: const Icon(
                          Icons.arrow_back_rounded,
                          color: PaletteTokens.inkPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: GradientCtaButton(
                      height: 52,
                      label: isLast
                          ? "Enter ${BrandCopy.brandTitle}"
                          : "Continue",
                      leadingIcon: isLast
                          ? Icons.rocket_launch_rounded
                          : Icons.arrow_forward_rounded,
                      fillGradient:
                          isLast ? PaletteTokens.solarGradient : PaletteTokens.brandGradient,
                      onPressed: _advance,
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
}

class _WalkthroughSlide {
  final String eyebrow;
  final String headline;
  final String body;
  final IconData icon;
  final Color tintFill;
  final Color accent;
  final List<String> chips;

  const _WalkthroughSlide({
    required this.eyebrow,
    required this.headline,
    required this.body,
    required this.icon,
    required this.tintFill,
    required this.accent,
    required this.chips,
  });
}
