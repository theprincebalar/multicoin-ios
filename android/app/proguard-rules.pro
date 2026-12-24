# WorkManager & Room (Prevents WorkDatabase crash on app startup)
-keep class androidx.work.impl.** { *; }
-dontwarn androidx.work.impl.**
-keep class * extends androidx.room.RoomDatabase { *; }
-keep class * extends androidx.work.InputMerger { <init>(); }
-keep class * extends androidx.work.ListenableWorker {
    public <init>(android.content.Context, androidx.work.WorkerParameters);
}
-keep class androidx.startup.** { *; }

# Firebase
-keep class com.google.firebase.** { *; }
-dontwarn com.google.firebase.**
-keep class com.google.firebase.installations.** { *; }
-keep class com.google.firebase.messaging.** { *; }

# RevenueCat & Google Play Billing Client
-keep class com.revenuecat.purchases.** { *; }
-dontwarn com.revenuecat.purchases.**
-keep class com.revenuecat.purchases_flutter.** { *; }
-dontwarn com.revenuecat.purchases_flutter.**
-keep class com.android.billingclient.** { *; }
-dontwarn com.android.billingclient.**

# Google Mobile Ads & UMP Consent
-keep class com.google.android.gms.ads.** { *; }
-dontwarn com.google.android.gms.ads.**
-keep class com.google.android.ump.** { *; }
-dontwarn com.google.android.ump.**
-keep class io.flutter.plugins.googlemobileads.** { *; }

# App Specific Native Ad Factories & Activities (survives R8 shrinking)
-keep class com.multicoin.bitcoin.miner.btc.mining.app.** { *; }
-keep class * extends io.flutter.embedding.android.FlutterActivity { *; }
-keep class * implements io.flutter.plugins.googlemobileads.NativeAdFactory { *; }
