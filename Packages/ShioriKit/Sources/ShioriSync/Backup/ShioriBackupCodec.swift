import Foundation

/// Encodes and decodes Shiori's native gzipped Protobuf `.shioribk` archive format.
enum ShioriBackupCodec {
    static let currentSchemaVersion: UInt32 = 1

    static func encode(_ payload: BackupPayload) throws -> Data {
        var writer = ProtobufWireWriter(capacity: max(1024, payload.manga.count * 256))
        writer.writeUInt32Field(tag: 1, value: currentSchemaVersion, omitIfZero: false)
        writer.writeInt64Field(tag: 2, value: payload.createdAtMs, omitIfZero: false)
        writer.writeStringField(tag: 3, value: payload.appVersion)

        for category in payload.categories {
            writer.writeMessageField(tag: 10) { msg in
                msg.writeStringField(tag: 1, value: category.name)
                msg.writeInt64Field(tag: 2, value: category.sortOrder, omitIfZero: false)
            }
        }

        for source in payload.sources {
            writer.writeMessageField(tag: 11) { msg in
                msg.writeStringField(tag: 1, value: source.id)
                msg.writeStringField(tag: 2, value: source.name)
                msg.writeStringField(tag: 3, value: source.lang)
                if let baseURL = source.baseURL {
                    msg.writeStringField(tag: 4, value: baseURL)
                }
                msg.writeBoolField(tag: 5, value: source.isEnabled, omitIfFalse: false)
            }
        }

        for repo in payload.repos {
            writer.writeMessageField(tag: 12) { msg in
                msg.writeStringField(tag: 1, value: repo.url)
                if let name = repo.name {
                    msg.writeStringField(tag: 2, value: name)
                }
            }
        }

        for item in payload.manga {
            writer.writeMessageField(tag: 13) { m in
                m.writeStringField(tag: 1, value: item.sourceID)
                m.writeStringField(tag: 2, value: item.url)
                m.writeStringField(tag: 3, value: item.title)
                for alt in item.altTitles { m.writeStringField(tag: 4, value: alt) }
                if let author = item.author { m.writeStringField(tag: 5, value: author) }
                if let artist = item.artist { m.writeStringField(tag: 6, value: artist) }
                if let description = item.description { m.writeStringField(tag: 7, value: description) }
                for genre in item.genres { m.writeStringField(tag: 8, value: genre) }
                m.writeInt32Field(tag: 9, value: Int32(item.status))
                if let thumb = item.thumbnailURL { m.writeStringField(tag: 10, value: thumb) }
                m.writeBoolField(tag: 11, value: item.isFavorite, omitIfFalse: false)
                m.writeInt64Field(tag: 12, value: item.dateAddedMs)
                m.writeInt32Field(tag: 13, value: Int32(item.readingModeOverride), omitIfZero: false)
                for order in item.categoryOrders {
                    m.writeInt64Field(tag: 14, value: order, omitIfZero: false)
                }
                for ch in item.chapters {
                    m.writeMessageField(tag: 15) { c in
                        c.writeStringField(tag: 1, value: ch.url)
                        c.writeStringField(tag: 2, value: ch.name)
                        c.writeDoubleField(tag: 3, value: ch.chapterNumber, omitIfZero: false)
                        if let scanlator = ch.scanlator { c.writeStringField(tag: 4, value: scanlator) }
                        c.writeInt64Field(tag: 5, value: ch.dateUploadedMs)
                        c.writeInt64Field(tag: 6, value: ch.dateFetchedMs)
                        c.writeInt64Field(tag: 7, value: ch.sourceOrder, omitIfZero: false)
                        c.writeBoolField(tag: 8, value: ch.isRead)
                        c.writeBoolField(tag: 9, value: ch.isBookmarked)
                        c.writeInt64Field(tag: 10, value: ch.lastPageRead)
                    }
                }
                for h in item.history {
                    m.writeMessageField(tag: 16) { hist in
                        hist.writeStringField(tag: 1, value: h.chapterURL)
                        hist.writeInt64Field(tag: 2, value: h.lastReadMs)
                        hist.writeInt64Field(tag: 3, value: h.durationSeconds)
                    }
                }
                for t in item.tracking {
                    m.writeMessageField(tag: 17) { tr in
                        tr.writeStringField(tag: 1, value: t.serviceID)
                        tr.writeStringField(tag: 2, value: t.remoteMediaID)
                        tr.writeStringField(tag: 3, value: t.title)
                        if let remoteURL = t.remoteURL { tr.writeStringField(tag: 4, value: remoteURL) }
                        tr.writeInt32Field(tag: 5, value: Int32(t.status))
                        tr.writeDoubleField(tag: 6, value: t.lastChapterRead)
                        if let total = t.totalChapters { tr.writeInt32Field(tag: 7, value: Int32(total)) }
                        tr.writeDoubleField(tag: 8, value: t.score)
                        tr.writeInt64Field(tag: 9, value: t.startedAtMs)
                        tr.writeInt64Field(tag: 10, value: t.finishedAtMs)
                    }
                }
            }
        }

        for (key, value) in payload.preferences.sorted(by: { $0.key < $1.key }) {
            // Never serialize sensitive secret keys into backups.
            let lower = key.lowercased()
            if lower.contains("token") || lower.contains("cookie") || lower.contains("secret") || lower.contains("password") {
                continue
            }
            writer.writeMapEntry(tag: 14, key: key, value: value)
        }

        return try GzipCodec.compress(writer.data)
    }

