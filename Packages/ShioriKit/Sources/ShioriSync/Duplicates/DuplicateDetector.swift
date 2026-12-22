import Foundation
import ShioriCore

/// Detects duplicate library entries using exact tracker ID matches and normalized fuzzy title scoring.
public enum DuplicateDetector {
    public static func normalizeTitle(_ title: String) -> String {
        // NFKC compatibility fold + lowercase + diacritic stripping.
        let folded = title
            .precomposedStringWithCompatibilityMapping
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .lowercased()

        // Strip bracketed noise like [Digital], (Official), etc.
        var cleaned = stripRegex(in: folded, pattern: #"\[[^\]]*\]|\([^\)]*\)"#)
        // Strip trailing volume markers like "vol. 1" / "volume 2".
        cleaned = stripRegex(in: cleaned, pattern: #"\bvol(?:ume)?\.?\s*\d+\b"#)

        let scalars = cleaned.unicodeScalars.map { scalar -> Character in
            if CharacterSet.alphanumerics.contains(scalar) {
                return Character(scalar)
            }
            return " "
        }
        return String(scalars)
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
    }

    public static func tokenJaccard(_ a: String, _ b: String) -> Double {
        let tokensA = Set(a.split(separator: " ").map(String.init))
        let tokensB = Set(b.split(separator: " ").map(String.init))
        guard !tokensA.isEmpty || !tokensB.isEmpty else { return 0 }
        let intersection = tokensA.intersection(tokensB).count
        let union = tokensA.union(tokensB).count
        return union == 0 ? 0 : Double(intersection) / Double(union)
    }

    public static func levenshteinRatio(_ a: String, _ b: String) -> Double {
        let arrA = Array(a)
        let arrB = Array(b)
        if arrA.isEmpty && arrB.isEmpty { return 1.0 }
        let maxLen = max(arrA.count, arrB.count)
        guard maxLen > 0 else { return 0 }

        var previous = Array(0...arrB.count)
        var current = [Int](repeating: 0, count: arrB.count + 1)

        for i in 1...arrA.count {
            current[0] = i
            for j in 1...arrB.count {
                let cost = arrA[i - 1] == arrB[j - 1] ? 0 : 1
                current[j] = min(
                    previous[j] + 1,
                    current[j - 1] + 1,
                    previous[j - 1] + cost
                )
            }
            swap(&previous, &current)
        }
        return 1.0 - (Double(previous[arrB.count]) / Double(maxLen))
    }

    public static func findDuplicates(
        manga: [Manga],
        bindings: [TrackerBinding],
        chapterStats: [Int64: (total: Int, read: Int)] = [:],
        ignoredPairs: Set<String> = []
    ) -> [DuplicateCandidate] {
        let items = manga.filter { $0.id != nil }
        guard items.count >= 2 else { return [] }

        var trackerKeysByMangaID: [Int64: Set<String>] = [:]
        for binding in bindings {
            let key = "\(binding.serviceID.rawValue):\(binding.remoteMediaID)"
            trackerKeysByMangaID[binding.mangaID, default: []].insert(key)
        }

        let normalizedByMangaID: [Int64: [String]] = Dictionary(uniqueKeysWithValues: items.compactMap { m in
            guard let id = m.id else { return nil }
            let variants = ([m.title] + m.altTitles)
                .map(normalizeTitle)
                .filter { !$0.isEmpty }
            return (id, Array(Set(variants)))
        })

        var candidates: [DuplicateCandidate] = []

        for i in 0..<items.count {
            for j in (i + 1)..<items.count {
                let a = items[i]
                let b = items[j]
                guard let idA = a.id, let idB = b.id else { continue }

                let low = min(idA, idB)
                let high = max(idA, idB)
                let pairKey = "\(low):\(high)"
                if ignoredPairs.contains(pairKey) { continue }

                if let match = evaluatePair(
                    idA: idA,
                    idB: idB,
                    trackerKeys: trackerKeysByMangaID,
                    normalizedTitles: normalizedByMangaID
                ) {
                    let statsA = chapterStats[idA] ?? (0, 0)
                    let statsB = chapterStats[idB] ?? (0, 0)
                    candidates.append(
                        DuplicateCandidate(
                            id: pairKey,
                            mangaA: a,
                            mangaB: b,
                            confidence: match.confidence,
                            reason: match.reason,
                            chapterCountA: statsA.total,
                            chapterCountB: statsB.total,
                            readCountA: statsA.read,
                            readCountB: statsB.read
                        )
                    )
                }
            }
        }

        return candidates.sorted {
            if $0.confidence != $1.confidence {
                return $0.confidence > $1.confidence
            }
            return $0.mangaA.title.localizedCaseInsensitiveCompare($1.mangaA.title) == .orderedAscending
        }
    }

    private static func evaluatePair(
        idA: Int64,
        idB: Int64,
        trackerKeys: [Int64: Set<String>],
        normalizedTitles: [Int64: [String]]
    ) -> (confidence: Double, reason: String)? {
        if let keysA = trackerKeys[idA],
           let keysB = trackerKeys[idB],
           !keysA.isDisjoint(with: keysB) {
            return (1.0, "Exact tracker ID match")
        }

        let titlesA = normalizedTitles[idA] ?? []
        let titlesB = normalizedTitles[idB] ?? []

        var bestScore = 0.0
        var bestReason = ""

        for tA in titlesA {
            for tB in titlesB {
                if tA == tB {
                    return (0.98, "Exact normalized title match")
                }
                let jaccard = tokenJaccard(tA, tB)
                if jaccard >= 0.80 && jaccard > bestScore {
                    bestScore = jaccard
                    bestReason = "Similar title words (\(Int((jaccard * 100).rounded()))%)"
                }
                let lev = levenshteinRatio(tA, tB)
                if lev >= 0.88 && lev > bestScore {
                    bestScore = lev
                    bestReason = "Similar title spelling (\(Int((lev * 100).rounded()))%)"
                }
            }
        }

        return bestScore > 0 ? (bestScore, bestReason) : nil
    }

    private static func stripRegex(in text: String, pattern: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.stringByReplacingMatches(in: text, range: range, withTemplate: " ")
    }
}
