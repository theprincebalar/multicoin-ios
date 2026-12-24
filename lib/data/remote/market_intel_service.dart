import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'endpoint_registry.dart';

class MarketCoinQuote {
  final String symbol;
  final String name;
  final double priceUsd;
  final double change24hPct;
  final double high24h;
  final double low24h;
  final List<double> sparkline7d;

  const MarketCoinQuote({
    required this.symbol,
    required this.name,
    required this.priceUsd,
    required this.change24hPct,
    required this.high24h,
    required this.low24h,
    required this.sparkline7d,
  });
}

class BitcoinNetworkStats {
  final int blockHeight;
  final double networkHashrateEhs;
  final double difficultyProgressPct;
  final double difficultyChangeEstPct;
  final int remainingBlocksToRetarget;
  final int fastFeeSatVb;
  final int mediumFeeSatVb;
  final int economyFeeSatVb;
  final bool isLive;

  const BitcoinNetworkStats({
    required this.blockHeight,
    required this.networkHashrateEhs,
    required this.difficultyProgressPct,
    required this.difficultyChangeEstPct,
    required this.remainingBlocksToRetarget,
    required this.fastFeeSatVb,
    required this.mediumFeeSatVb,
    required this.economyFeeSatVb,
    required this.isLive,
  });

  /// Next Bitcoin halving occurs at block 1,050,000 (epoch 5 -> 1.5625 BTC).
  int get blocksUntilHalving {
    const nextHalvingBlock = 1050000;
    final diff = nextHalvingBlock - blockHeight;
    return diff > 0 ? diff : 0;
  }

  int get daysUntilHalving => (blocksUntilHalving / 144.0).ceil();
}

class MarketIntelSnapshot {
  final List<MarketCoinQuote> quotes;
  final BitcoinNetworkStats network;
  final DateTime fetchedAt;
  final bool fromLiveApi;

  const MarketIntelSnapshot({
    required this.quotes,
    required this.network,
    required this.fetchedAt,
    required this.fromLiveApi,
  });
}

class CloudNodeCluster {
  final String id;
  final String name;
  final String cityCountry;
  final String regionGroup; // 'Europe', 'Americas', 'Asia-Pacific'
  final String zoneCode;
  final String energySource;
  final int renewablePct;
  final String coolingType;
  final int ambientTempC;
  final int loadPct;
  final double latDeg;
  final double lonDeg;
  final int baseOffsetMs;

  const CloudNodeCluster({
    required this.id,
    required this.name,
    required this.cityCountry,
    required this.regionGroup,
    required this.zoneCode,
    required this.energySource,
    required this.renewablePct,
    required this.coolingType,
    required this.ambientTempC,
    required this.loadPct,
    required this.latDeg,
    required this.lonDeg,
    required this.baseOffsetMs,
  });
}

class CloudNodeDirectory {
  CloudNodeDirectory._();

