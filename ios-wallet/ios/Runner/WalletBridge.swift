import Flutter
import LocalAuthentication
import UIKit

/// A timeout can retire a request, never authorise a reveal. A reply to
/// an older request cannot satisfy a new cover or unlock another scene.
struct LockFrameGate {
    private(set) var requiredFrame = false
    private var pending: UUID?

    mutating func cover() {
        requiredFrame = true
        pending = nil
    }

    mutating func begin() -> UUID? {
        guard requiredFrame, pending == nil else { return nil }
        let id = UUID()
        pending = id
        return id
    }

    mutating func finish(_ id: UUID, safe: Bool) -> Bool {
        guard pending == id else { return false }
        pending = nil
        if safe { requiredFrame = false }
        return true
    }
}

/// All session transitions and Flutter replies occur on the main queue.
/// Disk and Keychain work is ordered independently of the UI thread.
final class WalletBridge: NSObject {
    private final class Approval {
        var request: WalletRequest
        let walletID: UUID?
        let context = LAContext()
        let deadline = DispatchTime.now() + .seconds(58)
        let reply: FlutterResult
        var granted = false
        var started = false
        init(_ request: WalletRequest, walletID: UUID?, _ result: @escaping FlutterResult) {
            self.request = request
            self.walletID = walletID
            reply = result
            context.touchIDAuthenticationAllowableReuseDuration = 0
        }
    }

    private let queue = DispatchQueue(label: "com.coinsnug.bitcoin.store", qos: .userInitiated)
    private let camera = WalletCamera()
    private var channels: [String: FlutterMethodChannel] = [:]
    private var ready = false
    private var walletID: UUID?
    private var session: UUID?
    private var publicAddress: String?
    private var accountAddresses: [String: String]?
    private var historyReads: [String: Task<Void, Never>] = [:]
    private let storePolicy = StorePolicy()
    private var lookup: StoreLookup?
    private var storeGrant = StoreGrant()
    private var approval: Approval?
    private var generation: UInt64 = 0
    private var recentTokens = [String]()
    private var cover: UIView?
    private var lockFrame = LockFrameGate()
    private var needsLockFrame: Bool { lockFrame.requiredFrame }
    private var resuming = false
    private var hiddenByCapture = false

