import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../components/feed_native_ad_card.dart';
import '../../components/responsive_frame.dart';
import '../../components/rotating_cloud_globe.dart';
import '../../components/surface_panel.dart';
import '../../config/palette_tokens.dart';
import '../../data/local/session_store.dart';
import '../../data/remote/http_gateway.dart';
import '../../data/remote/market_intel_service.dart';
import '../../engine/telemetry_tracker.dart';

class MarketIntelPage extends StatefulWidget {
  final int initialSection;

  const MarketIntelPage({super.key, this.initialSection = 0});

  @override
  State<MarketIntelPage> createState() => _MarketIntelPageState();
}

class _MarketIntelPageState extends State<MarketIntelPage> {
  late int _sectionIdx; // 0 = Live Network, 1 = Cloud Nodes, 2 = Academy
  bool _loading = true;
  bool _probingLatency = false;
  String _regionFilter = 'All';
  String _selectedNodeId = SessionStore.selectedCloudNodeNotifier.value;
  Map<String, int> _latencies = CloudNodeDirectory.computeLatencies(measuredBaseMs: 32);
  MarketIntelSnapshot _snapshot = MarketIntelService.fallbackSnapshot();
  int? _expandedAcademyIdx = 0;

  @override
  void initState() {
    super.initState();
    _sectionIdx = widget.initialSection.clamp(0, 2);
    TelemetryTracker.shared.recordScreen('market_intel');
    SessionStore.selectedCloudNodeNotifier.addListener(_onSelectedNodeChanged);
    unawaited(_hydrateNode());
    unawaited(_loadSnapshot());
    unawaited(_runLatencyProbe(silent: true));
  }