    static func decode(_ compressedData: Data) throws -> BackupPayload {
        let raw = GzipCodec.isGzipped(compressedData) ? try GzipCodec.decompress(compressedData) : compressedData
        var reader = ProtobufWireReader(data: raw)
        var payload = BackupPayload(format: .shioribk, schemaVersion: 0, createdAtMs: 0, appVersion: "")

        while let field = try reader.nextField() {
            switch (field.tag, field.wireType) {
            case (1, 0):
                payload.schemaVersion = Int(try reader.readUInt32())
            case (2, 0):
                payload.createdAtMs = try reader.readInt64()
            case (3, 2):
                payload.appVersion = try reader.readString()
            case (10, 2):
                var msg = try reader.readNestedReader()
                var name = ""
                var sortOrder: Int64 = 0
                while let sub = try msg.nextField() {
                    switch (sub.tag, sub.wireType) {
                    case (1, 2): name = try msg.readString()
                    case (2, 0): sortOrder = try msg.readInt64()
                    default: try msg.skipField(wireType: sub.wireType)
                    }
                }
                payload.categories.append(.init(name: name, sortOrder: sortOrder))
            case (11, 2):
                var msg = try reader.readNestedReader()
                var item = BackupPayload.SourceItem(id: "", name: "", lang: "en", baseURL: nil, isEnabled: true)
                while let sub = try msg.nextField() {
                    switch (sub.tag, sub.wireType) {
                    case (1, 2): item.id = try msg.readString()
                    case (2, 2): item.name = try msg.readString()
                    case (3, 2): item.lang = try msg.readString()
                    case (4, 2): item.baseURL = try msg.readString()
                    case (5, 0): item.isEnabled = try msg.readBool()
                    default: try msg.skipField(wireType: sub.wireType)
                    }
                }
                if !item.id.isEmpty { payload.sources.append(item) }
            case (12, 2):
                var msg = try reader.readNestedReader()
                var url = ""
                var name: String?
                while let sub = try msg.nextField() {
                    switch (sub.tag, sub.wireType) {
                    case (1, 2): url = try msg.readString()
                    case (2, 2): name = try msg.readString()
                    default: try msg.skipField(wireType: sub.wireType)
                    }
                }
                if !url.isEmpty { payload.repos.append(.init(url: url, name: name)) }
            case (13, 2):
                var msg = try reader.readNestedReader()
                payload.manga.append(try decodeManga(&msg))
            case (14, 2):
                var msg = try reader.readNestedReader()
                var k = ""
                var v = ""
                while let sub = try msg.nextField() {
                    switch (sub.tag, sub.wireType) {
                    case (1, 2): k = try msg.readString()
                    case (2, 2): v = try msg.readString()
                    default: try msg.skipField(wireType: sub.wireType)
                    }
                }
                if !k.isEmpty { payload.preferences[k] = v }
            default:
                try reader.skipField(wireType: field.wireType)
            }
        }

        guard payload.schemaVersion == Int(currentSchemaVersion) else {
            throw BackupError.unsupportedSchemaVersion(payload.schemaVersion)
        }
        return payload
    }

