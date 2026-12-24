# Source snapshot · 24 December 2026

| Platform | Project | Version | Build | Original app identifier |
| --- | --- | --- | --- | --- |
| Android | 12.5.4 Direct preview | 1.0.50 | 53 | `com.coinsnug.wallet.bitcoin` |
| iPhone | 12.5.3 candidate | 1.0.49 | 52 | `com.coinsnug.wallet.bitcoin` |

## Android Direct APK

[Website download](https://coinsnug.com/download/android/) · [APK checksum](releases/android/CoinSnug-1.0.50-Direct.apk.sha256) · [Verification instructions](BUILDING.md#verify-the-direct-apk)

| Release field | Expected value |
| --- | --- |
| File | `CoinSnug-1.0.50-Direct.apk` |
| Size | 49,160,481 bytes |
| APK SHA-256 | `82650c1623bdc868c83cd1d5ec58d1d76b92a562153f9194c1fa0925677f51ab` |
| Signing certificate SHA-256 | `94234c8169f247499ae258a3c19c41e750995c07d3885dac071615f2e588e8a1` |
| Build | Direct release, minimum API 30, target API 36 |
| CPU architectures | `arm64-v8a` and `x86_64` |

The website download and checksum matched the supplied files byte for byte. Android signature verification reported one v2 signer. The certificate matches the fingerprint embedded in the Direct build. Verify the fingerprint independently before trusting a first installation.

### Source and build inputs

The [Android 12.5.4 build input list](releases/android/CoinSnug-1.0.50-Direct.inputs.json) covers 185 files. The 183 files in [android-wallet](android-wallet/) retain their original bytes, including the native project, Dart code, dependency lock, test fixtures and review notes. The shared [regtest helper](tools/regtest.py) retains its original bytes at the repository root. The final input is the external Gradle wrapper JAR pinned in [the build instructions](BUILDING.md#android-review-bundle). The input list uses LF for text hashes and raw bytes for PNG, TTF and JAR files. Its original SHA-256 is `13c8011da49b2a9c2f629aceedd7c71e0a254e4b083593a306f563e395664f35`. This repository’s [SHA256SUMS](SHA256SUMS) separately covers the published tree.

The Windows launchers, signing material and installers stay outside Git. The private USB manifest is included so reviewers can inspect how its package visibility differs from the Direct APK. To review the channel and version checks, see [Gradle](android-wallet/android/app/build.gradle.kts), [the Android update code](android-wallet/android/app/src/main/kotlin/com/coinsnug/wallet/DirectUpdates.kt) and [the Flutter app](android-wallet/lib/main.dart).

The [12.5.3 snapshot](https://github.com/CoinSnug/mobile/commit/5de1eb1f28a1e619716f2ea5ca5f59a60646aaf4) records the privacy changes and Android receipt contrast fix. Android retains the [contrast tests](BUILDING.md#android-receipt-contrast) for sent and received payments. The iPhone project is unchanged from that snapshot.

## Original import on 22 December 2026

- The Android source matched its 172 recorded input checksums before preparation. The receipt patch matched both its source file and the corresponding original input manifest. That original tree retained 170 original files byte for byte. It omitted the old Gradle wrapper JAR and replaced the distribution properties with a pinned, patched Gradle 8.14.9 configuration.
- The iPhone backup and all 181 entries in its original source manifest matched. That import kept 172 original project files byte for byte, including the native Xcode project and all RunnerTests. Repository automation, machine-specific scripts and prior release records are excluded. The optional regtest helper was moved to the root tools directory and its test driver adapted to select either wallet.
- Both original projects retained the original Dart code, native wallet code, tests, assets and locked Flutter dependencies. They differed in nine Dart source files at initial import. Shared behaviour needs tests in both.
- The only bundled JAR is ZXing Core 3.5.3, as supplied by the Android project. SHA-256 is `8d8064c1636fdaef7189dd9055c7d59950a8940a12f2293956446ec3c109fd82`. Independently compare it to [Maven Central](https://repo.maven.apache.org/maven2/com/google/zxing/core/3.5.3/) before releasing.
- Store signing, automatic uploads, historical Git objects, other wallet prototypes, previews, backup archives and local test logs are outside this import.

## Review status

The APK digest identifies the signed download. The local Linux release comparison matched 17 of 18 Flutter assets byte for byte. The generated licence notices contained the same lines in a different order. The compiled Dart code and data differed from the Windows-built APK on both architectures. The input manifest establishes the source snapshot. Exact source-to-binary reproduction remains unverified. Flutter tests and payment fixtures do not exercise every native path. Open review areas include reconciling pending payments after a chain reorganisation, enforcing lock timing during delayed requests and restoring privacy after permission dialogs. The shared Dart code means both platforms need review. The original snapshot has been preserved for inspection. Avoid using it with real funds.

Release checks still include an independent wallet review, testing the final packaged builds on real hardware, recovery and upgrade rehearsals using disposable data, verifying dependencies, and matching the distribution identity. These notes establish no store acceptance.
