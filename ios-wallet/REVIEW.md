# CoinSnug for iPhone 12.8.60

**Version 1.0.132 · Build 135 · com.coinsnug.wallet.bitcoin · 31 December 2026**

See the [public build instructions](../BUILDING.md) for the toolchain and checks. The bundle identifier and account paths are unchanged. Existing wallets keep the original recovery word count. CoinSnug uses the first address on each supported path with no BIP39 passphrase. It does not search other accounts or paths. The iPhone app reads history in the foreground and has no background confirmation alerts. The standard build leaves Buy disabled.

## What to verify in 12.8.60

Use an empty test installation and synthetic data for these checks. Use the current artwork and control names below when following historical checklists. Repeat with VoiceOver, enlarged text and Reduce Motion.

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
| Enamel | Compare the Home Screen, Search and Settings icons. Look for the reflected light on the blue C, the gold arc and the polished coin. Compare the launch image, privacy cover, lock and setup cards, headers, Help and **About CoinSnug**. Check that About shows 1.0.132. |
| Animated artwork | Inspect the loader, the empty Activity illustration and a fixture for **Preparing payment**. The highlight should turn with the coin. The separate blue checking illustration should keep its keyhole. |
| Setup | Watch Infinity settle on the Glacier cards. Confirm VoiceOver reads the heading once. Open each illustrated row and return to the same settled screen. |
| Lock | Check Glacier during Silk Wave and Tuck. Press the Pearl key and watch the gold arc turn unless motion is reduced. The key and **Unlock wallet** text should form one VoiceOver button. Tap each in separate attempts and expect one prompt per tap. Cancel and retry. **Wallet options** should remain separate. |
| Dashboard | Gold Trail follows unlock and Ripple follows creation or restoration. Check the Sky ribbons and gold line between the balance and shortcuts. The same artwork should stay visible through both fades. The row highlight must follow selection and hide amounts when balances are hidden. |
| Wallet | Check that the stack loader has space above the asset list during connection. The rows should move back when loading ends. Pull to refresh and check the small stack in the toolbar. |
| Asset order | Compare full fiat values before rounding. Priced holdings sort highest first, followed by positive holdings without prices, then empty rows. Check the original order within ties. Hiding balances restores the original order and removes amounts from VoiceOver. |
| Price line | Compare the seven-day change for a unit of the selected asset with hourly samples. Vary the holding and confirm the market trend stays the same. Try a token with a matching ticker on another network. Missing quotes should suppress the comparison. |
| Selection and refresh | Tap BNB, ETH and BNB again while a chart is loading. Check that the logo, value, chart, selected row and Receive network agree even after reordering. A delayed reply must not replace a newer selection. Inspect the loading label and press feedback for clipping. |
| Privacy cover | Switch apps during a refresh and after touching a row. The public cover should remain until a safe lock frame is ready in the foreground. A stale reply must never reveal a balance or reopen a previous tab. Repeat with Control Centre and a slow connection. |
| Send and Receive | The white buttons should keep their blue rims and white faces through both fades. Check Mosaic on Send and two six-second Silk loops on Receive. The QR and white margin should remain still. Compare the decoded QR, displayed address and copied address for a built-in asset and custom token. Use fixtures to check camera, fees, Stardust during preparation, Satin during checking and the payment result. |
| Settings and removal | Check the backup reminder and access to Privacy and support. On a disposable test wallet, inspect both deletion warnings. Leave the final confirmation blank and choose **Keep wallet**. Check large text, scrolling, keyboard access and Reduce Motion. |

Built-in hourly market prices use Coinbase with Kraken as a fallback. Historical currency conversion uses Kraken. Custom token history uses DefiLlama with a public network and asset identifier. Check redacted requests for unexpected wallet data. Hide balances, go offline or lock during a delayed price request. A late reply must not reveal a hidden chart or balance.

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
3. **Check Save and Restore.** After iPhone approval, watch one full 2.4-second animation before Ripple begins. With reduced motion, the artwork should stay still and the added wait should disappear. Cancel approval and check that the dashboard stays closed. Background the app during the animation and confirm a late reply leaves it locked.
4. **View the backup.** Open **Settings → Review backup → View recovery words**. Leave the consent screen, then retry and cancel authentication. In both cases the words should stay hidden. Approve a new request and compare all numbered words privately with the test copy. Check there are no copy, share or export actions. Each visit should require fresh consent and iPhone approval, including after **Unlock offline**.
5. **Hide the words.** Try **Hide words**, dismissing the sheet, switching apps and locking. With the default auto-lock setting, scroll for 60 seconds. Scrolling should never extend the display deadline. Repeat with a shorter auto-lock setting. Interrupt a pending approval and check that a late reply cannot reopen the words.
6. **Check the reminder.** Viewing the words should leave the verification date unchanged. Use **Verify backup** with the written test copy. Only a successful match should record a new date.
7. **Inspect both removal warnings.** Open **Settings → Delete wallet** and, on the lock screen, **Wallet options → Delete wallet**. Both routes should explain the consequences for every account and token. Leave the final confirmation blank and choose **Keep wallet**.
8. **Exercise the deletion checks with fixtures.** Simulate an unavailable first Bitcoin read followed by a verified zero balance with no pending payment. Check that the final local check and fresh approval remain necessary. Change the balance or lose verification on the last read and check for a new warning. An unreadable payment record must stop deletion. Cancel at the device prompt.

On an isolated test iPhone with synthetic data, check that active screen recording blocks a reveal. A screenshot notification arrives after capture, so it cannot protect words already on screen. Never photograph or record real recovery words. Check that the privacy cover hides wallet contents in the app switcher.

In `RunnerTests`, check that backup review has its own approval purpose, accepts only a fresh token and requires the current bound wallet even when payments are allowed. The Flutter tests in `test/reveal_backup_test.dart`, `test/skip_verification_test.dart` and `test/verify_backup_test.dart` cover separate parts of the flow. Keep simulator results separate from device results.

## Infinity on wallet setup

Use an empty test installation. After the wordmark, check that two blue ribbons form a figure eight around the Glacier cards. The coin should flip to the blue C and settle on the white card with its wallet and plus sign facing forward.

1. In separate runs, tap Create wallet and Restore wallet from 1.17 seconds. The complete sequence should settle at 1.80 seconds. Back should show the settled cards.
2. Switch away and return during the entrance. Check for one clean replay. With Reduce Motion enabled, the still image and actions should appear as soon as the wallet check completes.
3. On a test installation with a stored wallet, check that launch and return show the 1.70-second Silk Wave leading to the Pearl key.

## Ethereum Activity

Use the fixtures in `test/eth_activity_test.dart`. An incoming pending transfer requires matching transaction evidence from a provider that exposes it. Check that the expected change leaves spendable funds untouched. Test an unrelated address, a self-transfer and contradictory block data.

For a confirmed transfer, compare the hash, receipt, exact position within the block and confirmation count. Check that the receipt changes from **Expected change** to **Wallet change**. Test interrupted history pages and supplemental Routescan results, including repeated traces and internal operations. A provider can omit transactions. Activity alone must never release a local payment reservation.

## Activity and privacy checks for 12.8.10

