plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.privault.app.privault"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.privault.app.privault"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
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

// Automatically produce build/app/outputs/flutter-apk/Privault_v<version>.apk on release builds
tasks.matching { it.name == "assembleRelease" }.configureEach {
    val buildDirFile = layout.buildDirectory.asFile
    val versionNameValue = flutter.versionName
    doLast {
        val flutterApkDir = buildDirFile.get().resolve("outputs/flutter-apk")
        val releaseApk = flutterApkDir.resolve("app-release.apk").takeIf { it.exists() }
            ?: buildDirFile.get().resolve("outputs/apk/release/app-release.apk")
        if (releaseApk.exists()) {
            flutterApkDir.mkdirs()
            val targetApk = flutterApkDir.resolve("Privault_v${versionNameValue}.apk")
            releaseApk.copyTo(targetApk, overwrite = true)
            println("Copied release APK to: ${targetApk.absolutePath}")
        }
    }
}
