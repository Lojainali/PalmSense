r"""Copies the accounts and scans saved on this PC into the cloud database.

The PC's server keeps them in backend_ai/users_db.json and scans_db.json; the
cloud server reads MongoDB Atlas (.runtime/mongo-uri.txt). Accounts keep their
password hashes, so everyone signs in with the same password. Sign-in sessions
are not copied, so each phone signs in once more. An account or scan already
in the cloud is left as it is, so running this again copies nothing twice.
Only counts are printed, never a name, an email or a record. From the project
folder:

    .\.venv-ai\Scripts\python.exe -B scripts\copy_local_data_to_cloud.py
"""
import json
import os
import sys
import uuid
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from backend_ai.passwords import hash_password, is_hashed  # noqa: E402
from scripts.deploy_huggingface import RUNTIME, saved_secret  # noqa: E402

USERS_FILE = ROOT / "backend_ai" / "users_db.json"
SCANS_FILE = ROOT / "backend_ai" / "scans_db.json"


def cloud_account(email: str, entry: dict) -> dict:
    """A JSON-file account in the shape the cloud server's sign-up saves."""
    doc = entry.get("doc") if isinstance(entry.get("doc"), dict) else {
        key: value for key, value in entry.items() if key != "password"}
    account = {key: value for key, value in doc.items() if key not in ("uid", "_id", "password")}
    password = entry.get("password") or ""
    # A password saved before hashing is hashed here rather than sent as it is.
    account.update(_id=str(doc.get("uid") or uuid.uuid4()), email=email,
                   password=password if is_hashed(password) else hash_password(password))
    return account


def copy(users_file: Path, scans_file: Path, users, scans) -> dict:
    local_users = json.loads(users_file.read_text(encoding="utf-8")) if users_file.exists() else {}
    local_scans = json.loads(scans_file.read_text(encoding="utf-8")) if scans_file.exists() else []
    counts = dict.fromkeys(["accounts copied", "accounts already there", "scans copied",
                            "scans already there", "scans skipped (no account or no id)"], 0)
    for key, entry in local_users.items():
        email = key.strip().lower()
        if users.find_one({"email": email}, {"_id": 1}):
            counts["accounts already there"] += 1
        else:
            users.insert_one(cloud_account(email, entry))
            counts["accounts copied"] += 1
    for scan in local_scans:
        owner = (scan.get("userEmail") or "").strip().lower()
        # The server never shows a scan without an owner, so it is not copied.
        if not owner or not scan.get("id") or not users.find_one({"email": owner}, {"_id": 1}):
            counts["scans skipped (no account or no id)"] += 1
        elif scans.find_one({"id": scan["id"]}, {"_id": 1}):
            counts["scans already there"] += 1
        else:
            scans.insert_one({key: value for key, value in scan.items() if key != "_id"})
            counts["scans copied"] += 1
    return counts


def main():
    uri = saved_secret(RUNTIME / "mongo-uri.txt")
    if not uri:
        raise SystemExit(r".runtime\mongo-uri.txt has no connection string.")
    from pymongo import MongoClient
    client = MongoClient(uri, serverSelectionTimeoutMS=15000)
    try:
        db = client[os.environ.get("PALMSENSE_MONGO_DB", "palmsense_db")]
        db["users"].create_index("email", unique=True)
        for label, count in copy(USERS_FILE, SCANS_FILE, db["users"], db["scans"]).items():
            print(f"{label}: {count}")
        print(f"The cloud now holds {db['users'].count_documents({})} accounts "
              f"and {db['scans'].count_documents({})} scans.")
    finally:
        client.close()


if __name__ == "__main__":
    main()
