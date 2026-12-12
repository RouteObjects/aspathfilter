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

/// Validates a vendor-specific destination before any input needs to be read.
/// Emits definitions only, never an attached policy or a command to replace an existing filter.
public struct ASPathFilterRenderer: Sendable {
    private enum Target: Sendable {
        case junos(String)
        case iosXE(Int)
    }

    private let target: Target

    /// A Junos AS-path group using a conservative, unquoted ASCII identifier.
    public static func junos(name: String) throws -> Self {
        let bytes = name.utf8
        func isLetter(_ byte: UInt8) -> Bool { (65...90).contains(byte) || (97...122).contains(byte) }
        guard (1...63).contains(bytes.count), let first = bytes.first, isLetter(first),
            bytes.allSatisfy({ isLetter($0) || (48...57).contains($0) || $0 == 45 })
        else {
            throw ASPathFilterError.invalidJunosName
        }
        return Self(target: .junos(name))
    }

    /// A numbered IOS XE AS-path ACL. Requires decimal (asplain) regex matching.
    public static func iosXE(number: Int) throws -> Self {
        guard (1...500).contains(number) else { throw ASPathFilterError.invalidIOSXENumber }
        return Self(target: .iosXE(number))
    }

    /// One independent expression per origin, in ascending numeric order, terminated by LF.
    public func render(_ filter: OriginASFilter) -> String {
        var output = ""
        for origin in filter.origins.sorted() {
            // CHANGE: Junos implicitly anchors a sequence of ASN tokens. IOS XE
            // matches text and needs both a token boundary and an explicit end anchor.
            switch target {
            case .junos(let name):
                output += "set policy-options as-path-group \(name) as-path AS\(origin) \".* \(origin)\"\n"
            case .iosXE(let number):
                output += "ip as-path access-list \(number) permit _\(origin)$\n"
            }
        }
        return output
    }
}