  static const List<CloudNodeCluster> clusters = [
    CloudNodeCluster(
      id: 'iceland_hydro',
      name: 'Reykjavik Hydro Pod',
      cityCountry: 'Reykjavik, Iceland',
      regionGroup: 'Europe',
      zoneCode: 'EU-NORTH-1',
      energySource: 'Hydro & Geothermal',
      renewablePct: 100,
      coolingType: 'Arctic Air Loop',
      ambientTempC: 18,
      loadPct: 62,
      latDeg: 64.15,
      lonDeg: -21.94,
      baseOffsetMs: 14,
    ),
    CloudNodeCluster(
      id: 'nordic_geo',
      name: 'Oslo Fjord Cluster',
      cityCountry: 'Oslo, Norway',
      regionGroup: 'Europe',
      zoneCode: 'EU-NORTH-2',
      energySource: 'Nordic Hydro Grid',
      renewablePct: 99,
      coolingType: 'Fjord Liquid Loop',
      ambientTempC: 17,
      loadPct: 58,
      latDeg: 59.91,
      lonDeg: 10.75,
      baseOffsetMs: 19,
    ),
    CloudNodeCluster(
      id: 'zurich_alpine',
      name: 'Zurich Alpine Vault',
      cityCountry: 'Zurich, Switzerland',
      regionGroup: 'Europe',
      zoneCode: 'EU-CENT-1',
      energySource: 'Alpine Hydro',
      renewablePct: 96,
      coolingType: 'Direct Immersion',
      ambientTempC: 21,
      loadPct: 71,
      latDeg: 47.37,
      lonDeg: 8.54,
      baseOffsetMs: 11,
    ),
    CloudNodeCluster(
      id: 'oregon_wind',
      name: 'Columbia Gorge Edge',
      cityCountry: 'Oregon, USA',
      regionGroup: 'Americas',
      zoneCode: 'US-WEST-2',
      energySource: 'Hydro & Wind',
      renewablePct: 94,
      coolingType: 'Air-Chilled Rack',
      ambientTempC: 22,
      loadPct: 66,
      latDeg: 45.52,
      lonDeg: -122.68,
      baseOffsetMs: 36,
    ),
    CloudNodeCluster(
      id: 'singapore_edge',
      name: 'Singapore Optical Core',
      cityCountry: 'Singapore',
      regionGroup: 'Asia-Pacific',
      zoneCode: 'AP-SOUTH-1',
      energySource: 'Solar + Clean Grid',
      renewablePct: 88,
      coolingType: 'Closed Liquid Loop',
      ambientTempC: 24,
      loadPct: 69,
      latDeg: 1.35,
      lonDeg: 103.82,
      baseOffsetMs: 22,
    ),
    CloudNodeCluster(
      id: 'tokyo_fiber',
      name: 'Tokyo Bay Fiber Node',
      cityCountry: 'Tokyo, Japan',
      regionGroup: 'Asia-Pacific',
      zoneCode: 'AP-EAST-1',
      energySource: 'Low-Carbon Grid',
      renewablePct: 90,
      coolingType: 'Direct Immersion',
      ambientTempC: 23,
      loadPct: 64,
      latDeg: 35.68,
      lonDeg: 139.69,
      baseOffsetMs: 31,
    ),
  ];

  static CloudNodeCluster byId(String id) {
    for (final c in clusters) {
      if (c.id == id) return c;
    }
    return clusters.first;
  }

  /// Derives per-cluster latency (ms) anchored to a real measured cloud RTT.
  static Map<String, int> computeLatencies({required int measuredBaseMs}) {
    final safeBase = measuredBaseMs.clamp(12, 220);
    return {
      for (final c in clusters) c.id: (safeBase + c.baseOffsetMs).clamp(18, 399),
    };
  }

  /// Selects the lowest-latency cluster id from the given latency map.
  static String fastestClusterId(Map<String, int> latencies) {
    String bestId = clusters.first.id;
    int bestMs = latencies[bestId] ?? 999;
    for (final c in clusters.skip(1)) {
      final ms = latencies[c.id] ?? 999;
      if (ms < bestMs) {
        bestMs = ms;
        bestId = c.id;
      }
    }
    return bestId;
  }
}

class MarketIntelService {
  MarketIntelService._();
  static final MarketIntelService shared = MarketIntelService._();

  @visibleForTesting
  Future<http.Response> Function(Uri uri)? httpGetOverrideForTest;

  MarketIntelSnapshot? _cached;

  static MarketIntelSnapshot fallbackSnapshot() {
    return MarketIntelSnapshot(
      quotes: const [
        MarketCoinQuote(
          symbol: 'BTC',
          name: 'Bitcoin',
          priceUsd: 94250.0,
          change24hPct: 2.14,
          high24h: 95400.0,
          low24h: 91880.0,
          sparkline7d: [90200, 91150, 90780, 92400, 93100, 92850, 94250],
        ),
        MarketCoinQuote(
          symbol: 'ETH',
          name: 'Ethereum',
          priceUsd: 3420.0,
          change24hPct: 1.65,
          high24h: 3490.0,
          low24h: 3340.0,
          sparkline7d: [3260, 3310, 3295, 3350, 3390, 3375, 3420],
        ),
        MarketCoinQuote(
          symbol: 'LTC',
          name: 'Litecoin',
          priceUsd: 108.4,
          change24hPct: 3.12,
          high24h: 111.2,
          low24h: 104.0,
          sparkline7d: [101.5, 102.8, 104.2, 103.6, 106.1, 107.0, 108.4],
        ),
        MarketCoinQuote(
          symbol: 'XMR',
          name: 'Monero',
          priceUsd: 196.8,
          change24hPct: -0.48,
          high24h: 201.0,
          low24h: 194.1,
          sparkline7d: [199.0, 198.2, 197.5, 199.4, 198.1, 197.2, 196.8],
        ),
        MarketCoinQuote(
          symbol: 'USDT',
          name: 'Tether',
          priceUsd: 1.0001,
          change24hPct: 0.01,
          high24h: 1.0005,
          low24h: 0.9997,
          sparkline7d: [1.0, 1.0001, 0.9999, 1.0, 1.0002, 1.0, 1.0001],
        ),
      ],
      network: const BitcoinNetworkStats(
        blockHeight: 878420,
        networkHashrateEhs: 765.0,
        difficultyProgressPct: 62.4,
        difficultyChangeEstPct: 1.85,
        remainingBlocksToRetarget: 758,
        fastFeeSatVb: 14,
        mediumFeeSatVb: 9,
        economyFeeSatVb: 5,
        isLive: false,
      ),
      fetchedAt: DateTime.now(),
      fromLiveApi: false,
    );
  }

