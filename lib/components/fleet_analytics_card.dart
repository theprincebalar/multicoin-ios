import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../config/palette_tokens.dart';
import '../data/local/session_store.dart';
import '../data/remote/market_intel_service.dart';
import 'surface_panel.dart';

class FleetAnalyticsCard extends StatelessWidget {
  final String activeTicker;
  final double effectiveSpeed;
  final bool cycleRunning;
  final bool boostRunning;
  final int onlineUnits;
  final List<dynamic> assetList;
  final VoidCallback? onOpenCloudNodes;

  const FleetAnalyticsCard({
    super.key,
    required this.activeTicker,
    required this.effectiveSpeed,
    required this.cycleRunning,
    required this.boostRunning,
    required this.onlineUnits,
    required this.assetList,
    this.onOpenCloudNodes,
  });

  List<double> _build7DaySeries() {
    final base = math.max(effectiveSpeed, 36.0);
    // Deterministic 7-day telemetry trajectory reflecting current fleet speed & boost
    final multipliers = cycleRunning
        ? [0.68, 0.74, 0.71, 0.82, 0.88, 0.94, 1.0]
        : [0.62, 0.68, 0.72, 0.70, 0.78, 0.84, 0.80];
    return multipliers.map((m) => base * m).toList();
  }

  double _estimatedEfficiencyJPerTh() {
    if (onlineUnits >= 4) return 15.8;
    if (onlineUnits >= 2) return 18.4;
    if (onlineUnits == 1) return 21.5;
    return 24.0;
  }

