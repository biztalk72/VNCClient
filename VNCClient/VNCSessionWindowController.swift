import Cocoa

class VNCSessionWindowController: NSWindowController {
    let vncConnection: VNCConnection
    private var vncView: VNCView!

    init(connection: VNCConnection) {
        self.vncConnection = connection

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 800, height: 600),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "VNC - Connecting..."
        window.center()
        window.minSize = NSSize(width: 320, height: 240)

        super.init(window: window)
        setupView()
        setupCallbacks()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupView() {
        vncView = VNCView(frame: window!.contentView!.bounds)
        vncView.autoresizingMask = [.width, .height]
        vncView.connection = vncConnection
        window?.contentView?.addSubview(vncView)
        window?.makeFirstResponder(vncView)
    }

    private func setupCallbacks() {
        vncConnection.onConnected = { [weak self] width, height, name in
            guard let self = self else { return }
            self.window?.title = "VNC - \(name) (\(width)x\(height))"
            let screenFrame = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1024, height: 768)
            let scale = min(
                screenFrame.width * 0.8 / CGFloat(width),
                screenFrame.height * 0.8 / CGFloat(height),
                1.0
            )
            let newSize = NSSize(width: CGFloat(width) * scale, height: CGFloat(height) * scale)
            self.window?.setContentSize(newSize)
            self.window?.center()
        }

        vncConnection.onFramebufferUpdate = { [weak self] fb, width, height in
            self?.vncView.updateFramebuffer(fb, width: width, height: height)
        }

        vncConnection.onBell = {
            NSSound.beep()
        }

        vncConnection.onClipboard = { text in
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        }
    }

    override func close() {
        vncConnection.disconnect("Window closed.")
        super.close()
    }
}
