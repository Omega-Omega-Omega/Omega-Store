#!/usr/bin/env python3
"""Offline source guard for the disabled, unsafe PKCS#12 share action."""

from pathlib import Path
import re
import unittest


EXPORTER = (Path(__file__).resolve().parents[2] /
            "SideStore/Views/Settings/Advanced/Certificates/CertificateExporter.swift")


def fails_closed(source):
    # While the pinned builder ignores the password, the only safe behavior of
    # this entry point is to unconditionally deliver a literal explanatory error.
    # Deliberately require review if a future version changes that contract.
    code = re.sub(r"(?m)^\s*//[^\n]*", "", source)
    declarations = list(re.finditer(r"\bfunc\s+shareP12\s*\(", code))
    if len(declarations) != 1:
        return False
    method = code[declarations[0].end():].split("\n    }", 1)[0]
    _, brace, body = method.partition("{")
    literal = r'"[^"\\]+"'
    return bool(brace and re.fullmatch(
        rf"\s*onError\(NSLocalizedString\({literal},\s*comment:\s*{literal}\)\)\s*", body
    ))


class ExportGuardTests(unittest.TestCase):
    def test_store_never_builds_or_writes_an_unprotected_archive(self):
        self.assertTrue(fails_closed(EXPORTER.read_text(encoding="utf-8")))

    def test_guard_rejects_synthetic_side_effects(self):
        refusal = 'onError(NSLocalizedString("No file was saved.", comment: "Export blocked"))'
        fixture = "    static func shareP12() {\n        %s\n    }"
        self.assertTrue(fails_closed(fixture % refusal))
        for body in ("writeFixture()\n" + refusal,
                     refusal + "\n        shareFixture()",
                     "if password.isEmpty { " + refusal + " }",
                     refusal.replace("saved", r"\(readFixture())")):
            with self.subTest(body=body):
                self.assertFalse(fails_closed(fixture % body))


if __name__ == "__main__":
    unittest.main()