  @override
  Widget build(BuildContext context) {
    final series = _build7DaySeries();
    final efficiency = _estimatedEfficiencyJPerTh();
    final uptimePct = cycleRunning ? (boostRunning ? 99.9 : 99.6) : 98.2;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. 7-Day Cloud Fleet Telemetry & Efficiency Card
        SurfacePanel(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: PaletteTokens.violetTint,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.analytics_rounded,
                      color: PaletteTokens.brandViolet,
                      size: 19,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ValueListenableBuilder<String>(
                      valueListenable: SessionStore.selectedCloudNodeNotifier,
                      builder: (_, nodeId, _) {
                        final node = CloudNodeDirectory.byId(nodeId);
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Fleet Telemetry (7D)',
                              style: TextStyle(
                                color: PaletteTokens.inkPrimary,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              '${node.name} • 0% device CPU',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: PaletteTokens.inkMuted,
                                fontSize: 10.5,
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                  if (onOpenCloudNodes != null)
                    GestureDetector(
                      onTap: onOpenCloudNodes,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                        decoration: BoxDecoration(
                          color: PaletteTokens.orangeTint,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'Cloud Nodes',
                              style: TextStyle(
                                color: PaletteTokens.solarOrange,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            SizedBox(width: 3),
                            Icon(
                              Icons.arrow_forward_rounded,
                              color: PaletteTokens.solarOrange,
                              size: 12,
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 14),

              // 7-Day Area Chart
              SizedBox(
                height: 76,
                width: double.infinity,
                child: CustomPaint(
                  painter: _FleetAreaChartPainter(
                    points: series,
                    lineColor: boostRunning ? PaletteTokens.solarOrange : PaletteTokens.brandViolet,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              const Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('D-6', style: TextStyle(color: PaletteTokens.inkMuted, fontSize: 9.5)),
                  Text('D-5', style: TextStyle(color: PaletteTokens.inkMuted, fontSize: 9.5)),
                  Text('D-4', style: TextStyle(color: PaletteTokens.inkMuted, fontSize: 9.5)),
                  Text('D-3', style: TextStyle(color: PaletteTokens.inkMuted, fontSize: 9.5)),
                  Text('D-2', style: TextStyle(color: PaletteTokens.inkMuted, fontSize: 9.5)),
                  Text('D-1', style: TextStyle(color: PaletteTokens.inkMuted, fontSize: 9.5)),
                  Text(
                    'Today',
                    style: TextStyle(
                      color: PaletteTokens.brandViolet,
                      fontSize: 9.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // 3 Hardware Telemetry Pills
              Row(
                children: [
                  _metricChip('Efficiency', '${efficiency.toStringAsFixed(1)} J/TH', PaletteTokens.brandViolet),
                  const SizedBox(width: 8),
                  _metricChip('Rack Temp', '38°C Cool', PaletteTokens.mintJade),
                  const SizedBox(width: 8),
                  _metricChip('Uptime', '${uptimePct.toStringAsFixed(1)}%', PaletteTokens.solarOrange),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // 2. Operational Milestones / Achievements Strip
        ValueListenableBuilder<Set<String>>(
          valueListenable: SessionStore.achievementsNotifier,
          builder: (context, unlocked, _) {
            const milestones = [
              ('first_ignition', 'First Ignition', Icons.local_fire_department_rounded, PaletteTokens.solarOrange),
              ('turbo_overclocker', '2x Overclocker', Icons.flash_on_rounded, PaletteTokens.brandViolet),
              ('node_navigator', 'Node Navigator', Icons.public_rounded, PaletteTokens.mintJade),
              ('multi_asset_operator', 'Multi-Asset', Icons.hub_rounded, PaletteTokens.brandIndigo),
              ('cloud_fleet_builder', 'Fleet Builder', Icons.memory_rounded, PaletteTokens.solarAmber),
            ];
            final unlockedCount = milestones.where((m) => unlocked.contains(m.$1)).length;

            return SurfacePanel(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'OPERATOR MILESTONES',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: PaletteTokens.inkMuted,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.7,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '$unlockedCount / ${milestones.length} Unlocked',
                        style: const TextStyle(
                          color: PaletteTokens.brandViolet,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 68,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: milestones.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 8),
                      itemBuilder: (_, idx) {
                        final m = milestones[idx];
                        final earned = unlocked.contains(m.$1);
                        return Container(
                          width: 96,
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                          decoration: BoxDecoration(
                            color: earned
                                ? m.$4.withValues(alpha: 0.12)
                                : PaletteTokens.surfaceTint,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: earned
                                  ? m.$4.withValues(alpha: 0.45)
                                  : PaletteTokens.outline,
                            ),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                m.$3,
                                size: 20,
                                color: earned ? m.$4 : PaletteTokens.inkMuted.withValues(alpha: 0.5),
                              ),
                              const SizedBox(height: 5),
                              Text(
                                m.$2,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: earned ? PaletteTokens.inkPrimary : PaletteTokens.inkMuted,
                                  fontSize: 10,
                                  fontWeight: earned ? FontWeight.w800 : FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _metricChip(String label, String value, Color accent) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
        decoration: BoxDecoration(
          color: accent.withValues(alpha: 0.09),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: accent.withValues(alpha: 0.2)),
        ),
        child: Column(
          children: [
            Text(
              label,
              style: const TextStyle(
                color: PaletteTokens.inkMuted,
                fontSize: 9.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: accent,
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FleetAreaChartPainter extends CustomPainter {
  final List<double> points;
  final Color lineColor;

  const _FleetAreaChartPainter({required this.points, required this.lineColor});

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 2) return;
    double minV = points.reduce(math.min) * 0.85;
    double maxV = points.reduce(math.max) * 1.05;
    final span = math.max(maxV - minV, 1.0);
    final dx = size.width / (points.length - 1);

    final gridPaint = Paint()
      ..color = PaletteTokens.outline.withValues(alpha: 0.7)
      ..strokeWidth = 1;
    for (int g = 1; g <= 2; g++) {
      final y = size.height * (g / 3);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    final coords = <Offset>[];
    for (int i = 0; i < points.length; i++) {
      final x = i * dx;
      final norm = (points[i] - minV) / span;
      final y = size.height - (norm * (size.height - 10) + 5);
      coords.add(Offset(x, y));
    }

    final curve = Path()..moveTo(coords.first.dx, coords.first.dy);
    for (int i = 0; i < coords.length - 1; i++) {
      final midX = (coords[i].dx + coords[i + 1].dx) / 2;
      curve.cubicTo(
        midX,
        coords[i].dy,
        midX,
        coords[i + 1].dy,
        coords[i + 1].dx,
        coords[i + 1].dy,
      );
    }

    final fill = Path.from(curve)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();

    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          colors: [lineColor.withValues(alpha: 0.25), lineColor.withValues(alpha: 0.0)],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ).createShader(Rect.fromLTWH(0, 0, size.width, size.height)),
    );

    canvas.drawPath(
      curve,
      Paint()
        ..color = lineColor
        ..strokeWidth = 2.6
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round,
    );

    final dotPaint = Paint()..color = lineColor;
    final ringPaint = Paint()..color = Colors.white;
    canvas.drawCircle(coords.last, 5.2, ringPaint);
    canvas.drawCircle(coords.last, 3.6, dotPaint);
  }

  @override
  bool shouldRepaint(covariant _FleetAreaChartPainter oldDelegate) =>
      oldDelegate.points != points || oldDelegate.lineColor != lineColor;
}
