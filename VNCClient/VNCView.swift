import Cocoa

class VNCView: NSView {
    weak var connection: VNCConnection?
    private var displayImage: CGImage?
    private var buttonMask: UInt8 = 0
    private var trackingArea: NSTrackingArea?

    override var acceptsFirstResponder: Bool { true }
    override var isFlipped: Bool { true }

    func updateFramebuffer(_ fb: UnsafeMutablePointer<UInt8>, width: Int, height: Int) {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue)
        guard let context = CGContext(
            data: fb,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo.rawValue
        ) else { return }

        displayImage = context.makeImage()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        guard let image = displayImage else {
            ctx.setFillColor(NSColor.black.cgColor)
            ctx.fill(bounds)
            return
        }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: bounds)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let ta = trackingArea { removeTrackingArea(ta) }
        trackingArea = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(trackingArea!)
    }

    // MARK: - Coordinate Mapping

    private func remotePoint(from event: NSEvent) -> (UInt16, UInt16)? {
        guard let conn = connection, conn.fbWidth > 0, conn.fbHeight > 0 else { return nil }
        let local = convert(event.locationInWindow, from: nil)
        let x = local.x / bounds.width * CGFloat(conn.fbWidth)
        let y = local.y / bounds.height * CGFloat(conn.fbHeight)
        let clampedX = max(0, min(CGFloat(conn.fbWidth - 1), x))
        let clampedY = max(0, min(CGFloat(conn.fbHeight - 1), y))
        return (UInt16(clampedX), UInt16(clampedY))
    }

    // MARK: - Mouse Events

    override func mouseDown(with event: NSEvent) {
        buttonMask |= 1
        sendPointer(event)
    }

    override func mouseUp(with event: NSEvent) {
        buttonMask &= ~1
        sendPointer(event)
    }

    override func rightMouseDown(with event: NSEvent) {
        buttonMask |= 4
        sendPointer(event)
    }

    override func rightMouseUp(with event: NSEvent) {
        buttonMask &= ~4
        sendPointer(event)
    }

    override func otherMouseDown(with event: NSEvent) {
        buttonMask |= 2
        sendPointer(event)
    }

    override func otherMouseUp(with event: NSEvent) {
        buttonMask &= ~2
        sendPointer(event)
    }

    override func mouseMoved(with event: NSEvent) {
        sendPointer(event)
    }

    override func mouseDragged(with event: NSEvent) {
        sendPointer(event)
    }

    override func rightMouseDragged(with event: NSEvent) {
        sendPointer(event)
    }

    override func scrollWheel(with event: NSEvent) {
        guard let (x, y) = remotePoint(from: event) else { return }
        if event.deltaY < 0 {
            // Scroll down = button 5
            connection?.sendPointerEvent(buttonMask: buttonMask | 16, x: x, y: y)
            connection?.sendPointerEvent(buttonMask: buttonMask, x: x, y: y)
        } else if event.deltaY > 0 {
            // Scroll up = button 4
            connection?.sendPointerEvent(buttonMask: buttonMask | 8, x: x, y: y)
            connection?.sendPointerEvent(buttonMask: buttonMask, x: x, y: y)
        }
    }

    private func sendPointer(_ event: NSEvent) {
        guard let (x, y) = remotePoint(from: event) else { return }
        connection?.sendPointerEvent(buttonMask: buttonMask, x: x, y: y)
    }

    // MARK: - Keyboard Events

    override func keyDown(with event: NSEvent) {
        guard let keysym = macKeyToX11(event) else { return }
        connection?.sendKeyEvent(down: true, key: keysym)
    }

    override func keyUp(with event: NSEvent) {
        guard let keysym = macKeyToX11(event) else { return }
        connection?.sendKeyEvent(down: false, key: keysym)
    }

    override func flagsChanged(with event: NSEvent) {
        let modifiers: [(NSEvent.ModifierFlags, UInt32)] = [
            (.shift, 0xFFE1),     // XK_Shift_L
            (.control, 0xFFE3),   // XK_Control_L
            (.option, 0xFFE9),    // XK_Alt_L
            (.command, 0xFFE7),   // XK_Meta_L
        ]
        for (flag, keysym) in modifiers {
            let isDown = event.modifierFlags.contains(flag)
            connection?.sendKeyEvent(down: isDown, key: keysym)
        }
    }

    private func macKeyToX11(_ event: NSEvent) -> UInt32? {
        // Map special keys
        let specialKeys: [UInt16: UInt32] = [
            36: 0xFF0D,  // Return
            48: 0xFF09,  // Tab
            51: 0xFF08,  // Backspace
            53: 0xFF1B,  // Escape
            76: 0xFF8D,  // KP_Enter
            117: 0xFFFF, // Delete (forward)
            115: 0xFF50, // Home
            119: 0xFF57, // End
            116: 0xFF55, // Page Up
            121: 0xFF56, // Page Down
            123: 0xFF51, // Left
            124: 0xFF53, // Right
            125: 0xFF54, // Down
            126: 0xFF52, // Up
            122: 0xFFBE, // F1
            120: 0xFFBF, // F2
            99: 0xFFC0,  // F3
            118: 0xFFC1, // F4
            96: 0xFFC2,  // F5
            97: 0xFFC3,  // F6
            98: 0xFFC4,  // F7
            100: 0xFFC5, // F8
            101: 0xFFC6, // F9
            109: 0xFFC7, // F10
            103: 0xFFC8, // F11
            111: 0xFFC9, // F12
        ]

        if let keysym = specialKeys[event.keyCode] {
            return keysym
        }

        // For regular characters, use the Unicode value
        if let chars = event.characters, let scalar = chars.unicodeScalars.first {
            let code = scalar.value
            if code >= 0x20 && code <= 0x7E {
                return code
            }
            // Latin-1 range
            if code >= 0xA0 && code <= 0xFF {
                return code
            }
        }

        return nil
    }
}
