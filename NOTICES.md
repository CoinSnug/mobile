# Licences and branding

The [MIT licence](LICENSE) covers original CoinSnug software in these sources. Third-party material remains subject to its own terms.

## Brand assets

The CoinSnug name, wordmark, logos, icons, splash imagery and original illustrations are outside the MIT code grant. They are included for inspection and local builds. Replace those assets and choose a distinct identity before distributing a fork unless the rights holder separately permits their use. Do not present a fork as an official CoinSnug release.

This includes the CoinSnug PNG artwork under both `assets/` directories, Android launcher and splash assets, and the iOS asset catalog. Font files have their own licences.

## Included material and dependencies

| Component | Terms and location |
| --- | --- |
| DM Sans, SnugFigures and SnugOpen | [SIL Open Font License 1.1](ios-wallet/assets/OFL.txt), also bundled on [Android](android-wallet/assets/OFL.txt). SnugFigures provides fixed-width decimal figures. SnugOpen contains semibold glyphs derived from DM Sans for the Send and Receive labels. |
| DM Mono Regular | [SIL Open Font License 1.1](ios-wallet/assets/DMMono-OFL.txt), also bundled on [Android](android-wallet/assets/DMMono-OFL.txt). |
| Manrope Bold | [SIL Open Font License 1.1](ios-wallet/assets/Manrope-OFL.txt), also bundled on [Android](android-wallet/assets/Manrope-OFL.txt). |
| English BIP39 word list from embit | MIT, copyright 2020 Stepan Snigirev. Full notice in [Android](android-wallet/lib/english1154.dart) and [iPhone](ios-wallet/lib/english1154.dart). |
| [ZXing Core 3.5.3](https://github.com/zxing/zxing/tree/zxing-3.5.3/core) | [Apache 2.0](android-wallet/assets/ZXing-LICENSE.txt). The Android app includes the original snapshot’s decoder JAR. |
| AndroidX Browser 1.9.0 | Android resolves `androidx.browser:browser` at build time. See the [AndroidX licence](https://github.com/androidx/androidx/blob/androidx-main/LICENSE.txt). |
| Google Play in-app updates 2.1.0 | Android resolves `com.google.android.play:app-update` at build time. Review its terms, transitive dependencies and required notices before distribution. |
| Gradle launcher scripts | [Apache 2.0](licenses/Apache-2.0.txt). The existing Windows launcher includes a CoinSnug JDK selection adjustment. The wrapper JAR is obtained separately. |
| Flutter framework and Flutter-generated platform scaffolding | [Flutter licence](licenses/Flutter.txt) |
| Dart crypto 3.0.7 | [Licence](licenses/crypto.txt) |
| Dart cryptography 2.9.0 | [Package licence](https://pub.dev/packages/cryptography/versions/2.9.0/license) |
| Pointy Castle 4.0.0 | [Licence](licenses/pointycastle.txt) |

Each app checks in `pubspec.lock`. Flutter generates additional notices during packaging. Review the full dependency tree, underlying platform terms and final notices before any binary distribution.
