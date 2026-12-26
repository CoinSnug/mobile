# CoinSnug for iPhone 12.6.3

Version 1.0.59, build 62. This source candidate builds on CoinSnug for iPhone 12.6.2 (1.0.58, build 61). It retains the notification permission, interrupted payment and simulator file protection fixes. It contains Flutter source, original entry artwork and tests. It has no signing credentials or App Store approval. The [Android source](../android-wallet/) includes its own platform checks.

## Artwork checks for 12.6.3

1. Compare the Home Screen icon with the blue C and gold coin in the launch screen, privacy cover and in-app branding. The shape, depth of the blue inlay and position of the coin should match. Check the edges on light and dark backgrounds.
2. Launch from a cold start, unlock, open Settings and switch apps. Check the artwork at each transition for clipping, stretching or a flash of the older mark. The privacy cover must hide all wallet information.
3. Check a compact and a larger iPhone. Verify the wordmark stays legible at both sizes and that the icon appears sharp at native scale. Repeat with Reduce Motion enabled.

## Notification and payment regression checks

1. On a disposable iPhone with a fresh permission state, enable transaction notifications. Check both Allow and Don’t Allow on separate fresh test installations. Expect the same Settings sheet after either answer, with the correct permission state. Confirm the privacy cover disappears once the scene is active. A later app switch must lock the wallet. Repeat the prompt with a real background transition and with a 15-second timeout. Both must require a new unlock.
2. Run `test/notification_settings_test.dart` to vary the order of method replies and lifecycle events. The permission exception belongs only to the open notification sheet. The native session, scene, address binding, deadline and online grant must remain valid before a change is saved.
3. Use `test/payment_recovery12227_test.dart`, `test/dispatch_test.dart` and `test/outcomes11821_test.dart` with synthetic data. Check that interrupted approval, expiry, failed checks and failure before writing any transaction bytes give a reason. A retry must preserve the original reservation. Simulate a lost acknowledgement followed by no match, an unconfirmed match, a confirmation and an unrelated transaction. A missing reply never justifies a new send.
4. Lock during approval and again after dispatch. Check that the lock screen contains no payment details and the next authenticated visit explains the interruption. The in-memory flag stores a stage only. On process restart, the existing encrypted preparation and dispatch markers determine what can be recovered. No new keys, wallet format or signing rules are introduced. A pre-record cancellation cannot be recovered after process termination.
5. With balances hidden, verify that a pending result contains no transaction ID, amount or recipient. Check small screens, large text and VoiceOver. Dismissing the message must leave the underlying reservation intact.

## Confirmation alerts and wallet isolation

Use **Settings → Notifications** to control confirmation alerts. Both directions are selected by default but alerts require explicit opt-in. Amounts start hidden. The default depth is one, with three and six also available. The app never receives an APNs token. No remote service sends alerts to the phone.

**Session boundary.** The existing Flutter reset and native session closure still run on a real background transition. The system permission sheet can temporarily make the scene inactive. Hidden, paused, detached, device protection loss and capture still close the session. A late permission result cannot configure a new session. The normal tap response has no custom action, data, URL or unlock path.

**Public data.** Only a foreground session with a successful owner binding can change the subscription. Enabling requires the existing online version gate. A separate file in Application Support under `ConfirmationAlerts-v1` contains the public address, a wallet UUID, choices, build eligibility, block checkpoints and up to 128 recent public transaction IDs. It excludes monetary values, spending data and signing credentials. It uses iOS protection until the first device unlock and is excluded from backups. The original wallet file retains complete protection. The Keychain items are unchanged. The watch file is intentionally accessible to the app while the phone is subsequently locked. It can reveal payment history through public lookups. A person with access to an alert may also see transaction direction and timing.

**Delivery.** A fresh reconciled tip in the authenticated visit supplies the starting point. Without one, the first successful observation establishes a silent baseline. An enabled foreground session reuses validated history. While backgrounded, iOS may run `com.coinsnug.wallet.bitcoin.confirmations` via BGAppRefreshTask. A task requests another opportunity no earlier than 15 minutes later. This is not a delivery deadline. Each task checks system permission, the enrolled build and public App Store status before using the two Bitcoin services. A local-review installation can accept an unlisted response only after an approved local-review visit on that build. A background check cannot grant payment authority. The reader compares mainnet identity, matching tip, summary, confirmed rows and final tip with both providers. It uses ephemeral HTTPS, rejects redirects and bounds time and size. A failed check does not move the checkpoint. The wallet still makes its own spending and receipt decisions.

