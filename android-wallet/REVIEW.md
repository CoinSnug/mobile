# CoinSnug for Android 12.6.3

**1.0.59 (62) · com.coinsnug.wallet.bitcoin · Android 11 and later · 27 December 2026**

This update follows CoinSnug Android 12.5.6, version 1.0.52 (55). It retains the app ID, Android Keystore aliases, encrypted storage locations, Bitcoin derivation and existing receive address. Keep the installed app, original signing route and offline wallet backup. Do not uninstall, clear storage or downgrade. A 12.4 client cannot read a new pending record with an attempt timestamp.

## Lock screen and privacy policy

The lock screen has no connection or address-reuse notice. Open the shield marked **Privacy and support** to read the policy before unlocking, or open **Privacy policy** in Settings. The policy describes automatic connections, what is shared and the privacy consequences of using a single Bitcoin address. The direct build describes the check at coinsnug.com.

The app checks local storage before choosing a screen. With a stored wallet, Silk Wave plays for 1.70 seconds on startup and on return from the background. With an empty vault, Coin Drop plays for 1.70 seconds and leads to wallet setup. When storage is unavailable, the app offers a retry. It never treats an unreadable record as an empty wallet.

A manual lock from the dashboard or Settings and an idle lock clear the active wallet before the 0.90-second Tuck animation. Silk Wave and Tuck both end on **Wallet locked**. The fingerprint and **Unlock wallet** label form one control. Cancelling authentication leaves the lock screen available for another attempt. Reduce motion skips the animation. Version information is available in **Wallet options**, **Privacy and support** and Settings. Wallet options also provides offline access and the existing deletion checks.

## Design and fiat estimates

The lock, entry and wallet artwork uses the same inlaid emblem as iOS 12.6.3. Gold Thread runs for 0.85 seconds when a wallet opens or a payment returns to the dashboard. Gold Trace runs for 0.65 seconds from the dashboard to Send or Receive. Both respect the motion settings.

USD is the default. AUD and EUR are available under Settings → Fiat currency. Android stores the currency separately from the six existing display flags. A visible, online dashboard requests public BTC rates from Coinbase over HTTPS. Coinbase receives the IP and public BTC rate request. The selected currency, wallet address, keys and balances stay out of the request. The app computes estimates locally and drops stale quotes. Fiat never enters Bitcoin payment arithmetic.

## Optional confirmation alerts

Alerts start off. Permission is requested on supported Android versions only after the user enables them. CoinSnug handles a transient permission dialog within the current authenticated visit. Backgrounding, timeouts and closing the visit invalidate an unanswered prompt. A user can turn off alerts even when offline.

Enabling stores the public Bitcoin address, enabled directions, depth, amount preference, authorised build and progress including up to 128 recent transaction IDs in a separate Android credential-protected, backup-excluded file. It contains no private keys, signed transactions or recovery words. The display of amounts is opt-in. The first verified tip sets a baseline. Sent amounts include the fee. The watcher checks after 1, 3 or 6 confirmations and suppresses repeated notices.

Android can schedule a network-constrained job about every 15 minutes after the first device unlock. Delivery can be delayed, particularly with battery or background restrictions. The job repeats the distribution check and compares confirmed history from Blockstream and mempool.space, which receive the public address and IP. It has no authority to unlock or spend. Newly reconciled dashboard history also updates the same confirmation progress. Disagreement or incomplete history can delay notifications. Check Activity before relying on a payment. Turning alerts off or deleting the wallet removes watch state and cancels the job and local notices.

## Unlock behaviour

A successful ordinary unlock, setup or restoration opens the dashboard and starts a version check. There is no connection confirmation. A valid result starts a balance and history refresh. Locking ends the interactive session. Only explicitly enabled alerts may continue checking while locked. The shield under **Privacy and support** on the lock screen offers **Unlock offline** for a single session. This skips automatic network checks and suspends alerts until a successful online unlock. A regular unlock still requires device authentication. Each payment still requires separate review and approval. Unlocking never submits, resubmits or approves a payment.

Blockstream and mempool.space receive the public Bitcoin address and IP address during sync. Blockstream also handles fee estimates and broadcast. The same address is used for deposits and change, which lets observers link payments. A different address scheme would require discovery and migration for previously used outputs. This version preserves existing recovery behaviour.

## Payment updates

