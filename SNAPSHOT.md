# Source snapshot · 22 December 2026

| Platform | Project | Version | Build | Original app identifier |
| --- | --- | --- | --- | --- |
| Android | 12.4 with receipt contrast fix | 1.0.46 | 48 | `com.coinsnug.wallet.bitcoin` |
| iPhone | 12.2.27 | 1.0.46 | 48 | `com.coinsnug.wallet.bitcoin` |

## What the import preserves

- The Android source matched its 172 recorded input checksums before preparation. The receipt patch matched both its source file and the corresponding original input manifest. The public tree retains 170 original files byte for byte. It omits the old Gradle wrapper JAR and replaces the distribution properties with a pinned, patched Gradle 8.14.9 configuration.
- The iPhone backup and all 181 entries in its original source manifest matched. This import keeps 172 original project files byte for byte, including the native Xcode project and all RunnerTests. Repository automation, machine-specific scripts and prior release records are excluded. The optional regtest helper was moved to the root tools directory and its test driver adapted to select either wallet.
- Both projects retain the original Dart code, native wallet code, tests, assets and locked Flutter dependencies. The projects differ in nine Dart source files. Shared behaviour needs tests in both.
- The only bundled JAR is ZXing Core 3.5.3, as supplied by the Android project. SHA-256 is `8d8064c1636fdaef7189dd9055c7d59950a8940a12f2293956446ec3c109fd82`. Independently compare it to [Maven Central](https://repo.maven.apache.org/maven2/com/google/zxing/core/3.5.3/) before releasing.
- Store signing, automatic uploads, historical Git objects, other wallet prototypes, previews, backup archives and local test logs are outside this import.

## Review status

No signed binary is supplied. Flutter tests and payment fixtures do not exercise every native path. Open review areas include reconciling pending payments after a chain reorganisation, enforcing lock timing during delayed requests and restoring privacy after permission dialogs. The shared Dart code means both platforms need review. The original snapshot has been preserved for inspection. Avoid using it with real funds.

Release checks still include an independent wallet review, testing the final packaged builds on real hardware, recovery and upgrade rehearsals using disposable data, verifying dependencies, and matching the distribution identity. These notes establish no store acceptance.
