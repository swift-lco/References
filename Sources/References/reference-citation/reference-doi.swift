import Foundation
import Primitives

/// A DOI in its comparable form: lowercased, without resolver or `doi:` prefix, without a
/// trailing period. Two works are the same work when their `ReferenceDOI`s are equal.
public struct ReferenceDOI: Invariant, Hashable, Comparable, Sendable, CustomStringConvertible {
    public enum Error: Swift.Error, Sendable, Equatable {
        case notADOI(String)
    }

    public let value: String

    public init(_ raw: String) throws(Error) {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        for prefix in ["https://doi.org/", "http://doi.org/", "https://dx.doi.org/", "http://dx.doi.org/", "doi.org/", "doi:"] {
            if value.hasPrefix(prefix) {
                value.removeFirst(prefix.count)
                value = value.trimmingCharacters(in: .whitespaces)
            }
        }

        while value.hasSuffix(".") {
            value.removeLast()
        }

        guard let slash = value.firstIndex(of: "/"),
              value.hasPrefix("10."),
              value[value.index(value.startIndex, offsetBy: 3)..<slash].count >= 4,
              value[value.index(value.startIndex, offsetBy: 3)..<slash].allSatisfy(\.isNumber),
              value.index(after: slash) < value.endIndex,
              !value.contains(where: \.isWhitespace)
        else {
            throw .notADOI(raw)
        }

        self.value = value
    }

    public var description: String {
        value
    }

    public static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.value < rhs.value
    }
}

public extension ReferenceData {
    /// The entry's DOI in comparable form, if it has a valid one.
    var normalizedDOI: ReferenceDOI? {
        doi.flatMap { try? ReferenceDOI($0) }
    }
}
