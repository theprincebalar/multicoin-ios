import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../config/palette_tokens.dart';
import '../engine/ads_coordinator.dart';

/// MultiCoin's signature horizontal-editorial Quantum Reactor Console Card.
/// Visually distinct from radial gauges: combines a deep plum-indigo hero surface,
/// live hashrate readout, hexagonal rotating core switch, and segmented 12h cycle bar.
class MiningReactorPanel extends StatefulWidget {
  final double hashSpeed;
  final bool cycleRunning;
  final bool assetLocked;
  final double unlockCostUsd;
  final String? unlockCostDisplay;
  final String countdownLabel;
  final String assetTicker;
  final String assetName;
  final double estCycleUsd;
  final double progressFraction;
  final bool boostRunning;
  final bool autoMineActive;
  final VoidCallback onCoreTap;
  final bool tabVisible;

  const MiningReactorPanel({
    super.key,
    required this.hashSpeed,
    required this.cycleRunning,
    this.assetLocked = false,
    this.unlockCostUsd = 0.0,
    this.unlockCostDisplay,
    required this.countdownLabel,
    required this.assetTicker,
    required this.assetName,
    this.estCycleUsd = 0.30,
    this.progressFraction = 0.0,
    this.boostRunning = false,
    this.autoMineActive = false,
    required this.onCoreTap,
    this.tabVisible = true,
  });

  @override
  State<MiningReactorPanel> createState() => _MiningReactorPanelState();
}

