# Build and review

Use a separate machine or clean VM with no wallet data, signing keys, developer tokens or active store accounts. Read the scripts before running them. Dependency installation can contact package repositories. Both apps are configured for Bitcoin mainnet when opened.

## Verify the source

Use Git, Python 3.10+ and the official [Flutter SDK archive](https://docs.flutter.dev/install/archive). Install Flutter **3.41.5** stable, framework revision `2c9eb20739dfec95e2c74bd3dfa4601b0a8a36aa` with Dart 3.11.3. Check `flutter --version --machine`. On Windows, use `py -3` wherever the examples use `python3`.

From the repository root, before any builds, run the following.

```sh
python3 -IB tools/verify.py --fresh
python3 -IB tools/check_flutter.py both
```

The verifier checks file bytes against `SHA256SUMS`. Supply `--expected` followed by the digest from a trusted, independent source to pin the manifest. A checksum inside the same download cannot authenticate its publisher. Use `--fresh` only on an untouched checkout. The default check allows extra build files. On a clean initial import `--staged` also checks Git's index and the Android launcher's executable bit.

The Flutter check enforces the lockfile, runs analysis and four groups of 16 test files, builds an asset bundle, and checks the source and assets again. It requires a complete report from each group and exactly 552 Android or 549 iPhone tests for this snapshot. Use `android-wallet` or `ios-wallet` instead of `both` to run one app. For lower memory use add `--jobs 1`. Add `--offline` with a populated package cache. The asset bundle cannot be installed on a phone.

## Optional isolated payment checks

With [Bitcoin Core 29](https://bitcoincore.org/en/releases/29.0/) installed and Flutter checks complete, point the following commands at the directory containing `bitcoind`. Replace the example directory with your local one.

```sh
python3 -IB tools/check_payments.py android-wallet /path/to/bitcoin-29.0/bin
python3 -IB tools/check_payments.py ios-wallet /path/to/bitcoin-29.0/bin
```

The helper creates a temporary regtest node with wallet support and external connections disabled. Only the local loopback interface is used. It tests synthetic transfers and cleans up its temporary node. Never pass a wallet file or recovery words.

## Android review bundle

Install JDK 17 and Android SDK 36, including build tools, platform tools and the NDK selected by Flutter. Verify the selected Java and SDK with `flutter doctor -v`. Use a fresh, short checkout path on Windows.

1. Inspect `tools/review_android.py`. Check staging without starting Gradle with `python3 -IB tools/review_android.py --prepare-only`.
2. Download the [Gradle 8.14.9 wrapper JAR](https://raw.githubusercontent.com/gradle/gradle/v8.14.9/gradle/wrapper/gradle-wrapper.jar) outside the repository. Compare its SHA-256 with the [official Gradle checksums](https://gradle.org/release-checksums/). Stop on any mismatch. The helper checks the same value before execution.
3. Run the helper from the repository root, substituting the actual file path. Keep signing variables unset.

```sh
python3 -IB tools/review_android.py --wrapper /path/to/gradle-wrapper.jar
```

The original project disables debug variants and expects private signing variables. Use the helper for review. It copies only listed Android inputs into a temporary directory, strips the signing configuration from that copy, installs the verified launcher there and uses a new Gradle cache. The Gradle 8.14.9 binary ZIP is pinned in `gradle-wrapper.properties`. Dependency downloads still require independent review.

The expected result is `android-wallet/build/review/CoinSnug-review-unsigned.aab` for ARM64 and x86-64. The helper refuses to overwrite an existing output. Keep the file local. This build path still needs a complete Android SDK run. Do not commit a generated wrapper or sign a review bundle.

## iPhone simulator and unsigned device build

On a Mac with Xcode, its command-line tools and an available iPhone simulator with iOS 15 or later, use a native Terminal window. Check `xcodebuild -version` and `xcrun simctl list devices available`. Run the following from the root.

```sh
bash tools/review_ios.sh
```

The script checks the SDK revision, configures Flutter, selects a simulator and runs the RunnerTests target through Xcode. It then requests an unsigned device build using `flutter build ios --release --no-codesign --no-pub`. Expect `ios-wallet/build/ios/iphoneos/Runner.app`. Signing, archiving and distribution remain separate. Inspect version-control changes if Xcode upgrades any project files. Do not push local team settings.

## Before trusting a binary

Check the platform, version, source commit, build tools and signer using independently verified publisher information. A successful build alone cannot prove that a store binary was produced from this checkout. No reproducible-build or security certification claim is made here.
