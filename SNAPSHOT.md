# Source snapshot · 24 December 2026

| Platform | Project | Version | Build | Original app identifier |
| --- | --- | --- | --- | --- |
| Android | 12.5.3 candidate | 1.0.49 | 52 | `com.coinsnug.wallet.bitcoin` |
| iPhone | 12.5.3 candidate | 1.0.49 | 52 | `com.coinsnug.wallet.bitcoin` |

Both apps include the [12.5.3 privacy changes](CHANGELOG.md). The [Android candidate](android-wallet/REVIEW.md) also includes the receipt contrast fix in build 52. Earlier local copies of build 52 may lack that fix. Use the commit and manifest to identify this source precisely.

The app code, native projects, tests, assets and lockfiles match the 12.5.3 inputs for each platform. The public tree omits desktop updaters, local signing helpers and the Gradle wrapper JAR. Both payment test drivers use the shared regtest helper at `tools/regtest.py`. See [Build and review](BUILDING.md) for the two Flutter versions and [iPhone review notes](ios-wallet/REVIEW.md) for device checks. The original import at `c7e1e2fb29ac09d6d1625f3ce094055041c9dfda` remains the historical reference.

## Original import on 22 December 2026

- The Android source matched its 172 recorded input checksums before preparation. The receipt patch matched both its source file and the corresponding original input manifest. That original tree retained 170 original files byte for byte. It omitted the old Gradle wrapper JAR and replaced the distribution properties with a pinned, patched Gradle 8.14.9 configuration.
- The iPhone backup and all 181 entries in its original source manifest matched. That import kept 172 original project files byte for byte, including the native Xcode project and all RunnerTests. Repository automation, machine-specific scripts and prior release records are excluded. The optional regtest helper was moved to the root tools directory and its test driver adapted to select either wallet.
- Both original projects retained the original Dart code, native wallet code, tests, assets and locked Flutter dependencies. They differed in nine Dart source files at initial import. Shared behaviour needs tests in both.
- The only bundled JAR is ZXing Core 3.5.3, as supplied by the Android project. SHA-256 is `8d8064c1636fdaef7189dd9055c7d59950a8940a12f2293956446ec3c109fd82`. Independently compare it to [Maven Central](https://repo.maven.apache.org/maven2/com/google/zxing/core/3.5.3/) before releasing.
- Store signing, automatic uploads, historical Git objects, other wallet prototypes, previews, backup archives and local test logs are outside this import.

## Review status

No signed binary is supplied. Flutter tests and payment fixtures do not exercise every native path. Open review areas include reconciling pending payments after a chain reorganisation, enforcing lock timing during delayed requests and restoring privacy after permission dialogs. The shared Dart code means both platforms need review. The original snapshot has been preserved for inspection. Avoid using it with real funds.

Release checks still include an independent wallet review, testing the final packaged builds on real hardware, recovery and upgrade rehearsals using disposable data, verifying dependencies, and matching the distribution identity. These notes establish no store acceptance.
