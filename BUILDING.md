# Build and review

CoinSnug **12.8.60** targets version **1.0.132**, build **135**, on Android and iPhone.

Use a separate machine or clean VM with no wallet data, signing keys, developer tokens or active store accounts. Read the scripts before running them. Dependency installation can contact package repositories. Both apps can use mainnet services for multiple assets. Use only disposable test wallets.

## Verify the source

Use Git, Python 3.10+ and the official [Flutter SDK archive](https://docs.flutter.dev/install/archive). Check `flutter --version --machine` in each platform shell. On Windows, use `py -3` wherever the examples use `python3`.

| Platform | Flutter stable | Framework revision | Dart |
| --- | --- | --- | --- |
| Android | 3.50.4 | `fd84ba6db81a704a5cc59ea539c3ecc244c930b3` | 3.14.4 |
| iPhone | 3.41.5 | `2c9eb20739dfec95e2c74bd3dfa4601b0a8a36aa` | 3.11.3 |

From the repository root, before any builds, run the following.

```sh
python3 -IB tools/verify.py --fresh
python3 -IB android-wallet/tools/check_android.py
python3 -IB tools/check_ios.py
python3 -IB android-wallet/tools/verify_android_payments.py
python3 -IB ios-wallet/tools/verify_ios_payments.py
python3 -IB tools/review_android.py --prepare-only

# Flutter 3.50.4 on PATH
python3 -IB tools/check_flutter.py android-wallet
# In a shell with Flutter 3.41.5 on PATH
python3 -IB tools/check_flutter.py ios-wallet
```

The six Python commands above the Flutter section work offline without a mobile SDK. They cover file integrity, project checks, synthetic Bitcoin payment matching and unsigned Android staging. They do not compile either app or run Flutter or Bitcoin Core.

The verifier checks file bytes against `SHA256SUMS`. Supply `--expected` followed by the digest from a trusted, independent source to pin the manifest. A checksum inside the same download cannot authenticate its publisher. Use `--fresh` only on an untouched checkout. The default check allows extra build files. On a clean initial import `--staged` also checks Git's index and the Android launcher's executable bit.

The Flutter checker enforces each lockfile, runs analysis and processes up to 16 test files at a time. Each group must report every suite with successful, unskipped results. The following counts are required for this snapshot. The checkout and Android channel checks run separately from the primary suites.

| Platform | Primary tests | Suites | Sandbox checks |
| --- | ---: | ---: | ---: |
| Android | 1,522 | 133 | 155 |
| iPhone | 1,506 | 132 | 53 |

The checker then builds a Flutter asset bundle and compares its assets with the source files byte for byte. The bundle cannot be installed on a phone. Add `--jobs 1` for lower memory use or `--offline` with a populated package cache.

On Windows, run `py -3 -IB tools/check_flutter.py android-wallet` with Flutter 3.50.4. The Android token catalogue test accepts Windows paths and compares all 775 emblem filenames with the directory. The iPhone project retains its original macOS path handling.

For a single CI job on macOS or Linux, set `COINSNUG_ANDROID_FLUTTER` and `COINSNUG_IOS_FLUTTER` to the respective absolute Flutter executable paths. Run `python3 -IB tools/check_flutter.py both`. Each platform falls back to PATH when its override is unset. The checker validates both revisions before running the first suite. The Android run also verifies source and SDK pins with `tools/check_android.py --sdk` inside the Android directory and runs the synthetic payment checks. It reruns the 20 connection cases twice, once for private USB and once for the Direct APK. Each test process sets only its own channel flag. For the commands below, use a separate shell with the matching Flutter and Dart binaries on PATH.

## Checkout scope

The default public builds leave the Buy sandbox off. The Flutter checker also runs the checkout, keypad and return tests with synthetic data and the sandbox flags enabled only for those test processes. These tests require no client configuration or credentials. A connected checkout requires a private service and configured test build. Keep credentials and signing configuration out of this checkout. Dismissing a browser window never confirms a payment.

## Focused 12.8.60 checks

With the correct SDK and locked dependencies, run the following in either platform directory. These tests use synthetic inputs and require no wallet, checkout account or signing configuration.

```sh
flutter --no-version-check test --no-pub --concurrency=2 test/token_catalogue_test.dart test/token_dashboard_test.dart test/token_flow_test.dart test/dashboard_order_test.dart
flutter --no-version-check test --no-pub --concurrency=2 test/eth_activity_test.dart test/portfolio_activity_test.dart test/portfolio_porcelain_test.dart test/delete_retry_test.dart
```

Use the [Android](android-wallet/REVIEW.md) and [iPhone](ios-wallet/REVIEW.md) checklists to test device authentication and wallet upgrades separately.

## Enamel artwork and entry screens

The unsigned Android staging check compares all 806 shared Flutter assets with their iPhone counterparts, including the Enamel artwork, 775 token emblems, Glacier cards, SnugOpen and DM Mono typefaces. It checks five Android launcher densities, the adaptive foreground, the themed icon reference and the launch wordmark. Android also includes the ZXing licence. The iPhone source check inspects the icon catalog, all three launch scales, the entry artwork and the privacy cover.

For a focused regression run, use the appropriate Flutter version inside each platform directory after resolving the locked dependencies.

```sh
flutter --no-version-check test --no-pub test/coin_shield_test.dart test/inner_arc_test.dart test/ribbon12210_test.dart test/confluence_test.dart test/launch1224_test.dart
```

The original file name `coin_shield_test.dart` now covers the Enamel emblem. The Silk tests check the button gradient separately from the reflected light on the blue C. On a clean test device, compare the launcher, locked card, dashboard header and About CoinSnug. Repeat with motion reduced. On Android, check the themed launcher icon where supported. Use only synthetic fixtures to review the backup verification and reveal tests.

## Verify the Direct APK

These historical checks apply only if you already have the 1.0.59 (62) package. Keep it outside this checkout. Use Android SDK Build Tools and the [release checksum](releases/android/CoinSnug-1.0.59-Direct.apk.sha256). In a POSIX shell, start at the repository root.

```sh
checksum="$PWD/releases/android/CoinSnug-1.0.59-Direct.apk.sha256"
cd /path/to/downloads
sha256sum -c "$checksum"
apksigner verify --verbose --print-certs CoinSnug-1.0.59-Direct.apk
```

On Windows, run these commands in PowerShell from the download folder with Android Build Tools on PATH.

```powershell
Get-FileHash .\CoinSnug-1.0.59-Direct.apk -Algorithm SHA256
apksigner.bat verify --verbose --print-certs .\CoinSnug-1.0.59-Direct.apk
```

Compare the file digest and the single signer’s **certificate** SHA-256 with the [release record](SNAPSHOT.md#android-direct-apk). Obtain the expected signer fingerprint through an independently trusted channel. Stop if a check fails or a fingerprint differs. Never remove a wallet to work around a signing mismatch.

## Android release channels

The [Gradle configuration](android-wallet/android/app/build.gradle.kts) and Flutter app read the same build flag. The [historical 12.6.3 Direct build](https://github.com/CoinSnug/mobile/tree/7fb4c2297d96c7ec0ee5fb1e3d145ce09cc95d0e/android-wallet/) used Flutter 3.50.4, the locked dependencies and the following release arguments.

```text
flutter --no-version-check build apk --release --target-platform=android-arm64,android-x64 --no-pub --dart-define=COINSNUG_DIRECT_APK=true
```

This command records the publisher’s build configuration. It requires the pinned wrapper and private signing setup. The build passes the signing certificate’s lowercase SHA-256 hex digest as `CS_DIRECT_CERT_SHA256` and leaves `COINSNUG_LOCAL_REVIEW` unset. No private key is needed for the source and signature checks above. Never supply signing credentials to a review checkout.

The Direct build checks the installed package and signer before reading the [minimum supported build](https://coinsnug.com/api/android/version) over HTTPS. It keeps the highest known distribution minimum. A failed check grants no online access. The private USB flag selects a separate path for testing on an empty device. The two flags cannot be combined.

## Android receipt contrast

The Android suite includes checks for both sent and received receipt notes at widths of 320, 390 and 430 logical pixels. The specific contrast check retains a 4.5:1 minimum even for bold text. To rerun these tests after resolving the locked dependencies, use Flutter 3.50.4 in `android-wallet/`.

```sh
flutter --no-version-check test --no-pub --concurrency=2 test/timeline_test.dart test/flow_receipt_test.dart
```

## Optional isolated payment checks

With [Bitcoin Core 29](https://bitcoincore.org/en/releases/29.0/) installed and Flutter checks complete, point the following commands at the directory containing `bitcoind`. Replace the example directory with your local one.

```sh
# Android shell
python3 -IB android-wallet/tools/verify_android_payments.py --core /path/to/bitcoin-29.0/bin
# iPhone shell
python3 -IB ios-wallet/tools/verify_ios_payments.py --core /path/to/bitcoin-29.0/bin
```

See the [Android](android-wallet/REVIEW.md) and [iPhone](ios-wallet/REVIEW.md) review notes for the payment checks. Each helper creates a temporary regtest node with wallet support and external connections disabled. Only the local loopback interface is used. It tests synthetic transfers and cleans up its temporary node. Never pass a wallet file or recovery words.

## Android policy checks on the JVM

From the repository root in a POSIX shell with JDK 17 and the Kotlin 2.4.20 command-line compiler, run the following. This exercises store decisions, authenticated sessions and pending records with disposable inputs.

```sh
src=android-wallet/android/app/src/main/kotlin/com/coinsnug/wallet
mkdir -p android-wallet/build/review
kotlinc -jvm-target 17 "$src/AndroidSession.kt" "$src/UpdatePolicy.kt" "$src/WalletRecords.kt" android-wallet/tools/native/AndroidPolicyTest.kt -include-runtime -d android-wallet/build/review/policy.jar
java -jar android-wallet/build/review/policy.jar
```

The [watcher regression tests](android-wallet/tools/native/WatchTest.kt) include separate commands for the public address reader, persistence, reorganisation handling and alert options. Their example starts inside `android-wallet`.

## Android review bundle

Use JDK 17, Android SDK 36, build tools, platform tools and NDK 28.2.13676358. The Android project pins Gradle 9.5.0, Android Gradle Plugin 9.3.1 and Kotlin 2.4.20. Verify the selected Java and SDK with `flutter doctor -v`. Use a fresh, short checkout path on Windows.

1. Inspect `tools/review_android.py`. Check staging without starting Gradle with `python3 -IB tools/review_android.py --prepare-only`.
2. Download the [Gradle 9.5.0 wrapper JAR](https://raw.githubusercontent.com/gradle/gradle/v9.5.0/gradle/wrapper/gradle-wrapper.jar) outside the repository. Compare its SHA-256 with the [official Gradle checksums](https://gradle.org/release-checksums/). Expected wrapper SHA-256 is `497c8c2a7e5031f6aa847f88104aa80a93532ec32ee17bdb8d1d2f67a194a9c7`. Stop on any mismatch. The helper checks the same value before execution.
3. Run the helper from the repository root, substituting the actual file path. Keep signing variables unset.

```sh
python3 -IB tools/review_android.py --wrapper /path/to/gradle-wrapper.jar
```

The original project disables debug variants and expects private signing variables. Use the helper for review. It copies only listed Android inputs into a temporary directory, strips the signing configuration from that copy, installs the verified launcher there and uses a new Gradle cache. The Gradle 9.5.0 binary ZIP is pinned in `gradle-wrapper.properties`. Dependency downloads still require independent review.

The expected result is `android-wallet/build/review/CoinSnug-review-unsigned.aab` for ARM64 and x86-64. The helper refuses to overwrite an existing output. Keep the file local. This build path still needs a complete Android SDK run. Do not commit a generated wrapper or sign a review bundle.

Leave both `COINSNUG_LOCAL_REVIEW` and `COINSNUG_DIRECT_APK` unset for Play bundles and the unsigned review helper. The helper produces an AAB for inspecting the Play configuration. It does not reproduce the signed Direct APK. Installer metadata alone cannot prove how an APK was installed. Never treat an ADB test as evidence of the Google Play update path. A signed Play-track upgrade, Android Keystore and physical device tests remain separate release checks.

## iPhone simulator and unsigned device build

On a Mac with Xcode, its command-line tools and an available iPhone simulator with iOS 15 or later, use a native Terminal window. Check `xcodebuild -version` and `xcrun simctl list devices available`. Run the following from the root.

```sh
bash tools/review_ios.sh
```

The script checks the SDK revision, configures Flutter, selects a simulator and runs the RunnerTests target through Xcode. The offline check counts **159 native test methods**. The simulator run uses `xcrun xcresulttool get test-results summary` and requires all 159 to pass without skips. Keep the local Xcode results under `ios-wallet/build/review/` private.

The script then requests an unsigned device build using `flutter build ios --release --no-codesign --no-pub`. It checks the version and build in `ios-wallet/build/ios/iphoneos/Runner.app`. Signing, archiving and distribution remain separate. Inspect version-control changes if Xcode upgrades any project files. Do not push local team settings.

For iPhone tests before the first App Store listing, read the [local review instructions](ios-wallet/REVIEW.md). Use a clean checkout for distribution and leave `COINSNUG_LOCAL_REVIEW` unset.

## Before trusting a binary

Check the platform, version, source commit, build tools and signer using independently verified publisher information. A successful build alone cannot prove that a store binary was produced from this checkout. No reproducible-build or security certification claim is made here.
