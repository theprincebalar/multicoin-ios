import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// MultiCoin Design System — Porcelain Daylight with Royal Violet, Solar Tangerine & Mint Jade.
class PaletteTokens {
  PaletteTokens._();

  // Light Fintech Canvas & Elevated Surfaces
  static const Color canvas = Color(0xFFF3F4F8);
  static const Color card = Color(0xFFFFFFFF);
  static const Color surfaceTint = Color(0xFFEBEEF6);
  static const Color violetTint = Color(0xFFF2EEFF);
  static const Color orangeTint = Color(0xFFFFF2EB);
  static const Color jadeTint = Color(0xFFECFDF5);
  static const Color roseTint = Color(0xFFFFF1F2);

  // Contrast Hero Surfaces (Deep Plum-Indigo for flagship console / VIP cards)
  static const Color heroDark = Color(0xFF181326);
  static const Color heroDarkElevated = Color(0xFF251D3C);
  static const Color heroBorder = Color(0x33A78BFA);

  // Core Brand Accents
  static const Color brandViolet = Color(0xFF6C3BFF);
  static const Color brandIndigo = Color(0xFF4F46E5);
  static const Color brandVioletSoft = Color(0xFF8B5CF6);
  static const Color solarOrange = Color(0xFFFF6B2C);
  static const Color solarAmber = Color(0xFFF59E0B);
  static const Color mintJade = Color(0xFF059669);
  static const Color jadeBright = Color(0xFF10B981);
  static const Color crimson = Color(0xFFE11D48);

  // Hairlines & Ambient Shadows
  static const Color outline = Color(0xFFE2E5F0);
  static const Color outlineStrong = Color(0xFFCBD2E6);
  static const Color shadowSoft = Color(0x0F181326);
  static const Color shadowViolet = Color(0x336C3BFF);
  static const Color shadowOrange = Color(0x33FF6B2C);

  // Typography Ink Hierarchy
  static const Color inkPrimary = Color(0xFF111322);
  static const Color inkSecondary = Color(0xFF525870);
  static const Color inkMuted = Color(0xFF646B82);
  static const Color inkOnDark = Color(0xFFFFFFFF);
  static const Color inkOnDarkMuted = Color(0xFFC4BFE0);

  // Signature Gradients
  static const LinearGradient brandGradient = LinearGradient(
    colors: [Color(0xFF6C3BFF), Color(0xFF4F46E5)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient solarGradient = LinearGradient(
    colors: [Color(0xFFFF6B2C), Color(0xFFF59E0B)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient jadeGradient = LinearGradient(
    colors: [Color(0xFF059669), Color(0xFF10B981)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient heroGradient = LinearGradient(
    colors: [Color(0xFF181326), Color(0xFF2E2054), Color(0xFF432889)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient neutralGradient = LinearGradient(
    colors: [Color(0xFF272B40), Color(0xFF181326)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static ThemeData buildTheme() {
    return ThemeData(
      brightness: Brightness.light,
      scaffoldBackgroundColor: canvas,
      primaryColor: brandViolet,
      fontFamily: 'Poppins',
      colorScheme: const ColorScheme.light(
        primary: brandViolet,
        secondary: solarOrange,
        tertiary: mintJade,
        surface: card,
        error: crimson,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: card,
        foregroundColor: inkPrimary,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        systemOverlayStyle: SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: Brightness.dark,
          statusBarBrightness: Brightness.light,
        ),
      ),
      dividerColor: outline,
      useMaterial3: true,
    );
  }
}
