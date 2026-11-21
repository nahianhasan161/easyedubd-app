import java.util.Properties
import java.io.FileInputStream

plugins {
    id("com.android.application")
    id("dev.flutter.flutter-gradle-plugin")
}

val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")

if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

android {
    namespace = "com.easyeducationbd.app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    signingConfigs {
        create("release") {
            if (keystorePropertiesFile.exists()) {
                storeFile = rootProject.file(keystoreProperties["storeFile"] as String)
                storePassword = keystoreProperties["storePassword"] as String
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
            }
        }
    }

    defaultConfig {
        applicationId = "com.easyeducationbd.app"
        // PostHog requires Android 6.0 (API 23) or higher. Older devices
        // will see "device not compatible" in the Play Store and the
        // PostHog SDK will refuse to initialize at runtime.
        // VdoCipher DRM player needs API 24+.
        minSdk = maxOf(flutter.minSdkVersion, 24)
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        // Include 32-bit and 64-bit ABIs so the app installs on all
        // Android devices. Without this, the Play Store shows "device
        // not compatible" for any device whose CPU architecture isn't
        // included in the AAB. This is the #1 cause of "not compatible"
        // reports in markets like Bangladesh where 32-bit devices are
        // still common.
        ndk {
            abiFilters += listOf("armeabi-v7a", "arm64-v8a", "x86_64")
        }
    }

    buildTypes {
        release {

        isMinifyEnabled = false

        isShrinkResources = false

        signingConfig = signingConfigs.getByName("release")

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
    // Theme.AppCompat for the launch/normal themes (VdoCipher player).
    implementation("androidx.appcompat:appcompat:1.7.0")
}
