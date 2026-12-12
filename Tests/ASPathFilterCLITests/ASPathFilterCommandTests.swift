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

import Foundation
import Testing

@testable import ASPathFilterCLI

struct ASPathFilterCommandTests {
    private let junos = ["--vendor", "junos", "--name", "CUSTOMERS"]
    private let iosXE = ["--vendor", "ios-xe", "--number", "10"]

    @Test func asLabAcceptsRawOutputAndCanonicalDecimals() throws {
        for (arguments, expected) in [
            (
                junos,
                "set policy-options as-path-group CUSTOMERS as-path AS64496 \".* 64496\"\n"
                    + "set policy-options as-path-group CUSTOMERS as-path AS64497 \".* 64497\"\n"
            ),
            (iosXE, "ip as-path access-list 10 permit _64496$\nip as-path access-list 10 permit _64497$\n"),
        ] {
            let command = try ASPathFilterCommand.parse(arguments)
            for input in ["AS64496\nAS64497\n", "64497\r\nAS64496\r\n64496"] {
                var bytes = input.utf8.makeIterator()
                var writes = [Data]()
                try command.execute(read: { _ in bytes.next().map { Data([$0]) } }, write: { writes.append($0) })
                #expect(writes == [Data(expected.utf8)])
            }
        }
    }

    @Test func invalidTargetNeverReadsInput() {
        for arguments in [
            [], ["--vendor", "other"], ["--vendor", "junos"], ["--vendor", "ios-xe"],
            junos + ["--number", "10"], iosXE + ["--name", "CUSTOMERS"],
            ["--vendor", "junos", "--name", "x;"], ["--vendor", "ios-xe", "--number", "010"],
            ["--vendor", "ios-xe", "--number", "0"], ["--vendor", "ios-xe", "--number", "501"],
        ] {
            #expect(throws: (any Error).self) {
                let command = try ASPathFilterCommand.parse(arguments)
                try command.execute(
                    read: { _ in
                        Issue.record("Unexpected read")
                        return nil
                    },
                    write: { _ in Issue.record("Unexpected write") })
            }
        }
    }

    @Test func invalidInputDoesNotEmitPartialDefinitions() throws {
        for args in [junos, iosXE] {
            let command = try ASPathFilterCommand.parse(args)
            for suffix in [
                "", "AS", "as1", "As1", "AS01", "AS0", "AS23456", "+1", "-1", " 1", "1 ", "1.2", "١",
                "AS-CUSTOMERS", "AS1,AS2", "AS4294967296", "12345678901234", "AS1\r", "AS2\u{0}",
            ] {
                var input = [Data("AS64496\n".utf8), Data(suffix.isEmpty ? [10] : Array(suffix.utf8))].makeIterator()
                #expect(throws: (any Error).self) {
                    try command.execute(read: { _ in input.next() }, write: { _ in Issue.record("Unexpected write") })
                }
            }
            #expect(throws: (any Error).self) {
                try command.execute(read: { _ in nil }, write: { _ in Issue.record("Unexpected write") })
            }
        }
    }

    @Test func limitsCountBytesAndRecordsBeforeDeduplication() throws {
        for (bytes, records) in [(3, 2), (4, 1)] {
            var chunk = [Data("1\n1\n".utf8)].makeIterator()
            #expect(throws: (any Error).self) {
                try ASNInput.parse(byteLimit: bytes, recordLimit: records) { _ in chunk.next() }
            }
        }
        var chunk = [Data("1\n1\n".utf8)].makeIterator()
        _ = try ASNInput.parse(byteLimit: 4, recordLimit: 2) { _ in chunk.next() }
    }

    @Test func ioErrorsPropagate() throws {
        enum Failure: Error { case read, write }
        let command = try ASPathFilterCommand.parse(junos)
        var chunk = [Data("AS64496\n".utf8)].makeIterator()
        #expect(throws: Failure.read) {
            try command.execute(
                read: { _ in
                    guard let data = chunk.next() else { throw Failure.read }
                    return data
                }, write: { _ in Issue.record("Unexpected write") })
        }
        var second = [Data("AS64496".utf8)].makeIterator()
        #expect(throws: Failure.write) {
            try command.execute(read: { _ in second.next() }, write: { _ in throw Failure.write })
        }
    }
}
