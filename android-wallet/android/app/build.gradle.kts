import java.util.Base64

plugins {
    id("com.android.application")
    id("dev.flutter.flutter-gradle-plugin")
}

// A distribution bundle must always use the Play update service.
val coinSnugDefines = providers.gradleProperty("dart-defines").orNull.orEmpty().split(",")
fun coinSnugFlag(name: String) = coinSnugDefines.contains(
    Base64.getEncoder().encodeToString("$name=true".toByteArray()))
val localReview = coinSnugFlag("COINSNUG_LOCAL_REVIEW")
val directApk = coinSnugFlag("COINSNUG_DIRECT_APK")
require(!(localReview && directApk)) { "Select exactly one APK channel" }
val directCert = if (directApk) requireNotNull(System.getenv("CS_DIRECT_CERT_SHA256")) else ""
if (directApk) require(Regex("[0-9a-f]{64}").matches(directCert)) { "Expected direct signer digest" }
if (localReview || directApk) {
    require(gradle.startParameter.taskNames.isNotEmpty() &&
        gradle.startParameter.taskNames.all { it.substringAfterLast(':').equals("assembleRelease", true) }) {
        "Direct and private review builds are restricted to release APKs"
    }
}

android {
    buildFeatures { buildConfig = true }
    // Only the local APK needs visibility of the package that initiated adb.
    if (localReview) {
        sourceSets.getByName("release").manifest.srcFile("src/localReview/AndroidManifest.xml")
    }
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
        buildConfigField("boolean", "COINSNUG_DIRECT_APK", directApk.toString())
        buildConfigField("String", "CS_DIRECT_CERT_SHA256", "\"$directCert\"")
        manifestPlaceholders["coinSnugChannel"] = if (directApk) "direct" else if (localReview) "usb" else "play"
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
