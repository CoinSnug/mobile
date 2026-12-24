# Build and review

Use a separate machine or clean VM with no wallet data, signing keys, developer tokens or active store accounts. Read the scripts before running them. Dependency installation can contact package repositories. Both apps are configured for Bitcoin mainnet when opened.

## Verify the source

Use Git, Python 3.10+ and the official [Flutter SDK archive](https://docs.flutter.dev/install/archive). Check `flutter --version --machine` in each platform shell. On Windows, use `py -3` wherever the examples use `python3`.

| Platform | Flutter stable | Framework revision | Dart |
| --- | --- | --- | --- |
| Android | 3.50.4 | `fd84ba6db81a704a5cc59ea539c3ecc244c930b3` | 3.14.4 |
| iPhone | 3.41.5 | `2c9eb20739dfec95e2c74bd3dfa4601b0a8a36aa` | 3.11.3 |

From the repository root, before any builds, run the following.

```sh
python3 -IB tools/verify.py --fresh
# Flutter 3.50.4 on PATH
python3 -IB tools/check_flutter.py android-wallet
# In a shell with Flutter 3.41.5 on PATH
python3 -IB tools/check_flutter.py ios-wallet
```

The verifier checks file bytes against `SHA256SUMS`. Supply `--expected` followed by the digest from a trusted, independent source to pin the manifest. A checksum inside the same download cannot authenticate its publisher. Use `--fresh` only on an untouched checkout. The default check allows extra build files. On a clean initial import `--staged` also checks Git's index and the Android launcher's executable bit.

The Flutter check enforces the lockfile, runs analysis and groups of up to 16 test files, builds an asset bundle, and checks the source and assets again. It requires a complete report from each group and exactly 591 Android or 588 iPhone tests for this snapshot. For lower memory use add `--jobs 1`. Add `--offline` with a populated package cache. The asset bundle cannot be installed on a phone.

For a single CI job, set `COINSNUG_ANDROID_FLUTTER` and `COINSNUG_IOS_FLUTTER` to the respective absolute Flutter executable paths, including `flutter.bat` on Windows. Run `python3 -IB tools/check_flutter.py both`. Each platform falls back to PATH when its override is unset. The checker validates both revisions before running the first suite. The Android run also verifies source and SDK pins with `tools/check_android.py --sdk` inside the Android directory and runs the synthetic payment checks. It reruns the 20 connection cases separately with the private test flag set only in the test process. For the commands below, use a separate shell with the matching Flutter and Dart binaries on PATH.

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

Keep `COINSNUG_LOCAL_REVIEW` unset for bundles, store releases and standard verification. Its Android use is restricted to an opt-in APK for a private ADB test with disposable wallets. Installer metadata alone cannot prove how an APK was installed. Never treat an ADB test as evidence of the Google Play update path. A signed Play-track upgrade, Android Keystore and physical device tests remain separate release checks.

## iPhone simulator and unsigned device build

On a Mac with Xcode, its command-line tools and an available iPhone simulator with iOS 15 or later, use a native Terminal window. Check `xcodebuild -version` and `xcrun simctl list devices available`. Run the following from the root.

```sh
bash tools/review_ios.sh
```

The script checks the SDK revision, configures Flutter, selects a simulator and runs the RunnerTests target through Xcode. It then requests an unsigned device build using `flutter build ios --release --no-codesign --no-pub`. Expect `ios-wallet/build/ios/iphoneos/Runner.app`. Signing, archiving and distribution remain separate. Inspect version-control changes if Xcode upgrades any project files. Do not push local team settings.

For iPhone tests before the first App Store listing, read the [local review instructions](ios-wallet/REVIEW.md). Use a clean checkout for distribution and leave `COINSNUG_LOCAL_REVIEW` unset.

## Before trusting a binary

Check the platform, version, source commit, build tools and signer using independently verified publisher information. A successful build alone cannot prove that a store binary was produced from this checkout. No reproducible-build or security certification claim is made here.
