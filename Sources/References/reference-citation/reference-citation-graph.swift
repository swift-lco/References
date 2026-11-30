import Foundation

/// Where a reference list came from.
public enum ReferenceCitationSource: String, Sendable, Codable, Hashable, CaseIterable {
    /// Crossref `reference[].DOI`, deposited by the publisher.
    case crossref
    /// OpenAlex `referenced_works`, mapped to DOIs.
    case openalex
}

/// A work's reference list as fetched: the DOIs it cites. Works cited without a DOI are not in
/// `dois`; some of those are in `matched`, resolved to this bibliography by author, year and title
/// (weaker evidence, kept apart so it stays visible).
public struct ReferenceCitedWorks: Sendable {
    public let sources: [ReferenceCitationSource]
    public let dois: Set<ReferenceDOI>
    public let matched: Set<ReferenceDOI>

    public init(
        sources: [ReferenceCitationSource],
        dois: Set<ReferenceDOI>,
        matched: Set<ReferenceDOI> = []
    ) {
        self.sources = sources
        self.dois = dois
        self.matched = matched
    }

    /// Generated tables store each list as one space-separated string; entries that are not
    /// DOIs are dropped.
    public init(
        sources: [ReferenceCitationSource],
        dois: String,
        matched: String = ""
    ) {
        self.init(
            sources: sources,
            dois: Self.parse(dois),
            matched: Self.parse(matched)
        )
    }

    /// Everything the work cites: DOI-listed and matched.
    public var all: Set<ReferenceDOI> {
        dois.union(matched)
    }

    private static func parse(
        _ list: String
    ) -> Set<ReferenceDOI> {
        Set(list.split(separator: " ").compactMap { try? ReferenceDOI(String($0)) })
    }
}

/// Citations between the works of a collection, resolved by normalized DOI: A cites B when
/// B's DOI is in A's fetched reference list. Deterministic; nothing is inferred.
public struct ReferenceCitationGraph: Sendable {
    public let references: [any ReferenceProviding]
    public let cited: [String: ReferenceCitedWorks]
    private let idByDOI: [ReferenceDOI: String]
    private let byID: [String: any ReferenceProviding]
    private let citesIDs: [String: [String]]
    private let citedByIDs: [String: [String]]

    /// - Parameter cited: reference lists keyed by `public_name_or_id`.
    public init(
        references: [any ReferenceProviding],
        cited: [String: ReferenceCitedWorks]
    ) {
        var seen: Set<String> = []
        let references = references.filter { seen.insert($0.public_name_or_id).inserted }

        var idByDOI: [ReferenceDOI: String] = [:]
        var byID: [String: any ReferenceProviding] = [:]

        for reference in references {
            byID[reference.public_name_or_id] = reference

            if let doi = reference.data.normalizedDOI, idByDOI[doi] == nil {
                idByDOI[doi] = reference.public_name_or_id
            }
        }

        var citesIDs: [String: [String]] = [:]
        var citedByIDs: [String: [String]] = [:]

        for reference in references {
            let id = reference.public_name_or_id

            guard let list = cited[id] else {
                continue
            }

            let targets = Set(list.all.compactMap { idByDOI[$0] }).subtracting([id]).sorted()
            citesIDs[id] = targets

            for target in targets {
                citedByIDs[target, default: []].append(id)
            }
        }

        self.references = references
        self.cited = cited
        self.idByDOI = idByDOI
        self.byID = byID
        self.citesIDs = citesIDs
        self.citedByIDs = citedByIDs.mapValues { $0.sorted() }
    }

    /// Whether a reference list was fetched for the work (else `cites` is unknown, not empty).
    public func hasReferenceList(
        _ reference: any ReferenceProviding
    ) -> Bool {
        cited[reference.public_name_or_id] != nil
    }

    /// Works in the collection that `reference` cites, oldest first.
    public func cites(
        _ reference: any ReferenceProviding
    ) -> [any ReferenceProviding] {
        chronological(citesIDs[reference.public_name_or_id] ?? [])
    }

    /// Works in the collection that cite `reference`, oldest first.
    public func citedBy(
        _ reference: any ReferenceProviding
    ) -> [any ReferenceProviding] {
        chronological(citedByIDs[reference.public_name_or_id] ?? [])
    }

    public var edgeCount: Int {
        citesIDs.values.reduce(0) { $0 + $1.count }
    }

    /// What the citation data says about "`later` cites `earlier`".
    public func check(
        _ later: any ReferenceProviding,
        cites earlier: any ReferenceProviding
    ) -> ReferenceCitationCheck {
        guard let list = cited[later.public_name_or_id] else {
            return .undecidable(.noReferenceList(later.public_name_or_id))
        }

        guard let doi = earlier.data.normalizedDOI else {
            return .undecidable(.noDOI(earlier.public_name_or_id))
        }

        return list.all.contains(doi) ? .confirmed : .notCited
    }

    private func chronological(
        _ ids: [String]
    ) -> [any ReferenceProviding] {
        ids
            .compactMap { byID[$0] }
            .sorted {
                ($0.data.dateISO8601 ?? "9999", $0.public_name_or_id) < ($1.data.dateISO8601 ?? "9999", $1.public_name_or_id)
            }
    }
}

public enum ReferenceCitationCheck: Sendable, Equatable {
    /// The later work's reference list contains the earlier work's DOI.
    case confirmed
    /// The later work's reference list is known and does not contain it.
    case notCited
    case undecidable(Reason)

    public enum Reason: Sendable, Equatable {
        case noReferenceList(String)
        case noDOI(String)
    }
}
