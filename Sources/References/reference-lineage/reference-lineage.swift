import Primitives

/// A named line of research: works and the typed links between them.
/// `layout()` places it as a timeline (oldest first, one work per row, lanes for parallel threads)
/// with Primitives' `GraphLayout`, so a renderer only draws rows, lanes and routes.
public struct ReferenceLineage: Sendable {
    public let id: String
    public let title: String
    public let summary: String?
    public let links: [ReferenceLink]
    /// Every work in the lineage: link endpoints first, then `standalone` works, without duplicates.
    public let references: [any ReferenceProviding]

    public init(
        id: String,
        title: String,
        summary: String? = nil,
        standalone: [any ReferenceProviding] = [],
        links: [ReferenceLink]
    ) {
        self.id = id
        self.title = title
        self.summary = summary
        self.links = links

        var seen: Set<String> = []
        self.references = (links.flatMap { [$0.earlier, $0.later] } + standalone).filter {
            seen.insert($0.public_name_or_id).inserted
        }
    }

    /// The directed graph: nodes by id, edges earlier → later, edge ids are link indices.
    public func graph() throws -> Graph<String, any ReferenceProviding, Int, ReferenceLink> {
        try Graph(
            nodes: references.map {
                .init(id: $0.public_name_or_id, value: $0)
            },
            edges: links.enumerated().map { index, link in
                .init(
                    id: index,
                    source: link.earlier.public_name_or_id,
                    destination: link.later.public_name_or_id,
                    value: link
                )
            }
        )
    }

    /// Works in reading order: every link's earlier work before its later one,
    /// otherwise by publication date, then id. Throws on a cycle.
    public func order() throws -> [String] {
        var incoming: [String: Int] = [:]
        var outgoing: [String: [String]] = [:]

        for reference in references {
            incoming[reference.public_name_or_id] = 0
        }

        for link in links {
            incoming[link.later.public_name_or_id, default: 0] += 1
            outgoing[link.earlier.public_name_or_id, default: []].append(link.later.public_name_or_id)
        }

        let keys = Dictionary(
            uniqueKeysWithValues: references.map {
                ($0.public_name_or_id, $0.data.dateISO8601 ?? "9999")
            }
        )

        func earlier(_ a: String, _ b: String) -> Bool {
            (keys[a] ?? "", a) < (keys[b] ?? "", b)
        }

        var ready = incoming.filter { $0.value == 0 }.map(\.key)
        var ordered: [String] = []

        while !ready.isEmpty {
            ready.sort(by: earlier)
            let next = ready.removeFirst()
            ordered.append(next)

            for later in outgoing[next] ?? [] {
                incoming[later, default: 0] -= 1

                if incoming[later] == 0 {
                    ready.append(later)
                }
            }
        }

        guard ordered.count == references.count else {
            throw ReferenceLineageError.cycle(lineage: id)
        }

        return ordered
    }

    public func layout() throws -> ReferenceLineageLayout {
        let order = try order()
        let placed = try graph().layout(
            order: order,
            orientation: .source_first
        )
        let byID = Dictionary(
            uniqueKeysWithValues: references.map { ($0.public_name_or_id, $0) }
        )

        let rows = placed.nodes.map { node in
            ReferenceLineageLayout.Row(
                reference: byID[node.id]!,
                lane: node.position.lane,
                links: links.filter { $0.later.public_name_or_id == node.id }
            )
        }

        let routes = placed.edges.map { edge in
            ReferenceLineageLayout.Route(
                link: links[edge.id],
                points: edge.points.map { .init(row: $0.row, lane: $0.lane) }
            )
        }

        return ReferenceLineageLayout(
            lineage: self,
            rows: rows,
            routes: routes,
            laneCount: placed.lane_count
        )
    }
}

public enum ReferenceLineageError: Error, Sendable, Equatable {
    case cycle(lineage: String)
}

/// A lineage placed on a grid: one row per work (reading order), lanes left to right,
/// orthogonal routes between them. Rendering-independent.
public struct ReferenceLineageLayout: Sendable {
    public struct Point: Sendable, Hashable {
        public let row: Int
        public let lane: Int
    }

    public struct Row: Sendable {
        public let reference: any ReferenceProviding
        public let lane: Int
        /// Links in which this row is the later work.
        public let links: [ReferenceLink]
    }

    public struct Route: Sendable {
        public let link: ReferenceLink
        /// From the earlier work's node to the later work's node.
        public let points: [Point]
    }

    public let lineage: ReferenceLineage
    public let rows: [Row]
    public let routes: [Route]
    public let laneCount: Int
}