**Limits.** Checks report net change to the wallet address. Negative values include fees, positive values exclude unrelated outputs and zero change is silent. More than three new matches in one check produce a single count. Only confirmed activity since enrolment qualifies. A short overlap handles recent replacement blocks and suppresses repeat IDs. A reorganisation can still change status after delivery. Two providers cannot guarantee chain validity. iOS, connectivity, notification settings and provider lag can delay or suppress alerts. The background reader checks up to 50 confirmed rows. A gap waits for foreground catch-up, which can process up to 2,048 recent rows. For a larger gap, inspect Activity and re-enable alerts to set a new baseline. Delivery is best effort, and the wallet does not use an alert as evidence of payment.

### Additional iPhone checks

1. Upgrade a disposable 12.6.2 installation, launch and unlock with alerts off. Verify no permission request, background scheduling or notification-specific address traffic. Compare the wallet address and fiat preference before and after.
2. Deny permission. Check the link to iPhone Settings. Grant permission there, authenticate on return, enable and verify the starting status. Interrupt the permission prompt by backgrounding. Expect the privacy cover, a cleared native session, no late settings commit and a locked return.
3. Run the Mac checks. The simulator exercises the watch file with synthetic data, including a second write, backup exclusion and two clears. If the simulator omits the protection attribute, the test logs that limitation. Any reported value must match the expected class. To verify on hardware, open `ios/Runner.xcworkspace` in Xcode, choose the Runner scheme and a dedicated, passcode-protected test iPhone as the destination. In the Test navigator, run `RunnerTests → WatchProgressTests → testSeparateFileIsProtectedAndCanBeClearedTwice`. Xcode installs a test build on that phone. This test uses a temporary directory and must report `completeUntilFirstUserAuthentication` for both writes. Missing or unexpected attributes fail on hardware. Record this result separately. Launching the app with `run-iphone.sh` does not run XCTest. Use synthetic observations for notification content. Do not send a real payment to test alerts.
4. On a test device, allow Background App Refresh and background CoinSnug after an online visit. In the debugger, check the registered task and launch and expire it using Apple's background-task testing workflow. Inspect both a suspended and a cold background launch. Verify the task completes once, makes no vault, signing, fiat or broadcast calls and cannot start authentication. Inspect the privacy cover on return. Repeat with the phone locked after its first device unlock. Confirm iOS can read only the separate watch file for this task.
5. Check that both providers must agree, a timeout or version failure remains silent and a pending payment produces no notification. Verify one notice at the selected depth, no repeats on reopening, no change misclassified as a receive and no amounts unless enabled. Tap the alert from a locked phone, authenticate with iOS, then check that CoinSnug still requires its usual wallet authentication.
6. Verify offline unlock pauses future reads even after locking, then resume with a successful online unlock. Disable the master switch during pending work and verify cancellation, removal of delivered alerts and removal of the separate file. Repeat with deletion of an empty test wallet, a new wallet and a restart. Check that no previous subscription returns. Deletion or creation can clear the watch record before the final wallet write, so recheck preferences if that write is interrupted.
7. Test Background App Refresh disabled and restored, Low Power Mode, notifications disabled in iOS, Focus, a force-quit, reboot and extended suspension. Record genuine device delivery separately from simulated tasks. Never promise a specific notification interval.

## Dashboard currency checks

The Bitcoin balance in BTC or sats remains the primary amount. The second amount is an estimate for display only. Changing the currency must never change a payment, fee, spendable balance or transaction record.

