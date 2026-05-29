import Foundation
import Network

class VNCConnection {
    let host: String
    let port: UInt16
    let password: String

    var onFramebufferUpdate: ((_ framebuffer: UnsafeMutablePointer<UInt8>, _ width: Int, _ height: Int) -> Void)?
    var onDisconnect: ((_ reason: String) -> Void)?
    var onConnected: ((_ width: Int, _ height: Int, _ name: String) -> Void)?
    var onBell: (() -> Void)?
    var onClipboard: ((_ text: String) -> Void)?

    private var connection: NWConnection?
    private var buffer = Data()
    private(set) var fbWidth: Int = 0
    private(set) var fbHeight: Int = 0
    private(set) var serverName: String = ""
    private var framebuffer: UnsafeMutablePointer<UInt8>?
    private var isConnected = false
    private let queue = DispatchQueue(label: "vnc.connection", qos: .userInteractive)

    init(host: String, port: UInt16, password: String) {
        self.host = host
        self.port = port
        self.password = password
    }

    deinit {
        framebuffer?.deallocate()
    }

    func connect() {
        let endpoint = NWEndpoint.hostPort(
            host: NWEndpoint.Host(host),
            port: NWEndpoint.Port(rawValue: port)!
        )
        let params = NWParameters.tcp
        connection = NWConnection(to: endpoint, using: params)

        connection?.stateUpdateHandler = { [weak self] state in
            switch state {
            case .ready:
                self?.readProtocolVersion()
            case .failed(let error):
                self?.disconnect("Connection failed: \(error.localizedDescription)")
            case .cancelled:
                self?.disconnect("Connection cancelled.")
            default:
                break
            }
        }

        connection?.start(queue: queue)
    }

    func disconnect(_ reason: String = "Disconnected") {
        guard isConnected || connection != nil else { return }
        isConnected = false
        connection?.cancel()
        connection = nil
        onDisconnect?(reason)
    }

    // MARK: - Protocol Handshake

    private func readProtocolVersion() {
        readExact(count: 12) { [weak self] data in
            guard let self = self else { return }
            guard let versionStr = String(data: data, encoding: .ascii),
                  versionStr.hasPrefix("RFB ") else {
                self.disconnect("Invalid server protocol version.")
                return
            }
            // Respond with RFB 003.008
            let response = "RFB 003.008\n"
            self.send(Data(response.utf8)) {
                self.readSecurityTypes()
            }
        }
    }

    private func readSecurityTypes() {
        readExact(count: 1) { [weak self] data in
            guard let self = self else { return }
            let numTypes = Int(data[0])
            if numTypes == 0 {
                self.readFailureReason()
                return
            }
            self.readExact(count: numTypes) { types in
                if types.contains(RFBSecurityType.none.rawValue) {
                    self.send(Data([RFBSecurityType.none.rawValue])) {
                        self.readSecurityResult()
                    }
                } else if types.contains(RFBSecurityType.vncAuthentication.rawValue) {
                    self.send(Data([RFBSecurityType.vncAuthentication.rawValue])) {
                        self.performVNCAuth()
                    }
                } else {
                    self.disconnect("No supported security type.")
                }
            }
        }
    }

    private func performVNCAuth() {
        readExact(count: 16) { [weak self] challenge in
            guard let self = self else { return }
            let response = VNCAuth.encrypt(challenge: challenge, password: self.password)
            self.send(response) {
                self.readSecurityResult()
            }
        }
    }

    private func readSecurityResult() {
        readExact(count: 4) { [weak self] data in
            guard let self = self else { return }
            let result = data.readUInt32(at: 0)
            if result == 0 {
                self.sendClientInit()
            } else {
                self.readFailureReason()
            }
        }
    }

    private func readFailureReason() {
        readExact(count: 4) { [weak self] data in
            guard let self = self else { return }
            let len = Int(data.readUInt32(at: 0))
            self.readExact(count: len) { msgData in
                let msg = String(data: msgData, encoding: .utf8) ?? "Unknown error"
                self.disconnect("Auth failed: \(msg)")
            }
        }
    }

    private func sendClientInit() {
        // shared flag = 1 (allow other clients)
        send(Data([1])) { [weak self] in
            self?.readServerInit()
        }
    }

    private func readServerInit() {
        readExact(count: 24) { [weak self] data in
            guard let self = self else { return }
            self.fbWidth = Int(data.readUInt16(at: 0))
            self.fbHeight = Int(data.readUInt16(at: 2))
            // bytes 4-19: server pixel format (we'll set our own)
            let nameLen = Int(data.readUInt32(at: 20))

            self.readExact(count: nameLen) { nameData in
                self.serverName = String(data: nameData, encoding: .utf8) ?? "VNC Server"
                self.allocateFramebuffer()
                self.isConnected = true
                self.sendPixelFormat()
                self.sendEncodings()

                DispatchQueue.main.async {
                    self.onConnected?(self.fbWidth, self.fbHeight, self.serverName)
                }

                self.requestFullUpdate()
                self.readServerMessage()
            }
        }
    }

