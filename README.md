# CoinSnug for Android and iPhone

CoinSnug is a self-custody wallet for BTC, ETH, SOL, BNB, XRP and USDT on Ethereum. Both projects also handle compatible custom tokens on Ethereum, BNB Smart Chain, Solana and XRP Ledger. Check the network, contract, mint or issuer before sending. ETH and BNB can share the same address string on different networks.

| Platform | Source milestone | App version (build) | Native code | Minimum OS |
| --- | --- | --- | --- | --- |
| [Android](android-wallet/) | [12.8.60](android-wallet/REVIEW.md) | 1.0.132 (135) | [Kotlin and Java](android-wallet/android/app/src/main/) | Android 11 |
| [iPhone](ios-wallet/) | [12.8.60](ios-wallet/REVIEW.md) | 1.0.132 (135) | [Swift](ios-wallet/ios/Runner/) | iOS 15 |

> **For source review.** These apps can access mainnet. Use disposable wallets on empty test devices. Never enter real recovery words or send funds to any example address.

[Changes](CHANGELOG.md) · [Build and review](BUILDING.md) · [Source snapshot](SNAPSHOT.md) · [Report a security issue](SECURITY.md)

## Changes in 12.8.60

**Wallet** shows saved tokens in the main asset list. Select one to see its balance and seven-day price chart when available. Send and Receive use the selected token’s network. **Add token** offers local search across 1,134 listings and manual entry by identifier.

**Activity** starts loading when you open Wallet online with balances visible. The portfolio displays available data by five seconds. If a network is still missing after ten seconds, Activity shows a warning and a retry option. Switching tabs reuses the current session’s history.

**Enamel** brings the reflective blue C and gold coin to both launchers, startup screens, headers and animations. The [changelog](CHANGELOG.md) covers the new setup animation, dashboard, portfolio chart and wallet removal checks.

## Explore the source

Each folder contains its own Flutter project and locked dependencies. Select one project and follow the paths below.

| Review area | Files |
| --- | --- |
| Setup and unlocking | `lib/main.dart`, `lib/entry_screen.dart`, `lib/choice_art.dart`, `lib/wallet.dart` |
| Emblem and motion | `lib/inlay.dart`, `lib/infinity_coin.dart`, `lib/confluence.dart`, `test/ribbon12210_test.dart` |
| Restore and backup review | `lib/folio_sheets.dart`, `lib/recovery_scope.dart`, `test/restore_lengths_test.dart`, `test/recovery_interop_test.dart`, `test/reveal_backup_test.dart` |
| Dashboard and price history | `lib/dashboard.dart`, `test/dashboard_order_test.dart`, `lib/price_line.dart`, `lib/price_week.dart`, `lib/week_feed.dart` |
| Payments and recovery | `lib/silk_review.dart`, `lib/pending_sends.dart`, `lib/payment_log.dart`, `lib/activity_recovery.dart` |
| Custom assets | `lib/token_catalogue.dart`, `lib/token_picker.dart`, `lib/token_dashboard.dart`, `lib/token_payments.dart`, `lib/token_history.dart` |
| Activity and portfolio history | `lib/activity_session.dart`, `lib/activity_feed.dart`, `lib/eth_activity.dart`, `lib/portfolio_activity.dart` |
| Optional checkout preview | `lib/buy_sandbox.dart`, `lib/buy_keypad.dart`, `lib/buy_picker.dart` |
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
