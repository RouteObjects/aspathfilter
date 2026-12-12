//===----------------------------------------------------------------------===//
//
// This source file is part of the aspathfilter project.
//
// Copyright (c) 2026 Craig A. Munro
//
// Licensed under the Apache License, Version 2.0.
// See the LICENSE file for details.
//
// SPDX-License-Identifier: Apache-2.0
//
//===----------------------------------------------------------------------===//

import CIDR

/// Validation failures that prevent generation of a complete origin-AS filter.
public enum ASPathFilterError: Error, Equatable, CustomStringConvertible {
    case emptyFilter
    case unsupportedOrigin(AutonomousSystemNumber)
    case tooManyOrigins(limit: Int)
    case invalidJunosName
    case invalidIOSXENumber

    public var description: String {
        switch self {
        case .emptyFilter: "Expected at least one origin ASN."
        case .unsupportedOrigin(let asn): "AS\(asn) cannot identify an origin in this filter profile."
        case .tooManyOrigins(let limit): "Expected at most \(limit) distinct origin ASNs."
        case .invalidJunosName: "Use 1–63 ASCII letters, digits or hyphens, starting with a letter."
        case .invalidIOSXENumber: "Use an IOS XE AS-path access-list number from 1 through 500."
        }
    }
}

/// Matches the last complete ASN of a nonempty, ordered AS_SEQUENCE.
/// This does not model AS_SET, confederation segments or origin authorization.
public struct OriginASFilter: Sendable, Equatable {
    /// Tool limit, not a device capacity guarantee.
    public static let maximumOrigins = 100_000

    /// Distinct origins. No ordering semantics; renderers sort numerically.
    public let origins: Set<AutonomousSystemNumber>

    /// Fails the entire filter rather than silently dropping an unsupported origin.
    public init(origins: [AutonomousSystemNumber]) throws {
        guard !origins.isEmpty else { throw ASPathFilterError.emptyFilter }
        var unique = Set<AutonomousSystemNumber>()
        unique.reserveCapacity(min(Self.maximumOrigins, origins.count))
        for origin in origins {
            // CHANGE: Exclude AS0, AS_TRANS and the two last reserved ASNs here,
            // not in swift-cidr's numeric type. Private and documentation ASNs are useful in labs.
            switch origin.rawValue {
            case 0, 23_456, 65_535, UInt32.max: throw ASPathFilterError.unsupportedOrigin(origin)
            default: break
            }
            unique.insert(origin)
            guard unique.count <= Self.maximumOrigins else {
                throw ASPathFilterError.tooManyOrigins(limit: Self.maximumOrigins)
            }
        }
        self.origins = unique
    }

    /// Supply the sequence in displayed order, nearest AS first, origin last.
    public func matches(asSequence: [AutonomousSystemNumber]) -> Bool {
        guard let origin = asSequence.last else { return false }
        return origins.contains(origin)
    }
}
