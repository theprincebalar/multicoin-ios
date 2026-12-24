import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:purchases_flutter/purchases_flutter.dart';
import '../config/brand_copy.dart';
import '../data/local/session_store.dart';
import '../data/remote/http_gateway.dart';
import '../data/remote/endpoint_registry.dart';
import 'ads_coordinator.dart';
import 'telemetry_tracker.dart';

/// MultiCoin In-App Purchase & Subscription Coordinator (RevenueCat + StoreKit / Play Billing).
/// Configure RevenueCat public SDK keys via `--dart-define=REVENUECAT_APPLE_API_KEY=appl_...`
/// or `--dart-define=REVENUECAT_GOOGLE_API_KEY=goog_...`, or pass `apiKey` into [boot].
class BillingController {
  BillingController._();
  static final BillingController shared = BillingController._();

  static const String _configuredGoogleKey = String.fromEnvironment(
    'REVENUECAT_GOOGLE_API_KEY',
    defaultValue: 'goog_iJSzwUhykYVYbeSYrUzFlKavuIU',
  );

  static const String _configuredAppleKey = String.fromEnvironment(
    'REVENUECAT_APPLE_API_KEY',
    defaultValue: 'appl_xRgasPFgUUibJLoRvxseZIxDFuw',
  );

  static String get _storeLabel => BrandCopy.storePlatformName;

  static const String vipEntitlementKey = 'ad_free_lifetime';
  static const String vipProductSku = 'multicoin_adfree_lifetime';

  final ValueNotifier<String> vipDisplayPrice = ValueNotifier<String>('\$2.99');
  final ValueNotifier<bool> catalogReady = ValueNotifier<bool>(false);
  final ValueNotifier<String> currencySymbol = ValueNotifier<String>('\$');
  final ValueNotifier<String> currencyCode = ValueNotifier<String>('USD');
  final ValueNotifier<int> priceVersion = ValueNotifier<int>(0);

  final Map<String, StoreProduct> _productCatalog = {};
  final Map<String, String> _priceLabels = {};
  final Map<String, Future<void>> _inFlightFutures = {};
  Package? _vipPackage;
  bool _ready = false;
  Future<void>? _bootFuture;

  String? _recentOrderId;
  String? get recentOrderId => _recentOrderId;
  bool _reconciling = false;
  final Set<String> _reconciledKeys = {};
  String? _lastFailureText;
  String? get lastFailureText => _lastFailureText;
  bool _alreadyOwnedLastAttempt = false;
  bool get alreadyOwnedLastAttempt => _alreadyOwnedLastAttempt;
  String? _queuedAccountId;
  Map<String, dynamic>? _deferredPurchaseMetrics;

  Package? get vipPackage => _vipPackage;

  @visibleForTesting
  Future<List<StoreProduct>> Function(List<String> productIds, ProductCategory category)?
      getProductsOverrideForTest;

  @visibleForTesting
  Future<void> Function(String apiKey)? configureOverrideForTest;

  @visibleForTesting
  Future<void> Function(String accountId)? logInOverrideForTest;

  @visibleForTesting
  bool get isReadyForTest => _ready;

  @visibleForTesting
  void resetForTest() {
    _productCatalog.clear();
    _priceLabels.clear();
    _inFlightFutures.clear();
    _reconciledKeys.clear();
    _vipPackage = null;
    _ready = false;
    _bootFuture = null;
    _recentOrderId = null;
    _reconciling = false;
    _lastFailureText = null;
    _alreadyOwnedLastAttempt = false;
    _queuedAccountId = null;
    _deferredPurchaseMetrics = null;
    vipDisplayPrice.value = '\$2.99';
    catalogReady.value = false;
    currencySymbol.value = '\$';
    currencyCode.value = 'USD';
    priceVersion.value = 0;
    getProductsOverrideForTest = null;
    configureOverrideForTest = null;
    logInOverrideForTest = null;
  }

  /// True ONLY when a live [StoreProduct] has been fetched into memory during this session.
  /// Persisted display price strings in [_priceLabels] must NEVER make this return true.
  bool hasLiveProduct(String sku) {
    if (sku.isEmpty) return false;
    if (_productCatalog.containsKey(sku)) return true;
    final root = sku.contains(':') ? sku.split(':').first : sku;
    return _productCatalog.containsKey(root);
  }

  /// True if a display price string (either live or persisted from SharedPreferences) exists.
  bool hasPriceDisplayCached(String sku) {
    if (sku.isEmpty) return false;
    if (hasLiveProduct(sku)) return true;
    if (_priceLabels.containsKey(sku)) return true;
    final root = sku.contains(':') ? sku.split(':').first : sku;
    return _priceLabels.containsKey(root);
  }

  bool _isInvalidGpaOrder(String? orderId) {
    if (orderId == null) return false;
    final clean = orderId.trim();
    if (!clean.toUpperCase().startsWith('GPA.')) return false;
    return !RegExp(r'^GPA\.\d{4}-\d{4}-\d{4}-\d{5}(?:\.\.\d+)?$', caseSensitive: false)
        .hasMatch(clean);
  }

  void discardPendingMetrics() {
    _deferredPurchaseMetrics = null;
  }

