import Foundation

public nonisolated enum FuzzyMatcher {
    public struct ScoredApp: Sendable {
        public let app: AppItem
        public let score: Int
    }

    public static func search(
        query rawQuery: String,
        apps: [AppItem],
        launchCounts: [String: Int],
        limit: Int = 10
    ) -> [AppItem] {
        let query = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return [] }

        var scored: [ScoredApp] = []
        scored.reserveCapacity(min(apps.count, 32))

        for app in apps {
            guard let baseScore = bestScore(query: query, app: app) else { continue }
            let launches = launchCounts[app.id] ?? 0
            let frecencyBoost = min(launches * 18, 260)
            scored.append(ScoredApp(app: app, score: baseScore + frecencyBoost))
        }

        scored.sort { lhs, rhs in
            if lhs.score != rhs.score {
                return lhs.score > rhs.score
            }
            if lhs.app.name.count != rhs.app.name.count {
                return lhs.app.name.count < rhs.app.name.count
            }
            return lhs.app.name.localizedCaseInsensitiveCompare(rhs.app.name) == .orderedAscending
        }

        return Array(scored.prefix(limit).map(\.app))
    }

    private static func bestScore(query: String, app: AppItem) -> Int? {
        var best: Int?

        func consider(_ score: Int) {
            if let existing = best {
                if score > existing { best = score }
            } else {
                best = score
            }
        }

        for (index, key) in app.primaryKeys.enumerated() {
            let primaryBonus = index == 0 ? 25 : 0
            if key == query {
                consider(1000 + primaryBonus)
                continue
            }
            if key.hasPrefix(query) {
                let lengthPenalty = min(key.count - query.count, 40)
                consider(860 + primaryBonus - lengthPenalty)
                continue
            }
            if let wordScore = wordPrefixScore(query: query, target: key) {
                consider(wordScore + primaryBonus)
            }
            if let range = key.range(of: query) {
                let offset = key.distance(from: key.startIndex, to: range.lowerBound)
                consider(560 + primaryBonus - min(offset * 4, 80))
            }
            if let fuzzy = subsequenceScore(query: query, target: key) {
                consider(fuzzy + primaryBonus)
            }
        }

        for acronym in app.acronymKeys {
            if acronym == query {
                consider(840)
            } else if acronym.hasPrefix(query) {
                let lengthPenalty = min(acronym.count - query.count, 30)
                consider(790 - lengthPenalty)
            } else if let fuzzy = subsequenceScore(query: query, target: acronym) {
                consider(fuzzy + 40)
            }
        }

        return best
    }

    private static func wordPrefixScore(query: String, target: String) -> Int? {
        let words = target.split(whereSeparator: { $0 == " " || $0 == "-" || $0 == "_" })
        guard words.count > 1 else { return nil }
        for (idx, word) in words.enumerated() where idx > 0 {
            if word.hasPrefix(query) {
                return 670 - min(idx * 15, 60)
            }
        }
        return nil
    }

    private static func subsequenceScore(query: String, target: String) -> Int? {
        let qChars = Array(query)
        let tChars = Array(target)
        guard qChars.count <= tChars.count else { return nil }

        var qi = 0
        var ti = 0
        var score = 260
        var consecutive = 0
        var firstMatchIndex = -1

        while qi < qChars.count && ti < tChars.count {
            if qChars[qi] == tChars[ti] {
                if firstMatchIndex == -1 { firstMatchIndex = ti }
                if ti == 0 || tChars[ti - 1] == " " || tChars[ti - 1] == "-" || tChars[ti - 1] == "_" {
                    score += 24
                }
                consecutive += 1
                score += min(consecutive * 12, 48)
                qi += 1
            } else {
                consecutive = 0
            }
            ti += 1
        }

        guard qi == qChars.count else { return nil }
        let spreadPenalty = min((ti - firstMatchIndex) * 2, 80)
        return max(120, score - spreadPenalty)
    }
}
