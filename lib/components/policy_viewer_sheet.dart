import 'package:flutter/material.dart';
import '../data/remote/endpoint_registry.dart';
import '../engine/ads_coordinator.dart';
import 'in_app_browser_page.dart';

class PolicyViewerSheet {
  PolicyViewerSheet._();

  static void openPrivacyPolicy(BuildContext context) {
    final includeWallet = AdsCoordinator.shared.showWalletTab;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => InAppBrowserPage(
          heading: "Privacy Policy",
          targetUrl: EndpointRegistry.privacyDocUrl,
          offlineCopy: _buildOfflinePrivacyCopy(includeWallet: includeWallet),
        ),
      ),
    );
  }

  static void openTerms(BuildContext context) {
    final includeWallet = AdsCoordinator.shared.showWalletTab;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => InAppBrowserPage(
          heading: "Terms & Conditions",
          targetUrl: EndpointRegistry.termsDocUrl,
          offlineCopy: _buildOfflineTermsCopy(includeWallet: includeWallet),
        ),
      ),
    );
  }

  static String _buildOfflinePrivacyCopy({required bool includeWallet}) => """
1. Overview
MultiCoin respects your privacy and safeguards your personal data. This policy explains how we collect, use, and protect your information when you use MultiCoin.

2. Information We Collect
• Account Credentials: Username, email address, and encrypted password hash.
• Device Diagnostics: Anonymous install identifier used strictly for session security and anti-abuse protection.
• Cloud Mining Telemetry: 12-hour virtual cycle timestamps, cloud rig configurations, in-app balances, and daily streak claims.${includeWallet ? '\n• Wallet Addresses: Public cryptocurrency addresses voluntarily submitted by users. We never request or store private keys or seed phrases.' : ''}

3. Advertising & Analytics
MultiCoin uses Google AdMob and Firebase Analytics to serve ads and measure app performance. Regional users (EEA/UK/CH/US states) can manage ad privacy preferences anytime under Account → Ad Privacy & Consent.

4. Cloud Resource Simulation
To preserve phone battery health and prevent hardware wear, MultiCoin operates as a remote cloud-mining simulation and virtual hashrate management experience rather than physical on-device cryptocurrency mining.

5. Security & Deletion Rights
All communications run over TLS HTTPS. You may permanently delete your account and all associated data anytime inside the Account tab via "Delete My Account".
""";

  static String _buildOfflineTermsCopy({required bool includeWallet}) => """
1. Acceptance
By creating an account or using MultiCoin, you agree to these Terms & Conditions.

2. Cloud Mining Experience
MultiCoin provides an interactive multi-asset cloud mining simulation and virtual hashrate management platform. All speeds, hardware upgrades, and 12-hour cycles operate remotely without using device CPU or battery.

3. Eligibility & Conduct
• You must be at least 18 years old.
• Bots, emulators, modified APKs, or multi-account abuse are strictly prohibited and result in account termination.${includeWallet ? '\n\n4. Asset Transfers\n• Minimum thresholds apply per supported asset.\n• Users are responsible for verifying recipient addresses before submitting any transfer request.' : ''}
""";
}
