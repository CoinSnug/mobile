# CoinSnug for iPhone 12.5.3

Version 1.0.49, build 52. The starting point is the iOS 12.2.27 project from CoinSnug/mobile commit `c7e1e2fb29ac09d6d1625f3ce094055041c9dfda`. This is a source candidate. It has no independent sign-off, store approval or signed distribution artifact. The [Android source](../android-wallet/) includes its own platform-specific tests.

## Lock screen

The lock screen now shows the wallet actions and version without the disclosure text. Setup explains automatic refresh and where to find the offline option. The shield opens **Privacy and support** before authentication. In the privacy policy, check **Automatic connections**, **Network services**, **Payment checks and links** and **Public transactions** for the provider names, IP and public Bitcoin address, transaction links and address reuse. Confirm the same policy opens from Settings. Check the lock screen with and without a stored wallet, with normal and larger text. Check **Unlock offline** and automatic sync after a subsequent normal unlock. Wallet authentication, storage, address derivation and signing have not changed.

## Wallet behaviour

Once authentication and local wallet checks succeed, normal unlock, creation and restoration automatically start an Australian App Store version check. Apple receives the public app identifier and IP address. If the version check permits a connection, Blockstream and mempool.space receive the public Bitcoin address and IP address to refresh the balance and history. No additional prompt appears. The app does not sign or broadcast a payment on unlock. Every send still requires review and device approval.

For an offline session, choose the shield on the lock screen and tap **Unlock offline**. This skips the automatic requests and keeps sending disabled for this unlock. Locking clears the session. A normal unlock checks again. The receiving address, written-backup check, settings and any saved history remain available locally. A failed version check keeps the wallet offline with **Check again** available. The online session is capped at 15 minutes even during continuous interaction. Opening a website or email is a separate user action.

The same receiving and change address is retained for compatibility. Anyone who knows it can associate payments. Automatic checks reveal address activity to the providers on each connected unlock. Any future rotation must include durable receive/change indexes, discovery, recovery from words and tests for deposits to every earlier address.

A failed refresh, a reopened cache or a stalled check after 90 seconds makes saved balances unverified and current transaction status unknown. The time shown is the last successful local check. A block number identifies the observed snapshot. Provider agreement cannot replace independent chain validation. A payment amount is the net change to this wallet. A matching approved pending transaction may also show the intended amount and recipient. A receipt alone does not prove an invoice was satisfied.

## Unresolved sends

1. Keep the app installed. Check the transaction ID and the time of the first attempt. Older entries can lack a time. A missing result is inconclusive.
2. Refresh after connecting. If needed, check the exact ID against an independent trusted node and with the recipient. Never give support words, keys or a wallet export.
3. If the wallet offers an exact retry, compare the original recipient, amount, fee and transaction ID before approving. Never create a separate payment to clear a hold.
4. A confirmed matching payment or a confirmed competing spend in complete observed history can resolve the hold. Partial history, absence at providers and a local timer cannot. Some cases can remain reserved indefinitely. Escalate unresolved cases for review without deleting wallet state. A later reorganisation after a hold clears remains an open device and node test.

The encrypted journal retains its earlier representation alongside optional timestamps. If older code rewrites the journal, the age can become unavailable. Switching project source does not migrate, restore or downgrade an installed wallet.

## Release policy

For an urgent fix, publish a higher marketing version with a clear update notice after the upgrade and recovery checks below. Verify availability in Australia and every supported region before directing users to update. Avoid a phased rollout until its availability behaviour has been tested. Use a security notice and direct support for earlier builds without this control. A new client cannot retrospectively enforce an update in them.

This version checks the public Australian listing for `com.coinsnug.wallet.bitcoin`. Every newer listed marketing version is required for online actions. A higher observed version and its App Store ID remain in local preferences across normal restarts. A failed, invalid or regressing check keeps the wallet offline. Recovery stays local. A regular distribution build requires a verified listing. A failed lookup, invalid response or missing listing keeps it offline. A prior listing cannot be overridden by an empty result. Verify actual listing, bundle identity and availability before shipping. Client-side checks cannot revoke an old installation.

### Local review only

For a manual review run from this iOS project on a connected empty test device, use `flutter run --release --dart-define=COINSNUG_LOCAL_REVIEW=true -d DEVICE_ID` with the correct test device ID. Only this configuration automatically redeems the native one-use grant issued for a successful zero-result lookup before any valid listing was seen. It does not waive the Apple check, accept timeouts or override a required update. Check both configurations with `flutter test test/connection_test.dart` and `flutter test --dart-define=COINSNUG_LOCAL_REVIEW=true test/connection_test.dart`. For distribution, build from a clean checkout with the define unset. Never archive or distribute the local review build.

## Required verification

Work with disposable fixtures on isolated devices. Never load a funded wallet or send a mainnet transaction. Save redacted results with the source commit, build number, toolchain, device model, OS, time and reviewer.

| Area | Evidence required before release |
| --- | --- |
| Build and dependencies | Verify source hashes, Flutter revision, enforced lockfile and native inputs. Review dependency advisories and licensing. Record build log, archive digest, entitlements, signing team, bundle ID and distribution build identity. Compare the installed release with those records. |
| Flutter and native | Run analysis and every test with no skips. Execute RunnerTests in Xcode, then build the unsigned device target. Record simulator and physical results separately. |
| Recovery and isolation | On a disposable iPhone, generate and restore a test wallet. Confirm the same Native SegWit address after restart and a signed upgrade. Test wrong words, backup exclusion, device lock, failed authentication, app switching, screen capture, interrupted approvals and access after passcode change. Test passcode removal only on a dedicated expendable test phone. |
| Connectivity | Verify zero automatic requests before authentication, after cancellation or during offline unlock, including pull, navigation and deletion. Check Apple receives no wallet data. Test automatic refresh on successful unlock, setup and restore. Test unavailable, invalid, unlisted, current, older and newer releases, lock during lookup, timeout, retry and relaunch. Test both build configurations and switch to Receive and Settings during slow checks. Verify disclosures match observed data. |
| Balances and receipts | Exercise confirmed, failed refresh, offline restart, missing transaction and reappearance. Check cached time, height, unknown status, accessibility, fee, debit, underpayment and unrelated outputs. Never display a claimed recipient without verified evidence. |
| Pending spends | Exercise loss of reply, rejected submission, eviction, restart, exact retry, multiple sends, partial history, confirmed conflict, reorganisation and an interrupted upgrade. Check that no second payment is automatically sent. |
| Transactions | Use the isolated Core command below. Require the exact approved output scripts, amounts, change, fee, total, inputs and transaction ID to match the decoded, accepted transaction. Record all five destination families, single and multiple inputs, sweep, conflicts and chained change. |
| Independent review | Map the final artifact to OWASP MASVS storage, cryptography, authentication, network, platform, code, resilience and privacy controls. Record results and gaps per control. Retest the changes independently and identify the exact reviewed version and limitations in any public report. |

From the iPhone project directory, the first command checks synthetic comparator fixtures only. The second needs a verified Bitcoin Core 29 bin directory, Flutter and the locked packages. It runs the application review flow with a mock transport and disposable local regtest nodes.

```sh
python3 -IB tools/verify_ios_payments.py
python3 -IB tools/verify_ios_payments.py --core /path/to/bitcoin-29.0/bin
```

Do not approve release on the strength of source checks alone.
