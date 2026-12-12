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

import ASPathFilterKit
import CIDR
import Testing

struct OriginASFilterTests {
    @Test func matchesOnlyLastCompleteASN() throws {
        let filter = try OriginASFilter(origins: [ASN(64496), ASN(65536)])
        for (sequence, expected) in [
            ([64496], true), ([64498, 64496], true), ([64496, 64496], true), ([64496, 65536], true),
            ([], false), ([64496, 64498], false), ([164496], false), ([644960], false), ([6449, 6], false),
        ] {
            #expect(filter.matches(asSequence: sequence.map { ASN(UInt32($0)) }) == expected)
        }
    }

    @Test func vendorDefinitionsAreDistinctNumericallyOrderedAndNonempty() throws {
        let filter = try OriginASFilter(origins: [ASN(4_200_000_001), ASN(20), ASN(2), ASN(20)])
        #expect(filter.origins.count == 3)
        #expect(
            try ASPathFilterRenderer.junos(name: "LAB-1").render(filter)
                == "set policy-options as-path-group LAB-1 as-path AS2 \".* 2\"\n"
                + "set policy-options as-path-group LAB-1 as-path AS20 \".* 20\"\n"
                + "set policy-options as-path-group LAB-1 as-path AS4200000001 \".* 4200000001\"\n")
        #expect(
            try ASPathFilterRenderer.iosXE(number: 500).render(filter)
                == "ip as-path access-list 500 permit _2$\n"
                + "ip as-path access-list 500 permit _20$\n"
                + "ip as-path access-list 500 permit _4200000001$\n")
    }

    @Test func validationIsEnforcedAtLibraryBoundary() throws {
        #expect(throws: ASPathFilterError.emptyFilter) { try OriginASFilter(origins: []) }
        for asn in [ASN(0), ASN(23456), ASN(65535), ASN(UInt32.max)] {
            #expect(throws: ASPathFilterError.unsupportedOrigin(asn)) {
                try OriginASFilter(origins: [ASN(64496), asn])
            }
        }
        for name in ["", "3", "foo bar", "foo\nset", "foo;", "_", "café", String(repeating: "A", count: 64)] {
            #expect(throws: ASPathFilterError.invalidJunosName) { try ASPathFilterRenderer.junos(name: name) }
        }
        _ = try ASPathFilterRenderer.junos(name: String(repeating: "A", count: 63))
        _ = try ASPathFilterRenderer.iosXE(number: 1)
        for number in [-1, 0, 501] {
            #expect(throws: ASPathFilterError.invalidIOSXENumber) { try ASPathFilterRenderer.iosXE(number: number) }
        }
    }

    @Test func distinctLimitDoesNotCountDuplicates() throws {
        let limit = OriginASFilter.maximumOrigins
        let origins = (0..<limit).map { ASN(100_000 + UInt32($0)) }
        let filter = try OriginASFilter(origins: origins + [origins[0]])
        #expect(filter.origins.count == limit)
        #expect(throws: ASPathFilterError.tooManyOrigins(limit: limit)) {
            try OriginASFilter(origins: origins + [ASN(1)])
        }
    }
}