1. Open Privacy and support. Confirm that the policy explains the public App Store lookup and the information Apple receives, with no country-specific language. The update endpoint and supported currencies are unchanged.
2. Start Activity with no verified values. Expect an empty grid and **Loading portfolio history…** while requests are active. With a single observation, expect one dated marker and no performance figures or scrubbing. With two or more observations, inspect the UTC dates. Missing days must stay blank.
3. After a complete graph appears, interrupt one history service and refresh. Earlier closes remain available as **Last verified history**. A new quote may change the amount above it. The app never connects those old closes to a fresh total while a provider is unverified. Check the normal line returns once the missing data is verified. An empty market response must retain earlier closes for the same currency and UTC date.
4. With one network unavailable on first load, compare the caption listing exclusions with the visible points. The historical values and endpoint use the same asset group. Confirm there is no balance change percentage on a partial chart. If the sole funded account has no reliable history, check for a single current point instead of a flat zero history. Change currency, remove a custom token and lock the wallet. Previous totals must never migrate across these changes.
5. Inspect incoming and outgoing SOL at 320, 375, 393 and 440 points. Compare one lamport and 42.123456789 SOL against a standard BTC row. Expect 0.000000001 and 42.12345678 SOL respectively. Confirm the latter receipt keeps all nine digits. At regular text sizes the title and status stay on the left, with the SOL and fiat amounts aligned on the right. Check exact fee and balance change in each receipt. Large accessibility text may use extra space.

6. Test incoming and outgoing custom tokens on all four networks. Check 0.00000001, 0.000000019, one wei, a large whole amount and a long fractional amount. Only the list shortens amounts. Check search, receipt, network fee and fiat valuation against the original.
7. Delay two networks and a custom token price response independently. During the first load confirm the grid remains empty while rows arrive. Once settled, check for one line. Repeat with a slow refresh. The previous verified line should remain stable when inputs are unchanged. Switch 7D, 30D and 90D quickly, scrub, and return to Now. Test Reduce Motion and the hide, lock and offline transitions. Check frame pacing in a Profile build on a physical iPhone.

## Activity audit and acceptance checks for 12.8.8

### What changed

| History | Failure reproduced | Change to verify |
| --- | --- | --- |
| ETH | A missing receipt repeatedly blocked a page. A malformed token log could hide the ETH movement. | Retry the failed lookup, keep independent rows, and continue past the gap when there is a cursor. A failed direct index can use one additional Routescan page. Each candidate still needs transaction and receipt evidence. |
| Ethereum USDT | Incomplete token data could affect another asset or lead to duplicate gas. | Check the pinned contract, raw units, ETH gas and a paired transfer under both asset filters. In All, the same fee appears once. |
| BTC | Explorer order differences could reject valid transactions even within one block. | Each service follows its own cursor in a full scan. Both must agree on transaction facts and the anchored snapshot. On a normal return, the two first pages can detect a change without reading every old page. A display check cannot refresh spending authority. |
| SOL | A bad lookup could discard other signatures in the same response. | Check surviving transfers, the slot, the retry cursor and the independent continuation. Verify a credit smaller than the wallet-paid fee. |
| BNB | A shared timestamp could skip multiple transactions or leave an invalid cumulative cursor. | Compare dense groups using transaction hashes, then reconcile the final balance and sender nonce. A changed first page invalidates obsolete totals. Internal-only transfers can still be absent. |
| XRP | Sparse history and malformed entries could hide neighbouring payments. | Check validated ledger changes using Ripple’s s2 history service. Verify the destination tag, a partial payment and a valid payment alongside a malformed entry. |
| Tracked tokens | Missing block times, dense EVM logs, multiple Solana token accounts or non-payment XRP trust-line changes could hide transfers. | Compare raw quantities by network and contract, mint or issuer and currency. Check earlier pages, damaged records and interrupted refreshes. Removing a token must remove it from the saved timeline. |

### On-device checks

1. Open Activity online. On first use, allow network indexing to finish. Note a known ETH transaction ID and its exact value. Check both directions, ETH gas, USDT and a contract transfer separately. Look up each ID in Activity after loading the relevant pages. Use only public transaction IDs for comparison.
2. Select a coin, change the chart range and scroll down. Switch tabs several times, including during a slow response. Expect the same selection, scroll position and rows. An unchanged head should leave the list steady. A new transaction should appear once. Pull to refresh and check the status of an existing transaction.
3. Interrupt just one provider. The other histories must remain available. Retry the failed page and check that older transfers remain accessible where a continuation exists. Gaps must not produce a false chart value. A sparse chart keeps its labelled preview.
4. Lock and unlock online. Repeat after restarting the app. Saved rows can appear before the first new response. Check **Last seen**, an unavailable provider, a newly confirmed transaction and a locally pending transaction. A queued payment takes precedence over a saved row. Confirm the original wallet identifier and the same Receive addresses.
5. Hide balances and try offline unlock. Neither state should expose a cached multi-asset timeline. Use separate disposable fixtures for deletion, wallet switching and cache damage. Do not delete a wallet to troubleshoot a payment.

### Limits and storage

The existing Bitcoin display cache is separate. The additional encrypted file stores up to 384 finalized rows per built-in non-Bitcoin asset and 48 per tracked token within a shared 2,000,000-byte payload. The app binds it to this wallet and account set. It excludes it from backups, discards invalid data and removes the file with the wallet. The list stores public receipt facts, including amounts and transaction IDs. It has no keys, signing permissions, spending state or market prices. Page cursors and session filters expire on lock. Offline unlock shows the existing Bitcoin history only.

A new unlock checks current pages again. While Activity is open, automatic history checks run about once a minute when idle. Bitcoin keeps its own normal verification schedule. An unresolved lookup may require extra pages. Public indexers can omit old records, internal transfers or activity for closed token accounts. The list groups changes by asset and transaction ID. A missing record alone cannot establish payment failure. No new payment or recovery attempt is needed to test the timeline.

## Check Activity loading and missing data

1. Open Activity before the first balance lookup completes. Expect a grid while loading. With no observations after the checks finish, expect **Not enough data**. When a current total arrives, check that it agrees with Wallet. An unavailable amount stays blank with a dash. A confirmed zero may display zero.
2. Switch between 7D, 30D and 90D. Tap and drag the empty grid. It should never report a historical value, a gain or a percentage. Vertical scrolling and transaction filters must still work.
3. One known observation adds a marker. With at least two observations, verify that the interactive chart returns automatically. Tap a missing day to check that its value stays unknown. The chart should leave gaps between disconnected observations.
4. Unlock offline and check that no cached fiat price appears. Hide balances and return to Activity. The private preview should reveal no portfolio value, real curve or payment details. Show balances again and verify the normal timeline returns.
5. Check an empty Bitcoin-only timeline. The preview appears alongside the existing initial lookup or empty state. A real monthly flow chart still handles recorded payments.

## Historical Buy checks from 12.8 to 12.8.7

The synthetic fixtures cover amount limits, currency changes, asset and address consistency, signed destinations, stale callbacks, failed loads and dismissal. A return or browser error must never create a receipt, reopen a locked wallet or change the mainnet ledger. See the [public build guide](../BUILDING.md) for test scope.

## Check the 12.8.3a repair

Follow the [public build instructions](../BUILDING.md). Check that Xcode compiles RunnerTests and that the six tests in `NativeRecoveryJournalTests` complete on the simulator. The fixture uses `solanaBlockhash` to avoid a name clash with `NSObject.hash`.

## Checks for 12.8.3

Use the offline fixtures for settlement, conflicts and fee checks. Test UI and signing prompts only on a dedicated device. Do not broadcast test payments on mainnet.

