"""Check evidence consistency without asserting live permissions or delivery."""

import json
import unittest
from datetime import date
from pathlib import Path


EVIDENCE = Path(__file__).resolve().parents[2] / "docs" / "evidence"


class RepositorySecurityTest(unittest.TestCase):
    def setUp(self):
        self.record = json.loads(
            (EVIDENCE / "3.1.2-repository-security.json").read_text()
        )

    def test_archive_matches_approved_candidate(self):
        archive = self.record["archiveComparison"]
        approval = json.loads(
            (EVIDENCE / "3.1.2-owner-archive-approval.json").read_text()
        )
        manifest = json.loads(
            (EVIDENCE / "3.1.2-candidate-manifest.json").read_text()
        )
        self.assertEqual(self.record["version"], approval["version"])
        self.assertEqual(archive["tag"], "v" + approval["version"])
        self.assertEqual(archive["candidateDigest"], manifest["candidateDigest"])
        self.assertEqual(archive["candidateDigest"], approval["candidateDigest"])
        self.assertEqual(archive["fileCount"], len(manifest["files"]))
        self.assertEqual(archive["fileCount"], approval["selectedFileCount"])

    def test_live_reviews_and_receipt(self):
        reviewed = date.fromisoformat(self.record["reviewDateUtc"])
        self.assertTrue(self.record["responsibleOwner"])
        controls = self.record["controls"]
        for name in ("releaseTags", "ownerApproval", "publisher", "privateReporting"):
            self.assertIn(controls[name]["status"], ("pending", "passed"))
            self.assertTrue(controls[name]["review"].strip())
        reporting = controls["privateReporting"]
        if reporting["status"] == "passed":
            self.assertLessEqual(date.fromisoformat(reporting["receiptDateUtc"]), reviewed)
