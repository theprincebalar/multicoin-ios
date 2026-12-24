import java.util.Properties
import java.io.FileInputStream
import org.gradle.api.GradleException

plugins {
    id("com.android.application")
    id("dev.flutter.flutter-gradle-plugin")
}

// Automatically apply Google Services plugin once MultiCoin's google-services.json is placed in android/app/
if (file("google-services.json").exists()) {
    apply(plugin = "com.google.gms.google-services")
}

val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    FileInputStream(keystorePropertiesFile).use { keystoreProperties.load(it) }
}

val testAdMobAppId = "ca-app-pub-3940256099942544~3347511713"
val configuredAdMobAppId = (
    (keystoreProperties["admobAppId"] as String?)?.takeIf { it.isNotBlank() }
        ?: (project.findProperty("ADMOB_APP_ID") as String?)?.takeIf { it.isNotBlank() }
        ?: System.getenv("ADMOB_APP_ID")?.takeIf { it.isNotBlank() }
        ?: ""
).trim()

gradle.taskGraph.whenReady {
    val isReleaseTask = allTasks.any { it.name.contains("Release", ignoreCase = true) }
    if (isReleaseTask && configuredAdMobAppId.isEmpty()) {
        throw GradleException(
            "Release build blocked: configure admobAppId (ca-app-pub-XXXX~YYYY) in android/key.properties or ADMOB_APP_ID env/property."
        )
    }
    if (isReleaseTask && configuredAdMobAppId.startsWith("ca-app-pub-3940256099942544")) {
        logger.warn("WARNING: Building release with Google TEST AdMob App ID ($configuredAdMobAppId). Replace admobAppId in android/key.properties before production rollout.")
    }
}

android {
    namespace = "com.multicoin.bitcoin.miner.btc.mining.app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.multicoin.bitcoin.miner.btc.mining.app"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        manifestPlaceholders["admobAppId"] = if (configuredAdMobAppId.isNotEmpty()) configuredAdMobAppId else testAdMobAppId
    }

    signingConfigs {
        create("release") {
            keyAlias = keystoreProperties["keyAlias"] as String?
            keyPassword = keystoreProperties["keyPassword"] as String?
            val keyStoreFileName = keystoreProperties["storeFile"] as String?
            if (!keyStoreFileName.isNullOrBlank()) {
                storeFile = file(keyStoreFileName)
            }
            storePassword = keystoreProperties["storePassword"] as String?
        }
    }

    buildTypes {
        debug {
            manifestPlaceholders["admobAppId"] = testAdMobAppId
        }
        release {
            if (keystorePropertiesFile.exists()) {
                signingConfig = signingConfigs.getByName("release")
            }
            isMinifyEnabled = true
            isShrinkResources = true
            manifestPlaceholders["admobAppId"] = configuredAdMobAppId
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

dependencies {
    implementation("androidx.cardview:cardview:1.0.0")
    implementation("com.google.android.material:material:1.12.0")
    implementation("androidx.work:work-runtime-ktx:2.10.0")
}
