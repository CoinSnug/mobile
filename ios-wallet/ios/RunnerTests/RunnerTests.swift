import Foundation
import XCTest
@testable import Runner

#if DEBUG && os(iOS)
import UIKit
import SafariServices

// Synthetic wire-format fixtures only. These are not signed checkout sessions.
final class SandboxCheckoutURLTests: XCTestCase {
    private let origin = "https://buy-sandbox.moonpay.com/"
    private let address = "0x" + String(repeating: "0", count: 35) + "10000"
    private let mac = Data(repeating: 251, count: 32).base64EncodedString()
        .addingPercentEncoding(withAllowedCharacters: .alphanumerics)!

    private func sample(_ currency: String = "aud", _ amount: String = "100",
                        asset: String = "eth", destination: String? = nil) -> String {
        origin + "?apiKey=pk_test_fixture-1&currencyCode=\(asset)&baseCurrencyCode=\(currency)" +
            "&baseCurrencyAmount=\(amount)&walletAddress=\(destination ?? address)" +
            "&lockAmount=true&showWalletAddressForm=true&allowedIpAddress=" + mac + "&signature=" + mac
    }

    func testAssetDestinationsAndSignedCaseStayBoundToTheOriginalOrder() throws {
        let examples = [
            ("btc", "tb1qw508d6qejxtdg4y5r3zarvary0c5xw7kxpjzsx"),
            ("eth", "0x5AEDA56215b167893e80B4fE645BA6d5Bab767DE"),
            ("sol", "44ZsKstjBY52Zz1iB9Q9HqVPbpK4d6BqAJgqshz1bXPs"),
            ("xrp", "rHb9CJAWyB4rj91VRWn96DkukG4bwdtyTh")
        ]
        for (asset, recipient) in examples {
            let raw = sample("usd", "10000", asset: asset, destination: recipient)
            let visit = try XCTUnwrap(SandboxCheckoutURL.Visit(raw))
            XCTAssertEqual(visit.entry.absoluteString,
                           raw.replacingOccurrences(of: origin, with: "https://buy.moonpay.com/"))
            let changedCase = raw.replacingOccurrences(of: recipient, with: recipient.uppercased())
            XCTAssertNil(SandboxCheckoutURL.Visit(changedCase))
            for (other, different) in examples where other != asset {
                XCTAssertNil(SandboxCheckoutURL.Visit(sample(asset: other, destination: recipient)))
                let changed = sample("usd", "10000", asset: other, destination: different)
                XCTAssertNotEqual(visit.entry, try XCTUnwrap(SandboxCheckoutURL.Visit(changed)).entry)
            }
        }
        let mixed = examples[1].1
        let order = try XCTUnwrap(SandboxCheckoutURL.Visit(sample(destination: mixed)))
        let lower = sample(destination: mixed.lowercased())
        XCTAssertNotNil(SandboxCheckoutURL.Visit(lower))
        XCTAssertNotEqual(order.entry, SandboxCheckoutURL.Visit(lower)?.entry)
    }

    func testUnsupportedAndMalformedCheckoutDestinationsAreRefused() {
        let invalid = [
            ("btc", "bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4"),
            ("btc", "tb1qw508d6qejxtdg4y5r3zarvary0c5xw7kxpjzsq"),
            ("btc", "tb1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4"),
            ("btc", "tb1qrp33g0q5c5txsp9arysrx4k6zdkfs4nce4xj0gdcccefvpysxf3q0sl5k7"),
            ("eth", "0x" + String(repeating: "0", count: 36) + "FFFF"),
            ("sol", String(repeating: "1", count: 32)),
            ("sol", String(repeating: "z", count: 44)),
            ("sol", "144ZsKstjBY52Zz1iB9Q9HqVPbpK4d6BqAJgqshz1bXPs"),
            ("sol", "44ZsKstjBY52Zz1iB9Q9HqVPbpK4d6BqAJgqshz1bXP0"),
            ("xrp", "rHb9CJAWyB4rj91VRWn96DkukG4bwdtyTx"),
            ("xrp", "rrrrrrrrrrrrrrrrrrrrrhoLvTp"),
            ("xrp", "rrrrrrrrrrrrrrrrrrrrBZbvji"),
            ("xrp", "rrrrrrrrrrrrrrrrrNAMEtxvNvQ"),
            ("xrp", "rrrrrrrrrrrrrrrrrrrn5RM1rHd"),
            ("bnb", address), ("usdt", address), ("ETH", address), ("eth_sepolia", address)
        ]
        for (asset, destination) in invalid {
            XCTAssertNil(SandboxCheckoutURL.Visit(sample(asset: asset, destination: destination)))
        }
    }

    func testCanonicalSandboxCheckoutPreservesSignedBytes() {
        for currency in ["usd", "aud", "eur"] {
            for amount in ["30", "100", "1000", "1001", "9999", "10000"] {
                let raw = sample(currency, amount)
                XCTAssertEqual(SandboxCheckoutURL.parse(raw)?.absoluteString, raw)
                let expected = raw.replacingOccurrences(of: origin, with: "https://buy.moonpay.com/")
                XCTAssertEqual(SandboxCheckoutURL.Visit(raw)?.entry.absoluteString, expected)
            }
            XCTAssertNil(SandboxCheckoutURL.Visit(sample(currency, "10001")))
        }
    }

