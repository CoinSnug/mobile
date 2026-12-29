# CoinSnug for Android and iPhone

CoinSnug is a self-custody wallet for BTC, ETH, SOL, BNB, XRP and USDT on Ethereum. Both projects also handle compatible custom tokens on Ethereum, BNB Smart Chain, Solana and XRP Ledger. Check the network, contract, mint or issuer before sending. ETH and BNB can share the same address string on different networks.

| Platform | Source milestone | App version (build) | Native code | Minimum OS |
| --- | --- | --- | --- | --- |
| [Android](android-wallet/) | [12.8.41](android-wallet/REVIEW.md) | 1.0.113 (116) | [Kotlin and Java](android-wallet/android/app/src/main/) | Android 11 |
| [iPhone](ios-wallet/) | [12.8.41](ios-wallet/REVIEW.md) | 1.0.113 (116) | [Swift](ios-wallet/ios/Runner/) | iOS 15 |

> **For source review.** These apps can access mainnet. Use disposable wallets on empty test devices. Never enter real recovery words or send funds to any example address.

[Changes](CHANGELOG.md) · [Build and review](BUILDING.md) · [Source snapshot](SNAPSHOT.md) · [Report a security issue](SECURITY.md)

## Changes in 12.8.41

Both apps now use the Shield icon on the home screen and inside the wallet. The lock and setup screens share the Glacier cards, and the wallet shows which asset is selected for Send and Receive. The QR code and address stay still as the new background moves.

**Settings → Review backup** lets you view the 24 recovery words after fresh device authentication. Viewing them leaves the verification date unchanged. The [changelog](CHANGELOG.md) explains the setup and recovery changes, including the option to defer verification during wallet creation.

## Explore the source

Each folder contains its own Flutter project and locked dependencies. Select one project and follow the paths below.

| Review area | Files |
| --- | --- |
| Setup and unlocking | `lib/main.dart`, `lib/entry_screen.dart`, `lib/choice_art.dart`, `lib/wallet.dart` |
| Backup review | `lib/folio_sheets.dart`, `lib/recovery_scope.dart`, `test/reveal_backup_test.dart` |
| Dashboard and price history | `lib/price_line.dart`, `lib/price_week.dart`, `lib/week_feed.dart` |
| Payments and recovery | `lib/pending_sends.dart`, `lib/payment_log.dart`, `lib/activity_recovery.dart` |
| Custom assets | `lib/token_sheet.dart`, `lib/token_payments.dart`, `lib/token_history.dart` |
| Activity and portfolio history | `lib/activity_feed.dart`, `lib/eth_activity.dart`, `lib/portfolio_activity.dart` |
| Optional checkout preview | `lib/buy_sandbox.dart` |
| Tests | `test/` in each project, plus [Android native tests](android-wallet/tools/native/) and [iPhone native tests](ios-wallet/ios/RunnerTests/) |

The Buy preview uses a private MoonPay sandbox. Normal builds leave it disabled. The repository excludes the hosted service, client configuration, deployment tools and signing credentials. No production checkout or installer accompanies this snapshot.

## Verify a clean checkout

Run these offline checks from the repository root using Python 3.10 or later. On Windows use `py -3` in place of `python3`.

```sh
python3 -IB tools/verify.py --fresh
python3 -IB android-wallet/tools/check_android.py
python3 -IB tools/check_ios.py
python3 -IB android-wallet/tools/verify_android_payments.py
python3 -IB ios-wallet/tools/verify_ios_payments.py
python3 -IB tools/review_android.py --prepare-only
```

See [BUILDING.md](BUILDING.md) for the separate Flutter versions, full test suites, isolated Bitcoin Core checks and unsigned native builds. The [historical verification records](SNAPSHOT.md#android-direct-apk) apply only to earlier signed packages.

## Privacy and review safety

Online use can disclose the device IP address and public account or transaction details to network services. Update and price requests also contact external providers. Read the in-app privacy policy before connecting. **Unlock offline** skips the automatic connection for that session.

Android offers optional background confirmation alerts. They start disabled. The iPhone version updates history in the foreground and removes the earlier notification feature. The two review documents above describe platform behaviour and test limitations.

Never include recovery words, wallet files, real transaction details or checkout URLs in reports. Use [private reporting](SECURITY.md) for security issues.

## Licence and contributions

CoinSnug's original software is provided under the [MIT licence](LICENSE). [Third-party and brand notices](NOTICES.md) apply separately. See [contributing](CONTRIBUTING.md) before sending a change.
