import Foundation

/// Minimal high-speed Protobuf binary wire reader safely skipping unknown fields for forward compatibility.
struct ProtobufWireReader {
    private let bytes: [UInt8]
    private var offset: Int
    private let endOffset: Int

    init(data: Data) {
        self.bytes = [UInt8](data)
        self.offset = 0
        self.endOffset = self.bytes.count
    }

    private init(bytes: [UInt8], start: Int, end: Int) {
        self.bytes = bytes
        self.offset = start
        self.endOffset = end
    }

    var hasMore: Bool { offset < endOffset }

    mutating func nextField() throws -> (tag: Int, wireType: Int)? {
        guard offset < endOffset else { return nil }
        let key = try readVarint()
        let tag = Int(key >> 3)
        let wireType = Int(key & 0x07)
        guard tag > 0 else {
            throw BackupError.corruptArchive("Invalid Protobuf field tag 0.")
        }
        return (tag, wireType)
    }

    mutating func readVarint() throws -> UInt64 {
        var result: UInt64 = 0
        var shift: UInt64 = 0
        while offset < endOffset {
            let byte = bytes[offset]
            offset += 1
            result |= UInt64(byte & 0x7F) << shift
            if (byte & 0x80) == 0 {
                return result
            }
            shift += 7
            if shift >= 70 {
                throw BackupError.corruptArchive("Protobuf varint overflow.")
            }
        }
        throw BackupError.corruptArchive("Truncated Protobuf varint.")
    }

    mutating func readInt64() throws -> Int64 {
        Int64(bitPattern: try readVarint())
    }

    mutating func readInt32() throws -> Int32 {
        Int32(truncatingIfNeeded: try readVarint())
    }

    mutating func readUInt32() throws -> UInt32 {
        UInt32(truncatingIfNeeded: try readVarint())
    }

    mutating func readBool() throws -> Bool {
        try readVarint() != 0
    }

    mutating func readFloat() throws -> Float {
        guard offset + 4 <= endOffset else {
            throw BackupError.corruptArchive("Truncated Protobuf fixed32.")
        }
        let bits = UInt32(bytes[offset])
            | (UInt32(bytes[offset + 1]) << 8)
            | (UInt32(bytes[offset + 2]) << 16)
            | (UInt32(bytes[offset + 3]) << 24)
        offset += 4
        return Float(bitPattern: bits)
    }

    mutating func readDouble() throws -> Double {
        guard offset + 8 <= endOffset else {
            throw BackupError.corruptArchive("Truncated Protobuf fixed64.")
        }
        var bits: UInt64 = 0
        for i in 0..<8 {
            bits |= UInt64(bytes[offset + i]) << (UInt64(i) * 8)
        }
        offset += 8
        return Double(bitPattern: bits)
    }

    mutating func readLengthDelimitedSlice() throws -> (start: Int, end: Int) {
        let length = Int(try readVarint())
        guard length >= 0, offset + length <= endOffset else {
            throw BackupError.corruptArchive("Truncated Protobuf length-delimited field.")
        }
        let start = offset
        offset += length
        return (start, offset)
    }

    mutating func readString() throws -> String {
        let slice = try readLengthDelimitedSlice()
        return String(decoding: bytes[slice.start..<slice.end], as: UTF8.self)
    }

    mutating func readData() throws -> Data {
        let slice = try readLengthDelimitedSlice()
        return Data(bytes[slice.start..<slice.end])
    }

    mutating func readNestedReader() throws -> ProtobufWireReader {
        let slice = try readLengthDelimitedSlice()
        return ProtobufWireReader(bytes: bytes, start: slice.start, end: slice.end)
    }

    mutating func readPackedInt64s(wireType: Int) throws -> [Int64] {
        if wireType == 0 {
            return [try readInt64()]
        }
        var nested = try readNestedReader()
        var values: [Int64] = []
        while nested.hasMore {
            values.append(try nested.readInt64())
        }
        return values
    }

    mutating func skipField(wireType: Int) throws {
        switch wireType {
        case 0:
            _ = try readVarint()
        case 1:
            guard offset + 8 <= endOffset else {
                throw BackupError.corruptArchive("Truncated fixed64 field while skipping.")
            }
            offset += 8
        case 2:
            _ = try readLengthDelimitedSlice()
        case 5:
            guard offset + 4 <= endOffset else {
                throw BackupError.corruptArchive("Truncated fixed32 field while skipping.")
            }
            offset += 4
        default:
            throw BackupError.corruptArchive("Unsupported Protobuf wire type \(wireType).")
        }
    }
}