    func testTestKeyEntryPreservesOriginalWorkerQuery() throws {
        let raw = sample()
        let visit = try XCTUnwrap(SandboxCheckoutURL.Visit(raw))
        let expected = raw.replacingOccurrences(of: origin, with: "https://buy.moonpay.com/")
        XCTAssertEqual(visit.entry.absoluteString, expected)
        let original = try XCTUnwrap(URLComponents(string: raw)?.percentEncodedQuery)
        let launched = try XCTUnwrap(URLComponents(url: visit.entry, resolvingAgainstBaseURL: false))
        XCTAssertEqual(launched.percentEncodedQuery, original)
        XCTAssertNil(launched.fragment)
        XCTAssertNil(SandboxCheckoutURL.Visit(expected))
        XCTAssertNil(SandboxCheckoutURL.Visit(raw.replacingOccurrences(of: "pk_test_", with: "pk_live_")))
    }

    func testOnlyWorkerOrdersCanStartSafari() throws {
        let raw = sample()
        let visit = try XCTUnwrap(SandboxCheckoutURL.Visit(raw))
        let shared = visit.entry.absoluteString
        XCTAssertNil(SandboxCheckoutURL.Visit(nil))
        for value in [
            "https://buy.moonpay.com/", "https://buy.moonpay.com/?apiKey=pk_test_other",
            "https://user@buy-sandbox.moonpay.com/test", "http://buy-sandbox.moonpay.com/",
            "https://buy-sandbox.moonpay.com:443/", "https://buy-sandbox.moonpay.com.evil.example/",
            "https://other.moonpay.com/", "https://buy-sandbox.moonpay.com@evil.example/",
            "data:text/plain,hello", "file:///test", "javascript:void(0)",
            origin + "?%61piKey=pk_live_other", origin + "?walletAddress=" + address,
            shared + "#?apiKey=pk_test_other", raw + "#walletAddress%3D" + address,
            origin + "step?value=pk%5Flive_other", raw + "&apiKey=pk_live_test", raw + "&redirectURL=test", raw + "&signature=" + mac,
            shared.replacingOccurrences(of: "pk_test_", with: "pk_live_"),
            shared.replacingOccurrences(of: "Amount=100", with: "Amount=101"),
            shared.replacingOccurrences(of: "buy.moonpay.com", with: "buy.moonpay.com.evil.example"),
            shared.replacingOccurrences(of: "https://", with: "https://user@"),
            shared.replacingOccurrences(of: "https://", with: "http://"),
            raw.replacingOccurrences(of: origin, with: "https://accounts.google.com/"),
            raw.replacingOccurrences(of: origin, with: "https://appleid.apple.com/"),
            "https://accounts.google.com/o/oauth2/v2/auth?client_id=fixture",
            "https://appleid.apple.com/auth/authorize?client_id=fixture",
            "coinsnug://callback?code=fixture", origin + "oauth/callback?code=fixture",
            raw + "&redirectURL=https%3A%2F%2Fappleid.apple.com", raw + "#code=fixture"
        ] {
            XCTAssertNil(SandboxCheckoutURL.Visit(value))
        }
    }

    func testUntrustedURLsAndUnexpectedParametersAreRefused() {
        let good = sample()
        XCTAssertNil(SandboxCheckoutURL.parse(nil))
        XCTAssertNil(SandboxCheckoutURL.parse([good]))
        for suffix in ["#", "#ignore", "&", "&apiKey=pk_test_other", "&signature=" + mac,
                       "&redirectURL=https%3A%2F%2Fexample.com", "\n"] {
            XCTAssertNil(SandboxCheckoutURL.parse(good + suffix))
        }
        for prefix in ["https://buy.moonpay.com/", "http://buy-sandbox.moonpay.com/",
                       "https://buy-sandbox.moonpay.com:443/", "https://user@buy-sandbox.moonpay.com/",
                       "https://buy-sandbox.moonpay.com.example.com/", "https://buy-sandbox.moonpay.com@x.org/",
                       "file://buy-sandbox.moonpay.com/"] {
            XCTAssertNil(SandboxCheckoutURL.parse(good.replacingOccurrences(of: origin, with: prefix)))
        }
        for (field, invalid) in [
            (origin, origin + "purchase/"), (origin, origin + "../"),
            ("apiKey", "%61piKey"), ("pk_test_", "pk_live_"), ("pk_test_fixture-1", "pk_test_"),
            ("currencyCode=eth", "currencyCode=btc"), ("walletAddress", "currencyCode"),
            (address, "0x" + String(repeating: "0", count: 36) + "ffff"),
            (address, "0x" + String(repeating: "G", count: 40)), (address, "0x1234"),
            ("lockAmount=true", "lockAmount=false"), ("showWalletAddressForm=true", ""),
            ("allowedIpAddress=" + mac, "allowedIpAddress=127.0.0.1"), ("&signature=" + mac, ""),
            (mac, "YWJj"), ("%3D", "="), ("%3D", "%253D"), ("%2B", "+")
        ] {
            let bad = good.replacingOccurrences(of: field, with: invalid)
            XCTAssertNotEqual(bad, good)
            XCTAssertNil(SandboxCheckoutURL.parse(bad))
        }
        XCTAssertNil(SandboxCheckoutURL.parse(sample("gbp")))
        for amount in ["29", "10001", "100000", "010000", "10,000", "030", "+30", "-30", "30.0", "3e1", "30%20"] {
            XCTAssertNil(SandboxCheckoutURL.parse(sample("usd", amount)))
        }
    }
}
#endif

