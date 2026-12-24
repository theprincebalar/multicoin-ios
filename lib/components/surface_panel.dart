import 'package:flutter/material.dart';
import '../config/palette_tokens.dart';

class SurfacePanel extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final double radius;
  final Color? fillColor;
  final Color? strokeColor;
  final Gradient? fillGradient;
  final VoidCallback? onTap;

  const SurfacePanel({
    super.key,
    required this.child,
    this.padding,
    this.margin,
    this.radius = 20.0,
    this.fillColor,
    this.strokeColor,
    this.fillGradient,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final panel = Container(
      margin: margin,
      padding: padding ?? const EdgeInsets.all(16.0),
      decoration: BoxDecoration(
        color: fillGradient == null ? (fillColor ?? PaletteTokens.card) : null,
        gradient: fillGradient,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(
          color: strokeColor ?? PaletteTokens.outline,
          width: 1.0,
        ),
        boxShadow: const [
          BoxShadow(
            color: PaletteTokens.shadowSoft,
            blurRadius: 16,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: child,
    );

    if (onTap != null) {
      return Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(radius),
          child: panel,
        ),
      );
    }
    return panel;
  }
}