    private func allocateFramebuffer() {
        framebuffer?.deallocate()
        let size = fbWidth * fbHeight * 4
        framebuffer = UnsafeMutablePointer<UInt8>.allocate(capacity: size)
        framebuffer?.initialize(repeating: 0, count: size)
    }

    // MARK: - Client Messages

    private func sendPixelFormat() {
        var msg = Data()
        msg.append(RFBClientMessage.setPixelFormat.rawValue)
        msg.append(contentsOf: [0, 0, 0]) // padding
        msg.append(PixelFormat().toBytes())
        send(msg)
    }

    private func sendEncodings() {
        let encodings: [Int32] = [
            RFBEncoding.copyRect.rawValue,
            RFBEncoding.raw.rawValue,
            RFBEncoding.desktopSize.rawValue,
        ]
        var msg = Data()
        msg.append(RFBClientMessage.setEncodings.rawValue)
        msg.append(0) // padding
        msg.appendUInt16(UInt16(encodings.count))
        for enc in encodings {
            msg.appendInt32(enc)
        }
        send(msg)
    }

    func requestFullUpdate() {
        requestUpdate(incremental: false, x: 0, y: 0, width: UInt16(fbWidth), height: UInt16(fbHeight))
    }

    func requestUpdate(incremental: Bool, x: UInt16, y: UInt16, width: UInt16, height: UInt16) {
        var msg = Data()
        msg.append(RFBClientMessage.framebufferUpdateRequest.rawValue)
        msg.append(incremental ? 1 : 0)
        msg.appendUInt16(x)
        msg.appendUInt16(y)
        msg.appendUInt16(width)
        msg.appendUInt16(height)
        send(msg)
    }

    func sendKeyEvent(down: Bool, key: UInt32) {
        guard isConnected else { return }
        var msg = Data()
        msg.append(RFBClientMessage.keyEvent.rawValue)
        msg.append(down ? 1 : 0)
        msg.append(contentsOf: [0, 0]) // padding
        msg.appendUInt32(key)
        send(msg)
    }

    func sendPointerEvent(buttonMask: UInt8, x: UInt16, y: UInt16) {
        guard isConnected else { return }
        var msg = Data()
        msg.append(RFBClientMessage.pointerEvent.rawValue)
        msg.append(buttonMask)
        msg.appendUInt16(x)
        msg.appendUInt16(y)
        send(msg)
    }

    func sendClipboard(_ text: String) {
        guard isConnected else { return }
        let textData = Data(text.utf8)
        var msg = Data()
        msg.append(RFBClientMessage.clientCutText.rawValue)
        msg.append(contentsOf: [0, 0, 0]) // padding
        msg.appendUInt32(UInt32(textData.count))
        msg.append(textData)
        send(msg)
    }

    // MARK: - Server Messages

    private func readServerMessage() {
        readExact(count: 1) { [weak self] data in
            guard let self = self, self.isConnected else { return }
            guard let msgType = RFBServerMessage(rawValue: data[0]) else {
                // Skip unknown message type
                self.readServerMessage()
                return
            }

            switch msgType {
            case .framebufferUpdate:
                self.handleFramebufferUpdate()
            case .setColourMapEntries:
                self.handleColourMapEntries()
            case .bell:
                DispatchQueue.main.async { self.onBell?() }
                self.readServerMessage()
            case .serverCutText:
                self.handleServerCutText()
            }
        }
    }

    private func handleFramebufferUpdate() {
        readExact(count: 3) { [weak self] data in
            guard let self = self else { return }
            let numRects = Int(data.readUInt16(at: 1))
            self.readRectangle(remaining: numRects)
        }
    }

    private func readRectangle(remaining: Int) {
        guard remaining > 0 else {
            // All rects processed, notify UI and request incremental update
            if let fb = framebuffer {
                DispatchQueue.main.async {
                    self.onFramebufferUpdate?(fb, self.fbWidth, self.fbHeight)
                }
            }
            requestUpdate(incremental: true, x: 0, y: 0, width: UInt16(fbWidth), height: UInt16(fbHeight))
            readServerMessage()
            return
        }

        readExact(count: 12) { [weak self] header in
            guard let self = self else { return }
            let rect = RFBRect(
                x: header.readUInt16(at: 0),
                y: header.readUInt16(at: 2),
                width: header.readUInt16(at: 4),
                height: header.readUInt16(at: 6),
                encoding: header.readInt32(at: 8)
            )

            switch rect.encoding {
            case RFBEncoding.raw.rawValue:
                self.handleRawRect(rect: rect, remaining: remaining)
            case RFBEncoding.copyRect.rawValue:
                self.handleCopyRect(rect: rect, remaining: remaining)
            case RFBEncoding.desktopSize.rawValue:
                self.fbWidth = Int(rect.width)
                self.fbHeight = Int(rect.height)
                self.allocateFramebuffer()
                self.requestFullUpdate()
                self.readRectangle(remaining: remaining - 1)
            default:
                self.disconnect("Unsupported encoding: \(rect.encoding)")
            }
        }
    }

