# Source snapshot · 31 December 2026

| Platform | Project | Version | Build | Original app identifier |
| --- | --- | --- | --- | --- |
| Android | 12.8.60 | 1.0.132 | 135 | `com.coinsnug.wallet.bitcoin` |
| iPhone | 12.8.60 | 1.0.132 | 135 | `com.coinsnug.wallet.bitcoin` |

## Multi-asset source

The [Android](android-wallet/) project has 1,150 files, including 133 Flutter test suites. The [iPhone](ios-wallet/) project has 1,121 files, including 132 Flutter test suites. These counts describe the supplied source. See the [changelog](CHANGELOG.md) for platform differences and [build instructions](BUILDING.md) to run the tests.

[SHA256SUMS](SHA256SUMS) lists every tracked file except itself. The app code, native projects, dependency locks, assets and tests retain their supplied bytes. Android includes the Fix1 Windows path correction in [the catalogue test](android-wallet/test/token_catalogue_test.dart). The platform review notes have been adapted to this layout. Both projects share [the regtest helper](tools/regtest.py). The Android Gradle wrapper JAR is supplied separately for local builds. The public iPhone source checker lives in [tools/check_ios.py](tools/check_ios.py).

This source snapshot excludes private deployment scripts, launchers, hosted checkout code, sandbox configuration, machine settings, wallet data, signing material and installable packages. It carries no claim of store acceptance, binary reproducibility or independent audit.

