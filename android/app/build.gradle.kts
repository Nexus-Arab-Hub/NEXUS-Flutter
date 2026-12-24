plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// An opt-in side-by-side install for testing against a differently signed app.
val searchPreview = providers.environmentVariable("NEXUS_SEARCH_PREVIEW").orNull == "true"

// FCM push needs android/app/google-services.json (Firebase console ->
// Project settings -> Android app "com.example.untitled"). Without it the
// app still builds and runs, with WebSocket notifications only.
if (!searchPreview && file("google-services.json").exists()) {
    apply(plugin = "com.google.gms.google-services")
} else {
    logger.warn("FCM push notifications are disabled for this build.")
}

android {
    namespace = "com.example.untitled"
    compileSdk = 36
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        isCoreLibraryDesugaringEnabled = true
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = if (searchPreview) "com.example.untitled.search" else "com.example.untitled"
        manifestPlaceholders["nexusLabel"] = if (searchPreview) "Nexus Search" else "Nexus"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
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
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")

    // Only to compile NexusMessagingService; the firebase_messaging plugin
    // brings the library itself, in the version named by firebase_core.
    val firebaseBom = rootProject.project(":firebase_core").property("FirebaseSDKVersion")
    compileOnly(platform("com.google.firebase:firebase-bom:$firebaseBom"))
    compileOnly("com.google.firebase:firebase-messaging")
}
