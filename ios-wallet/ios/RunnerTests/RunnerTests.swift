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
