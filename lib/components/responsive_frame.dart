import 'package:flutter/material.dart';

/// Shared adaptive width breakpoints and centered width-constrained container
/// for crisp iPad / tablet rendering without stretching cards edge-to-edge.
class ResponsiveLayout {
  ResponsiveLayout._();

  static const double tabletBreakpoint = 700.0;
  static const double railBreakpoint = 820.0;

  static bool isTabletWidth(double width) => width >= tabletBreakpoint;
  static bool useSideRail(double width) => width >= railBreakpoint;
}

class ResponsiveCenterBox extends StatelessWidget {
  final double maxWidth;
  final Widget child;

  const ResponsiveCenterBox({
    super.key,
    required this.maxWidth,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: child,
      ),
    );
  }
}