  Future<void> flushVerifiedPurchaseMetrics({
    bool isSandbox = false,
    String? confirmedOrderId,
  }) async {
    final pending = _deferredPurchaseMetrics;
    _deferredPurchaseMetrics = null;
    if (pending == null) return;
    if (isSandbox || pending['isSandboxLocal'] == true) return;

    final txId = (confirmedOrderId != null && confirmedOrderId.trim().isNotEmpty)
        ? confirmedOrderId.trim()
        : (pending['txId'] as String? ?? '');
    if (txId.isEmpty || _isInvalidGpaOrder(txId)) return;

    final double rawPrice = (pending['rawPrice'] as num?)?.toDouble() ?? 0.0;
    final String iso = (pending['currencyCode'] as String?) ?? 'USD';
    final String sku = (pending['productId'] as String?) ?? '';
    final String name = (pending['productName'] as String?) ?? sku;
    final String formatted = (pending['priceString'] as String?) ?? '$rawPrice';
    final bool isSub = pending['isSub'] == true;
    final String billingPeriod = (pending['billingPeriod'] as String?) ?? 'monthly';

    if (isSub) {
      await TelemetryTracker.shared.recordSubscription(
        transactionId: txId,
        value: rawPrice,
        currency: iso,
        subscriptionId: sku,
        planName: name,
        billingPeriod: billingPeriod,
      );
    } else {
      await TelemetryTracker.shared.recordPurchase(
        transactionId: txId,
        value: rawPrice,
        currency: iso,
        itemId: sku,
        itemName: name,
        itemCategory: 'one_time',
      );
    }

    await TelemetryTracker.shared.recordPurchaseSuccess(
      sku: sku,
      price: formatted,
      currency: iso,
    );
  }

  Future<bool> hasActiveVipEntitlement() async {
    if (!await _ensureReady()) return false;
    try {
      final info = await Purchases.getCustomerInfo();
      return info.entitlements.all[vipEntitlementKey]?.isActive == true ||
          info.entitlements.active.containsKey(vipEntitlementKey) ||
          info.nonSubscriptionTransactions.any((tx) =>
              tx.productIdentifier == vipProductSku ||
              tx.productIdentifier == 'ads_free_plan');
    } catch (_) {
      return false;
    }
  }

  String displayPrice(dynamic fallbackAmount, {String? sku}) {
    if (sku != null) {
      if (_productCatalog.containsKey(sku)) return _productCatalog[sku]!.priceString;
      final root = sku.contains(':') ? sku.split(':').first : sku;
      if (_productCatalog.containsKey(root)) return _productCatalog[root]!.priceString;
      if (_priceLabels.containsKey(sku)) return _priceLabels[sku]!;
      if (_priceLabels.containsKey(root)) return _priceLabels[root]!;
    }
    if (fallbackAmount == null) return '${currencySymbol.value}0.00';

    final text = fallbackAmount.toString().trim();
    if (text.startsWith('\$') ||
        text.startsWith('₹') ||
        text.startsWith('€') ||
        text.startsWith('£') ||
        text.startsWith('¥')) {
      return text;
    }

    final numeric = (fallbackAmount is num)
        ? fallbackAmount.toDouble()
        : double.tryParse(text) ?? 0.0;
    return '\$${numeric.toStringAsFixed(2)}';
  }

  bool _looksLikeSubscription(String sku) {
    final lower = sku.toLowerCase();
    return lower.startsWith('weekly_') ||
        lower.startsWith('monthly_') ||
        lower.contains(':weekly-plan') ||
        lower.contains(':monthly-plan');
  }

  String _detectBillingPeriod(StoreProduct product) {
    final period = product.subscriptionPeriod?.toUpperCase();
    if (period != null) {
      if (period.contains('W')) return 'weekly';
      if (period.contains('Y')) return 'annual';
      if (period.contains('M')) return 'monthly';
    }
    final id = product.identifier.toLowerCase();
    if (id.contains('week')) return 'weekly';
    if (id.contains('year') || id.contains('annual')) return 'annual';
    return 'monthly';
  }

  Future<bool> _ensureReady() async {
    if (_ready) return true;
    if (configureOverrideForTest == null && !Platform.isAndroid && !Platform.isIOS) return false;
    await boot();
    return _ready;
  }

  Future<List<StoreProduct>> _queryStoreProducts(
    List<String> productIds,
    ProductCategory category,
  ) {
    if (getProductsOverrideForTest != null) {
      return getProductsOverrideForTest!(productIds, category);
    }
    return Purchases.getProducts(productIds, productCategory: category);
  }

  List<String> _expandCandidates(String sku, {required bool isSubHint}) {
    final root = sku.contains(':') ? sku.split(':').first : sku;
    if (Platform.isIOS) {
      return <String>{root, sku}.toList();
    }
    return <String>{
      sku,
      if (isSubHint && !sku.contains(':')) ...[
        if (sku.startsWith('monthly_')) '$sku:monthly-plan',
        if (sku.startsWith('weekly_')) '$sku:weekly-plan',
      ],
      if (sku.contains(':')) root,
    }.toList();
  }

