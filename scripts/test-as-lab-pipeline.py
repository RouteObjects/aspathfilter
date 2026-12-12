#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Exercise a real irrresolve | aspathfilter pipe against the offline AS-LAB fixture."""

import argparse
import re
import socket
import subprocess
import sys
import unittest
from contextlib import ExitStack
from pathlib import Path

TIMEOUT = 8


def frame(text):
    payload = (text + "\n").encode("ascii")
    return f"A{len(payload)}\n".encode("ascii") + payload + b"C\n"


def lab_reply(snapshot):
    # Only the frozen AS-LAB graph: preserve the direct and repeated child members on the wire.
    sets = {}
    for block in snapshot.read_text(encoding="ascii").strip().split("\n\n"):
        fields = dict(line.split(":", 1) for line in block.splitlines())
        if "as-set" in fields and fields["source"].strip() == "LABA":
            sets[fields["as-set"].strip()] = [s.strip() for s in fields["members"].split(",")]
    return frame(" ".join(asn for member in sets["AS-LAB"] for asn in sets.get(member, [member])))


class OriginPipeline(unittest.TestCase):
    def render(self, vendor, selector, reply):
        with socket.socket() as listener, ExitStack() as stack:
            listener.bind(("127.0.0.1", 0))
            listener.listen(1)
            listener.settimeout(TIMEOUT)

            def start(args, stdin):
                child = stack.enter_context(subprocess.Popen(
                    args, stdin=stdin, stdout=subprocess.PIPE, stderr=subprocess.PIPE))
                stack.callback(child.kill)
                return child

            resolver = start([self.resolver, "as-set", "--host", "127.0.0.1",
                              "--port", str(listener.getsockname()[1]), "--sources", "LABA", "AS-LAB"],
                             subprocess.DEVNULL)
            renderer = start([self.renderer, "--vendor", vendor, *selector], resolver.stdout)
            resolver.stdout.close()
            connection, _ = listener.accept()
            with connection, connection.makefile("rb") as stream:
                connection.settimeout(TIMEOUT)
                for command, response in [
                    ("!!", None), ("!n irrresolve", b"C\n"), ("!s-lc", frame("ALT,LABA")),
                    ("!sLABA", b"C\n"), ("!iAS-LAB,1", reply), ("!q", None),
                ]:
                    self.assertEqual(stream.readline(512), (command + "\n").encode("ascii"))
                    if response is not None:
                        connection.sendall(response)
                self.assertEqual(stream.read(1), b"")

            output, errors = renderer.communicate(timeout=TIMEOUT)
            self.assertEqual((resolver.wait(timeout=TIMEOUT), resolver.stderr.read()), (0, b""))
            if reply == b"D\n":
                self.assertNotEqual(renderer.returncode, 0)
                self.assertEqual(output, b"")
                return []
            self.assertEqual((renderer.returncode, errors), (0, b""))
            self.assertTrue(output.endswith(b"\n"))
            return output.decode("ascii").splitlines()

    def test_origin_matches(self):
        # Interpret only these exact expression shapes over plain decimal, ordered sequences.
        for vendor, selector in [("junos", ["--name", "CUSTOMERS"]), ("ios-xe", ["--number", "10"])]:
            with self.subTest(vendor=vendor):
                lines = self.render(vendor, selector, self.reply)
                expressions = []
                for line in lines:
                    if vendor == "junos":
                        rule = re.fullmatch(r'set policy-options as-path-group CUSTOMERS as-path AS([0-9]+) "\.\* \1"', line)
                    else:
                        rule = re.fullmatch(r"ip as-path access-list 10 permit _([0-9]+)\$", line)
                    self.assertIsNotNone(rule, line)
                    expressions.append(rule[1])
                self.assertEqual(expressions, ["64496", "64497"])
                for path, expected in [
                    ("64496", True), ("64498 64497", True), ("64496 64496", True),
                    ("65536 64496 64497", True), ("64497 64498", False), ("", False),
                    ("164496", False), ("644960", False), ("6449 7", False),
                ]:
                    if vendor == "junos":
                        tokens = path.split()
                        matched = bool(tokens) and tokens[-1] in expressions
                    else:
                        matched = any(re.search(r"(?:^| )" + asn + "$", path) for asn in expressions)
                    self.assertEqual(matched, expected, path)
                self.render(vendor, selector, b"D\n")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("irrresolve", type=Path)
    parser.add_argument("aspathfilter", type=Path)
    parser.add_argument("--fixture", type=Path, required=True, help="AS-LAB directory in swift-irrd-client")
    args = parser.parse_args()
    OriginPipeline.resolver = args.irrresolve.resolve(strict=True)
    OriginPipeline.renderer = args.aspathfilter.resolve(strict=True)
    OriginPipeline.reply = lab_reply(args.fixture / "LABA.rpsl")
    unittest.main(argv=[sys.argv[0]], verbosity=2)