  Future<http.Response> _get(Uri uri) {
    if (httpGetOverrideForTest != null) {
      return httpGetOverrideForTest!(uri);
    }
    return http.get(
      uri,
      headers: const {'Accept': 'application/json', 'User-Agent': 'MultiCoin-iOS/1.0'},
    ).timeout(const Duration(seconds: 7));
  }

  /// Measures live RTT to MultiCoin Cloud health endpoint and computes regional cluster latencies.
  Future<Map<String, int>> probeCloudLatencies() async {
    int baseMs = 34;
    try {
      final sw = Stopwatch()..start();
      final r = await _get(Uri.parse('${EndpointRegistry.apiOrigin}/health'));
      sw.stop();
      if (r.statusCode == 200) {
        baseMs = (sw.elapsedMilliseconds ~/ 2).clamp(16, 180);
      }
    } catch (_) {}
    return CloudNodeDirectory.computeLatencies(measuredBaseMs: baseMs);
  }

  Future<MarketIntelSnapshot> fetchSnapshot({bool forceRefresh = false}) async {
    if (!forceRefresh &&
        _cached != null &&
        DateTime.now().difference(_cached!.fetchedAt) < const Duration(minutes: 4)) {
      return _cached!;
    }

    final base = _cached ?? fallbackSnapshot();
    List<MarketCoinQuote> quotes = base.quotes;
    BitcoinNetworkStats network = base.network;
    bool liveQuotesOk = false;
    bool liveNetworkOk = false;

    await Future.wait([
      _fetchQuotes().then((res) {
        if (res != null && res.isNotEmpty) {
          quotes = res;
          liveQuotesOk = true;
        }
      }),
      _fetchBitcoinNetwork(base.network).then((res) {
        if (res != null) {
          network = res;
          liveNetworkOk = res.isLive;
        }
      }),
    ]);

    final snap = MarketIntelSnapshot(
      quotes: quotes,
      network: network,
      fetchedAt: DateTime.now(),
      fromLiveApi: liveQuotesOk || liveNetworkOk,
    );
    _cached = snap;
    return snap;
  }

  Future<List<MarketCoinQuote>?> _fetchQuotes() async {
    try {
      final uri = Uri.parse(
        'https://api.coingecko.com/api/v3/coins/markets'
        '?vs_currency=usd'
        '&ids=bitcoin,ethereum,litecoin,monero,tether'
        '&order=market_cap_desc'
        '&sparkline=true'
        '&price_change_percentage=24h',
      );
      final resp = await _get(uri);
      if (resp.statusCode != 200) return null;
      final decoded = jsonDecode(resp.body);
      if (decoded is! List || decoded.isEmpty) return null;

      const order = ['BTC', 'ETH', 'LTC', 'XMR', 'USDT'];
      final mapped = <String, MarketCoinQuote>{};
      for (final item in decoded) {
        if (item is! Map) continue;
        final sym = (item['symbol'] ?? '').toString().toUpperCase();
        if (!order.contains(sym)) continue;
        final price = (item['current_price'] is num)
            ? (item['current_price'] as num).toDouble()
            : 0.0;
        final chg = (item['price_change_percentage_24h'] is num)
            ? (item['price_change_percentage_24h'] as num).toDouble()
            : 0.0;
        final high = (item['high_24h'] is num) ? (item['high_24h'] as num).toDouble() : price;
        final low = (item['low_24h'] is num) ? (item['low_24h'] as num).toDouble() : price;
        final rawSpark = item['sparkline_in_7d'] is Map
            ? item['sparkline_in_7d']['price']
            : null;
        final spark = <double>[];
        if (rawSpark is List && rawSpark.isNotEmpty) {
          final step = (rawSpark.length / 24).ceil().clamp(1, rawSpark.length);
          for (int i = 0; i < rawSpark.length; i += step) {
            final v = rawSpark[i];
            if (v is num) spark.add(v.toDouble());
          }
          final last = rawSpark.last;
          if (last is num && (spark.isEmpty || spark.last != last.toDouble())) {
            spark.add(last.toDouble());
          }
        }
        mapped[sym] = MarketCoinQuote(
          symbol: sym,
          name: (item['name'] ?? sym).toString(),
          priceUsd: price,
          change24hPct: chg,
          high24h: high,
          low24h: low,
          sparkline7d: spark.length >= 2 ? spark : [low, price, high],
        );
      }
      if (mapped.isEmpty) return null;
      return order.where(mapped.containsKey).map((s) => mapped[s]!).toList();
    } catch (_) {
      return null;
    }
  }

