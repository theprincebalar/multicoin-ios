import 'package:flutter/material.dart';
import '../config/palette_tokens.dart';

class GradientCtaButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final bool busy;
  final IconData? leadingIcon;
  final Gradient? fillGradient;
  final double height;
  final double? width;
  final bool outlined;

  const GradientCtaButton({
    super.key,
    required this.label,
    this.onPressed,
    this.busy = false,
    this.leadingIcon,
    this.fillGradient,
    this.height = 50.0,
    this.width,
    this.outlined = false,
  });

  @override
  Widget build(BuildContext context) {
    final effectiveGradient = fillGradient ?? PaletteTokens.brandGradient;
    final Color glowTint = effectiveGradient == PaletteTokens.solarGradient
        ? PaletteTokens.shadowOrange
        : PaletteTokens.shadowViolet;

    return Container(
      height: height,
      width: width ?? double.infinity,
      decoration: BoxDecoration(
        gradient: outlined ? null : effectiveGradient,
        color: outlined ? PaletteTokens.card : null,
        borderRadius: BorderRadius.circular(14.0),
        border: outlined
            ? Border.all(color: PaletteTokens.outlineStrong, width: 1.2)
            : null,
        boxShadow: outlined
            ? null
            : [
                BoxShadow(
                  color: glowTint,
                  blurRadius: 14,
                  offset: const Offset(0, 5),
                ),
              ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: busy ? null : onPressed,
          borderRadius: BorderRadius.circular(14.0),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14.0),
            child: Center(
              child: busy
                  ? SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.4,
                        valueColor: AlwaysStoppedAnimation<Color>(
                          outlined ? PaletteTokens.brandViolet : Colors.white,
                        ),
                      ),
                    )
                  : FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (leadingIcon != null) ...[
                            Icon(
                              leadingIcon,
                              color: outlined ? PaletteTokens.inkPrimary : Colors.white,
                              size: 18,
                            ),
                            const SizedBox(width: 7),
                          ],
                          Text(
                            label,
                            maxLines: 1,
                            style: TextStyle(
                              color: outlined ? PaletteTokens.inkPrimary : Colors.white,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.3,
                            ),
                          ),
                        ],
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
