import AVFoundation
import Flutter
import UIKit

/// The method channel and lifecycle hooks call this object on the main queue.
/// All camera work is on private queues. A stopped run can never return an address.
final class WalletCamera {
    private let sessions = DispatchQueue(label: "com.coinsnug.bitcoin.capture", qos: .userInitiated)
    private var capture: QRStream?
    private var permitReply: FlutterResult?
    private var generation: UInt = 0

    func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        dispatchPrecondition(condition: .onQueue(.main))
        if call.method == "stop" {
            stop()
            result(nil)
            return
        }
        guard call.arguments == nil, UIApplication.shared.applicationState == .active else {
            result(Self.unavailable)
            return
        }
        switch call.method {
        case "permit":
            permit(result)
        case "start":
            guard permitReply == nil, AVCaptureDevice.authorizationStatus(for: .video) == .authorized else {
                result("permission")
                return
            }
            stop()
            let stream = QRStream()
            capture = stream
            sessions.async {
                let ready = stream.start()
                DispatchQueue.main.async { [weak self] in
                    guard let self = self, self.capture === stream else {
                        result(Self.unavailable)
                        return
                    }
                    guard ready, UIApplication.shared.applicationState == .active else {
                        self.stop()
                        result(Self.unavailable)
                        return
                    }
                    result("ok")
                }
            }
            // Bound camera use independently of Flutter's polling loop.
            DispatchQueue.main.asyncAfter(deadline: .now() + 50) { [weak self, weak stream] in
                if let stream = stream, self?.capture === stream { self?.stop() }
            }
        case "frame":
            guard let stream = capture else {
                result(Self.unavailable)
                return
            }
            sessions.async {
                stream.read { frame in
                    DispatchQueue.main.async { [weak self] in
                        guard let self = self, self.capture === stream else {
                            result(nil)
                            return
                        }
                        guard UIApplication.shared.applicationState == .active else {
                            self.stop()
                            result(Self.unavailable)
                            return
                        }
                        switch frame {
                        case .code(let text):
                            self.stop()
                            result(text)
                        case .image(let data):
                            result(FlutterStandardTypedData(bytes: data))
                        case .waiting:
                            result(nil)
                        case .failed:
                            self.stop()
                            result(Self.unavailable)
                        }
                    }
                }
            }
        default:
            result(FlutterMethodNotImplemented)
        }
    }

    func stop() {
        dispatchPrecondition(condition: .onQueue(.main))
        generation &+= 1
        let pending = permitReply
        permitReply = nil
        if let old = capture {
            capture = nil
            old.cancel()
            sessions.async { old.close() }
        }
        pending?(false)
    }

    private static var unavailable: FlutterError {
        FlutterError(code: "camera", message: nil, details: nil)
    }

    private func permit(_ result: @escaping FlutterResult) {
        guard permitReply == nil, capture == nil else { result(false); return }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            result(true)
        case .notDetermined:
            let token = generation
            permitReply = result
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async { [weak self] in
                    guard let self = self, self.generation == token else { return }
                    let reply = self.permitReply
                    self.permitReply = nil
                    reply?(granted)
                }
            }
        default:
            result(false)
        }
    }
}

