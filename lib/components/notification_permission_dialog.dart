import 'package:flutter/material.dart';
import '../config/palette_tokens.dart';
import 'gradient_cta_button.dart';

/// Shows a polished custom pre-permission dialog on the Home screen explaining why
/// notifications help before triggering the Android/iOS system permission popup.
/// Returns `true` if the user taps "Enable Notifications", or `false` if dismissed.
Future<bool> showNotificationPermissionDialog(BuildContext context) async {
  final result = await showDialog<bool>(
    context: context,
    barrierDismissible: true,
    barrierColor: const Color(0x99111322),
    builder: (ctx) => const _NotificationPermissionModal(),
  );
  return result == true;
}

class _NotificationPermissionModal extends StatelessWidget {
  const _NotificationPermissionModal();

  @override
  Widget build(BuildContext context) {
    return Dialog(
      key: const Key('notification_permission_dialog'),
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Container(
          decoration: BoxDecoration(
          color: PaletteTokens.card,
          borderRadius: BorderRadius.circular(26),
          border: Border.all(color: PaletteTokens.outline),
          boxShadow: const [
            BoxShadow(
              color: Color(0x38181326),
              blurRadius: 32,
              offset: Offset(0, 14),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(26),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Dark Plum-Indigo Hero Top Header
                Container(
                  padding: const EdgeInsets.fromLTRB(20, 12, 14, 16),
                  decoration: const BoxDecoration(
                    gradient: PaletteTokens.heroGradient,
                  ),
                  child: Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: PaletteTokens.jadeBright.withValues(alpha: 0.18),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: PaletteTokens.jadeBright.withValues(alpha: 0.55),
                              ),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.bolt_rounded,
                                    size: 12, color: PaletteTokens.jadeBright),
                                SizedBox(width: 4),
                                Text(
                                  'MINING ALERTS',
                                  style: TextStyle(
                                    color: PaletteTokens.jadeBright,
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: 0.7,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            key: const Key('notif_dialog_close_btn'),
                            onPressed: () => Navigator.of(context).pop(false),
                            icon: const Icon(Icons.close_rounded, color: Colors.white70, size: 20),
                            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                            padding: EdgeInsets.zero,
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),

                      // Layered Glowing Bell Emblem
                      Stack(
                        clipBehavior: Clip.none,
                        alignment: Alignment.center,
                        children: [
                          Container(
                            width: 66,
                            height: 66,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: PaletteTokens.brandViolet.withValues(alpha: 0.22),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.14),
                                width: 1.2,
                              ),
                            ),
                          ),
                          Container(
                            width: 50,
                            height: 50,
                            decoration: const BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: PaletteTokens.brandGradient,
                              boxShadow: [
                                BoxShadow(
                                  color: Color(0x666C3BFF),
                                  blurRadius: 18,
                                  offset: Offset(0, 6),
                                ),
                              ],
                            ),
                            child: const Icon(
                              Icons.notifications_active_rounded,
                              color: Colors.white,
                              size: 25,
                            ),
                          ),
                          Positioned(
                            top: 6,
                            right: 5,
                            child: Container(
                              width: 14,
                              height: 14,
                              decoration: BoxDecoration(
                                color: PaletteTokens.jadeBright,
                                shape: BoxShape.circle,
                                border: Border.all(color: PaletteTokens.heroDark, width: 2.2),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),

                      const Text(
                        'Never Miss a Mining Cycle',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 19,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'Enable notifications to get notified when your mining session ends.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: PaletteTokens.inkOnDarkMuted,
                          fontSize: 12.5,
                          height: 1.45,
                        ),
                      ),
                    ],
                  ),
                ),

                // Benefits & Action Buttons
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 14, 18, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _alertFeature(
                        Icons.timer_outlined,
                        PaletteTokens.brandViolet,
                        '12h Session Complete Alerts',
                        'Restart your cloud node the moment a cycle finishes.',
                      ),
                      const SizedBox(height: 9),
                      _alertFeature(
                        Icons.flash_on_rounded,
                        PaletteTokens.solarOrange,
                        '2x Boost Reward Updates',
                        'Know immediately when bonus turbo points are credited.',
                      ),
                      const SizedBox(height: 9),
                      _alertFeature(
                        Icons.public_rounded,
                        PaletteTokens.mintJade,
                        'Cloud Node & Cycle Updates',
                        'Stay informed on active regional cloud clusters and session status.',
                      ),
                      const SizedBox(height: 14),

                      GradientCtaButton(
                        key: const Key('notif_dialog_enable_btn'),
                        height: 46,
                        label: 'Enable Notifications',
                        leadingIcon: Icons.notifications_active_rounded,
                        fillGradient: PaletteTokens.brandGradient,
                        onPressed: () => Navigator.of(context).pop(true),
                      ),
                      const SizedBox(height: 4),
                      TextButton(
                        key: const Key('notif_dialog_later_btn'),
                        onPressed: () => Navigator.of(context).pop(false),
                        style: TextButton.styleFrom(
                          foregroundColor: PaletteTokens.inkMuted,
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          minimumSize: const Size(0, 36),
                        ),
                        child: const Text(
                          'Maybe Later',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        ),
      ),
    );
  }

  Widget _alertFeature(IconData icon, Color tint, String title, String subtitle) {
    return Row(
      children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: tint.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(11),
          ),
          child: Icon(icon, color: tint, size: 18),
        ),
        const SizedBox(width: 11),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  color: PaletteTokens.inkPrimary,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
              Text(
                subtitle,
                style: const TextStyle(
                  color: PaletteTokens.inkSecondary,
                  fontSize: 11,
                  height: 1.3,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
