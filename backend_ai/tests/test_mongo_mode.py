"""The server's MongoDB mode, which the cloud uses, against an in-memory MongoDB.

mongomock follows pymongo's behaviour, including ObjectId ids and unique
indexes, so a reply that would not serialise or a missing index fails here.
"""
import datetime
import unittest
from unittest.mock import AsyncMock, patch

import mongomock
from fastapi.testclient import TestClient

from backend_ai import main as api
from backend_ai.passwords import hash_password, is_hashed

PREDICTION = {"predictedClass": "4. Black Scorch", "confidence": 71.5,
              "differential": [{"name": "4. Black Scorch", "confidence": 71.5},
                               {"name": "Healthy sample", "confidence": 28.5}],
              "modelsUsed": 1, "individualPredictions": {}}
ANALYSIS = {"status": "ready", "imageAssessment": {"leafVisible": "yes", "quality": "adequate"},
            "summary": {"en": "Dark patches.", "ar": "بقع داكنة."}, "observations": [],
            "interpretation": {"en": "Possibly fungal.", "ar": "قد تكون فطرية."},
            "limitations": [], "nextSteps": []}


class MongoModeTests(unittest.TestCase):
    def setUp(self):
        database = mongomock.MongoClient()["palmsense_test"]
        self.users, self.scans, self.sessions = database["users"], database["scans"], database["sessions"]
        api.prepare_collections(self.users, self.scans, self.sessions)
        written = AssertionError("MongoDB mode wrote a JSON file")
        for item in [patch.object(api, "use_mongo", True),
                     patch.object(api, "users_collection", self.users, create=True),
                     patch.object(api, "scans_collection", self.scans, create=True),
                     patch.object(api, "sessions_collection", self.sessions, create=True),
                     patch.object(api, "photo_analysis_in_progress", set()),
                     patch.object(api, "_failed_logins", {}),
                     patch.object(api, "save_users_db", side_effect=written),
                     patch.object(api, "save_scans_db", side_effect=written),
                     patch.object(api, "save_sessions_db", side_effect=written)]:
            item.start()
            self.addCleanup(item.stop)
        self.client = TestClient(api.app)
        self.addCleanup(self.client.close)

    def sign_up(self, email="Farmer@Example.com", password="palm-secret-1"):
        response = self.client.post("/api/v1/auth/signup", json={
            "fullName": "Test Farmer", "email": email, "password": password,
            "farmName": "Nile Palms", "location": "Egypt", "farmBlocks": 3, "totalPalmCount": 120})
        self.assertEqual(response.status_code, 200, response.text)
        return {"Authorization": "Bearer " + response.json()["token"]}

    def predict(self, headers, image=b"leaf-photo"):
        with patch.object(api, "predict_image", return_value=PREDICTION):
            response = self.client.post("/api/v1/predict", headers=headers,
                                        files={"image": ("leaf.png", image, "image/png")})
        self.assertEqual(response.status_code, 200, response.text)
        return response.json()["scan"]

    def test_accounts_sign_in_and_out(self):
        headers = self.sign_up()
        stored = self.users.find_one({"email": "farmer@example.com"})
        self.assertTrue(is_hashed(stored["password"]))
        self.assertEqual(self.client.post("/api/v1/auth/signup", json={
            "fullName": "Again", "email": "farmer@example.com", "password": "x", "farmName": "F",
            "location": "Egypt"}).status_code, 400)

        self.assertEqual(self.client.post("/api/v1/auth/login", json={
            "email": "farmer@example.com", "password": "wrong-password"}).status_code, 401)
        login = self.client.post("/api/v1/auth/login", json={
            "email": "FARMER@example.com", "password": "palm-secret-1"})
        self.assertEqual(login.status_code, 200, login.text)
        self.assertNotIn("password", login.json()["user"])
        self.assertEqual(login.json()["user"]["uid"], stored["_id"])

        profile = self.client.get("/api/v1/users/profile", headers=headers)
        self.assertEqual(profile.status_code, 200, profile.text)
        self.assertEqual(profile.json()["user"]["farmName"], "Nile Palms")
        self.assertNotIn("password", profile.json()["user"])
        update = self.client.put("/api/v1/users/profile", headers=headers,
                                 json={"email": "farmer@example.com", "farmBlocks": 4})
        self.assertEqual(update.status_code, 200, update.text)
        self.assertEqual(self.users.find_one({"email": "farmer@example.com"})["farmBlocks"], 4)

        self.assertEqual(self.client.post("/api/v1/auth/logout", headers=headers).status_code, 200)
        self.assertEqual(self.client.get("/api/v1/users/profile", headers=headers).status_code, 401)
        # The other session, from the login above, still works.
        other = {"Authorization": "Bearer " + login.json()["token"]}
        self.assertEqual(self.client.get("/api/v1/users/profile", headers=other).status_code, 200)

    def test_the_unique_email_index_stops_a_racing_sign_up(self):
        self.sign_up()
        # A second sign-up that passed the first check before the first was saved.
        with patch.object(self.users, "find_one", return_value=None):
            response = self.client.post("/api/v1/auth/signup", json={
                "fullName": "Twin", "email": "farmer@example.com", "password": "x", "farmName": "F",
                "location": "Egypt"})
        self.assertEqual(response.status_code, 400)
        self.assertEqual(self.users.count_documents({"email": "farmer@example.com"}), 1)

    def test_scans_belong_to_their_account(self):
        farmer = self.sign_up()
        other = self.sign_up("other@example.com")
        first = self.predict(farmer)
        second = self.predict(farmer, image=b"second-photo")
        self.predict(other)
        self.assertNotIn("_id", first)
        self.assertEqual(self.scans.find_one({"id": first["id"]})["userEmail"], "farmer@example.com")

        history = self.client.get("/api/v1/scans", headers=farmer)
        self.assertEqual(history.status_code, 200, history.text)
        self.assertEqual(history.json()["total"], 2)
        self.assertEqual({scan["id"] for scan in history.json()["scans"]}, {first["id"], second["id"]})
        self.assertTrue(all("_id" not in scan for scan in history.json()["scans"]))

        with patch.object(api, "analyze_photo", AsyncMock(return_value=ANALYSIS)) as analyze:
            explained = self.client.post(f"/api/v1/scans/{first['id']}/photo-analysis", headers=farmer,
                                         files={"image": ("leaf.png", b"leaf-photo", "image/png")})
            again = self.client.post(f"/api/v1/scans/{first['id']}/photo-analysis", headers=farmer,
                                     files={"image": ("leaf.png", b"leaf-photo", "image/png")})
        self.assertEqual(explained.json()["photoAnalysis"], ANALYSIS)
        self.assertEqual(again.json()["photoAnalysis"], ANALYSIS)
        self.assertEqual(analyze.await_count, 1)
        self.assertEqual(self.scans.find_one({"id": first["id"]})["photoAnalysis"], ANALYSIS)

        check = {"status": "ready", "verdict": "consistent", "reason": {"en": "Match.", "ar": "تطابق."}}
        with patch.object(api, "check_prediction", AsyncMock(return_value=check)):
            compared = self.client.post(f"/api/v1/scans/{first['id']}/prediction-check", headers=farmer, json={})
        self.assertEqual(compared.status_code, 200, compared.text)
        self.assertEqual(self.scans.find_one({"id": first["id"]})["predictionCheck"]["verdict"], "consistent")

        with patch.object(api, "ask_assistant", AsyncMock(return_value={"status": "ready", "reply": "2"})) as ask:
            chat = self.client.post("/api/v1/assistant/chat", headers=farmer,
                                    json={"messages": [{"role": "user", "text": "How many scans?"}]})
        self.assertEqual(chat.status_code, 200, chat.text)
        summary = ask.await_args.kwargs["farmer"]
        self.assertIn("Scans: 2 in total", summary)
        self.assertIn('Farm: name "Nile Palms", 3 blocks, 120 palms in total.', summary)
        self.assertNotIn("farmer@example.com", summary)

        self.assertEqual(self.client.request("DELETE", f"/api/v1/scans/{first['id']}", headers=other,
                                             json={}).status_code, 404)
        self.assertEqual(self.client.request("DELETE", f"/api/v1/scans/{first['id']}", headers=farmer,
                                             json={}).status_code, 200)
        self.assertIsNone(self.scans.find_one({"id": first["id"]}))

    def test_deleting_an_account_removes_its_scans_and_sessions(self):
        farmer = self.sign_up()
        other = self.sign_up("other@example.com")
        self.predict(farmer)
        self.predict(other)
        response = self.client.post("/api/v1/users/delete", headers=farmer, json={"email": "farmer@example.com"})
        self.assertEqual(response.status_code, 200, response.text)
        self.assertEqual(self.users.count_documents({"email": "farmer@example.com"}), 0)
        self.assertEqual(self.scans.count_documents({"userEmail": "farmer@example.com"}), 0)
        self.assertEqual(self.sessions.count_documents({"email": "farmer@example.com"}), 0)
        self.assertEqual(self.client.get("/api/v1/users/profile", headers=farmer).status_code, 401)
        self.assertEqual(self.scans.count_documents({"userEmail": "other@example.com"}), 1)
        self.assertEqual(self.client.get("/api/v1/scans", headers=other).json()["total"], 1)

    def test_expired_sessions_are_refused_and_dropped(self):
        self.sign_up()
        old = (datetime.datetime.utcnow() - api.SESSION_LIFETIME - datetime.timedelta(minutes=1)).isoformat()
        self.sessions.insert_one({"_id": api._token_key("old-token"), "email": "farmer@example.com",
                                  "createdAt": old})
        self.assertEqual(self.client.get("/api/v1/users/profile",
                                         headers={"Authorization": "Bearer old-token"}).status_code, 401)
        self.assertIsNone(self.sessions.find_one({"_id": api._token_key("old-token")}))

    def test_old_plain_text_passwords_are_hashed_once(self):
        self.users.insert_one({"_id": "legacy", "email": "old@example.com", "password": "plain-pass",
                               "fullName": "Old", "farmName": "F"})
        self.users.insert_one({"_id": "modern", "email": "new@example.com",
                               "password": hash_password("kept"), "fullName": "New", "farmName": "F"})
        self.assertEqual(api.upgrade_stored_passwords(), 1)
        self.assertTrue(is_hashed(self.users.find_one({"_id": "legacy"})["password"]))
        self.assertEqual(api.upgrade_stored_passwords(), 0)
        self.assertEqual(self.client.post("/api/v1/auth/login", json={
            "email": "old@example.com", "password": "plain-pass"}).status_code, 200)

    def test_the_overview_counts_mongo_records(self):
        self.predict(self.sign_up())
        overview = self.client.get("/").json()
        self.assertEqual((overview["total_registered_users"], overview["total_scan_records"]), (1, 1))
        self.assertIn("MongoDB", overview["databases"]["users"])


if __name__ == "__main__":
    unittest.main()