1. Upgrade a disposable 12.6.2 test installation with non-default display preferences. Confirm that the original Bitcoin unit, hidden balance choice, haptics, Reduce Motion and auto-lock interval survive the update. A wallet with no currency preference should use USD.
2. Under **Settings → Preferences → Fiat currency**, select each of USD, AUD and EUR. Return to the dashboard, lock, unlock and restart. Verify the selected currency survives a restart. Change the Bitcoin unit and verify the currency preference stays the same. Test a failed preference write and a malformed stored value.
3. Use the simulated rates in `test/fiat_test.dart` and the interface cases in `test/fiat_settings_test.dart`. Compare estimates for zero, fractional and large balances, then switch from BTC to sats. Confirm that the same quantity of Bitcoin produces the same estimate. Test compact screens, larger text and VoiceOver. Hide the balance and check that the estimate is absent from the screen and accessibility tree.
4. Inspect redacted network records. Each price refresh should make one unauthenticated request to `https://api.coinbase.com/v2/exchange-rates?currency=BTC` for all three rates. Confirm there is no wallet identifier, address, balance, transaction, recovery data or selected currency in the request. Verify that the request follows authentication, local checks and permission to connect from the Apple version check.
5. Keep the dashboard visible with the balance shown and check the 60-second refresh interval. Hide the balance, open another screen, lock or background the app during a delayed reply. Check that no new price request starts while the dashboard is ineligible. Repeat with offline unlock and a failed or blocking Apple check. A delayed reply must never reveal an amount in a hidden or locked session.
6. Simulate a timeout, malformed response and stale price. During a failed refresh the previous quote may remain for up to 90 seconds after receipt, less any HTTP cache age. Check that an unavailable price or stale wallet snapshot shows no numeric estimate. Confirm that a rate failure leaves the Bitcoin balance, transaction list and connection status unchanged. Restore a valid response and verify that the estimate returns.
7. Pull down on the dashboard to refresh. A manual price refresh can run before the next automatic check. Repeated pulls within ten seconds of a request should not start another price request. Verify that switching currencies recalculates the estimate locally from the same rates.

## Gold Trace checks

1. Tap **Send** on the dashboard. Check that the gold line moves from the button towards the amount and clears within 650 ms. Enter a test amount, then change the fee option. Neither action should replay the animation.
2. Return to the dashboard and tap **Receive**. Check that the line follows the outside of the QR card for 650 ms. Verify that the QR code remains readable and the displayed address matches the one copied.
3. With disposable test fixtures, go back from payment review to Send, leave the QR scanner and reopen a pending payment for review. Gold Trace should appear only when opening Send or Receive from the standard dashboard buttons.
4. Tap Back or swipe back during each animation. The dashboard should use the original fade. Lock or background the app during each animation and check that no payment details remain visible.
5. Test each shortcut with large text and a hidden balance. Enable Reduce Motion in iOS and in CoinSnug separately. Either setting should skip the animation.

## Dashboard transition checks

1. Unlock a disposable wallet online and offline. Complete setup and restoration separately using test data. Each successful entry should play Gold Thread once over 850 ms. Check that the centred logo reaches the header cleanly and the gold thread joins the dashboard wave.
2. Open Send and tap Back. Repeat with a back swipe, then check both ways of leaving Receive. Each completed return should use the original fade with no centred logo or gold thread. Cancel a swipe halfway through and confirm the current screen stays open.
3. Use the simulated payment fixtures to check dashboard entries after a payment result. Gold Thread should still play once. Return from Activity and Settings separately, then refresh the balance. None of these three actions should replay Gold Thread.
4. Cancel authentication. No dashboard content or Gold Thread should appear. Interrupt the animation by backgrounding the app and verify that the privacy cover replaces the dashboard. Reopen, unlock and check that the animation starts once.
5. Check compact and large phones, enlarged text and a hidden balance. Enable device and in-app Reduce Motion separately. In both cases, confirm there is no logo travel or moving thread.

## Entry and lock screen checks

Run the tests in [the build guide](../BUILDING.md), then use a dedicated review iPhone. Compare both normal and enlarged text. Check device Reduce Motion and the app setting separately. Repeat after interrupting each motion.

