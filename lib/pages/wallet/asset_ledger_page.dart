import 'package:flutter/material.dart';
import '../../components/feed_native_ad_card.dart';
import '../../components/gradient_cta_button.dart';
import '../../components/surface_panel.dart';
import '../../config/brand_copy.dart';
import '../../config/feedback_copy.dart';
import '../../config/palette_tokens.dart';
import '../../data/remote/endpoint_registry.dart';
import '../../data/remote/http_gateway.dart';
import '../../engine/ads_coordinator.dart';
import '../../engine/telemetry_tracker.dart';
import 'payout_channels.dart';

class AssetLedgerPage extends StatefulWidget {
  final bool tabActive;

  const AssetLedgerPage({super.key, this.tabActive = true});

  @override
  State<AssetLedgerPage> createState() => _AssetLedgerPageState();
}

class _AssetLedgerPageState extends State<AssetLedgerPage> {
  bool _loading = false;
  bool _suppressNextGlobalSync = false;
  String _activeTicker = "BTC";
  PayoutChannel _selectedChannel = PayoutChannel.btcChannels.first;

  static const double minWithdrawRevealUsd = 50.0;

  final List<Map<String, dynamic>> _assets = [
    {"symbol": "BTC", "name": "Bitcoin", "minWithdraw": 0.1, "tier": "free", "priceUsd": 70000.0, "pointsPerUnit": 100800000.0},
    {"symbol": "USDT", "name": "Tether", "minWithdraw": 7000.0, "tier": "free", "priceUsd": 1.0, "pointsPerUnit": 1425.0},
    {"symbol": "ETH", "name": "Ethereum", "minWithdraw": 2.0, "tier": "free", "priceUsd": 3500.0, "pointsPerUnit": 4941176.0},
    {"symbol": "LTC", "name": "Litecoin", "minWithdraw": 35.0, "tier": "premium", "priceUsd": 100.0, "pointsPerUnit": 130286.0},
    {"symbol": "XMR", "name": "Monero", "minWithdraw": 20.0, "tier": "premium", "priceUsd": 175.0, "pointsPerUnit": 226579.0},
  ];

  final Map<String, double> _balances = {
    "BTC": 0.0,
    "USDT": 0.0,
    "ETH": 0.0,
    "LTC": 0.0,
    "XMR": 0.0,
  };

  final Map<String, double> _balancesUsd = {};
  bool? _serverShowMinWithdraw;

  double _parsePriceUsd(dynamic rawPrice, String sym) {
    if (rawPrice is num && rawPrice > 0) return rawPrice.toDouble();
    if (rawPrice is String && rawPrice.isNotEmpty) {
      final cleaned = double.tryParse(rawPrice.replaceAll(RegExp(r'[^0-9.]'), ''));
      if (cleaned != null && cleaned > 0) return cleaned;
    }
    final fallback = _assets.firstWhere(
      (a) => a['symbol'] == sym,
      orElse: () => const {"priceUsd": 1.0},
    );
    return (fallback['priceUsd'] as num?)?.toDouble() ?? 1.0;
  }

  bool get _shouldRevealMinWithdraw {
    if (_serverShowMinWithdraw == true) return true;
    for (final a in _assets) {
      final sym = (a['symbol'] ?? '').toString().toUpperCase();
      final srvUsd = _balancesUsd[sym];
      if (srvUsd != null && srvUsd >= minWithdrawRevealUsd) return true;
      final bal = _balances[sym] ?? 0.0;
      final price = (a['priceUsd'] as num?)?.toDouble() ?? 1.0;
      if (bal * price >= minWithdrawRevealUsd) return true;
    }
    return false;
  }

  List<dynamic> _ledgerRows = [];