#if DEBUG && os(iOS)
extension SandboxCheckoutURLTests {
    // Simulate Safari's delegate callbacks without presenting a browser,
    // contacting a provider, or requiring any test accounts.
    @MainActor
    func testSafariOwnsSignInAndClosingNeverReportsPayment() async throws {
        let visit = try XCTUnwrap(SandboxCheckoutURL.Visit(sample("eur", "10000")))
        var results = [SandboxBrowser.Outcome]()
        let page = SandboxBrowser(visit: visit) { results.append($0) }
        let controller = page.controller
        XCTAssertTrue(controller.delegate === page)
        XCTAssertTrue(controller.isModalInPresentation)
        XCTAssertEqual(controller.dismissButtonStyle, .close)
        XCTAssertEqual(controller.modalPresentationStyle, .overFullScreen)
        XCTAssertFalse(controller.configuration.barCollapsingEnabled)
        XCTAssertFalse(controller.configuration.entersReaderIfAvailable)
        page.safariViewController(controller, didCompleteInitialLoad: true)
        XCTAssertTrue(results.isEmpty)
        page.safariViewControllerDidFinish(controller)
        page.interrupt()
        page.safariViewControllerDidFinish(controller)
        XCTAssertEqual(results, [.closed])
        XCTAssertNil(controller.delegate)
    }

    @MainActor
    func testOnlyTheCurrentSafariControllerCanEndCheckout() async throws {
        let visit = try XCTUnwrap(SandboxCheckoutURL.Visit(sample()))
        var results = [SandboxBrowser.Outcome]()
        let old = SandboxBrowser(visit: visit) { _ in }
        let page = SandboxBrowser(visit: visit) { results.append($0) }
        page.safariViewController(old.controller, didCompleteInitialLoad: false)
        page.safariViewControllerDidFinish(old.controller)
        XCTAssertTrue(results.isEmpty)
        page.safariViewController(page.controller, didCompleteInitialLoad: false)
        page.safariViewControllerDidFinish(page.controller)
        XCTAssertEqual(results, [.load])
        XCTAssertNil(page.controller.delegate)
    }

    @MainActor
    func testPrivacyInterruptionWinsOverLateBrowserCallbacks() async throws {
        let visit = try XCTUnwrap(SandboxCheckoutURL.Visit(sample()))
        var results = [SandboxBrowser.Outcome]()
        let page = SandboxBrowser(visit: visit) { results.append($0) }
        page.interrupt()
        page.interrupt()
        page.safariViewController(page.controller, didCompleteInitialLoad: false)
        page.safariViewControllerDidFinish(page.controller)
        XCTAssertEqual(results, [.interrupted])
        XCTAssertNil(page.controller.delegate)
    }
}
#endif

// Only an absent key on the simulator is inconclusive. An unrecognised
// value is different from an absent key and must fail on every target.
private enum ProtectionCheck: Equatable {
    case verified, omittedBySimulator, invalid

    init(_ raw: Any?, expected: FileProtectionType, simulator: Bool) {
        guard let raw else {
            self = simulator ? .omittedBySimulator : .invalid
            return
        }
        let value = (raw as? FileProtectionType)?.rawValue ?? (raw as? String)
        self = value == expected.rawValue ? .verified : .invalid
    }
}

func assertFileProtection(_ expected: FileProtectionType, at url: URL,
                          file: StaticString = #filePath, line: UInt = #line) throws {
    let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
    #if targetEnvironment(simulator)
    let simulator = true
    #else
    let simulator = false
    #endif
    switch ProtectionCheck(attrs[.protectionKey], expected: expected, simulator: simulator) {
    case .verified:
        break
    case .omittedBySimulator:
        print("Simulator omitted the file protection attribute. Verify \(expected.rawValue) on a physical iPhone.")
    case .invalid:
        XCTFail("Missing or incorrect file protection. Expected \(expected.rawValue).", file: file, line: line)
    }
}

final class RunnerTests: XCTestCase {
    func testOnlySimulatorCanOmitFileProtection() {
        let token = FileProtectionType.complete
        let weaker = FileProtectionType.completeUntilFirstUserAuthentication
        XCTAssertEqual(ProtectionCheck(nil, expected: token, simulator: true), .omittedBySimulator)
        XCTAssertEqual(ProtectionCheck(nil, expected: token, simulator: false), .invalid)
        for simulator in [true, false] {
            XCTAssertEqual(ProtectionCheck(token, expected: token, simulator: simulator), .verified)
            XCTAssertEqual(ProtectionCheck(token.rawValue as NSString, expected: token, simulator: simulator), .verified)
            XCTAssertEqual(ProtectionCheck(weaker.rawValue, expected: weaker, simulator: simulator), .verified)
            XCTAssertEqual(ProtectionCheck(weaker, expected: token, simulator: simulator), .invalid)
            XCTAssertEqual(ProtectionCheck(token.rawValue, expected: weaker, simulator: simulator), .invalid)
            XCTAssertEqual(ProtectionCheck(NSNull(), expected: token, simulator: simulator), .invalid)
        }
    }

    let id = String(repeating: "a", count: 64)
    func testExactTransactionLinks() {
        XCTAssertEqual(WalletRequest.explorer(id)?.absoluteString, "https://mempool.space/tx/" + id)
        for bad in [id + "\n", id + "?x", "https://example.org", id.uppercased(),
                    String(id.dropFirst()), String(repeating: "0", count: 64)] {
            XCTAssertNil(WalletRequest.explorer(bad))
            XCTAssertNil(WalletRequest("openBTC", token: bad))
        }
    }

