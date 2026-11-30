import Foundation

/// A lineage link whose declared basis the citation data does not support.
public struct ReferenceLinkProblem: Sendable, CustomStringConvertible {
    public enum Kind: Sendable, Equatable {
        /// Declared `.citation`, but the later work's reference list does not contain the earlier one.
        case notCited
        /// Declared `.citation`, but the data cannot decide; declare `.unverified(reason)`.
        case undecidable(ReferenceCitationCheck.Reason)
        /// Declared `.unverified`, but the data decides: it is not cited. Make it `.conceptual` or drop it.
        case contradicted
        /// Declared `.unverified` or `.conceptual`, but the data confirms the citation. Make it `.citation`.
        case staleExemption
    }

    public let link: ReferenceLink
    public let kind: Kind

    public var description: String {
        let pair = "\(link.later.public_name_or_id) \(link.kind.rawValue) \(link.earlier.public_name_or_id)"

        switch kind {
        case .notCited:
            return "\(pair): declared a citation, but the reference list does not contain it"
        case .undecidable(.noDOI(let id)):
            return "\(pair): \(id) has no DOI; declare .unverified(reason)"
        case .undecidable(.noReferenceList(let id)):
            return "\(pair): no reference list for \(id); declare .unverified(reason)"
        case .contradicted:
            return "\(pair): declared unverified, but the reference list is known and does not contain it"
        case .staleExemption:
            return "\(pair): the citation is confirmed; declare it as .citation"
        }
    }
}

public extension ReferenceCitationGraph {
    /// Every link of `lineage` whose declared basis the data does not support. Empty means
    /// each `.citation` link is a confirmed citation and each exemption is still needed.
    func audit(
        _ lineage: ReferenceLineage
    ) -> [ReferenceLinkProblem] {
        lineage.links.compactMap { link in
            let check = check(link.later, cites: link.earlier)

            switch (link.basis, check) {
            case (.citation, .confirmed),
                 (.unverified, .undecidable),
                 (.conceptual, .notCited),
                 (.conceptual, .undecidable):
                return nil

            case (.citation, .notCited):
                return ReferenceLinkProblem(link: link, kind: .notCited)

            case (.citation, .undecidable(let reason)):
                return ReferenceLinkProblem(link: link, kind: .undecidable(reason))

            case (.unverified, .notCited):
                return ReferenceLinkProblem(link: link, kind: .contradicted)

            case (.unverified, .confirmed),
                 (.conceptual, .confirmed):
                return ReferenceLinkProblem(link: link, kind: .staleExemption)
            }
        }
    }
}
