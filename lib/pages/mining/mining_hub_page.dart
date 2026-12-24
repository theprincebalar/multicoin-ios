import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../components/auto_miner_sheet.dart';
import '../../components/boost_review_dialog.dart';
import '../../components/feed_native_ad_card.dart';
import '../../components/fleet_analytics_card.dart';
import '../../components/gradient_cta_button.dart';
import '../../components/mining_reactor_panel.dart';
import '../../components/notification_permission_dialog.dart';
import '../../components/responsive_frame.dart';
import '../../components/sign_in_required_dialog.dart';
import '../../components/surface_panel.dart';
import '../../config/brand_copy.dart';
import '../../config/feedback_copy.dart';
import '../../config/palette_tokens.dart';
import '../../data/local/session_store.dart';
import '../../data/remote/endpoint_registry.dart';
import '../../data/remote/http_gateway.dart';
import '../../engine/ads_coordinator.dart';
import '../../engine/billing_controller.dart';
import '../../engine/push_dispatcher.dart';
import '../../engine/telemetry_tracker.dart';
import '../store/rig_overview_page.dart';

class MiningHubPage extends StatefulWidget {
  final VoidCallback onSyncRequested;
  final bool tabActive;
  final bool isGuest;
  final VoidCallback? onRequireSignIn;
  final VoidCallback? onOpenIntelTab;

  const MiningHubPage({
    super.key,
    required this.onSyncRequested,
    this.tabActive = true,
    this.isGuest = false,
    this.onRequireSignIn,
    this.onOpenIntelTab,
  });

  @override
  State<MiningHubPage> createState() => _MiningHubPageState();
}

class _MiningHubPageState extends State<MiningHubPage> {
  bool _initialBusy = false;
  List<dynamic> _assetList = [];
  int _selectedIdx = 0;

  String _activeCoinId = "";
  String _ticker = "BTC";
  String _assetTitle = "Bitcoin";
  String _tierKind = "free";
  bool _unlocked = true;
  double _unlockCost = 0.0;
  double _pointsRatio = 100800000.0;
  double _baseHashSpeed = 36.0;
  double _effectiveSpeed = 36.0;
  double _minedBalance = 0.0;
  bool _cycleRunning = false;
  String _cycleCountdown = "12:00:00";
  double _cycleProgress = 0.0;
  String _boostCountdown = "01:00:00";
  DateTime? _cycleFinishAt;
  DateTime? _boostFinishAt;
  bool _boostRunning = false;
  bool _autoMineActive = false;
  int _onlineUnits = 0;
  List<dynamic> _connectedUnits = [];
  double? _serverCycleUsd;
  final Map<String, Map<String, dynamic>> _cycleMemo = {};
  int _telemetrySeq = 0;
  bool _serverCoinsLoaded = false;
  bool _refreshInFlight = false;
  bool _suppressNextGlobalSync = false;
  bool _notifPromptScheduled = false;
  bool _notifDialogOpen = false;

  Timer? _clock;

