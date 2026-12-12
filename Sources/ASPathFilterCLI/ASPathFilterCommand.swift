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
import ArgumentParser
import CIDR
import Foundation

enum Vendor: String, ExpressibleByArgument {
    case junos
    case iosXE = "ios-xe"
}

package struct ASPathFilterCommand: ParsableCommand {
    package static let configuration = CommandConfiguration(
        commandName: "aspathfilter",
        abstract: "Render a filter matching the origin (last ASN) of an ordered AS_SEQUENCE.",
        discussion: """
            Supply one canonical ASN per line on stdin, such as AS64496 or 64496.
            Junos requires --name; IOS XE requires --number and asplain matching.
            Outputs definitions only. No transit, AS_SET or confederation matching.
            """,
        version: "0.1.0-dev"
    )

    @Option(help: "Configuration syntax: junos or ios-xe.")
    var vendor: Vendor

    @Option(help: "Junos group: 1–63 ASCII letters, digits or hyphens; start with a letter.")
    var name: String?

    @Option(help: "IOS XE AS-path access-list: an unpadded decimal number from 1 to 500.")
    var number: String?

    package init() {}

    func renderer() throws -> ASPathFilterRenderer {
        switch vendor {
        case .junos:
            guard let name, number == nil else {
                throw ValidationError("Junos requires --name and does not accept --number.")
            }
            return try .junos(name: name)
        case .iosXE:
            guard name == nil, let number, let value = Int(number), number == String(value) else {
                throw ValidationError("IOS XE requires --number (1–500) and does not accept --name.")
            }
            return try .iosXE(number: value)
        }
    }

    package mutating func run() throws {
        try execute(
            read: { try FileHandle.standardInput.read(upToCount: $0) },
            write: { try FileHandle.standardOutput.write(contentsOf: $0) })
    }

    func execute(read: (Int) throws -> Data?, write: (Data) throws -> Void) throws {
        let renderer = try renderer()
        let filter = try ASNInput.parse(read: read)
        // CHANGE: Delay the only write until the final input record and complete filter have passed validation.
        try write(Data(renderer.render(filter).utf8))
    }
}

enum ASNInput {
    static func parse(
        byteLimit: Int = 2 * 1024 * 1024,
        recordLimit: Int = 100_000,
        read: (Int) throws -> Data?
    ) throws -> OriginASFilter {
        var origins = [AutonomousSystemNumber]()
        var line = [UInt8]()
        var bytes = 0

        func finishLine() throws {
            guard origins.count < recordLimit else { throw ValidationError("stdin exceeds \(recordLimit) records.") }
            let token = String(decoding: line, as: UTF8.self)
            let decimal = token.hasPrefix("AS") ? String(token.dropFirst(2)) : token
            guard let asn = AutonomousSystemNumber(decimal), decimal == asn.description else {
                throw ValidationError(
                    "stdin line \(origins.count + 1): expected a canonical ASN, e.g. AS64496 or 64496.")
            }
            origins.append(asn)
            line.removeAll(keepingCapacity: true)
        }

        while let chunk = try read(16 * 1024), !chunk.isEmpty {
            guard chunk.count <= byteLimit - bytes else { throw ValidationError("stdin exceeds \(byteLimit) bytes.") }
            bytes += chunk.count
            for byte in chunk {
                if byte == 10 {
                    if line.last == 13 { line.removeLast() }
                    try finishLine()
                } else {
                    // CHANGE: Bound unterminated input as well: AS + ten digits + optional CR before LF.
                    guard byte < 128, line.count < 13 else {
                        throw ValidationError("stdin line \(origins.count + 1): invalid or oversized ASN.")
                    }
                    line.append(byte)
                }
            }
        }
        if !line.isEmpty { try finishLine() }
        return try OriginASFilter(origins: origins)
    }
}
