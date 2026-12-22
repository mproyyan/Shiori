import Foundation

/// Minimal high-speed Protobuf binary wire writer supporting varints, fixed32/64, strings, bytes, and nested messages.
struct ProtobufWireWriter {
    private(set) var data: Data

    init(capacity: Int = 256) {
        self.data = Data()
        self.data.reserveCapacity(capacity)
    }

    mutating func writeVarintField(tag: Int, value: UInt64) {
        writeKey(tag: tag, wireType: 0)
        writeRawVarint(value)
    }

    mutating func writeInt32Field(tag: Int, value: Int32, omitIfZero: Bool = true) {
        if omitIfZero && value == 0 { return }
        writeVarintField(tag: tag, value: UInt64(bitPattern: Int64(value)))
    }

    mutating func writeInt64Field(tag: Int, value: Int64, omitIfZero: Bool = true) {
        if omitIfZero && value == 0 { return }
        writeVarintField(tag: tag, value: UInt64(bitPattern: value))
    }

    mutating func writeUInt32Field(tag: Int, value: UInt32, omitIfZero: Bool = true) {
        if omitIfZero && value == 0 { return }
        writeVarintField(tag: tag, value: UInt64(value))
    }

    mutating func writeBoolField(tag: Int, value: Bool, omitIfFalse: Bool = true) {
        if omitIfFalse && !value { return }
        writeVarintField(tag: tag, value: value ? 1 : 0)
    }

    mutating func writeFloatField(tag: Int, value: Float, omitIfZero: Bool = true) {
        if omitIfZero && value == 0 { return }
        writeKey(tag: tag, wireType: 5)
        var bits = value.bitPattern.littleEndian
        withUnsafeBytes(of: &bits) { data.append(contentsOf: $0) }
    }

    mutating func writeDoubleField(tag: Int, value: Double, omitIfZero: Bool = true) {
        if omitIfZero && value == 0 { return }
        writeKey(tag: tag, wireType: 1)
        var bits = value.bitPattern.littleEndian
        withUnsafeBytes(of: &bits) { data.append(contentsOf: $0) }
    }

    mutating func writeStringField(tag: Int, value: String, omitIfEmpty: Bool = true) {
        if omitIfEmpty && value.isEmpty { return }
        let utf8 = value.utf8
        writeKey(tag: tag, wireType: 2)
        writeRawVarint(UInt64(utf8.count))
        data.append(contentsOf: utf8)
    }

    mutating func writeBytesField(tag: Int, value: Data, omitIfEmpty: Bool = true) {
        if omitIfEmpty && value.isEmpty { return }
        writeKey(tag: tag, wireType: 2)
        writeRawVarint(UInt64(value.count))
        data.append(value)
    }

    mutating func writeMessageField(tag: Int, _ builder: (inout ProtobufWireWriter) -> Void) {
        var nested = ProtobufWireWriter()
        builder(&nested)
        writeKey(tag: tag, wireType: 2)
        writeRawVarint(UInt64(nested.data.count))
        data.append(nested.data)
    }

    mutating func writeMapEntry(tag: Int, key: String, value: String) {
        writeMessageField(tag: tag) { entry in
            entry.writeStringField(tag: 1, value: key, omitIfEmpty: false)
            entry.writeStringField(tag: 2, value: value, omitIfEmpty: false)
        }
    }

    private mutating func writeKey(tag: Int, wireType: UInt64) {
        writeRawVarint((UInt64(tag) << 3) | wireType)
    }

    private mutating func writeRawVarint(_ value: UInt64) {
        var v = value
        while v >= 0x80 {
            data.append(UInt8((v & 0x7F) | 0x80))
            v >>= 7
        }
        data.append(UInt8(v))
    }
}