  final _walletAddrCtrl = TextEditingController();
  final _amountCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    HttpGateway.dataSyncSignal.addListener(_onGlobalSync);
    _fetchLedger(silent: true, bypassCache: true);
  }

  @override
  void didUpdateWidget(covariant AssetLedgerPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.tabActive && widget.tabActive && mounted) {
      _fetchLedger(silent: true, bypassCache: true);
    }
  }

  @override
  void dispose() {
    HttpGateway.dataSyncSignal.removeListener(_onGlobalSync);
    _walletAddrCtrl.dispose();
    _amountCtrl.dispose();
    super.dispose();
  }

  void _onGlobalSync() {
    if (!mounted) return;
    if (_suppressNextGlobalSync) {
      _suppressNextGlobalSync = false;
      return;
    }
    _fetchLedger(bypassCache: true, silent: true);
  }

  Future<void> _fetchLedger({bool bypassCache = false, bool silent = false}) async {
    if (!silent && _ledgerRows.isEmpty) setState(() => _loading = true);

    try {
      final results = await Future.wait([
        HttpGateway.postJson(
          EndpointRegistry.dashboardOverview,
          authenticated: true,
          notifyOnError: false,
          bypassCache: bypassCache,
        ),
        HttpGateway.postJson(
          EndpointRegistry.ledgerHistory,
          authenticated: true,
          notifyOnError: false,
          bypassCache: bypassCache,
        ),
      ]);

      final home = results[0];
      final history = results[1];

      if (home != null && home['data'] != null) {
        _serverShowMinWithdraw = null;
        _balancesUsd.clear();
        final userObj = home['data']['user'];
        if (userObj is Map && userObj['showMinWithdraw'] is bool) {
          _serverShowMinWithdraw = userObj['showMinWithdraw'] as bool;
        }
        final coins = home['data']['coins'];
        if (coins is List) {
          for (final c in coins) {
            final sym = (c['symbol'] ?? '').toString().trim().toUpperCase();
            if (sym.isEmpty) continue;
            final raw = c['coinBalance'] ?? c['earningPoints'] ?? c['balance'] ?? 0;
            final balVal =
                (raw is num) ? raw.toDouble() : (double.tryParse(raw.toString()) ?? 0.0);
            _balances[sym] = balVal;

            final priceUsd = _parsePriceUsd(c['priceUsd'] ?? c['price'], sym);
            if (c['coinBalanceUsd'] is num) {
              _balancesUsd[sym] = (c['coinBalanceUsd'] as num).toDouble();
            } else {
              _balancesUsd[sym] = balVal * priceUsd;
            }
            if (c['showMinWithdraw'] == true) {
              _serverShowMinWithdraw = true;
            }

            for (final meta in _assets) {
              if (meta['symbol'] == sym) {
                meta['priceUsd'] = priceUsd;
                if (c['pointsPerUnit'] is num && (c['pointsPerUnit'] as num) > 0) {
                  meta['pointsPerUnit'] = (c['pointsPerUnit'] as num).toDouble();
                }
                if (c['minWithdraw'] != null) {
                  meta['minWithdraw'] = (c['minWithdraw'] as num).toDouble();
                } else if (c['minWithdrawAmount'] != null) {
                  meta['minWithdraw'] = (c['minWithdrawAmount'] as num).toDouble();
                }
                if (c['coinType'] != null) meta['tier'] = c['coinType'].toString();
              }
            }
          }
        }
      }

      if (history != null && history['data'] is List) {
        _ledgerRows = history['data'] as List;
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _openWithdrawalDrawer() {
    final bal = _balances[_activeTicker] ?? 0.0;
    TelemetryTracker.shared.recordWithdrawalOpened(asset: _activeTicker, balance: bal);
    bool submitting = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (sheetCtx, setSheetState) {
          final meta = _assets.firstWhere(
            (e) => e['symbol'] == _activeTicker,
            orElse: () => _assets.first,
          );
          final minLimit = (meta['minWithdraw'] as num).toDouble();
          final revealMin = _shouldRevealMinWithdraw;

          return Container(
            constraints: BoxConstraints(maxHeight: MediaQuery.of(sheetCtx).size.height * 0.88),
            decoration: const BoxDecoration(
              color: PaletteTokens.card,
              borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
            ),
            child: SafeArea(
              top: false,
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  20,
                  16,
                  20,
                  MediaQuery.of(sheetCtx).viewInsets.bottom + 20,
                ),
                child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          BrandCopy.withdrawCta,
                          style: TextStyle(
                            color: PaletteTokens.inkPrimary,
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.pop(sheetCtx),
                        icon: const Icon(Icons.close_rounded, color: PaletteTokens.inkMuted),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    "ASSET TO WITHDRAW",
                    style: TextStyle(
                      color: PaletteTokens.inkMuted,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 36,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: _assets.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 8),
                      itemBuilder: (_, idx) {
                        final item = _assets[idx];
                        final active = item['symbol'] == _activeTicker;
                        return GestureDetector(
                          onTap: () {
                            setSheetState(() => _activeTicker = item['symbol']);
                            setState(() {});
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: active
                                  ? PaletteTokens.brandViolet
                                  : PaletteTokens.surfaceTint,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              item['symbol'],
                              style: TextStyle(
                                color: active ? Colors.white : PaletteTokens.inkPrimary,
                                fontWeight: FontWeight.w700,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 16),

                  if (_activeTicker == 'BTC') ...[
                    const Text(
                      "TRANSFER NETWORK",
                      style: TextStyle(
                        color: PaletteTokens.inkMuted,
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 6),
                    InkWell(
                      onTap: () async {
                        final picked = await pickPayoutChannelSheet(
                          context,
                          current: _selectedChannel,
                        );
                        if (picked != null && sheetCtx.mounted) {
                          setSheetState(() => _selectedChannel = picked);
                          if (mounted) setState(() {});
                        }
                      },
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                        decoration: BoxDecoration(
                          color: PaletteTokens.surfaceTint,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: PaletteTokens.outline),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    _selectedChannel.label,
                                    style: const TextStyle(
                                      color: PaletteTokens.inkPrimary,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 13,
                                    ),
                                  ),
                                  Text(
                                    "Fee ${_selectedChannel.feeLabel} • ${_selectedChannel.etaLabel}",
                                    style: const TextStyle(
                                      color: PaletteTokens.inkSecondary,
                                      fontSize: 11,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const Icon(Icons.keyboard_arrow_down_rounded,
                                color: PaletteTokens.inkSecondary),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                  ],

                  const Text(
                    BrandCopy.recipientAddressLabel,
                    style: TextStyle(
                      color: PaletteTokens.inkPrimary,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  _inputField(
                    controller: _walletAddrCtrl,
                    hint: _activeTicker == 'BTC'
                        ? _selectedChannel.placeholder
                        : "Enter $_activeTicker recipient address",
                  ),
                  const SizedBox(height: 14),

                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Flexible(
                        child: Text(
                          BrandCopy.withdrawAmountLabel,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: PaletteTokens.inkPrimary,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (revealMin) ...[
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            "Min: $minLimit $_activeTicker",
                            key: const Key('wallet_drawer_min_withdraw_label'),
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: PaletteTokens.brandViolet,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 6),
                  _inputField(
                    controller: _amountCtrl,
                    hint: revealMin ? "e.g. $minLimit" : "Enter amount in $_activeTicker",
                    numeric: true,
                  ),
                  const SizedBox(height: 20),

                  GradientCtaButton(
                    label: submitting ? "Submitting..." : "Confirm Withdrawal",
                    busy: submitting,
                    fillGradient: PaletteTokens.brandGradient,
                    onPressed: submitting
                        ? null
                        : () async {
                            final addr = _walletAddrCtrl.text.trim();
                            final amt = double.tryParse(_amountCtrl.text.trim()) ?? 0;
                            final activeBalance = _balances[_activeTicker] ?? 0.0;
                            if (addr.isEmpty) {
                              HttpGateway.showNotice("Please enter your recipient wallet address.");
                              return;
                            }
                            if (amt <= 0) {
                              HttpGateway.showNotice("Please enter a valid withdrawal amount.");
                              return;
                            }
                            if (!revealMin) {
                              HttpGateway.showNotice(
                                "You haven't mined enough balance to withdraw yet. Keep mining and try again!",
                              );
                              return;
                            }
                            if (amt < minLimit) {
                              HttpGateway.showNotice(
                                "Minimum withdrawal is $minLimit $_activeTicker.",
                              );
                              return;
                            }
                            if (amt > activeBalance) {
                              HttpGateway.showNotice(
                                "You haven't mined enough $_activeTicker balance to withdraw this amount.",
                              );
                              return;
                            }

                            setSheetState(() => submitting = true);
                            final res = await HttpGateway.postJson(
                              EndpointRegistry.submitWithdrawal,
                              payload: {
                                'coinSymbol': _activeTicker,
                                'amount': amt,
                                'walletAddress': addr,
                                if (_activeTicker == 'BTC') 'network': _selectedChannel.code,
                              },
                              authenticated: true,
                            );

                            if (res != null && res['ResponseCode'] == 1) {
                              TelemetryTracker.shared.recordWithdrawalSubmitted(
                                asset: _activeTicker,
                                amount: amt,
                                address: addr,
                                network: _activeTicker == 'BTC' ? _selectedChannel.code : null,
                              );
                              HttpGateway.showNotice(FeedbackCopy.withdrawalSubmittedOk,
                                  positive: true);
                              if (mounted) {
                                _walletAddrCtrl.clear();
                                _amountCtrl.clear();
                              }
                              if (sheetCtx.mounted) Navigator.pop(sheetCtx);
                              if (mounted) _fetchLedger(bypassCache: true);
                            } else if (sheetCtx.mounted) {
                              setSheetState(() => submitting = false);
                            }
                          },
                  ),
                ],
              ),
              ),
            ),
          );
        },
      ),
    );
  }

  String _formatLedgerAmount(dynamic entry, bool isDebit) {
    final sign = isDebit ? '-' : '+';
    final num rawPts = (entry['points'] is num)
        ? entry['points'] as num
        : (num.tryParse((entry['points'] ?? '0').toString()) ?? 0);

    String sym = (entry['coinSymbol'] ?? '').toString().trim().toUpperCase();
    if (sym.isEmpty && entry['coinId'] is Map) {
      sym = (entry['coinId']['symbol'] ?? '').toString().trim().toUpperCase();
    }
    if (sym.isEmpty) {
      sym = (entry['minerSymbol'] ?? '').toString().trim().toUpperCase();
    }
    if (sym.isEmpty) {
      final upperTitle = (entry['title'] ?? '').toString().toUpperCase();
      for (final s in const ['USDT', 'BTC', 'ETH', 'LTC', 'XMR']) {
        if (upperTitle.contains(s)) {
          sym = s;
          break;
        }
      }
    }

    double? coinQty;
    final directAmt = entry['coinAmount'];
    if (directAmt is num && directAmt > 0) {
      coinQty = directAmt.toDouble();
    }
    if (coinQty == null && entry['metadata'] is Map) {
      final reqAmt = entry['metadata']['requestedAmount'];
      if (reqAmt is num && reqAmt > 0) {
        coinQty = reqAmt.toDouble();
      } else if (reqAmt != null) {
        final parsed = double.tryParse(reqAmt.toString());
        if (parsed != null && parsed > 0) coinQty = parsed;
      }
    }
    if (coinQty == null && sym.isNotEmpty && rawPts > 0) {
      double ppu = 0;
      if (entry['metadata'] is Map && entry['metadata']['conversionRate'] is num) {
        ppu = (entry['metadata']['conversionRate'] as num).toDouble();
      } else if (entry['coinId'] is Map && entry['coinId']['pointsPerUnit'] is num) {
        ppu = (entry['coinId']['pointsPerUnit'] as num).toDouble();
      } else {
        final found = _assets.firstWhere(
          (a) => a['symbol'] == sym,
          orElse: () => const <String, dynamic>{},
        );
        ppu = (found['pointsPerUnit'] as num?)?.toDouble() ?? 0;
      }
      if (ppu > 0) {
        coinQty = rawPts.toDouble() / ppu;
      }
    }

    if (coinQty != null && sym.isNotEmpty) {
      if (sym == 'USDT') {
        final fixed = coinQty.toStringAsFixed(2);
        final parts = fixed.split('.');
        final intPart = parts[0].replaceAllMapped(
          RegExp(r'(\d)(?=(\d{3})+(?!\d))'),
          (m) => '${m[1]},',
        );
        return '$sign$intPart.${parts[1]} $sym';
      }
      return '$sign${coinQty.toStringAsFixed(6)} $sym';
    }

    final ptsStr = rawPts == rawPts.roundToDouble()
        ? rawPts.toInt().toString()
        : rawPts.toStringAsFixed(2);
    return '$sign$ptsStr pts';
  }

  Widget _inputField({
    required TextEditingController controller,
    required String hint,
    bool numeric = false,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: PaletteTokens.surfaceTint,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: PaletteTokens.outline),
      ),
      child: TextField(
        controller: controller,
        keyboardType:
            numeric ? const TextInputType.numberWithOptions(decimal: true) : TextInputType.text,
        style: const TextStyle(
          color: PaletteTokens.inkPrimary,
          fontSize: 13.5,
          fontWeight: FontWeight.w600,
        ),
        decoration: InputDecoration(
          border: InputBorder.none,
          hintText: hint,
          hintStyle: const TextStyle(color: PaletteTokens.inkMuted, fontSize: 12.5),
          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final balance = _balances[_activeTicker] ?? 0.0;
    final meta = _assets.firstWhere(
      (c) => c['symbol'] == _activeTicker,
      orElse: () => _assets.first,
    );
    final minLimit = (meta['minWithdraw'] as num).toDouble();

    return _loading
        ? const Center(child: CircularProgressIndicator(color: PaletteTokens.brandViolet))
        : RefreshIndicator(
            onRefresh: () async {
              _suppressNextGlobalSync = true;
              HttpGateway.broadcastStateRefresh();
              await _fetchLedger(bypassCache: true);
            },
            color: PaletteTokens.brandViolet,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
              children: [
                // Flagship Plum Balance Card
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    gradient: PaletteTokens.heroGradient,
                    borderRadius: BorderRadius.circular(24),
                    boxShadow: const [
                      BoxShadow(
                        color: PaletteTokens.shadowViolet,
                        blurRadius: 22,
                        offset: Offset(0, 8),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Flexible(
                            child: Text(
                              BrandCopy.ledgerHeading,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: PaletteTokens.inkOnDarkMuted,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          if (_shouldRevealMinWithdraw) ...[
                            const SizedBox(width: 8),
                            Container(
                              key: const Key('wallet_card_min_withdraw_badge'),
                              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                "Min: $minLimit $_activeTicker",
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 12),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          "${balance.toStringAsFixed(8)} $_activeTicker",
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 26,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),

                      // Coin Switcher Pills
                      SizedBox(
                        height: 34,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: _assets.length,
                          separatorBuilder: (_, _) => const SizedBox(width: 8),
                          itemBuilder: (_, idx) {
                            final item = _assets[idx];
                            final active = item['symbol'] == _activeTicker;
                            return GestureDetector(
                              onTap: () {
                                final nextSym = item['symbol'].toString();
                                if (_activeTicker == nextSym) return;
                                AdsCoordinator.shared.registerActionTap(
                                  context: context,
                                  placement: 'wallet_coin',
                                  onContinue: () {
                                    if (!mounted) return;
                                    setState(() => _activeTicker = nextSym);
                                    TelemetryTracker.shared.recordWalletCoinSwitched(nextSym);
                                  },
                                );
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 12),
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: active
                                      ? PaletteTokens.solarOrange
                                      : Colors.white.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  item['symbol'],
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 11.5,
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 16),

                      GradientCtaButton(
                        height: 46,
                        label: BrandCopy.withdrawCta,
                        leadingIcon: Icons.north_east_rounded,
                        fillGradient: PaletteTokens.solarGradient,
                        onPressed: () {
                          AdsCoordinator.shared.registerActionTap(
                            context: context,
                            placement: 'withdraw_open',
                            onContinue: () {
                              if (!mounted) return;
                              _openWithdrawalDrawer();
                            },
                          );
                        },
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 12),
                const FeedNativeAdCard(pageKey: 'wallet'),
                const SizedBox(height: 14),

                const Text(
                  "RECENT LEDGER ACTIVITY",
                  style: TextStyle(
                    color: PaletteTokens.inkMuted,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.8,
                  ),
                ),
                const SizedBox(height: 8),

                if (_ledgerRows.isEmpty)
                  const SurfacePanel(
                    padding: EdgeInsets.all(24),
                    child: Center(
                      child: Text(
                        "No ledger entries yet.\nStart a cloud mining cycle to earn crypto rewards!",
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: PaletteTokens.inkSecondary,
                          fontSize: 13,
                          height: 1.5,
                        ),
                      ),
                    ),
                  )
                else
                  ..._ledgerRows.map((entry) {
                    final title = entry['title']?.toString() ?? 'Mining Reward';
                    final stamp = entry['createdAt']?.toString() ?? 'Recent';
                    final typeStr = (entry['type'] ?? '').toString().toLowerCase();
                    final isDebit = entry['sign'] == '-' || typeStr.contains('withdraw');
                    final amountLabel = _formatLedgerAmount(entry, isDebit);
                    return SurfacePanel(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      radius: 16,
                      child: Row(
                        children: [
                          Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              color: isDebit ? PaletteTokens.roseTint : PaletteTokens.jadeTint,
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              isDebit ? Icons.north_east_rounded : Icons.bolt_rounded,
                              color: isDebit ? PaletteTokens.crimson : PaletteTokens.mintJade,
                              size: 18,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: PaletteTokens.inkPrimary,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13,
                                  ),
                                ),
                                Text(
                                  stamp.length > 10 ? stamp.substring(0, 10) : stamp,
                                  style: const TextStyle(
                                      color: PaletteTokens.inkMuted, fontSize: 10.5),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            amountLabel,
                            style: TextStyle(
                              color: isDebit ? PaletteTokens.crimson : PaletteTokens.mintJade,
                              fontWeight: FontWeight.w800,
                              fontSize: 12.5,
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
              ],
            ),
          );
  }
}
