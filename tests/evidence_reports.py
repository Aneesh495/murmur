"""Acceptance receipts must not turn an explicit failing result into a pass."""

import importlib.util
import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

MODULE = Path(__file__).resolve().parents[1] / "scripts/evidence.py"
spec = importlib.util.spec_from_file_location("murmur_evidence", MODULE)
evidence = importlib.util.module_from_spec(spec)
spec.loader.exec_module(evidence)


class AcceptanceEvidenceTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        root = Path(temp.name)
        self.build = root / "build"
        for relative in ("Makefile", ".gitignore", "bin/murmur"):
            path = root / relative
            path.parent.mkdir(exist_ok=True)
            path.write_text("fixture", encoding="utf-8")
        for name, value in (("ROOT", root), ("BUILD", self.build),
                            ("version", lambda cmd: cmd[0] + " fixture")):
            p = patch.object(evidence, name, value)
            p.start()
            self.addCleanup(p.stop)
        self.run_stage("begin")
        for name in evidence.REPORTS:
            self.write_report(name, {"status": "passed", "cases": 2, "failures": 0})
        for name in ("scheme-tests.json", "scheme-compiled-tests.json"):
            self.write_report(name, {"cases": 2, "failures": 0})
        self.write_report("signals.json", {"stationary-noise-snr-improvement-db": 3.2})

    def run_stage(self, name):
        with patch.object(sys, "argv", ["evidence.py", name]):
            evidence.main()

    def write_report(self, name, report):
        (self.build / name).write_text(json.dumps(report), encoding="utf-8")

    def test_failed_review_report_cannot_produce_a_passing_receipt(self):
        self.write_report("review-tests.json", {"status": "failed", "checks": 11})
        with self.assertRaisesRegex(SystemExit, "review-tests.json did not report a pass"):
            self.run_stage("finish")
        self.assertFalse((self.build / "verification.json").exists())

    def test_invalid_scheme_test_counts_never_receive_passing_receipt(self):
        for cases, failures in ((-1, 0), (True, 0), (2.5, 0), (2, False), (2, 0.0)):
            with self.subTest(cases=cases, failures=failures):
                self.write_report("scheme-tests.json", {"cases": cases, "failures": failures})
                with self.assertRaisesRegex(SystemExit, "Scheme suite did not pass"):
                    self.run_stage("finish")
                self.assertFalse((self.build / "verification.json").exists())
        self.write_report("scheme-tests.json", {"cases": 2, "failures": 0})
        self.run_stage("finish")
        self.assertTrue((self.build / "verification.json").exists())

    def test_valid_reports_without_uniform_status_field_are_preserved(self):
        self.run_stage("finish")
        receipt = json.loads((self.build / "verification.json").read_text())
        self.assertEqual(receipt["status"], "passed")
        self.assertEqual(receipt["reports"]["signals.json"]["result"],
                         {"stationary-noise-snr-improvement-db": 3.2})


if __name__ == "__main__":
    unittest.main()