  Future<BitcoinNetworkStats?> _fetchBitcoinNetwork(BitcoinNetworkStats fallback) async {
    int height = fallback.blockHeight;
    double hashrateEhs = fallback.networkHashrateEhs;
    double diffProgress = fallback.difficultyProgressPct;
    double diffChange = fallback.difficultyChangeEstPct;
    int remainingBlocks = fallback.remainingBlocksToRetarget;
    int fastFee = fallback.fastFeeSatVb;
    int medFee = fallback.mediumFeeSatVb;
    int ecoFee = fallback.economyFeeSatVb;
    bool anyLive = false;

    await Future.wait([
      () async {
        try {
          final r = await _get(Uri.parse('https://mempool.space/api/blocks/tip/height'));
          if (r.statusCode == 200) {
            final parsed = int.tryParse(r.body.trim());
            if (parsed != null && parsed > 800000) {
              height = parsed;
              anyLive = true;
            }
          }
        } catch (_) {}
      }(),
      () async {
        try {
          final r = await _get(Uri.parse('https://mempool.space/api/v1/fees/recommended'));
          if (r.statusCode == 200) {
            final j = jsonDecode(r.body);
            if (j is Map) {
              fastFee = (j['fastestFee'] as num?)?.toInt() ?? fastFee;
              medFee = (j['halfHourFee'] as num?)?.toInt() ?? medFee;
              ecoFee = (j['economyFee'] as num?)?.toInt() ?? ecoFee;
              anyLive = true;
            }
          }
        } catch (_) {}
      }(),
      () async {
        try {
          final r = await _get(Uri.parse('https://mempool.space/api/v1/difficulty-adjustment'));
          if (r.statusCode == 200) {
            final j = jsonDecode(r.body);
            if (j is Map) {
              diffProgress = (j['progressPercent'] as num?)?.toDouble() ?? diffProgress;
              diffChange = (j['difficultyChange'] as num?)?.toDouble() ?? diffChange;
              remainingBlocks = (j['remainingBlocks'] as num?)?.toInt() ?? remainingBlocks;
              anyLive = true;
            }
          }
        } catch (_) {}
      }(),
      () async {
        try {
          final r = await _get(Uri.parse('https://mempool.space/api/v1/mining/hashrate/1m'));
          if (r.statusCode == 200) {
            final j = jsonDecode(r.body);
            if (j is Map && j['currentHashrate'] is num) {
              final ehs = (j['currentHashrate'] as num).toDouble() / 1e18;
              if (ehs > 50 && ehs < 10000) {
                hashrateEhs = ehs;
                anyLive = true;
              }
            }
          }
        } catch (_) {}
      }(),
    ]);

    return BitcoinNetworkStats(
      blockHeight: height,
      networkHashrateEhs: hashrateEhs,
      difficultyProgressPct: diffProgress,
      difficultyChangeEstPct: diffChange,
      remainingBlocksToRetarget: remainingBlocks,
      fastFeeSatVb: fastFee,
      mediumFeeSatVb: medFee,
      economyFeeSatVb: ecoFee,
      isLive: anyLive,
    );
  }
}
