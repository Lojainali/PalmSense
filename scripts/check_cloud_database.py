r"""Checks a MongoDB Atlas connection string before the cloud server uses it.

Runs the server's own sign-up, sign-in, scan and delete code against a
separate database that is dropped afterwards, so real accounts are never
touched. The connection string is read from the clipboard (typed hidden
where the clipboard cannot be read) and is never shown, printed or saved.
From the project folder:

    .\.venv-ai\Scripts\python.exe -B scripts\check_cloud_database.py
"""
import getpass
import os
import re
import subprocess
import sys
import uuid
from pathlib import Path
from unittest.mock import patch

CHECK_DATABASE = "palmsense_connection_check"
HINTS = {
    "OperationFailure": "The database user's name or password is wrong.",
    "ServerSelectionTimeoutError": ("The cluster did not answer. Check that it is running (not paused) and that "
                                    "Network Access allows 0.0.0.0/0."),
    # mongodb+srv:// strings are looked up in DNS, which some networks fail.
    "ConfigurationError": ("The cluster's address could not be looked up, or the connection string is incomplete. "
                           "Copy it again from Connect, Drivers; if it still fails, try another network."),
    "InvalidURI": "The connection string is incomplete; copy it again from Connect, Drivers.",
}


def hint(message: str) -> str:
    return next((text for name, text in HINTS.items() if f"({name})" in message), "")


def connection_string_in(text: str) -> str:
    # Also finds it between quotes or inside a copied code sample.
    match = re.search(r"mongodb(?:\+srv)?://[^\s\"']+", text)
    return match.group(0) if match else ""


def problem_with(text: str) -> str:
    """Says what is wrong with the copied text, without repeating any of it."""
    uri = connection_string_in(text)
    if not text.strip():
        return "Nothing was copied."
    if not uri:
        return (f"The copied text ({len(text.strip())} characters) is not the connection string, "
                "which starts with mongodb+srv://.")
    if "<db_username>" in uri or "<username>" in uri:
        return "Put the database user's name in place of <db_username>."
    if "<db_password>" in uri or "<password>" in uri:
        return "Put the database user's password in place of <db_password>."
    if credentials_in(uri)[1] == "PASSWORD":
        return "Put the database user's password in place of the word PASSWORD."
    return ""


def credentials_in(uri: str):
    match = re.match(r"mongodb(?:\+srv)?://([^:@/]*):([^@/]*)@", uri)
    return match.groups() if match else ("", "")


def connection_problem(uri: str) -> str:
    """Signs in once; a refusal names the user name but never the password."""
    from pymongo import MongoClient

    client = None
    try:
        client = MongoClient(uri, serverSelectionTimeoutMS=10000)
        client.admin.command("ping")
        return ""
    except Exception as exc:
        name = type(exc).__name__
        problem = f"Could not connect ({name}). {hint(f'({name})')}".strip()
        if name == "OperationFailure":
            user, password = credentials_in(uri)
            problem += f" The string has the user name {user} and a password of {len(password)} characters."
        return problem
    finally:
        if client is not None:
            client.close()


def clipboard_text():
    if os.name != "nt":
        return None
    try:
        result = subprocess.run(["powershell", "-NoProfile", "-Command", "Get-Clipboard -Raw"],
                                capture_output=True, text=True, errors="replace", timeout=20)
    except (OSError, subprocess.TimeoutExpired):
        return None
    return result.stdout if result.returncode == 0 else None


def read_connection_string() -> str:
    # A hidden paste shows nothing and Ctrl+V may not paste there at all, so
    # the string is read from the clipboard. The prompt is still hidden: a
    # visible one showed the string, password included, when it was pasted.
    while True:
        typed = getpass.getpass("Copy the connection string (in Notepad: Ctrl+A, then Ctrl+C), then press Enter here.")
        text = clipboard_text()
        if text is None:
            text = typed
        problem = problem_with(text)
        if not problem:
            print("Got the connection string.")
            return connection_string_in(text)
        print(f"{problem} Try again.\n")


def main():
    while True:
        uri = read_connection_string()
        problem = connection_problem(uri)
        if not problem:
            break
        # Atlas takes a minute or two to apply a changed password.
        print(f"{problem} Fix it, or wait a minute if the password was just changed, then try again.\n")
    os.environ.update(PALMSENSE_MONGO_URI=uri, PALMSENSE_MONGO_DB=CHECK_DATABASE, PALMSENSE_DISCOVERY="0")
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
    try:
        from backend_ai import main as api
    except RuntimeError as exc:
        raise SystemExit(f"{exc} {hint(str(exc))}".strip()) from None
    from fastapi.testclient import TestClient

    client = TestClient(api.app)
    email = f"check-{uuid.uuid4().hex[:8]}@example.com"
    failures = 0

    def step(name, response, expected=200):
        nonlocal failures
        ok = response.status_code == expected
        failures += not ok
        print(f"{'OK  ' if ok else 'FAIL'} {name}" + ("" if ok else f" (HTTP {response.status_code})"))
        return response

    try:
        token = step("Sign up", client.post("/api/v1/auth/signup", json={
            "fullName": "Connection check", "email": email, "password": uuid.uuid4().hex,
            "farmName": "Check", "location": "Check"})).json().get("token", "")
        headers = {"Authorization": f"Bearer {token}"}
        step("Read the profile", client.get("/api/v1/users/profile", headers=headers))
        prediction = {"predictedClass": "Healthy sample", "confidence": 90.0,
                      "differential": [{"name": "Healthy sample", "confidence": 90.0}]}
        with patch.object(api, "predict_image", return_value=prediction):
            step("Save a scan", client.post("/api/v1/predict", headers=headers,
                                            files={"image": ("leaf.png", b"check", "image/png")}))
        history = step("List the scans", client.get("/api/v1/scans", headers=headers))
        if history.status_code == 200 and history.json().get("total") != 1:
            failures += 1
            print("FAIL The saved scan was not listed")
        step("Delete the account", client.post("/api/v1/users/delete", headers=headers, json={"email": email}))
    finally:
        api.mongo_client.drop_database(CHECK_DATABASE)
        print("Removed the check database.")
    print("The connection string works." if not failures else f"{failures} step(s) failed.")
    raise SystemExit(1 if failures else 0)


if __name__ == "__main__":
    main()
