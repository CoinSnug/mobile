# CoinSnug changelog

## 12.5.3 · 24 December 2026

**Android and iPhone · 1.0.49 (build 52) · Source for review**

- The lock screen now shows the wallet actions and version without the privacy notices. Tap the shield before unlocking or open **Privacy policy** in Settings to see which providers receive your IP address and public Bitcoin address, and how address reuse can link payments.
- Normal unlock still refreshes the wallet automatically after the version check. **Unlock offline** remains available from the shield for one session. Sending still requires a separate approval.
- Android receipts now use darker, bold text for the note explaining why a receipt alone cannot prove an invoice was paid in full. The fix covers sent and received payments and includes a 4.5:1 contrast check at three screen widths.

The Android contrast fix retains build number 52. Identify the reviewed revision by its commit and [source manifest](SHA256SUMS). This repository provides source for inspection. Store distribution and independent security review are separate steps.
