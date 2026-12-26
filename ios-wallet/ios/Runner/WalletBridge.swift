import Flutter
import LocalAuthentication
import UIKit

/// All session transitions and Flutter replies occur on the main queue.
/// Disk and Keychain work is ordered independently of the UI thread.
final class WalletBridge: NSObject {
    private final class Approval {
        var request: WalletRequest
        let context = LAContext()
        let deadline = DispatchTime.now() + .seconds(58)
        let reply: FlutterResult
        var granted = false
        var started = false
        init(_ request: WalletRequest, _ result: @escaping FlutterResult) {
            self.request = request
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
    private var recentTip: (height: Int, expires: DispatchTime)?
    private var usingReviewListing = false
    private var changingNotifications = false
    private let alerts = WatchNotifications.shared
    private let storePolicy = StorePolicy()
    private var lookup: StoreLookup?
    private var storeGrant = StoreGrant()
    private var approval: Approval?
    private var generation: UInt64 = 0
    private var recentTokens = [String]()
    private var cover: UIView?
    private var needsLockFrame = false
    private var resuming = false
    private var requestingFrame = false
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
        DispatchQueue.main.async { [weak self] in self?.updateCapture() }
    }

    private var foreground: Bool {
        UIApplication.shared.applicationState == .active &&
        UIApplication.shared.isProtectedDataAvailable && !UIScreen.main.isCaptured
    }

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
    }

    @objc private func background(_ note: Notification) {
        coverWindow(note.object as? UIScene)
        needsLockFrame = true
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

    private func updateCapture() {
        if UIScreen.main.isCaptured {
            coverWindow(nil)
            if !hiddenByCapture {
                hiddenByCapture = true
                needsLockFrame = true
                endSession()
                channels["lifecycle"]?.invokeMethod("lockForCapture", arguments: nil)
            }
        } else if hiddenByCapture {
            hiddenByCapture = false
            if foreground { requestLockFrame() }
        }
    }

    private func requestLockFrame() {
        guard foreground && needsLockFrame && !requestingFrame else { return }
        requestingFrame = true
        channels["lifecycle"]?.invokeMethod("showLock", arguments: nil) { [weak self] value in
            guard let self = self else { return }
            self.requestingFrame = false
            guard self.foreground else { return }
            guard value as? Bool == true else {
                DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(250)) { [weak self] in
                    self?.requestLockFrame()
                }
                return
            }
            self.needsLockFrame = false
            self.reveal()
        }
    }

    private func reveal() {
        guard foreground, !needsLockFrame else { return }
        cover?.removeFromSuperview()
        cover = nil
    }

    private func endSession() {
        generation &+= 1
        session = nil
        publicAddress = nil
        recentTip = nil
        changingNotifications = false
        usingReviewListing = false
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
            if method == "tip", let height = call.arguments as? Int, (840000...9999999).contains(height) {
                recentTip = (height, .now() + .seconds(90))
                reply(alerts.enrolled(owner: id, address: address))
                return
            }
            guard method == "observe", let snapshot = WatchSnapshot.foreground(call.arguments),
                  snapshot.height == recentTip?.height else {
                reply(Self.unavailable)
                return
            }
            alerts.observe(snapshot, owner: id, address: address)
            reply(nil)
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
        if ["notificationSettings", "setNotificationSettings", "openNotificationSettings"].contains(method) {
            guard session == id, approval == nil, !changingNotifications,
                  let address = publicAddress else { reply(Self.unavailable); return }
            if method == "openNotificationSettings" {
                guard args == nil, let url = URL(string: UIApplication.openSettingsURLString) else {
                    reply(false)
                    return
                }
                UIApplication.shared.open(url, options: [:]) { ok in reply(ok) }
                return
            }
            var next: WatchOptions?
            if method == "setNotificationSettings" {
                guard let value = WatchOptions.parse(args) else { reply(Self.unavailable); return }
                next = value
            } else if args != nil { reply(Self.unavailable); return }
            let stamp = generation
            let needsConnection = next?.enabled == true
            // A delayed iOS answer must not enrol the address after Flutter's
            // 60-second permission request has timed out.
            let deadline = DispatchTime.now() + .seconds(58)
            changingNotifications = true
            let active = { [weak self] () -> Bool in
                guard let self = self else { return false }
                return self.generation == stamp && DispatchTime.now() < deadline &&
                    self.foreground && self.session == id &&
                    self.publicAddress == address && self.approval == nil &&
                    (!needsConnection || self.storeGrant.permitsPayment())
            }
            let tip = recentTip.flatMap { DispatchTime.now() < $0.expires ? $0.height : nil }
            alerts.settings(owner: id, address: address, change: next, tip: tip,
                            review: usingReviewListing, valid: active) { [weak self] result in
                if let self = self, self.generation == stamp { self.changingNotifications = false }
                guard active(), let values = result else { reply(Self.unavailable); return }
                reply(values)
            }
            return
        }
        if method == "checkForUpdate" {
            guard args == nil, lookup == nil, approval == nil else { reply("unavailable"); return }
            storeGrant = StoreGrant()
            usingReviewListing = false
            alerts.pause()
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
                if status == .ok, let address = self.publicAddress {
                    self.alerts.online(owner: id, address: address, review: false)
                }
                reply(status.rawValue)
            }
            return
        }
        if method == "allowUnlisted" {
            guard args == nil, lookup == nil, approval == nil else { reply(false); return }
            let allowed = storeGrant.allowUnlisted()
            if allowed, let address = publicAddress {
                usingReviewListing = true
                alerts.online(owner: id, address: address, review: true)
            }
            reply(allowed)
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
                    // state's owner check can ever be enrolled for alerts.
                    if method == "pending", self.session == id, let address = args as? String,
                       WatchReader.validAddress(address) { self.publicAddress = address }
                    reply(value)
                }
            } catch { DispatchQueue.main.async { reply(Self.unavailable) } }
        }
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
              (request.action == .create) == (walletID == nil),
              request.action != .payment || storeGrant.permitsPayment(),
              (request.action == .payment) == (session != nil) else { reply("blocked"); return }
        recentTokens.append(request.token)
        if recentTokens.count > 128 { recentTokens.removeFirst() }
        let ticket = Approval(request, reply)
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
        guard DispatchTime.now() < ticket.deadline else { finish(ticket, "cancelled"); return }
        ticket.started = true
        ticket.context.interactionNotAllowed = true
        let action = ticket.request.action
        let id = walletID
        if action == .delete || action == .create {
            // Clear the public subscription before a destructive commit so a
            // crash, background transition or timeout cannot leave it active.
            do { try alerts.erase() } catch { finish(ticket, "unavailable"); return }
        }
        let input = ticket.request.input
        queue.async {
            let valid = {
                DispatchQueue.main.sync {
                    self.approval === ticket && self.foreground && DispatchTime.now() < ticket.deadline &&
                        (action != .payment || self.storeGrant.permitsPayment())
                }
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
                case .open, .payment:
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
                    guard self.foreground, DispatchTime.now() < ticket.deadline,
                          action != .payment || self.storeGrant.permitsPayment() else {
                        self.finish(ticket, "cancelled")
                        return
                    }
                    if let bytes = secret {
                        if action != .payment {
                            self.alerts.pause()
                            self.publicAddress = nil
                            self.recentTip = nil
                            self.usingReviewListing = false
                        }
                        self.walletID = record
                        self.session = record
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
