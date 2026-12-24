import XCTest
@testable import Runner

final class RunnerTests: XCTestCase {
    let id = String(repeating: "a", count: 64)
    func testExactTransactionLinks() {
        XCTAssertEqual(WalletRequest.explorer(id)?.absoluteString, "https://mempool.space/tx/" + id)
        for bad in [id + "\n", id + "?x", "https://example.org", id.uppercased(),
                    String(id.dropFirst()), String(repeating: "0", count: 64)] {
            XCTAssertNil(WalletRequest.explorer(bad))
            XCTAssertNil(WalletRequest("openBTC", token: bad))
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
