# CoinSnug for Android and iPhone

CoinSnug is a self-custody Bitcoin wallet. The two Flutter projects below preserve the app code for version **1.0.46, build 48**. Each has its own device integration, tests and release history.

> **Source for review only.** Both apps target Bitcoin mainnet. Do not import a real recovery phrase, use a funded wallet or send funds with a review build. No installer or signed store release is supplied here.

| Platform | Source snapshot | Native code | Minimum OS |
| --- | --- | --- | --- |
| [Android](android-wallet/) | 12.4 including the receipt contrast fix | [Kotlin and Java](android-wallet/android/app/src/main/) | Android 11 |
| [iPhone](ios-wallet/) | 12.2.27 | [Swift](ios-wallet/ios/Runner/) | iOS 15 |

## Start with the source

Both app directories contain a complete Flutter project. Keep their separate lockfiles. A change to one app does not automatically update the other.

| What to inspect | Where to start in each project |
| --- | --- |
| Recovery and transaction handling | `lib/wallet.dart` and `lib/bitcoin_address.dart` |
| Network requests | `lib/live.dart`, `lib/bitcoin_reader.dart` and `lib/bitcoin_probe.dart` |
| Payment state | `lib/payment_log.dart` and `lib/pending_sends.dart` |
| Receipt presentation | `lib/flow_receipt.dart` |
| Tests | `test/`, plus `ios/RunnerTests/` in the iPhone project |

## Check a clean checkout

Use Python 3.10+ and Flutter 3.41.5. On Windows replace `python3` with `py -3`.

```sh
python3 -IB tools/verify.py
python3 -IB tools/check_flutter.py both
```

See [build instructions](BUILDING.md) for simulator, unsigned Android, and isolated Bitcoin Core checks. The [snapshot notes](SNAPSHOT.md) describe the changes to packaging and the limits of verification.

## Protect your wallet

The app can send a public Bitcoin address and the device IP address to Blockstream and mempool.space. Blockstream also supplies fee estimates and handles signed transaction broadcasts. The wallet reuses one address for deposits and change. This can link payments. Fixtures and sample addresses in this repository are public. Never fund one.

CoinSnug will never ask for recovery words in an issue, pull request, support message or website. Use [private reporting](SECURITY.md) for security problems. Review builds and community forks carry no statement of store approval.

## Licence and contributions

CoinSnug's original software is provided under the [MIT licence](LICENSE). [Third-party and brand notices](NOTICES.md) apply separately. See [contributing](CONTRIBUTING.md) before sending a change.
