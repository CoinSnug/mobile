plugins {
    id("com.android.application")
    id("kotlin-android")
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.coinsnug.wallet"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }
    // Flutter's ARM64 debug engine also supplies a developer-only Vulkan
    // validation layer. This target needs only libflutter.so on each CPU.
    packaging {
        jniLibs.excludes.add("**/libVkLayer_khronos_validation.so")
    }

    signingConfigs {
        create("localBitcoin") {
            storeFile = file(requireNotNull(System.getenv("CS_BTC_FILE")))
            storePassword = requireNotNull(System.getenv("CS_BTC_PASS"))
            keyAlias = "coinsnugbtc"
            keyPassword = requireNotNull(System.getenv("CS_BTC_PASS"))
        }
    }
    buildTypes {
        getByName("release") {
            signingConfig = signingConfigs.getByName("localBitcoin")
            isDebuggable = false
            isMinifyEnabled = false
            isShrinkResources = false
        }
    }
    defaultConfig {
        applicationId = "com.coinsnug.wallet.bitcoin"
        minSdk = 30
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }
}

androidComponents { beforeVariants { if (it.buildType != "release") it.enable = false } }
flutter { source = "../.." }

dependencies {
    implementation(files("libs/zxing-core-3.5.3.jar"))
}
