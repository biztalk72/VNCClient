import Foundation

// MARK: - RFB Constants

enum RFBEncoding: Int32 {
    case raw = 0
    case copyRect = 1
    case rre = 2
    case hextile = 5
    case zrle = 16
    case cursor = -239
    case desktopSize = -223
}

enum RFBServerMessage: UInt8 {
    case framebufferUpdate = 0
    case setColourMapEntries = 1
    case bell = 2
    case serverCutText = 3
}

enum RFBClientMessage: UInt8 {
    case setPixelFormat = 0
    case setEncodings = 2
    case framebufferUpdateRequest = 3
    case keyEvent = 4
    case pointerEvent = 5
    case clientCutText = 6
}

enum RFBSecurityType: UInt8 {
    case invalid = 0
    case none = 1
    case vncAuthentication = 2
}

struct PixelFormat {
    var bitsPerPixel: UInt8 = 32
    var depth: UInt8 = 24
    var bigEndian: UInt8 = 0
    var trueColour: UInt8 = 1
    var redMax: UInt16 = 255
    var greenMax: UInt16 = 255
    var blueMax: UInt16 = 255
    var redShift: UInt8 = 16
    var greenShift: UInt8 = 8
    var blueShift: UInt8 = 0

    func toBytes() -> Data {
        var data = Data()
        data.append(bitsPerPixel)
        data.append(depth)
        data.append(bigEndian)
        data.append(trueColour)
        data.appendUInt16(redMax)
        data.appendUInt16(greenMax)
        data.appendUInt16(blueMax)
        data.append(redShift)
        data.append(greenShift)
        data.append(blueShift)
        data.append(contentsOf: [0, 0, 0]) // padding
        return data
    }
}

struct RFBRect {
    var x: UInt16
    var y: UInt16
    var width: UInt16
    var height: UInt16
    var encoding: Int32
}

// MARK: - Data Extensions

extension Data {
    mutating func appendUInt16(_ value: UInt16) {
        var big = value.bigEndian
        append(Data(bytes: &big, count: 2))
    }

    mutating func appendUInt32(_ value: UInt32) {
        var big = value.bigEndian
        append(Data(bytes: &big, count: 4))
    }

    mutating func appendInt32(_ value: Int32) {
        var big = value.bigEndian
        append(Data(bytes: &big, count: 4))
    }

    func readUInt8(at offset: Int) -> UInt8 {
        return self[offset]
    }

    func readUInt16(at offset: Int) -> UInt16 {
        return UInt16(self[offset]) << 8 | UInt16(self[offset + 1])
    }

    func readUInt32(at offset: Int) -> UInt32 {
        return UInt32(self[offset]) << 24 | UInt32(self[offset + 1]) << 16 |
               UInt32(self[offset + 2]) << 8 | UInt32(self[offset + 3])
    }

    func readInt32(at offset: Int) -> Int32 {
        return Int32(bitPattern: readUInt32(at: offset))
    }
}
