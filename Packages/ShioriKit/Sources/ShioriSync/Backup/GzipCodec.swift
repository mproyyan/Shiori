import Foundation
import zlib

/// Streaming RFC 1952 gzip compressor and decompressor backed by system `zlib`.
public enum GzipCodec {
    private static let chunkSize = 64 * 1024

    public static func isGzipped(_ data: Data) -> Bool {
        data.count >= 2 && data[data.startIndex] == 0x1F && data[data.index(after: data.startIndex)] == 0x8B
    }

    public static func compress(_ data: Data) throws -> Data {
        var stream = z_stream()
        let initStatus = deflateInit2_(
            &stream,
            Z_DEFAULT_COMPRESSION,
            Z_DEFLATED,
            MAX_WBITS + 16,
            MAX_MEM_LEVEL,
            Z_DEFAULT_STRATEGY,
            ZLIB_VERSION,
            Int32(MemoryLayout<z_stream>.size)
        )
        guard initStatus == Z_OK else {
            throw BackupError.corruptArchive("Failed to initialize gzip compressor (\(initStatus)).")
        }
        defer { deflateEnd(&stream) }

        var output = Data()
        output.reserveCapacity(max(64, data.count / 3))

        var buffer = [UInt8](repeating: 0, count: chunkSize)
        try data.withUnsafeBytes { inputRaw in
            stream.next_in = UnsafeMutablePointer<Bytef>(mutating: inputRaw.bindMemory(to: Bytef.self).baseAddress)
            stream.avail_in = uInt(data.count)

            var status: Int32 = Z_OK
            repeat {
                buffer.withUnsafeMutableBytes { outRaw in
                    stream.next_out = outRaw.bindMemory(to: Bytef.self).baseAddress
                    stream.avail_out = uInt(chunkSize)
                    status = deflate(&stream, stream.avail_in == 0 ? Z_FINISH : Z_NO_FLUSH)
                }
                let produced = chunkSize - Int(stream.avail_out)
                if produced > 0 {
                    output.append(contentsOf: buffer[0..<produced])
                }
            } while status == Z_OK

            guard status == Z_STREAM_END else {
                throw BackupError.corruptArchive("Gzip compression failed (\(status)).")
            }
        }
        return output
    }

    public static func decompress(_ data: Data) throws -> Data {
        guard !data.isEmpty else {
            throw BackupError.corruptArchive("Archive is empty.")
        }

        var stream = z_stream()
        let initStatus = inflateInit2_(
            &stream,
            MAX_WBITS + 32,
            ZLIB_VERSION,
            Int32(MemoryLayout<z_stream>.size)
        )
        guard initStatus == Z_OK else {
            throw BackupError.corruptArchive("Failed to initialize gzip decompressor (\(initStatus)).")
        }
        defer { inflateEnd(&stream) }

        var output = Data()
        output.reserveCapacity(data.count * 3)

        var buffer = [UInt8](repeating: 0, count: chunkSize)
        try data.withUnsafeBytes { inputRaw in
            stream.next_in = UnsafeMutablePointer<Bytef>(mutating: inputRaw.bindMemory(to: Bytef.self).baseAddress)
            stream.avail_in = uInt(data.count)

            var status: Int32 = Z_OK
            repeat {
                buffer.withUnsafeMutableBytes { outRaw in
                    stream.next_out = outRaw.bindMemory(to: Bytef.self).baseAddress
                    stream.avail_out = uInt(chunkSize)
                    status = inflate(&stream, Z_NO_FLUSH)
                }
                let produced = chunkSize - Int(stream.avail_out)
                if produced > 0 {
                    output.append(contentsOf: buffer[0..<produced])
                }
                if status == Z_STREAM_ERROR || status == Z_DATA_ERROR || status == Z_MEM_ERROR || status == Z_NEED_DICT {
                    throw BackupError.corruptArchive("Gzip decompression failed (\(status)).")
                }
            } while status != Z_STREAM_END
        }

        return output
    }
}
