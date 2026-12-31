# CoinSnug changelog

## Android and iPhone 12.8.60 · 31 December 2026

**[Android](android-wallet/REVIEW.md) and [iPhone](ios-wallet/REVIEW.md) · 1.0.132 (build 135) · Source update**

Both platforms include the following changes since [12.8.45](https://github.com/CoinSnug/mobile/tree/ae043bbe87cc578396f6b3e626f8393b54ae02d2).

- **Enamel artwork.** The blue C and gold coin appear on the launcher, splash screen, lock and setup cards, headers, Help, About and animated emblems. The colour launcher artwork uses the 90.31% scale introduced on iPhone. Android includes a monochrome icon for themed launchers. The visual tests now measure the Enamel and Silk button colours separately.
- **Setup and Wallet.** Infinity plays on startup and return when no wallet is saved. Sky ribbons and white Send and Receive buttons stay visible during the dashboard transitions.
- **Custom tokens.** Search a bundled directory or enter an identifier manually. Selecting a result checks the asset on its network. Saved tokens join the main list, opening selection, seven-day charts and payment shortcuts. See [directory sources and artwork](NOTICES.md#token-directory-and-emblems).
- **Portfolio and history.** The Porcelain chart centres the portfolio total and highlights the selected date and value. The online dashboard starts loading Activity. The first chart can show partial data at five seconds, with a warning for each outstanding network at ten seconds. Changing tabs retains the current unlock’s history. Lock clears that session.
- **Ethereum.** Direct transfers, internal calls and USDT transfers can recover independently after a failed lookup. Ethereum tokens share provider rate limits with ETH. Receipt checks now cover missing blocks and conflicting transaction positions.
- **Wallet removal.** When the initial Bitcoin read is unavailable, a verified empty recheck with no pending payments can proceed to approval. Changed balances and failed checks produce a visible warning. An unreadable payment record stops the operation.

**Android Windows fix (Fix1).** The [token catalogue test](android-wallet/test/token_catalogue_test.dart) converts Windows path separators to forward slashes before comparing files with Flutter asset keys. It still checks for missing and unexpected emblems. The fix changes only the test.

The [source snapshot](SNAPSHOT.md) includes review tools and synthetic test fixtures. Android retains optional background alerts. iPhone keeps foreground history checks. Standard builds keep Buy disabled.

## Android and iPhone 12.8.45 · 30 December 2026

**[Android](android-wallet/REVIEW.md) and [iPhone](ios-wallet/REVIEW.md) · 1.0.117 (build 120) · Source update**

Both platforms include the following changes since [12.8.41](https://github.com/CoinSnug/mobile/tree/6fbc278042e95b2715ac89f30dce4e5f86ded659).

- **Dashboard selection (12.8.42).** The balance panel waits for the initial asset ranking before showing a selection. It opens on the highest-value built-in holding or Bitcoin for an empty wallet. Selecting a row takes priority over late network responses.
- **Silk payment review (12.8.43).** Check the full address, network, amount, tag or memo and fee before approval. When a token and its network fee use different assets, the review lists each amount in its own currency. The new DM Mono font has a [bundled licence](NOTICES.md).
- **Buy keypad (12.8.44).** The private sandbox preview adds quick amounts, an in-app keypad and a picker for USD, AUD and EUR. Standard builds keep Buy disabled.
- **Restore wallet (12.8.45).** Choose 12, 15, 18, 21 or 24 English BIP39 words. Changing the count clears partial input. The native wallet storage checks accept each supported length, and backup review and verification use the original count. New wallets still generate 24 words.

The account paths, empty BIP39 passphrase, app identifiers, permissions and dependency lockfiles are unchanged. Existing wallets need no reset. The [source snapshot](SNAPSHOT.md) includes checks and test fixtures for both platforms. It contains no signed builds.

## Android and iPhone 12.8.41 · 29 December 2026

**[Android](android-wallet/REVIEW.md) and [iPhone](ios-wallet/REVIEW.md) · 1.0.113 (build 116) · Source update**

Changes since [12.8.27](https://github.com/CoinSnug/mobile/tree/866f85cde925d1d0359417176a9e1f464234a0ba) on both platforms

- The Shield coin and gold inner arc appear on the app icon, launch screen, wallet headers and animated emblems. Android includes adaptive and monochrome launcher artwork.
- Glacier cards and Signature headings appear on setup and lock. The Pearl key opens the device prompt. The Folio panel groups Create wallet and Restore wallet. Saving and restoring play a full animation after approval unless motion is reduced.
- Ledger rows highlight the selected asset and balance. Send and Receive use matching white buttons that stay white through both transitions. Receive adds the Silk background around the fixed QR code and address, including for custom tokens. Wallet and the optional Buy preview also update the Tidal wave.
- **Review backup** requires fresh device approval each time you view recovery words. The words disappear when you hide them, leave the screen, lock the wallet or reach the 60-second limit. Viewing them leaves the backup check date unchanged.
- During creation you can defer the three-word check after acknowledging the risk. The backup remains unverified until you check your copy. The setup, restore and deletion screens explain which accounts and tokens the 24 words cover.
- The iPhone Face ID usage description now covers recovery-word review. Android retains device authentication, screen protection and optional confirmation alerts. Both projects retain the existing wallet identifiers, storage format and dependency locks.

See [Build and review](BUILDING.md) for the platform checks. This publication contains source only.

## Android and iPhone 12.8.27 · 28 December 2026

**[Android](android-wallet/REVIEW.md) and [iPhone](ios-wallet/REVIEW.md) · 1.0.99 (build 102) · Source update**

Changes since the previous public snapshots of Android 12.8.9 and iPhone 12.8.10

- Orbit brings the coin around the Tidal cards on the Create and Restore screen at launch and on return from the background. Reduced motion shows the final pose immediately. Saved wallets keep Silk Wave.
- The dashboard adds seven-day price charts and sorts funded assets by fiat value. It preserves the default order for empty balances. Refresh and asset selection have regression tests covering late responses and switching assets while a chart loads.
- The payment flow has new transitions for scanning, fees, preparation, checking, processing and completion. The setup, Receive, Settings and wallet management screens share the updated visual design.
- Ethereum activity checks receipts and supplements missing transfer history. Incoming pending transfers depend on provider visibility and never add to the available balance.
- The optional Buy sandbox starts on Bitcoin. Returning from checkout clears the review screen and takes the user to the dashboard after any required unlock. Standard builds leave the sandbox disabled.
- Android keeps its notification options, lock behaviour and installation channels. The update includes the deletion confirmation fix and waits for scrolling to settle in the dashboard refresh test. iPhone continues to refresh activity in the foreground.

See [the source snapshot](SNAPSHOT.md) for the scope of this update. No new signed package is included.

## Android 12.8.9 and iPhone 12.8.10 · 27 December 2026

**[Android 1.0.81 (84)](android-wallet/REVIEW.md) and [iPhone 1.0.82 (85)](ios-wallet/REVIEW.md) · Source update**

- Both projects support Bitcoin, Ethereum, Solana, BNB Smart Chain and XRP Ledger. Built-in assets include USDT on Ethereum. Compatible custom tokens can be added on the four token networks.
- Activity combines asset histories, recent payments, pending transfers and a portfolio chart. Review individual receipts for exact amounts, fees and networks.
- Buy includes a private MoonPay sandbox preview. Standard builds leave checkout disabled. Service infrastructure, credentials and signing tools stay outside the repository.
- Android adds multi-asset confirmation alerts with opt-in settings. The iPhone update uses foreground history only, handles sparse chart data and shortens long amounts in the list while preserving receipt details.

See [the snapshot notes](SNAPSHOT.md) for verification scope. The Android package records below refer to earlier releases.

## 12.6.3 · 27 December 2026

**Android Direct APK and iPhone source · 1.0.59 (build 62)**

- The online dashboard shows an approximate fiat balance. Choose USD, AUD or EUR in Settings. USD is the default. Hidden balances and offline sessions pause price requests.
- Turn on local alerts for incoming or outgoing Bitcoin after 1, 3 or 6 confirmations. Amounts stay hidden by default. Background checks can be delayed. An offline unlock pauses them.
- Answering the notification permission dialog keeps the current settings sheet open. Leaving the app or reaching the timeout still locks the wallet.
- A stopped payment now explains when submission never started, when the outcome is uncertain and when a matching transaction is pending. Check Activity before retrying. CoinSnug never resends automatically.
- The inlaid emblem, unlock animation and transitions into Send and Receive now match across both apps. Reduce Motion skips these transitions.

[Historical verification](SNAPSHOT.md#android-direct-apk) · [12.6.3 source](https://github.com/CoinSnug/mobile/tree/7fb4c2297d96c7ec0ee5fb1e3d145ce09cc95d0e)

## 12.5.6 · 26 December 2026

**Android and iPhone · 1.0.52 (build 55) · Source update**

- Coin Drop opens setup when there is no wallet. With an existing wallet, Silk Wave leads straight to **Wallet locked** on launch and return. The Welcome Back screen is gone. Manual and idle locks use Tuck. Reduce Motion skips the animations.
- A matching broadcast acknowledgement shows one **Pending** debit including the fee. The connected wallet checks for the transaction while providers index it. An uncertain response keeps inputs reserved. The wallet never resends automatically.
- Previously verified payments retain **Confirmed** and their last check time after restart or a failed refresh. Current confirmation counts and new payments require fresh data. Conflicting or missing records can still show an unknown status.

The website also distributed CoinSnug 1.0.52 (55) for Android. The [12.5.6 source](https://github.com/CoinSnug/mobile/tree/e819c8dbc0edf1379dfe2c5785dfa99e52cf34b5) predates the current release.

## 12.5.4 · 24 December 2026

**Android Direct APK · 1.0.50 (build 53)**

- The signed APK introduced a check of the minimum supported version directly with CoinSnug. A normal unlock can start syncing without a Play Store account. An unavailable or invalid check keeps the wallet offline and offers **Check again**.
- Private USB builds recognise supported ADB installation metadata on newer Android devices. The USB check is confined to private builds. Google Play bundles continue to require a Google Play response.
- The privacy policy identifies the service used by the selected build. **Unlock offline**, separate payment approval and the receipt contrast fix remain in place.

See the [12.5.4 release record](SNAPSHOT.md#direct-1254) for the APK checksum and signing certificate. iPhone remains at 12.5.3 (1.0.49, build 52).

## 12.5.3 · 24 December 2026

**Android and iPhone · 1.0.49 (build 52) · Source for review**

- The lock screen now shows the wallet actions and version without the privacy notices. Tap the shield before unlocking or open **Privacy policy** in Settings to see which providers receive your IP address and public Bitcoin address, and how address reuse can link payments.
- Normal unlock still refreshes the wallet automatically after the version check. **Unlock offline** remains available from the shield for one session. Sending still requires a separate approval.
- Android receipts now use darker, bold text for the note explaining why a receipt alone cannot prove an invoice was paid in full. The fix covers sent and received payments and includes a 4.5:1 contrast check at three screen widths.

The Android contrast fix retains build number 52. Identify the reviewed revision by its commit and [source manifest](SHA256SUMS). This repository provides source for inspection. Store distribution and independent security review are separate steps.
