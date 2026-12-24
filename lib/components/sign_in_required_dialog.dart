import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../config/palette_tokens.dart';
import 'gradient_cta_button.dart';

/// Prompts a Guest Explorer user with a clear, contextual dialog explaining why
/// sign-in is needed for the specific action they just attempted, instead of
/// abruptly redirecting them to the login screen.
Future<void> showSignInRequiredDialog(
  BuildContext context, {
  required String actionTitle,
  required String actionMessage,
  required VoidCallback? onSignIn,
  IconData icon = Icons.lock_person_rounded,
}) async {
  if (!context.mounted) return;
  HapticFeedback.lightImpact();

  final proceed = await showDialog<bool>(
    context: context,
    barrierDismissible: true,
    barrierColor: Colors.black.withValues(alpha: 0.52),
    builder: (ctx) => Dialog(
      key: const Key('sign_in_required_dialog'),
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Container(
          padding: const EdgeInsets.fromLTRB(22, 16, 22, 18),
        decoration: BoxDecoration(
          color: PaletteTokens.card,
          borderRadius: BorderRadius.circular(26),
          border: Border.all(color: PaletteTokens.outline),
          boxShadow: const [
            BoxShadow(
              color: PaletteTokens.shadowViolet,
              blurRadius: 28,
              offset: Offset(0, 12),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Material(
                  color: PaletteTokens.surfaceTint,
                  shape: const CircleBorder(),
                  child: InkWell(
                    key: const Key('signin_dialog_close_btn'),
                    customBorder: const CircleBorder(),
                    onTap: () => Navigator.of(ctx).pop(false),
                    child: const Padding(
                      padding: EdgeInsets.all(7),
                      child: Icon(
                        Icons.close_rounded,
                        size: 18,
                        color: PaletteTokens.inkMuted,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            Container(
              width: 60,
              height: 60,
              decoration: BoxDecoration(
                gradient: PaletteTokens.brandGradient,
                borderRadius: BorderRadius.circular(20),
                boxShadow: const [
                  BoxShadow(
                    color: PaletteTokens.shadowViolet,
                    blurRadius: 18,
                    offset: Offset(0, 6),
                  ),
                ],
              ),
              child: Icon(icon, color: Colors.white, size: 30),
            ),
            const SizedBox(height: 14),
            Text(
              actionTitle,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: PaletteTokens.inkPrimary,
                fontSize: 18,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              actionMessage,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: PaletteTokens.inkSecondary,
                fontSize: 12.5,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 20),
            GradientCtaButton(
              key: const Key('signin_dialog_proceed_btn'),
              height: 48,
              label: 'Sign In / Create Account',
              leadingIcon: Icons.login_rounded,
              fillGradient: PaletteTokens.brandGradient,
              onPressed: () => Navigator.of(ctx).pop(true),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: TextButton(
                key: const Key('signin_dialog_later_btn'),
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text(
                  'Continue Exploring',
                  style: TextStyle(
                    color: PaletteTokens.inkMuted,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
        ),
        ),
      ),
    ),
  );

  if (proceed == true) {
    onSignIn?.call();
  }
}