  Future<void> prefetchProducts(List<String> skus) async {
    if (skus.isEmpty) return;
    if (!await _ensureReady()) return;

    final inFlightToWait = <Future<void>>{};
    final pending = <String>{};
    for (final id in skus) {
      if (id.isEmpty || hasLiveProduct(id)) continue;
      final existing = _inFlightFutures[id];
      if (existing != null) {
        inFlightToWait.add(existing);
      } else {
        pending.add(id);
      }
    }

    if (pending.isEmpty) {
      if (inFlightToWait.isNotEmpty) {
        await Future.wait(inFlightToWait);
      }
      return;
    }

    final batchFuture = _fetchProductBatch(pending);
    for (final id in pending) {
      _inFlightFutures[id] = batchFuture;
    }

    try {
      await Future.wait([batchFuture, ...inFlightToWait]);
    } finally {
      for (final id in pending) {
        if (identical(_inFlightFutures[id], batchFuture)) {
          _inFlightFutures.remove(id);
        }
      }
    }
  }

  Future<void> _fetchProductBatch(Set<String> pending) async {
    final freshLabels = <String, String>{};
    final requestedSubSkus = <String>{};
    final requestedOtpSkus = <String>{};
    final subIds = <String>{};
    final otpIds = <String>{};

    for (final id in pending) {
      if (_looksLikeSubscription(id)) {
        requestedSubSkus.add(id);
        subIds.addAll(_expandCandidates(id, isSubHint: true));
      } else {
        requestedOtpSkus.add(id);
        otpIds.addAll(_expandCandidates(id, isSubHint: false));
      }
    }

    await Future.wait([
      if (subIds.isNotEmpty)
        Future(() async {
          try {
            final subs = await _queryStoreProducts(
              subIds.toList(),
              ProductCategory.subscription,
            );
            for (final p in subs) {
              _storeProduct(p, freshLabels);
            }
          } catch (_) {}

          final missingSubCandidates = <String>{};
          for (final id in requestedSubSkus) {
            if (!hasLiveProduct(id)) {
              missingSubCandidates.addAll(_expandCandidates(id, isSubHint: true));
            }
          }
          if (missingSubCandidates.isNotEmpty) {
            try {
              final fallback = await _queryStoreProducts(
                missingSubCandidates.toList(),
                ProductCategory.nonSubscription,
              );
              for (final p in fallback) {
                _storeProduct(p, freshLabels);
              }
            } catch (_) {}
          }
        }),
      if (otpIds.isNotEmpty)
        Future(() async {
          try {
            final items = await _queryStoreProducts(
              otpIds.toList(),
              ProductCategory.nonSubscription,
            );
            for (final p in items) {
              _storeProduct(p, freshLabels);
            }
          } catch (_) {}

          final missingOtpCandidates = <String>{};
          for (final id in requestedOtpSkus) {
            if (!hasLiveProduct(id)) {
              missingOtpCandidates.addAll(_expandCandidates(id, isSubHint: false));
            }
          }
          if (missingOtpCandidates.isNotEmpty) {
            try {
              final fallback = await _queryStoreProducts(
                missingOtpCandidates.toList(),
                ProductCategory.subscription,
              );
              for (final p in fallback) {
                _storeProduct(p, freshLabels);
              }
            } catch (_) {}
          }
        }),
    ]);

    if (freshLabels.isNotEmpty) {
      priceVersion.value++;
      unawaited(SessionStore.mergeCachedPrices(freshLabels));
    }
  }

  void _storeProduct(StoreProduct p, Map<String, String> labels) {
    _productCatalog[p.identifier] = p;
    _priceLabels[p.identifier] = p.priceString;
    labels[p.identifier] = p.priceString;
    if (p.identifier.contains(':')) {
      final base = p.identifier.split(':').first;
      _productCatalog[base] = p;
      _priceLabels[base] = p.priceString;
      labels[base] = p.priceString;
    }

    final sym = _extractSymbol(p.priceString, p.currencyCode);
    if (sym.isNotEmpty && (currencySymbol.value == '\$' || currencyCode.value == 'USD')) {
      currencySymbol.value = sym;
      currencyCode.value = p.currencyCode;
      unawaited(SessionStore.saveCurrencyMeta(p.currencyCode, sym));
    }
  }

  static String _extractSymbol(String priceStr, String isoCode) {
    final clean = priceStr.replaceAll(RegExp(r'[\d.,\s\u00A0\u202F]'), '').trim();
    if (clean.isNotEmpty) return clean;
    switch (isoCode.toUpperCase()) {
      case 'INR':
        return '₹';
      case 'EUR':
        return '€';
      case 'GBP':
        return '£';
      default:
        return '\$';
    }
  }

  Future<void> boot({String? apiKey}) {
    if (_ready) return Future.value();
    if (_bootFuture != null) return _bootFuture!;
    final task = _configureSdk(apiKey: apiKey);
    _bootFuture = task;
    return task.whenComplete(() {
      if (identical(_bootFuture, task)) _bootFuture = null;
    });
  }

