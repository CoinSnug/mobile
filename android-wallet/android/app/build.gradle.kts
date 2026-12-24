import java.util.Base64

plugins {
    id("com.android.application")
    id("dev.flutter.flutter-gradle-plugin")
}

// Keep the Dart and native sides in the same build mode. Distribution
// bundles must never contain the private pre-listing USB review mode.
val localReview = providers.gradleProperty("dart-defines").orNull.orEmpty()
    .split(",").contains(Base64.getEncoder().encodeToString("COINSNUG_LOCAL_REVIEW=true".toByteArray()))
if (localReview) {
    require(gradle.startParameter.taskNames.isNotEmpty() &&
        gradle.startParameter.taskNames.all { it.substringAfterLast(':').equals("assembleRelease", true) }) {
        "Local review is restricted to the private release APK task"
    }
}

android {
    buildFeatures { buildConfig = true }
    namespace = "com.coinsnug.wallet"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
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
        buildConfigField("boolean", "COINSNUG_LOCAL_REVIEW", localReview.toString())
        applicationId = "com.coinsnug.wallet.bitcoin"
        minSdk = 30
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }
}

kotlin {
    compilerOptions { jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17 }
}

androidComponents { beforeVariants { if (it.buildType != "release") it.enable = false } }
flutter { source = "../.." }

dependencies {
    implementation("com.google.android.play:app-update:2.1.0")
    implementation(files("libs/zxing-core-3.5.3.jar"))
}
