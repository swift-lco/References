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

public extension ReferenceCollection {
    /// Works that share the most informative tags with `reference`: weighted Jaccard,
    /// each tag weighted by how rare it is in the collection (log N / df), so sharing
    /// `prediction_error` counts for more than sharing `learning_theory`.
    func related(
        to reference: any ReferenceProviding,
        limit: Int = 5
    ) -> [(reference: any ReferenceProviding, score: Double)] {
        let items = deduped
        let total = Double(max(items.count, 1))

        var frequency: [String: Int] = [:]
        for item in items {
            for id in Set(item.tags.ids) {
                frequency[id, default: 0] += 1
            }
        }

        func weight(_ id: String) -> Double {
            log(total / Double(max(frequency[id] ?? 1, 1)))
        }

        let own = Set(reference.tags.ids)

        guard !own.isEmpty else {
            return []
        }

        let scored: [(reference: any ReferenceProviding, score: Double)] = items.compactMap { item in
            guard item.public_name_or_id != reference.public_name_or_id else {
                return nil
            }

            let other = Set(item.tags.ids)
            let shared = own.intersection(other).reduce(0) { $0 + weight($1) }

            guard shared > 0 else {
                return nil
            }

            let union = own.union(other).reduce(0) { $0 + weight($1) }

            return (item, union > 0 ? shared / union : 0)
        }

        return Array(
            scored
                .sorted {
                    ($0.score, $1.reference.public_name_or_id) > ($1.score, $0.reference.public_name_or_id)
                }
                .prefix(limit)
        )
    }
}