    private func handleRawRect(rect: RFBRect, remaining: Int) {
        let pixelCount = Int(rect.width) * Int(rect.height)
        let byteCount = pixelCount * 4

        readExact(count: byteCount) { [weak self] pixelData in
            guard let self = self, let fb = self.framebuffer else { return }
            let w = Int(rect.width)
            let h = Int(rect.height)
            let rx = Int(rect.x)
            let ry = Int(rect.y)

            for row in 0..<h {
                let srcOffset = row * w * 4
                let dstOffset = ((ry + row) * self.fbWidth + rx) * 4
                guard dstOffset + w * 4 <= self.fbWidth * self.fbHeight * 4 else { continue }
                pixelData.withUnsafeBytes { srcPtr in
                    guard srcPtr.baseAddress != nil else { return }
                    // Server sends BGRA (with our pixel format), convert to RGBA for CGImage
                    for col in 0..<w {
                        let s = srcOffset + col * 4
                        let d = dstOffset + col * 4
                        let b = srcPtr.load(fromByteOffset: s, as: UInt8.self)
                        let g = srcPtr.load(fromByteOffset: s + 1, as: UInt8.self)
                        let r = srcPtr.load(fromByteOffset: s + 2, as: UInt8.self)
                        fb[d] = r
                        fb[d + 1] = g
                        fb[d + 2] = b
                        fb[d + 3] = 255
                    }
                }
            }
            self.readRectangle(remaining: remaining - 1)
        }
    }

    private func handleCopyRect(rect: RFBRect, remaining: Int) {
        readExact(count: 4) { [weak self] data in
            guard let self = self, let fb = self.framebuffer else { return }
            let srcX = Int(data.readUInt16(at: 0))
            let srcY = Int(data.readUInt16(at: 2))
            let w = Int(rect.width)
            let h = Int(rect.height)
            let dstX = Int(rect.x)
            let dstY = Int(rect.y)

            // Copy using temp buffer to handle overlapping regions
            let tempSize = w * h * 4
            let temp = UnsafeMutablePointer<UInt8>.allocate(capacity: tempSize)
            defer { temp.deallocate() }

            for row in 0..<h {
                let srcOff = ((srcY + row) * self.fbWidth + srcX) * 4
                let tmpOff = row * w * 4
                temp.advanced(by: tmpOff).update(from: fb.advanced(by: srcOff), count: w * 4)
            }
            for row in 0..<h {
                let dstOff = ((dstY + row) * self.fbWidth + dstX) * 4
                let tmpOff = row * w * 4
                fb.advanced(by: dstOff).update(from: temp.advanced(by: tmpOff), count: w * 4)
            }

            self.readRectangle(remaining: remaining - 1)
        }
    }

    private func handleColourMapEntries() {
        readExact(count: 5) { [weak self] data in
            guard let self = self else { return }
            let numColours = Int(data.readUInt16(at: 3))
            self.readExact(count: numColours * 6) { _ in
                self.readServerMessage()
            }
        }
    }

    private func handleServerCutText() {
        readExact(count: 7) { [weak self] data in
            guard let self = self else { return }
            let len = Int(data.readUInt32(at: 3))
            self.readExact(count: len) { textData in
                if let text = String(data: textData, encoding: .utf8) {
                    DispatchQueue.main.async { self.onClipboard?(text) }
                }
                self.readServerMessage()
            }
        }
    }

    // MARK: - Network I/O

    private func send(_ data: Data, completion: (() -> Void)? = nil) {
        connection?.send(content: data, completion: .contentProcessed { [weak self] error in
            if let error = error {
                self?.disconnect("Send error: \(error.localizedDescription)")
                return
            }
            completion?()
        })
    }

    private func readExact(count: Int, completion: @escaping (Data) -> Void) {
        guard count > 0 else {
            completion(Data())
            return
        }
        connection?.receive(minimumIncompleteLength: count, maximumLength: count) { [weak self] data, _, isComplete, error in
            if let error = error {
                self?.disconnect("Read error: \(error.localizedDescription)")
                return
            }
            guard let data = data, data.count == count else {
                if isComplete {
                    self?.disconnect("Connection closed by server.")
                } else if let data = data, data.count > 0 {
                    // Partial read — accumulate and continue
                    self?.readRemaining(soFar: data, target: count, completion: completion)
                } else {
                    self?.disconnect("Read returned no data.")
                }
                return
            }
            completion(data)
        }
    }

    private func readRemaining(soFar: Data, target: Int, completion: @escaping (Data) -> Void) {
        let remaining = target - soFar.count
        guard remaining > 0 else {
            completion(soFar)
            return
        }
        connection?.receive(minimumIncompleteLength: remaining, maximumLength: remaining) { [weak self] data, _, isComplete, error in
            if let error = error {
                self?.disconnect("Read error: \(error.localizedDescription)")
                return
            }
            guard let data = data, data.count > 0 else {
                self?.disconnect("Connection closed during read.")
                return
            }
            var accumulated = soFar
            accumulated.append(data)
            if accumulated.count >= target {
                completion(accumulated)
            } else {
                self?.readRemaining(soFar: accumulated, target: target, completion: completion)
            }
        }
    }
}