/// One stream per scan. No file, microphone, network, or photo-library access.
private final class QRStream: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate,
    AVCaptureMetadataOutputObjectsDelegate {
    enum Frame {
        case waiting, failed
        case image(Data)
        case code(String)
    }

    // Session configuration, status and shutdown run serially off the UI thread.
    private var session: AVCaptureSession?
    private let lock = NSLock()
    private var cancelled = false
    private var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    // Delegate callbacks and polling share this queue. Hold at most one preview.
    private let frames = DispatchQueue(label: "com.coinsnug.bitcoin.frames", qos: .userInitiated)
    private var preview: Data?
    private var code: String?
    private var failed = false

    func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()
        frames.async { [self] in
            preview = nil
            code = nil
        }
    }

    func start() -> Bool {
        guard !isCancelled,
              AVCaptureDevice.authorizationStatus(for: .video) == .authorized,
              let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
              let input = try? AVCaptureDeviceInput(device: camera) else { return false }

        let graph = AVCaptureSession()
        guard graph.canAddInput(input) else { return false }
        graph.addInput(input)
        guard graph.canSetSessionPreset(.vga640x480) else { return false }
        graph.sessionPreset = .vga640x480

        let video = AVCaptureVideoDataOutput()
        video.alwaysDiscardsLateVideoFrames = true
        guard graph.canAddOutput(video) else { return false }
        graph.addOutput(video)
        let accepted: [OSType] = [kCVPixelFormatType_420YpCbCr8BiPlanarFullRange,
                                  kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange]
        guard let format = accepted.first(where: { video.availableVideoPixelFormatTypes.contains($0) }),
              let connection = video.connection(with: .video) else { return false }
        video.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: format]
        if connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = false
        }
        // The app supports portrait only. Keep the rear sensor in native
        // landscape-right orientation and let Flutter rotate it once.
        if #available(iOS 17.0, *) {
            guard connection.isVideoRotationAngleSupported(0) else { return false }
            connection.videoRotationAngle = 0
        } else {
            guard connection.isVideoOrientationSupported else { return false }
            connection.videoOrientation = .landscapeRight
        }

        let metadata = AVCaptureMetadataOutput()
        guard graph.canAddOutput(metadata) else { return false }
        graph.addOutput(metadata)
        guard metadata.availableMetadataObjectTypes.contains(.qr), !isCancelled else { return false }
        metadata.metadataObjectTypes = [.qr]
        metadata.setMetadataObjectsDelegate(self, queue: frames)
        video.setSampleBufferDelegate(self, queue: frames)
        session = graph
        guard !isCancelled else { return false }
        graph.startRunning()
        return !isCancelled && graph.isRunning && !graph.isInterrupted
    }

    func close() {
        guard let graph = session else { return }
        for output in graph.outputs {
            (output as? AVCaptureVideoDataOutput)?.setSampleBufferDelegate(nil, queue: nil)
            (output as? AVCaptureMetadataOutput)?.setMetadataObjectsDelegate(nil, queue: nil)
        }
        graph.stopRunning()
        session = nil
    }

    func read(completion: @escaping (Frame) -> Void) {
        guard let graph = session, !isCancelled, graph.isRunning, !graph.isInterrupted else {
            completion(.failed)
            return
        }
        frames.async { [self] in
            if isCancelled || failed {
                completion(.failed)
            } else if let text = code {
                completion(.code(text))
            } else if let data = preview {
                preview = nil
                completion(.image(data))
            } else {
                completion(.waiting)
            }
        }
    }

    func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput objects: [AVMetadataObject],
                        from connection: AVCaptureConnection) {
        guard !isCancelled, !objects.isEmpty else { return }
        // Reject ambiguous scans, even if a different code appears between polls.
        // Dart performs the Bitcoin network, address, checksum and URI checks.
        guard objects.count == 1,
              let object = objects.first as? AVMetadataMachineReadableCodeObject,
              object.type == .qr, let text = object.stringValue, !text.isEmpty,
              text.utf8.count <= 136, text.utf8.allSatisfy({ (33...126).contains($0) }),
              code == nil || code == text else {
            code = ""
            return
        }
        code = text
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        guard !isCancelled, !failed, preview == nil, code == nil else { return }
        guard let image = CMSampleBufferGetImageBuffer(sampleBuffer),
              CVPixelBufferGetPlaneCount(image) == 2,
              CVPixelBufferLockBaseAddress(image, .readOnly) == kCVReturnSuccess else {
            failed = true
            return
        }
        defer { CVPixelBufferUnlockBaseAddress(image, .readOnly) }
        let w = CVPixelBufferGetWidthOfPlane(image, 0)
        let h = CVPixelBufferGetHeightOfPlane(image, 0)
        let stride = CVPixelBufferGetBytesPerRowOfPlane(image, 0)
        guard (32...1280).contains(w), (32...1280).contains(h), w * h <= 921600,
              stride >= w, let plane = CVPixelBufferGetBaseAddressOfPlane(image, 0) else {
            failed = true
            return
        }
        // CoinSnug's Flutter wire format is [big-endian width, height, turns, luma].
        var data = Data(count: 5 + w * h)
        data.withUnsafeMutableBytes { (bytes: UnsafeMutableRawBufferPointer) in
            guard let base = bytes.baseAddress else { return }
            bytes[0] = UInt8(w >> 8)
            bytes[1] = UInt8(w & 255)
            bytes[2] = UInt8(h >> 8)
            bytes[3] = UInt8(h & 255)
            bytes[4] = 1
            for y in 0..<h {
                base.advanced(by: 5 + w * y).copyMemory(from: plane.advanced(by: stride * y), byteCount: w)
            }
        }
        preview = data
    }
}
