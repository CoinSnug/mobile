# CoinSnug for Android 12.5.3

**1.0.49 (52) · com.coinsnug.wallet.bitcoin · Android 11 and later · 24 December 2026**

This update applies to CoinSnug Android 12.5.2, version 1.0.48 (51). It retains the app ID, Android Keystore aliases, encrypted storage locations, Bitcoin derivation and existing receive address. The version label now matches iOS. Keep the installed app, original signing route and offline wallet backup. Do not uninstall, clear storage or downgrade. A 12.4 client cannot read a new pending record with an attempt timestamp.

## Lock screen and privacy policy

The lock screen has no connection or address-reuse notice. Open the shield marked **Privacy and support** to read the policy before unlocking, or open **Privacy policy** in Settings. The policy describes automatic connections, what is shared and the privacy consequences of using a single Bitcoin address. The update does not change the data sent during a normal unlock.

## Receipt contrast

Build 52 includes a follow-up fix for the invoice note on sent and received payments. The note uses the darker bold text style. To distinguish this source from an earlier copy with the same version, check the Git commit and `SHA256SUMS`. The [focused tests](../BUILDING.md#android-receipt-contrast) enforce a minimum contrast ratio of 4.5:1.

## Unlock behaviour

A successful ordinary unlock, setup or restoration opens the dashboard and starts a version check. There is no connection confirmation. A valid result starts a balance and history refresh. Locking cancels the session. The shield under **Privacy and support** on the lock screen offers **Unlock offline** for a single session. This skips both the version check and the wallet network. A regular unlock still requires device authentication. Each payment still requires separate review and approval. Unlocking never submits, resubmits or approves a payment.

Blockstream and mempool.space receive the public Bitcoin address and IP address during sync. Blockstream also handles fee estimates and broadcast. The same address is used for deposits and change, which lets observers link payments. A different address scheme would require discovery and migration for previously used outputs. This version preserves existing recovery behaviour.

## Findings from the 1.0.46 engineering review

| ID | Change in this source | Remaining verification or limitation |
| --- | --- | --- |
| CS-01 | Pin Flutter 3.50.4, its engine and Dart 3.14.4 in the build checks. Require the new SDK minima, locked packages, system trust and HTTPS. | Build a new APK or bundle. Verify the shipped engine and trust decisions on Android. An older installed app is unchanged until upgraded. |
| CS-02 | A failed refresh or a snapshot older than 90 seconds invalidates live payment status. Saved activity remains identifiable and usable offline. | Check a receipt left open while the connection fails. Compare it after a fresh sync. |
| CS-03 | New encrypted pending records include first-attempt time. Older records remain readable. The wallet shows uncertainty, age when known and recovery steps. | An ambiguous send can remain reserved indefinitely. Time alone cannot prove rejection. Check restart, late confirmation and confirmed conflict on a disposable fixture. |
| CS-04 | Test the final review against independent expected scripts, inputs, recipient amount, change, fee, debit and decoded transaction using Bitcoin Core regtest. | Local fixtures use mock approval and storage. A real phone must exercise the native approval boundary. |
| CS-05 | Play-distributed builds require a successful Play response before wallet networking. A newer available build blocks the online session. The highest known version code persists independently of the wallet. | Validate the actual Play track and account. Availability depends on rollout, device eligibility and Play metadata. This cannot retrospectively disable 12.4. |
| CS-06 | The in-app privacy policy explains which providers see the IP and Bitcoin addresses and how address reuse can link payments. It is accessible before unlocking. | Reuse is still a privacy limitation. Rotation and a private node are outside this patch. |
| CS-07 | Distinguish net wallet movement, total fee and, where a matching record can be reconstructed, approved recipient and amount. Stale observations do not assert current confirmation counts. | A receipt cannot establish invoice terms or payment in full. Verify amounts against the original invoice. |

A failed or unknown Play response leaves the wallet offline with **Check again**. Recovery checks and the receive address remain accessible. An offered update opens only the fixed CoinSnug listing. The authenticated online visit expires after 15 minutes at most. A shorter user lock setting still applies. Play receives no address or transaction from the update checker. Announce urgent releases via the official listing and support channel, stage on an internal track, and complete rollout promptly for affected devices. An older client may still get an up-to-date response during a partial rollout.

The private USB release APK explicitly opts into COINSNUG_LOCAL_REVIEW on both the Dart and native sides. For a local test install without a recorded Play version, only shell-compatible or absent installer metadata, unspecified source, no update owner and no system flag permit the one-use local decision. Missing metadata cannot prove who installed an app. **Keep this APK private.** It does not check for releases on Play when the exception applies. Store bundles omit that flag and the build rejects it for bundle tasks. A network error cannot grant that exception.

## Retest before distribution

Use a spare Android phone with a disposable empty wallet. No real Bitcoin transfer is needed.

1. Verify package ID, build 52, signing certificate and target API 36. Upgrade from build 51 through the same signing route. Compare the receive address privately, then check labels, preferences and pending history. Verify the signed package inventory, manifest, signing provenance and dependency advisories.
2. Cancel an unlock. No wallet or update lookup should run. Unlock normally and check that the dashboard connects without a second connection prompt. Test offline unlock separately, background during the update check, screen lock, recents, process death and a rapid second unlock. Old callbacks must have no effect.
3. Check Keystore and camera behaviour on a physical phone. Test interrupted approvals and a failed backup check with disposable data. Run device-credential changes only on a dedicated throwaway fixture. Confirm secrets and private UI stay out of captures, logs and backups.
4. On a Play internal track, test a current, outdated, unavailable and freshly upgraded build. Check that the version requirement survives a restart and an offline launch. Confirm the store link opens the correct listing. Verify recovery remains available. Review transport with controlled test endpoints, including invalid chains and redirects. Do not send real addresses to test services.
5. Open a receipt, go offline, wait over 90 seconds and check that old confirmations cannot look current. Reconnect, pull down to refresh, compare the fee and amount, and verify that relocking clears private screens.
6. In the isolated harness, test a lost reply after submission, disappearance, exact retry, provider disagreement and confirmed conflict. For a live unresolved send, keep the wallet installed, check the original transaction ID with the recipient and refresh. Retry only the identical transaction if offered. Never send a second payment to free a reservation. Escalate a persistent hold through Settings → Help and support without sharing recovery words.

## Reproduce the checks

Use Python 3.9 or later for the Android scripts and the exact Flutter SDK on PATH. Run from this app directory. The optional local Core command requires the trusted Bitcoin Core 29.0 executables in the specified directory. It starts an isolated, temporary regtest with public networking disabled.

```text
python -IB tools/check_android.py --sdk
flutter --no-version-check pub get --enforce-lockfile
flutter --no-version-check analyze --no-pub
flutter --no-version-check test --no-pub --concurrency=2
flutter --no-version-check test --no-pub --dart-define=COINSNUG_LOCAL_REVIEW=true test/connection_test.dart
python -IB tools/verify_android_payments.py
python -IB tools/verify_android_payments.py --core /path/to/bitcoin-29.0/bin
```

For JVM tests, compile AndroidSession.kt, WalletRecords.kt and UpdatePolicy.kt from android/app/src/main/kotlin/com/coinsnug/wallet with tools/native/AndroidPolicyTest.kt using Kotlin 2.4.20 and JDK 17. Run com.coinsnug.wallet.AndroidPolicyTestKt. These tests exercise session ownership, update status and journal compatibility without a phone.

See the [Dart security advisory](https://github.com/dart-lang/sdk/security/advisories/GHSA-frr6-h895-5pxp) and [Google Play update integration](https://developer.android.com/guide/playcore/in-app-updates/kotlin-java). This is a developer retest plan. Physical devices, distribution artefacts and independent MASVS review require separate evidence.
