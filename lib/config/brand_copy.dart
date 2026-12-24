import 'dart:io';
import 'package:flutter/foundation.dart';

class BrandCopy {
  BrandCopy._();

  static const String brandTitle = "MultiCoin";
  static const String brandMotto = "Multi-Asset Cloud Hashrate & Market Suite";
  static const String releaseTag = "1.0.0+1";

  @visibleForTesting
  static bool? forceIosForTest;

  static String get storePlatformName =>
      (forceIosForTest ?? Platform.isIOS) ? "App Store" : "Google Play";

  // Bottom Navigation Labels
  static const String tabMining = "Mine";
  static const String tabIntel = "Intel";
  static const String tabStore = "Rigs";
  static const String tabWallet = "Wallet";
  static const String tabAccount = "Account";

  // Mining Hub Copy
  static const String cloudLiveLabel = "CLOUD LIVE";
  static const String hashSpeedHeading = "Hash Power";
  static const String hashUnit = "TH/s";
  static const String launchCycleCta = "Start Cycle";
  static const String boostActionCta = "2x Turbo";

  // Rig Store Copy
  static const String storeHeading = "Cloud Hardware Store";
  static const String storeLead =
      "Upgrade your remote cloud rig capacity to expand your multi-coin hashrate fleet.";
  static const String efficiencyTag = "Efficiency";
  static const String powerTag = "Power";

  // Wallet Copy
  static const String ledgerHeading = "Asset Ledger";
  static const String withdrawCta = "Request Withdrawal";
  static const String recipientAddressLabel = "Recipient Wallet Address";
  static const String withdrawAmountLabel = "Withdrawal Amount";

  // Auth Copy
  static const String signInTab = "Sign In";
  static const String signUpTab = "Create Account";
  static const String emailFieldLabel = "Email Address";
  static const String passwordFieldLabel = "Password";
  static const String handleFieldLabel = "Username";

  // Store Metadata
  static const String androidPackageId = "com.multicoin.bitcoin.miner.btc.mining.app";
  static const String storeListingUrl =
      "https://play.google.com/store/apps/details?id=$androidPackageId";
}