The projects share 806 Flutter assets, including 775 token emblems and the Enamel artwork. Android also bundles the ZXing licence. See [directory sources and artwork](NOTICES.md#token-directory-and-emblems) for attribution.

## Previous mobile sources

The [Android and iPhone 12.8.45 snapshot](https://github.com/CoinSnug/mobile/tree/ae043bbe87cc578396f6b3e626f8393b54ae02d2) contains version 1.0.117 (build 120) and its [checksum manifest](https://github.com/CoinSnug/mobile/blob/ae043bbe87cc578396f6b3e626f8393b54ae02d2/SHA256SUMS).

The [Android and iPhone 12.8.41 snapshot](https://github.com/CoinSnug/mobile/tree/6fbc278042e95b2715ac89f30dce4e5f86ded659) contains version 1.0.113 (build 116) and its [checksum manifest](https://github.com/CoinSnug/mobile/blob/6fbc278042e95b2715ac89f30dce4e5f86ded659/SHA256SUMS).

The [Android and iPhone 12.8.27 snapshot](https://github.com/CoinSnug/mobile/tree/866f85cde925d1d0359417176a9e1f464234a0ba) contains version 1.0.99 (build 102) and its [checksum manifest](https://github.com/CoinSnug/mobile/blob/866f85cde925d1d0359417176a9e1f464234a0ba/SHA256SUMS).

The [Android 12.8.9 and iPhone 12.8.10 snapshot](https://github.com/CoinSnug/mobile/tree/827c6f7fade4b0a7e13f035556505c008460a18b) records the earlier multi-asset source and its own checksums.

## Mobile source 12.6.3

The [12.6.3 source tree](https://github.com/CoinSnug/mobile/tree/7fb4c2297d96c7ec0ee5fb1e3d145ce09cc95d0e) contains version 1.0.59 (62) for both platforms, with 217 Android files and 204 iPhone files. Its [manifest](https://github.com/CoinSnug/mobile/tree/7fb4c2297d96c7ec0ee5fb1e3d145ce09cc95d0e/SHA256SUMS) belongs to that tree. The records below identify historical packages only.

## Android Direct APK

**Historical 12.6.3 verification** · [Checksum](releases/android/CoinSnug-1.0.59-Direct.apk.sha256) · [Build inputs](releases/android/CoinSnug-1.0.59-Direct.inputs.json) · [Verification instructions](BUILDING.md#verify-the-direct-apk)

| Release field | Expected value |
| --- | --- |
| File | `CoinSnug-1.0.59-Direct.apk` |
| Version | 1.0.59, build 62, Direct |
| Size | 50,650,996 bytes |
| APK SHA-256 | `b15df9825e9d567153a6eb655a9132b2184e19b75dabc4f228ccfb427f593b2c` |
| Signing certificate SHA-256 | `94234c8169f247499ae258a3c19c41e750995c07d3885dac071615f2e588e8a1` |
| Android support | Minimum API 30, target API 36 |
| CPU architectures | `arm64-v8a` and `x86_64` |

The supplied APK passed Android signature verification with one v2 signer. Its certificate fingerprint matches the earlier Direct releases and the fingerprint embedded in the app. All 24 bundled app assets match the published inputs. This does not establish a byte-for-byte rebuild of the compiled application. Obtain the certificate fingerprint independently before trusting a first install.

The Android build input list covers 219 paths. Resolve 217 relative to [the 12.6.3 Android folder](https://github.com/CoinSnug/mobile/tree/7fb4c2297d96c7ec0ee5fb1e3d145ce09cc95d0e/android-wallet/), use [tools/regtest.py](tools/regtest.py) from the repository root and obtain the [pinned wrapper JAR](BUILDING.md#android-review-bundle) separately. Text hashes use LF. JAR, TTF and PNG hashes cover the raw bytes. The input list SHA-256 is `bd053d669e9b8a2b3248517f86f50f97e45089eb9b706e5f993161210e87c2f7`.

## Earlier releases

[12.5.6](https://github.com/CoinSnug/mobile/tree/e819c8dbc0edf1379dfe2c5785dfa99e52cf34b5) supplied Android and iPhone source for 1.0.52 (55).

### Direct 12.5.4

**Historical verification · 12.5.4 · 1.0.50 (53)**

The following record belongs to the [12.5.4 source commit](https://github.com/CoinSnug/mobile/tree/f7826aaec8308c7a6f6d9b3e1fa2b236e08557be).

[APK checksum](releases/android/CoinSnug-1.0.50-Direct.apk.sha256) · [Verification instructions](BUILDING.md#verify-the-direct-apk)

| Release field | Expected value |
| --- | --- |
| File | `CoinSnug-1.0.50-Direct.apk` |
| Size | 49,160,481 bytes |
| APK SHA-256 | `82650c1623bdc868c83cd1d5ec58d1d76b92a562153f9194c1fa0925677f51ab` |
| Signing certificate SHA-256 | `94234c8169f247499ae258a3c19c41e750995c07d3885dac071615f2e588e8a1` |
| Build | Direct release, minimum API 30, target API 36 |
| CPU architectures | `arm64-v8a` and `x86_64` |

At the time of the 12.5.4 release, the website download and checksum matched the supplied files byte for byte. Android signature verification reported one v2 signer. The certificate matches the fingerprint embedded in the Direct build. Verify the fingerprint independently before trusting a first installation.

### Source and build inputs

The [Android 12.5.4 build input list](releases/android/CoinSnug-1.0.50-Direct.inputs.json) covers 185 files. The 183 files in [the 12.5.4 Android project](https://github.com/CoinSnug/mobile/tree/f7826aaec8308c7a6f6d9b3e1fa2b236e08557be/android-wallet/) retain their original bytes, including the native project, Dart code, dependency lock, test fixtures and review notes. The shared [regtest helper](tools/regtest.py) retains its original bytes at the repository root. The final input is the external Gradle wrapper JAR pinned in [the build instructions](BUILDING.md#android-review-bundle). The input list uses LF for text hashes and raw bytes for PNG, TTF and JAR files. Its original SHA-256 is `13c8011da49b2a9c2f629aceedd7c71e0a254e4b083593a306f563e395664f35`. The [12.5.4 manifest](https://github.com/CoinSnug/mobile/tree/f7826aaec8308c7a6f6d9b3e1fa2b236e08557be/SHA256SUMS) covers that historical tree.

The Windows launchers, signing material and installers stay outside Git. The private USB manifest is included so reviewers can inspect how its package visibility differs from the Direct APK. To review the channel and version checks, see [Gradle](android-wallet/android/app/build.gradle.kts), [the Android update code](android-wallet/android/app/src/main/kotlin/com/coinsnug/wallet/DirectUpdates.kt) and [the Flutter app](android-wallet/lib/main.dart).

The [12.5.3 snapshot](https://github.com/CoinSnug/mobile/commit/5de1eb1f28a1e619716f2ea5ca5f59a60646aaf4) records the privacy changes and Android receipt contrast fix. Android retains the [contrast tests](BUILDING.md#android-receipt-contrast) for sent and received payments. The iPhone project stayed at 12.5.3 for the Android 12.5.4 release.

## Original import on 22 December 2026

- The Android source matched its 172 recorded input checksums before preparation. The receipt patch matched both its source file and the corresponding original input manifest. That original tree retained 170 original files byte for byte. It omitted the old Gradle wrapper JAR and replaced the distribution properties with a pinned, patched Gradle 8.14.9 configuration.
- The iPhone backup and all 181 entries in its original source manifest matched. That import kept 172 original project files byte for byte, including the native Xcode project and all RunnerTests. Repository automation, machine-specific scripts and prior release records are excluded. The optional regtest helper was moved to the root tools directory and its test driver adapted to select either wallet.
- Both original projects retained the original Dart code, native wallet code, tests, assets and locked Flutter dependencies. They differed in nine Dart source files at initial import. Shared behaviour needs tests in both.
- The only bundled JAR is ZXing Core 3.5.3, as supplied by the Android project. SHA-256 is `8d8064c1636fdaef7189dd9055c7d59950a8940a12f2293956446ec3c109fd82`. Independently compare it to [Maven Central](https://repo.maven.apache.org/maven2/com/google/zxing/core/3.5.3/) before releasing.
- Store signing, automatic uploads, historical Git objects, other wallet prototypes, previews, backup archives and local test logs are outside this import.

## Historical review status

The historical APK digest above identifies the signed 12.5.4 download. The local Linux release comparison for 12.5.4 matched 17 of 18 Flutter assets byte for byte. The generated licence notices contained the same lines in a different order. The compiled Dart code and data differed from the Windows-built APK on both architectures. The input manifest establishes the source snapshot. Exact source-to-binary reproduction remains unverified. Flutter tests and payment fixtures do not exercise every native path. Open review areas include reconciling pending payments after a chain reorganisation, enforcing lock timing during delayed requests and restoring privacy after permission dialogs. The shared Dart code means both platforms need review. The original snapshot has been preserved for inspection. Avoid using it with real funds.

Release checks still include an independent wallet review, testing the final packaged builds on real hardware, recovery and upgrade rehearsals using disposable data, verifying dependencies, and matching the distribution identity. These notes establish no store acceptance.
