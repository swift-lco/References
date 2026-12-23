import Foundation

public extension ReferenceData {
    /// `"Craske et al. (2014)"`, `"Völter & Huber (2021)"`, `"Nader (2000)"`.
    var shortCitation: String {
        let families = authors?.values.compactMap(\.family) ?? []
        let who: String

        switch families.count {
        case 0:
            who = authors?.original ?? title

        case 1:
            who = families[0]

        case 2:
            who = "\(families[0]) & \(families[1])"

        default:
            who = "\(families[0]) et al."
        }

        let year = dateISO8601.map { String($0.prefix(4)) } ?? "n.d."

        return "\(who) (\(year))"
    }
}

/// A work related to another by shared tags.
public struct ReferenceMatch: Sendable {
    public let reference: any ReferenceProviding
    /// Blended similarity, 0...1 (see `ReferenceSimilarity`).
    public let score: Double
    /// Shared tag ids, most informative (rarest) first.
    public let sharedTagIDs: [String]
}

/// Similarity over a set of works. A work must share at least one tag to count; the score
/// blends weighted Jaccard over tags, title words and author family names, each term weighted
/// by how rare it is (log N / df), so sharing `prediction_error` or "amygdala" counts for more
/// than sharing `learning_theory` or "training". Title and authors separate works whose tag
/// sets are identical; remaining ties go to the work closest in year, then id.
/// Weights are computed once; build one and query it per work.
public struct ReferenceSimilarity: Sendable {
    public struct Weights: Sendable {
        public var tags: Double
        public var title: Double
        public var authors: Double

        public init(
            tags: Double = 0.75,
            title: Double = 0.15,
            authors: Double = 0.10
        ) {
            self.tags = tags
            self.title = title
            self.authors = authors
        }
    }

    private struct Features: Sendable {
        let tags: Set<String>
        let title: Set<String>
        let authors: Set<String>
        let year: Int?
    }

    public let items: [any ReferenceProviding]
    public let weights: Weights
    private let features: [Features]
    private let tagWeights: [String: Double]
    private let titleWeights: [String: Double]
    private let authorWeights: [String: Double]

    public init(
        _ references: [any ReferenceProviding],
        weights: Weights = .init()
    ) {
        var seen: Set<String> = []
        let items = references.filter { seen.insert($0.public_name_or_id).inserted }
        let features = items.map(Self.features)

        self.items = items
        self.weights = weights
        self.features = features
        self.tagWeights = Self.rarity(features.map(\.tags))
        self.titleWeights = Self.rarity(features.map(\.title))
        self.authorWeights = Self.rarity(features.map(\.authors))
    }

    public func weight(
        ofTag tagID: String
    ) -> Double {
        tagWeights[tagID] ?? 0
    }

    /// Up to `limit` works most similar to `reference`, best first. Works scoring below
    /// `minimumScore` are left out.
    public func related(
        to reference: any ReferenceProviding,
        limit: Int = 5,
        minimumScore: Double = 0
    ) -> [ReferenceMatch] {
        let own = Self.features(reference)
        let id = reference.public_name_or_id

        guard !own.tags.isEmpty, limit > 0 else {
            return []
        }

        var candidates: [(match: ReferenceMatch, distance: Int)] = []

        for (index, item) in items.enumerated() where item.public_name_or_id != id {
            let other = features[index]
            let sharedTags = own.tags.intersection(other.tags)

            guard !sharedTags.isEmpty else {
                continue
            }

            let score = weights.tags * Self.jaccard(own.tags, other.tags, tagWeights)
                + weights.title * Self.jaccard(own.title, other.title, titleWeights)
                + weights.authors * Self.jaccard(own.authors, other.authors, authorWeights)

            guard score > 0, score >= minimumScore else {
                continue
            }

            let distance: Int
            if let a = own.year, let b = other.year {
                distance = abs(a - b)
            } else {
                distance = .max
            }

            candidates.append(
                (
                    ReferenceMatch(
                        reference: item,
                        score: score,
                        sharedTagIDs: sharedTags.sorted {
                            (weight(ofTag: $0), $1) > (weight(ofTag: $1), $0)
                        }
                    ),
                    distance
                )
            )
        }

        return candidates
            .sorted { lhs, rhs in
                if lhs.match.score != rhs.match.score {
                    return lhs.match.score > rhs.match.score
                }

                if lhs.distance != rhs.distance {
                    return lhs.distance < rhs.distance
                }

                return lhs.match.reference.public_name_or_id < rhs.match.reference.public_name_or_id
            }
            .prefix(limit)
            .map(\.match)
    }

    // MARK: - Features

    private static let stopwords: Set<String> = [
        "about", "among", "analysis", "based", "between", "canine", "does", "dogs", "domestic",
        "during", "effect", "effects", "evidence", "from", "into", "over", "review", "role",
        "study", "that", "their", "this", "toward", "towards", "under", "using", "with", "within",
    ]

    private static func features(
        _ reference: any ReferenceProviding
    ) -> Features {
        let data = reference.data

        let words = data.title
            .lowercased()
            .split { !$0.isLetter }
            .map(String.init)
            .filter { $0.count >= 4 && !stopwords.contains($0) }

        let families = (data.authors?.values ?? [])
            .compactMap(\.family)
            .map { $0.lowercased() }

        return Features(
            tags: Set(reference.tags.ids),
            title: Set(words),
            authors: Set(families),
            year: data.dateISO8601.flatMap { Int($0.prefix(4)) }
        )
    }

    private static func rarity(
        _ sets: [Set<String>]
    ) -> [String: Double] {
        let total = Double(max(sets.count, 1))
        var frequency: [String: Int] = [:]

        for set in sets {
            for value in set {
                frequency[value, default: 0] += 1
            }
        }

        return frequency.mapValues { log(total / Double(max($0, 1))) }
    }

    private static func jaccard(
        _ a: Set<String>,
        _ b: Set<String>,
        _ weights: [String: Double]
    ) -> Double {
        let union = sum(a.union(b), weights)

        guard union > 0 else {
            return 0
        }

        return sum(a.intersection(b), weights) / union
    }

    /// Smallest first: a set's own order changes per process, and with it the
    /// rounding of the sum, which would reorder works that tie.
    private static func sum(
        _ values: Set<String>,
        _ weights: [String: Double]
    ) -> Double {
        values.map { weights[$0] ?? 0 }.sorted().reduce(0, +)
    }
}

public extension ReferenceCollection {
    /// One-off query; build a `ReferenceSimilarity` to query many works.
    func related(
        to reference: any ReferenceProviding,
        limit: Int = 5,
        minimumScore: Double = 0
    ) -> [ReferenceMatch] {
        ReferenceSimilarity(items).related(
            to: reference,
            limit: limit,
            minimumScore: minimumScore
        )
    }
}
