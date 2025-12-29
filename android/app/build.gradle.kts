// android/app/build.gradle.kts

import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after Android & Kotlin plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Load signing properties from android/key.properties (if present)
val keystoreProperties = Properties().apply {
    val propsFile = rootProject.file("key.properties")
    if (propsFile.exists()) {
        load(FileInputStream(propsFile))
    }
}

android {
    namespace = "com.sksami.fivecardsjay"

    // SDKs provided by the Flutter Gradle plugin
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    defaultConfig {
        applicationId = "com.sksami.fivecardsjay"

        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion

        // Use Flutter's versionCode/versionName from local.properties
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // --- Signing for release using key.properties (alias SKSami) ---
    signingConfigs {
        create("release") {
            val storeFilePath = keystoreProperties.getProperty("storeFile")
            if (storeFilePath != null) {
                storeFile = file(storeFilePath)
                storePassword = keystoreProperties.getProperty("storePassword")
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        getByName("debug") {
            // default debug config
        }
        getByName("release") {
            // Use release signing if key.properties is present
            signingConfig = signingConfigs.getByName("release")
            isMinifyEnabled = false
            isShrinkResources = false
        }
    }

    // Java compatibility (JDK 17)
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
}

// Modern Kotlin toolchain (instead of deprecated jvmTarget)
kotlin {
       jvmToolchain(17)
}

// Flutter module location
flutter {
    source = "../.."
	}