    private static func decodeManga(_ msg: inout ProtobufWireReader) throws -> BackupPayload.MangaItem {
        var item = BackupPayload.MangaItem(sourceID: "", url: "", title: "")
        while let sub = try msg.nextField() {
            switch (sub.tag, sub.wireType) {
            case (1, 2): item.sourceID = try msg.readString()
            case (2, 2): item.url = try msg.readString()
            case (3, 2): item.title = try msg.readString()
            case (4, 2): item.altTitles.append(try msg.readString())
            case (5, 2): item.author = try msg.readString()
            case (6, 2): item.artist = try msg.readString()
            case (7, 2): item.description = try msg.readString()
            case (8, 2): item.genres.append(try msg.readString())
            case (9, 0): item.status = Int(try msg.readInt32())
            case (10, 2): item.thumbnailURL = try msg.readString()
            case (11, 0): item.isFavorite = try msg.readBool()
            case (12, 0): item.dateAddedMs = try msg.readInt64()
            case (13, 0): item.readingModeOverride = Int(try msg.readInt32())
            case (14, _): item.categoryOrders.append(contentsOf: try msg.readPackedInt64s(wireType: sub.wireType))
            case (15, 2):
                var chReader = try msg.readNestedReader()
                item.chapters.append(try decodeChapter(&chReader))
            case (16, 2):
                var hReader = try msg.readNestedReader()
                var hist = BackupPayload.HistoryItem(chapterURL: "", lastReadMs: 0, durationSeconds: 0)
                while let f = try hReader.nextField() {
                    switch (f.tag, f.wireType) {
                    case (1, 2): hist.chapterURL = try hReader.readString()
                    case (2, 0): hist.lastReadMs = try hReader.readInt64()
                    case (3, 0): hist.durationSeconds = try hReader.readInt64()
                    default: try hReader.skipField(wireType: f.wireType)
                    }
                }
                item.history.append(hist)
            case (17, 2):
                var tReader = try msg.readNestedReader()
                var tr = BackupPayload.TrackingItem(
                    serviceID: "", remoteMediaID: "", title: "", remoteURL: nil,
                    status: 1, lastChapterRead: 0, totalChapters: nil, score: 0, startedAtMs: 0, finishedAtMs: 0
                )
                while let f = try tReader.nextField() {
                    switch (f.tag, f.wireType) {
                    case (1, 2): tr.serviceID = try tReader.readString()
                    case (2, 2): tr.remoteMediaID = try tReader.readString()
                    case (3, 2): tr.title = try tReader.readString()
                    case (4, 2): tr.remoteURL = try tReader.readString()
                    case (5, 0): tr.status = Int(try tReader.readInt32())
                    case (6, 1): tr.lastChapterRead = try tReader.readDouble()
                    case (7, 0): tr.totalChapters = Int(try tReader.readInt32())
                    case (8, 1): tr.score = try tReader.readDouble()
                    case (9, 0): tr.startedAtMs = try tReader.readInt64()
                    case (10, 0): tr.finishedAtMs = try tReader.readInt64()
                    default: try tReader.skipField(wireType: f.wireType)
                    }
                }
                item.tracking.append(tr)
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
            case (3, 1): ch.chapterNumber = try c.readDouble()
            case (4, 2): ch.scanlator = try c.readString()
            case (5, 0): ch.dateUploadedMs = try c.readInt64()
            case (6, 0): ch.dateFetchedMs = try c.readInt64()
            case (7, 0): ch.sourceOrder = try c.readInt64()
            case (8, 0): ch.isRead = try c.readBool()
            case (9, 0): ch.isBookmarked = try c.readBool()
            case (10, 0): ch.lastPageRead = try c.readInt64()
            default: try c.skipField(wireType: f.wireType)
            }
        }
        return ch
    }
}