The dashboard retains interrupted-payment feedback through refreshes. A stopped approval before submission differs from a lost response after dispatch. If the outcome is unclear, check Activity and wait for the existing attempt to resolve. An interrupted retry does not dismiss the original reservation. A lock can defer feedback until the next unlock. Process termination before a journal record exists can discard the transient notice.

A matching transaction ID from the broadcast service displays one **Pending** debit, including the fee, before waiting for indexing. The original input reservation stays in place. The last verified preflight snapshot retains its original 90-second freshness limit. If a refresh fails, only the saved balance and history remain available for display. Cached outputs cannot authorise a spend.

A connected wallet rechecks immediately. While a recent acknowledgement is still missing from the network view, reads back off from 5 to 10, 20 and then 30 seconds, subject to provider pauses. The initial indexing period lasts up to two minutes after acknowledgement. After reopening, the stored first attempt time is used when available. The app never automatically broadcasts again. Losing a reply leaves the attempt unresolved pending verification. Locking closes the visit and cancels the checks.

The dashboard, Activity, search and receipts retain previously verified **Confirmed** records with the local time and block of the last successful check. Only a fresh snapshot supplies a current confirmation count. An accepted outgoing payment is restored against the encrypted journal without double counting. Missing, replaced or inconsistent records can still show **Status unknown**. A new chain observation can change the result.

## Findings from the 1.0.46 engineering review

| ID | Change in this source | Remaining verification or limitation |
| --- | --- | --- |
| CS-01 | Pin Flutter 3.50.4, its engine and Dart 3.14.4 in the build checks. Require the new SDK minima, locked packages, system trust and HTTPS. | Build a new APK or bundle. Verify the shipped engine and trust decisions on Android. An older installed app is unchanged until upgraded. |
| CS-02 | A failed refresh or a snapshot older than 90 seconds hides live confirmation depth. Saved activity shows the last verified result and check time. | Check a receipt left open while the connection fails. Compare it after a fresh sync. |
| CS-03 | New encrypted pending records include first-attempt time. Older records remain readable. The wallet shows uncertainty, age when known and recovery steps. | An ambiguous send can remain reserved indefinitely. Time alone cannot prove rejection. Check restart, late confirmation and confirmed conflict on a disposable fixture. |
| CS-04 | Test the final review against independent expected scripts, inputs, recipient amount, change, fee, debit and decoded transaction using Bitcoin Core regtest. | Local fixtures use mock approval and storage. A real phone must exercise the native approval boundary. |
| CS-05 | Play-distributed builds require a successful Play response before wallet networking. A newer available build blocks the online session. The highest known version code persists independently of the wallet. | Validate the actual Play track and account. Availability depends on rollout, device eligibility and Play metadata. This cannot retrospectively disable 12.4. |
| CS-06 | The in-app privacy policy explains which providers see the IP and Bitcoin addresses and how address reuse can link payments. It is accessible before unlocking. | Reuse is still a privacy limitation. Rotation and a private node are outside this patch. |
| CS-07 | Distinguish net wallet movement, total fee and, where a matching record can be reconstructed, approved recipient and amount. Stale observations do not assert current confirmation counts. | A receipt cannot establish invoice terms or payment in full. Verify amounts against the original invoice. |

A failed or unknown Play response leaves the wallet offline with **Check again**. Recovery checks and the receive address remain accessible. An offered update opens only the fixed CoinSnug listing. The authenticated online visit expires after 15 minutes at most. A shorter user lock setting still applies. Play receives no address or transaction from the update checker. Announce urgent releases via the official listing and support channel, stage on an internal track, and complete rollout promptly for affected devices. An older client may still get an up-to-date response during a partial rollout.

## Android installation channels

- **Private USB.** The launcher and native build both opt in to the single-use review decision. Android can label ADB installs as OTHER. This case requires the Android shell as initiator and a shell or absent installer. A targeted package visibility query is limited to this APK. For older or unspecified metadata, the previous shell-or-absent rule remains in place. A known distribution version, an update owner or system app flags block the local exception. A Play failure never grants an exception. Keep this build private.
- **Direct APK.** The dedicated signed APK checks the app identifier, version and installed signing certificate against the certificate chosen at build time. It requests a single plain-text minimum version from https://coinsnug.com/api/android/version using system HTTPS trust without redirects. The website sees the request and IP address. The request includes no wallet address, device identifier or installed version. Malformed replies, timeouts and failed checks keep the wallet offline. The fixed update link opens https://coinsnug.com/download/android/ only after user action. No Play account or shell metadata is needed. Check an out-of-band signing fingerprint for a first install. An embedded certificate check alone cannot establish publisher identity.
- **Google Play.** Play bundles reject both APK flags and use Play’s update response. Both distribution modes preserve the existing minimum-version record. Only release APK tasks may select the direct or USB mode, and the two flags are mutually exclusive.