1. Restore a synthetic 12.8.2 ETH Max reservation at zero available balance. Open the Activity receipt. Verify that a missing hash does not clear the hold. Check the self address, nonce and gas in the cancellation review. Dismiss, deny authentication, lock during the check and reopen. Confirm that no payment is submitted in any of these cases.
2. Simulate an acknowledgement lost after dispatch, local storage failure, pending and finalized originals, a winning cancellation and an unidentified finalized spend. Inspect both providers and the refreshed balance. Repeat with BNB, USDT and custom tokens, including competing nonces. Confirm that the signed cancellation contains no contract call or amount.
3. Check SOL and XRP, their tokens and XRP trust lines with a still-valid payment, expired payment, missing or contradictory history and an old record lacking expiry details. Only a proven expiry releases the reservation. Verify that offline mode sends no requests.
4. Simulate missed acknowledgements for Bitcoin, including Max and confirmed input conflicts. Reopen Activity and inspect a same-input return. A saved return blocks a competing retry to the original recipient. Check stale input rejection, device approval, saving before broadcast and both confirmation outcomes.
5. Run the simulator and unsigned build checks on a Mac. Confirm synthetic Buy activity cannot alter mainnet status.

## Checks for 12.7.11

### Custom token totals and history

1. Compare the dashboard’s priced custom tokens with **Activity → Total portfolio**. Check the token subtotal, the currency and the seven-, 30- and 90-day views. Compare full balances before rounding. Check two amounts below one cent that have a combined value above the rounding threshold. Test duplicate user labels, the same contract address on different networks, several tokens in one receipt and a signed XRP Ledger trust line. Each token contributes once and native network fees remain in the network ledger.
2. Check a pending send. The current estimate honours the reservation and the remaining native fee balance. The past series starts from observed on-chain units before those caps. A mined transfer changes only dates at or after the transfer. Selling or sending the entire holding today preserves yesterday’s balance. Recheck after a confirmation, a failed transaction and a refresh.
3. Compare known daily amounts with genuine historical prices. Activity asks DefiLlama for up to 90 completed days by contract, mint, or issuer and currency, in groups of five tokens. Accept quotes within five minutes of the UTC boundary. Check confidence, decimal metadata, exact identifiers, conflicting samples, signed amounts and the available historical FX rate. No current quote is applied to an earlier date.
4. Test a missing balance, an expired quote, an unavailable saved list, a token that has no daily price history and a single absent observation. **Priced assets** identifies partial current totals. A live-only holding stays in the current total. The timeline omits it from both ends, marks the exclusion and suppresses the change comparison. A missing observation within a supported series breaks the line. Check refresh, older pages and interruptions. Changing filters cannot change holdings.
5. The ledger keeps verified continuous pages separate from entries beyond a gap. Full history must reconcile to observed balances. For Solana all queried source accounts must finish first. During a visit, additional automatic reads are limited to two pages per token and six extra pages overall. Check manual continuation and retry. Lock during a price lookup and confirm that no delayed reply enters the next session.

### Settings and recovery

1. Open **Settings → Assets and networks** on a narrow iPhone and with enlarged text. Check VoiceOver labels and the back gesture. No balance or account identifier should appear on the top-level page.
2. Under **Wallet addresses**, compare all six choices with their Receive screens. Verify the full address, QR contents and clipboard. Switch while a copy is pending. An absent account or inconsistent shared EVM addresses must not fall back to a different network.
3. Under **Custom tokens**, check contract, mint and issuer details using locally saved fixtures. Verify the empty, unavailable and offline states. Return to the dashboard to add or remove a token. Confirm a lock dismisses the sheet and its selected identifier.
4. Test BTC and sats separately from the wallet-wide fiat display. Check backup details for all account paths, including Ethereum USDT. Confirm that deletion warnings mention the locally saved token list.

## Checks for 12.7.10

### Ethereum Activity

1. Compare known ETH and Ethereum USDT receipts with Activity. Include a transfer received through a contract, an account with no internal transfers, multiple traces in one transaction and more than six transaction hashes at one height. Check the ETH fee and net movement once. Check **All**, **ETH** and **USDT** separately.
2. Choose the seven-day graph, then check older pages. Initial loading aims for 20 distinct transaction IDs over up to four pages. Select ETH or USDT and scroll near the bottom. Verify page boundaries, including blocks split across pages. Dense blocks have bounded scans. A provider gap must remain visible.
3. Simulate a missing receipt, a throttled request, an unexpected network and inconsistent data. Validate the fallback against the original hash and block. Retry a missing page after scrolling further back. Keep verified rows through partial refreshes and tab switches. Reject late results after lock. A local pending record must not gain finality from an old page.

### Dashboard amounts and market quotes

1. Test values with 0, 6, 8, 9 and 18 decimals, including 0.000000001 and a negative XRP Ledger line. Compare the shortened header and rows with the exact amount in details, payment review and receipts. Use full precision to calculate the fiat estimate.
2. Compare USD, AUD and EUR on a known token. Reuse its symbol on a different contract and test the same address on another network. Confirm that the label cannot set the estimate. Reject stale, malformed and conflicting prices. Do not attach a current value to an unavailable or last-known balance.
3. Check a hidden balance, a locked session, offline unlock, another tab, removal during a request and an expired quote. Price calls use market identifiers only. They can disclose your interest in multiple assets in one request. Check the separate permissions for public wallet queries.
4. Check DefiLlama contract or mint quotes for matching decimals, a confidence score of at least 0.8 and a timestamp no more than 15 minutes old or one minute in the future. The DEX Screener fallback selects a matching base token from pools with at least USD 100,000 liquidity and USD 10,000 daily volume. For XRP Ledger assets, check the bid and ask at five XRP of funded depth on the same validated ledger. Reject crossed prices or a spread above 5%. Quotes refresh about once a minute and expire after 90 seconds in memory.

### Bitcoin fees

Check the six-, three- and one-block estimates. Test ties at 1 and 1,000 sat/vB, partial ties, ordinary spreads and an invalid target. Usable rates increase from Slow to Standard to Fast. Check the estimate against Max and review, including cases where two settings consume the same small change. Review the final amount before approval. Use the isolated Bitcoin Core tests for payment simulations.

## Token file protection retained from 12.7.9a

The token file must use complete protection and must be excluded from backups on both its first write and its replacement.

The simulator can omit the protection attribute. If it does, the test logs the omission and continues checking backup exclusion, encrypted storage, reading the saved list and deletion. Any reported protection class must match. A missing or unreadable value on an iPhone fails the test.

For hardware verification, open `ios/Runner.xcworkspace` in Xcode. Select the Runner scheme and a dedicated, passcode-protected test iPhone. In the Test navigator, run `RunnerTests → ArchiveTests → testTokenListIsEncryptedIndependentlyAndSurvivesReopen`. Xcode installs a test build. The test uses temporary files and synthetic data. Record this result separately from the simulator run.

## Dashboard checks for 12.7.9

1. With several saved custom tokens, scroll down until the first few assets are near the top of the screen. Tap Ethereum and USDT. Confirm the list stays in place and the highlight follows your selection. Scroll up to verify the selected balance, fiat value and shortcuts.
2. Check that USDT appears on one line below XRP. VoiceOver and the Send and Receive screens still identify Ethereum. Verify that returning from a payment brings the payment outcome into view.
3. Use simulated payments for Bitcoin, the other five built-in assets and a saved token. After acknowledgement, watch the badge appear and fade. The ribbon stays still. Switching assets during the animation should dismiss the badge without replaying the dashboard entrance.

## Custom token payments and Activity in 12.7.8

Use mock services and public read-only examples first. Test with an empty, disposable wallet on iPhone. A local signing test or public network read cannot verify live delivery.

