# CoinSnug changelog

## 12.5.6 · 26 December 2026

**Android and iPhone · 1.0.52 (build 55) · Source update**

- Coin Drop opens setup when there is no wallet. With an existing wallet, Silk Wave leads straight to **Wallet locked** on launch and return. The Welcome Back screen is gone. Manual and idle locks use Tuck. Reduce Motion skips the animations.
- A matching broadcast acknowledgement shows one **Pending** debit including the fee. The connected wallet checks for the transaction while providers index it. An uncertain response keeps inputs reserved. The wallet never resends automatically.
- Previously verified payments retain **Confirmed** and their last check time after restart or a failed refresh. Current confirmation counts and new payments require fresh data. Conflicting or missing records can still show an unknown status.

The [Android Direct APK record](SNAPSHOT.md#android-direct-apk) still belongs to [12.5.4](https://github.com/CoinSnug/mobile/tree/f7826aaec8308c7a6f6d9b3e1fa2b236e08557be/android-wallet/).

## 12.5.4 · 24 December 2026

**Android Direct APK · 1.0.50 (build 53)**

- The signed APK from [coinsnug.com](https://coinsnug.com/download/android/) now checks the minimum supported version directly with CoinSnug. A normal unlock can start syncing without a Play Store account. An unavailable or invalid check keeps the wallet offline and offers **Check again**.
- Private USB builds recognise supported ADB installation metadata on newer Android devices. The USB check is confined to private builds. Google Play bundles continue to require a Google Play response.
- The privacy policy identifies the service used by the selected build. **Unlock offline**, separate payment approval and the receipt contrast fix remain in place.

See the [release record](SNAPSHOT.md#android-direct-apk) for the APK checksum and signing certificate. iPhone remains at 12.5.3 (1.0.49, build 52).

## 12.5.3 · 24 December 2026

**Android and iPhone · 1.0.49 (build 52) · Source for review**

- The lock screen now shows the wallet actions and version without the privacy notices. Tap the shield before unlocking or open **Privacy policy** in Settings to see which providers receive your IP address and public Bitcoin address, and how address reuse can link payments.
- Normal unlock still refreshes the wallet automatically after the version check. **Unlock offline** remains available from the shield for one session. Sending still requires a separate approval.
- Android receipts now use darker, bold text for the note explaining why a receipt alone cannot prove an invoice was paid in full. The fix covers sent and received payments and includes a 4.5:1 contrast check at three screen widths.

The Android contrast fix retains build number 52. Identify the reviewed revision by its commit and [source manifest](SHA256SUMS). This repository provides source for inspection. Store distribution and independent security review are separate steps.