  @override
  void initState() {
    super.initState();
    HttpGateway.assetUnlockSignal.addListener(_syncUnlockFlags);
    HttpGateway.dataSyncSignal.addListener(_onGlobalSync);
    BillingController.shared.priceVersion.addListener(_onBillingPriceRefresh);
    _seedFallbackAssets();
    if (_assetList.isNotEmpty) _selectAssetMeta(_assetList[0]);
    unawaited(SessionStore.readUnlockedAchievements());
    unawaited(SessionStore.readSelectedCloudNodeId());
    if (!widget.isGuest) {
      _refreshDashboard(silent: true);
    }
    _startClock();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!widget.isGuest) {
        unawaited(_maybePromptNotificationPermission());
      }
    });
  }

  Future<void> _maybePromptNotificationPermission() async {
    if (_notifPromptScheduled || _notifDialogOpen || !mounted || !widget.tabActive) return;
    _notifPromptScheduled = true;

    try {
      final alreadyPrompted = await SessionStore.hasPromptedNotificationPermission();
      if (alreadyPrompted || _notifDialogOpen || !mounted) return;

      final needsPrompt = await PushDispatcher.shared.needsPermissionPrompt();
      if (!needsPrompt || _notifDialogOpen || !mounted || !widget.tabActive) return;

      // Let the home screen settle briefly before presenting the custom modal
      await Future<void>.delayed(const Duration(milliseconds: 700));
      if (!mounted || !widget.tabActive || _notifDialogOpen) return;
      if (await SessionStore.hasPromptedNotificationPermission()) return;

      await SessionStore.markNotificationPrompted();
      if (!mounted || !widget.tabActive || _notifDialogOpen) return;

      _notifDialogOpen = true;
      bool enable = false;
      try {
        enable = await showNotificationPermissionDialog(context);
      } finally {
        _notifDialogOpen = false;
      }
      if (!enable || !mounted) return;

      // User already engaged with the OS permission prompt, so no need to re-prompt on Start Mining
      await SessionStore.markStartMiningNotifReprompted();
      final granted = await PushDispatcher.shared.requestSystemPermission();
      if (granted && mounted) {
        HttpGateway.showNotice(
          "Notifications enabled! We'll alert you when your mining session ends.",
          positive: true,
        );
      }
    } catch (_) {}
  }

  /// Re-prompts once when tapping Start Mining if the user previously clicked "Maybe Later"
  /// (or tapped Start Mining before the Home modal fired) and notifications are still disabled.
  Future<void> _maybeRepromptNotificationOnStartMining() async {
    if (!mounted || _notifDialogOpen) return;
    try {
      final alreadyReprompted = await SessionStore.hasStartMiningNotifReprompted();
      if (alreadyReprompted || !mounted || _notifDialogOpen) return;

      final needsPrompt = await PushDispatcher.shared.needsPermissionPrompt();
      if (!needsPrompt || !mounted || _notifDialogOpen) return;

      await SessionStore.markNotificationPrompted();
      await SessionStore.markStartMiningNotifReprompted();
      if (!mounted || _notifDialogOpen) return;

      _notifDialogOpen = true;
      bool enable = false;
      try {
        enable = await showNotificationPermissionDialog(context);
      } finally {
        _notifDialogOpen = false;
      }
      if (!enable || !mounted) return;

      final granted = await PushDispatcher.shared.requestSystemPermission();
      if (granted && mounted) {
        HttpGateway.showNotice(
          "Notifications enabled! We'll alert you when your mining session ends.",
          positive: true,
        );
      }
    } catch (_) {}
  }

  void _onBillingPriceRefresh() {
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(covariant MiningHubPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tabActive != widget.tabActive && widget.tabActive && mounted) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    HttpGateway.assetUnlockSignal.removeListener(_syncUnlockFlags);
    HttpGateway.dataSyncSignal.removeListener(_onGlobalSync);
    BillingController.shared.priceVersion.removeListener(_onBillingPriceRefresh);
    _clock?.cancel();
    super.dispose();
  }

  void _onGlobalSync() {
    if (!mounted) return;
    if (_suppressNextGlobalSync) {
      _suppressNextGlobalSync = false;
      return;
    }
    _syncUnlockFlags();
    _refreshDashboard(bypassCache: true, silent: true);
  }

  Future<void> _syncVipEntitlement(Map<String, dynamic> user) async {
    try {
      if (user.containsKey('boostReviewDisabled')) {
        await SessionStore.writeBoostReviewDisabled(user['boostReviewDisabled'] == true);
      }
      final srvVip = user['ad'] == true || user['is_ad_free'] == true;
      if (srvVip) {
        await SessionStore.writeAdFreeStatus(true);
      } else {
        final storeVip = await BillingController.shared.hasActiveVipEntitlement();
        await SessionStore.writeAdFreeStatus(storeVip);
      }
    } catch (_) {}
  }

  void _syncUnlockFlags() {
    if (!mounted) return;
    setState(() {
      for (final item in _assetList) {
        if (item is Map) {
          final sym = (item['symbol'] ?? '').toString().toUpperCase();
          final kind = (item['coinType'] ?? '').toString().toLowerCase();
          final paid = kind.isNotEmpty ? kind == 'premium' : (sym == 'LTC' || sym == 'XMR');
          item['isUnlocked'] = paid ? HttpGateway.isAssetUnlocked(sym) : true;
        }
      }
      final paid = _tierKind.toLowerCase() == 'premium' || _ticker == 'LTC' || _ticker == 'XMR';
      _unlocked = paid ? HttpGateway.isAssetUnlocked(_ticker) : true;
    });
  }

  double get _estCycleUsd =>
      _serverCycleUsd ?? double.parse((_effectiveSpeed * (0.30 / 36.0)).toStringAsFixed(2));

  void _startClock() {
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      bool dirty = false;
      final now = DateTime.now();

      if (_cycleRunning && _cycleFinishAt != null) {
        final left = _cycleFinishAt!.difference(now);
        if (left.isNegative || left.inSeconds <= 0) {
          _cycleRunning = false;
          _cycleCountdown = "12:00:00";
          _cycleProgress = 0.0;
          dirty = true;
          _suppressNextGlobalSync = true;
          HttpGateway.broadcastStateRefresh();
          _loadCycleTelemetry(
            _activeCoinId,
            targetSymbol: _ticker,
            silent: true,
            bypassCache: true,
          );
        } else {
          final h = left.inHours.toString().padLeft(2, '0');
          final m = (left.inMinutes % 60).toString().padLeft(2, '0');
          final s = (left.inSeconds % 60).toString().padLeft(2, '0');
          _cycleCountdown = "$h:$m:$s";
          const totalSec = 12 * 3600;
          _cycleProgress = ((totalSec - left.inSeconds) / totalSec).clamp(0.02, 1.0);

          final rate = _boostRunning ? (_baseHashSpeed * 2.0) : _baseHashSpeed;
          final ptsPerSec = rate / 3600.0;
          final coinDelta = _pointsRatio > 0 ? (ptsPerSec / _pointsRatio) : 0.0;
          _minedBalance += coinDelta;

          final sym = _ticker.toUpperCase();
          for (final item in _assetList) {
            if (item is Map) {
              final iSym = (item['symbol'] ?? '').toString().trim().toUpperCase();
              if (iSym == sym) {
                item['coinBalance'] = _minedBalance;
                item['totalPoint'] = _minedBalance;
                item['earningPoints'] = _minedBalance;
                break;
              }
            }
          }
          final memo = _cycleMemo[sym];
          if (memo != null) {
            final memoSym = (memo['coinSymbol'] ?? memo['symbol'] ?? '').toString().trim().toUpperCase();
            if (memoSym.isEmpty || memoSym == sym) {
              memo['totalPoint'] = _minedBalance;
              memo['coinBalance'] = _minedBalance;
              memo['earningPoints'] = _minedBalance;
            }
          }
          dirty = true;
        }
      }

      if (_boostRunning && _boostFinishAt != null) {
        final bLeft = _boostFinishAt!.difference(now);
        if (bLeft.isNegative || bLeft.inSeconds <= 0) {
          _boostRunning = false;
          _boostCountdown = "01:00:00";
          _effectiveSpeed = _baseHashSpeed;
          dirty = true;
        } else {
          final bm = bLeft.inMinutes.toString().padLeft(2, '0');
          final bs = (bLeft.inSeconds % 60).toString().padLeft(2, '0');
          _boostCountdown = "$bm:$bs";
          if (_effectiveSpeed != _baseHashSpeed * 2.0) {
            _effectiveSpeed = _baseHashSpeed * 2.0;
          }
          dirty = true;
        }
      } else if (!_boostRunning && _effectiveSpeed != _baseHashSpeed) {
        _effectiveSpeed = _baseHashSpeed;
        dirty = true;
      }

      if (dirty && widget.tabActive) {
        setState(() {});
      }
    });
  }

  Future<void> _refreshDashboard({bool bypassCache = false, bool silent = false}) async {
    if (widget.isGuest) return;
    if (_refreshInFlight && !bypassCache) return;
    _refreshInFlight = true;
    if (!silent && _assetList.isEmpty && mounted) {
      setState(() => _initialBusy = true);
    }
    try {
      await HttpGateway.restoreUnlockedAssets();
      final res = await HttpGateway.postJson(
        EndpointRegistry.dashboardOverview,
        authenticated: true,
        notifyOnError: false,
        bypassCache: bypassCache,
      );

      if (res != null && res['data'] != null) {
        final data = res['data'];
        final user = data['user'] as Map<String, dynamic>?;
        if (user != null) {
          // Run VIP/RevenueCat reconciliation in background so coin IDs & balances
          // hydrate immediately without waiting on Play Billing / RevenueCat.
          unawaited(_syncVipEntitlement(user));
        }

        final fetched = (data['coins'] ?? []) as List;
        if (fetched.isNotEmpty) {
          _assetList = fetched
              .whereType<Map>()
              .map<Map<String, dynamic>>((m) => Map<String, dynamic>.from(m))
              .toList();
          _serverCoinsLoaded = true;
          bool unlockDelta = false;
          for (final c in _assetList) {
            final sym = (c['symbol'] ?? '').toString().trim().toUpperCase();
            if (sym.isEmpty) continue;

            final merged = Map<String, dynamic>.from(c);
            merged['symbol'] = sym;
            merged['coinSymbol'] = sym;
            final existingMemo = _cycleMemo[sym];
            if (existingMemo != null &&
                existingMemo['machines'] is List &&
                merged['machines'] == null) {
              merged['machines'] = existingMemo['machines'];
            }
            _cycleMemo[sym] = merged;

            final paid = sym == 'LTC' || sym == 'XMR';
            if (c['isUnlocked'] == true) {
              if (!HttpGateway.unlockedAssets.contains(sym)) unlockDelta = true;
              HttpGateway.unlockedAssets.add(sym);
              unawaited(SessionStore.addUnlockedAsset(sym));
            } else if (c['isUnlocked'] == false && paid) {
              if (HttpGateway.unlockedAssets.contains(sym)) unlockDelta = true;
              HttpGateway.unlockedAssets.remove(sym);
              unawaited(SessionStore.removeUnlockedAsset(sym));
            } else if (!paid) {
              c['isUnlocked'] = true;
            }
          }
          if (unlockDelta) HttpGateway.assetUnlockSignal.value++;
        } else if (_assetList.isEmpty) {
          _seedFallbackAssets();
        }
      } else if (_assetList.isEmpty) {
        _seedFallbackAssets();
      }

      BillingController.shared.prefetchProducts([
        'unlock_coin_ltc',
        'unlock_coin_xmr',
        'unlock_coin_eth',
        'auto_miner_btc',
        'auto_miner_usdt',
        'auto_miner_eth',
        'auto_miner_ltc',
        'auto_miner_xmr',
      ]).then((_) {
        if (mounted) setState(() {});
      });

      if (_assetList.isNotEmpty && mounted) {
        final activeSym = _ticker.trim().toUpperCase();
        final matchedIdx = _assetList.indexWhere(
          (e) => e is Map && (e['symbol'] ?? '').toString().trim().toUpperCase() == activeSym,
        );
        if (matchedIdx >= 0) {
          _selectedIdx = matchedIdx;
        } else {
          _selectedIdx = _selectedIdx.clamp(0, _assetList.length - 1);
        }
        final chosen = _assetList[_selectedIdx];
        setState(() {
          _selectAssetMeta(chosen);
          final memo = _cycleMemo[_ticker.toUpperCase()];
          if (memo != null) _hydrateFromMemo(memo);
        });
        unawaited(
          _loadCycleTelemetry(
            _activeCoinId,
            targetSymbol: _ticker,
            silent: true,
            bypassCache: bypassCache,
          ),
        );
      }
    } catch (_) {
      if (_assetList.isEmpty) _seedFallbackAssets();
      if (_assetList.isNotEmpty && mounted) {
        setState(() {
          _selectAssetMeta(_assetList[_selectedIdx.clamp(0, _assetList.length - 1)]);
        });
      }
    } finally {
      _refreshInFlight = false;
      if (mounted) setState(() => _initialBusy = false);
    }
  }

  void _seedFallbackAssets() {
    _assetList = [
      {
        "_id": "mc_btc",
        "symbol": "BTC",
        "name": "Bitcoin",
        "coinType": "free",
        "isUnlocked": true,
        "unlockPrice": 0.0,
        "basePointsPerHour": 36.0,
        "minWithdrawAmount": 0.1,
        "pointsPerUnit": 100800000.0,
      },
      {
        "_id": "mc_usdt",
        "symbol": "USDT",
        "name": "Tether",
        "coinType": "free",
        "isUnlocked": true,
        "unlockPrice": 0.0,
        "basePointsPerHour": 38.0,
        "minWithdrawAmount": 7000.0,
        "pointsPerUnit": 1425.0,
      },
      {
        "_id": "mc_eth",
        "symbol": "ETH",
        "name": "Ethereum",
        "coinType": "free",
        "isUnlocked": true,
        "unlockPrice": 0.0,
        "basePointsPerHour": 40.0,
        "minWithdrawAmount": 2.0,
        "pointsPerUnit": 4941176.0,
      },
      {
        "_id": "mc_ltc",
        "symbol": "LTC",
        "name": "Litecoin",
        "coinType": "premium",
        "isUnlocked": false,
        "unlockPrice": 9.99,
        "basePointsPerHour": 38.0,
        "minWithdrawAmount": 35.0,
        "pointsPerUnit": 130286.0,
      },
      {
        "_id": "mc_xmr",
        "symbol": "XMR",
        "name": "Monero",
        "coinType": "premium",
        "isUnlocked": false,
        "unlockPrice": 14.99,
        "basePointsPerHour": 41.0,
        "minWithdrawAmount": 20.0,
        "pointsPerUnit": 226579.0,
      },
    ];
  }

  double _defaultRatio(String sym) {
    switch (sym) {
      case 'USDT':
        return 1425.0;
      case 'ETH':
        return 4941176.0;
      case 'LTC':
        return 130286.0;
      case 'XMR':
        return 226579.0;
      default:
        return 100800000.0;
    }
  }

  void _selectAssetMeta(dynamic c) {
    if (c == null) return;
    _activeCoinId = c['_id']?.toString() ?? c['coinId']?.toString() ?? '';
    _ticker = (c['symbol']?.toString() ?? 'BTC').trim().toUpperCase();
    _assetTitle = c['name']?.toString() ?? 'Bitcoin';
    final paid = _ticker == 'LTC' || _ticker == 'XMR';
    _tierKind = c['coinType']?.toString() ?? (paid ? 'premium' : 'free');
    _unlocked = paid
        ? ((c['isUnlocked'] == true) || HttpGateway.isAssetUnlocked(_ticker))
        : true;
    _unlockCost = (c['unlockPrice'] is num)
        ? (c['unlockPrice'] as num).toDouble()
        : (_ticker == 'LTC' ? 9.99 : (_ticker == 'XMR' ? 14.99 : 0.0));
    _pointsRatio = (c['pointsPerUnit'] is num)
        ? (c['pointsPerUnit'] as num).toDouble()
        : _defaultRatio(_ticker);
    final num spd = c['basePointsPerHour'] ?? c['baseSpeed'] ?? 36.0;
    _baseHashSpeed = spd.toDouble();
    final num bal = c['coinBalance'] ?? c['earningPoints'] ?? c['totalPoint'] ?? 0;
    _minedBalance = bal.toDouble();
    _serverCycleUsd = (c['cycleYieldUsd'] is num) ? (c['cycleYieldUsd'] as num).toDouble() : null;
    _connectedUnits = (c['machines'] is List) ? (c['machines'] as List) : const [];

    final now = DateTime.now();
    DateTime? bEnd;
    if (c['boostEndTime'] != null) {
      try {
        bEnd = DateTime.parse(c['boostEndTime'].toString());
      } catch (_) {}
    }
    _boostFinishAt = bEnd;
    _boostRunning = (c['isBoostActive'] == true) && bEnd != null && bEnd.isAfter(now);
    _autoMineActive = _unlocked && (c['isAutoMine'] == true);
    _effectiveSpeed = _boostRunning ? (_baseHashSpeed * 2.0) : _baseHashSpeed;
    if (_boostRunning && bEnd != null) {
      final bd = bEnd.difference(now);
      _boostCountdown =
          "${bd.inMinutes.toString().padLeft(2, '0')}:${(bd.inSeconds % 60).toString().padLeft(2, '0')}";
    } else {
      _boostCountdown = "01:00:00";
    }

    DateTime? end;
    if (c['miningEndTime'] != null) {
      try {
        end = DateTime.parse(c['miningEndTime'].toString());
      } catch (_) {}
    }
    _cycleFinishAt = end;
    _cycleRunning = _unlocked && (c['isMiningActive'] == true) && end != null && end.isAfter(now);
    if (_cycleRunning && end != null) {
      final d = end.difference(now);
      _cycleCountdown =
          "${d.inHours.toString().padLeft(2, '0')}:${(d.inMinutes % 60).toString().padLeft(2, '0')}:${(d.inSeconds % 60).toString().padLeft(2, '0')}";
      _cycleProgress = ((43200 - d.inSeconds) / 43200).clamp(0.02, 1.0);
    } else {
      _cycleCountdown = "12:00:00";
      _cycleProgress = 0.0;
    }

    _onlineUnits = _cycleRunning
        ? ((c['activeMachines'] is num)
            ? (c['activeMachines'] as num).toInt()
            : ((c['activeMachinesCount'] is num) ? (c['activeMachinesCount'] as num).toInt() : 1))
        : 0;
  }

  void _hydrateFromMemo(Map<String, dynamic> data) {
    final memoSym = (data['coinSymbol'] ?? data['symbol'] ?? '').toString().trim().toUpperCase();
    if (memoSym.isNotEmpty && memoSym != _ticker.toUpperCase()) {
      return;
    }

    _connectedUnits = (data['machines'] is List) ? (data['machines'] as List) : const [];
    if (data['coinBasePoint'] is num) {
      _baseHashSpeed = (data['coinBasePoint'] as num).toDouble();
    } else if (data['basePointsPerHour'] is num) {
      _baseHashSpeed = (data['basePointsPerHour'] as num).toDouble();
    }
    if (data['totalPoint'] is num) {
      _minedBalance = (data['totalPoint'] as num).toDouble();
    } else if (data['coinBalance'] is num) {
      _minedBalance = (data['coinBalance'] as num).toDouble();
    } else if (data['earningPoints'] is num) {
      _minedBalance = (data['earningPoints'] as num).toDouble();
    }
    if (data['cycleYieldUsd'] is num) {
      _serverCycleUsd = (data['cycleYieldUsd'] as num).toDouble();
    }
    if (data['isAutoMine'] != null) {
      _autoMineActive = _unlocked && (data['isAutoMine'] == true);
    }

    final now = DateTime.now();
    DateTime? end;
    if (data['miningEndTime'] != null) {
      try {
        end = DateTime.parse(data['miningEndTime'].toString());
      } catch (_) {}
    }
    _cycleFinishAt = end;
    final active = data['isActive'] == true || data['isMiningActive'] == true;
    _cycleRunning = _unlocked && active && end != null && end.isAfter(now);
    if (_cycleRunning && end != null) {
      final d = end.difference(now);
      _cycleCountdown =
          "${d.inHours.toString().padLeft(2, '0')}:${(d.inMinutes % 60).toString().padLeft(2, '0')}:${(d.inSeconds % 60).toString().padLeft(2, '0')}";
      _cycleProgress = ((43200 - d.inSeconds) / 43200).clamp(0.02, 1.0);
    } else {
      _cycleCountdown = "12:00:00";
      _cycleProgress = 0.0;
    }

    DateTime? bEnd;
    if (data['boostEndTime'] != null) {
      try {
        bEnd = DateTime.parse(data['boostEndTime'].toString());
      } catch (_) {}
    }
    _boostFinishAt = bEnd;
    _boostRunning = bEnd != null && bEnd.isAfter(now);
    _effectiveSpeed = _boostRunning ? (_baseHashSpeed * 2.0) : _baseHashSpeed;
    if (_boostRunning && bEnd != null) {
      final bd = bEnd.difference(now);
      _boostCountdown =
          "${bd.inMinutes.toString().padLeft(2, '0')}:${(bd.inSeconds % 60).toString().padLeft(2, '0')}";
    } else {
      _boostCountdown = "01:00:00";
    }

    _onlineUnits = _cycleRunning
        ? ((data['activeMachinesCount'] is num)
            ? (data['activeMachinesCount'] as num).toInt()
            : ((data['activeMachines'] is num) ? (data['activeMachines'] as num).toInt() : 1))
        : 0;
  }

  Future<void> _loadCycleTelemetry(
    String id, {
    String? targetSymbol,
    bool silent = false,
    bool bypassCache = false,
  }) async {
    if (widget.isGuest) return;
    final reqSym = (targetSymbol ?? _ticker).trim().toUpperCase();
    final int seq = ++_telemetrySeq;

    if ((!_serverCoinsLoaded || id.startsWith('mc_')) && !_refreshInFlight) {
      unawaited(_refreshDashboard(silent: true));
    }

    try {
      final payload = <String, dynamic>{
        if (id.isNotEmpty && !id.startsWith('mc_')) 'coinId': id,
        if (reqSym.isNotEmpty) 'coinSymbol': reqSym,
      };
      final res = await HttpGateway.postJson(
        EndpointRegistry.cycleTelemetry,
        payload: payload,
        authenticated: true,
        notifyOnError: false,
        bypassCache: bypassCache,
      );

      if (res != null && res['data'] is Map) {
        final data = Map<String, dynamic>.from(res['data'] as Map);
        final resSym = (data['coinSymbol'] ?? data['symbol'] ?? '').toString().trim().toUpperCase();
        final resId = (data['coinId'] ?? data['_id'] ?? '').toString().trim();

        // Only cache and update the exact coin returned by the server — NEVER let a
        // response for coin A overwrite coin B's memo or asset entry.
        if (resSym.isNotEmpty) {
          _cycleMemo[resSym] = data;

          for (final item in _assetList) {
            if (item is Map) {
              final iSym = (item['symbol'] ?? '').toString().trim().toUpperCase();
              if (iSym == resSym) {
                if (resId.isNotEmpty &&
                    ((item['_id'] ?? '').toString().isEmpty ||
                        (item['_id'] ?? '').toString().startsWith('mc_'))) {
                  item['_id'] = resId;
                  item['coinId'] = resId;
                }
                item['isMiningActive'] = data['isActive'] == true;
                item['miningEndTime'] = data['miningEndTime'];
                item['boostEndTime'] = data['boostEndTime'];
                item['isBoostActive'] = data['boostEndTime'] != null;
                item['basePointsPerHour'] =
                    data['coinBasePoint'] ?? data['basePointsPerHour'] ?? item['basePointsPerHour'];
                final bal = data['totalPoint'] ?? data['userCoinBalance'] ?? 0.0;
                item['coinBalance'] = bal;
                item['totalPoint'] = bal;
                item['earningPoints'] = bal;
                item['activeMachines'] = data['isActive'] == true
                    ? (data['activeMachinesCount'] ?? data['activeMachines'] ?? 1)
                    : 0;
                item['cycleYieldUsd'] = data['cycleYieldUsd'];
                if (data['isAutoMine'] != null) {
                  item['isAutoMine'] = data['isAutoMine'] == true;
                }
                break;
              }
            }
          }
        }

        final activeSym = _ticker.trim().toUpperCase();
        final bool symbolMatches =
            resSym.isNotEmpty ? (resSym == activeSym) : (reqSym == activeSym);
        if (!mounted || seq != _telemetrySeq || !symbolMatches) {
          return;
        }

        final active = data['isActive'] == true;
        final num pts = data['totalPoint'] ?? data['userCoinBalance'] ?? 0.0;
        final kind = (data['coinType'] ?? _tierKind).toString().toLowerCase();
        final paid = kind.isNotEmpty ? kind == 'premium' : (activeSym == 'LTC' || activeSym == 'XMR');
        bool nextUnlocked = _unlocked;
        if (data['isUnlocked'] != null) {
          if (paid) {
            nextUnlocked = data['isUnlocked'] == true;
            if (nextUnlocked) {
              HttpGateway.unlockedAssets.add(activeSym);
              unawaited(SessionStore.addUnlockedAsset(activeSym));
            } else {
              HttpGateway.unlockedAssets.remove(activeSym);
              unawaited(SessionStore.removeUnlockedAsset(activeSym));
            }
          } else {
            nextUnlocked = true;
          }
        }

        final num unitsCount = data['activeMachinesCount'] ?? data['activeMachines'] ?? 0;

        DateTime? end;
        if (data['miningEndTime'] != null) {
          try {
            end = DateTime.parse(data['miningEndTime'].toString());
          } catch (_) {}
        }
        DateTime? bEnd;
        if (data['boostEndTime'] != null) {
          try {
            bEnd = DateTime.parse(data['boostEndTime'].toString());
          } catch (_) {}
        }

        final now = DateTime.now();
        final miningNow = nextUnlocked && active && end != null && end.isAfter(now);
        final boostedNow = bEnd != null && bEnd.isAfter(now);
        final num srvBase = data['coinBasePoint'] ?? data['basePointsPerHour'] ?? _baseHashSpeed;
        final combinedBase = srvBase.toDouble();

        if (!mounted || seq != _telemetrySeq || activeSym != _ticker.trim().toUpperCase()) {
          return;
        }

        setState(() {
          if (resId.isNotEmpty && (_activeCoinId.isEmpty || _activeCoinId.startsWith('mc_'))) {
            _activeCoinId = resId;
          }
          _unlocked = nextUnlocked;
          if (data['isAutoMine'] != null) {
            _autoMineActive = nextUnlocked && (data['isAutoMine'] == true);
          }
          if (data['pointsPerUnit'] is num) {
            _pointsRatio = (data['pointsPerUnit'] as num).toDouble();
          }
          if (data['unlockPrice'] is num) {
            _unlockCost = (data['unlockPrice'] as num).toDouble();
          }
          if (data['cycleYieldUsd'] is num) {
            _serverCycleUsd = (data['cycleYieldUsd'] as num).toDouble();
          }
          _baseHashSpeed = combinedBase;
          _effectiveSpeed = boostedNow ? (combinedBase * 2.0) : combinedBase;
          _minedBalance = pts.toDouble();
          _cycleRunning = miningNow;
          _cycleFinishAt = end;
          _boostFinishAt = bEnd;
          _boostRunning = boostedNow;
          _onlineUnits = miningNow ? unitsCount.toInt() : 0;
          _connectedUnits = (data['machines'] is List) ? (data['machines'] as List) : const [];

          if (miningNow && end != null) {
            final d = end.difference(now);
            _cycleCountdown =
                "${d.inHours.toString().padLeft(2, '0')}:${(d.inMinutes % 60).toString().padLeft(2, '0')}:${(d.inSeconds % 60).toString().padLeft(2, '0')}";
            _cycleProgress = ((43200 - d.inSeconds) / 43200).clamp(0.02, 1.0);
          } else {
            _cycleCountdown = "12:00:00";
            _cycleProgress = 0.0;
          }
          if (boostedNow && bEnd != null) {
            final bd = bEnd.difference(now);
            _boostCountdown =
                "${bd.inMinutes.toString().padLeft(2, '0')}:${(bd.inSeconds % 60).toString().padLeft(2, '0')}";
          } else {
            _boostCountdown = "01:00:00";
          }
        });
      }
    } catch (_) {}
  }

  void _selectCoinTab(int index) {
    if (index < 0 || index >= _assetList.length || index == _selectedIdx) return;
    HapticFeedback.selectionClick();
    unawaited(SessionStore.markAchievementUnlocked('multi_asset_operator'));
    AdsCoordinator.shared.registerActionTap(
      context: context,
      placement: 'coin_switch',
      onContinue: () {
        if (!mounted || index < 0 || index >= _assetList.length) return;
        // Invalidate any in-flight cycle telemetry request for the previous coin immediately.
        _telemetrySeq++;
        setState(() {
          _selectedIdx = index;
          final item = _assetList[index];
          _selectAssetMeta(item);
          final memo = _cycleMemo[_ticker.toUpperCase()];
          if (memo != null) _hydrateFromMemo(memo);
        });
        TelemetryTracker.shared.recordAssetSwitch(_ticker);
        unawaited(
          _loadCycleTelemetry(
            _activeCoinId,
            targetSymbol: _ticker,
            silent: true,
            bypassCache: true,
          ),
        );
      },
    );
  }

  Future<void> _unlockPaidAsset() async {
    final sym = _ticker.toUpperCase();
    if (widget.isGuest) {
      await showSignInRequiredDialog(
        context,
        actionTitle: 'Sign In to Unlock $sym',
        actionMessage:
            'Sign in or create a free MultiCoin account to unlock $_assetTitle ($sym) and keep your cloud hardware synced.',
        icon: Icons.lock_open_rounded,
        onSignIn: widget.onRequireSignIn,
      );
      return;
    }
    if (sym == 'BTC' || sym == 'USDT' || sym == 'ETH') return;
    if (!AdsCoordinator.shared.plansInStock) {
      await AdsCoordinator.showOutOfStockDialog(context);
      return;
    }
    final sku = 'unlock_coin_${sym.toLowerCase()}';

    final bought = await BillingController.shared.checkoutSku(sku);
    final bool restoredExisting = !bought && BillingController.shared.alreadyOwnedLastAttempt;
    if (!bought && !restoredExisting) {
      final err = BillingController.shared.lastFailureText;
      if (err != null && err.isNotEmpty) HttpGateway.showNotice(err);
      return;
    }
    if (!mounted) return;

    final txId = BillingController.shared.recentOrderId;
    final res = await HttpGateway.postJson(
      EndpointRegistry.unlockAsset,
      payload: {
        if (_activeCoinId.isNotEmpty && !_activeCoinId.startsWith('mc_')) 'coinId': _activeCoinId,
        'coinSymbol': sym,
        if (restoredExisting) 'isSync': true,
        if (txId != null && txId.isNotEmpty) 'transactionId': txId,
      },
      authenticated: true,
      notifyOnError: false,
    );

    if (res == null || res['ResponseCode'] != 1) {
      BillingController.shared.discardPendingMetrics();
      HttpGateway.showNotice(
        (res?['ResponseMsg'] ??
                res?['ResponseMessage'] ??
                res?['message'] ??
                'Unlock verification failed. Please check your connection and try again.')
            .toString(),
      );
      return;
    }

    final data = res['data'] is Map ? res['data'] as Map : null;
    await BillingController.shared.flushVerifiedPurchaseMetrics(
      isSandbox: data?['isSandbox'] == true,
      confirmedOrderId: data?['transactionId']?.toString(),
    );

    await HttpGateway.unlockAssetLocally(sym);
    TelemetryTracker.shared.recordAssetUnlocked(
      asset: sym,
      price: _unlockCost > 0 ? _unlockCost : 9.99,
      currency: BillingController.shared.currencyCode.value,
    );

    if (!mounted) return;
    setState(() {
      _unlocked = true;
      if (_selectedIdx < _assetList.length && _assetList[_selectedIdx] is Map) {
        _assetList[_selectedIdx]['isUnlocked'] = true;
      }
    });
    HttpGateway.showNotice(
      restoredExisting
          ? "$sym restored from ${BrandCopy.storePlatformName}!"
          : "$_assetTitle ($sym) unlocked!",
      positive: true,
    );
    _loadCycleTelemetry(_activeCoinId, targetSymbol: _ticker, silent: true, bypassCache: true);
  }

  Future<void> _launchCycle() async {
    HapticFeedback.mediumImpact();
    if (widget.isGuest) {
      await showSignInRequiredDialog(
        context,
        actionTitle: 'Sign In to Start $_ticker Mining',
        actionMessage:
            'Sign in or create a free MultiCoin account to launch a 12-hour $_assetTitle cloud cycle and track your live progress.',
        icon: Icons.bolt_rounded,
        onSignIn: widget.onRequireSignIn,
      );
      return;
    }
    if (!_unlocked) {
      await _unlockPaidAsset();
      return;
    }
    if (_cycleRunning) {
      HttpGateway.showNotice(FeedbackCopy.cycleAlreadyRunning);
      return;
    }

    await AdsCoordinator.shared.runCycleStartSponsorAd(
      context: context,
      ticker: _ticker,
      onRewardGranted: () async {
        final res = await HttpGateway.postJson(
          EndpointRegistry.initiateCycle,
          payload: {
            if (_activeCoinId.isNotEmpty && !_activeCoinId.startsWith('mc_')) 'coinId': _activeCoinId,
            'coinSymbol': _ticker,
          },
          authenticated: true,
        );
        if (!mounted) return;
        if (res != null && res['ResponseCode'] == 1) {
          unawaited(SessionStore.markAchievementUnlocked('first_ignition'));
          HttpGateway.showNotice(FeedbackCopy.cycleStartedOk, positive: true);
          TelemetryTracker.shared.recordCycleStart(asset: _ticker, speed: _effectiveSpeed);
          final finish = DateTime.now().add(const Duration(hours: 12));
          setState(() {
            _cycleRunning = true;
            _cycleFinishAt = finish;
            _cycleCountdown = "11:59:59";
            _cycleProgress = 0.04;
          });
          _loadCycleTelemetry(_activeCoinId, targetSymbol: _ticker, silent: true, bypassCache: true);
          widget.onSyncRequested();
          await Future<void>.delayed(const Duration(milliseconds: 250));
          if (!mounted) return;
          await _maybeRepromptNotificationOnStartMining();
        }
      },
    );
  }

  Future<void> _activateTurbo() async {
    HapticFeedback.mediumImpact();
    if (widget.isGuest) {
      await showSignInRequiredDialog(
        context,
        actionTitle: 'Sign In for 2x Turbo Boost',
        actionMessage:
            'Sign in or create a free MultiCoin account to activate a 2x $_ticker Turbo Speed Boost on your cloud mining session.',
        icon: Icons.flash_on_rounded,
        onSignIn: widget.onRequireSignIn,
      );
      return;
    }
    if (!_unlocked) {
      await _unlockPaidAsset();
      return;
    }
    final now = DateTime.now();
    final runningNow =
        _cycleRunning && _cycleFinishAt != null && _cycleFinishAt!.isAfter(now);
    if (!runningNow) {
      HttpGateway.showNotice("Start mining $_ticker first before activating 2x Turbo.");
      return;
    }
    if (_boostRunning && _boostFinishAt != null && _boostFinishAt!.isAfter(now)) {
      HttpGateway.showNotice("2x Turbo already active ($_boostCountdown left)!");
      return;
    }

    // iOS Guideline 5.6.1 Compliant: NEVER gate or manipulate rating before boost.
    // Request Apple's native StoreKit review prompt ONCE *after* boost ad is watched & active.
    await AdsCoordinator.shared.runTurboBoostSponsorAd(
      context: context,
      ticker: _ticker,
      onRewardGranted: () async {
        final res = await HttpGateway.postJson(
          EndpointRegistry.triggerBoost,
          payload: {
            if (_activeCoinId.isNotEmpty && !_activeCoinId.startsWith('mc_')) 'coinId': _activeCoinId,
            'coinSymbol': _ticker,
            'multiplier': 2,
            'durationMinutes': 60,
          },
          authenticated: true,
        );
        if (!mounted) return;
        if (res != null && res['ResponseCode'] == 1) {
          unawaited(SessionStore.markAchievementUnlocked('turbo_overclocker'));
          HttpGateway.showNotice(FeedbackCopy.boostActivatedOk, positive: true);
          TelemetryTracker.shared.recordTurboBoost(asset: _ticker, factor: 2.0);
          final end = DateTime.now().add(const Duration(hours: 1));
          setState(() {
            final wasBoosted = _boostRunning;
            _boostRunning = true;
            _effectiveSpeed = _baseHashSpeed * 2.0;
            if (!wasBoosted && _serverCycleUsd != null) {
              _serverCycleUsd = double.parse((_serverCycleUsd! * 2.0).toStringAsFixed(2));
            }
            _boostFinishAt = end;
            _boostCountdown = "59:59";
          });
          _loadCycleTelemetry(_activeCoinId, targetSymbol: _ticker, silent: true, bypassCache: true);
          await Future<void>.delayed(const Duration(milliseconds: 600));
          if (!mounted) return;
          unawaited(BoostReviewDialog.requestPostBoostNativeReview(ticker: _ticker));
        }
      },
    );
  }

  Future<void> _openAutoMiner() async {
    if (widget.isGuest) {
      await showSignInRequiredDialog(
        context,
        actionTitle: 'Sign In for 24/7 Auto Miner',
        actionMessage:
            'Sign in or create a free MultiCoin account to activate 24/7 $_ticker Auto Miner and keep your 12-hour cycles running nonstop.',
        icon: Icons.all_inclusive_rounded,
        onSignIn: widget.onRequireSignIn,
      );
      return;
    }
    if (!_unlocked) {
      await _launchCycle();
      return;
    }
    if (_autoMineActive) return;

    final result = await showAutoMinerSheet(
      context,
      coinId: _activeCoinId,
      coinTicker: _ticker,
      coinName: _assetTitle,
      hashSpeed: _baseHashSpeed,
      estCycleUsd: _estCycleUsd,
    );

    if (result != null && mounted) {
      final sym = _ticker.toUpperCase();
      DateTime? end;
      if (result['miningEndTime'] != null) {
        try {
          end = DateTime.parse(result['miningEndTime'].toString());
        } catch (_) {}
      }
      end ??= DateTime.now().add(const Duration(hours: 12));

      setState(() {
        _autoMineActive = true;
        _cycleRunning = true;
        _cycleFinishAt = end;
        final d = end!.difference(DateTime.now());
        if (!d.isNegative) {
          _cycleCountdown =
              "${d.inHours.toString().padLeft(2, '0')}:${(d.inMinutes % 60).toString().padLeft(2, '0')}:${(d.inSeconds % 60).toString().padLeft(2, '0')}";
          _cycleProgress = ((43200 - d.inSeconds) / 43200).clamp(0.02, 1.0);
        }
        if (result['currentSpeed'] is num) {
          _baseHashSpeed = (result['currentSpeed'] as num).toDouble();
          _effectiveSpeed = _boostRunning ? (_baseHashSpeed * 2.0) : _baseHashSpeed;
        }
        for (final item in _assetList) {
          if (item is Map && (item['symbol'] ?? '').toString().trim().toUpperCase() == sym) {
            item['isAutoMine'] = true;
            item['isMiningActive'] = true;
            item['miningEndTime'] = end.toIso8601String();
            break;
          }
        }
        final memo = _cycleMemo[sym];
        if (memo != null) {
          memo['isAutoMine'] = true;
          memo['isActive'] = true;
          memo['isMiningActive'] = true;
          memo['miningEndTime'] = end.toIso8601String();
        }
      });
      widget.onSyncRequested();
      unawaited(
        _loadCycleTelemetry(
          _activeCoinId,
          targetSymbol: _ticker,
          silent: true,
          bypassCache: true,
        ),
      );
    }
  }

  Color _coinAccent(String symbol) {
    switch (symbol.toUpperCase()) {
      case 'BTC':
        return PaletteTokens.solarOrange;
      case 'USDT':
        return PaletteTokens.mintJade;
      case 'ETH':
        return PaletteTokens.brandIndigo;
      case 'LTC':
        return const Color(0xFF0284C7);
      case 'XMR':
        return const Color(0xFFD97706);
      default:
        return PaletteTokens.brandViolet;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_initialBusy && _assetList.isEmpty) {
      return const Center(
        child: CircularProgressIndicator(color: PaletteTokens.brandViolet),
      );
    }

    final formattedUnlock = BillingController.shared.displayPrice(
      (_unlockCost > 0 ? _unlockCost : 9.99).toStringAsFixed(2),
      sku: 'unlock_coin_${_ticker.toLowerCase()}',
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final isTablet = ResponsiveLayout.isTabletWidth(constraints.maxWidth);

        final leftColumnWidgets = <Widget>[
          if (widget.isGuest) ...[
            SurfacePanel(
              fillColor: PaletteTokens.violetTint,
              strokeColor: PaletteTokens.brandViolet.withValues(alpha: 0.35),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              child: Row(
                children: [
                  const Icon(Icons.explore_rounded, color: PaletteTokens.brandViolet, size: 20),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      "Guest Explorer Mode — sign in anytime to sync 12h cloud cycles.",
                      style: TextStyle(
                        color: PaletteTokens.inkPrimary,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  GestureDetector(
                    onTap: widget.onRequireSignIn,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        gradient: PaletteTokens.brandGradient,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Text(
                        "Sign In",
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],

          // 1. Flagship Quantum Reactor Hero Console
          MiningReactorPanel(
            hashSpeed: _effectiveSpeed,
            cycleRunning: _cycleRunning,
            assetLocked: !_unlocked,
            unlockCostUsd: _unlockCost,
            unlockCostDisplay: formattedUnlock,
            countdownLabel: _cycleCountdown,
            assetTicker: _ticker,
            assetName: _assetTitle,
            estCycleUsd: _estCycleUsd,
            progressFraction: _cycleProgress,
            boostRunning: _boostRunning,
            autoMineActive: _autoMineActive,
            onCoreTap: _launchCycle,
            tabVisible: widget.tabActive,
          ),
          const SizedBox(height: 14),

          // 2. Primary Action Controls (Start / Unlock + 2x Turbo)
          Row(
            children: [
              Expanded(
                child: GradientCtaButton(
                  height: 48,
                  label: !_unlocked
                      ? "Unlock $_ticker ($formattedUnlock)"
                      : (_cycleRunning
                          ? (_autoMineActive ? "Autopilot Active" : "Cycle Active")
                          : "Start Mining"),
                  leadingIcon: !_unlocked
                      ? Icons.lock_open_rounded
                      : (_cycleRunning
                          ? (_autoMineActive
                              ? Icons.all_inclusive_rounded
                              : Icons.check_circle_rounded)
                          : Icons.play_arrow_rounded),
                  fillGradient: !_unlocked
                      ? PaletteTokens.solarGradient
                      : (_cycleRunning ? PaletteTokens.jadeGradient : PaletteTokens.brandGradient),
                  onPressed: _launchCycle,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: GradientCtaButton(
                  height: 48,
                  label: _boostRunning ? "2x ($_boostCountdown)" : "2x Turbo",
                  leadingIcon: Icons.flash_on_rounded,
                  fillGradient: _boostRunning
                      ? PaletteTokens.jadeGradient
                      : PaletteTokens.solarGradient,
                  onPressed: _activateTurbo,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // 2B. Flagship 24/7 Auto Miner Command Card (per coin)
          AutoMinerBannerCard(
            coinTicker: _ticker,
            coinName: _assetTitle,
            coinUnlocked: _unlocked,
            autoMineActive: _autoMineActive,
            estCycleUsd: _estCycleUsd,
            tabVisible: widget.tabActive,
            onTap: _openAutoMiner,
          ),
          const SizedBox(height: 16),

          // 3. Asset Balance Banner Card
          SurfacePanel(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              children: [
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    color: _coinAccent(_ticker).withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    _ticker,
                    style: TextStyle(
                      color: _coinAccent(_ticker),
                      fontWeight: FontWeight.w900,
                      fontSize: 12,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        "$_assetTitle Live Balance",
                        style: const TextStyle(
                          color: PaletteTokens.inkSecondary,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          "${_minedBalance.toStringAsFixed(8)} $_ticker",
                          style: const TextStyle(
                            color: PaletteTokens.inkPrimary,
                            fontSize: 20,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
        ];

        final rightColumnWidgets = <Widget>[

            // 4. Square-Rounded Coin Selector Strip
            const Padding(
              padding: EdgeInsets.only(left: 2, bottom: 8),
              child: Text(
                "SELECT CRYPTO ASSET",
                style: TextStyle(
                  color: PaletteTokens.inkMuted,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.9,
                ),
              ),
            ),
            SizedBox(
              height: 108,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _assetList.length,
                separatorBuilder: (_, _) => const SizedBox(width: 10),
                itemBuilder: (_, idx) {
                  final item = _assetList[idx];
                  final selected = idx == _selectedIdx;
                  final sym = item['symbol']?.toString() ?? 'BTC';
                  final name = item['name']?.toString() ?? 'Bitcoin';
                  final paid = (item['coinType']?.toString() == 'premium') ||
                      sym == 'LTC' ||
                      sym == 'XMR';
                  final open = HttpGateway.isAssetUnlocked(sym) ||
                      (item['isUnlocked'] == null ? !paid : item['isUnlocked'] == true);
                  final hasAuto = open && item['isAutoMine'] == true;
                  final tint = _coinAccent(sym);

                  return GestureDetector(
                    onTap: () => _selectCoinTab(idx),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      width: 88,
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                      decoration: BoxDecoration(
                        color: selected ? PaletteTokens.violetTint : PaletteTokens.card,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                          color: selected
                              ? PaletteTokens.brandViolet
                              : (hasAuto
                                  ? PaletteTokens.mintJade.withValues(alpha: 0.6)
                                  : (!open
                                      ? PaletteTokens.solarOrange.withValues(alpha: 0.45)
                                      : PaletteTokens.outline)),
                          width: selected ? 1.8 : 1.0,
                        ),
                      ),
                      child: Stack(
                        children: [
                          if (hasAuto)
                            Positioned(
                              top: 0,
                              right: 0,
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                                decoration: BoxDecoration(
                                  color: PaletteTokens.mintJade,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: const Text(
                                  '∞',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 9,
                                    fontWeight: FontWeight.w900,
                                    height: 1.0,
                                  ),
                                ),
                              ),
                            ),
                          Center(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Container(
                                  width: 30,
                                  height: 30,
                                  decoration: BoxDecoration(
                                    color: !open
                                        ? PaletteTokens.orangeTint
                                        : tint.withValues(alpha: 0.14),
                                    shape: BoxShape.circle,
                                  ),
                                  alignment: Alignment.center,
                                  child: !open
                                      ? const Icon(Icons.lock_rounded,
                                          size: 14, color: PaletteTokens.solarOrange)
                                      : Text(
                                          sym.isNotEmpty ? sym[0] : 'C',
                                          style: TextStyle(
                                            color: tint,
                                            fontWeight: FontWeight.w900,
                                            fontSize: 13,
                                          ),
                                        ),
                                ),
                                const SizedBox(height: 5),
                                Text(
                                  sym,
                                  style: TextStyle(
                                    color: selected
                                        ? PaletteTokens.brandViolet
                                        : PaletteTokens.inkPrimary,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 12,
                                  ),
                                ),
                                Text(
                                  !open ? "PRO" : (hasAuto ? "AUTO 24/7" : name),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: !open
                                        ? PaletteTokens.solarOrange
                                        : (hasAuto
                                            ? PaletteTokens.mintJade
                                            : PaletteTokens.inkMuted),
                                    fontSize: 9,
                                    fontWeight: (!open || hasAuto)
                                        ? FontWeight.w800
                                        : FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),

            // Locked Coin Banner
            if (!_unlocked) ...[
              const SizedBox(height: 14),
              SurfacePanel(
                fillColor: PaletteTokens.orangeTint,
                strokeColor: PaletteTokens.solarOrange.withValues(alpha: 0.45),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.lock_rounded,
                            color: PaletteTokens.solarOrange, size: 18),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            "$_assetTitle ($_ticker) • Pro Asset",
                            style: const TextStyle(
                              color: PaletteTokens.inkPrimary,
                              fontWeight: FontWeight.w800,
                              fontSize: 13.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      "Unlock $_ticker once for $formattedUnlock to activate cloud mining and high-yield $_ticker hardware.",
                      style: const TextStyle(
                        color: PaletteTokens.inkSecondary,
                        fontSize: 12,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 12),
                    GradientCtaButton(
                      height: 42,
                      label: "Unlock $_ticker • $formattedUnlock",
                      leadingIcon: Icons.lock_open_rounded,
                      fillGradient: PaletteTokens.solarGradient,
                      onPressed: _unlockPaidAsset,
                    ),
                  ],
                ),
              ),
            ],

            const SizedBox(height: 16),

            // 5. 2x2 Bento Telemetry Grid
            ValueListenableBuilder<bool>(
              valueListenable: AdsCoordinator.showUsdEstimatesNotifier,
              builder: (context, showUsd, _) {
                return Row(
                  children: [
                    Expanded(
                      child: _bentoMetric(
                        icon: Icons.dns_rounded,
                        tint: PaletteTokens.brandViolet,
                        label: "Active Units",
                        value: _cycleRunning ? "$_onlineUnits Online" : "Standby",
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: showUsd
                          ? _bentoMetric(
                              icon: Icons.payments_outlined,
                              tint: PaletteTokens.mintJade,
                              label: "Est. 12h Yield",
                              value: "~\$${_estCycleUsd.toStringAsFixed(2)} USDT",
                            )
                          : _bentoMetric(
                              icon: Icons.schedule_rounded,
                              tint: PaletteTokens.mintJade,
                              label: "Cycle Duration",
                              value: _autoMineActive ? "24/7 Auto Loop" : "12h Cloud Run",
                            ),
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _bentoMetric(
                    icon: Icons.flash_on_rounded,
                    tint: PaletteTokens.solarOrange,
                    label: "2x Turbo Status",
                    value: _boostRunning ? _boostCountdown : "Ready (1h)",
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _bentoMetric(
                    icon: Icons.speed_rounded,
                    tint: PaletteTokens.brandIndigo,
                    label: "Base Hashrate",
                    value: "${_baseHashSpeed.toStringAsFixed(0)} TH/s",
                  ),
                ),
              ],
            ),

            // 5B. 7-Day Fleet Analytics, Efficiency Telemetry & Milestones (iOS Unique Feature)
            ValueListenableBuilder<bool>(
              valueListenable: AdsCoordinator.showFleetAnalyticsNotifier,
              builder: (context, showAnalytics, _) {
                if (!showAnalytics) return const SizedBox.shrink();
                return Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: FleetAnalyticsCard(
                    activeTicker: _ticker,
                    effectiveSpeed: _effectiveSpeed,
                    cycleRunning: _cycleRunning,
                    boostRunning: _boostRunning,
                    onlineUnits: _onlineUnits,
                    assetList: _assetList,
                    onOpenCloudNodes: widget.onOpenIntelTab,
                  ),
                );
              },
            ),

            // 6. Connected Cloud Units
            if (_connectedUnits.isNotEmpty) ...[
              const SizedBox(height: 16),
              SurfacePanel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      "CONNECTED CLOUD UNITS",
                      style: TextStyle(
                        color: PaletteTokens.inkMuted,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.8,
                      ),
                    ),
                    const SizedBox(height: 10),
                    ..._connectedUnits.map((unit) {
                      final title =
                          formatBrandSafeRigName(unit['name']?.toString() ?? 'Cloud Node');
                      final spd = unit['basePointsPerHour'] ?? 36;
                      final live = _cycleRunning && unit['isActive'] == true;
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 5),
                        child: Row(
                          children: [
                            Icon(
                              Icons.memory_rounded,
                              size: 16,
                              color: live ? PaletteTokens.mintJade : PaletteTokens.inkMuted,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: PaletteTokens.inkPrimary,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            Container(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: live
                                    ? PaletteTokens.jadeTint
                                    : PaletteTokens.surfaceTint,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                live ? "$spd TH/s • LIVE" : "$spd TH/s • IDLE",
                                style: TextStyle(
                                  color: live
                                      ? PaletteTokens.mintJade
                                      : PaletteTokens.inkSecondary,
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    }),
                  ],
                ),
              ),
            ],

            const SizedBox(height: 10),
            const FeedNativeAdCard(pageKey: 'mining'),
        ];

        return ResponsiveCenterBox(
          maxWidth: 1080,
          child: RefreshIndicator(
            onRefresh: () async {
              _suppressNextGlobalSync = true;
              HttpGateway.broadcastStateRefresh();
              await _refreshDashboard(bypassCache: true);
            },
            color: PaletteTokens.brandViolet,
            child: SingleChildScrollView(
              physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
              child: isTablet
                  ? Row(
                      key: const Key('mining_hub_tablet_layout'),
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          flex: 5,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: leftColumnWidgets,
                          ),
                        ),
                        const SizedBox(width: 18),
                        Expanded(
                          flex: 5,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: rightColumnWidgets,
                          ),
                        ),
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ...leftColumnWidgets,
                        ...rightColumnWidgets,
                      ],
                    ),
            ),
          ),
        );
      },
    );
  }

  Widget _bentoMetric({
    required IconData icon,
    required Color tint,
    required String label,
    required String value,
  }) {
    return SurfacePanel(
      padding: const EdgeInsets.all(14),
      radius: 18,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: tint.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: tint, size: 17),
          ),
          const SizedBox(height: 10),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: PaletteTokens.inkMuted,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: const TextStyle(
                color: PaletteTokens.inkPrimary,
                fontSize: 15,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
