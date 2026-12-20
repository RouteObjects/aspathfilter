# aspathfilter

Generate a Junos AS-path group or Cisco IOS XE AS-path access list for a set
of **origin** ASNs. The CLI reads one ASN per line from stdin. Its Swift
library, `ASPathFilterKit`, works directly with `AutonomousSystemNumber`
from [swift-cidr](https://github.com/RouteObjects/swift-cidr).

[0.1.0 release notes](Documentation/ReleaseNotes/0.1.0.md)

For an ordered BGP AS_SEQUENCE, the predicate is simple: the rightmost
complete ASN must belong to the input set. With AS64496 selected:

| Displayed sequence | Match? |
| --- | --- |
| `64496` | Yes |
| `64498 64496 64496` | Yes |
| `64496 64498` | No — transit only |
| `164496` | No — different ASN |
| Empty | No |

An IRR AS-set supplies candidate origin numbers; it is not an unordered BGP
AS_SET segment. This tool does not interpret AS_SETs, confederation segments,
or arbitrary AS-path regexes. It neither verifies origin authorization nor
ties a particular prefix to an origin.

## Install with Homebrew

The [RouteObjects tap](https://github.com/RouteObjects/homebrew-tap) provides
prebuilt binaries for macOS 15+ and Linux on ARM64 and x86_64. No Swift
toolchain is required.

```sh
brew install RouteObjects/tap/aspathfilter
aspathfilter --version
```

## Build and run

To build from source, use Swift 6.2 or later on macOS 15+ or Linux.
The library also targets iOS 18+.
Build the [0.1.0 source release](https://github.com/RouteObjects/aspathfilter/releases/tag/0.1.0)
from the tag in a standalone checkout:

```sh
swift build --force-resolved-versions -c release --product aspathfilter
.build/release/aspathfilter --version  # 0.1.0
.build/release/aspathfilter --help
printf '%s\n' AS64496 AS64497 | .build/release/aspathfilter --vendor junos --name CUSTOMERS
```

```text
set policy-options as-path-group CUSTOMERS as-path AS64496 ".* 64496"
set policy-options as-path-group CUSTOMERS as-path AS64497 ".* 64497"
```

```sh
printf '%s\n' AS64496 AS64497 | .build/release/aspathfilter --vendor ios-xe --number 10
```

```text
ip as-path access-list 10 permit _64496$
ip as-path access-list 10 permit _64497$
```

To use `irrresolve` 0.1.0 or later, put both executables on your `PATH`
and pipe `irrresolve as-set` directly into `aspathfilter`.
ASNs are independent of address family. No origin-prefix lookup is needed.

```bash
set -o pipefail
irrresolve as-set AS-CUSTOMERS | aspathfilter --vendor junos --name CUSTOMERS
irrresolve as-set AS-CUSTOMERS | aspathfilter --vendor ios-xe --number 10
```

Check the status of the entire pipeline before consuming its output.
The commands are additive definitions, not replacement transactions.
They do not clear existing entries, attach a policy or contact a router.
Verify the destination is suitable and manage stale entries separately.

### Vendor profiles

- **Junos**: `--name` accepts the tool's conservative subset
  `[A-Za-z][A-Za-z0-9-]{0,62}`. Each [group entry](https://www.juniper.net/documentation/en_US/day-one-books/topics/topic-map/configuring-routing-policies.html)
  uses [whole-ASN matching](https://www.juniper.net/documentation/us/en/software/junos/routing-policy/topics/concept/policy-configuring-as-path-regular-expressions-to-use-as-routing-policy-match-conditions.html).
  Zero or more preceding ASNs may appear before the final origin token.
- **IOS XE**: `--number` accepts an unpadded decimal [AS-path ACL number from 1 to 500](https://www.cisco.com/c/en/us/td/docs/ios/iproute_bgp/command/reference/irg_book/irg_bgp2.html).
  The [underscore boundary and end anchor](https://www.cisco.com/c/en/us/td/docs/ios/termserv/configuration/guide/xe_16/tsv-xe-book/tsv_reg_express.pdf#page=7)
  prevent matching a decimal suffix or a transit hop. Requires **asplain**
  regular-expression matching for four-byte ASNs. Not for `bgp asnotation dot`.

### Input and failure behavior

Use canonical decimal numbers with optional uppercase `AS` (e.g. `64496`
or `AS64496`). LF, CRLF and a final unterminated line are accepted. Blank
records, whitespace, leading zeros, signs, asdot and AS-set names are errors.
This origin profile rejects AS0, AS_TRANS (23456), AS65535 and AS4294967295.
Private and documentation ASNs remain usable for local testing. It does not
consult an allocation registry.

The CLI accepts at most 100,000 records and 2 MiB. The library accepts at
most 100,000 distinct origins; this is not a device capacity guarantee.
Duplicate ASNs collapse and output is sorted numerically. Empty, invalid
or oversized input exits nonzero without configuration on stdout. Output
is prepared before a single write; I/O failures propagate.

## Library

Declare the `ASPathFilterKit` product from `aspathfilter` and the `CIDR` product
from `swift-cidr` 0.11.x directly in your SwiftPM target.

```swift
import ASPathFilterKit
import CIDR

let filter = try OriginASFilter(origins: [ASN(64496), ASN(64497)])
let matches = filter.matches(asSequence: [ASN(64498), ASN(64496)])  // true
let junos = try ASPathFilterRenderer.junos(name: "CUSTOMERS").render(filter)
let iosXE = try ASPathFilterRenderer.iosXE(number: 10).render(filter)
```

With `IRRdClient`, pass the result of `resolveASSet(_:)` directly as
`try OriginASFilter(origins: result.members)`. Neither the CLI nor the library
depends on an IRRd client.

## Verification

```sh
swift test --force-resolved-versions
swift format lint --strict --configuration .swift-format.json --recursive Package.swift Sources Tests
```

Optional real-pipe test with the sibling checkouts and built release binaries:

```sh
python3 -B scripts/test-as-lab-pipeline.py --fixture ../swift-irrd-client/Tests/Fixtures/AS-LAB \
  ../irrresolve/.build/release/irrresolve .build/release/aspathfilter
```

The scripted loopback peer derives its reply from AS-LAB in source LABA.
The test checks nine expected path decisions per vendor and verifies that
an empty membership response produces no configuration. These tests do not
exercise a live registry or qualify a Junos or IOS XE device.

### Native Junos validation

On 17 December 2026 an isolated **vJunos-router 26.2R1.7** imported real
iBGP announcements from FRRouting 10.3.1. A test policy used the generated
AS-LAB group (AS64496 and AS64497) and rejected unmatched imports.
All **24 path decisions** agreed with the fixture: six accepts and six
rejects for each of IPv4 and IPv6.

For example, `65536 64496 64497` passed and `64496 64497 65536` failed.
The tests included prepends, transit-only occurrences, decimal lookalikes
and an empty path. These results concern terminal-AS matching only, not
prefix ownership, RPKI or native IOS XE behavior.

## RouteObjects ecosystem

Other tools and libraries in the **Swift for Network Infrastructure** toolkit:

- [swift-cidr](https://github.com/RouteObjects/swift-cidr) — Typed IP networks, prefix ranges and ASNs.
- [swift-irrd-client](https://github.com/RouteObjects/swift-irrd-client) — The Swift library for IRRd queries.
- [irrresolve](https://github.com/RouteObjects/irrresolve) — Recursive AS-set and route-set lookups.
- [asroutes](https://github.com/RouteObjects/asroutes) — Direct IPv4 or IPv6 origin-route lookups.
- [prefixlist](https://github.com/RouteObjects/prefixlist) — Exact prefix lists and length selectors.

## License

Apache License 2.0; see [LICENSE](LICENSE). See [third-party notices](THIRD_PARTY_NOTICES.txt)
for dependency attribution and [SECURITY.md](SECURITY.md) for private reporting.
