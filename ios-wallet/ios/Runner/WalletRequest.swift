import Foundation

struct WalletRequest {
    enum Action: String {
        case create = "saveBTC", open = "openBTC", payment = "sendBTC", delete = "deleteBTC"

        var reason: String {
            switch self {
            case .create: return "Save your Bitcoin wallet on this iPhone."
            case .open: return "Unlock your CoinSnug wallet."
            case .payment: return "Approve the Bitcoin payment you just reviewed."
            case .delete: return "Permanently remove this wallet from this iPhone."
            }
        }
    }

    let action: Action
    let token: String
    private(set) var input: Data?

    init?(_ method: String, token: String?, input: Data? = nil, confirmation: String? = nil) {
        guard let action = Action(rawValue: method), let token = token, Self.validID(token) else { return nil }
        switch action {
        case .create:
            guard let bytes = input, bytes.count == 32, Set(bytes).count > 1, confirmation == nil else { return nil }
        case .delete:
            guard confirmation == "DELETE", input == nil else { return nil }
        case .open, .payment:
            guard input == nil, confirmation == nil else { return nil }
        }
        self.action = action
        self.token = token
        self.input = input
    }

    mutating func clear() {
        if let count = input?.count { input?.resetBytes(in: 0..<count) }
        input = nil
    }

    static func validID(_ value: String) -> Bool {
        value.utf8.count == 64 && value.utf8.contains(where: { $0 != 48 }) &&
            value.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }

    // Only the two public destinations below are available to Flutter.
    // The website never receives an address, identifier or caller-supplied URL.
    static func externalURL(_ method: String, argument: Any?) -> URL? {
        switch method {
        case "openTransaction": return explorer(argument)
        case "openWebsite" where argument == nil: return URL(string: "https://coinsnug.com")
        default: return nil
        }
    }

    static func explorer(_ argument: Any?) -> URL? {
        guard let id = argument as? String, validID(id) else { return nil }
        return URL(string: "https://mempool.space/tx/" + id)
    }
}
