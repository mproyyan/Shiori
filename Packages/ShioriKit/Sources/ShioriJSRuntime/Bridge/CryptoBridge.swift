import CommonCrypto
import CryptoKit
import Foundation

/// Native cryptographic helpers exposed to extensions under `ShioriHost.crypto`.
public enum CryptoBridge {
    public static func sha256(_ input: String, isBase64: Bool = false) throws -> String {
        let data = try decodeInput(input, isBase64: isBase64)
        let digest = SHA256.hash(data: data)
        return hexString(digest)
    }

    public static func md5(_ input: String, isBase64: Bool = false) throws -> String {
        let data = try decodeInput(input, isBase64: isBase64)
        let digest = Insecure.MD5.hash(data: data)
        return hexString(digest)
    }

    public static func hmacSha256(
        key: String,
        data: String,
        isBase64Key: Bool = false,
        isBase64Data: Bool = false
    ) throws -> String {
        let keyData = try decodeInput(key, isBase64: isBase64Key)
        let messageData = try decodeInput(data, isBase64: isBase64Data)
        let mac = HMAC<SHA256>.authenticationCode(for: messageData, using: SymmetricKey(data: keyData))
        return hexString(mac)
    }

    public static func base64Encode(_ input: String) -> String {
        Data(input.utf8).base64EncodedString()
    }

    public static func base64Decode(_ input: String) throws -> String {
        guard let data = Data(base64Encoded: input) else {
            throw RuntimeError.invalidBridgeArguments("Input is not valid Base64.")
        }
        guard let text = String(data: data, encoding: .utf8) else {
            throw RuntimeError.invalidBridgeArguments("Decoded Base64 bytes are not valid UTF-8.")
        }
        return text
    }

    public static func aesDecrypt(
        ciphertextBase64: String,
        keyBase64: String,
        ivBase64: String,
        mode: String = "cbc"
    ) throws -> String {
        guard let cipherData = Data(base64Encoded: ciphertextBase64) else {
            throw RuntimeError.invalidBridgeArguments("AES ciphertext is not valid Base64.")
        }
        guard let keyData = Data(base64Encoded: keyBase64) else {
            throw RuntimeError.invalidBridgeArguments("AES key is not valid Base64.")
        }
        guard let ivData = Data(base64Encoded: ivBase64) else {
            throw RuntimeError.invalidBridgeArguments("AES IV is not valid Base64.")
        }

        let plaintextData: Data
        switch mode.lowercased() {
        case "cbc":
            plaintextData = try decryptAESCBC(cipherData: cipherData, keyData: keyData, ivData: ivData)
        case "gcm":
            plaintextData = try decryptAESGCM(cipherData: cipherData, keyData: keyData, ivData: ivData)
        default:
            throw RuntimeError.invalidBridgeArguments("Unsupported AES mode '\(mode)'. Allowed: cbc, gcm.")
        }

        guard let plaintext = String(data: plaintextData, encoding: .utf8) else {
            throw RuntimeError.invalidBridgeArguments("Decrypted AES bytes are not valid UTF-8.")
        }
        return plaintext
    }

    private static func decryptAESCBC(cipherData: Data, keyData: Data, ivData: Data) throws -> Data {
        guard keyData.count == kCCKeySizeAES128
                || keyData.count == kCCKeySizeAES192
                || keyData.count == kCCKeySizeAES256 else {
            throw RuntimeError.invalidBridgeArguments("AES-CBC key must be 16, 24, or 32 bytes.")
        }
        guard ivData.count == kCCBlockSizeAES128 else {
            throw RuntimeError.invalidBridgeArguments("AES-CBC IV must be 16 bytes.")
        }

        let bufferCapacity = cipherData.count + kCCBlockSizeAES128
        var outputBuffer = Data(count: bufferCapacity)
        var bytesDecrypted: size_t = 0

        let status = outputBuffer.withUnsafeMutableBytes { outPtr in
            cipherData.withUnsafeBytes { cipherPtr in
                keyData.withUnsafeBytes { keyPtr in
                    ivData.withUnsafeBytes { ivPtr in
                        CCCrypt(
                            CCOperation(kCCDecrypt),
                            CCAlgorithm(kCCAlgorithmAES),
                            CCOptions(kCCOptionPKCS7Padding),
                            keyPtr.baseAddress,
                            keyData.count,
                            ivPtr.baseAddress,
                            cipherPtr.baseAddress,
                            cipherData.count,
                            outPtr.baseAddress,
                            bufferCapacity,
                            &bytesDecrypted
                        )
                    }
                }
            }
        }

        guard status == kCCSuccess else {
            throw RuntimeError.invalidBridgeArguments("AES-CBC decryption failed (CCCryptorStatus \(status)).")
        }
        outputBuffer.removeSubrange(bytesDecrypted..<outputBuffer.count)
        return outputBuffer
    }

    private static func decryptAESGCM(cipherData: Data, keyData: Data, ivData: Data) throws -> Data {
        guard keyData.count == 16 || keyData.count == 24 || keyData.count == 32 else {
            throw RuntimeError.invalidBridgeArguments("AES-GCM key must be 16, 24, or 32 bytes.")
        }
        guard cipherData.count >= 16 else {
            throw RuntimeError.invalidBridgeArguments("AES-GCM ciphertext must include the 16-byte authentication tag.")
        }
        let nonce = try AES.GCM.Nonce(data: ivData)
        let tagStart = cipherData.count - 16
        let ciphertext = cipherData.prefix(tagStart)
        let tag = cipherData.suffix(16)
        let sealedBox = try AES.GCM.SealedBox(nonce: nonce, ciphertext: ciphertext, tag: tag)
        return try AES.GCM.open(sealedBox, using: SymmetricKey(data: keyData))
    }

    private static func decodeInput(_ input: String, isBase64: Bool) throws -> Data {
        guard isBase64 else {
            return Data(input.utf8)
        }
        guard let data = Data(base64Encoded: input) else {
            throw RuntimeError.invalidBridgeArguments("Input is not valid Base64.")
        }
        return data
    }

    private static func hexString<S: Sequence>(_ bytes: S) -> String where S.Element == UInt8 {
        var result = String()
        result.reserveCapacity(64)
        for byte in bytes {
            let high = hexDigits[Int(byte >> 4)]
            let low = hexDigits[Int(byte & 0x0F)]
            result.append(high)
            result.append(low)
        }
        return result
    }

    private static let hexDigits: [Character] = Array("0123456789abcdef")
}
