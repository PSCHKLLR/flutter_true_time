"""Check evidence consistency without asserting live permissions or delivery."""

import json
import unittest
from datetime import date
from pathlib import Path


EVIDENCE = Path(__file__).resolve().parents[2] / "docs" / "evidence"


def evidence(version, name):
    return json.loads((EVIDENCE / f"{version}-{name}.json").read_text())


class RepositorySecurityTest(unittest.TestCase):
    def test_release_reviews(self):
        for version in ("3.1.2", "3.1.3"):
            with self.subTest(version=version):
                record = evidence(version, "repository-security")
                self.assertEqual(record["version"], version)
                self.assertEqual(record["package"], "flutter_true_time")
                self.assertEqual(record["repository"], "PSCHKLLR/flutter_true_time")
                self.assertTrue(record["responsibleOwner"].strip())
                self.check_archive(version, record["archiveComparison"])
                self.check_controls(record)

    def check_archive(self, version, archive):
        approval = evidence(version, "owner-archive-approval")
        manifest = evidence(version, "candidate-manifest")
        self.assertEqual(approval["version"], version)
        self.assertEqual(archive["tag"], "v" + version)
        self.assertRegex(archive["commit"], r"^[0-9a-f]{40}$")
        self.assertRegex(archive["archiveSha256"], r"^[0-9a-f]{64}$")
        self.assertEqual(archive["candidateDigest"], manifest["candidateDigest"])
        self.assertEqual(archive["candidateDigest"], approval["candidateDigest"])
        self.assertEqual(archive["fileCount"], len(manifest["files"]))
        self.assertEqual(archive["fileCount"], approval["selectedFileCount"])

    def check_controls(self, record):
        reviewed = date.fromisoformat(record["reviewDateUtc"])
        controls = record["controls"]
        for name in ("releaseTags", "ownerApproval", "publisher", "privateReporting"):
            self.assertIn(controls[name]["status"], ("pending", "passed"))
            self.assertTrue(controls[name]["review"].strip())
        reporting = controls["privateReporting"]
        if reporting["status"] == "passed":
            receipt = date.fromisoformat(reporting["receiptDateUtc"])
            self.assertLessEqual(receipt, reviewed)
        else:
            self.assertIsNone(reporting["receiptDateUtc"])
