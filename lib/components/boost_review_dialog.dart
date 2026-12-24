import 'dart:async';
import 'package:flutter/material.dart';
import 'package:in_app_review/in_app_review.dart';
import '../data/local/session_store.dart';
import '../engine/ads_coordinator.dart';
import '../engine/telemetry_tracker.dart';

/// Apple App Store Guideline 5.6.1 Compliant Post-Boost Rating Coordinator.
///
/// On iOS, we NEVER manipulate ratings, NEVER gate/block boost activation behind a
/// star prompt, and NEVER filter 1–3 star users away from Apple's native rating sheet.
/// Instead, once a user completes watching a 2x Turbo Boost ad and their boost is active,
/// we politely invoke Apple's native StoreKit rating dialog ONCE (respecting both the
/// iOS Admin Panel global toggle and per-user override).
class BoostReviewDialog {
  BoostReviewDialog._();

  @visibleForTesting
  static Future<void> Function()? requestNativeReviewOverrideForTest;

  /// Never gates or blocks boost activation on iOS.
  static Future<bool> ensureReviewedBeforeBoost(
    BuildContext context, {
    required String ticker,
  }) async {
    return true;
  }

  /// Invokes Apple's native in-app review prompt ONCE after a 2x Turbo Boost ad
  /// has been watched and activated. Returns `true` if the native review prompt
  /// was requested, or `false` if disabled / already prompted.
  static Future<bool> requestPostBoostNativeReview({
    required String ticker,
  }) async {
    if (!AdsCoordinator.shared.boostReviewEnabled) return false;
    if (await SessionStore.readBoostReviewDisabled()) return false;
    if (await SessionStore.hasCompletedBoostReview()) return false;

    await SessionStore.markBoostReviewCompleted();

    unawaited(
      TelemetryTracker.shared.recordBoostReviewAction(
        action: 'post_boost_native_requested',
        asset: ticker,
      ),
    );

    try {
      AdsCoordinator.shared.pauseAppOpenResume(const Duration(seconds: 12));
      if (requestNativeReviewOverrideForTest != null) {
        await requestNativeReviewOverrideForTest!();
        return true;
      }
      final inAppReview = InAppReview.instance;
      final available = await inAppReview
          .isAvailable()
          .timeout(const Duration(seconds: 3), onTimeout: () => false);
      if (available) {
        await inAppReview
            .requestReview()
            .timeout(const Duration(seconds: 6), onTimeout: () {});
        return true;
      }
    } catch (_) {}

    return false;
  }
}