    init(messenger: FlutterBinaryMessenger) {
        super.init()
        for kind in ["local", "vault", "scan", "explorer", "lifecycle", "observations"] {
            let channel = FlutterMethodChannel(name: "com.coinsnug.bitcoin/" + kind, binaryMessenger: messenger)
            channel.setMethodCallHandler { [weak self] call, reply in
                guard let self = self else { reply(FlutterMethodNotImplemented); return }
                self.handle(kind, call, reply)
            }
            channels[kind] = channel
        }
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(inactive(_:)), name: UIScene.willDeactivateNotification, object: nil)
        for name in [UIScene.didActivateNotification, UIApplication.didBecomeActiveNotification,
                     UIApplication.protectedDataDidBecomeAvailableNotification] {
            center.addObserver(self, selector: #selector(resume(_:)), name: name, object: nil)
        }
        for name in [UIScene.didEnterBackgroundNotification, UIApplication.didEnterBackgroundNotification,
                     UIScene.didDisconnectNotification,
                     UIApplication.protectedDataWillBecomeUnavailableNotification] {
            center.addObserver(self, selector: #selector(background(_:)), name: name, object: nil)
        }
        center.addObserver(self, selector: #selector(recording(_:)), name: UIScreen.capturedDidChangeNotification, object: nil)
        center.addObserver(self, selector: #selector(screenshot(_:)), name: UIApplication.userDidTakeScreenshotNotification, object: nil)
        DispatchQueue.main.async { [weak self] in self?.updateCapture() }
    }

    private var foreground: Bool {
        UIApplication.shared.applicationState == .active &&
        UIApplication.shared.isProtectedDataAvailable && !UIScreen.main.isCaptured
    }

    #if (DEBUG || CS_SANDBOX_PROFILE) && os(iOS)
    // The sandbox receives only this decision, never a wallet identifier or address.
    var canOpenSandbox: Bool {
        ready && foreground && cover == nil && !needsLockFrame && approval == nil &&
            session != nil && session == walletID &&
            publicAddress != nil && storeGrant.permitsPayment()
    }
    #endif

    private func coverWindow(_ scene: UIScene?) {
        let windows = (scene as? UIWindowScene)?.windows ??
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap { $0.windows }
        guard let window = windows.first(where: { $0.isKeyWindow }) ?? windows.first else { return }
        let shield = cover ?? UIView()
        shield.frame = window.bounds
        shield.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        shield.backgroundColor = UIColor(red: 248/255, green: 249/255, blue: 253/255, alpha: 1)
        shield.accessibilityViewIsModal = true
        if shield.subviews.isEmpty {
            let mark = UIImageView(image: UIImage(named: "LaunchImage"))
            mark.contentMode = .scaleAspectFit
            // Match LaunchScreen.storyboard and the first Flutter frame on resume.
            mark.frame = CGRect(x: (window.bounds.width - 192)/2, y: (window.bounds.height - 42)/2,
                                width: 192, height: 42)
            mark.autoresizingMask = [.flexibleLeftMargin, .flexibleRightMargin, .flexibleTopMargin, .flexibleBottomMargin]
            shield.addSubview(mark)
        }
        window.addSubview(shield)
        cover = shield
    }

    @objc private func inactive(_ note: Notification) {
        coverWindow(note.object as? UIScene)
        if needsLockFrame { lockFrame.cover() }
        cancelHistoryReads()
    }

    @objc private func background(_ note: Notification) {
        coverWindow(note.object as? UIScene)
        lockFrame.cover()
        endSession()
    }

    @objc private func resume(_ note: Notification) {
        guard !resuming else { return }
        resuming = true
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.resuming = false
            self.updateCapture()
            guard self.foreground else { return }
            self.advanceApproval()
            if self.needsLockFrame { self.requestLockFrame() }
            else { self.reveal() }
        }
    }

    @objc private func recording(_ note: Notification) { updateCapture() }

    // iOS reports a screenshot after it has been taken. End any ongoing
    // reveal without cancelling other approvals or closing the wallet.
    @objc private func screenshot(_ note: Notification) {
        guard session != nil else { return }
        channels["lifecycle"]?.invokeMethod("hideRecoveryWords", arguments: nil)
        if let ticket = approval, ticket.request.action == .revealBackup {
            finish(ticket, "cancelled")
        }
    }

    private func updateCapture() {
        if UIScreen.main.isCaptured {
            coverWindow(nil)
            if !hiddenByCapture {
                hiddenByCapture = true
                lockFrame.cover()
                endSession()
                channels["lifecycle"]?.invokeMethod("lockForCapture", arguments: nil)
            }
        } else if hiddenByCapture {
            hiddenByCapture = false
            if foreground { requestLockFrame() }
        }
    }

    private func requestLockFrame() {
        guard foreground, let id = lockFrame.begin() else { return }
        // A suspended engine can lose an end-of-frame reply. Ask again,
        // keeping the native shield in place for the entire retry.
        DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(3)) { [weak self] in
            guard let self = self, self.lockFrame.finish(id, safe: false) else { return }
            self.requestLockFrame()
        }
        channels["lifecycle"]?.invokeMethod("showLock", arguments: nil) { [weak self] value in
            guard let self = self else { return }
            let safe = self.foreground && (value as? Bool) == true
            guard self.lockFrame.finish(id, safe: safe), self.foreground else { return }
            guard safe else {
                DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(250)) { [weak self] in
                    self?.requestLockFrame()
                }
                return
            }
            self.reveal()
        }
    }

    private func reveal() {
        guard foreground, !needsLockFrame else { return }
        cover?.removeFromSuperview()
        cover = nil
    }

    private func cancelHistoryReads() {
        for read in historyReads.values { read.cancel() }
        historyReads.removeAll()
    }

    private func endSession() {
        generation &+= 1
        cancelHistoryReads()
        accountAddresses = nil
        session = nil
        publicAddress = nil
        storeGrant = StoreGrant()
        let active = lookup
        lookup = nil
        active?.cancel()
        camera.stop()
        if let item = approval { finish(item, "cancelled") }
    }

