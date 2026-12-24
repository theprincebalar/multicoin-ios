import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import '../config/palette_tokens.dart';
import '../data/remote/market_intel_service.dart';

/// Interactive 3D orthographic rotating Earth globe highlighting MultiCoin's
/// clean-energy global cloud data centers with real (lat, lon) spherical
/// projection, continent silhouettes, elevated great-circle fiber arcs,
/// finger-drag spin, and smooth auto-focus whenever a region is selected.
class RotatingCloudGlobe extends StatefulWidget {
  final List<CloudNodeCluster> clusters;
  final String activeNodeId;
  final ValueChanged<CloudNodeCluster>? onNodeSelected;
  final double height;

  /// Allows deterministic widget tests without infinite frame ticks.
  @visibleForTesting
  static bool disableContinuousSpinForTest = false;

  const RotatingCloudGlobe({
    super.key,
    required this.clusters,
    required this.activeNodeId,
    this.onNodeSelected,
    this.height = 204,
  });

  @override
  State<RotatingCloudGlobe> createState() => _RotatingCloudGlobeState();
}

class _RotatingCloudGlobeState extends State<RotatingCloudGlobe>
    with SingleTickerProviderStateMixin {
  Ticker? _ticker;
  Duration _lastTick = Duration.zero;

  double _viewLonDeg = -21.94;
  double _viewLatDeg = 32.0;
  double? _targetLonDeg;
  double? _targetLatDeg;
  double _pauseAutoSpinSec = 0.0;
  double _pulsePhase = 0.0;
  bool _dragging = false;

  @override
  void initState() {
    super.initState();
    final active = CloudNodeDirectory.byId(widget.activeNodeId);
    _viewLonDeg = active.lonDeg;
    _viewLatDeg = (active.latDeg * 0.55).clamp(-30.0, 38.0);
    _pauseAutoSpinSec = 2.2;

    if (!RotatingCloudGlobe.disableContinuousSpinForTest) {
      _ticker = createTicker(_onTick)..start();
    }
  }

  @override
  void didUpdateWidget(covariant RotatingCloudGlobe oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.activeNodeId != widget.activeNodeId) {
      _focusOnNode(CloudNodeDirectory.byId(widget.activeNodeId));
    }
  }

  void _focusOnNode(CloudNodeCluster cluster) {
    _targetLonDeg = cluster.lonDeg;
    _targetLatDeg = (cluster.latDeg * 0.55).clamp(-30.0, 38.0);
    _pauseAutoSpinSec = 3.2;
    if (RotatingCloudGlobe.disableContinuousSpinForTest && mounted) {
      setState(() {
        _viewLonDeg = _targetLonDeg!;
        _viewLatDeg = _targetLatDeg!;
        _targetLonDeg = null;
        _targetLatDeg = null;
      });
    }
  }

  double _shortestAngleDelta(double fromDeg, double toDeg) {
    var diff = (toDeg - fromDeg) % 360.0;
    if (diff > 180.0) diff -= 360.0;
    if (diff < -180.0) diff += 360.0;
    return diff;
  }

  void _onTick(Duration elapsed) {
    final dt = _lastTick == Duration.zero
        ? 0.016
        : ((elapsed - _lastTick).inMicroseconds / 1000000.0).clamp(0.001, 0.05);
    _lastTick = elapsed;

    _pulsePhase = (_pulsePhase + dt * 0.85) % 1.0;

    if (!_dragging) {
      if (_targetLonDeg != null && _targetLatDeg != null) {
        final dLon = _shortestAngleDelta(_viewLonDeg, _targetLonDeg!);
        final dLat = _targetLatDeg! - _viewLatDeg;
        final factor = 1.0 - math.exp(-dt * 5.2);
        _viewLonDeg = _normalizeLon(_viewLonDeg + dLon * factor);
        _viewLatDeg += dLat * factor;
        if (dLon.abs() < 0.25 && dLat.abs() < 0.25) {
          _viewLonDeg = _targetLonDeg!;
          _viewLatDeg = _targetLatDeg!;
          _targetLonDeg = null;
          _targetLatDeg = null;
        }
      } else if (_pauseAutoSpinSec > 0) {
        _pauseAutoSpinSec = math.max(0.0, _pauseAutoSpinSec - dt);
      } else {
        // Gentle planetary rotation (~10.5 deg/sec -> full rotation in ~34s)
        _viewLonDeg = _normalizeLon(_viewLonDeg + dt * 10.5);
        // Drift pitch gently toward a flattering ~22° northern tilt
        _viewLatDeg += (22.0 - _viewLatDeg) * (1.0 - math.exp(-dt * 0.6));
      }
    }

    if (mounted) setState(() {});
  }

  double _normalizeLon(double deg) {
    var d = deg % 360.0;
    if (d > 180.0) d -= 360.0;
    if (d < -180.0) d += 360.0;
    return d;
  }

  @override
  void dispose() {
    _ticker?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final activeCluster = CloudNodeDirectory.byId(widget.activeNodeId);

    return GestureDetector(
      key: const Key('rotating_cloud_globe'),
      onPanStart: (_) {
        _dragging = true;
        _targetLonDeg = null;
        _targetLatDeg = null;
      },
      onPanUpdate: (details) {
        setState(() {
          _viewLonDeg = _normalizeLon(_viewLonDeg - details.delta.dx * 0.55);
          _viewLatDeg = (_viewLatDeg + details.delta.dy * 0.35).clamp(-55.0, 55.0);
        });
      },
      onPanEnd: (_) {
        _dragging = false;
        _pauseAutoSpinSec = 2.0;
      },
      onTapUp: (details) {
        if (widget.onNodeSelected == null) return;
        final box = context.findRenderObject() as RenderBox?;
        if (box == null) return;
        final size = box.size;
        final cx = size.width / 2;
        final cy = size.height / 2;
        final radius = math.min(size.width, size.height) * 0.42;

        CloudNodeCluster? closest;
        double closestDist = 28.0;
        for (final c in widget.clusters) {
          final proj = _projectPoint(c.latDeg, c.lonDeg, _viewLatDeg, _viewLonDeg);
          if (proj.z <= 0.05) continue;
          final sx = cx + proj.x * radius;
          final sy = cy - proj.y * radius;
          final dist = (Offset(sx, sy) - details.localPosition).distance;
          if (dist < closestDist) {
            closestDist = dist;
            closest = c;
          }
        }
        if (closest != null) {
          HapticFeedback.selectionClick();
          widget.onNodeSelected!(closest);
        }
      },
      child: Container(
        height: widget.height,
        width: double.infinity,
        decoration: BoxDecoration(
          color: const Color(0xFF0E0A1D).withValues(alpha: 0.72),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: Colors.white.withValues(alpha: 0.11)),
        ),
        child: Stack(
          children: [
            Positioned.fill(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: CustomPaint(
                  painter: _RotatingGlobePainter(
                    clusters: widget.clusters,
                    activeCluster: activeCluster,
                    viewLonDeg: _viewLonDeg,
                    viewLatDeg: _viewLatDeg,
                    pulsePhase: _pulsePhase,
                  ),
                ),
              ),
            ),
            Positioned(
              left: 10,
              bottom: 8,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.42),
                  borderRadius: BorderRadius.circular(7),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.touch_app_rounded, size: 11, color: Colors.white60),
                    SizedBox(width: 4),
                    Text(
                      'Drag to spin • Tap node',
                      style: TextStyle(
                        color: Colors.white60,
                        fontSize: 9,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Positioned(
              right: 10,
              bottom: 8,
              child: GestureDetector(
                onTap: () {
                  HapticFeedback.selectionClick();
                  _focusOnNode(activeCluster);
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: PaletteTokens.jadeBright.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(7),
                    border: Border.all(
                      color: PaletteTokens.jadeBright.withValues(alpha: 0.4),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.my_location_rounded,
                          size: 11, color: PaletteTokens.jadeBright),
                      const SizedBox(width: 4),
                      Text(
                        activeCluster.zoneCode,
                        style: const TextStyle(
                          color: PaletteTokens.jadeBright,
                          fontSize: 9,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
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

class _ProjectedPoint {
  final double x;
  final double y;
  final double z;
  const _ProjectedPoint(this.x, this.y, this.z);
}

_ProjectedPoint _projectPoint(
  double latDeg,
  double lonDeg,
  double viewLatDeg,
  double viewLonDeg,
) {
  const degToRad = math.pi / 180.0;
  final lat = latDeg * degToRad;
  final dLon = (lonDeg - viewLonDeg) * degToRad;
  final vLat = viewLatDeg * degToRad;

  final cosLat = math.cos(lat);
  final x0 = cosLat * math.sin(dLon);
  final y0 = math.sin(lat);
  final z0 = cosLat * math.cos(dLon);

  final cosV = math.cos(vLat);
  final sinV = math.sin(vLat);
  final y = y0 * cosV - z0 * sinV;
  final z = y0 * sinV + z0 * cosV;
  return _ProjectedPoint(x0, y, z);
}

class _RotatingGlobePainter extends CustomPainter {
  final List<CloudNodeCluster> clusters;
  final CloudNodeCluster activeCluster;
  final double viewLonDeg;
  final double viewLatDeg;
  final double pulsePhase;

  const _RotatingGlobePainter({
    required this.clusters,
    required this.activeCluster,
    required this.viewLonDeg,
    required this.viewLatDeg,
    required this.pulsePhase,
  });

  // Simplified real-world continent polylines in (latDeg, lonDeg)
  static const List<List<List<double>>> _continents = [
    // North America
    [
      [70, -162], [71, -135], [64, -95], [58, -64], [47, -53], [41, -70],
      [30, -81], [25, -81], [29, -95], [20, -97], [15, -87], [9, -80],
      [15, -93], [22, -106], [32, -117], [48, -125], [60, -148], [70, -162],
    ],
    // Greenland
    [
      [81, -48], [79, -20], [68, -28], [60, -44], [69, -54], [78, -66], [81, -48],
    ],
    // South America
    [
      [11, -74], [10, -61], [1, -50], [-6, -35], [-22, -41], [-35, -54],
      [-54, -68], [-48, -75], [-18, -71], [-5, -81], [5, -77], [11, -74],
    ],
    // Europe
    [
      [36, -9], [43, -9], [48, -4], [52, 4], [56, 8], [60, 5], [70, 20],
      [69, 40], [58, 42], [47, 38], [41, 29], [37, 23], [44, 14], [41, 16],
      [44, 8], [40, 0], [36, -9],
    ],
    // UK + Ireland
    [
      [58, -5], [57, -2], [51, 1], [50, -5], [54, -6], [58, -5],
    ],
    // Iceland
    [
      [66, -24], [66, -14], [63.5, -14], [63.5, -23], [66, -24],
    ],
    // Africa
    [
      [36, -6], [37, 10], [31, 32], [12, 44], [11, 51], [-1, 41], [-18, 36],
      [-34, 26], [-34, 18], [-17, 12], [-5, 12], [5, 8], [5, -8], [15, -17],
      [27, -13], [36, -6],
    ],
    // Asia
    [
      [42, 28], [47, 39], [66, 44], [72, 85], [72, 138], [66, 172], [55, 160],
      [44, 140], [35, 129], [31, 122], [22, 114], [10, 106], [1, 104],
      [14, 98], [22, 89], [8, 77], [22, 69], [25, 62], [30, 48], [13, 45],
      [28, 35], [37, 36], [42, 28],
    ],
    // Japan
    [
      [44, 145], [38, 141], [33, 136], [31, 130], [36, 136], [42, 140], [44, 145],
    ],
    // Indonesia / Maritime SE Asia
    [
      [5, 96], [-6, 106], [-8, 118], [-2, 116], [5, 100], [5, 96],
    ],
    // Australia
    [
      [-12, 131], [-12, 142], [-25, 153], [-38, 148], [-35, 136], [-34, 115],
      [-22, 114], [-15, 125], [-12, 131],
    ],
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    final center = Offset(cx, cy);
    final radius = math.min(size.width, size.height) * 0.42;

    // 1. Subtle deep-space background stars
    final starPaint = Paint()..color = Colors.white.withValues(alpha: 0.25);
    const stars = [
      [0.08, 0.18], [0.16, 0.72], [0.22, 0.28], [0.85, 0.20],
      [0.91, 0.62], [0.78, 0.80], [0.12, 0.50], [0.88, 0.36],
      [0.30, 0.14], [0.70, 0.16],
    ];
    for (final s in stars) {
      canvas.drawCircle(Offset(size.width * s[0], size.height * s[1]), 1.1, starPaint);
    }

    // 2. Outer atmospheric halo behind globe
    final haloPaint = Paint()
      ..shader = RadialGradient(
        colors: [
          PaletteTokens.brandViolet.withValues(alpha: 0.38),
          const Color(0xFF06B6D4).withValues(alpha: 0.16),
          Colors.transparent,
        ],
        stops: const [0.68, 0.86, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: radius * 1.28));
    canvas.drawCircle(center, radius * 1.28, haloPaint);

    // 3. Lit 3D Planet Ocean Base
    final sphereRect = Rect.fromCircle(center: center, radius: radius);
    final oceanPaint = Paint()
      ..shader = const RadialGradient(
        center: Alignment(-0.38, -0.42),
        radius: 1.05,
        colors: [
          Color(0xFF33266B),
          Color(0xFF1A133B),
          Color(0xFF0C0820),
        ],
        stops: [0.0, 0.58, 1.0],
      ).createShader(sphereRect);
    canvas.drawCircle(center, radius, oceanPaint);

    // Clip inner latitude/longitude grid and continents cleanly to the sphere disc
    canvas.save();
    canvas.clipPath(Path()..addOval(sphereRect));

    // 4. Graticule wireframe (latitude parallels & longitude meridians)
    final gridPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.085)
      ..strokeWidth = 0.8
      ..style = PaintingStyle.stroke;

    for (int lat = -60; lat <= 60; lat += 30) {
      final path = Path();
      bool penDown = false;
      for (int lon = -180; lon <= 180; lon += 6) {
        final p = _projectPoint(lat.toDouble(), lon.toDouble(), viewLatDeg, viewLonDeg);
        if (p.z > 0) {
          final pt = Offset(cx + p.x * radius, cy - p.y * radius);
          if (!penDown) {
            path.moveTo(pt.dx, pt.dy);
            penDown = true;
          } else {
            path.lineTo(pt.dx, pt.dy);
          }
        } else {
          penDown = false;
        }
      }
      canvas.drawPath(path, gridPaint);
    }

    for (int lon = -180; lon < 180; lon += 30) {
      final path = Path();
      bool penDown = false;
      for (int lat = -84; lat <= 84; lat += 6) {
        final p = _projectPoint(lat.toDouble(), lon.toDouble(), viewLatDeg, viewLonDeg);
        if (p.z > 0) {
          final pt = Offset(cx + p.x * radius, cy - p.y * radius);
          if (!penDown) {
            path.moveTo(pt.dx, pt.dy);
            penDown = true;
          } else {
            path.lineTo(pt.dx, pt.dy);
          }
        } else {
          penDown = false;
        }
      }
      canvas.drawPath(path, gridPaint);
    }

    // 5. Continents projected onto front hemisphere
    final landFill = Paint()
      ..color = const Color(0xFF7C5CFF).withValues(alpha: 0.34)
      ..style = PaintingStyle.fill;
    final landStroke = Paint()
      ..color = const Color(0xFFA78BFA).withValues(alpha: 0.58)
      ..strokeWidth = 1.15
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round;

    for (final poly in _continents) {
      final fillPath = Path();
      final strokePath = Path();
      int frontCount = 0;
      bool penDown = false;
      bool firstFill = true;

      for (final coord in poly) {
        final p = _projectPoint(coord[0], coord[1], viewLatDeg, viewLonDeg);
        if (p.z > -0.05) {
          // Gently clamp limb points onto sphere horizon so fills never tear
          final mag = math.sqrt(p.x * p.x + p.y * p.y);
          final clampScale = mag > 1.0 ? 1.0 / mag : 1.0;
          final pt = Offset(
            cx + p.x * clampScale * radius,
            cy - p.y * clampScale * radius,
          );
          if (firstFill) {
            fillPath.moveTo(pt.dx, pt.dy);
            firstFill = false;
          } else {
            fillPath.lineTo(pt.dx, pt.dy);
          }
        }
        if (p.z > 0.0) {
          frontCount++;
          final pt = Offset(cx + p.x * radius, cy - p.y * radius);
          if (!penDown) {
            strokePath.moveTo(pt.dx, pt.dy);
            penDown = true;
          } else {
            strokePath.lineTo(pt.dx, pt.dy);
          }
        } else {
          penDown = false;
        }
      }

      if (frontCount >= 3) {
        fillPath.close();
        canvas.drawPath(fillPath, landFill);
      }
      if (frontCount >= 2) {
        canvas.drawPath(strokePath, landStroke);
      }
    }

    // 6. Specular 3D glass highlight
    final specPaint = Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.52, -0.52),
        radius: 0.65,
        colors: [
          Colors.white.withValues(alpha: 0.14),
          Colors.transparent,
        ],
      ).createShader(sphereRect);
    canvas.drawCircle(center, radius, specPaint);
    canvas.restore();

    // 7. Crisp Atmospheric Fresnel Rim Ring
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = const SweepGradient(
          colors: [
            Color(0x6638BDF8),
            Color(0x998B5CF6),
            Color(0x5510B981),
            Color(0x6638BDF8),
          ],
        ).createShader(sphereRect)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );

    // 8. Elevated 3D Great-Circle Fiber Arcs from active cluster to sibling clusters
    final activeProj = _projectPoint(
      activeCluster.latDeg,
      activeCluster.lonDeg,
      viewLatDeg,
      viewLonDeg,
    );

    for (final c in clusters) {
      if (c.id == activeCluster.id) continue;
      _drawOrbitalArc(canvas, center, radius, activeCluster, c);
    }

    // 9. Draw inactive data center pins (back-side faint, front-side glowing amber)
    for (final c in clusters) {
      if (c.id == activeCluster.id) continue;
      final p = _projectPoint(c.latDeg, c.lonDeg, viewLatDeg, viewLonDeg);
      final pt = Offset(cx + p.x * radius, cy - p.y * radius);
      if (p.z > 0.02) {
        final alpha = (0.45 + p.z * 0.55).clamp(0.0, 1.0);
        canvas.drawCircle(
          pt,
          6.5,
          Paint()..color = PaletteTokens.solarOrange.withValues(alpha: 0.25 * alpha),
        );
        canvas.drawCircle(
          pt,
          3.2,
          Paint()..color = PaletteTokens.solarAmber.withValues(alpha: alpha),
        );
      } else {
        // Subtle translucent indicator when rotating across the far hemisphere
        canvas.drawCircle(
          pt,
          2.1,
          Paint()..color = PaletteTokens.brandVioletSoft.withValues(alpha: 0.22),
        );
      }
    }

    // 10. Draw active selected data center beacon with animated radar pulse + floating tag
    final activeScreen = Offset(cx + activeProj.x * radius, cy - activeProj.y * radius);
    if (activeProj.z > -0.05) {
      final pulseRadius = 7.0 + pulsePhase * 17.0;
      final pulseAlpha = (1.0 - pulsePhase).clamp(0.0, 1.0) * 0.65;
      canvas.drawCircle(
        activeScreen,
        pulseRadius,
        Paint()
          ..color = PaletteTokens.jadeBright.withValues(alpha: pulseAlpha)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0,
      );
      canvas.drawCircle(
        activeScreen,
        9.0,
        Paint()..color = PaletteTokens.jadeBright.withValues(alpha: 0.28),
      );
      canvas.drawCircle(activeScreen, 4.8, Paint()..color = PaletteTokens.jadeBright);
      canvas.drawCircle(activeScreen, 2.2, Paint()..color = Colors.white);

      if (activeProj.z > 0.15) {
        _drawFloatingLabel(canvas, size, activeScreen, activeCluster.name);
      }
    } else {
      // Behind globe indicator
      canvas.drawCircle(
        activeScreen,
        3.5,
        Paint()..color = PaletteTokens.jadeBright.withValues(alpha: 0.35),
      );
    }
  }

  void _drawOrbitalArc(
    Canvas canvas,
    Offset center,
    double radius,
    CloudNodeCluster from,
    CloudNodeCluster to,
  ) {
    const steps = 18;
    final path = Path();
    bool penDown = false;
    final fromP = _projectPoint(from.latDeg, from.lonDeg, viewLatDeg, viewLonDeg);
    final toP = _projectPoint(to.latDeg, to.lonDeg, viewLatDeg, viewLonDeg);

    for (int i = 0; i <= steps; i++) {
      final t = i / steps;
      // Spherical linear-style interpolation on unit sphere
      var ix = fromP.x * (1 - t) + toP.x * t;
      var iy = fromP.y * (1 - t) + toP.y * t;
      var iz = fromP.z * (1 - t) + toP.z * t;
      final len = math.sqrt(ix * ix + iy * iy + iz * iz);
      if (len < 1e-6) continue;
      ix /= len;
      iy /= len;
      iz /= len;

      // Elevate arc slightly off Earth's surface
      final altitude = 1.0 + 0.14 * math.sin(math.pi * t);
      if (iz > -0.08) {
        final sx = center.dx + ix * radius * altitude;
        final sy = center.dy - iy * radius * altitude;
        if (!penDown) {
          path.moveTo(sx, sy);
          penDown = true;
        } else {
          path.lineTo(sx, sy);
        }
      } else {
        penDown = false;
      }
    }

    canvas.drawPath(
      path,
      Paint()
        ..color = const Color(0xFF38BDF8).withValues(alpha: 0.42)
        ..strokeWidth = 1.25
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round,
    );
  }

  void _drawFloatingLabel(Canvas canvas, Size size, Offset anchor, String label) {
    final textPainter = TextPainter(
      text: TextSpan(
        text: label,
        style: const TextStyle(
          fontFamily: 'Poppins',
          color: Colors.white,
          fontSize: 9.5,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.2,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout(maxWidth: 148);

    final pillW = textPainter.width + 14;
    final pillH = textPainter.height + 7;
    double left = anchor.dx + 10;
    if (left + pillW > size.width - 8) {
      left = anchor.dx - pillW - 10;
    }
    left = left.clamp(8.0, size.width - pillW - 8.0);
    final top = (anchor.dy - pillH - 6).clamp(8.0, size.height - pillH - 28.0);

    final rect = RRect.fromRectAndRadius(
      Rect.fromLTWH(left, top, pillW, pillH),
      const Radius.circular(8),
    );
    canvas.drawRRect(
      rect,
      Paint()..color = const Color(0xFF151028).withValues(alpha: 0.88),
    );
    canvas.drawRRect(
      rect,
      Paint()
        ..color = PaletteTokens.jadeBright.withValues(alpha: 0.65)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );
    textPainter.paint(canvas, Offset(left + 7, top + 3.5));
  }

  @override
  bool shouldRepaint(covariant _RotatingGlobePainter oldDelegate) =>
      oldDelegate.viewLonDeg != viewLonDeg ||
      oldDelegate.viewLatDeg != viewLatDeg ||
      oldDelegate.pulsePhase != pulsePhase ||
      oldDelegate.activeCluster.id != activeCluster.id;
}
