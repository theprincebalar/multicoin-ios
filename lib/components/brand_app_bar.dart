import 'package:flutter/material.dart';
import '../config/brand_copy.dart';
import '../config/palette_tokens.dart';
import '../engine/ads_coordinator.dart';
import '../pages/vip/ad_free_pass_page.dart';

class BrandAppBar extends StatelessWidget {
  final String? handle;
  final VoidCallback? onAccountTap;
  final VoidCallback? onVipTap;
  final bool hasVipPass;

  const BrandAppBar({
    super.key,
    this.handle,
    this.onAccountTap,
    this.onVipTap,
    this.hasVipPass = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: PaletteTokens.card,
        border: Border(
          bottom: BorderSide(color: PaletteTokens.outline, width: 1),
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
        children: [
          // Brand Emblem + Wordmark
          Expanded(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    boxShadow: const [
                      BoxShadow(
                        color: PaletteTokens.shadowViolet,
                        blurRadius: 10,
                        offset: Offset(0, 3),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.asset(
                      'assets/brand/multicoin_mark.webp',
                      width: 38,
                      height: 38,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => Container(
                        decoration: const BoxDecoration(
                          gradient: PaletteTokens.brandGradient,
                        ),
                        alignment: Alignment.center,
                        child: const Text(
                          'MC',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w900,
                            fontSize: 14,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        BrandCopy.brandTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: PaletteTokens.inkPrimary,
                          fontWeight: FontWeight.w900,
                          fontSize: 17,
                          letterSpacing: -0.2,
                        ),
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 7,
                            height: 7,
                            decoration: const BoxDecoration(
                              shape: BoxShape.circle,
                              color: PaletteTokens.jadeBright,
                            ),
                          ),
                          const SizedBox(width: 5),
                          const Flexible(
                            child: Text(
                              BrandCopy.cloudLiveLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: PaletteTokens.mintJade,
                                fontSize: 9.5,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.7,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // VIP / No Ads Pill (hidden for non-VIP users while plans are out of stock)
          ValueListenableBuilder<bool>(
            valueListenable: AdsCoordinator.plansInStockNotifier,
            builder: (context, inStock, _) {
              if (!hasVipPass && !inStock) {
                return const SizedBox.shrink();
              }
              return Padding(
                padding: const EdgeInsets.only(left: 8),
                child: InkWell(
                  onTap: onVipTap ??
                      () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => const AdFreePassPage()),
                        );
                      },
                  borderRadius: BorderRadius.circular(20),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                    decoration: BoxDecoration(
                      gradient: hasVipPass
                          ? PaletteTokens.jadeGradient
                          : PaletteTokens.solarGradient,
                      borderRadius: BorderRadius.circular(20),
                      boxShadow: [
                        BoxShadow(
                          color: hasVipPass
                              ? PaletteTokens.mintJade.withValues(alpha: 0.28)
                              : PaletteTokens.shadowOrange,
                          blurRadius: 10,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          hasVipPass
                              ? Icons.workspace_premium_rounded
                              : Icons.auto_awesome_rounded,
                          color: Colors.white,
                          size: 14,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          hasVipPass ? "VIP PRO" : "AD-FREE",
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.4,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ),
        ),
      ),
    );
  }
}
