# CoinSnug for iPhone 12.5.6

Version 1.0.52, build 55. This source candidate builds on the iOS 12.5.5 project (1.0.51, build 54). It contains Flutter source, original entry artwork and tests. It has no signing credentials or App Store approval. The [Android source](../android-wallet/) includes its own platform checks.

## Entry and lock screen checks

Run the tests in [the build guide](../BUILDING.md), then use a dedicated review iPhone. Compare both normal and enlarged text. Check device Reduce Motion and the app setting separately. Repeat after interrupting each motion.

1. Start with no stored wallet. Confirm Coin Drop settles on **Set up your wallet**. Check that Create wallet and Restore wallet enter the correct setup instructions. Return from each setup screen without completing setup.
2. With a stored test wallet, start the app. Check that the launch logo fades as the blue ribbon sweeps across the two cards. Silk Wave should reach **Wallet locked** in 1.70 seconds. Tap both the fingerprint and the centred **Unlock wallet** label in separate attempts.
3. Leave the dashboard and return from the app switcher. Confirm the same full Silk Wave entrance and that no balance or wallet activity appears. Repeat after interrupting the animation. With no wallet, check for the full Coin Drop sequence instead.
4. Lock from the dashboard and from Settings. Confirm that Tuck lasts 0.90 seconds, the previous page disappears immediately and **Wallet locked** remains in place. Repeat with the idle timeout. Background the phone midway through Tuck and confirm that resuming plays Silk Wave once. Cancel authentication and check that retry is available without another launch animation. Check **Wallet options** at default and enlarged text sizes on a compact phone.
5. Confirm that Wallet options keeps deletion behind its existing checks. Verify that the shield opens Privacy and support, the version is visible there, and Unlock offline works from either entry point. Check the Wallet options page closes when the device backgrounds.
6. Simulate a delayed or failed storage check. The app must not present a wallet-creation choice until it has verified that no wallet exists. The motion starts only when the check and initial artwork handoff are ready.

The Flutter entry screens use separate decorative layers and real text and buttons. They do not play video or capture a wallet screen. The iOS launch storyboard, privacy cover, authentication bridge, signing and broadcast code, dependency lockfile, bundle identifier and Xcode project are unchanged.

## Wallet behaviour

Once authentication and local wallet checks succeed, normal unlock, creation and restoration automatically start an Australian App Store version check. Apple receives the public app identifier and IP address. If the version check permits a connection, Blockstream and mempool.space receive the public Bitcoin address and IP address to refresh the balance and history. No additional prompt appears. The app does not sign or broadcast a payment on unlock. Every send still requires review and device approval.

For an offline session, choose the shield on the lock screen and tap **Unlock offline**. This skips the automatic requests and keeps sending disabled for this unlock. Locking clears the session. A normal unlock checks again. The receiving address, written-backup check, settings and any saved history remain available locally. A failed version check keeps the wallet offline with **Check again** available. The online session is capped at 15 minutes even during continuous interaction. Opening a website or email is a separate user action.

The same receiving and change address is retained for compatibility. Anyone who knows it can associate payments. Automatic checks reveal address activity to the providers on each connected unlock. Any future rotation must include durable receive/change indexes, discovery, recovery from words and tests for deposits to every earlier address.

On restart, after a failed refresh or when the 90-second freshness window expires, a verified historical payment retains **Confirmed** alongside the time of the last successful local check. A saved snapshot cannot supply current depth or authorise a new payment. A missing or contradictory record stays unresolved. A new observation can change the status, including after a reorganisation. A block number identifies the observed snapshot. Provider agreement cannot replace independent chain validation. A payment amount is the net change to this wallet. A matching approved pending transaction may also show the intended amount and recipient. A receipt alone does not prove an invoice was satisfied.

## Send and refresh checks

Use the simulated provider cases in `test/flow_test.dart` for these checks. A matching broadcast reply should produce one pending row and one debit including the fee, even with a slow local journal write. Wait for the automatic read. During initial indexing, a missing ID can trigger further reads after 5, 10, 20 and then 30 seconds. Provider rate limits take priority. The shorter interval applies to recent acknowledgements for up to two minutes from acknowledgement, using the saved first attempt time after reopening. Normal refreshes run every 30 seconds on eligible screens while unlocked.

Simulate a failed read, then restore matching pending and confirmed observations. Check that the time of the last successful snapshot stays fixed during the failure, the reserved inputs stay unavailable and the app makes only one broadcast. An ambiguous dispatch keeps its reservation without claiming success. Reopen offline, check Activity and open the saved receipt. The saved record must have no current depth or retry button.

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
| Balances and receipts | Exercise confirmed, failed refresh, offline restart, missing transaction and reappearance. Check cached time, height, historical confirmation, missing status, accessibility, fee, debit, underpayment and unrelated outputs. Never display a claimed recipient without verified evidence. |
| Pending spends | Exercise loss of reply, rejected submission, eviction, restart, exact retry, multiple sends, partial history, confirmed conflict, reorganisation and an interrupted upgrade. Check that no second payment is automatically sent. |
| Transactions | Use the isolated Core command below. Require the exact approved output scripts, amounts, change, fee, total, inputs and transaction ID to match the decoded, accepted transaction. Record all five destination families, single and multiple inputs, sweep, conflicts and chained change. |
| Independent review | Map the final artifact to OWASP MASVS storage, cryptography, authentication, network, platform, code, resilience and privacy controls. Record results and gaps per control. Retest the changes independently and identify the exact reviewed version and limitations in any public report. |

From the iPhone project directory, the first command checks synthetic comparator fixtures only. The second needs a verified Bitcoin Core 29 bin directory, Flutter and the locked packages. It runs the application review flow with a mock transport and disposable local regtest nodes.

```sh
python3 -IB tools/verify_ios_payments.py
python3 -IB tools/verify_ios_payments.py --core /path/to/bitcoin-29.0/bin
```

Do not approve release on the strength of source checks alone.
