plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.example.sewaan"
    // Dipin eksplisit = nilai efektif Flutter 3.50.2 saat ini
    // (FlutterExtension.kt: compile 36, min 24, target 36) agar
    // perilaku izin/notifikasi tidak berubah diam-diam saat
    // Flutter naik. Naikkan hanya dengan keputusan sadar + uji.
    compileSdk = 36
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        isCoreLibraryDesugaringEnabled = true
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.example.sewaan"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = 24
        targetSdk = 36
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    flavorDimensions.add("app")

    productFlavors {
        create("consumer") {
            dimension = "app"
            applicationId = "com.example.sewaan"
            manifestPlaceholders["appName"] = "SEWAAN"
        }
        create("partner") {
            dimension = "app"
            applicationIdSuffix = ".mitra"
            manifestPlaceholders["appName"] = "SEWAAN MITRA"
        }
    }

    // Signing release tetap (keystore SEWAAN, hanya ada di GitHub Secrets).
    // Bila env var tidak ada (build lokal tanpa secret), konfigurasi ini
    // dibiarkan kosong dan build release memakai debug key seperti semula.
    signingConfigs {
        create("release") {
            val keystorePath = System.getenv("ANDROID_KEYSTORE_PATH")
            val keystorePassword = System.getenv("ANDROID_KEYSTORE_PASSWORD")
            val keyAlias = System.getenv("ANDROID_KEY_ALIAS")
            val keyPassword = System.getenv("ANDROID_KEY_PASSWORD")
            if (keystorePath != null && keystorePassword != null
                && keyAlias != null && keyPassword != null
            ) {
                storeFile = file(keystorePath)
                storeType = "PKCS12"
                storePassword = keystorePassword
                this.keyAlias = keyAlias
                this.keyPassword = keyPassword
            }
        }
    }

    lint {
        checkReleaseBuilds = false
    }

    buildTypes {
        release {
            // Pakai keystore release tetap bila env var tersedia (build Actions);
            // bila tidak, tetap memakai debug key supaya `flutter run --release` lokal jalan.
            val hasReleaseKey = System.getenv("ANDROID_KEYSTORE_PATH") != null
                    && System.getenv("ANDROID_KEYSTORE_PASSWORD") != null
                    && System.getenv("ANDROID_KEY_ALIAS") != null
                    && System.getenv("ANDROID_KEY_PASSWORD") != null
            signingConfig = if (hasReleaseKey) signingConfigs.getByName("release")
            else signingConfigs.getByName("debug")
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
}