    func testReceiptLinksAreNetworkBound() {
        for (asset, hash, host) in [("BTC", id, "mempool.space"), ("ETH", "0x" + id, "etherscan.io"),
                                    ("USDT", "0x" + id, "etherscan.io"), ("BNB", "0x" + id, "bscscan.com"),
                                    ("SOL", String(repeating: "z", count: 87), "explorer.solana.com"),
                                    ("XRP", id.uppercased(), "xrpscan.com")] {
            XCTAssertEqual(WalletRequest.externalURL("openReceipt", argument: [asset, hash])?.absoluteString,
                           "https://" + host + "/tx/" + hash)
            for bad in [hash + "?x", "/" + hash, "https://example.org", hash + "\n", ""] {
                XCTAssertNil(WalletRequest.externalURL("openReceipt", argument: [asset, bad]))
            }
        }
        for bad in [["ETH", id], ["BTC", "0x" + id], ["SOL", String(repeating: "0", count: 87)],
                    ["XRP", id], ["XYZ", id], ["BTC", id, "query"], []] {
            XCTAssertNil(WalletRequest.externalURL("openReceipt", argument: bad))
        }
    }

    func testOnlyFixedWebsiteWithoutArguments() {
        XCTAssertEqual(WalletRequest.externalURL("openWebsite", argument: nil)?.absoluteString,
                       "https://coinsnug.com")
        for unexpected in [id, "https://example.org", "https://coinsnug.com", ""] {
            XCTAssertNil(WalletRequest.externalURL("openWebsite", argument: unexpected))
        }
        XCTAssertNil(WalletRequest.externalURL("openWebsite", argument: NSNull()))
        XCTAssertNil(WalletRequest.externalURL("openWebsite", argument: ["tx": id]))
        XCTAssertNil(WalletRequest.externalURL("openURL", argument: nil))
        XCTAssertNil(WalletRequest.externalURL("openTransaction", argument: nil))
        XCTAssertNil(WalletRequest.externalURL("openTransaction", argument: "https://coinsnug.com"))
        XCTAssertEqual(WalletRequest.externalURL("openTransaction", argument: id),
                       WalletRequest.explorer(id))
    }

    func testApprovalShapeAndEraseInput() throws {
        let fixture = Data(0..<32)
        XCTAssertNil(WalletRequest("openBTC", token: id, input: fixture))
        XCTAssertNil(WalletRequest("sendBTC", token: id, confirmation: "DELETE"))
        XCTAssertNil(WalletRequest("deleteBTC", token: id, confirmation: "delete"))
        XCTAssertNil(WalletRequest("deleteBTC", token: id))
        XCTAssertNil(WalletRequest("saveBTC", token: id, input: Data(repeating: 0, count: 32)))
        XCTAssertNil(WalletRequest("saveBTC", token: id, input: fixture.dropLast()))
        XCTAssertNil(WalletRequest("unknown", token: id))
        XCTAssertNotNil(WalletRequest("deleteBTC", token: id, confirmation: "DELETE"))
        var save = try XCTUnwrap(WalletRequest("saveBTC", token: id, input: fixture))
        XCTAssertEqual(save.input, fixture)
        save.clear()
        XCTAssertNil(save.input)
        XCTAssertNotEqual(WalletRequest.Action.payment.reason, WalletRequest.Action.open.reason)
    }

    func testSaveAcceptsOnlySupportedRecoveryLengthsAndPreservesApprovalRules() throws {
        let supported = [16, 20, 24, 28, 32]
        for count in 0...64 {
            let bytes = Data((0..<count).map { UInt8($0) })
            let request = WalletRequest("saveBTC", token: id, input: bytes)
            guard supported.contains(count) else {
                XCTAssertNil(request)
                continue
            }
            var save = try XCTUnwrap(request)
            XCTAssertEqual(save.input, bytes)
            XCTAssertTrue(save.action.permits(walletID: nil, session: nil, ownerBound: false, storeGrant: StoreGrant()))
            XCTAssertFalse(save.action.permits(walletID: UUID(), session: nil, ownerBound: false, storeGrant: StoreGrant()))
            save.clear()
            XCTAssertNil(save.input)
            XCTAssertNil(WalletRequest("saveBTC", token: id, input: Data(repeating: 7, count: count)))
            XCTAssertNil(WalletRequest("saveBTC", token: id, input: bytes, confirmation: "DELETE"))
            for method in ["openBTC", "sendBTC", "revealBackup", "deleteBTC"] {
                XCTAssertNil(WalletRequest(method, token: id, input: bytes))
            }
        }
    }

    func testBackupRevealHasItsOwnPurposeAndAcceptsOnlyAToken() throws {
        let request = try XCTUnwrap(WalletRequest("revealBackup", token: id))
        XCTAssertEqual(request.action, .revealBackup)
        XCTAssertEqual(request.action.reason, "Show the recovery words for all networks in this wallet.")
        XCTAssertNotEqual(request.action.reason, WalletRequest.Action.open.reason)
        XCTAssertFalse(request.action.isPayment)
        XCTAssertEqual(request.token, id)
        XCTAssertNil(request.input)
        XCTAssertNil(WalletRequest("revealBackup", token: nil))
        XCTAssertNil(WalletRequest("revealBackup", token: id.uppercased()))
        XCTAssertNil(WalletRequest("revealBackup", token: String(repeating: "0", count: 64)))
        XCTAssertNil(WalletRequest("revealBackup", token: id, input: Data(0..<32)))
        XCTAssertNil(WalletRequest("revealBackup", token: id, confirmation: "DELETE"))
    }

