import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import '../config/palette_tokens.dart';

class InAppBrowserPage extends StatefulWidget {
  final String heading;
  final String targetUrl;
  final String? offlineCopy;
  final String revisionDate;

  const InAppBrowserPage({
    super.key,
    required this.heading,
    required this.targetUrl,
    this.offlineCopy,
    this.revisionDate = "December 2026",
  });

  @override
  State<InAppBrowserPage> createState() => _InAppBrowserPageState();
}

class _InAppBrowserPageState extends State<InAppBrowserPage> {
  WebViewController? _webController;
  double _loadRatio = 0.0;
  bool _loading = true;
  bool _failed = false;
  String _failureDetail = '';
  bool _supported = true;

  @override
  void initState() {
    super.initState();
    _mountController();
  }

  void _mountController() {
    try {
      final ctrl = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setBackgroundColor(PaletteTokens.canvas)
        ..setNavigationDelegate(
          NavigationDelegate(
            onProgress: (p) {
              if (mounted) setState(() => _loadRatio = p / 100.0);
            },
            onPageStarted: (_) {
              if (mounted) {
                setState(() {
                  _loading = true;
                  _failed = false;
                });
              }
            },
            onPageFinished: (_) {
              if (mounted) setState(() => _loading = false);
            },
            onWebResourceError: (err) {
              if (err.isForMainFrame == false) return;
              if (mounted) {
                final desc = err.description;
                final lower = desc.toLowerCase();
                final safeDesc =
                    (lower.contains('http') || lower.contains('://') || lower.contains('.cloud'))
                        ? ''
                        : desc;
                setState(() {
                  _failed = true;
                  _loading = false;
                  _failureDetail = safeDesc;
                });
              }
            },
          ),
        );
      ctrl.loadRequest(Uri.parse(widget.targetUrl));
      _webController = ctrl;
    } catch (_) {
      _supported = false;
      _loading = false;
      _webController = null;
    }
  }

  void _refresh() {
    if (_webController != null) {
      setState(() {
        _failed = false;
        _loading = true;
        _loadRatio = 0.0;
      });
      _webController!.reload();
    } else {
      _mountController();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: PaletteTokens.canvas,
      appBar: AppBar(
        backgroundColor: PaletteTokens.card,
        leading: IconButton(
          icon: const Icon(Icons.close_rounded, color: PaletteTokens.inkPrimary),
          onPressed: () => Navigator.pop(context),
        ),
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                widget.heading,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: PaletteTokens.inkPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: PaletteTokens.jadeTint,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: PaletteTokens.mintJade.withValues(alpha: 0.3)),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.lock_outline_rounded, size: 10, color: PaletteTokens.mintJade),
                  SizedBox(width: 3),
                  Text(
                    "HTTPS",
                    style: TextStyle(
                      color: PaletteTokens.mintJade,
                      fontSize: 9,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: "Reload",
            icon: const Icon(Icons.refresh_rounded, color: PaletteTokens.inkSecondary),
            onPressed: _refresh,
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(2),
          child: _loading
              ? LinearProgressIndicator(
                  value: _loadRatio > 0 && _loadRatio < 1.0 ? _loadRatio : null,
                  backgroundColor: PaletteTokens.surfaceTint,
                  valueColor: const AlwaysStoppedAnimation<Color>(PaletteTokens.brandViolet),
                  minHeight: 2,
                )
              : const Divider(height: 1, color: PaletteTokens.outline),
        ),
      ),
      body: SafeArea(child: _renderContent()),
    );
  }

  Widget _renderContent() {
    if (!_supported) return _renderOfflineDocument("Offline Document Copy");
    if (_failed) return _renderFailureState();

    return Stack(
      children: [
        if (_webController != null) WebViewWidget(controller: _webController!),
        if (_loading)
          Container(
            color: PaletteTokens.canvas.withValues(alpha: 0.7),
            child: const Center(
              child: CircularProgressIndicator(
                strokeWidth: 2.5,
                valueColor: AlwaysStoppedAnimation<Color>(PaletteTokens.brandViolet),
              ),
            ),
          ),
      ],
    );
  }

  Widget _renderFailureState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 58,
              height: 58,
              decoration: const BoxDecoration(
                color: PaletteTokens.roseTint,
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.wifi_off_rounded, color: PaletteTokens.crimson, size: 28),
            ),
            const SizedBox(height: 16),
            const Text(
              "Unable to Load Page",
              style: TextStyle(
                color: PaletteTokens.inkPrimary,
                fontSize: 16,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              _failureDetail.isNotEmpty
                  ? _failureDetail
                  : "Please check your internet connection and retry.",
              textAlign: TextAlign.center,
              style: const TextStyle(color: PaletteTokens.inkSecondary, fontSize: 12.5),
            ),
            const SizedBox(height: 18),
            ElevatedButton.icon(
              onPressed: _refresh,
              style: ElevatedButton.styleFrom(
                backgroundColor: PaletteTokens.brandViolet,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              icon: const Icon(Icons.refresh_rounded, size: 16),
              label: const Text("Retry"),
            ),
            if (widget.offlineCopy != null && widget.offlineCopy!.isNotEmpty) ...[
              const SizedBox(height: 10),
              TextButton(
                onPressed: () => setState(() => _supported = false),
                child: const Text(
                  "View Offline Copy",
                  style: TextStyle(color: PaletteTokens.brandViolet, fontSize: 12.5),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _renderOfflineDocument(String tag) {
    final text = widget.offlineCopy ?? "Document unavailable offline.";
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: PaletteTokens.card,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: PaletteTokens.outline),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: PaletteTokens.violetTint,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    tag,
                    style: const TextStyle(
                      color: PaletteTokens.brandViolet,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Text(
                  "Updated: ${widget.revisionDate}",
                  style: const TextStyle(color: PaletteTokens.inkMuted, fontSize: 11),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Text(
              text.trim(),
              style: const TextStyle(
                color: PaletteTokens.inkSecondary,
                fontSize: 13.5,
                height: 1.65,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