    private static func store(_ context: LAContext? = nil) throws -> WalletArchive {
        let base = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                               appropriateFor: nil, create: true)
        return WalletArchive(root: base.appendingPathComponent("CoinSnug-v1", isDirectory: true),
                             keys: DeviceKeys(context: context))
    }

    private static var unavailable: FlutterError {
        FlutterError(code: "closed", message: nil, details: nil)
    }

    private func handle(_ kind: String, _ call: FlutterMethodCall, _ reply: @escaping FlutterResult) {
        dispatchPrecondition(condition: .onQueue(.main))
        let method = call.method
        if kind == "lifecycle" && method == "close" {
            endSession()
            reply(nil)
            return
        }
        if kind == "vault" && method == "cancel1120" {
            if let item = approval, call.arguments as? String == item.request.token { finish(item, "cancelled") }
            reply(nil)
            return
        }
        if kind == "scan" && method == "stop" {
            camera.stop()
            reply(nil)
            return
        }
        if kind == "local" && method == "checkStorage" {
            endSession()
            walletID = nil
            let expected = Bundle.main.object(forInfoDictionaryKey: "CoinSnugIdentifier") as? String
            ready = call.arguments == nil && expected?.isEmpty == false && Bundle.main.bundleIdentifier == expected &&
                UIApplication.shared.isProtectedDataAvailable && !UIScreen.main.isCaptured
            reply(ready ? "btc-mainnet-v1" : "blocked")
            return
        }
        guard ready else { reply(Self.unavailable); return }
        if kind == "vault" && method == "statusBTC" {
            guard foreground else { reply("interrupted"); return }
            guard call.arguments == nil && session == nil && approval == nil else { reply("busy"); return }
            var failure: NSError?
            let context = LAContext()
            let available = context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &failure)
            context.invalidate()
            if !available && failure?.code == LAError.Code.passcodeNotSet.rawValue {
                reply("passcode")
                return
            }
            let stamp = generation
            queue.async {
                do {
                    let id = try Self.store().status()
                    DispatchQueue.main.async {
                        guard self.generation == stamp && self.foreground else { reply("interrupted"); return }
                        self.walletID = id
                        reply(id == nil ? "empty" : "stored")
                    }
                } catch { DispatchQueue.main.async { reply("unavailable") } }
            }
            return
        }
        guard foreground else { reply(Self.unavailable); return }
        switch kind {
        case "vault":
            authorize(call, reply)
        case "local":
            local(call, reply)
        case "observations":
            guard approval == nil, let id = session, id == walletID,
                  let address = publicAddress, storeGrant.permitsPayment() else {
                reply(Self.unavailable)
                return
            }
            let stamp = generation
            let current = { [weak self] () -> Bool in
                guard let self = self else { return false }
                return self.generation == stamp && self.foreground && self.approval == nil &&
                    self.walletID == id && self.session == id && self.publicAddress == address &&
                    self.storeGrant.permitsPayment()
            }
            if method == "bindAccounts" {
                // Bind the foreground history addresses once per authenticated visit.
                guard let accounts = ActivityAccounts.parse(call.arguments),
                      accountAddresses == nil || accountAddresses == accounts else {
                    reply(Self.unavailable)
                    return
                }
                accountAddresses = accounts
                reply(true)
                return
            }
            if method == "ethereumIndexSlot" {
                // Custom tokens share the same Routescan allowance as ETH and
                // USDT. This bridge only paces starts or records a cooldown.
                // No endpoint, provider response or transaction crosses it.
                guard let args = call.arguments as? [Any], args.count == 2,
                      let owner = args[0] as? String, accountAddresses?["ETH"] == owner,
                      let delay = args[1] as? NSNumber, String(cString: delay.objCType) != "c",
                      let seconds = Int(delay.stringValue), (0...3600).contains(seconds),
                      historyReads.count < 16 else {
                    reply(Self.unavailable)
                    return
                }
                let key = "token-" + UUID().uuidString
                historyReads[key] = Task { @MainActor [weak self] in
                    defer { self?.historyReads[key] = nil }
                    guard !Task.isCancelled, current() else { reply(Self.unavailable); return }
                    if seconds == 0 {
                        do { try await EthereumIndexQuota.shared.reserve() }
                        catch { reply(Self.unavailable); return }
                    } else {
                        await EthereumIndexQuota.shared.pause(seconds)
                    }
                    guard !Task.isCancelled, current(), self?.accountAddresses?["ETH"] == owner
                    else { reply(Self.unavailable); return }
                    reply(true)
                }
                return
            }
            if method == "history" {
                guard let accounts = accountAddresses,
                      let request = ActivityAccounts.history(call.arguments, accounts: accounts) else {
                    reply(Self.unavailable)
                    return
                }
                let network = request.network
                historyReads[network]?.cancel()
                historyReads[network] = Task { @MainActor [weak self] in
                    guard !Task.isCancelled, current() else { reply(Self.unavailable); return }
                    let page = try? await ChainHistory.read(network: network, address: request.address,
                                                            cursor: request.cursor)
                    guard !Task.isCancelled, let self = self else { reply(Self.unavailable); return }
                    self.historyReads[network] = nil
                    guard current(), self.accountAddresses == accounts, let page = page else {
                        reply(Self.unavailable)
                        return
                    }
                    reply(page.wire)
                }
                return
            }
            reply(FlutterMethodNotImplemented)
        case "scan":
            guard session != nil && approval == nil else { reply(Self.unavailable); return }
            camera.handle(call, result: reply)
        case "explorer":
            guard session != nil, approval == nil,
                  let url = WalletRequest.externalURL(method, argument: call.arguments) else { reply(false); return }
            UIApplication.shared.open(url, options: [:]) { ok in reply(ok) }
        default:
            reply(FlutterMethodNotImplemented)
        }
    }

    private func local(_ call: FlutterMethodCall, _ reply: @escaping FlutterResult) {
        let method = call.method
        let args = call.arguments
        let probe = method == "pending" && args == nil
        guard let id = walletID, probe || session == id else { reply(Self.unavailable); return }
        if method == "checkForUpdate" {
            guard args == nil, lookup == nil, approval == nil else { reply("unavailable"); return }
            cancelHistoryReads()
            storeGrant = StoreGrant()
            // If an update is already known to be required there is no
            // reason to contact the store again on this installation.
            guard storePolicy.updateURL == nil else { reply("required"); return }
            let stamp = generation
            let request = StoreLookup()
            lookup = request
            request.start { [weak self, weak request] data in
                guard let self = self, let request = request, self.lookup === request else {
                    reply("unavailable")
                    return
                }
                self.lookup = nil
                guard self.generation == stamp, self.session == id, self.foreground, self.approval == nil else {
                    reply("unavailable")
                    return
                }
                let status = self.storePolicy.evaluate(data)
                self.storeGrant.record(status)
                reply(status.rawValue)
            }
            return
        }
        if method == "allowUnlisted" {
            guard args == nil, lookup == nil, approval == nil else { reply(false); return }
            reply(storeGrant.allowUnlisted())
            return
        }
        if method == "openUpdate" {
            guard args == nil, lookup == nil, approval == nil,
                  let url = storePolicy.updateURL else { reply(false); return }
            UIApplication.shared.open(url, options: [:]) { ok in reply(ok) }
            return
        }
        if method == "preferences" {
            let defaults = UserDefaults.standard
            reply(WalletState.preferenceBits(display: defaults.object(forKey: "displayOptions"),
                                             currency: defaults.object(forKey: "fiatCurrency")))
            return
        }
        if method == "setPreferences" {
            guard let next = WalletState.splitPreferences(args) else { reply(false); return }
            let defaults = UserDefaults.standard
            defaults.set(next.display, forKey: "displayOptions")
            defaults.set(next.currency, forKey: "fiatCurrency")
            reply(true)
            return
        }
        let stamp = generation
        queue.async {
            do {
                let value = try Self.store().local(id, method: method, args: args) {
                    DispatchQueue.main.sync { self.generation == stamp && self.foreground && self.session == id }
                }
                DispatchQueue.main.async {
                    guard self.generation == stamp && self.foreground else { reply(Self.unavailable); return }
                    // Only the authenticated address that passed the encrypted
                    // state's owner check can enable history or sandbox access.
                    if method == "pending", self.session == id, let address = args as? String,
                       ActivityAccounts.validOwner(address) { self.publicAddress = address }
                    reply(value)
                }
            } catch { DispatchQueue.main.async { reply(Self.unavailable) } }
        }
    }

    private func permits(_ action: WalletRequest.Action) -> Bool {
        guard foreground else { return false }
        if action == .revealBackup && (needsLockFrame || hiddenByCapture) { return false }
        return action.permits(walletID: walletID, session: session,
                              ownerBound: publicAddress != nil, storeGrant: storeGrant)
    }

    private func validApproval(_ ticket: Approval) -> Bool {
        approval === ticket && ticket.walletID == walletID && DispatchTime.now() < ticket.deadline &&
            permits(ticket.request.action)
    }

    private func authorize(_ call: FlutterMethodCall, _ reply: @escaping FlutterResult) {
        guard approval == nil else { reply("busy"); return }
        let request: WalletRequest?
        if let fields = call.arguments as? [Any], fields.count == 2 {
            if call.method == "saveBTC", let payload = fields[1] as? FlutterStandardTypedData {
                request = WalletRequest(call.method, token: fields[0] as? String, input: payload.data)
            } else if call.method == "deleteBTC", let text = fields[1] as? String {
                request = WalletRequest(call.method, token: fields[0] as? String, confirmation: text)
            } else { request = nil }
        } else {
            request = WalletRequest(call.method, token: call.arguments as? String)
        }
        guard let request = request, !recentTokens.contains(request.token),
              permits(request.action) else { reply("blocked"); return }
        recentTokens.append(request.token)
        if recentTokens.count > 128 { recentTokens.removeFirst() }
        let ticket = Approval(request, walletID: walletID, reply)
        cancelHistoryReads()
        approval = ticket
        guard ticket.context.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil)
        else { finish(ticket, "passcode"); return }
        DispatchQueue.main.asyncAfter(deadline: ticket.deadline) { [weak self, weak ticket] in
            if let ticket = ticket { self?.finish(ticket, "cancelled") }
        }
        ticket.context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: request.action.reason) {
            [weak self, weak ticket] accepted, _ in
            DispatchQueue.main.async {
                guard let self = self, let ticket = ticket, self.approval === ticket else { return }
                guard accepted else { self.finish(ticket, "cancelled"); return }
                ticket.granted = true
                self.advanceApproval()
            }
        }
    }

    // Face ID can reply before the scene returns. Never hand a secret to
    // Dart in an inactive scene or reuse one approval for another request.
    private func advanceApproval() {
        guard let ticket = approval, ticket.granted, !ticket.started, foreground else { return }
        guard validApproval(ticket) else { finish(ticket, "cancelled"); return }
        ticket.started = true
        ticket.context.interactionNotAllowed = true
        let action = ticket.request.action
        let id = ticket.walletID
        let input = ticket.request.input
        queue.async {
            let valid = {
                DispatchQueue.main.sync { self.validApproval(ticket) }
            }
            do {
                guard valid() else { throw VaultFailure.cancelled }
                let archive = try Self.store(ticket.context)
                let record: UUID
                let secret: Data?
                switch action {
                case .create:
                    guard let data = input else { throw VaultFailure.invalid }
                    record = try archive.create(data, valid: valid)
                    secret = try archive.open(record)
                case .open, .revealBackup, .payment, .eth, .sol, .bnb, .xrp, .usdt, .custom, .trust, .cancelETH, .cancelBNB, .returnBTC:
                    guard let current = id else { throw VaultFailure.invalid }
                    record = current
                    secret = try archive.open(current)
                case .delete:
                    guard let current = id else { throw VaultFailure.invalid }
                    record = current
                    try archive.delete(current, valid: valid)
                    secret = nil
                }
                DispatchQueue.main.async {
                    guard self.approval === ticket else { return }
                    guard self.validApproval(ticket) else {
                        self.finish(ticket, "cancelled")
                        return
                    }
                    if let bytes = secret {
                        if action == .create || action == .open {
                            self.publicAddress = nil
                            self.accountAddresses = nil
                            self.walletID = record
                            self.session = record
                        }
                        self.finish(ticket, [action.rawValue, ticket.request.token, FlutterStandardTypedData(bytes: bytes)])
                    } else {
                        self.walletID = nil
                        self.session = nil
                        self.finish(ticket, "deleted")
                    }
                }
            } catch {
                let status: String
                switch error {
                case VaultFailure.pending: status = "pending"
                case VaultFailure.cancelled: status = "cancelled"
                default: status = "unavailable"
                }
                DispatchQueue.main.async { self.finish(ticket, status) }
            }
        }
    }

    private func finish(_ ticket: Approval, _ value: Any) {
        guard approval === ticket else { return }
        approval = nil
        ticket.context.invalidate()
        ticket.request.clear()
        // A timeout during the atomic delete may have already committed.
        // Let the next status read resolve it without claiming the wallet survived.
        if ticket.started, ticket.request.action == .delete, value as? String == "cancelled" {
            ticket.reply("unavailable")
        } else {
            ticket.reply(value)
        }
    }
}
