# CoinSnug for Android and iPhone

CoinSnug is a self-custody Bitcoin wallet. Both mobile projects are at **12.5.6**. The [changelog](CHANGELOG.md) covers the new lock screen, pending payments and saved confirmations.

> **Source review.** Both apps target Bitcoin mainnet. Use an empty test wallet. Keep real recovery words and funds out of review builds. An independent security review is pending.

| Platform | Project | App version | Native code | Minimum OS |
| --- | --- | --- | --- | --- |
| [Android](android-wallet/) | [12.5.6](android-wallet/REVIEW.md) | 1.0.52 (55) | [Kotlin and Java](android-wallet/android/app/src/main/) | Android 11 |
| [iPhone](ios-wallet/) | [12.5.6](ios-wallet/REVIEW.md) | 1.0.52 (55) | [Swift](ios-wallet/ios/Runner/) | iOS 15 |

**Checking the Android download?** The [Direct APK release record](SNAPSHOT.md#android-direct-apk) and [signature checks](BUILDING.md#verify-the-direct-apk) apply to version **1.0.50 (53)**. Use the [12.5.4 source at its original commit](https://github.com/CoinSnug/mobile/tree/f7826aaec8308c7a6f6d9b3e1fa2b236e08557be/android-wallet/). This 12.5.6 update publishes source only.

## Start with the source

Both app directories contain a complete Flutter project. Keep their separate lockfiles. A change to one app does not automatically update the other.

| What to inspect | Where to start in each project |
| --- | --- |
| Wallet setup and locking | `lib/entry_screen.dart`, `lib/choice_art.dart` and `lib/main.dart` |
| Recovery and transaction handling | `lib/wallet.dart` and `lib/bitcoin_address.dart` |
| Network requests | `lib/live.dart`, `lib/bitcoin_reader.dart` and `lib/bitcoin_probe.dart` |
| Payment state | `lib/payment_log.dart` and `lib/pending_sends.dart` |
| Receipt presentation | `lib/flow_receipt.dart` |
| Tests | `test/`, plus `tools/native/` on Android and `ios/RunnerTests/` on iPhone |

## Check a clean checkout

Use Python 3.10+ with Flutter **3.50.4 for Android** or **3.41.5 for iPhone**. Put the corresponding SDK on PATH and run the command for the app under review. On Windows replace `python3` with `py -3`.

```sh
python3 -IB tools/verify.py
python3 -IB tools/check_flutter.py android-wallet
# In a shell using Flutter 3.41.5
python3 -IB tools/check_flutter.py ios-wallet
```

See [build instructions](BUILDING.md) for simulator, unsigned Android, and isolated Bitcoin Core checks. The [snapshot notes](SNAPSHOT.md) describe the changes to packaging and the limits of verification.

## Protect your wallet

After successful authentication during setup, restoration or a normal unlock, each app checks its version. The Direct APK contacts coinsnug.com, which sees the IP address. Google Play builds and iPhone builds use their respective stores, which can see the app identifier and IP address. If the check permits a connection, the wallet refreshes automatically. Blockstream and mempool.space see the public Bitcoin address and device IP address. Locking ends the session. Each payment still requires separate approval.

Tap the shield on the lock screen to read the privacy policy before unlocking. Choose **Unlock offline** there to skip the automatic connection for one session. The [Android](android-wallet/REVIEW.md) and [iPhone](ios-wallet/REVIEW.md) notes explain the private test settings for use before store listing.

Both apps use Blockstream and mempool.space for Bitcoin data. Blockstream also supplies fee estimates and handles signed transaction broadcasts. The wallet reuses one address for deposits and change. This can link payments. Fixtures and sample addresses in this repository are public. Never fund one.

CoinSnug will never ask for recovery words in an issue, pull request, support message or website. Use [private reporting](SECURITY.md) for security problems. Review builds and community forks carry no statement of store approval.

## Licence and contributions

CoinSnug's original software is provided under the [MIT licence](LICENSE). [Third-party and brand notices](NOTICES.md) apply separately. See [contributing](CONTRIBUTING.md) before sending a change.
