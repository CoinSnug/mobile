# CoinSnug for Android 12.8.60

**Version 1.0.132 · Build 135 · com.coinsnug.wallet.bitcoin · Android 11 and later · 31 December 2026**

See the [public build instructions](../BUILDING.md) for the toolchain and checks. This source update retains the application ID, Keystore aliases, encrypted storage locations and existing Bitcoin receive address. Keep your installed app and offline backup. Do not uninstall, clear storage or downgrade. Older versions may be unable to read newer pending records.

## What to verify in 12.8.60

Use a spare phone or emulator with disposable data. Check small screens, enlarged text, TalkBack and reduced motion. The standard build leaves Buy disabled.

| Area | What to verify |
| --- | --- |
| Restore wallet | On an empty test installation try each English BIP39 length, 12, 15, 18, 21 and 24 words. Check the 24-word default, an incomplete entry, an invalid checksum and a change of length after partial entry. Only a change of length should clear the entry. |
| Saved backups | With disposable fixtures, check the expected receive addresses after locking and reopening. Confirm that backup review and verification use the original count. Test both an existing 24-word wallet and a newly created one. Creation must always generate 24 words. |
| First selection | Let a custom token outrank every built-in holding. Delay balances and prices separately. Check that the first selected row, header, chart and Receive network agree. Verify Bitcoin on an empty wallet. A manual choice made during loading should survive a late quote. |
| Add token | Compare **Automatic** search and **Manual** entry for each supported network. Inspect the exact contract, mint or issuer and currency. Check the same symbol on different networks and two labels for one identifier. Only **Add to dashboard** should save the entry. |
| Token selection | Choose a saved token, switch quickly between same-symbol contracts, then delay one chart response. No graph should move to another token. Check Send and Receive, the fee asset, offline mode and removal of the selected token. Cancel before any payment approval. |
| Portfolio | Check the centred Porcelain total and gold selection marker. Switch between 7D, 30D and 90D, drag across the chart and tap Now. Gaps should remain visible. Hide balances and confirm the chart conceals the values. |
| Silk payment review | Use fixtures for all six built-in assets and a custom token. Compare the full address, network, amount, fee, tag or memo and token identifier with the draft. For USDT, check that the ETH fee stays separate. Edit the payment, let the review expire and lock during review in separate attempts. Stop before approval. |
| Buy preview | In the sandbox tests, try the keypad, quick amounts, delete and clear. Check 29, 30, 10,000 and 10,001 in each currency. Only amounts from 30 through 10,000 should reach review. Back should preserve the draft. Check that an ordinary build has no Buy tab. |
| Enamel | Compare the blue C, gold arc, coin and reflected light on the launcher, splash, cards, headers, Wallet options, Help and About CoinSnug. Try round and rounded-square masks. Check the silhouette separately with Android themed icons. The reflection should turn with the loading coin. |
| Setup | On an empty test installation, watch the Infinity ribbons cross around the Glacier cards. The rotating coin should settle with its wallet and plus sign visible. Test Create and Restore from 1.17 seconds, return with Android Back and reopen from Recents. Reduced motion should show the final pose immediately. |
| Lock | Watch Glacier during Silk Wave and Tuck. Press the Pearl key and check the gold arc turns unless motion is disabled. The key and **Unlock wallet** label form one TalkBack button. Each tap should start one approval. Cancel and retry. |
| Dashboard | Gold Trail follows unlock and Ripple follows creation or restoration. Check the Sky ribbons and gold line between the balance and shortcuts. The same artwork should stay visible through both fades. The row highlight must follow selection and hide amounts when balances are hidden. |
| Prices and asset order | Funded assets sort by value in the selected fiat currency. Equal values and zeros follow the default order. With balances hidden the original order returns. Switch currencies and check the seven-day chart, including missing history and saved token details. |
| BNB and dashboard stability | Tap BNB, ETH and BNB again during a refresh. Check the visible logo, balance, chart and Receive network together. No filled price placeholder or stray splash should appear. Hold a row while locking, then unlock. Old gestures must leave the new visit untouched. |
| Send and Receive | Both white buttons should keep their blue rims and white faces through the fades. Check Mosaic on Send and two six-second Silk loops on Receive. For a built-in asset and a custom token, compare the decoded QR value, visible address and copied address. The QR and its margin should stay still. Use fixtures to check camera, fees, Stardust during preparation, Satin during checking and the payment result. |
| Activity | Check an incoming pending ETH transfer, an outgoing confirmation, delayed indexing, pagination and partial history. A pending row requires matching evidence. Its availability depends on the provider. It never increases the available balance. Check SOL and token amount formatting against full receipt precision. |
| Settings | Change a display preference and inspect notification controls. Check that **About CoinSnug**, **Wallet options** and **Privacy and support** show version 1.0.132. |