    func testBackupRevealNeedsTheCurrentBoundWalletEvenWithPaymentPermission() {
        let active = UUID()
        let reveal = WalletRequest.Action.revealBackup
        var grant = StoreGrant()
        XCTAssertTrue(reveal.permits(walletID: active, session: active, ownerBound: true, storeGrant: grant))
        XCTAssertFalse(WalletRequest.Action.payment.permits(walletID: active, session: active,
                                                            ownerBound: true, storeGrant: grant))
        grant.record(.ok)
        XCTAssertTrue(WalletRequest.Action.payment.permits(walletID: active, session: active,
                                                           ownerBound: true, storeGrant: grant))
        XCTAssertFalse(reveal.permits(walletID: nil, session: nil, ownerBound: true, storeGrant: grant))
        XCTAssertFalse(reveal.permits(walletID: active, session: nil, ownerBound: true, storeGrant: grant))
        XCTAssertFalse(reveal.permits(walletID: active, session: UUID(), ownerBound: true, storeGrant: grant))
        XCTAssertFalse(reveal.permits(walletID: active, session: active, ownerBound: false, storeGrant: grant))
        XCTAssertFalse(WalletRequest.Action.open.permits(walletID: active, session: active,
                                                         ownerBound: true, storeGrant: grant))
    }
}

final class StorePolicyTests: XCTestCase {
    private func isolatedDefaults() throws -> UserDefaults {
        let suite = "CoinSnug.PolicyTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        return defaults
    }

    private func response(_ version: String, bundle: String = StorePolicy.bundle,
                          id: Int64 = 123456789) throws -> Data {
        let entry: [String: Any] = [
            "version": version, "trackId": id, "bundleId": bundle, "trackViewUrl": "https://example.org"
        ]
        return try JSONSerialization.data(withJSONObject: ["resultCount": 1, "results": [entry]])
    }

