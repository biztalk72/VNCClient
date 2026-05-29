import Cocoa

class ConnectWindowController: NSWindowController {
    private var hostField: NSTextField!
    private var portField: NSTextField!
    private var passwordField: NSSecureTextField!
    private var connectButton: NSButton!
    private var statusLabel: NSTextField!

    convenience init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 220),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "VNC Connect"
        window.center()
        self.init(window: window)
        setupUI()
    }

    private func setupUI() {
        guard let contentView = window?.contentView else { return }
        contentView.wantsLayer = true

        let hostLabel = makeLabel("Host:")
        hostLabel.frame = NSRect(x: 20, y: 170, width: 80, height: 24)
        contentView.addSubview(hostLabel)

        hostField = NSTextField(frame: NSRect(x: 110, y: 170, width: 270, height: 24))
        hostField.placeholderString = "192.168.1.100"
        hostField.stringValue = "localhost"
        contentView.addSubview(hostField)

        let portLabel = makeLabel("Port:")
        portLabel.frame = NSRect(x: 20, y: 135, width: 80, height: 24)
        contentView.addSubview(portLabel)

        portField = NSTextField(frame: NSRect(x: 110, y: 135, width: 270, height: 24))
        portField.placeholderString = "5900"
        portField.stringValue = "5900"
        contentView.addSubview(portField)

        let passLabel = makeLabel("Password:")
        passLabel.frame = NSRect(x: 20, y: 100, width: 80, height: 24)
        contentView.addSubview(passLabel)

        passwordField = NSSecureTextField(frame: NSRect(x: 110, y: 100, width: 270, height: 24))
        passwordField.placeholderString = "Optional"
        contentView.addSubview(passwordField)

        connectButton = NSButton(frame: NSRect(x: 150, y: 50, width: 100, height: 32))
        connectButton.title = "Connect"
        connectButton.bezelStyle = .rounded
        connectButton.keyEquivalent = "\r"
        connectButton.target = self
        connectButton.action = #selector(connectPressed)
        contentView.addSubview(connectButton)

        statusLabel = makeLabel("")
        statusLabel.frame = NSRect(x: 20, y: 15, width: 360, height: 24)
        statusLabel.alignment = .center
        statusLabel.textColor = .secondaryLabelColor
        contentView.addSubview(statusLabel)
    }

    private func makeLabel(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.isEditable = false
        label.isBordered = false
        label.drawsBackground = false
        return label
    }

    @objc private func connectPressed() {
        let host = hostField.stringValue.trimmingCharacters(in: .whitespaces)
        guard !host.isEmpty else {
            statusLabel.stringValue = "Please enter a host address."
            return
        }
        guard let port = UInt16(portField.stringValue) else {
            statusLabel.stringValue = "Invalid port number."
            return
        }
        let password = passwordField.stringValue

        statusLabel.stringValue = "Connecting..."
        connectButton.isEnabled = false

        let vncConnection = VNCConnection(host: host, port: port, password: password)
        let sessionWindow = VNCSessionWindowController(connection: vncConnection)
        sessionWindow.showWindow(nil)
        sessionWindow.window?.makeKeyAndOrderFront(nil)

        vncConnection.onDisconnect = { [weak sessionWindow] reason in
            DispatchQueue.main.async {
                let alert = NSAlert()
                alert.messageText = "Disconnected"
                alert.informativeText = reason
                alert.alertStyle = .warning
                alert.addButton(withTitle: "OK")
                if let win = sessionWindow?.window {
                    alert.beginSheetModal(for: win) { _ in
                        sessionWindow?.close()
                    }
                } else {
                    alert.runModal()
                }
            }
        }

        vncConnection.connect()
        self.close()
        connectButton.isEnabled = true
        statusLabel.stringValue = ""
    }
}