The Android Activity reader supplements ETH discovery in the foreground. Optional background alerts retain their enrollment and delivery rules. Android protects the app window and ends the native wallet session on stop.

During a pull to refresh, verify the toolbar stays visible. Check the balance position after scrolling stops, then lock before the refresh completes. The late reply must leave the wallet locked.

## Activity timing and network checks

Use synthetic balances and delayed network replies. Start the clock when the online dashboard opens with balances visible. Keep the same clock when switching tabs.

1. Delay one history request. Expect the available portfolio data by five seconds. Return the missing history at eight seconds and check that the chart updates without a warning.
2. Delay the request past ten seconds. Expect one warning for that network. Tap **Retry** and check that late payments appear once. ETH and Ethereum USDT share the same retry. A history retry must never submit a payment.
3. Interrupt direct transfers, internal calls and USDT logs separately. Check that other results stay visible. Verify any recovered receipt against its transaction, block and position. Recheck partial results after the provider recovers.
4. Reopen Activity in the same session. The list should stay visible during a background refresh. Lock while a request is pending, then unlock offline. A late reply must never restore the previous session’s chart or warnings.

See the [directory and artwork notices](../NOTICES.md#token-directory-and-emblems) for the source of the local token listings. Verify each identifier independently of the icon or symbol.

## Setup, recovery and wallet removal

Use empty, disposable test wallets on separate installations. Keep your regular wallet installed. Keep test recovery words on paper and out of screenshots, recordings, logs and reports. Never use a funded wallet for these checks.

1. **Create a wallet.** Write down all 24 words in order. Check that the three-word challenge rejects an incorrect answer and accepts a correct one. Check the guidance on Bitcoin, Ethereum, Solana, BNB Smart Chain and XRP Ledger. The same words restore access to all five networks, including USDT and custom tokens. You may need to add custom tokens again to see them.
2. **Try Skip verification on a fresh setup.** Leave the warning without accepting it. No prompt should appear. Reopen the warning and confirm the acknowledgement is unchecked and **Skip and save** is disabled. Accept, then cancel device approval. Setup should remain incomplete. Repeat with approval. **Settings → Review backup** should show no successful check. Restore and **Verify backup** should have no skip option.
3. **Check Save and Restore.** After Android approval, watch one full 2.4-second animation before Ripple begins. With reduced motion, the artwork should stay still and the added wait should disappear. Cancel approval and check that the dashboard stays closed. Background the app during the animation and confirm a late reply leaves it locked.
4. **View the backup.** Open **Settings → Review backup → View recovery words**. Leave the consent screen, then retry and cancel authentication. In both cases the words should stay hidden. Approve a new request and compare all numbered words privately with the test copy. Check there are no copy, share or export actions. Each visit should require fresh consent and Android approval, including after **Unlock offline**.
5. **Hide the words.** Try **Hide words**, Android Back, switching apps and locking. With the default auto-lock setting, scroll for 60 seconds. Scrolling should never extend the display deadline. Repeat with a shorter auto-lock setting. Interrupt a pending approval and check that a late reply cannot reopen the words.
6. **Check the reminder.** Viewing the words should leave the verification date unchanged. Use **Verify backup** with the written test copy. Only a successful match should record a new date.
7. **Inspect both removal warnings.** Open **Settings → Delete wallet** and, on the lock screen, **Wallet options → Delete wallet**. Both routes should explain the consequences for every account and token. Leave the final confirmation blank and choose **Keep wallet**.
8. **Exercise the deletion checks with fixtures.** Simulate an unavailable first Bitcoin read followed by a verified zero balance with no pending payment. Check that the final local check and fresh approval remain necessary. Change the balance or lose verification on the last read and check for a new warning. An unreadable payment record must stop deletion. Cancel at the device prompt.

Where available, repeat with biometrics and a device credential. Check Android screen protection and the Recents preview with disposable data. A native session should end when the activity stops. Widget tests simulate interruptions. They cannot confirm how a physical phone handles system prompts or screen capture.

## Accounts, approvals and storage

One recovery phrase derives all built-in accounts. CoinSnug uses an empty BIP39 passphrase. A different passphrase or account path can produce different addresses. The app continues to read the existing Bitcoin wallet, fee metadata, confirmation preferences, payment history and encrypted pending journal. The package ID and original Bitcoin device key remain unchanged. ETH and USDT use Ethereum. BNB uses BNB Smart Chain. Their address strings match, so check the selected network before sending. SOL uses Solana and XRP uses XRP Ledger. The custom token list includes supported Ethereum, BNB Smart Chain, Solana and XRP Ledger assets. A restored wallet may need the custom list added again.

Every payment, return, cancellation and trust-line change uses its own device confirmation. The native prompt validates the current session and update grant before and after approval. A lock revokes queued replies. Transaction construction, signing, review matching and network preflight stay in the shared app code. A durable reservation must succeed before broadcast. Nonce conflicts, uncertain responses and pending replacements stay reserved until the relevant network checks resolve them. The locked deletion probe returns presence only. New holds on any chain or Bitcoin returns are included in deletion checks. The token list and recent Activity rows are stored separately, encrypted and tied to this wallet. Failed history reads cannot free an input or clear a reservation.

## Activity and recovery

Open Activity to see all supported accounts, filter and search, load older pages, inspect a receipt or open its network explorer. ETH history checks direct and internal flows, contract activity and Ethereum USDT logs. Android uses Routescan for discovery, PublicNode and dRPC for transaction evidence, Binplorer and BNB Chain for BNB, Solana RPC for signatures and account changes, and Ripple for validated XRP activity. Standard token histories and recovery use additional public network services disclosed under Privacy. Coverage depends on provider availability. Older activity or a provider disagreement can leave gaps. A stored row is a display aid and never establishes final payment status.

Returning to Activity restores the selected filters, range, position and displayed rows within that visit. The dashboard and Activity can refresh independently of transaction list changes. The next online unlock can display saved public history as **Last seen** until checked. Offline unlock retains Bitcoin activity and pauses background alerts. Charts use UTC closes and label partial coverage. One observation makes a dated point without a return percentage. With no usable observations the grid is empty. Missing dates remain gaps. An incomplete data set has no return percentage. A transient failure can show **Last verified history** for the current wallet, date, currency and range.

**Recover funds** checks an unresolved transaction. Bitcoin returns and Ethereum or BNB replacement transactions are offered only where supported after the required checks. A replacement spends a fee if confirmed and can lose the race to the original. Solana and XRP check expiry and network evidence. A timeout alone never releases a payment. No confirmed transaction can be reversed by this feature.

## Lock screen and privacy policy

Open **Privacy and support** before unlocking or from Settings. The policy describes automatic connections, address reuse, custom token requests, explorer links and notifications. The Direct build describes its update check at coinsnug.com.

The app checks local storage before choosing a screen. With a stored wallet, Silk Wave plays for 1.70 seconds on startup and on return from the background. With an empty vault, Infinity plays for 1.80 seconds on launch and return, leading to the Create and Restore buttons. When storage is unavailable, the app offers a retry. It never treats an unreadable record as an empty wallet.

A manual lock from the dashboard or Settings and an idle lock clear the active wallet before the 0.90-second Tuck animation. Silk Wave and Tuck both end on **Wallet locked**. The Pearl key and **Unlock wallet** label form one control. Cancelling authentication leaves the lock screen available for another attempt. Reduce motion skips the animation. Version information is available in **Wallet options**, **Privacy and support** and Settings. Wallet options also provides offline access and the existing deletion checks.

## Design and fiat estimates

The blue cards on lock and setup share the Glacier artwork. The 0.85-second entrance uses Gold Trail on unlock and Ripple after creation or restoration. Returning from payment uses the payment result instead of replaying the unlock animation. Gold Trace runs for 0.65 seconds from the dashboard to Send or Receive. Both respect the motion settings.

USD is the default. AUD and EUR are available under Settings → Fiat currency. Android stores the currency separately from the six existing display flags. A visible, online dashboard requests public BTC rates from Coinbase over HTTPS. Coinbase receives the IP and public BTC rate request. That request contains no wallet address, keys or balances. The seven-day chart requests public hourly data from Coinbase or Kraken. A saved token can request history from DefiLlama using its network, public token identifier and currency. The app computes estimates locally and drops stale quotes. Fiat never enters Bitcoin payment arithmetic.

## Optional confirmation alerts

Alerts start off. Permission is requested on supported Android versions only after the user enables them. CoinSnug handles a transient permission dialog within the current authenticated visit. Backgrounding, timeouts and closing the visit invalidate an unanswered prompt. A user can turn off alerts even when offline.

Existing Bitcoin-only consent stays Bitcoin-only until the user chooses **Enable all six assets**. New enrollment includes all six built-in assets. Custom tokens are excluded. Enabling stores public addresses, directions, depth, amount preference, authorised build and progress in a separate Android credential-protected, backup-excluded file. It contains no private keys, signed transactions or recovery words. The display of amounts is opt-in. The first verified tip sets a baseline. Native outgoing changes can include network fees. USDT network fees use ETH. The watcher checks after 1, 3 or 6 confirmations and suppresses repeated notices.

Android can schedule a network-constrained job about every 15 minutes after the first device unlock. Delivery can be delayed, particularly with battery or background restrictions. The job repeats the distribution check and compares confirmed history from Blockstream and mempool.space, which receive the public address and IP. When enabled for all assets it also consults the other networks described above. It has no authority to unlock or spend. Newly reconciled dashboard history also updates the same confirmation progress. Disagreement or incomplete history can delay notifications. Check Activity before relying on a payment. Turning alerts off or deleting the wallet removes watch state and cancels the job and local notices.

## Unlock behaviour

A successful ordinary unlock, setup or restoration opens the dashboard and starts a version check. There is no connection confirmation. A valid result starts a balance and history refresh. Locking ends the interactive session. Only explicitly enabled alerts may continue checking while locked. **Wallet options** and **Privacy and support** on the lock screen both offer **Unlock offline** for a single session. This skips automatic network checks and suspends alerts until a successful online unlock. A regular unlock still requires device authentication. Each payment still requires separate review and approval. Unlocking never submits, resubmits or approves a payment.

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

A failed or unknown Play response leaves the wallet offline with **Check again**. Recovery checks and the receive address remain accessible. An offered update opens only the fixed CoinSnug listing. The authenticated online visit expires after 15 minutes at most. A shorter user lock setting still applies. Play receives no address or transaction from the update checker. Availability can differ during a partial rollout.

## Android update policy

Play builds use Play’s update response. The Direct APK checks the installed package and signer before requesting the minimum supported build over HTTPS. The request includes no wallet address, device identifier or installed version. An invalid response or timeout leaves the wallet offline. Both channels retain their highest observed minimum version. A minimum-version response cannot authenticate a downloaded file. The local review exception is separate and cannot override an update requirement. See the [public build guide](../BUILDING.md) for channel differences.

## Device checks

Complete the notification permission, offline, motion, currency and payment cases described above. Also test a system prompt with both Allow and Deny, leaving the app during the prompt, reboot after opt-in, delayed delivery and revocation from system settings. Confirm that a notification opens the standard app entry screen, deletion removes alerts, and a fresh installation starts with all alerts off. Use a controlled test fixture for any confirmation events.

Use a spare Android phone with a disposable empty wallet. No real transfer is needed.

1. Verify package ID, build 135, signing certificate and target API 36. Upgrade a disposable installation from a previous build through the same signing route. Compare the receive address privately, then check labels, preferences and pending history. Verify the signed package inventory, manifest, signing provenance and dependency advisories.
2. Cancel an unlock. No wallet or update lookup should run. Unlock normally and check that the dashboard connects without a second connection prompt. Test offline unlock separately, background during the update check, screen lock, recents, process death and a rapid second unlock. Old callbacks must have no effect.
3. Check Keystore and camera behaviour on a physical phone. Test interrupted approvals and a failed backup check with disposable data. Run device-credential changes only on a dedicated throwaway fixture. Confirm secrets and private UI stay out of captures, logs and backups.
4. On a Play internal track, test a current, outdated, unavailable and freshly upgraded build. Check that the version requirement survives a restart and an offline launch. Confirm the store link opens the correct listing. Verify recovery remains available. Review transport with controlled test endpoints, including invalid chains and redirects. Do not send real addresses to test services.
5. Open a confirmed receipt, go offline and wait over 90 seconds. Check that **Confirmed** retains its last check time and the current depth disappears. Reconnect, pull down to refresh, compare the fee and amount, and verify that relocking clears private screens.
6. In the isolated harness, test a lost reply after submission, disappearance, exact retry, provider disagreement and confirmed conflict. For a live unresolved send, keep the wallet installed, check the original transaction ID with the recipient and refresh. Retry only the identical transaction if offered. Never send a second payment to free a reservation. Escalate a persistent hold through Settings → Help and support without sharing recovery words.

## Reproduce the checks

See [Build and review](../BUILDING.md) for the Flutter SDK, locked dependencies, test suites and synthetic payment checks. For the Android session tests, check the cases in `tools/native/AndroidPolicyTest.kt` for an unbound, active, closed and reopened visit. Backup review should require the same unlocked visit even when offline. Payment approval still requires a valid update grant.

For JVM tests, compile AndroidSession.kt, WalletRecords.kt and UpdatePolicy.kt from android/app/src/main/kotlin/com/coinsnug/wallet with tools/native/AndroidPolicyTest.kt using Kotlin 2.4.20 and JDK 17. Run com.coinsnug.wallet.AndroidPolicyTestKt. These tests exercise session ownership, update status and journal compatibility without a phone.

For storage tests, also compile NativeHolds.kt, MultiOutbox.kt and TokenFields.kt with tools/native/WalletStorageTest.kt. Run WalletStorageTestKt in the same package with the built-in synthetic fixtures.

The standalone watcher regression command is in tools/native/WatchTest.kt. The account fixtures in tools/native/WatchChainsTest.kt exercise the four additional readers, including Ethereum USDT. It checks public observation validation, persistence, notification depth, direction, privacy, duplicate suppression and simulated provider disagreement. Job scheduling, permission UI and delivery require device verification.

See the [Dart security advisory](https://github.com/dart-lang/sdk/security/advisories/GHSA-frr6-h895-5pxp) and [Google Play update integration](https://developer.android.com/guide/playcore/in-app-updates/kotlin-java). This is a developer retest plan. Physical devices, distribution artefacts and independent MASVS review require separate evidence.