1. Tap every custom token. Confirm **Receive** encodes the wallet address for that network. Compare the entire identifier with **Send** and **Review payment**, including the case-sensitive XRP currency and issuer. Try repeated symbols across contracts and networks. Lock the app with a sheet or review open and verify the draft disappears.
2. For Ethereum and BNB Smart Chain verify zero native value, the selected mainnet and only the [ERC-20 transfer method](https://eips.ethereum.org/EIPS/eip-20). Exercise wrong decimals, contract recipients, insufficient fee balance, a false simulation, changed gas, an unrelated transfer event and a replayed nonce. Custom token sends cap gas at 300,000 units. The built-in USDT limits are unchanged. Merchant contracts, nonstandard token taxes and malicious contracts may behave differently from standard tokens.
3. For Solana compare [TransferChecked](https://solana.com/docs/tokens/basics/transfer-tokens) with the exact associated destination for the selected program and mint. Check the recipient account both present and absent. Compare estimated funding with the unsigned simulation, review the fee separately and test frozen or incompatible accounts. Up to six source token accounts can fund one payment. Transfers that require extra account hooks, confidential amounts or fee extensions are unsupported.
4. For XRP Ledger test [TrustSet](https://xrpl.org/docs/references/protocol/transactions/types/trustset) for new and raised limits, NoRipple, fee, reserve and separate device approval. No automatic limit changes. Test a frozen line, insufficient receiving limit, missing issuer authorization, tag 0 and tag 4294967295. Direct issued payments pin both the received and maximum sent amount to the same issuer and currency. Issuer transfer fees and nonstandard quality rates are unsupported.
5. Simulate a cancelled prompt, a changed plan, missing or inconsistent network evidence, a timeout after submission and a restart. An unresolved ID stays in encrypted storage alongside the public token details, recipient, tag, exact amount, fee and funding caps. Check multiple outstanding payments with shared nonce or sequence and Solana settlement in reverse order. Reopening the wallet must never trigger a broadcast.
6. Check **Activity → All**, directions, search, pagination, pull to refresh and the transaction sheet. Match Ethereum and BNB discoveries against receipt events, Solana owner balances against mint-specific changes and validated XRP payments against delivered amounts and sender trust-line changes. A receipt may contain several different tokens. Merge local and indexed entries by network, identifier and transaction ID. The graph still accounts for the native fee exactly once. The filter list stays limited to the six built-in assets.
7. Public history services can see the relevant wallet addresses, contract, mint, token account, issuer, currency and IP. Indexers can omit transactions, especially older transfers or closed auxiliary Solana accounts. Confirm a slow read on one network does not erase other rows or carry data between wallets.

## Dashboard token checks

1. Start with an empty 12.7.11 installation and check the six built-in addresses and selection after upgrading. Open **Add token**. Choose each network and check a public issuer identifier on a disposable wallet. Changing network must clear the draft. From the review screen check the full address, symbol, balance and decimal places before saving.
2. Verify the same Ethereum contract in different letter cases cannot be stored twice under new names. Check that an identically addressed BNB Smart Chain token has a different identity, and that Ethereum USDT keeps its existing payment row. A manually entered symbol is a local label. No lookup certifies the issuer or the market value.
3. Verify that a balance check cannot start an approval. Check that priced tokens enter the portfolio and that the asset filters stay limited to built-in assets. A watch request uses the corresponding existing per-network public provider while unlocked and online. The provider sees the address and queried token identifiers. Separate market queries use the token identifiers described above.
4. Refresh manually and after 30 seconds. Check multiple accounts for a Solana mint, a negative or absent XRPL trust line, provider errors and stale data. A failed check retains a labelled last known amount when one is available in this session. Check that a hidden balance stays hidden in every sheet. Offline unlock can show the saved list without fetching amounts.
5. Lock during a lookup, then reopen. The modal and in-memory readings must be gone and the encrypted list must reload for this wallet. On a signed device verify complete file protection, backup exclusion and removal on wallet deletion. Interrupt a save and check reconciliation without reapplying an edit to a different list. Confirm removing a token never modifies the blockchain.

Up to 32 rows are stored separately from the wallet archive. The protected list contains network, contract or mint or issuer, user label and currency code. There are no keys or balances in that list. Token queries are deduplicated, with at most three token lookups in progress. Provider rate limits and response-size limits apply.

| Reader | Accepted data and limits |
| --- | --- |
| ETH and BNB | Correct mainnet ID, deployed code, standard decimals and balanceOf results pinned to one block. Contracts without readable decimals are unsupported. |
| SOL | Finalized, initialized SPL or compatible Token-2022 mint. Sum unique token accounts for this owner and mint using integer base units. Scaled UI amounts, interest-adjusted balances and confidential balances are unsupported. |
| XRPL | Existing issuer on a validated ledger and a currency code. Inspect issuer-filtered trust lines at that ledger through at most 16 pages. A balance check never creates a trust line. Multi-Purpose Tokens are outside this release. |

## Activity verification

1. Use a dedicated test device and disposable fixtures. Select each asset and open a transaction. Check that the modal blocks taps behind it and that the same ID remains selected after a refresh or a status transition. Test the close button, tapping outside, swiping down on the heading, large text, VoiceOver, Reduce Motion and locking mid-request. Returning from lock must never restore the modal or its search text.
2. Compare the exact amount with the signed net wallet change and any fee. A fee limit on a local send can differ from the indexed cost. A failed transfer must never look successful. For Ethereum USDT, verify the token contract and separate ETH gas debit. Verify slot and finality on SOL and ledger and available destination tag on XRP, including a zero tag. Bitcoin receipts may include a verified block hash, pending fee rate and saved label. CoinSnug omits counterparties it cannot confidently identify.
3. Try local search, filters, older pages and pull to refresh. Check that changing filters does not change the total. Test the balance change against the first available period boundary and the selected observation. Transfers count toward this change. Gaps suppress the result and a zero starting point suppresses the percentage. A local receipt time can be the attempt time. A fiat estimate uses today's quote.
4. The external receipt channel accepts only a known asset and validated ID. It builds a fixed HTTPS explorer link locally. Check the destinations on a separate test device and that offline mode omits the link. No arbitrary URL is accepted. Explorer providers can see the public ID and IP. Public history can be incomplete, and the app does not fetch missing private counterparty details from an explorer.

### Solana regression checks for 12.7.7

Activity checks use the [Solana public mainnet endpoint](https://solana.com/docs/references/clusters) at `api.mainnet.solana.com` with `api.mainnet-beta.solana.com` for recovery. These routes can share capacity. Both use the same local cooldown and method budgets. Balance reads, signing and payments are unchanged.

1. Verify a delayed public lookup, a missing detail and an HTTP 429. Each page has 34 seconds including backoff, within the 40-second app bridge timeout. Solana requests allow 13 seconds of inactivity and 15 seconds total per call within that budget. Verify an incorrect genesis never receives a wallet address or signature. Both endpoints must match mainnet before any identifying query.
2. Open Activity, switch tabs during the initial check, then return to SOL. Verify one request per page and all previously checked rows. A failed empty initial page gets one paced retry. If needed, use the SOL retry control, even if a different network is still loading. There is no incomplete-history banner. A new unlock starts with fresh cursors. Reject late responses from the old unlock and label restored history until rechecked.
3. Check a verified empty wallet, a funded wallet and an account with multiple pages. Inspect the 1-lamport edge case and signed fee delta. A completed lookup with no wallet change or fee may be omitted. Duplicate signatures must not produce extra rows.


The reader retrieves up to eight [signatures](https://solana.com/docs/rpc/http/getsignaturesforaddress) per page and matches [transactions](https://solana.com/docs/rpc/http/gettransaction) to the requested signatures, slots and account keys. Batches are limited to four and the reader paces Activity requests. Missing or inconsistent responses get a bounded second attempt with expanded public keys. Individual unreadable results must never be converted to zero.

- Test unordered responses, throttling, a null first or middle result, versioned account lookups, mismatched identifiers and a provider that prunes history. Retry resumes before the first gap. A separate continuation permits older verified records to remain accessible while the gap is unresolved.
- Initial loading targets at least 20 SOL movements within three pages when data is available. It can continue beyond the selected chart window. A full page of non-monetary signatures should still offer continuation. Cross-check exact lamports and a fee payer who also receives SOL.
- Verify that refreshing preserves earlier finalized pages, that merging ranges deduplicates by signature, and that unresolved gaps suppress unsupported historical valuations. Live evidence and page continuations belong to the unlocked session. Checks cannot guarantee complete archival coverage from a public endpoint.

## Pending sends and Activity checks for 12.7.4

1. With simulated providers, submit two different payments for each asset. Verify a separate approval per payment, the original Bitcoin animation with **Payment sent** once per matching reply and the count changing from **Send pending** to **2 sends pending**. Confirm that the dashboard stays usable. Check the balance and fee after each payment. An interrupted or ambiguous write must never trigger the success animation.
2. Switch assets, hide balances, lock and reopen. Counts belong to the selected asset. A switch or a later confirmation must never replay the animation. The dashboard has no payment status buttons or submitted and confirmed cards. Verify status in Activity by transaction ID. Distinguish a failed lookup from a verified failure. Check that incoming history and indexed receipts merge with local transfers without duplicates.
3. With Bitcoin, verify distinct spendable inputs or verified change. The original payment recovery controls are under Activity. With ETH and USDT, verify shared ordering across both kinds of send and separate counts, including when one settles first. BNB has its own order. Check that stale data, an unknown transaction at the next nonce, a replaced ID or a gap prevents approval. XRP checks the validated sequence, open ledger and queue. Verify Solana accepts independent signatures and preserves outstanding debits after out-of-order settlement or failure.
4. Force two receipts to settle together. Reopen after each durable write, including a cancellation before dispatch. Each encrypted change compares the previous record before replacing it. An unrelated payment must survive. Duplicate IDs, duplicate transaction sequences and overspending must be rejected. The five newer assets each have space for 64 unresolved records. Provider and network limits can be lower.
5. Check a pending record created before 12.7.4. Its original ID and any saved balance cap must survive. It can be checked in Activity and cleared by a final receipt. Until then, approval on the affected network requires information the old record lacks. The form remains accessible. Do not install an older build over the new record format while payments are pending.

## Activity and valuation checks for 12.7.3

Activity is scoped to the authenticated wallet. It combines Bitcoin’s reconciled log, recent local native submissions and independent mainnet history pages. The default is all assets in both directions. Inspect each asset filter and both directions with controlled incoming, outgoing, failed, pending and final records. A local and a remote observation with the same asset and transaction ID should occupy one row. An older unresolved ID without a saved amount remains identifiable. Compare an Ethereum USDT transfer to its ETH fee entry. The combined list groups them. The total includes the gas charge once.

| Asset | Public history used for Activity and opt-in confirmation checks |
| --- | --- |
| BTC | Existing Blockstream and mempool.space comparison. The separate Bitcoin detail view retains receipts, labels, search, monthly flows and review of an eligible original transaction. |
| ETH and USDT | Routescan public Ethereum index for transactions, traces and transfers of the pinned token. PublicNode transaction and receipt checks with an Ethereum mainnet dRPC fallback and Routescan archive receipts. ETH gas is attributed to the payer. Internal ETH changes depend on trace coverage. |
| SOL | Solana mainnet signatures and versioned transactions. Compare pre/post lamports for this account. Compare the transaction slot with the finalized tip. The receipt labels finality separately. |
| BNB | Binplorer direct transaction discovery with its shared public access tier. BNB Chain RPC supplies transaction and receipt data. Internal-only transfers can be absent. A completed scan checks the balance and sender nonce. |
| XRP | Ripple validated account history. Changes come from the account’s XRP ledger balance, including charged fees and partial payments. |

These services can associate public account requests and transaction IDs with the IP address. They may rate limit, prune history or return inconsistent information. This build has no private API credentials or dedicated indexer. It reports net changes per asset and transaction, so multiple transfers within one transaction are aggregated. It does not enumerate arbitrary tokens or every internal contract operation. Network and transaction results in this view have no authority to approve spending.

1. Check that opening Activity starts only after online permission. Test unavailable and delayed pages, repeated cursors, cross-chain records, late replies after wallet closure and switching assets while paging. Refresh and load older pages. ETH and USDT share one cursor. History refreshes each minute while the list is open. A failed source must leave other rows available.
2. Change Fiat currency under Assets and networks. Check all six balances at the top, including the XRP account reserve and both USDT and ETH caps for pending token transfers. Rounding happens once after combining all current priced amounts. Check a missing balance, a missing rate for a nonzero holding, and a rate outage on a zero holding.
3. The chart reverses mined net changes from the observed balances, separate from the pending-adjusted current point. It uses [Coinbase public daily candles](https://docs.cdp.coinbase.com/api-reference/advanced-trade-api/rest-api/public/get-public-product-candles) in USD and [Kraken daily exchange rates](https://docs.kraken.com/api-reference/market-data/get-ohlc-data) for AUD or EUR. Price services receive IP and market identifiers. DefiLlama also receives the network and public token identifiers for historical token prices. Dates are UTC. Historical estimates are sensitive to provider availability, completeness and changes in chain state between reads. An incomplete page, a missing close or a failure to reconcile can limit a chart. Test 7, 30 and 90 days, the UTC day boundary, a missing day and a price recovery by pulling down. The line must break over missing values.
4. Verify hidden and offline states, large text, VoiceOver, the back button, copying an ID and the Bitcoin detail route. Locked and offline sessions never initiate a foreground history scan. Previously saved Bitcoin history can still appear offline. Only finalized display rows persist for additional assets. Prices and chart points remain in memory.

## Fee and pending balance checks for 12.7.2

- The existing Bitcoin controls use targets of six, three and one block. The Send screen shows the selected rate after separating any ties while it lacks enough information for exact coin selection. The wallet never spends a cached balance. Accepted payments use the existing Bitcoin journal, which deducts amount and fee once and handles change and competing transactions. Ambiguous Bitcoin submissions retain the existing input reservations until resolved.
- For ETH, BNB and USDT, the selected multiplier applies to gas price, with unchanged gas limits and absolute caps. For XRP it applies to the highest of the base, minimum and open ledger fees in drops. The XRP reserve is calculated from the current validated ledger and owner count. Standard uses the quoted price. Boosted and Priority use integer ceilings of 5/4 and 6/4 respectively.
- Solana Standard keeps the original message. Boosted and Priority add a fixed compute limit of 5,000 units and unit prices of 250,000 and 500,000 micro-lamports, adding 1,250 and 2,500 lamports respectively. The wallet checks the fee for the serialized message. Before a destination is known it prices an unsigned example. Review uses the actual destination and amount. The full-balance option drains a standard system account after the fee. A partial send must still leave a rent-exempt account.
- While Send is open, the app refreshes network quotes approximately every 30 seconds. A USDT or SOL quote can share the recipient and amount with the provider before review. An older reply must never replace a newer selection. Quotes stop when leaving Send or locking. Test edits after Max, a new destination, QR return, slow network replies, fee changes, small screens, offline mode and hidden balances.
- Review obtains new data. Max is recalculated before review. Approval rechecks the plan before any broadcast. An increase in the required fee or a change in source funds can require another review. Preview estimates never sign or submit a payment.
- For the five newer assets the app adds the ID, projected remaining amount, sequence where applicable, payment amount, fee and attempt time to the encrypted queue before dispatch. USDT stores a separate ETH remainder. Pending amounts are bounded by the smaller of the latest fresh balance and the saved remainder, avoiding a second deduction if a network already includes the transfer. Incoming credits above that bound can appear after finality. A failed read can keep a recent estimate until its 90-second expiry. Offline or stale data never provides a new spending amount.
- A pre-dispatch cancellation releases the new reservation. An uncertain dispatch keeps it, including across restart. A validated success or failure releases it and refreshes the affected assets. Historical ID-only records lack the information for a projected debit. Never downgrade an installed wallet with unresolved transfers.
- Test **Check status** during a background refresh, repeat taps, a missing receipt, a provider timeout, a still-pending receipt and a final receipt. The manual check waits for an in-flight lookup and requests a new result if needed. It must not submit a payment. The result and check time appear in the open transaction sheet.
- See the [Solana fee reference](https://solana.com/docs/core/fees), [XRP Ledger reserves](https://xrpl.org/docs/concepts/accounts/reserves), [XRP transaction costs](https://xrpl.org/docs/concepts/transactions/transaction-cost) and [Ethereum gas reference](https://ethereum.org/en/developers/docs/gas/). The automated checks in `native_flow_test.dart`, `native_rpc_test.dart`, `native_session_test.dart` and `native_sign_test.dart` use fixtures.

## Network and recovery checks

| Asset | Derivation | Mainnet checks and transfer scope |
| --- | --- | --- |
| BTC | `m/84'/0'/0'/0/0` | Existing Bitcoin mainnet flow, including coin selection and Activity |
| ETH | `m/44'/60'/0'/0/0` | Ethereum chain 1, 18 decimals, standard 21,000 gas transfers |
| SOL | `m/44'/501'/0'/0'` | Solana mainnet-beta genesis, SLIP-0010 Ed25519, 9 decimals, System Program transfers |
| BNB | `m/44'/60'/0'/0/0` | BNB Smart Chain 56, 18 decimals, standard 21,000 gas transfers |
| XRP | `m/44'/144'/0'/0/0` | XRP Ledger network 0, secp256k1, 6 decimals, classic addresses and optional integer tags |
| USDT | `m/44'/60'/0'/0/0` | Ethereum chain 1 only, ERC-20, 6 decimals, ETH for gas |

**The built-in USDT asset is pinned to Ethereum.** See the [Tether supported protocols](https://tether.to/en/supported-protocols/) listing. Contract `0xdAC17F958D2ee523a2206206994597C13D831ec7` identifies the token. Never use the contract as a deposit address. There is no automatic token discovery, alternative USDT payment network, arbitrary contract signing or allowance approval. ETH, USDT and BNB share a key and address. A plain address cannot identify which of those two networks the recipient expects. Verify that the recipient supports the selected mainnet before any future live transfer. SOL destinations must be standard wallet addresses. XRP exchange deposits may require a tag even if an account does not enforce it on-chain.

### Ethereum USDT checks

- Select USDT below XRP and confirm its balance is independent of ETH. The QR and clipboard must contain the ETH account address. Use Ethereum mainnet exclusively. A plain QR cannot enforce a sender’s network choice.
- Test 0.000001 USDT, reject seven decimal places, reject a non-Ethereum address and refuse self-payment or a transfer to the token contract. Only personal wallet recipients without deployed code are accepted in this version.
- Compare the reviewed USDT amount and maximum ETH fee with an independent offline decode. Each transfer pays zero wei to the pinned token contract, calls only `transfer(address,uint256)` and signs with chain ID 1. The gas limit includes a 20% margin capped at 150,000 gas. Estimates requiring more are rejected. The gas price may not exceed 300 gwei.
- Simulate insufficient ETH, insufficient tokens, an incorrect chain ID, a changed nonce or fee, a reverted call and an explicit false return. The original Tether contract can return empty data on success. An accepted broadcast is still pending.
- After restart, verify that ETH and USDT reserve ETH fees and share the next available nonce. Check that BNB remains independent. To report USDT success, the app checks the finalized block, transaction, sender, contract and a matching Transfer log for the recipient and amount. Conflicting or missing evidence retains the hold.

### Live reads without any payment

After dependency setup, `dart tool/check_networks.dart` checks network identity and balance reads using fixed public test addresses. It never signs, sends, or opens a wallet. Never fund those publicly known addresses. The automated app tests mock all submissions. Public endpoints may throttle requests, return stale data or be unavailable.

| Asset | Endpoint | Checks before a transfer |
| --- | --- | --- |
| ETH | `ethereum-rpc.publicnode.com` | Chain ID, pending and latest nonce, recipient code, gas price, balance and gas estimate |
| SOL | `api.mainnet-beta.solana.com` | Genesis, current blockhash and height, exact message fee, account owners and rent |
| BNB | `bsc-dataseed.bnbchain.org` | Chain ID, pending and latest nonce, recipient code, gas price, balance and gas estimate |
| XRP | `s1.ripple.com:51234` | Validated ledger, network ID, fee, sequence, flags, destination tag, account activation and current reserve |
| USDT | `ethereum-rpc.publicnode.com` | Ethereum identity, decimals, token and ETH balances, nonce, recipient code, transfer simulation, gas price and gas estimate |

SOL history uses the two Solana mainnet addresses described above. The other balance and payment endpoints are unchanged. These services access mainnet. Use synthetic or isolated fixtures for payment tests. Confirm provider terms, limits, independent transaction verification and production infrastructure before distribution. RPC operators can see public account requests and IPs, transaction IDs, payment parameters used for estimates, and signed submissions. No server receives recovery words or private keys. Hiding balances pauses price requests and conceals figures on the dashboard. It does not stop account synchronisation. Lock or unlock offline to stop these foreground requests.

### New iPhone checks

1. Upgrade a dedicated, empty 12.7.11 wallet. Compare the receiving addresses for all six assets after multiple unlocks and after restoring the same disposable phrase. Compare each QR and clipboard value with the visible text. Test the network names with VoiceOver, large text and Reduce Motion.
2. Select each row. Check that the requested balance, decimal precision and fiat value change together. Hide all balances. Toggle USD, AUD and EUR. Disable a single provider and verify its balance becomes unavailable while others update. Wallet balances are checked about every 30 seconds while connected. Check cached Bitcoin balances and the saved Activity rows separately. Pending transaction IDs and limits on available balances must survive a lock.
3. Confirm each plain QR address scans on its network. Verify malformed data, payment URIs, invalid checksums, wrong-network addresses, mismatched issuers, self-payments, excessive decimals, inadequate funds, unsupported destination types and XRP tag overflow are rejected where applicable. Confirm tag 0 is distinct from no tag. ETH and BNB require manual network confirmation on review.
4. Use the offline suites to test signer vectors, the store and authentication gates, lost replies and finality. On a dedicated phone cancel authentication and background during a review. A review expires after 45 seconds. Test storage failure, changed fee and sequence, and interrupted responses. The sender must match the locally derived address. One successful device approval permits one submission attempt.
5. Check the encrypted archive on restart. A pending ID protects the wallet against deletion. Verify that the same transaction appears on the correct network in Activity and that status checks never rebroadcast.

**Unresolved transaction limitation.** If a provider loses a response, a transfer expires without a final receipt or the app stops between saving and dispatching, the affected funds can stay reserved indefinitely. If the next sequence cannot be verified, further approvals on that network can also be delayed. There is no automatic timeout or force-clear. Keep the app installed, avoid paying twice and check the ID with an independent provider.

**Verification scope.** The Dart signing fixtures compare transaction bytes against independent implementations. The Linux tests can exercise Flutter and portable Swift state and archive logic. Xcode, the real iOS app lifecycle, Keychain, Face ID, device networking and signing still require the Mac and a dedicated iPhone. No live transfer is part of the automated checks.

## Artwork checks

1. Compare the Home Screen icon with the blue C and gold coin in the launch screen, privacy cover and in-app branding. The shape, depth of the blue inlay and position of the coin should match. Check the edges on light and dark backgrounds.
2. Launch from a cold start, unlock, open Settings and switch apps. Check the artwork at each transition for clipping, stretching or a flash of the older mark. The privacy cover must hide all wallet information.
3. Check a compact and a larger iPhone. Verify the wordmark stays legible at both sizes and that the icon appears sharp at native scale. Repeat with Reduce Motion enabled.

## Upgrade and payment regression checks

1. Update a disposable 12.8.9 installation with alerts previously enabled and launch the app. Verify that the retired alert directory, pending requests, delivered notifications and background task are cleared. Repeat launch and confirm the wallet, token list and transaction records remain intact.
2. On a fresh device, open Settings and confirm there is no notification control or permission prompt. No worker should register. Verify that opening Activity online binds public addresses for the active session, and that locking cancels outstanding requests. Check that backgrounding still locks the app.
3. Use `test/payment_recovery12227_test.dart`, `test/dispatch_test.dart` and `test/outcomes11821_test.dart` with synthetic data. Check that interrupted approval, expiry, failed checks and failure before writing any transaction bytes give a reason. A retry must preserve the original reservation. Simulate a lost acknowledgement followed by no match, an unconfirmed match, a confirmation and an unrelated transaction. A missing reply never justifies a new send.
4. Lock during approval and again after dispatch. Check that the lock screen contains no payment details and the next authenticated visit explains the interruption. The in-memory flag stores a stage only. On process restart, the existing encrypted preparation and dispatch markers determine what can be recovered. The Bitcoin journal and signing rules are unchanged. A pre-record cancellation cannot be recovered after process termination.
5. With balances hidden, verify that a pending result contains no transaction ID, amount or recipient. Check small screens, large text and VoiceOver. Dismissing a warning must leave the underlying reservation intact.

## Dashboard currency checks

The selected balance is primary. Only Bitcoin can switch between BTC and sats. The second amount is an estimate for display only. Changing the currency must never change a payment, fee, spendable balance or transaction record.

1. Upgrade a disposable 12.7.11 test installation with non-default display preferences. Confirm that the original Bitcoin unit, hidden balance choice, haptics, Reduce Motion and auto-lock interval survive the update. A wallet with no currency preference should use USD.
2. Under **Settings → Assets and networks → Fiat currency**, select each of USD, AUD and EUR. Return to the dashboard, lock, unlock and restart. Verify the selected currency survives a restart. Change the Bitcoin unit and verify the currency preference stays the same. Test a failed preference write and a malformed stored value.
3. Use the simulated rates in `test/fiat_test.dart` and the interface cases in `test/fiat_settings_test.dart`. Compare estimates for zero, fractional and large balances, then switch from BTC to sats. Confirm that the same quantity of Bitcoin produces the same estimate. Test compact screens, larger text and VoiceOver. Hide the balance and check that the estimate is absent from the screen and accessibility tree.
4. Inspect redacted network records. Each BTC exchange-rate refresh should make one unauthenticated request to `https://api.coinbase.com/v2/exchange-rates?currency=BTC` for all three rates. Confirm there is no wallet identifier, address, balance, transaction, recovery data or selected currency in the request. Verify that the request follows authentication, local checks and permission to connect from the Apple version check.
5. Keep the dashboard visible with the balance shown and check the 60-second refresh interval. Hide the balance, open Settings, lock or background the app during a delayed reply. Check that no new price request starts while neither the dashboard nor Activity is eligible. Repeat with offline unlock and a failed or blocking Apple check. A delayed reply must never reveal an amount in a hidden or locked session.
6. Simulate a timeout, malformed response and stale price. During a failed refresh the previous quote may remain for up to 90 seconds after receipt, less any HTTP cache age. Check that an unavailable price or stale wallet snapshot shows no numeric estimate. Confirm that a rate failure leaves the Bitcoin balance, transaction list and connection status unchanged. Restore a valid response and verify that the estimate returns.
7. Pull down on the dashboard to refresh. A manual price refresh can run before the next automatic check. Repeated pulls within ten seconds of a request should not start another price request. Verify that switching currencies recalculates the estimate locally from the same rates.

## Gold Trace checks

1. Tap **Send** on the dashboard. Check that the gold line moves from the button towards the amount and clears within 650 ms. Enter a test amount, then change the fee option. Neither action should replay the animation.
2. Return to the dashboard and tap **Receive**. Check that the line follows the outside of the QR card for 650 ms. Verify that the QR code remains readable and the displayed address matches the one copied.
3. With disposable test fixtures, go back from payment review to Send, leave the QR scanner and reopen a pending payment for review. Gold Trace should appear only when opening Send or Receive from the standard dashboard buttons.
4. Tap Back or swipe back during each animation. The dashboard should use the original fade. Lock or background the app during each animation and check that no payment details remain visible.
5. Test each shortcut with large text and a hidden balance. Enable Reduce Motion in iOS and in CoinSnug separately. Either setting should skip the animation.

## Dashboard transition checks

1. Unlock a disposable wallet online and offline. Complete setup and restoration separately using test data. Expect Gold Trail after unlock and Ripple after creation or restoration. Each entrance should play once over 850 ms.
2. Open Send and tap Back. Repeat with a back swipe, then check both ways of leaving Receive. Each completed return should use the original fade without replaying the dashboard entrance. Cancel a swipe halfway through and confirm the current screen stays open.
3. Use the simulated payment fixtures to check an acknowledged payment. Only **Payment sent** should animate. The ribbon, header, controls and navigation should stay in place from the first frame. Return from Activity and Settings separately, then refresh the balance. None of these three actions should replay the dashboard entrance.
4. Cancel authentication. The dashboard should stay hidden. Interrupt the animation by backgrounding the app and verify that the privacy cover replaces the dashboard. Reopen, unlock and check that the animation starts once.
5. Check compact and large phones, enlarged text and a hidden balance. Enable device and in-app Reduce Motion separately. In both cases, confirm the dashboard appears without animation.

## Entry and lock screen checks

Run the tests in [the build instructions](../BUILDING.md), then use a dedicated review iPhone. Compare both normal and enlarged text. Check device Reduce Motion and the app setting separately. Repeat after interrupting each motion.

1. Start with no stored wallet. Confirm Infinity settles on **Set up your wallet**. Check that Create wallet and Restore wallet enter the correct setup instructions. Return from each setup screen without completing setup.
2. With a stored test wallet, start the app. Check that the launch logo fades as the blue ribbon sweeps across the two cards. Silk Wave should reach **Wallet locked** in 1.70 seconds. Tap both the Pearl key and the centred **Unlock wallet** label in separate attempts.
3. Leave the dashboard and return from the app switcher. Confirm the same full Silk Wave entrance and that no balance or wallet activity appears. Repeat after interrupting the animation. With no wallet, check for the full Infinity sequence instead.
4. Lock from the dashboard and from Settings. Confirm that Tuck lasts 0.90 seconds, the previous page disappears immediately and **Wallet locked** remains in place. Repeat with the idle timeout. Background the phone midway through Tuck and confirm that resuming plays Silk Wave once. Cancel authentication and check that retry is available without another launch animation. Check **Wallet options** at default and enlarged text sizes on a compact phone.
5. Confirm that Wallet options keeps deletion behind its existing checks. Verify that the shield opens Privacy and support, the version is visible there, and Unlock offline works from either entry point. Check the Wallet options page closes when the device backgrounds.
6. Simulate a delayed or failed storage check. The app must not present a wallet-creation choice until it has verified that no wallet exists. The motion starts only when the check and initial artwork handoff are ready.

The Flutter entry screens use separate decorative layers and real text and buttons. They do not play video or capture a wallet screen. The launch storyboard and bundle identifier are unchanged. The Runner target includes ActivityHistory.swift for foreground reads. Info.plist has no background task or fetch declaration.

## Wallet behaviour

Once authentication and local wallet checks succeed, normal unlock, creation and restoration automatically start an App Store version check. Apple receives the public app identifier and IP address. If the version check permits a connection, Blockstream and mempool.space receive the public Bitcoin address and IP address to refresh the balance and history. No additional prompt appears. The app does not sign or broadcast a payment on unlock. Every send still requires review and device approval.

The visible dashboard automatically refreshes BTC exchange rates from Coinbase every 60 seconds while online with the balance shown. Coinbase can see the connection IP address and the request for BTC rates. The BTC exchange-rate request omits wallet data and the selected currency. CoinSnug calculates the estimate locally from the displayed balance, including pending sends. It hides stale estimates and does not show a price offline.

For an offline session, choose the shield on the lock screen and tap **Unlock offline**. This skips the automatic requests and keeps sending disabled for this unlock. Locking clears the session. A normal unlock checks again. The receiving address, written-backup check, settings and saved Bitcoin history remain available locally. A failed version check keeps the wallet offline with **Check again** available. The online session is capped at 15 minutes even during continuous interaction. Opening a website or email is a separate user action.

The same Bitcoin receiving and change address is retained for compatibility. Anyone who knows it can associate payments. Automatic checks reveal address activity to the providers on each connected unlock. Any future rotation must include durable receive/change indexes, discovery, recovery from words and tests for deposits to every earlier address.

On restart, after a failed refresh or when the 90-second freshness window expires, a verified historical payment retains **Confirmed** alongside the time of the last successful local check. A saved snapshot cannot supply current depth or authorise a new payment. A missing or contradictory record stays unresolved. A new observation can change the status, including after a reorganisation. A block number identifies the observed snapshot. Provider agreement cannot replace independent chain validation. A payment amount is the net change to this wallet. A matching approved pending transaction may also show the intended amount and recipient. A receipt alone does not prove an invoice was satisfied.

## Bitcoin send and refresh checks

Use the simulated provider cases in `test/flow_test.dart` for these checks. A matching broadcast reply should produce one pending row and one debit including the fee, even with a slow local journal write. Wait for the automatic read. During initial indexing, a missing ID can trigger further reads after 5, 10, 20 and then 30 seconds. Provider rate limits take priority. The shorter interval applies to recent acknowledgements for up to two minutes from acknowledgement, using the saved first attempt time after reopening. Normal Bitcoin balance and history refreshes run every 30 seconds on eligible screens while unlocked. The separate price refresh runs every 60 seconds on the eligible dashboard or Activity tab.

Simulate a failed read, then restore matching pending and confirmed observations. Check that the time of the last successful snapshot stays fixed during the failure, the reserved inputs stay unavailable and the app makes only one broadcast. An ambiguous dispatch keeps its reservation without claiming success. Reopen offline, check Activity and open the saved receipt. The saved record must have no current depth or retry button.

## Unresolved Bitcoin sends

1. Keep the app installed. Check the transaction ID and the time of the first attempt. Older entries can lack a time. A missing result is inconclusive.
2. Refresh after connecting. If needed, check the exact ID against an independent trusted node and with the recipient. Never give support words, keys or a wallet export.
3. If the wallet offers an exact retry, compare the original recipient, amount, fee and transaction ID before approving. Never create a separate payment to clear a hold.
4. A confirmed matching payment or a confirmed competing spend in complete observed history can resolve the hold. Partial history, absence at providers and a local timer cannot. Some cases can remain reserved indefinitely. Escalate unresolved cases for review without deleting wallet state. A later reorganisation after a hold clears remains an open device and node test.

The encrypted journal retains its earlier representation alongside optional timestamps. If older code rewrites the journal, the age can become unavailable. Switching project source does not migrate, restore or downgrade an installed wallet.

## Update policy

CoinSnug checks the public App Store listing for `com.coinsnug.wallet.bitcoin`. A newer listed marketing version is required for online actions. The highest observed version and its App Store ID survive normal restarts. A failed, invalid or regressing check keeps the wallet offline. Recovery stays local.

The local review tests cover a native one-use grant for a successful zero-result lookup before any valid listing has been seen. This exception cannot waive the Apple check, accept a timeout or override a required update. See the [public build instructions](../BUILDING.md) for both test configurations.

## Required verification

Work with disposable fixtures on isolated devices. Never load a funded wallet or send a mainnet transaction. Save redacted results with the source commit, build number, toolchain, device model, OS, time and reviewer.

| Area | Evidence required before release |
| --- | --- |
| Build and dependencies | Verify source hashes, Flutter revision, enforced lockfile and native inputs. Review dependency advisories and licensing. Record build log, archive digest, entitlements, signing team, bundle ID and distribution build identity. Compare the installed release with those records. |
| Flutter and native | Run analysis and every test with no skips. Execute RunnerTests in Xcode, then build the unsigned device target. Record simulator and physical results separately. |
| Recovery and isolation | On a disposable iPhone, generate and restore a test wallet. Confirm the same Native SegWit address after restart and a signed upgrade. Test wrong words, backup exclusion, device lock, failed authentication, app switching, screen capture, interrupted approvals and access after passcode change. Test passcode removal only on a dedicated expendable test phone. |
| Connectivity | Verify zero automatic requests before authentication, after cancellation or during offline unlock. Check Apple receives no wallet data. Test automatic refresh on successful unlock, setup and restore. Test unavailable, invalid, unlisted, current, older and newer releases, lock during lookup, timeout, retry and relaunch. Test both build configurations and switch to Receive and Settings during slow checks. Verify disclosures match observed data. |
| Fiat display | Record preference migration, estimator accuracy with controlled rates, hidden and offline behaviour, currency selection, redacted Coinbase requests and recovery from price failures. |
| Balances and receipts | Exercise confirmed, failed refresh, offline restart, missing transaction and reappearance. Check cached time, height, historical confirmation, missing status, accessibility, fee, debit, underpayment and unrelated outputs. Never display a claimed recipient without verified evidence. |
| Pending spends | Exercise loss of reply, rejected submission, eviction, restart, exact retry, multiple sends, partial history, confirmed conflict, reorganisation and an interrupted upgrade. Check that no second payment is automatically sent. |
| Transactions | Use the isolated Core command below. Require the exact approved output scripts, amounts, change, fee, total, inputs and transaction ID to match the decoded, accepted transaction. Record all six destination families, single and multiple inputs, sweep, conflicts and chained change. |
| Independent review | Map the final artifact to OWASP MASVS storage, cryptography, authentication, network, platform, code, resilience and privacy controls. Record results and gaps per control. Retest the changes independently and identify the exact reviewed version and limitations in any public report. |

From the iPhone project directory, the first command checks synthetic comparator fixtures only. The second needs a verified Bitcoin Core 29 bin directory, Flutter and the locked packages. It runs the application review flow with a mock transport and disposable local regtest nodes.

```sh
python3 -IB tools/verify_ios_payments.py
python3 -IB tools/verify_ios_payments.py --core /path/to/bitcoin-29.0/bin
```

Do not approve release on the strength of source checks alone.
