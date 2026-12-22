import Foundation
import ShioriCore

/// Read-only compatibility decoder for Mihon/Tachiyomi gzipped Protobuf `.tachibk` backups.
public enum TachibkDecoder {
    static func decode(_ compressedData: Data) throws -> BackupPayload {
        let raw = GzipCodec.isGzipped(compressedData) ? try GzipCodec.decompress(compressedData) : compressedData
        var reader = ProtobufWireReader(data: raw)
        var payload = BackupPayload(
            format: .tachibk,
            schemaVersion: 1,
            createdAtMs: Int64(Date().timeIntervalSince1970 * 1000),
            appVersion: "Mihon (.tachibk)"
        )

        var sourceNames: [Int64: String] = [:]
        var unmappedSet: Set<String> = []
        var warnings: [String] = []

        while let field = try reader.nextField() {
            switch (field.tag, field.wireType) {
            case (1, 2):
                var msg = try reader.readNestedReader()
                let decoded = try decodeManga(&msg, warnings: &warnings)
                payload.manga.append(decoded)
            case (2, 2):
                var msg = try reader.readNestedReader()
                var name = ""
                var order: Int64 = 0
                while let sub = try msg.nextField() {
                    switch (sub.tag, sub.wireType) {
                    case (1, 2): name = try msg.readString()
                    case (2, 0): order = try msg.readInt64()
                    default: try msg.skipField(wireType: sub.wireType)
                    }
                }
                if !name.isEmpty {
                    payload.categories.append(.init(name: name, sortOrder: order))
                }
            case (101, 2):
                var msg = try reader.readNestedReader()
                var name = ""
                var sourceID: Int64 = 0
                while let sub = try msg.nextField() {
                    switch (sub.tag, sub.wireType) {
                    case (1, 2): name = try msg.readString()
                    case (2, 0): sourceID = try msg.readInt64()
                    default: try msg.skipField(wireType: sub.wireType)
                    }
                }
                sourceNames[sourceID] = name
                let mappedID = "mihon.\(sourceID)"
                payload.sources.append(.init(id: mappedID, name: name.isEmpty ? mappedID : name, lang: "all", baseURL: nil, isEnabled: false))
                unmappedSet.insert(name.isEmpty ? mappedID : "\(name) (\(mappedID))")
            default:
                // Gracefully skip unknown/newer Mihon fields.
                try reader.skipField(wireType: field.wireType)
            }
        }

        // Ensure every manga's source placeholder exists even if `backupSources` omitted it.
        var knownSources = Set(payload.sources.map(\.id))
        for item in payload.manga where !knownSources.contains(item.sourceID) {
            knownSources.insert(item.sourceID)
            let rawSuffix = item.sourceID.replacingOccurrences(of: "mihon.", with: "")
            let label = Int64(rawSuffix).flatMap { sourceNames[$0] } ?? item.sourceID
            payload.sources.append(.init(id: item.sourceID, name: label, lang: "all", baseURL: nil, isEnabled: false))
            unmappedSet.insert(label)
        }

        payload.unmappedSources = unmappedSet.sorted()
        payload.warnings = warnings
        return payload
    }

