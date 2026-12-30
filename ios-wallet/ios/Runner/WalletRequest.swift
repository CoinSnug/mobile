import Foundation

// Raw BIP39 entropy for 12, 15, 18, 21 or 24 words. The two independent
// device keys always remain 32 bytes, regardless of the phrase length.
enum WalletEntropy {
    static let byteCounts: Set<Int> = [16, 20, 24, 28, 32]

    static func valid(_ data: Data) -> Bool {
        byteCounts.contains(data.count) && Set(data).count > 1
    }
}

struct WalletRequest {
    enum Action: String {
        case create = "saveBTC", open = "openBTC", payment = "sendBTC", delete = "deleteBTC"
        case revealBackup = "revealBackup"

        case eth = "sendETH", sol = "sendSOL", bnb = "sendBNB", xrp = "sendXRP", usdt = "sendUSDT"

        case returnBTC = "returnBTC"
        case cancelETH = "cancelETH", cancelBNB = "cancelBNB"
        case custom = "transferCustom", trust = "setTrustLimit"

        var isPayment: Bool {
            switch self {
            case .payment, .eth, .sol, .bnb, .xrp, .usdt, .custom, .trust, .cancelETH, .cancelBNB, .returnBTC: return true
            default: return false
            }
        }

        // A backup review is read-only and available offline, but only
        // after the current wallet has passed its local owner check.
        func permits(walletID: UUID?, session: UUID?, ownerBound: Bool, storeGrant: StoreGrant) -> Bool {
            switch self {
            case .create: return walletID == nil && session == nil
            case .open, .delete: return walletID != nil && session == nil
            case .revealBackup: return walletID != nil && session == walletID && ownerBound
            default: return isPayment && walletID != nil && session == walletID && storeGrant.permitsPayment()
            }
        }

