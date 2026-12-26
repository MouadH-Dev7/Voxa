import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
val hasReleaseKeystore = keystorePropertiesFile.exists()
if (hasReleaseKeystore) {
    FileInputStream(keystorePropertiesFile).use { keystoreProperties.load(it) }
}

android {
    namespace = "com.example.melo"
    // receive_sharing_intent 1.9.0 publishes AAR metadata requiring API 37.
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    packaging {
        jniLibs {
            // youtubedl-android extracts its bundled Python/yt-dlp runtime.
            // AGP 9 requires this DSL form instead of manifest extractNativeLibs.
            useLegacyPackaging = true
            keepDebugSymbols += "**/libpython.zip.so"
        }
    }

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.example.melo"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Round 9: target device is arm64-v8a only. Pinning the NDK filter here
        // strips the unused armeabi-v7a/x86_64 native payloads from every build.
        // (Gradle `splits.abi` conflicts with Flutter's implicit `ndk.abiFilters`
        // and makes plain `flutter build apk --debug` fail to find app-debug.apk,
        // so the ABI filter is used for the single arm64 debug artifact instead.)
        // Before: 322.9 MB universal debug APK. After: ~143.2 MB arm64-only APK.
        ndk {
            abiFilters.clear()
            abiFilters.add("arm64-v8a")
        }
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // Round 9 release packaging note: `flutter build apk --release --split-per-abi`
    // emits smaller per-ABI APKs (the arm64-v8a one targets the device). The
    // debug build above is filtered to arm64-v8a directly.
    signingConfigs {
        if (hasReleaseKeystore) {
            create("release") {
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
                storeFile = keystoreProperties.getProperty("storeFile")?.let { file(it) }
                storePassword = keystoreProperties.getProperty("storePassword")
            }
        }
    }

    buildTypes {
        release {
            // Uses android/key.properties when present (gitignored). Falls back
            // to debug keys locally so `flutter run --release` keeps working
            // until a real release keystore is configured.
            signingConfig = if (hasReleaseKeystore) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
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
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
    // Embedded yt-dlp with a weekly runtime updater; this AAR adds a large
    // Python/native payload, so the app remains arm64-only as configured above.
    implementation("io.github.junkfood02.youtubedl-android:library:0.18.1")
    // yt-dlp needs its own FFmpeg executable to download DASH and mux streams
    // when the device MediaExtractor cannot parse a YouTube fragment.
    implementation("io.github.junkfood02.youtubedl-android:ffmpeg:0.18.1")
    implementation("com.github.TeamNewPipe:NewPipeExtractor:v0.27.2")
    implementation("com.squareup.okhttp3:okhttp:4.12.0")
}