The direct minimum is a compatibility decision served over HTTPS. It does not authenticate a downloadable file. Keep signing keys outside the website. Secure the domain, hosting and publishing accounts. Verify the signed binary separately, and never increase the required build before a replacement is ready. Test future or malformed versions in an isolated fixture without changing the public requirement.

## Retest before distribution

Complete the notification permission, offline, motion, currency and payment cases in PHASE12.6.3.md. Also test a system prompt with both Allow and Deny, leaving the app during the prompt, reboot after opt-in, delayed delivery and revocation from system settings. Confirm that a notification opens the standard launcher, deletion removes alerts, and a fresh installation starts with all alerts off. Use a controlled test fixture for any confirmation events.


Use a spare Android phone with a disposable empty wallet. No real Bitcoin transfer is needed.

1. Verify package ID, build 62, signing certificate and target API 36. Upgrade from build 55 through the same signing route. Compare the receive address privately, then check labels, preferences and pending history. Verify the signed package inventory, manifest, signing provenance and dependency advisories.
2. Cancel an unlock. No wallet or update lookup should run. Unlock normally and check that the dashboard connects without a second connection prompt. Test offline unlock separately, background during the update check, screen lock, recents, process death and a rapid second unlock. Old callbacks must have no effect.
3. Check Keystore and camera behaviour on a physical phone. Test interrupted approvals and a failed backup check with disposable data. Run device-credential changes only on a dedicated throwaway fixture. Confirm secrets and private UI stay out of captures, logs and backups.
4. On a Play internal track, test a current, outdated, unavailable and freshly upgraded build. Check that the version requirement survives a restart and an offline launch. Confirm the store link opens the correct listing. Verify recovery remains available. Review transport with controlled test endpoints, including invalid chains and redirects. Do not send real addresses to test services.
5. Open a confirmed receipt, go offline and wait over 90 seconds. Check that **Confirmed** retains its last check time and the current depth disappears. Reconnect, pull down to refresh, compare the fee and amount, and verify that relocking clears private screens.
6. In the isolated harness, test a lost reply after submission, disappearance, exact retry, provider disagreement and confirmed conflict. For a live unresolved send, keep the wallet installed, check the original transaction ID with the recipient and refresh. Retry only the identical transaction if offered. Never send a second payment to free a reservation. Escalate a persistent hold through Settings → Help and support without sharing recovery words.

## Reproduce the checks

Use Python 3.9 or later for the Android scripts and the exact Flutter SDK on PATH. Run from this app directory. The optional local Core command requires the trusted Bitcoin Core 29.0 executables in the specified directory. It starts an isolated, temporary regtest with public networking disabled.

```text
python -IB tools/check_android.py --sdk
flutter --no-version-check pub get --enforce-lockfile
flutter --no-version-check analyze --no-pub
flutter --no-version-check test --no-pub --concurrency=2
flutter --no-version-check test --no-pub --dart-define=COINSNUG_LOCAL_REVIEW=true test/connection_test.dart
flutter --no-version-check test --no-pub --dart-define=COINSNUG_DIRECT_APK=true test/connection_test.dart
python -IB tools/verify_android_payments.py
python -IB tools/verify_android_payments.py --core /path/to/bitcoin-29.0/bin
```

For JVM tests, compile AndroidSession.kt, WalletRecords.kt and UpdatePolicy.kt from android/app/src/main/kotlin/com/coinsnug/wallet with tools/native/AndroidPolicyTest.kt using Kotlin 2.4.20 and JDK 17. Run com.coinsnug.wallet.AndroidPolicyTestKt. These tests exercise session ownership, update status and journal compatibility without a phone.

The standalone watcher regression command is in tools/native/WatchTest.kt. It checks public observation validation, persistence, notification depth, direction, privacy, duplicate suppression and simulated provider disagreement. Job scheduling, permission UI and delivery require device verification.

See the [Dart security advisory](https://github.com/dart-lang/sdk/security/advisories/GHSA-frr6-h895-5pxp) and [Google Play update integration](https://developer.android.com/guide/playcore/in-app-updates/kotlin-java). This is a developer retest plan. Physical devices, distribution artefacts and independent MASVS review require separate evidence.