1. Start with no stored wallet. Confirm Coin Drop settles on **Set up your wallet**. Check that Create wallet and Restore wallet enter the correct setup instructions. Return from each setup screen without completing setup.
2. With a stored test wallet, start the app. Check that the launch logo fades as the blue ribbon sweeps across the two cards. Silk Wave should reach **Wallet locked** in 1.70 seconds. Tap both the fingerprint and the centred **Unlock wallet** label in separate attempts.
3. Leave the dashboard and return from the app switcher. Confirm the same full Silk Wave entrance and that no balance or wallet activity appears. Repeat after interrupting the animation. With no wallet, check for the full Coin Drop sequence instead.
4. Lock from the dashboard and from Settings. Confirm that Tuck lasts 0.90 seconds, the previous page disappears immediately and **Wallet locked** remains in place. Repeat with the idle timeout. Background the phone midway through Tuck and confirm that resuming plays Silk Wave once. Cancel authentication and check that retry is available without another launch animation. Check **Wallet options** at default and enlarged text sizes on a compact phone.
5. Confirm that Wallet options keeps deletion behind its existing checks. Verify that the shield opens Privacy and support, the version is visible there, and Unlock offline works from either entry point. Check the Wallet options page closes when the device backgrounds.
6. Simulate a delayed or failed storage check. The app must not present a wallet-creation choice until it has verified that no wallet exists. The motion starts only when the check and initial artwork handoff are ready.

The Flutter entry screens use separate decorative layers and real text and buttons. They do not play video or capture a wallet screen. The iOS launch storyboard, dependency lockfile and bundle identifier are unchanged. The Runner target adds WatchReader.swift and WatchNotifications.swift. Info.plist permits one background fetch identifier. No remote notification entitlement is needed.

## Wallet behaviour

Once authentication and local wallet checks succeed, normal unlock, creation and restoration automatically start an Australian App Store version check. Apple receives the public app identifier and IP address. If the version check permits a connection, Blockstream and mempool.space receive the public Bitcoin address and IP address to refresh the balance and history. No additional prompt appears. The app does not sign or broadcast a payment on unlock. Every send still requires review and device approval.

The visible dashboard automatically refreshes BTC exchange rates from Coinbase every 60 seconds while online with the balance shown. Coinbase can see the connection IP address and the request for BTC rates. The app sends no wallet data or selected currency to Coinbase. CoinSnug calculates the estimate locally from the displayed balance, including pending sends. It hides stale estimates and does not show a price offline.

For an offline session, choose the shield on the lock screen and tap **Unlock offline**. This skips the automatic requests and keeps sending disabled for this unlock. Locking clears the session. A normal unlock checks again. The receiving address, written-backup check, settings and any saved history remain available locally. A failed version check keeps the wallet offline with **Check again** available. The online session is capped at 15 minutes even during continuous interaction. Opening a website or email is a separate user action.

The same receiving and change address is retained for compatibility. Anyone who knows it can associate payments. Automatic checks reveal address activity to the providers on each connected unlock. Any future rotation must include durable receive/change indexes, discovery, recovery from words and tests for deposits to every earlier address.

On restart, after a failed refresh or when the 90-second freshness window expires, a verified historical payment retains **Confirmed** alongside the time of the last successful local check. A saved snapshot cannot supply current depth or authorise a new payment. A missing or contradictory record stays unresolved. A new observation can change the status, including after a reorganisation. A block number identifies the observed snapshot. Provider agreement cannot replace independent chain validation. A payment amount is the net change to this wallet. A matching approved pending transaction may also show the intended amount and recipient. A receipt alone does not prove an invoice was satisfied.

## Send and refresh checks

Use the simulated provider cases in `test/flow_test.dart` for these checks. A matching broadcast reply should produce one pending row and one debit including the fee, even with a slow local journal write. Wait for the automatic read. During initial indexing, a missing ID can trigger further reads after 5, 10, 20 and then 30 seconds. Provider rate limits take priority. The shorter interval applies to recent acknowledgements for up to two minutes from acknowledgement, using the saved first attempt time after reopening. Normal Bitcoin balance and history refreshes run every 30 seconds on eligible screens while unlocked. The separate price refresh runs every 60 seconds on the eligible dashboard.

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
| Connectivity | With notifications off, verify zero automatic requests before authentication, after cancellation or during offline unlock. With alerts enabled, test the separate locked checks below and verify that Unlock offline pauses them. Check Apple receives no wallet data. Test automatic refresh on successful unlock, setup and restore. Test unavailable, invalid, unlisted, current, older and newer releases, lock during lookup, timeout, retry and relaunch. Test both build configurations and switch to Receive and Settings during slow checks. Verify disclosures match observed data. |
| Fiat display | Record preference migration, estimator accuracy with controlled rates, hidden and offline behaviour, currency selection, redacted Coinbase requests and recovery from price failures. |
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
