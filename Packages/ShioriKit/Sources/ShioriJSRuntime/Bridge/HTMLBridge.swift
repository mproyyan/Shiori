import Foundation
import SwiftSoup

/// `SwiftSoup`-backed handle store exposing safe CSS-selector HTML parsing to JavaScript.
public final class HTMLBridge: @unchecked Sendable {
    public let maxInputBytes: Int
    public let maxActiveDocuments: Int

    private let lock = NSLock()
    private var nextHandleID = 1
    private var documents: [Int: Document] = [:]
    private var elements: [Int: (docID: Int, element: Element)] = [:]

    public init(maxInputBytes: Int = 5 * 1024 * 1024, maxActiveDocuments: Int = 8) {
        self.maxInputBytes = max(1, maxInputBytes)
        self.maxActiveDocuments = max(1, maxActiveDocuments)
    }

    public var activeDocumentCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return documents.count
    }

    public var activeElementCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return elements.count
    }

    public func parse(html: String, baseURL: String? = nil) throws -> Int {
        let byteCount = html.utf8.count
        guard byteCount <= maxInputBytes else {
            throw RuntimeError.resourceLimitExceeded(
                "HTML input (\(byteCount) bytes) exceeds maximum allowed size of \(maxInputBytes) bytes."
            )
        }

        let document: Document
        if let baseURL, !baseURL.isEmpty {
            document = try SwiftSoup.parse(html, baseURL)
        } else {
            document = try SwiftSoup.parse(html)
        }

        lock.lock()
        defer { lock.unlock() }
        guard documents.count < maxActiveDocuments else {
            throw RuntimeError.resourceLimitExceeded(
                "Exceeded maximum of \(maxActiveDocuments) concurrent DOM documents per extension call."
            )
        }

        let docID = nextHandleID
        nextHandleID += 1
        documents[docID] = document
        return docID
    }

    public func select(handleID: Int, css: String) throws -> [Int] {
        let (docID, target) = try lookupElement(handleID: handleID)
        let matches = try target.select(css)

        lock.lock()
        defer { lock.unlock() }
        var ids: [Int] = []
        ids.reserveCapacity(matches.size())
        for element in matches.array() {
            let elemID = nextHandleID
            nextHandleID += 1
            elements[elemID] = (docID: docID, element: element)
            ids.append(elemID)
        }
        return ids
    }

    public func selectFirst(handleID: Int, css: String) throws -> Int? {
        let (docID, target) = try lookupElement(handleID: handleID)
        guard let match = try target.select(css).first() else {
            return nil
        }

        lock.lock()
        defer { lock.unlock() }
        let elemID = nextHandleID
        nextHandleID += 1
        elements[elemID] = (docID: docID, element: match)
        return elemID
    }

    public func text(handleID: Int) throws -> String {
        let (_, element) = try lookupElement(handleID: handleID)
        return try element.text()
    }

    public func ownText(handleID: Int) throws -> String {
        let (_, element) = try lookupElement(handleID: handleID)
        return element.ownText()
    }

    public func attr(handleID: Int, name: String) throws -> String {
        let (_, element) = try lookupElement(handleID: handleID)
        return try element.attr(name)
    }

    public func absUrl(handleID: Int, name: String) throws -> String {
        let (_, element) = try lookupElement(handleID: handleID)
        return try element.absUrl(name)
    }

    public func html(handleID: Int) throws -> String {
        let (_, element) = try lookupElement(handleID: handleID)
        return try element.outerHtml()
    }

    public func innerHtml(handleID: Int) throws -> String {
        let (_, element) = try lookupElement(handleID: handleID)
        return try element.html()
    }

    public func dispose(docID: Int) {
        lock.lock()
        defer { lock.unlock() }
        documents.removeValue(forKey: docID)
        elements = elements.filter { $0.value.docID != docID }
    }

    public func disposeAll() {
        lock.lock()
        defer { lock.unlock() }
        documents.removeAll(keepingCapacity: false)
        elements.removeAll(keepingCapacity: false)
    }

    private func lookupElement(handleID: Int) throws -> (docID: Int, element: Element) {
        lock.lock()
        defer { lock.unlock() }
        if let doc = documents[handleID] {
            return (docID: handleID, element: doc)
        }
        if let entry = elements[handleID] {
            return entry
        }
        throw RuntimeError.invalidBridgeArguments("Unknown or disposed HTML handle ID: \(handleID).")
    }
}
