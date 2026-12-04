import json
import tempfile
import unittest
from pathlib import Path

import mongomock

from backend_ai.passwords import hash_password, is_hashed, verify_password
from scripts import copy_local_data_to_cloud as copier


class CopyLocalDataTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.users_file = Path(folder.name) / "users_db.json"
        self.scans_file = Path(folder.name) / "scans_db.json"
        self.users_file.write_text(json.dumps({
            "Farmer@Example.com": {"password": hash_password("first-pass"),
                                   "doc": {"uid": "uid-1", "fullName": "Farmer", "email": "farmer@example.com",
                                           "farmName": "Oasis", "farmBlocks": 3}},
            # Saved before passwords were hashed, in the oldest layout.
            "old@example.com": {"password": "plain-pass", "fullName": "Old", "email": "old@example.com"},
            "cloud@example.com": {"password": hash_password("pc-pass"), "doc": {"uid": "uid-3"}},
        }), encoding="utf-8")
        self.scans_file.write_text(json.dumps([
            {"id": "s1", "userEmail": "farmer@example.com", "predictedClass": "Healthy sample"},
            {"id": "s2", "userEmail": "farmer@example.com", "predictedClass": "Leaf spots"},
            {"id": "s3", "userEmail": "cloud@example.com", "predictedClass": "Healthy sample"},
            {"id": "s4", "userEmail": "", "predictedClass": "Healthy sample"},
            {"userEmail": "farmer@example.com"},
        ]), encoding="utf-8")
        database = mongomock.MongoClient()["palmsense_db"]
        self.users, self.scans = database["users"], database["scans"]
        self.users.create_index("email", unique=True)
        # Signed up in the cloud already, with a new password.
        self.users.insert_one({"_id": "cloud-id", "email": "cloud@example.com", "password": hash_password("new-pass")})

    def run_copy(self):
        return copier.copy(self.users_file, self.scans_file, self.users, self.scans)

    def test_accounts_and_their_scans_are_copied_once(self):
        self.assertEqual(self.run_copy(), {
            "accounts copied": 2, "accounts already there": 1, "scans copied": 3,
            "scans already there": 0, "scans skipped (no account or no id)": 2})
        again = self.run_copy()
        self.assertEqual((again["accounts copied"], again["scans copied"], again["scans already there"]), (0, 0, 3))
        self.assertEqual(self.users.count_documents({}), 3)
        self.assertEqual(sorted(scan["id"] for scan in self.scans.find()), ["s1", "s2", "s3"])

    def test_copied_accounts_sign_in_with_the_same_password(self):
        self.run_copy()
        farmer = self.users.find_one({"email": "farmer@example.com"})
        self.assertEqual((farmer["_id"], farmer["farmName"], farmer["farmBlocks"]), ("uid-1", "Oasis", 3))
        self.assertNotIn("uid", farmer)
        self.assertTrue(verify_password("first-pass", farmer["password"]))
        old = self.users.find_one({"email": "old@example.com"})
        self.assertTrue(is_hashed(old["password"]))
        self.assertTrue(verify_password("plain-pass", old["password"]))
        # The account made in the cloud keeps its own password.
        cloud = self.users.find_one({"email": "cloud@example.com"})
        self.assertTrue(verify_password("new-pass", cloud["password"]))


if __name__ == "__main__":
    unittest.main()
