import Foundation
import CommonCrypto

struct VNCAuth {
    /// VNC Authentication uses a DES-encrypted challenge-response.
    /// The password is truncated/padded to 8 bytes, each byte is bit-reversed,
    /// then used as DES key to encrypt the 16-byte challenge.
    static func encrypt(challenge: Data, password: String) -> Data {
        var key = [UInt8](repeating: 0, count: 8)
        let passBytes = Array(password.utf8)
        for i in 0..<min(8, passBytes.count) {
            key[i] = reverseBits(passBytes[i])
        }

        var result = Data()
        // Encrypt in two 8-byte blocks
        for block in 0..<2 {
            let offset = block * 8
            var inputBlock = [UInt8](repeating: 0, count: 8)
            for i in 0..<8 {
                inputBlock[i] = challenge[offset + i]
            }
            let encrypted = desEncrypt(data: inputBlock, key: key)
            result.append(contentsOf: encrypted)
        }
        return result
    }

    private static func reverseBits(_ byte: UInt8) -> UInt8 {
        var b = byte
        b = ((b & 0xF0) >> 4) | ((b & 0x0F) << 4)
        b = ((b & 0xCC) >> 2) | ((b & 0x33) << 2)
        b = ((b & 0xAA) >> 1) | ((b & 0x55) << 1)
        return b
    }

    private static func desEncrypt(data: [UInt8], key: [UInt8]) -> [UInt8] {
        var outData = [UInt8](repeating: 0, count: 8)
        var outLength: size_t = 0

        _ = key.withUnsafeBufferPointer { keyPtr in
            data.withUnsafeBufferPointer { dataPtr in
                outData.withUnsafeMutableBufferPointer { outPtr in
                    CCCrypt(
                        CCOperation(kCCEncrypt),
                        CCAlgorithm(kCCAlgorithmDES),
                        CCOptions(kCCOptionECBMode),
                        keyPtr.baseAddress, size_t(kCCKeySizeDES),
                        nil,
                        dataPtr.baseAddress, 8,
                        outPtr.baseAddress, 8,
                        &outLength
                    )
                }
            }
        }
        return outData
    }
}