    private static func decodeManga(
        _ msg: inout ProtobufWireReader,
        warnings: inout [String]
    ) throws -> BackupPayload.MangaItem {
        var item = BackupPayload.MangaItem(sourceID: "mihon.0", url: "", title: "")
        item.isFavorite = true

        while let sub = try msg.nextField() {
            switch (sub.tag, sub.wireType) {
            case (1, 0):
                let sourceID = try msg.readInt64()
                item.sourceID = "mihon.\(sourceID)"
            case (2, 2): item.url = try msg.readString()
            case (3, 2): item.title = try msg.readString()
            case (4, 2): item.artist = try msg.readString()
            case (5, 2): item.author = try msg.readString()
            case (6, 2): item.description = try msg.readString()
            case (7, 2): item.genres.append(try msg.readString())
            case (8, 0): item.status = Int(try msg.readInt32())
            case (9, 2): item.thumbnailURL = try msg.readString()
            case (13, 0): item.dateAddedMs = try msg.readInt64()
            case (16, 2):
                var chReader = try msg.readNestedReader()
                item.chapters.append(try decodeChapter(&chReader))
            case (17, _):
                item.categoryOrders.append(contentsOf: try msg.readPackedInt64s(wireType: sub.wireType))
            case (18, 2):
                var tReader = try msg.readNestedReader()
                if let tr = try decodeTracking(&tReader, warnings: &warnings) {
                    item.tracking.append(tr)
                }
            case (100, 0):
                item.isFavorite = try msg.readBool()
            case (104, 2):
                var hReader = try msg.readNestedReader()
                var hist = BackupPayload.HistoryItem(chapterURL: "", lastReadMs: 0, durationSeconds: 0)
                while let f = try hReader.nextField() {
                    switch (f.tag, f.wireType) {
                    case (1, 2): hist.chapterURL = try hReader.readString()
                    case (2, 0): hist.lastReadMs = try hReader.readInt64()
                    case (3, 0): hist.durationSeconds = try hReader.readInt64() / 1000
                    default: try hReader.skipField(wireType: f.wireType)
                    }
                }
                if !hist.chapterURL.isEmpty { item.history.append(hist) }
            default:
                try msg.skipField(wireType: sub.wireType)
            }
        }
        return item
    }

    private static func decodeChapter(_ c: inout ProtobufWireReader) throws -> BackupPayload.ChapterItem {
        var ch = BackupPayload.ChapterItem(
            url: "", name: "", chapterNumber: -1, scanlator: nil,
            dateUploadedMs: 0, dateFetchedMs: 0, sourceOrder: 0, isRead: false, isBookmarked: false, lastPageRead: 0
        )
        while let f = try c.nextField() {
            switch (f.tag, f.wireType) {
            case (1, 2): ch.url = try c.readString()
            case (2, 2): ch.name = try c.readString()
            case (3, 2): ch.scanlator = try c.readString()
            case (4, 0): ch.isRead = try c.readBool()
            case (5, 0): ch.isBookmarked = try c.readBool()
            case (6, 0): ch.lastPageRead = try c.readInt64()
            case (7, 0): ch.dateFetchedMs = try c.readInt64()
            case (8, 0): ch.dateUploadedMs = try c.readInt64()
            case (9, 5): ch.chapterNumber = Double(try c.readFloat())
            case (10, 0): ch.sourceOrder = try c.readInt64()
            default: try c.skipField(wireType: f.wireType)
            }
        }
        return ch
    }

    private static func decodeTracking(
        _ t: inout ProtobufWireReader,
        warnings: inout [String]
    ) throws -> BackupPayload.TrackingItem? {
        var syncID: Int = 0
        var mediaID: Int64 = 0
        var url: String?
        var title = ""
        var lastChapter: Double = 0
        var totalChapters: Int?
        var score: Double = 0
        var status = 1
        var startedAtMs: Int64 = 0
        var finishedAtMs: Int64 = 0

        while let f = try t.nextField() {
            switch (f.tag, f.wireType) {
            case (1, 0): syncID = Int(try t.readInt32())
            case (3, 0): mediaID = try t.readInt64()
            case (4, 2): url = try t.readString()
            case (5, 2): title = try t.readString()
            case (6, 5): lastChapter = Double(try t.readFloat())
            case (7, 0): totalChapters = Int(try t.readInt32())
            case (8, 5): score = Double(try t.readFloat())
            case (9, 0): status = Int(try t.readInt32())
            case (10, 0): startedAtMs = try t.readInt64()
            case (11, 0): finishedAtMs = try t.readInt64()
            default: try t.skipField(wireType: f.wireType)
            }
        }

        guard let service = TrackerServiceID.from(mihonSyncID: syncID) else {
            warnings.append("Skipped unsupported Mihon tracker syncId \(syncID) for '\(title)'.")
            return nil
        }

        return BackupPayload.TrackingItem(
            serviceID: service.rawValue,
            remoteMediaID: String(mediaID),
            title: title,
            remoteURL: url,
            status: max(1, min(6, status)),
            lastChapterRead: lastChapter,
            totalChapters: totalChapters,
            score: score,
            startedAtMs: startedAtMs,
            finishedAtMs: finishedAtMs
        )
    }
}
