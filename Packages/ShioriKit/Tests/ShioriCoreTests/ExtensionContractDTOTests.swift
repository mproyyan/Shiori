import Foundation
import Testing
@testable import ShioriCore

@Suite("Extension API v1.0 & Schema DTOs")
struct ExtensionContractDTOTests {
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    @Test("Decodes repo-index.v1 JSON matching Shiori-Extensions schema")
    func decodeRepoIndex() throws {
        let json = """
        {
          "indexVersion": 1,
          "name": "Shiori Community Demo Extensions",
          "description": "Public-domain demo sources",
          "website": "https://example.org",
          "issueUrl": "https://example.org/issues",
          "updatedAt": "2026-12-21T00:00:00Z",
          "signature": null,
          "extensions": [
            {
              "id": "en.example_source",
              "name": "Example Public Source",
              "versionName": "1.0.0",
              "versionCode": 10000,
              "apiVersion": "1.0",
              "minAppVersion": "1.0.0",
              "lang": "en",
              "nsfw": false,
              "supportsLatest": true,
              "allowInsecureHTTP": false,
              "baseUrl": "https://example.org",
              "entry": "bundles/en.example_source-1.0.0.js",
              "iconUrl": "icons/en.example_source.png",
              "sha256": "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef",
              "authors": ["shiori-maintainers"],
              "changelog": "Initial release.",
              "issueUrl": "https://example.org/issues",
              "deprecated": false,
              "deprecationMessage": null
            }
          ]
        }
        """

        let index = try decoder.decode(ExtensionRepoIndexDTO.self, from: Data(json.utf8))
        #expect(index.indexVersion == 1)
        #expect(index.extensions.count == 1)
        let ext = try #require(index.extensions.first)
        #expect(ext.id == "en.example_source")
        #expect(ext.baseURL == "https://example.org")
        #expect(ext.iconURL == "icons/en.example_source.png")
        #expect(ext.sha256?.count == 64)
        #expect(try decoder.decode(ExtensionRepoIndexDTO.self, from: encoder.encode(index)) == index)
    }

    @Test("Decodes MangaPageDTO, RemoteChapterDTO, RemotePageDTO, and ImageRequestDTO")
    func decodeAPIResponseDTOs() throws {
        let mangaPageJSON = """
        {
          "entries": [
            {
              "url": "/manga/1",
              "title": "Sample Manga",
              "altTitles": ["Alt Sample"],
              "author": "Writer",
              "artist": "Artist",
              "description": "Summary",
              "genres": ["Action"],
              "status": "ongoing",
              "thumbnailUrl": "https://cdn.example.org/thumb.jpg"
            }
          ],
          "hasNextPage": true
        }
        """
        let page = try decoder.decode(MangaPageDTO.self, from: Data(mangaPageJSON.utf8))
        #expect(page.hasNextPage)
        #expect(page.entries.first?.status?.domainStatus == .ongoing)
        #expect(page.entries.first?.thumbnailURL == "https://cdn.example.org/thumb.jpg")

        let chapterJSON = """
        {
          "url": "/manga/1/ch-1",
          "name": "Chapter 1",
          "chapterNumber": 1.5,
          "scanlator": "Group",
          "dateUploaded": "2026-12-01T00:00:00Z"
        }
        """
        let chapter = try decoder.decode(RemoteChapterDTO.self, from: Data(chapterJSON.utf8))
        #expect(chapter.chapterNumber == 1.5)
        #expect(chapter.dateUploaded == "2026-12-01T00:00:00Z")

        let remotePageJSON = """
        {
          "index": 0,
          "imageUrl": "https://cdn.example.org/p0.jpg",
          "pageUrl": null,
          "headers": { "Referer": "https://example.org/" }
        }
        """
        let remotePage = try decoder.decode(RemotePageDTO.self, from: Data(remotePageJSON.utf8))
        #expect(remotePage.index == 0)
        #expect(remotePage.imageURL == "https://cdn.example.org/p0.jpg")
        #expect(remotePage.pageURL == nil)

        let imageReqJSON = """
        { "url": "https://cdn.example.org/p0.jpg", "headers": { "User-Agent": "Shiori/1.0" } }
        """
        let imageReq = try decoder.decode(ImageRequestDTO.self, from: Data(imageReqJSON.utf8))
        #expect(imageReq.headers["User-Agent"] == "Shiori/1.0")
    }

    @Test("Round-trips all 8 FilterDefinition types including nested group")
    func filterDefinitionsRoundTrip() throws {
        let definitions: [FilterDefinition] = [
            .header(name: "Search Filters"),
            .separator,
            .text(key: "author", name: "Author", defaultValue: ""),
            .checkbox(key: "completed", name: "Completed Only", defaultValue: true),
            .triState(key: "action", name: "Action", defaultValue: .include),
            .select(key: "lang", name: "Language", options: ["All", "EN", "JA"], defaultIndex: 1),
            .sort(key: "sort", name: "Sort By", options: ["Title", "Updated"], defaultIndex: 0, defaultAscending: false),
            .group(key: "genres", name: "Genres", children: [
                .triState(key: "drama", name: "Drama", defaultValue: .exclude),
                .checkbox(key: "colored", name: "Full Color", defaultValue: false)
            ])
        ]

        let data = try encoder.encode(definitions)
        let decoded = try decoder.decode([FilterDefinition].self, from: data)
        #expect(decoded == definitions)
    }

    @Test("Round-trips all 5 FilterValue types")
    func filterValuesRoundTrip() throws {
        let values: [FilterValue] = [
            .text(key: "author", value: "Tolkien"),
            .checkbox(key: "completed", value: true),
            .triState(key: "action", value: .exclude),
            .select(key: "lang", index: 2),
            .sort(key: "sort", index: 1, ascending: true)
        ]

        let data = try encoder.encode(values)
        let decoded = try decoder.decode([FilterValue].self, from: data)
        #expect(decoded == values)
    }

    @Test("Rejects unknown filter definition and filter value types")
    func rejectsUnknownFilterTypes() {
        let badDef = Data(#"{"type":"slider","key":"x","name":"X"}"#.utf8)
        let badVal = Data(#"{"type":"range","key":"x","value":5}"#.utf8)
        #expect(throws: DecodingError.self) {
            _ = try decoder.decode(FilterDefinition.self, from: badDef)
        }
        #expect(throws: DecodingError.self) {
            _ = try decoder.decode(FilterValue.self, from: badVal)
        }
    }

    @Test("Rejects missing required keys in RemoteMangaDTO")
    func rejectsMissingRequiredFields() {
        let missingTitle = Data(#"{"url":"/manga/1"}"#.utf8)
        #expect(throws: DecodingError.self) {
            _ = try decoder.decode(RemoteMangaDTO.self, from: missingTitle)
        }
    }
}