  @override
  void didUpdateWidget(covariant MarketIntelPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialSection != widget.initialSection) {
      setState(() => _sectionIdx = widget.initialSection.clamp(0, 2));
    }
  }

  @override
  void dispose() {
    SessionStore.selectedCloudNodeNotifier.removeListener(_onSelectedNodeChanged);
    super.dispose();
  }

  void _onSelectedNodeChanged() {
    if (!mounted) return;
    setState(() => _selectedNodeId = SessionStore.selectedCloudNodeNotifier.value);
  }

  Future<void> _hydrateNode() async {
    final saved = await SessionStore.readSelectedCloudNodeId();
    if (mounted) setState(() => _selectedNodeId = saved);
  }

  Future<void> _loadSnapshot({bool force = false}) async {
    if (force && mounted) setState(() => _loading = true);
    final data = await MarketIntelService.shared.fetchSnapshot(forceRefresh: force);
    if (!mounted) return;
    setState(() {
      _snapshot = data;
      _loading = false;
    });
  }

  Future<void> _runLatencyProbe({bool silent = false}) async {
    if (_probingLatency) return;
    if (!silent) HapticFeedback.lightImpact();
    if (mounted) setState(() => _probingLatency = true);
    final probed = await MarketIntelService.shared.probeCloudLatencies();
    if (!mounted) return;
    setState(() {
      _latencies = probed;
      _probingLatency = false;
    });
    if (!silent) {
      unawaited(SessionStore.markAchievementUnlocked('node_navigator'));
      HttpGateway.showNotice('Global node latency check complete.', positive: true);
    }
  }

  Future<void> _selectCloudNode(CloudNodeCluster cluster) async {
    HapticFeedback.mediumImpact();
    await SessionStore.saveSelectedCloudNodeId(cluster.id);
    unawaited(SessionStore.markAchievementUnlocked('node_navigator'));
    if (!mounted) return;
    setState(() => _selectedNodeId = cluster.id);
    HttpGateway.showNotice(
      'Cloud routing switched to ${cluster.name} (${cluster.zoneCode}).',
      positive: true,
    );
  }

  Future<void> _autoSelectFastest() async {
    HapticFeedback.mediumImpact();
    final bestId = CloudNodeDirectory.fastestClusterId(_latencies);
    final cluster = CloudNodeDirectory.byId(bestId);
    await _selectCloudNode(cluster);
  }

  String _fmtUsd(double value, {int decimals = 2}) {
    final neg = value < 0;
    final abs = value.abs();
    final fixed = abs.toStringAsFixed(decimals);
    final parts = fixed.split('.');
    final intPart = parts[0].replaceAllMapped(
      RegExp(r'(\d)(?=(\d{3})+(?!\d))'),
      (m) => '${m[1]},',
    );
    final dec = parts.length > 1 ? '.${parts[1]}' : '';
    return '${neg ? '-' : ''}\$$intPart$dec';
  }

  String _fmtInt(int value) {
    return value.toString().replaceAllMapped(
      RegExp(r'(\d)(?=(\d{3})+(?!\d))'),
      (m) => '${m[1]},',
    );
  }

  Color _latencyColor(int ms) {
    if (ms <= 55) return PaletteTokens.mintJade;
    if (ms <= 105) return PaletteTokens.solarAmber;
    return PaletteTokens.brandViolet;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isTablet = ResponsiveLayout.isTabletWidth(constraints.maxWidth);
        return ResponsiveCenterBox(
          maxWidth: 1080,
          child: RefreshIndicator(
            color: PaletteTokens.brandViolet,
            onRefresh: () async {
              await Future.wait([
                _loadSnapshot(force: true),
                _runLatencyProbe(silent: true),
              ]);
            },
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              children: [
                ResponsiveCenterBox(
                  maxWidth: 540,
                  child: _buildSegmentedBar(),
                ),
                const SizedBox(height: 14),
                if (_sectionIdx == 0) _buildMarketAndNetworkSection(isTablet: isTablet),
                if (_sectionIdx == 1) _buildCloudNodesSection(isTablet: isTablet),
                if (_sectionIdx == 2)
                  ResponsiveCenterBox(
                    maxWidth: 760,
                    child: _buildAcademySection(),
                  ),
                const SizedBox(height: 12),
                const FeedNativeAdCard(pageKey: 'intel'),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildSegmentedBar() {
    const labels = [
      (Icons.show_chart_rounded, 'Live Network'),
      (Icons.public_rounded, 'Cloud Nodes'),
      (Icons.school_rounded, 'Academy'),
    ];
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: PaletteTokens.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: PaletteTokens.outline),
      ),
      child: Row(
        children: List.generate(labels.length, (i) {
          final active = _sectionIdx == i;
          return Expanded(
            child: GestureDetector(
              key: Key('intel_segment_$i'),
              onTap: () {
                HapticFeedback.selectionClick();
                setState(() => _sectionIdx = i);
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
                decoration: BoxDecoration(
                  gradient: active ? PaletteTokens.brandGradient : null,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      labels[i].$1,
                      size: 15,
                      color: active ? Colors.white : PaletteTokens.inkSecondary,
                    ),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        labels[i].$2,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: active ? Colors.white : PaletteTokens.inkSecondary,
                          fontSize: 11.5,
                          fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }),
      ),
    );
  }

  Widget _buildMarketAndNetworkSection({bool isTablet = false}) {
    final net = _snapshot.network;
    final retargetPositive = net.difficultyChangeEstPct >= 0;

    final networkConsole = Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: PaletteTokens.heroGradient,
        borderRadius: BorderRadius.circular(22),
        boxShadow: const [
          BoxShadow(
            color: PaletteTokens.shadowViolet,
            blurRadius: 20,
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
              Flexible(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: (net.isLive ? PaletteTokens.jadeBright : PaletteTokens.solarAmber)
                        .withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: (net.isLive ? PaletteTokens.jadeBright : PaletteTokens.solarAmber)
                          .withValues(alpha: 0.45),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: net.isLive ? PaletteTokens.jadeBright : PaletteTokens.solarAmber,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          net.isLive ? 'LIVE BTC NETWORK' : 'BTC NETWORK SNAPSHOT',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: net.isLive ? PaletteTokens.jadeBright : PaletteTokens.solarAmber,
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              if (_loading)
                const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white70),
                )
              else
                GestureDetector(
                  onTap: () {
                    HapticFeedback.lightImpact();
                    _loadSnapshot(force: true);
                  },
                  child: const Icon(Icons.refresh_rounded, color: Colors.white70, size: 18),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _darkStatTile(
                  label: 'BLOCK HEIGHT',
                  value: '#${_fmtInt(net.blockHeight)}',
                  accent: Colors.white,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _darkStatTile(
                  label: 'GLOBAL HASHRATE',
                  value: '${net.networkHashrateEhs.toStringAsFixed(0)} EH/s',
                  accent: PaletteTokens.jadeBright,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Difficulty Adjustment Progress Bar
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Difficulty Epoch Progress',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: PaletteTokens.inkOnDarkMuted,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Est. ${retargetPositive ? '+' : ''}${net.difficultyChangeEstPct.toStringAsFixed(2)}%',
                      style: TextStyle(
                        color: retargetPositive
                            ? PaletteTokens.solarAmber
                            : PaletteTokens.jadeBright,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: (net.difficultyProgressPct / 100.0).clamp(0.02, 1.0),
                    minHeight: 7,
                    backgroundColor: Colors.white.withValues(alpha: 0.14),
                    valueColor: const AlwaysStoppedAnimation<Color>(PaletteTokens.solarOrange),
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${net.difficultyProgressPct.toStringAsFixed(1)}% complete • ${_fmtInt(net.remainingBlocksToRetarget)} blocks left',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white60, fontSize: 10.5),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Halving: ~${net.daysUntilHalving}d',
                      style: const TextStyle(
                        color: PaletteTokens.inkOnDarkMuted,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Live Mempool Fee Pills
          Row(
            children: [
              _feePill('Priority', '${net.fastFeeSatVb} sat/vB', PaletteTokens.solarOrange),
              const SizedBox(width: 8),
              _feePill('Standard', '${net.mediumFeeSatVb} sat/vB', PaletteTokens.brandVioletSoft),
              const SizedBox(width: 8),
              _feePill('Economy', '${net.economyFeeSatVb} sat/vB', PaletteTokens.jadeBright),
            ],
          ),
        ],
      ),
    );

    final watchlistCol = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'MULTI-COIN LIVE WATCHLIST',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: PaletteTokens.inkMuted,
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.8,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Text(
              '7-Day Trend',
              style: TextStyle(
                color: PaletteTokens.brandViolet.withValues(alpha: 0.85),
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        ..._snapshot.quotes.map(_buildCoinQuoteCard),
      ],
    );

    if (isTablet) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(flex: 5, child: networkConsole),
          const SizedBox(width: 16),
          Expanded(flex: 5, child: watchlistCol),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        networkConsole,
        const SizedBox(height: 18),
        watchlistCol,
      ],
    );
  }

  Widget _buildCloudNodesSection({bool isTablet = false}) {
    final activeCluster = CloudNodeDirectory.byId(_selectedNodeId);
    final activeMs = _latencies[activeCluster.id] ?? 42;
    const regionFilters = ['All', 'Europe', 'Americas', 'Asia-Pacific'];
    final visibleClusters = _regionFilter == 'All'
        ? CloudNodeDirectory.clusters
        : CloudNodeDirectory.clusters
            .where((c) => c.regionGroup == _regionFilter)
            .toList();

    final globeConsole = Container(
      key: const Key('cloud_nodes_hero_card'),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: PaletteTokens.heroGradient,
        borderRadius: BorderRadius.circular(22),
        boxShadow: const [
          BoxShadow(
            color: PaletteTokens.shadowViolet,
            blurRadius: 20,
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
              Flexible(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: PaletteTokens.jadeBright.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: PaletteTokens.jadeBright.withValues(alpha: 0.45),
                    ),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.public_rounded, color: PaletteTokens.jadeBright, size: 12),
                      SizedBox(width: 5),
                      Flexible(
                        child: Text(
                          'GLOBAL CLOUD TOPOLOGY',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: PaletteTokens.jadeBright,
                            fontSize: 9.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              GestureDetector(
                key: const Key('cloud_nodes_ping_btn'),
                onTap: _probingLatency ? null : () => _runLatencyProbe(silent: false),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_probingLatency)
                        const SizedBox(
                          width: 11,
                          height: 11,
                          child: CircularProgressIndicator(
                            strokeWidth: 1.8,
                            color: Colors.white,
                          ),
                        )
                      else
                        const Icon(Icons.speed_rounded, color: Colors.white, size: 13),
                      const SizedBox(width: 5),
                      Text(
                        _probingLatency ? 'Pinging...' : 'Ping Test',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Interactive 3D Rotating Earth Globe highlighting active Data Center
          RotatingCloudGlobe(
            clusters: CloudNodeDirectory.clusters,
            activeNodeId: activeCluster.id,
            onNodeSelected: _selectCloudNode,
            height: isTablet ? 276 : 204,
          ),
          const SizedBox(height: 14),

          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'ACTIVE ROUTING NODE • ${activeCluster.zoneCode}',
                      style: const TextStyle(
                        color: PaletteTokens.inkOnDarkMuted,
                        fontSize: 9.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.5,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      activeCluster.name,
                      key: const Key('active_cloud_node_title'),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 17,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ],
                ),
              ),
              GestureDetector(
                key: const Key('cloud_nodes_auto_best_btn'),
                onTap: _autoSelectFastest,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  decoration: BoxDecoration(
                    gradient: PaletteTokens.solarGradient,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Text(
                    'Auto-Best',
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
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _darkStatTile(
                  label: 'LATENCY',
                  value: '$activeMs ms',
                  accent: PaletteTokens.jadeBright,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _darkStatTile(
                  label: 'RENEWABLE',
                  value: '${activeCluster.renewablePct}% Clean',
                  accent: Colors.white,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _darkStatTile(
                  label: 'RACK TEMP',
                  value: '${activeCluster.ambientTempC}°C',
                  accent: PaletteTokens.solarAmber,
                ),
              ),
            ],
          ),
        ],
      ),
    );

    final clustersListCol = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'SELECT CLOUD REGION',
          style: TextStyle(
            color: PaletteTokens.inkMuted,
            fontSize: 11,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.8,
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 36,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: regionFilters.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (_, idx) {
              final region = regionFilters[idx];
              final selected = _regionFilter == region;
              return GestureDetector(
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() => _regionFilter = region);
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: BoxDecoration(
                    gradient: selected ? PaletteTokens.brandGradient : null,
                    color: selected ? null : PaletteTokens.card,
                    borderRadius: BorderRadius.circular(11),
                    border: Border.all(
                      color: selected ? PaletteTokens.brandViolet : PaletteTokens.outline,
                    ),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    region,
                    style: TextStyle(
                      color: selected ? Colors.white : PaletteTokens.inkPrimary,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 12),
        ...visibleClusters.map((cluster) {
          final isActive = cluster.id == _selectedNodeId;
          final ms = _latencies[cluster.id] ?? 45;
          final msColor = _latencyColor(ms);

          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: GestureDetector(
              key: Key('cloud_node_card_${cluster.id}'),
              onTap: () => _selectCloudNode(cluster),
              child: SurfacePanel(
                padding: const EdgeInsets.all(14),
                fillColor: isActive ? PaletteTokens.violetTint : PaletteTokens.card,
                strokeColor: isActive
                    ? PaletteTokens.brandViolet.withValues(alpha: 0.55)
                    : PaletteTokens.outline,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: (isActive
                                    ? PaletteTokens.brandViolet
                                    : PaletteTokens.brandIndigo)
                                .withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(
                            isActive ? Icons.cloud_done_rounded : Icons.dns_rounded,
                            color: isActive ? PaletteTokens.brandViolet : PaletteTokens.brandIndigo,
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 11),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      cluster.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: PaletteTokens.inkPrimary,
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                  if (isActive) ...[
                                    const SizedBox(width: 6),
                                    Container(
                                      padding:
                                          const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: PaletteTokens.mintJade,
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: const Text(
                                        'ACTIVE',
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontSize: 9,
                                          fontWeight: FontWeight.w900,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${cluster.cityCountry} • ${cluster.zoneCode}',
                                style: const TextStyle(
                                  color: PaletteTokens.inkSecondary,
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: msColor.withValues(alpha: 0.13),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            '$ms ms',
                            style: TextStyle(
                              color: msColor,
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 11),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        _nodeSpecTag(
                          Icons.eco_rounded,
                          '${cluster.renewablePct}% ${cluster.energySource}',
                          PaletteTokens.mintJade,
                        ),
                        _nodeSpecTag(
                          Icons.ac_unit_rounded,
                          '${cluster.coolingType} (${cluster.ambientTempC}°C)',
                          PaletteTokens.brandIndigo,
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        const Text(
                          'Cluster Load',
                          style: TextStyle(
                            color: PaletteTokens.inkMuted,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: LinearProgressIndicator(
                              value: cluster.loadPct / 100.0,
                              minHeight: 5,
                              backgroundColor: PaletteTokens.surfaceTint,
                              valueColor: AlwaysStoppedAnimation<Color>(
                                isActive ? PaletteTokens.brandViolet : PaletteTokens.solarOrange,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '${cluster.loadPct}%',
                          style: const TextStyle(
                            color: PaletteTokens.inkPrimary,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        }),
      ],
    );

    if (isTablet) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(flex: 5, child: globeConsole),
          const SizedBox(width: 16),
          Expanded(flex: 5, child: clustersListCol),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        globeConsole,
        const SizedBox(height: 16),
        clustersListCol,
      ],
    );
  }

  Widget _nodeSpecTag(IconData icon, String label, Color accent) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: accent),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              color: accent,
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  Widget _darkStatTile({required String label, required String value, required Color accent}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              color: PaletteTokens.inkOnDarkMuted,
              fontSize: 9,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.5,
            ),
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: TextStyle(
                color: accent,
                fontSize: 15,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _feePill(String title, String fee, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.35)),
        ),
        child: Column(
          children: [
            Text(
              title,
              style: const TextStyle(color: Colors.white70, fontSize: 9.5, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 2),
            Text(
              fee,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800),
            ),
          ],
        ),
      ),
    );
  }

  Color _coinAccent(String symbol) {
    switch (symbol) {
      case 'BTC':
        return PaletteTokens.solarOrange;
      case 'ETH':
        return PaletteTokens.brandIndigo;
      case 'LTC':
        return const Color(0xFF0284C7);
      case 'XMR':
        return const Color(0xFFEA580C);
      default:
        return PaletteTokens.mintJade;
    }
  }

  Widget _buildCoinQuoteCard(MarketCoinQuote q) {
    final accent = _coinAccent(q.symbol);
    final positive = q.change24hPct >= 0;
    final deltaColor = positive ? PaletteTokens.mintJade : PaletteTokens.crimson;
    final decimals = q.priceUsd < 5 ? 4 : 2;

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SurfacePanel(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.13),
                borderRadius: BorderRadius.circular(12),
              ),
              alignment: Alignment.center,
              child: Text(
                q.symbol,
                style: TextStyle(
                  color: accent,
                  fontSize: 11,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
            const SizedBox(width: 11),
            Expanded(
              flex: 4,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    q.name,
                    style: const TextStyle(
                      color: PaletteTokens.inkPrimary,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'L ${_fmtUsd(q.low24h, decimals: decimals)} • H ${_fmtUsd(q.high24h, decimals: decimals)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: PaletteTokens.inkMuted,
                      fontSize: 10,
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(
              width: 66,
              height: 30,
              child: CustomPaint(
                painter: _SparklinePainter(
                  points: q.sparkline7d,
                  color: deltaColor,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  _fmtUsd(q.priceUsd, decimals: decimals),
                  style: const TextStyle(
                    color: PaletteTokens.inkPrimary,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 3),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: deltaColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    '${positive ? '+' : ''}${q.change24hPct.toStringAsFixed(2)}%',
                    style: TextStyle(
                      color: deltaColor,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAcademySection() {
    const guides = [
      (
        Icons.memory_rounded,
        PaletteTokens.brandViolet,
        'SHA-256, Scrypt & RandomX Explained',
        'Bitcoin uses SHA-256 (specialized ASICs), Litecoin relies on memory-hard Scrypt ASICs, and Monero uses RandomX designed for general-purpose CPUs. MultiCoin lets you explore multi-asset network telemetry from one workspace.'
      ),
      (
        Icons.public_rounded,
        PaletteTokens.mintJade,
        'Why Clean-Energy Cloud Regions Matter',
        'Remote data centers in hydroelectric and geothermal regions like Iceland and Norway run cool year-round with ultra-low cooling overhead, keeping server rack temperatures optimal without stressing personal mobile devices.'
      ),
      (
        Icons.bolt_rounded,
        PaletteTokens.solarOrange,
        'What J/TH Hardware Efficiency Means',
        'Joules per Terahash (J/TH) measures how much energy a mining chip consumes per unit of computing power. Lower J/TH means modern immersion or hydro-cooled racks run far cooler and more efficiently.'
      ),
      (
        Icons.tune_rounded,
        PaletteTokens.brandIndigo,
        '2,016-Block Difficulty Retargeting',
        'Every 2,016 blocks (roughly every two weeks), Bitcoin automatically adjusts mining difficulty so average block times stay close to 10 minutes as global network hashrate shifts.'
      ),
      (
        Icons.cloud_done_rounded,
        PaletteTokens.mintJade,
        'Remote Cloud Telemetry vs. On-Device Mining',
        'Mobile phones should never run physical Proof-of-Work hashing because it overheats batteries and wears down hardware. MultiCoin coordinates remote cloud-based simulation cycles with zero local CPU or GPU mining load.'
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'MINING ACADEMY & GLOSSARY',
          style: TextStyle(
            color: PaletteTokens.inkMuted,
            fontSize: 11,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.8,
          ),
        ),
        const SizedBox(height: 10),
        ...guides.asMap().entries.map((entry) {
          final idx = entry.key;
          final g = entry.value;
          final open = _expandedAcademyIdx == idx;
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: SurfacePanel(
              padding: EdgeInsets.zero,
              child: InkWell(
                borderRadius: BorderRadius.circular(18),
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() => _expandedAcademyIdx = open ? null : idx);
                },
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              color: g.$2.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Icon(g.$1, color: g.$2, size: 19),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              g.$3,
                              style: const TextStyle(
                                color: PaletteTokens.inkPrimary,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          Icon(
                            open ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                            color: PaletteTokens.inkMuted,
                          ),
                        ],
                      ),
                      if (open) ...[
                        const SizedBox(height: 10),
                        Text(
                          g.$4,
                          style: const TextStyle(
                            color: PaletteTokens.inkSecondary,
                            fontSize: 12.5,
                            height: 1.55,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          );
        }),
      ],
    );
  }
}

class _SparklinePainter extends CustomPainter {
  final List<double> points;
  final Color color;

  const _SparklinePainter({required this.points, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 2) return;
    double minV = points.first;
    double maxV = points.first;
    for (final v in points) {
      if (v < minV) minV = v;
      if (v > maxV) maxV = v;
    }
    final span = math.max(maxV - minV, 1e-9);
    final dx = size.width / (points.length - 1);

    final path = Path();
    for (int i = 0; i < points.length; i++) {
      final x = i * dx;
      final norm = (points[i] - minV) / span;
      final y = size.height - (norm * (size.height - 4) + 2);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }

    final fillPath = Path.from(path)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();

    final fillPaint = Paint()
      ..shader = LinearGradient(
        colors: [color.withValues(alpha: 0.28), color.withValues(alpha: 0.0)],
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));
    canvas.drawPath(fillPath, fillPaint);

    final strokePaint = Paint()
      ..color = color
      ..strokeWidth = 2.0
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(path, strokePaint);
  }

  @override
  bool shouldRepaint(covariant _SparklinePainter oldDelegate) =>
      oldDelegate.points != points || oldDelegate.color != color;
}