  Future<void> _configureSdk({String? apiKey}) async {
    final defaultKey = Platform.isIOS ? _configuredAppleKey : _configuredGoogleKey;
    final key = (apiKey ?? defaultKey).trim();

    try {
      final cached = await SessionStore.readCachedPrices();
      if (cached.isNotEmpty) _priceLabels.addAll(cached);

      final curr = await SessionStore.readCurrencyMeta();
      if ((curr['symbol'] ?? '').isNotEmpty) currencySymbol.value = curr['symbol']!;
      if ((curr['code'] ?? '').isNotEmpty) currencyCode.value = curr['code']!;

      if (currencySymbol.value == '\$') {
        final country = PlatformDispatcher.instance.locale.countryCode?.toUpperCase() ?? '';
        if (country == 'IN') {
          currencySymbol.value = '₹';
          currencyCode.value = 'INR';
        } else if (country == 'GB') {
          currencySymbol.value = '£';
          currencyCode.value = 'GBP';
        } else if (['DE', 'FR', 'IT', 'ES', 'NL', 'PT', 'IE', 'AT', 'FI', 'GR', 'BE']
            .contains(country)) {
          currencySymbol.value = '€';
          currencyCode.value = 'EUR';
        }
      }
    } catch (_) {}

    if (key.isEmpty || (configureOverrideForTest == null && !Platform.isAndroid && !Platform.isIOS)) {
      if (kDebugMode) {
        debugPrint('[BillingController] RevenueCat key not configured yet (safe offline mode).');
      }
      return;
    }

    try {
      if (configureOverrideForTest != null) {
        await configureOverrideForTest!(key);
        _ready = true;
        if (_queuedAccountId != null && _queuedAccountId!.isNotEmpty) {
          final uid = _queuedAccountId!;
          _queuedAccountId = null;
          try {
            await logInOverrideForTest?.call(uid);
          } catch (_) {}
        }
        return;
      }

      await Purchases.setLogLevel(kDebugMode ? LogLevel.warn : LogLevel.error);
      await Purchases.configure(PurchasesConfiguration(key));
      _ready = true;

      if (_queuedAccountId != null && _queuedAccountId!.isNotEmpty) {
        final uid = _queuedAccountId!;
        _queuedAccountId = null;
        try {
          await Purchases.logIn(uid);
        } catch (_) {}
      }

      Purchases.addCustomerInfoUpdateListener(_onCustomerInfoChanged);
      await refreshOfferings();
      unawaited(reconcilePurchases());
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[BillingController] Init fallback: $e');
      }
    }
  }

  Future<void> refreshOfferings() async {
    if (!await _ensureReady()) return;
    if (configureOverrideForTest != null) return;
    try {
      final offerings = await Purchases.getOfferings();
      final current = offerings.current;
      if (current != null && current.availablePackages.isNotEmpty) {
        for (final pkg in current.availablePackages) {
          _productCatalog[pkg.storeProduct.identifier] = pkg.storeProduct;
          _priceLabels[pkg.storeProduct.identifier] = pkg.storeProduct.priceString;
        }
        Package? matchedVip = current.lifetime;
        if (matchedVip == null) {
          for (final p in current.availablePackages) {
            final pkgId = p.identifier.toLowerCase();
            final prodId = p.storeProduct.identifier.split(':').first.toLowerCase();
            if (pkgId.contains('lifetime') ||
                pkgId.contains('ad_free') ||
                pkgId.contains('adfree') ||
                prodId == vipProductSku ||
                prodId == 'ads_free_plan') {
              matchedVip = p;
              break;
            }
          }
        }
        _vipPackage = matchedVip;
        if (matchedVip != null && matchedVip.storeProduct.priceString.isNotEmpty) {
          vipDisplayPrice.value = matchedVip.storeProduct.priceString;
          currencyCode.value = matchedVip.storeProduct.currencyCode;
          currencySymbol.value =
              _extractSymbol(matchedVip.storeProduct.priceString, matchedVip.storeProduct.currencyCode);
          catalogReady.value = true;
          unawaited(SessionStore.saveCurrencyMeta(currencyCode.value, currencySymbol.value));
        }
      }
    } catch (_) {}
  }

  Future<bool> buyLifetimeVipPass() async {
    _lastFailureText = null;
    _alreadyOwnedLastAttempt = false;
    final priceText = vipDisplayPrice.value;
    final sku = _vipPackage?.storeProduct.identifier ?? vipProductSku;
    final rawPrice = _vipPackage?.storeProduct.price ?? 2.99;
    final iso = _vipPackage?.storeProduct.currencyCode ?? 'USD';

    unawaited(TelemetryTracker.shared.recordBeginCheckout(
      value: rawPrice,
      currency: iso,
      itemId: sku,
      itemName: _vipPackage?.storeProduct.title.isNotEmpty == true
          ? _vipPackage!.storeProduct.title
          : 'MultiCoin Lifetime Ad-Free Pass',
      itemCategory: 'vip_pass',
    ));
    await TelemetryTracker.shared.recordPurchaseAttempt(sku: sku, price: priceText);

    if (!await _ensureReady()) {
      _lastFailureText = 'Store billing is not configured yet for this build.';
      return false;
    }

    if (_vipPackage == null) await refreshOfferings();
    StoreProduct? directVipProduct = _vipPackage?.storeProduct ?? _productCatalog[vipProductSku];
    if (_vipPackage == null && directVipProduct == null) {
      try {
        final fetched = await _queryStoreProducts(
          [vipProductSku, 'ads_free_plan'],
          ProductCategory.nonSubscription,
        ).timeout(const Duration(seconds: 12), onTimeout: () => []);
        final labels = <String, String>{};
        for (final p in fetched) {
          _storeProduct(p, labels);
        }
        if (labels.isNotEmpty) unawaited(SessionStore.mergeCachedPrices(labels));
        directVipProduct = _productCatalog[vipProductSku] ?? _productCatalog['ads_free_plan'];
      } catch (_) {}
    }
    if (_vipPackage == null && directVipProduct == null) {
      _lastFailureText = 'Ad-Free Pass offer could not be loaded from $_storeLabel.';
      return false;
    }

    try {
      AdsCoordinator.shared.pauseAppOpenResume(const Duration(minutes: 5));
      final purchaseParams = _vipPackage != null
          ? PurchaseParams.package(_vipPackage!)
          : PurchaseParams.storeProduct(directVipProduct!);
      final res = await Purchases.purchase(purchaseParams);
      final info = res.customerInfo;
      final entitled = info.entitlements.all[vipEntitlementKey]?.isActive == true ||
          info.entitlements.active.containsKey(vipEntitlementKey) ||
          info.nonSubscriptionTransactions.any((tx) {
            final base = tx.productIdentifier.split(':').first.toLowerCase();
            return base == sku.split(':').first.toLowerCase() ||
                base == vipProductSku ||
                base == 'ads_free_plan';
          });

      if (!entitled) return false;

      final matchingVipTxs = info.nonSubscriptionTransactions.where((tx) {
        final base = tx.productIdentifier.split(':').first.toLowerCase();
        return base == sku.split(':').first.toLowerCase() ||
            base == vipProductSku ||
            base == 'ads_free_plan';
      }).toList();
      final txId = res.storeTransaction.transactionIdentifier.isNotEmpty
          ? res.storeTransaction.transactionIdentifier
          : (matchingVipTxs.isNotEmpty ? matchingVipTxs.last.transactionIdentifier : '');

      if (_isInvalidGpaOrder(txId)) {
        _lastFailureText = 'Invalid $_storeLabel order ID.';
        return false;
      }

      final ent = info.entitlements.active[vipEntitlementKey] ??
          info.entitlements.all[vipEntitlementKey];
      final localSandbox = ent?.isSandbox == true;

      final serverCheck = await HttpGateway.postJson(
        EndpointRegistry.confirmAdFreePass,
        payload: {if (txId.isNotEmpty) 'transactionId': txId},
        authenticated: true,
        notifyOnError: false,
      );

      if (serverCheck != null && serverCheck['ResponseCode'] == 0) {
        _lastFailureText = (serverCheck['ResponseMessage'] ??
                serverCheck['ResponseMsg'] ??
                serverCheck['message'] ??
                'Purchase verification failed.')
            .toString();
        return false;
      }

      await SessionStore.writeAdFreeStatus(true);
      HttpGateway.broadcastStateRefresh();

      final verified = serverCheck != null && serverCheck['ResponseCode'] == 1;
      final data = serverCheck?['data'] is Map ? serverCheck!['data'] as Map : null;
      final isSandbox = localSandbox || (data?['isSandbox'] == true);
      final confirmedTx = (data?['transactionId'] ?? txId).toString();

      if (verified && !isSandbox && confirmedTx.isNotEmpty) {
        final soldProduct = _vipPackage?.storeProduct ?? directVipProduct!;
        await TelemetryTracker.shared.recordPurchase(
          transactionId: confirmedTx,
          value: soldProduct.price,
          currency: soldProduct.currencyCode,
          itemId: soldProduct.identifier,
          itemName: soldProduct.title.isNotEmpty
              ? soldProduct.title
              : 'MultiCoin Lifetime Ad-Free Pass',
          itemCategory: 'one_time',
        );
        await TelemetryTracker.shared.recordPurchaseSuccess(
          sku: sku,
          price: soldProduct.priceString.isNotEmpty ? soldProduct.priceString : priceText,
          currency: soldProduct.currencyCode.isNotEmpty ? soldProduct.currencyCode : 'USD',
        );
      }
      return true;
    } on PlatformException catch (e) {
      final code = PurchasesErrorHelper.getErrorCode(e);
      if (code == PurchasesErrorCode.purchaseCancelledError) {
        return false;
      }
      final owned = code == PurchasesErrorCode.productAlreadyPurchasedError ||
          (e.message ?? '').toLowerCase().contains('already owned');
      if (owned) {
        _alreadyOwnedLastAttempt = true;
        final restored = await restoreStorePurchases();
        if (restored) return true;
        _lastFailureText = 'You already own the Ad-Free Pass on $_storeLabel. Tap Restore Purchases.';
        return false;
      }
      await TelemetryTracker.shared
          .recordPurchaseFailure(sku: sku, reason: e.message ?? e.toString());
      rethrow;
    } finally {
      AdsCoordinator.shared.pauseAppOpenResume(const Duration(seconds: 3), true);
    }
  }

  Future<void> bindAccount(String accountId) async {
    if (accountId.isEmpty) return;
    unawaited(TelemetryTracker.shared.setUserId(accountId));
    if (!_ready) {
      _queuedAccountId = accountId;
      return;
    }
    try {
      final login = await Purchases.logIn(accountId);
      _onCustomerInfoChanged(login.customerInfo);
      unawaited(reconcilePurchases());
    } catch (_) {}
  }

  Future<void> unbindAccount() async {
    _reconciledKeys.clear();
    _recentOrderId = null;
    _deferredPurchaseMetrics = null;
    _queuedAccountId = null;
    _lastFailureText = null;
    _alreadyOwnedLastAttempt = false;
    unawaited(TelemetryTracker.shared.setUserId(null));
    if (!_ready) return;
    try {
      final info = await Purchases.logOut();
      _onCustomerInfoChanged(info);
    } catch (_) {}
  }

  Future<bool> checkoutSku(String sku) async {
    _lastFailureText = null;
    _alreadyOwnedLastAttempt = false;
    _recentOrderId = null;
    _deferredPurchaseMetrics = null;

    if (!await _ensureReady()) {
      _lastFailureText = '$_storeLabel billing is not yet configured for this build.';
      return false;
    }

    try {
      final isSubHint = _looksLikeSubscription(sku);
      final candidates = _expandCandidates(sku, isSubHint: isSubHint);

      StoreProduct? product = _productCatalog[sku];
      if (product == null) {
        for (final id in candidates) {
          if (_productCatalog.containsKey(id)) {
            product = _productCatalog[id];
            break;
          }
        }
      }

      String? lookupErr;
      if (product == null) {
        final labels = <String, String>{};
        try {
          final fetched = await _queryStoreProducts(
            candidates,
            isSubHint ? ProductCategory.subscription : ProductCategory.nonSubscription,
          ).timeout(const Duration(seconds: 12), onTimeout: () => []);
          for (final p in fetched) {
            _storeProduct(p, labels);
          }
          if (fetched.isEmpty) {
            final alt = await _queryStoreProducts(
              candidates,
              isSubHint ? ProductCategory.nonSubscription : ProductCategory.subscription,
            ).timeout(const Duration(seconds: 8), onTimeout: () => []);
            for (final p in alt) {
              _storeProduct(p, labels);
            }
          }
        } on PlatformException catch (e) {
          lookupErr = e.message ?? e.code;
        } catch (e) {
          lookupErr = e.toString();
        }
        if (labels.isNotEmpty) unawaited(SessionStore.mergeCachedPrices(labels));
        for (final id in candidates) {
          if (_productCatalog.containsKey(id)) {
            product = _productCatalog[id];
            break;
          }
        }
      }

      if (product == null) {
        _lastFailureText = (lookupErr != null && lookupErr.isNotEmpty)
            ? '$_storeLabel billing error ($sku): $lookupErr'
            : 'Product not found in $_storeLabel ($sku).';
        return false;
      }

      final isSub = product.productCategory == ProductCategory.subscription ||
          _looksLikeSubscription(product.identifier);
      final title = product.title.isNotEmpty ? product.title : sku;

      double effectivePrice = product.price;
      String effectiveCurrency = product.currencyCode;
      String effectivePriceStr = product.priceString;
      if (isSub && product.defaultOption != null && product.defaultOption!.pricingPhases.isNotEmpty) {
        final phasePrice = product.defaultOption!.pricingPhases.last.price;
        if (phasePrice.amountMicros > 0) {
          effectivePrice = phasePrice.amountMicros / 1000000.0;
        }
        if (phasePrice.currencyCode.isNotEmpty) {
          effectiveCurrency = phasePrice.currencyCode;
        }
        if (phasePrice.formatted.isNotEmpty) {
          effectivePriceStr = phasePrice.formatted;
        }
      }

      unawaited(TelemetryTracker.shared.recordBeginCheckout(
        value: effectivePrice,
        currency: effectiveCurrency,
        itemId: product.identifier,
        itemName: title,
        itemCategory: isSub ? 'subscription' : 'one_time',
      ));
      unawaited(TelemetryTracker.shared.recordPurchaseAttempt(
        sku: product.identifier,
        price: effectivePriceStr,
      ));

      AdsCoordinator.shared.pauseAppOpenResume(const Duration(minutes: 5));

      PurchaseParams params;
      if (Platform.isAndroid && product.defaultOption != null) {
        params = PurchaseParams.subscriptionOption(product.defaultOption!);
      } else if (Platform.isAndroid &&
          product.subscriptionOptions != null &&
          product.subscriptionOptions!.isNotEmpty) {
        params = PurchaseParams.subscriptionOption(product.subscriptionOptions!.first);
      } else {
        params = PurchaseParams.storeProduct(product);
      }

      final res = await Purchases.purchase(params).timeout(
        const Duration(seconds: 35),
        onTimeout: () => throw TimeoutException('Store checkout timed out'),
      );

      final rootSku = product.identifier.split(':').first.toLowerCase();
      final matchingTxs = res.customerInfo.nonSubscriptionTransactions.where((t) {
        return t.productIdentifier.split(':').first.toLowerCase() == rootSku;
      }).toList();
      final txId = res.storeTransaction.transactionIdentifier.isNotEmpty
          ? res.storeTransaction.transactionIdentifier
          : (matchingTxs.isNotEmpty ? matchingTxs.last.transactionIdentifier : '');

      if (txId.isNotEmpty && _isInvalidGpaOrder(txId)) {
        _lastFailureText = 'Invalid $_storeLabel order ID.';
        _recentOrderId = null;
        _deferredPurchaseMetrics = null;
        return false;
      }

      _recentOrderId = txId.isNotEmpty ? txId : null;
      final isSandboxLocal = res.customerInfo.entitlements.all.values
          .any((e) => e.productIdentifier == product!.identifier && e.isSandbox);

      _deferredPurchaseMetrics = {
        'txId': txId,
        'rawPrice': effectivePrice,
        'currencyCode': effectiveCurrency,
        'productId': product.identifier,
        'productName': title,
        'priceString': effectivePriceStr,
        'isSub': isSub,
        'billingPeriod': isSub ? _detectBillingPeriod(product) : null,
        'isSandboxLocal': isSandboxLocal,
      };
      return true;
    } on PlatformException catch (e) {
      final code = PurchasesErrorHelper.getErrorCode(e);
      if (code == PurchasesErrorCode.purchaseCancelledError) {
        _lastFailureText = null;
        return false;
      }
      final owned = code == PurchasesErrorCode.productAlreadyPurchasedError ||
          (e.message ?? '').toLowerCase().contains('already owned');
      if (owned) {
        _alreadyOwnedLastAttempt = true;
        _lastFailureText = 'You already own this plan in $_storeLabel.';
        return false;
      }
      _lastFailureText = e.message ?? '$_storeLabel purchase failed.';
      unawaited(TelemetryTracker.shared.recordPurchaseFailure(
        sku: sku,
        reason: e.message ?? e.code,
      ));
      return false;
    } on TimeoutException {
      _lastFailureText = '$_storeLabel purchase timed out. Please try again.';
      unawaited(TelemetryTracker.shared.recordPurchaseFailure(
        sku: sku,
        reason: 'timeout',
      ));
      return false;
    } catch (e) {
      _lastFailureText = 'Unexpected billing error ($e).';
      unawaited(TelemetryTracker.shared.recordPurchaseFailure(
        sku: sku,
        reason: e.toString(),
      ));
      return false;
    } finally {
      AdsCoordinator.shared.pauseAppOpenResume(const Duration(seconds: 3), true);
    }
  }

  Future<bool> restoreStorePurchases() async {
    if (!await _ensureReady()) {
      final saved = await SessionStore.readAdFreeStatus();
      await TelemetryTracker.shared.recordRestoreOutcome(saved);
      return saved;
    }
    try {
      AdsCoordinator.shared.pauseAppOpenResume(const Duration(seconds: 30));
      final info = await Purchases.restorePurchases();
      final entitled = info.entitlements.all[vipEntitlementKey]?.isActive == true ||
          info.entitlements.active.containsKey(vipEntitlementKey) ||
          info.nonSubscriptionTransactions.any((tx) =>
              tx.productIdentifier == vipProductSku ||
              tx.productIdentifier == 'ads_free_plan');

      await SessionStore.writeAdFreeStatus(entitled);
      await TelemetryTracker.shared.recordRestoreOutcome(entitled);
      if (entitled) {
        unawaited(HttpGateway.postJson(
          EndpointRegistry.confirmAdFreePass,
          payload: const {'isSync': true},
          authenticated: true,
          notifyOnError: false,
        ));
      }
      await reconcilePurchases();
      return entitled;
    } catch (_) {
      return false;
    } finally {
      AdsCoordinator.shared.pauseAppOpenResume(const Duration(seconds: 3), true);
    }
  }

  void _onCustomerInfoChanged(CustomerInfo info) {
    // Ignore anonymous startup snapshots so they never wipe a signed-in VIP user's status before bindAccount completes
    if (info.originalAppUserId.startsWith(r'$RCAnonymousID:')) {
      return;
    }
    final entitled = info.entitlements.all[vipEntitlementKey]?.isActive == true ||
        info.entitlements.active.containsKey(vipEntitlementKey) ||
        info.nonSubscriptionTransactions.any((tx) {
          final base = tx.productIdentifier.split(':').first.toLowerCase();
          return base == vipProductSku || base == 'ads_free_plan';
        });
    SessionStore.writeAdFreeStatus(entitled);
    unawaited(reconcilePurchases());
  }

  Future<void> reconcilePurchases() async {
    if (!_ready || _reconciling) return;
    _reconciling = true;
    bool anySynced = false;
    try {
      final token = await SessionStore.readAuthToken();
      if (token == null || token.isEmpty) return;

      final info = await Purchases.getCustomerInfo();
      if (info.originalAppUserId.startsWith(r'$RCAnonymousID:')) return;

      final activeEnts = info.entitlements.active.keys.toSet();
      final purchased = info.allPurchasedProductIdentifiers.toSet();
      final normalizedPurchased = purchased.map((s) => s.split(':').first.toLowerCase()).toSet();
      final normalizedActiveSubs = info.activeSubscriptions.map((s) => s.split(':').first.toLowerCase()).toSet();

      // Sync Lifetime Ad-Free VIP if entitled in Play/RevenueCat
      final vipEntitled = activeEnts.contains(vipEntitlementKey) ||
          info.entitlements.all[vipEntitlementKey]?.isActive == true ||
          normalizedPurchased.contains(vipProductSku) ||
          normalizedPurchased.contains('ads_free_plan');
      if (vipEntitled && !_reconciledKeys.contains(vipProductSku)) {
        _reconciledKeys.add(vipProductSku);
        final vipTxMatches = info.nonSubscriptionTransactions.where((t) {
          final base = t.productIdentifier.split(':').first.toLowerCase();
          return base == vipProductSku || base == 'ads_free_plan';
        }).toList();
        final vipTxId = vipTxMatches.isNotEmpty ? vipTxMatches.last.transactionIdentifier : null;
        final res = await HttpGateway.postJson(
          EndpointRegistry.confirmAdFreePass,
          payload: {
            'isSync': true,
            if (vipTxId != null && vipTxId.isNotEmpty) 'transactionId': vipTxId,
          },
          authenticated: true,
          notifyOnError: false,
        );
        if (res != null && res['ResponseCode'] == 1) {
          await SessionStore.writeAdFreeStatus(true);
          anySynced = true;
        } else {
          _reconciledKeys.remove(vipProductSku);
        }
      }

      for (final sym in ['ltc', 'xmr', 'eth']) {
        final unlockSku = 'unlock_coin_$sym';
        if (_reconciledKeys.contains(unlockSku)) continue;
        final owned = activeEnts.contains('coin_unlock_$sym') ||
            normalizedPurchased.contains(unlockSku) ||
            info.nonSubscriptionTransactions.any((t) => t.productIdentifier.split(':').first.toLowerCase() == unlockSku);
        if (owned) {
          _reconciledKeys.add(unlockSku);
          final upper = sym.toUpperCase();
          if (!HttpGateway.unlockedAssets.contains(upper)) {
            final res = await HttpGateway.postJson(
              EndpointRegistry.unlockAsset,
              payload: {'coinSymbol': upper, 'isSync': true},
              authenticated: true,
              notifyOnError: false,
            );
            if (res != null && res['ResponseCode'] == 1) {
              await HttpGateway.unlockAssetLocally(upper);
              anySynced = true;
            } else {
              _reconciledKeys.remove(unlockSku);
            }
          }
        }
        for (final sym in ['btc', 'usdt', 'eth', 'ltc', 'xmr']) {
          final autoSku = 'auto_miner_$sym';
          if (purchased.contains(autoSku)) {
            final key = 'reconcile_$autoSku';
            if (_reconciledKeys.contains(key)) continue;
            _reconciledKeys.add(key);
            final nonSubMatches = info.nonSubscriptionTransactions
                .where((t) => t.productIdentifier.split(':').first.toLowerCase() == autoSku)
                .toList();
            final txId = nonSubMatches.isNotEmpty ? nonSubMatches.last.transactionIdentifier : null;
            final res = await HttpGateway.postJson(
              EndpointRegistry.activateAutoMiner,
              payload: {
                'coinSymbol': sym.toUpperCase(),
                'storeProductId': autoSku,
                'isSync': true,
                if (txId != null && txId.isNotEmpty) 'transactionId': txId,
              },
              authenticated: true,
              notifyOnError: false,
            );
            if (res != null && res['ResponseCode'] == 1) {
              anySynced = true;
            } else {
              _reconciledKeys.remove(key);
            }
          }
        }
      }

      for (final rawSku in purchased) {
        final baseSku = rawSku.split(':').first.toLowerCase();
        if (baseSku.startsWith('weekly_miner_') ||
            baseSku.startsWith('monthly_miner_') ||
            baseSku.startsWith('perm_buy_')) {
          final isSub = baseSku.startsWith('weekly_') || baseSku.startsWith('monthly_');
          final subOk = normalizedActiveSubs.contains(baseSku) ||
              info.entitlements.active.values.any((e) => e.productIdentifier.split(':').first.toLowerCase() == baseSku);
          final nonSubMatches = info.nonSubscriptionTransactions
              .where((t) => t.productIdentifier.split(':').first.toLowerCase() == baseSku)
              .toList();
          if (!isSub || subOk || nonSubMatches.isNotEmpty) {
            final txId = nonSubMatches.isNotEmpty ? nonSubMatches.last.transactionIdentifier : null;
            final key = '${baseSku}_${txId ?? 'active'}';
            if (_reconciledKeys.contains(key)) continue;
            _reconciledKeys.add(key);

            final res = await HttpGateway.postJson(
              EndpointRegistry.activateRigPlan,
              payload: {
                'storeProductId': rawSku,
                'isCoinUnlocked': true,
                'isSync': true,
                if (txId != null && txId.isNotEmpty) 'transactionId': txId,
              },
              authenticated: true,
              notifyOnError: false,
            );
            if (res != null && res['ResponseCode'] == 1) {
              anySynced = true;
            } else {
              _reconciledKeys.remove(key);
            }
          }
        }
      }
      if (anySynced) {
        HttpGateway.broadcastStateRefresh();
      }
    } catch (_) {
    } finally {
      _reconciling = false;
    }
  }
}