        var reason: String {
            switch self {
            case .create: return "Save your CoinSnug wallet on this iPhone."
            case .open: return "Unlock your CoinSnug wallet."
            case .revealBackup: return "Show the recovery words for all networks in this wallet."
            case .payment: return "Approve the Bitcoin payment you just reviewed."
            case .eth: return "Approve the ETH payment on Ethereum you just reviewed."
            case .sol: return "Approve the SOL payment on Solana you just reviewed."
            case .bnb: return "Approve the BNB payment on BNB Smart Chain you just reviewed."
            case .usdt: return "Approve the USDT payment on Ethereum and the ETH network fee you just reviewed."
            case .xrp: return "Approve the XRP payment on the XRP Ledger you just reviewed."
            case .custom: return "Approve the custom token transfer and network costs you just reviewed."
            case .returnBTC: return "Approve a Bitcoin transfer to your own wallet to attempt cancellation. A Bitcoin network fee applies."
            case .cancelETH: return "Approve a zero ETH transfer to your own wallet to attempt cancellation. An Ethereum network fee applies."
            case .cancelBNB: return "Approve a zero BNB transfer to your own wallet to attempt cancellation. A BNB network fee applies."
            case .trust: return "Approve the XRP Ledger trust line limit and network costs you just reviewed."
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
            guard let bytes = input, WalletEntropy.valid(bytes), confirmation == nil else { return nil }
        case .delete:
            guard confirmation == "DELETE", input == nil else { return nil }
        case .open, .revealBackup, .payment, .eth, .sol, .bnb, .xrp, .usdt, .custom, .trust, .cancelETH, .cancelBNB, .returnBTC:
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

    // External links use fixed hosts. The caller can only select a network
    // and an identifier. No arbitrary URL or query string is accepted.
    static func externalURL(_ method: String, argument: Any?) -> URL? {
        switch method {
        case "openTransaction": return explorer(argument)
        case "openReceipt":
            guard let pair = argument as? [String], pair.count == 2 else { return nil }
            let id = pair[1]
            let host: String
            switch pair[0] {
            case "BTC": return explorer(id)
            case "ETH", "USDT", "BNB":
                guard id.utf8.count == 66, id.hasPrefix("0x"), validID(String(id.dropFirst(2))) else { return nil }
                host = pair[0] == "BNB" ? "bscscan.com" : "etherscan.io"
            case "SOL":
                let alphabet = "123456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz".utf8
                guard (64...88).contains(id.utf8.count), id.utf8.contains(where: { $0 != 49 }),
                      id.utf8.allSatisfy({ alphabet.contains($0) }) else { return nil }
                host = "explorer.solana.com"
            case "XRP":
                guard id.utf8.count == 64, id.utf8.allSatisfy({ (48...57).contains($0) || (65...70).contains($0) }),
                      validID(id.lowercased()) else { return nil }
                host = "xrpscan.com"
            default: return nil
            }
            return URL(string: "https://" + host + "/tx/" + id)
        case "openWebsite" where argument == nil: return URL(string: "https://coinsnug.com")
        default: return nil
        }
    }

    static func explorer(_ argument: Any?) -> URL? {
        guard let id = argument as? String, validID(id) else { return nil }
        return URL(string: "https://mempool.space/tx/" + id)
    }
}

/// A time-limited online permission is separate from device authentication.
/// Both are required before handing back a payment approval.
struct StoreGrant {
    private var consentUntil: DispatchTime?
    private var payUntil: DispatchTime?

    init() {}

    mutating func record(_ status: StorePolicy.Status, now: DispatchTime = .now()) {
        consentUntil = status == .unlisted ? now + .seconds(60) : nil
        payUntil = status == .ok ? now + .seconds(900) : nil
    }

    mutating func allowUnlisted(now: DispatchTime = .now()) -> Bool {
        guard let limit = consentUntil, now < limit else { return false }
        consentUntil = nil
        payUntil = now + .seconds(900)
        return true
    }

    func permitsPayment(now: DispatchTime = .now()) -> Bool {
        guard let limit = payUntil else { return false }
        return now < limit
    }
}

/// Public release metadata only. The country and public bundle ID do not
/// depend on the user's locale, signing team, address or recovery material.
struct StorePolicy {
    enum Status: String { case ok, unlisted, required, unavailable }

    static let bundle = "com.coinsnug.wallet.bitcoin"
    static let lookupURL = URL(string: "https://itunes.apple.com/lookup?bundleId=" + bundle + "&country=au")!
    static let limit = 256 * 1024
    private static let key = "CoinSnug.store.au.v1"

    private struct Listing: Codable {
        let bundleId: String
        let version: String
        let trackId: Int64
        var valid: Bool {
            bundleId == StorePolicy.bundle && trackId > 0 && StorePolicy.components(version) != nil
        }
    }

    private struct Response: Decodable {
        let resultCount: Int
        let results: [Listing]
    }

    private let installed: [Int]?
    private let defaults: UserDefaults

    init(version: String? = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
         defaults: UserDefaults = .standard) {
        installed = version.flatMap(Self.components)
        self.defaults = defaults
    }

    // Marketing versions have up to three numeric components. A missing
    // trailing component is zero. Reject malformed input, including signs.
    private static func components(_ value: String) -> [Int]? {
        guard (1...29).contains(value.utf8.count) else { return nil }
        let parts = value.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...3).contains(parts.count) else { return nil }
        var result = [0, 0, 0]
        for (index, part) in parts.enumerated() {
            guard (1...9).contains(part.utf8.count), part.utf8.allSatisfy({ (48...57).contains($0) }),
                  let number = Int(part) else { return nil }
            result[index] = number
        }
        return result == [0, 0, 0] ? nil : result
    }

    private var saved: Listing? {
        guard let data = defaults.data(forKey: Self.key),
              let entry = try? JSONDecoder().decode(Listing.self, from: data),
              entry.valid else { return nil }
        return entry
    }

    var updateURL: URL? {
        guard let entry = saved, let current = installed,
              let minimum = Self.components(entry.version),
              current.lexicographicallyPrecedes(minimum) else { return nil }
        // Never trust a URL in a provider response or one supplied by Flutter.
        return URL(string: "https://apps.apple.com/au/app/id" + String(entry.trackId))
    }

    /// Called on the main queue. A previously observed newer listing always
    /// wins, including after relaunch, lookup failure or a stale store result.
    func evaluate(_ data: Data?) -> Status {
        let fallback: Status = updateURL == nil ? .unavailable : .required
        guard let current = installed, let data = data, data.count <= Self.limit,
              let response = try? JSONDecoder().decode(Response.self, from: data),
              response.resultCount == response.results.count else { return fallback }
        let previous = saved
        if previous == nil && defaults.object(forKey: Self.key) != nil { return .unavailable }
        // The local review build can redeem this result once before first publication.
        if response.results.isEmpty && previous == nil { return .unlisted }
        guard response.results.count == 1, let entry = response.results.first, entry.valid,
              let version = Self.components(entry.version) else { return fallback }
        if let known = previous {
            guard entry.trackId == known.trackId, let minimum = Self.components(known.version),
                  !version.lexicographicallyPrecedes(minimum) else { return fallback }
        }
        guard let encoded = try? JSONEncoder().encode(entry) else { return fallback }
        defaults.set(encoded, forKey: Self.key)
        guard defaults.data(forKey: Self.key) == encoded else { return fallback }
        return current.lexicographicallyPrecedes(version) ? .required : .ok
    }
}

/// One use, no automatic redirects, cookies or cached answers. All mutable
/// state is accessed on the main queue, including URLSession delegate calls.
final class StoreLookup: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private var session: URLSession?
    private var completion: ((Data?) -> Void)?
    private var payload = Data()
    private var accepted = false

    func start(_ reply: @escaping (Data?) -> Void) {
        dispatchPrecondition(condition: .onQueue(.main))
        completion = reply
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.urlCredentialStorage = nil
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 7
        config.timeoutIntervalForResource = 10
        let client = URLSession(configuration: config, delegate: self, delegateQueue: .main)
        session = client
        client.dataTask(with: StorePolicy.lookupURL).resume()
        DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(10)) { [weak self] in self?.cancel() }
    }

    func cancel() { finish(nil) }

    private func finish(_ result: Data?) {
        dispatchPrecondition(condition: .onQueue(.main))
        let done = completion
        completion = nil
        session?.invalidateAndCancel()
        session = nil
        done?(result)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
        cancel()
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        guard completion != nil, !accepted, response.url == StorePolicy.lookupURL,
              let http = response as? HTTPURLResponse, http.statusCode == 200,
              response.expectedContentLength <= Int64(StorePolicy.limit) else {
            completionHandler(.cancel)
            cancel()
            return
        }
        accepted = true
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard completion != nil, accepted, data.count <= StorePolicy.limit - payload.count else {
            cancel()
            return
        }
        payload.append(data)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        finish(accepted && error == nil ? payload : nil)
    }
}