class _MiningReactorPanelState extends State<MiningReactorPanel>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseLoop;

  static const List<String> _liveHashes = [
    "mc#9F4A..72C1",
    "mc#3E8B..04D9",
    "mc#C12F..88A6",
    "mc#7B04..5E12",
    "mc#A6D9..3F70",
  ];

  @override
  void initState() {
    super.initState();
    _pulseLoop = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2800),
    );
    _syncLoop();
  }

  @override
  void didUpdateWidget(covariant MiningReactorPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.cycleRunning != widget.cycleRunning ||
        oldWidget.tabVisible != widget.tabVisible) {
      _syncLoop();
    }
  }

  void _syncLoop() {
    if (widget.cycleRunning && widget.tabVisible) {
      if (!_pulseLoop.isAnimating) _pulseLoop.repeat();
    } else {
      if (_pulseLoop.isAnimating) _pulseLoop.stop();
      if (!widget.cycleRunning) _pulseLoop.value = 0.0;
    }
  }

  @override
  void dispose() {
    _pulseLoop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final Color statusTone = widget.assetLocked
        ? PaletteTokens.solarAmber
        : (widget.cycleRunning ? PaletteTokens.jadeBright : PaletteTokens.brandVioletSoft);

    final String statusText = widget.assetLocked
        ? "LOCKED ASSET"
        : (widget.cycleRunning
            ? (widget.boostRunning
                ? (widget.autoMineActive ? "2X AUTOPILOT" : "2X TURBO MINING")
                : (widget.autoMineActive ? "AUTOPILOT 24/7" : "CLOUD NODE ACTIVE"))
            : (widget.autoMineActive ? "AUTOPILOT READY" : "NODE STANDBY"));

    final String ctaHint = widget.assetLocked
        ? "Unlock (${(widget.unlockCostDisplay != null && widget.unlockCostDisplay!.isNotEmpty) ? widget.unlockCostDisplay : '\$${widget.unlockCostUsd.toStringAsFixed(2)}'})"
        : (widget.cycleRunning ? "Live Block Sync" : "Tap Hex to Launch");

    return RepaintBoundary(
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          gradient: PaletteTokens.heroGradient,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: PaletteTokens.heroBorder, width: 1.2),
          boxShadow: const [
            BoxShadow(
              color: PaletteTokens.shadowViolet,
              blurRadius: 24,
              offset: Offset(0, 10),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Top Status Bar
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: statusTone.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: statusTone.withValues(alpha: 0.55)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: statusTone,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            statusText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: statusTone,
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.7,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                ValueListenableBuilder<bool>(
                  valueListenable: AdsCoordinator.showUsdEstimatesNotifier,
                  builder: (_, showUsd, _) {
                    if (!showUsd) return const SizedBox.shrink();
                    return Container(
                      key: const Key('reactor_est_cycle_usd_pill'),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        "~\$${widget.estCycleUsd.toStringAsFixed(2)} USDT / 12h",
                        style: const TextStyle(
                          color: PaletteTokens.inkOnDark,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),

            const SizedBox(height: 18),

            // Middle Row: Left Hashpower Telemetry + Right Interactive Hexagonal Core
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        "${widget.assetName.toUpperCase()} HASH POWER",
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: PaletteTokens.inkOnDarkMuted,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.0,
                        ),
                      ),
                      const SizedBox(height: 4),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            Text(
                              widget.hashSpeed.toStringAsFixed(0),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 38,
                                fontWeight: FontWeight.w900,
                                height: 1.05,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              "TH/s",
                              style: TextStyle(
                                color: statusTone,
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                      if (widget.cycleRunning)
                        AnimatedBuilder(
                          animation: _pulseLoop,
                          builder: (_, _) {
                            final idx = ((_pulseLoop.value * _liveHashes.length).floor()) %
                                _liveHashes.length;
                            return Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.08),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.memory_rounded,
                                      size: 13, color: PaletteTokens.jadeBright),
                                  const SizedBox(width: 5),
                                  Flexible(
                                    child: Text(
                                      _liveHashes[idx],
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: PaletteTokens.jadeBright,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        )
                      else
                        Text(
                          ctaHint,
                          style: TextStyle(
                            color: statusTone,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                    ],
                  ),
                ),

                const SizedBox(width: 12),

                // Interactive Hexagonal Power Core
                GestureDetector(
                  onTap: widget.onCoreTap,
                  child: SizedBox(
                    width: 104,
                    height: 104,
                    child: AnimatedBuilder(
                      animation: _pulseLoop,
                      builder: (_, _) {
                        return CustomPaint(
                          painter: _HexCorePainter(
                            phase: _pulseLoop.value,
                            active: widget.cycleRunning,
                            accent: statusTone,
                          ),
                          child: Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  widget.assetLocked
                                      ? Icons.lock_rounded
                                      : (widget.cycleRunning
                                          ? Icons.bolt_rounded
                                          : Icons.power_settings_new_rounded),
                                  color: Colors.white,
                                  size: 28,
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  widget.assetLocked
                                      ? "UNLOCK"
                                      : (widget.cycleRunning ? "LIVE" : "START"),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: 0.8,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ],
            ),

            const SizedBox(height: 18),

            // Segmented 12-Hour Cycle Progress Strip
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: Text(
                    widget.cycleRunning
                        ? (widget.autoMineActive
                            ? "Auto-restarts next 12h cycle"
                            : "Cycle Time Remaining")
                        : "12h Cloud Cycle Ready",
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: PaletteTokens.inkOnDarkMuted,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (widget.autoMineActive && !widget.assetLocked) ...[
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: const Color(0xFF10B981).withValues(alpha: 0.22),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: const Color(0xFF34D399).withValues(alpha: 0.7),
                          ),
                        ),
                        child: const Text(
                          "∞ AUTO",
                          style: TextStyle(
                            color: Color(0xFF6EE7B7),
                            fontSize: 8.5,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0.4,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                    ],
                    Text(
                      widget.countdownLabel,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.6,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(
                height: 8,
                child: Stack(
                  children: [
                    Container(color: Colors.white.withValues(alpha: 0.12)),
                    FractionallySizedBox(
                      widthFactor: widget.cycleRunning
                          ? widget.progressFraction.clamp(0.06, 1.0)
                          : 0.0,
                      child: Container(
                        decoration: BoxDecoration(
                          gradient: widget.boostRunning
                              ? PaletteTokens.solarGradient
                              : PaletteTokens.jadeGradient,
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                    ),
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

class _HexCorePainter extends CustomPainter {
  final double phase;
  final bool active;
  final Color accent;

  _HexCorePainter({
    required this.phase,
    required this.active,
    required this.accent,
  });

  Path _hexPath(Offset center, double radius, double rotation) {
    final path = Path();
    for (int i = 0; i < 6; i++) {
      final angle = rotation + (math.pi / 3) * i - math.pi / 2;
      final x = center.dx + radius * math.cos(angle);
      final y = center.dy + radius * math.sin(angle);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    path.close();
    return path;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final outerR = size.width * 0.47;
    final innerR = size.width * 0.36;

    // Outer subtle rotating hex aura when active
    final outerRotation = active ? phase * 2 * math.pi : 0.0;
    final auraPaint = Paint()
      ..color = accent.withValues(alpha: active ? 0.55 : 0.25)
      ..style = PaintingStyle.stroke
      ..strokeWidth = active ? 2.2 : 1.4;
    canvas.drawPath(_hexPath(center, outerR, outerRotation), auraPaint);

    // Expanding hex pulse wave when active
    if (active) {
      final wavePaint = Paint()
        ..color = accent.withValues(alpha: (1.0 - phase) * 0.4)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6;
      canvas.drawPath(
        _hexPath(center, innerR + (phase * (outerR - innerR + 6)), -outerRotation * 0.5),
        wavePaint,
      );
    }

    // Core filled solid hexagon
    final fillPaint = Paint()
      ..shader = LinearGradient(
        colors: active
            ? [const Color(0xFF059669), const Color(0xFF10B981)]
            : [const Color(0xFF6C3BFF), const Color(0xFFFF6B2C)],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ).createShader(Rect.fromCircle(center: center, radius: innerR));
    canvas.drawPath(_hexPath(center, innerR, 0.0), fillPaint);
  }

  @override
  bool shouldRepaint(covariant _HexCorePainter oldDelegate) =>
      oldDelegate.phase != phase ||
      oldDelegate.active != active ||
      oldDelegate.accent != accent;
}
