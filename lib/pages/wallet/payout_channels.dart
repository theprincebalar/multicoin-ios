import 'package:flutter/material.dart';
import '../../config/palette_tokens.dart';

class PayoutChannel {
  final String code;
  final String label;
  final String tag;
  final String feeLabel;
  final String etaLabel;
  final String placeholder;

  const PayoutChannel({
    required this.code,
    required this.label,
    required this.tag,
    required this.feeLabel,
    required this.etaLabel,
    required this.placeholder,
  });

  static const List<PayoutChannel> btcChannels = [
    PayoutChannel(
      code: 'BTC',
      label: 'Bitcoin Mainnet (BTC)',
      tag: 'Native SegWit',
      feeLabel: '0.00005 BTC',
      etaLabel: '10-30 mins',
      placeholder: 'SegWit address starting with bc1q...',
    ),
    PayoutChannel(
      code: 'BEP20',
      label: 'BNB Smart Chain (BEP20)',
      tag: 'Low Fee',
      feeLabel: '0.00001 BTC',
      etaLabel: '2-5 mins',
      placeholder: 'BEP20 address starting with 0x...',
    ),
    PayoutChannel(
      code: 'TRC20',
      label: 'TRON Network (TRC20)',
      tag: 'Fast',
      feeLabel: '0.00002 BTC',
      etaLabel: '1-3 mins',
      placeholder: 'TRC20 address starting with T...',
    ),
    PayoutChannel(
      code: 'ERC20',
      label: 'Ethereum (ERC20 / WBTC)',
      tag: 'Wrapped BTC',
      feeLabel: '0.0002 BTC',
      etaLabel: '5-15 mins',
      placeholder: 'Ethereum 0x... address',
    ),
    PayoutChannel(
      code: 'LIGHTNING',
      label: 'Lightning Network',
      tag: 'Zero Fee',
      feeLabel: '0.00000 BTC',
      etaLabel: 'Instant',
      placeholder: 'Lightning invoice (lnbc...)',
    ),
  ];
}

Future<PayoutChannel?> pickPayoutChannelSheet(
  BuildContext context, {
  required PayoutChannel current,
}) {
  return showModalBottomSheet<PayoutChannel>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => Container(
      constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.78),
      decoration: const BoxDecoration(
        color: PaletteTokens.card,
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 22),
          child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Choose Transfer Network',
                  style: TextStyle(
                    color: PaletteTokens.inkPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              IconButton(
                onPressed: () => Navigator.pop(ctx),
                icon: const Icon(Icons.close_rounded, color: PaletteTokens.inkMuted),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Flexible(
            child: ListView.separated(
              shrinkWrap: true,
              itemCount: PayoutChannel.btcChannels.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (_, idx) {
                final ch = PayoutChannel.btcChannels[idx];
                final active = ch.code == current.code;
                return InkWell(
                  onTap: () => Navigator.pop(ctx, ch),
                  borderRadius: BorderRadius.circular(14),
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: active ? PaletteTokens.violetTint : PaletteTokens.surfaceTint,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: active ? PaletteTokens.brandViolet : PaletteTokens.outline,
                        width: active ? 1.5 : 1,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                ch.label,
                                style: const TextStyle(
                                  color: PaletteTokens.inkPrimary,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13.5,
                                ),
                              ),
                            ),
                            if (active)
                              const Icon(Icons.check_circle_rounded,
                                  size: 19, color: PaletteTokens.brandViolet),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                              decoration: BoxDecoration(
                                color: PaletteTokens.jadeTint,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                ch.tag,
                                style: const TextStyle(
                                  color: PaletteTokens.mintJade,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            Text('Fee: ${ch.feeLabel}',
                                style: const TextStyle(
                                    color: PaletteTokens.inkSecondary, fontSize: 11)),
                            Text('ETA: ${ch.etaLabel}',
                                style: const TextStyle(
                                    color: PaletteTokens.inkSecondary, fontSize: 11)),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
        ),
        ),
      ),
    ),
  );
}
