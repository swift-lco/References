import Foundation

/// How a later work relates to an earlier one. Read as "<later> <kind> <earlier>":
/// `craske2014 updates craske2008`, `schroyens2017 fails_to_replicate sevenster2013`.
public enum ReferenceLinkKind: String, Sendable, Codable, Hashable, CaseIterable {
    /// A later version of the same programme, usually by the same authors.
    case updates
    /// Takes the finding or model to a new population, species or procedure.
    case extends
    /// Builds its argument or method on the earlier work.
    case builds_on
    /// Puts a claim of the earlier work to an empirical test.
    case tests
    case replicates
    case fails_to_replicate
    /// Offers an alternative to, or argues against, the earlier work.
    case challenges
    /// Reviews or synthesises the earlier work.
    case reviews
    /// Applies the earlier theory or finding in practice or in another field.
    case applies

    public var label: String {
        rawValue.replacingOccurrences(of: "_", with: " ")
    }
}

/// What a link rests on. Hand-written links are checked against citation data
/// (`ReferenceCitationGraph.audit`), so every exception to "the later work cites the earlier
/// one" has to be declared, with a reason a reader can check.
public enum ReferenceLinkBasis: Sendable, Equatable {
    /// The later work cites the earlier one. Citation data must confirm it.
    case citation
    /// A claimed citation the data cannot decide (no DOI, no reference list). Says why.
    case unverified(String)
    /// An interpretive link: no citation is claimed. Says what connects the works.
    case conceptual(String)

    public var reason: String? {
        switch self {
        case .citation:
            return nil
        case .unverified(let reason), .conceptual(let reason):
            return reason
        }
    }
}

/// A typed, directed link between two works: the later one relates to the earlier one.
/// Declared outside the entries, so a lineage is a curated argument, not entry metadata.
public struct ReferenceLink: Sendable {
    public let later: any ReferenceProviding
    public let kind: ReferenceLinkKind
    public let earlier: any ReferenceProviding
    public let note: String?
    public let basis: ReferenceLinkBasis

    public init(
        _ later: any ReferenceProviding,
        _ kind: ReferenceLinkKind,
        _ earlier: any ReferenceProviding,
        note: String? = nil,
        basis: ReferenceLinkBasis = .citation
    ) {
        self.later = later
        self.kind = kind
        self.earlier = earlier
        self.note = note
        self.basis = basis
    }
}