    private let empty = Data(#"{"resultCount":0,"results":[]}"#.utf8)

    func testFixedEndpointsAndNumericVersionComparison() throws {
        let prefs = try isolatedDefaults()
        let app = StorePolicy(version: "1.0.9", defaults: prefs)
        XCTAssertEqual(StorePolicy.lookupURL.absoluteString,
                       "https://itunes.apple.com/lookup?bundleId=com.coinsnug.wallet.bitcoin&country=au")
        XCTAssertEqual(app.evaluate(try response("1")), .ok)
        XCTAssertEqual(app.evaluate(try response("1.0.9")), .ok)
        XCTAssertNil(app.updateURL)
        XCTAssertEqual(app.evaluate(try response("1.0.10")), .required)
        XCTAssertEqual(app.updateURL?.absoluteString, "https://apps.apple.com/au/app/id123456789")
    }

    func testPriorRequirementSurvivesOfflineRelaunchAndOlderStoreData() throws {
        let prefs = try isolatedDefaults()
        XCTAssertEqual(StorePolicy(version: "1.1", defaults: prefs).evaluate(try response("1.2")), .required)
        let old = StorePolicy(version: "1.1", defaults: prefs)
        for bad in [nil, empty, Data(), try response("1.0"), try response("1.3", id: 404)] as [Data?] {
            XCTAssertEqual(old.evaluate(bad), .required)
        }
        XCTAssertEqual(old.updateURL?.absoluteString, "https://apps.apple.com/au/app/id123456789")
        let updated = StorePolicy(version: "1.2.0", defaults: prefs)
        XCTAssertNil(updated.updateURL)
        XCTAssertEqual(updated.evaluate(try response("1.1")), .unavailable)
        XCTAssertEqual(updated.evaluate(try response("1.2")), .ok)
    }

    func testOnlyExplicitEmptyBeforeFirstListingCanIssueReviewGrant() throws {
        let prefs = try isolatedDefaults()
        let app = StorePolicy(version: "1.0.48", defaults: prefs)
        XCTAssertEqual(app.evaluate(nil), .unavailable)
        XCTAssertEqual(app.evaluate(Data()), .unavailable)
        XCTAssertEqual(app.evaluate(empty), .unlisted)
        XCTAssertNil(app.updateURL)
        XCTAssertEqual(app.evaluate(try response("1.0.48")), .ok)
        XCTAssertEqual(app.evaluate(empty), .unavailable)
        XCTAssertEqual(app.evaluate(nil), .unavailable)
    }

    func testInvalidLookupAndInstalledVersionsNeverAuthorize() throws {
        let prefs = try isolatedDefaults()
        let app = StorePolicy(version: "1.0", defaults: prefs)
        for invalid in ["", "0", ".1", "1.", "1..0", "1.2.3.4", "-1", "1a", "1.2e3", "1\n", "＋2", "1234567890"] {
            XCTAssertEqual(app.evaluate(try response(invalid)), .unavailable)
            let bad = StorePolicy(version: invalid, defaults: prefs)
            XCTAssertEqual(bad.evaluate(try response("1.2")), .unavailable)
            XCTAssertEqual(bad.evaluate(empty), .unavailable)
        }
        XCTAssertEqual(app.evaluate(try response("1.0", bundle: "com.example.other")), .unavailable)
        XCTAssertEqual(app.evaluate(try response("1.0", id: 0)), .unavailable)
        XCTAssertEqual(app.evaluate(try response("1.0", id: -1)), .unavailable)
        XCTAssertEqual(app.evaluate(Data(#"{"resultCount":1,"results":[]}"#.utf8)), .unavailable)
        XCTAssertEqual(app.evaluate(Data(#"{"resultCount":false,"results":[]}"#.utf8)), .unavailable)
        XCTAssertEqual(app.evaluate(empty + Data(repeating: 32, count: StorePolicy.limit)), .unavailable)
        XCTAssertNil(app.updateURL)
    }

    func testOnlineGrantExpiresAndFailsClosedOnRecheck() {
        let start = DispatchTime.now()
        var grant = StoreGrant()
        XCTAssertFalse(grant.permitsPayment(now: start))
        grant.record(.ok, now: start)
        XCTAssertTrue(grant.permitsPayment(now: start + .seconds(899)))
        XCTAssertFalse(grant.permitsPayment(now: start + .seconds(900)))
        for status in [StorePolicy.Status.unavailable, .required] {
            grant.record(.ok, now: start)
            grant.record(status, now: start)
            XCTAssertFalse(grant.permitsPayment(now: start))
            XCTAssertFalse(grant.allowUnlisted(now: start))
        }
    }

    func testReviewGrantCanBeRedeemedOnceAndExpires() {
        let start = DispatchTime.now()
        var grant = StoreGrant()
        XCTAssertFalse(grant.allowUnlisted(now: start))
        grant.record(.unlisted, now: start)
        XCTAssertFalse(grant.permitsPayment(now: start))
        XCTAssertFalse(grant.allowUnlisted(now: start + .seconds(60)))
        grant.record(.unlisted, now: start)
        XCTAssertTrue(grant.allowUnlisted(now: start + .seconds(30)))
        XCTAssertFalse(grant.allowUnlisted(now: start + .seconds(31)))
        XCTAssertTrue(grant.permitsPayment(now: start + .seconds(929)))
        XCTAssertFalse(grant.permitsPayment(now: start + .seconds(930)))
        grant = StoreGrant()
        XCTAssertFalse(grant.allowUnlisted(now: start))
        XCTAssertFalse(grant.permitsPayment(now: start))
    }
}

final class ActivityAccountsTests: XCTestCase {
    private let address = "bc1qcr8te4kr609gcawutmrza0j4xv80jy8z306fyu"
    private let accounts = [
        "ETH": "0xF9297b542BDb5DA50C364f9AE4Cbe1F3933bA40F",
        "BNB": "0xF9297b542BDb5DA50C364f9AE4Cbe1F3933bA40F",
        "SOL": "5Pobwp6d9ihN9Nz38f87gVCEBFMgipFiSM2VtUhVit6w",
        "XRP": "r3u247nGDQcr1JX9fS8s5WY4tVNKK384Zu"
    ]

    func testMainnetOwnerRequiresCanonicalAddressAndChecksum() {
        XCTAssertTrue(ActivityAccounts.validOwner(address))
        for invalid in [address.uppercased(), address + "/txs", String(address.dropLast()) + "q",
                        "tb" + address.dropFirst(2), "", " " + address] {
            XCTAssertFalse(ActivityAccounts.validOwner(invalid))
        }
    }

    func testAccountsAndHistoryRequireTheBoundAddressAndAnOpaqueCursor() throws {
        XCTAssertEqual(ActivityAccounts.parse(accounts), accounts)
        var bad = accounts
        bad["USDT"] = bad["ETH"]
        XCTAssertNil(ActivityAccounts.parse(bad))
        bad = accounts
        bad["BNB"] = "0x" + String(repeating: "a", count: 40)
        XCTAssertNil(ActivityAccounts.parse(bad))
        bad = accounts
        bad["SOL"] = nil
        XCTAssertNil(ActivityAccounts.parse(bad))
        bad["SOL"] = "bad"
        XCTAssertNil(ActivityAccounts.parse(bad))
        for (key, address) in accounts {
            let parsed = try XCTUnwrap(ActivityAccounts.history([key, address, NSNull()] as [Any], accounts: accounts))
            XCTAssertEqual(parsed.network, key)
            XCTAssertEqual(parsed.address, address)
            XCTAssertNil(parsed.cursor)
            XCTAssertEqual(ActivityAccounts.history([key, address, "opaque"], accounts: accounts)?.cursor, "opaque")
            for raw in [[key, address], [key, address, 1], [key, address, ""], [key, address, false],
                        [key, address, String(repeating: "é", count: 4097)], ["USDT", address, NSNull()],
                        [key, "different", "page"]] as [[Any]] {
                XCTAssertNil(ActivityAccounts.history(raw, accounts: accounts))
            }
        }
    }

    #if os(iOS)
    func testRetiredAlertsAreCleanedOnlyOnUpgradeAndLeaveWalletIntact() throws {
        let files = FileManager.default
        let base = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? files.removeItem(at: base) }
        let wallet = base.appendingPathComponent("CoinSnug-v1", isDirectory: true)
        let record = wallet.appendingPathComponent("untouched")
        try files.createDirectory(at: wallet, withIntermediateDirectories: true)
        let marker = Data("synthetic".utf8)
        try marker.write(to: record)
        var cancellations = 0
        RetiredAlerts.clean(in: base) { cancellations += 1 }
        XCTAssertEqual(cancellations, 0)
        let old = base.appendingPathComponent("ConfirmationAlerts-v1", isDirectory: true)
        try files.createDirectory(at: old, withIntermediateDirectories: false)
        try marker.write(to: old.appendingPathComponent("watch.json"))
        RetiredAlerts.clean(in: base) { cancellations += 1 }
        RetiredAlerts.clean(in: base) { cancellations += 1 }
        XCTAssertEqual(cancellations, 1)
        XCTAssertFalse(files.fileExists(atPath: old.path))
        XCTAssertEqual(try Data(contentsOf: record), marker)
    }
    #endif
}

// Public synthetic identifiers only. WalletState validates and preserves the
// evidence needed by Dart. It never treats a timestamp as a settlement.
final class NativeRecoveryJournalTests: XCTestCase {
    private let owner = "bc1qcr8te4kr609gcawutmrza0j4xv80jy8z306fyu"
    private let solanaBlockhash = String(repeating: "2", count: 44)
    private let signature = String(repeating: "3", count: 87)
    private let xrpID = String(repeating: "C", count: 64)

    private func tx(_ n: Int) -> String {
        let hex = String(n, radix: 16)
        return "0x" + String(repeating: "0", count: 64 - hex.count) + hex
    }

    private func load(_ saved: [String: String]) throws -> WalletState {
        let record: [String: Any] = ["address": owner, "journal": "", "nativeHolds": saved]
        let data = try PropertyListSerialization.data(fromPropertyList: record, format: .binary, options: 0)
        return try PropertyListDecoder().decode(WalletState.self, from: data)
    }

    private func reopen(_ state: WalletState) throws -> WalletState {
        try PropertyListDecoder().decode(WalletState.self, from: PropertyListEncoder().encode(state))
    }

    private func write(_ state: inout WalletState, _ asset: String, _ old: String, _ new: String) throws -> Bool {
        let outcome = try state.invoke("replaceNativeHold", [owner, asset, old, new])
        return try XCTUnwrap(outcome as? Bool)
    }

    func testOldRowsGainCancellationOnlyByExactCompareAndSwap() throws {
        let a = tx(1) + ":0:-:0:400:21000:1800000000"
        let b = tx(2) + ":500:-:1:90:21000:1800000001"
        let original = a + "|" + b
        let submitted = a + "~R:" + tx(4) + ":2|" + b
        let bumped = a + "~R:" + tx(5) + ":3|" + b
        var state = try reopen(load(["ETH": original, "SOL": signature, "XRP": xrpID + ":0"]))
        XCTAssertEqual(try state.invoke("pending", nil) as? String, "pending")
        XCTAssertTrue(try write(&state, "ETH", original, submitted))
        XCTAssertFalse(try write(&state, "ETH", original, bumped))
        state = try reopen(state)
        XCTAssertEqual(try state.invoke("readNativeHolds", owner) as? [String: String],
                       ["ETH": submitted, "SOL": signature, "XRP": xrpID + ":0"])
        let edits = [submitted, original, bumped + "~R:" + tx(6) + ":8",
                     bumped.replacingOccurrences(of: ":400:", with: ":399:"),
                     submitted.replacingOccurrences(of: ":2|", with: ":3|"),
                     a + "~R:" + tx(5) + ":2|" + b, a + "~R:" + tx(5) + ":1|" + b,
                     b + "|" + a + "~R:" + tx(5) + ":3"]
        for changed in edits {
            XCTAssertThrowsError(try write(&state, "ETH", submitted, changed))
        }
        XCTAssertTrue(try write(&state, "ETH", submitted, bumped))
        XCTAssertTrue(try write(&state, "ETH", bumped, b))
        XCTAssertEqual(try state.invoke("readNativeHolds", owner) as? [String: String],
                       ["ETH": b, "SOL": signature, "XRP": xrpID + ":0"])
    }

    func testPreflightUndoKeepsThePaymentAndCannotAppendOrSettle() throws {
        let original = tx(1) + ":0:-:0:400:21000:1800000000"
        let first = original + "~R:" + tx(2) + ":2"
        let higher = original + "~R:" + tx(3) + ":4"
        let other = tx(4) + ":9:-:1:200:21000:1800000001"
        let current = higher + "|" + other
        let previous = first + "|" + other
        let bare = original + "|" + other
        var state = try load(["ETH": current])
        func undo(_ old: String, _ next: String, _ mode: String = "undo-preflight") throws -> Bool {
            let outcome = try state.invoke("replaceNativeHold", [owner, "ETH", old, next, mode])
            return try XCTUnwrap(outcome as? Bool)
        }
        XCTAssertThrowsError(try undo(current, previous, "unknown"))
        let forbidden = [current, "", other, higher, current + "|" + tx(5) + ":1:-:2:9:3:1",
                         previous.replacingOccurrences(of: ":400:", with: ":300:"),
                         previous.replacingOccurrences(of: ":2|", with: ":4|"),
                         previous.replacingOccurrences(of: ":2|", with: ":5|"),
                         previous.replacingOccurrences(of: tx(2), with: tx(3)),
                         previous + "~R:" + tx(6) + ":3"]
        for value in forbidden { XCTAssertThrowsError(try undo(current, value)) }
        XCTAssertTrue(try undo(current, previous))
        XCTAssertFalse(try undo(current, bare))
        XCTAssertTrue(try undo(previous, bare))
        XCTAssertThrowsError(try undo(bare, previous))
        XCTAssertThrowsError(try undo(bare, ""))
        state = try reopen(state)
        XCTAssertTrue(state.hasPending)
        XCTAssertEqual(try state.invoke("readNativeHolds", owner) as? [String: String], ["ETH": bare])
    }

    func testReplacementIDsShareEthereumNamespaceAcrossAssets() throws {
        let address = "0x1111111111111111111111111111111111111111"
        let erc = tx(1) + ":10:700:0:12:100000:20:T:" + address + "::ABC:6:" + address + ":-:0"
        let token = tx(2) + ":0:20:1:500:70000:1800000001"
        let submitted = erc + "~R:" + tx(3) + ":5"
        var state = try load(["ETH": erc, "USDT": token])
        XCTAssertFalse(try write(&state, "ETH", erc, erc + "~R:" + tx(2) + ":2"))
        XCTAssertTrue(try write(&state, "ETH", erc, submitted))
        XCTAssertFalse(try write(&state, "USDT", token, token + "~R:" + tx(3) + ":5"))
        XCTAssertThrowsError(try load(["ETH": submitted, "USDT": token + "~R:" + tx(1) + ":9"]))
        XCTAssertThrowsError(try load(["ETH": submitted, "USDT": token + "~R:" + tx(3) + ":9"]))
        XCTAssertThrowsError(try load(["ETH": submitted, "USDT": token.replacingOccurrences(of: tx(2), with: tx(3))]))
        XCTAssertTrue(try write(&state, "USDT", token, token + "~R:" + tx(4) + ":300000000000"))
        let bnb = tx(3) + ":0:-:0:100:21000:1800000002"
        XCTAssertTrue(try write(&state, "BNB", "", bnb))
        XCTAssertTrue(try write(&state, "BNB", bnb, bnb + "~R:" + tx(4) + ":10000000000"))
        XCTAssertTrue(try reopen(state).hasPending)
    }

    func testInvalidRecoveryMetadataNeverLoadsOrChangesAnOldReservation() throws {
        let eth = tx(1) + ":0:-:0:400:21000:1800000000"
        let sol = signature + ":50:-:-:10:1:1800000001"
        let xrp = xrpID + ":99:-:2:5:1:1800000002"
        let r = "~R:" + tx(2) + ":"
        let cases: [(String, String, [String])] = [
            ("ETH", tx(1), [r + "1"]), ("ETH", tx(1) + ":0", [r + "1"]),
            ("ETH", eth, ["~", "~~", r, r + "0", r + "01", r + "1:2", r + "300000000001",
                          "~R:" + tx(1) + ":5", "~R:" + tx(20).uppercased() + ":3", r + "2" + r + "4",
                          "~X:7", "~S:11:" + solanaBlockhash, r + String(repeating: "1", count: 900)]),
            ("BNB", eth, [r + "10000000001"]),
            ("SOL", sol, ["~S:0:" + solanaBlockhash, "~S:9223372036854775808:" + solanaBlockhash,
                          "~S:1:", "~S:1:0" + solanaBlockhash.dropFirst(), "~S:1:" + solanaBlockhash + "a",
                          "~S:1:" + solanaBlockhash + ":3", r + "2", "~X:5"]),
            ("XRP", xrp, ["~X:00", "~X:0", "~X:1:2", "~X:4294967296", "~X:1~X:2", r + "5"])
        ]
        for (asset, core, suffixes) in cases {
            var state = try load([asset: core])
            for suffix in suffixes {
                XCTAssertThrowsError(try load([asset: core + suffix]))
                XCTAssertThrowsError(try write(&state, asset, core, core + suffix))
            }
            XCTAssertEqual(try state.invoke("readNativeHolds", owner) as? [String: String], [asset: core])
        }
        var blank = try load([:])
        XCTAssertThrowsError(try write(&blank, "ETH", "", eth + r + "1"))
    }

    func testExpiryBoundsSurviveOutOfOrderSolanaSettlementAndRestore() throws {
        let suffix = "~S:12345678:" + solanaBlockhash
        let first = signature + ":200:-:-:15:5:123" + suffix
        let next = signature + ":175:-:-:15:5:123" + suffix
        let mint = "So11111111111111111111111111111111111111112"
        let to = "Vote111111111111111111111111111111111111111"
        let token = String(repeating: "A", count: 86) + ":38:150:-:42:5:123:T:" + mint + "::WSOL:9:" + to + ":-:20" + suffix
        let xrp = xrpID + ":99:-:2:5:1:1800000002~X:4294967295"
        let both = first + "|" + token
        var state = try load([:])
        XCTAssertTrue(try write(&state, "XRP", "", xrp))
        XCTAssertTrue(try write(&state, "SOL", "", first))
        XCTAssertTrue(try write(&state, "SOL", first, both))
        state = try reopen(state)
        XCTAssertThrowsError(try write(&state, "SOL", both, next.replacingOccurrences(of: suffix, with: "")))
        XCTAssertThrowsError(try write(&state, "SOL", both, next.replacingOccurrences(of: ":12345678:", with: ":12345679:")))
        XCTAssertThrowsError(try write(&state, "XRP", xrp, xrp.replacingOccurrences(of: "~X:4294967295", with: "~X:5")))
        XCTAssertTrue(try write(&state, "SOL", both, next))
        state = try reopen(state)
        XCTAssertEqual(try state.invoke("readNativeHolds", owner) as? [String: String], ["SOL": next, "XRP": xrp])
        XCTAssertTrue(try write(&state, "SOL", next, ""))
        XCTAssertTrue(try write(&state, "XRP", xrp, ""))
        XCTAssertFalse(try reopen(state).hasPending)
    }

    func testFullSizeUSDTQueueCanRecordAndSettleOneReplacement() throws {
        let limit = "115792089237316195423570985008687907853269984665640564039457584007913129639935"
        var rows = (1...64).map { n in
            "\(tx(n)):\(limit):\(limit):\(Int64.max - Int64(n)):\(limit):\(limit):4294967295"
        }
        let old = rows.joined(separator: "|")
        var state = try load(["USDT": old])
        rows[0] += "~R:" + tx(100) + ":300000000000"
        let updated = rows.joined(separator: "|")
        XCTAssertTrue(try write(&state, "USDT", old, updated))
        state = try reopen(state)
        XCTAssertTrue(try write(&state, "USDT", updated, rows.dropFirst().joined(separator: "|")))
    }
}
