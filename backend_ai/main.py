from contextlib import asynccontextmanager
from fastapi import FastAPI, HTTPException, Body, Depends, Header, UploadFile, File, Form
from fastapi.middleware.cors import CORSMiddleware
from starlette.concurrency import run_in_threadpool
from pydantic import BaseModel, EmailStr
from typing import Optional, List
import uvicorn
import datetime
import uuid
import json
import logging
import os
import io
import re
import secrets
import threading
from hashlib import sha256

import numpy as np

try:
    from .photo_analysis import analyze_photo, check_prediction, configuration_status
    from .passwords import hash_password, is_hashed, needs_upgrade, verify_password
    from .assistant import ChatRequest, ask as ask_assistant, farmer_summary
    from .model_files import APP_CLASSES, MODELS_DIR, load_models, load_reference_bank, probabilities
except ImportError:
    from photo_analysis import analyze_photo, check_prediction, configuration_status
    from passwords import hash_password, is_hashed, needs_upgrade, verify_password
    from assistant import ChatRequest, ask as ask_assistant, farmer_summary
    from model_files import APP_CLASSES, MODELS_DIR, load_models, load_reference_bank, probabilities

MAX_IMAGE_BYTES = 10 * 1024 * 1024
MAX_IMAGE_PIXELS = 25_000_000
SERVICE_ID = "palmsense-graduation-update"
API_VERSION = "3.0.0"
inference_lock = threading.Lock()
model_ready = False
photo_analysis_in_progress = set()
logger = logging.getLogger(__name__)

BASE_DIR = os.path.dirname(__file__)
USERS_DB_FILE = os.path.join(BASE_DIR, "users_db.json")
SCANS_DB_FILE = os.path.join(BASE_DIR, "scans_db.json")
SESSIONS_DB_FILE = os.path.join(BASE_DIR, "sessions_db.json")
SESSION_LIFETIME = datetime.timedelta(days=30)
sessions_lock = threading.Lock()

def load_users_db():
    if os.path.exists(USERS_DB_FILE):
        try:
            with open(USERS_DB_FILE, "r", encoding="utf-8") as f:
                return json.load(f)
        except Exception as e:
            print(f"Error loading users DB: {e}")
    return {}

def save_users_db(data):
    # Write a temporary file and replace, so an interrupted save cannot leave
    # a half-written accounts file.
    temporary = USERS_DB_FILE + ".tmp"
    try:
        with open(temporary, "w", encoding="utf-8") as f:
            json.dump(data, f, ensure_ascii=False, indent=2)
        os.replace(temporary, USERS_DB_FILE)
    except Exception as e:
        print(f"Error saving users DB: {e}")

def load_scans_db():
    if os.path.exists(SCANS_DB_FILE):
        try:
            with open(SCANS_DB_FILE, "r", encoding="utf-8") as f:
                return json.load(f)
        except Exception as e:
            print(f"Error loading scans DB: {e}")
    return []

def save_scans_db(data):
    try:
        with open(SCANS_DB_FILE, "w", encoding="utf-8") as f:
            json.dump(data, f, ensure_ascii=False, indent=2)
    except Exception as e:
        print(f"Error saving scans DB: {e}")

def load_sessions_db():
    if os.path.exists(SESSIONS_DB_FILE):
        try:
            with open(SESSIONS_DB_FILE, "r", encoding="utf-8") as f:
                return json.load(f)
        except Exception as e:
            print(f"Error loading sessions DB: {e}")
    return {}

def save_sessions_db(data):
    # Same temporary-file replace as the accounts file.
    temporary = SESSIONS_DB_FILE + ".tmp"
    try:
        with open(temporary, "w", encoding="utf-8") as f:
            json.dump(data, f, indent=2)
        os.replace(temporary, SESSIONS_DB_FILE)
    except Exception as e:
        print(f"Error saving sessions DB: {e}")

def prepare_collections(users, scans, sessions):
    """Indexes the server relies on; creating them again changes nothing."""
    # Two sign-ups racing with one email cannot both be saved.
    users.create_index("email", unique=True)
    scans.create_index([("userEmail", 1), ("createdAt", -1)])
    scans.create_index("id")
    sessions.create_index("email")


# The cloud server keeps its data in MongoDB (PALMSENSE_MONGO_URI, a secret of
# the host); without it the server uses the JSON files above, as on the
# development PC. The address holds a password, so it is never printed.
mongo_uri = os.environ.get("PALMSENSE_MONGO_URI", "").strip()
if mongo_uri:
    from pymongo import MongoClient
    try:
        mongo_client = MongoClient(mongo_uri, serverSelectionTimeoutMS=10000)
        mongo_client.admin.command("ping")
    except Exception as exc:
        # Falling back to the JSON files would hide every account and lose new
        # ones on a host whose disk is not kept, so the server stops instead.
        raise RuntimeError(f"MongoDB is configured but could not be reached ({type(exc).__name__}).") from None
    db = mongo_client[os.environ.get("PALMSENSE_MONGO_DB", "palmsense_db")]
    users_collection = db["users"]
    scans_collection = db["scans"]
    sessions_collection = db["sessions"]
    prepare_collections(users_collection, scans_collection, sessions_collection)
    use_mongo = True
    print(f"Connected to MongoDB database '{db.name}': collections users, scans and sessions.")
else:
    use_mongo = False
    persistent_users = load_users_db()
    persistent_scans = load_scans_db()
    persistent_sessions = load_sessions_db()
    print(f"MongoDB not detected. Using persistent JSON DB fallback:")
    print(f"  * users_db.json  - {len(persistent_users)} registered users")
    print(f"  * scans_db.json  - {len(persistent_scans)} scan records")
    print(f"  * sessions_db.json - {len(persistent_sessions)} sign-in sessions")

# The paper's three models (model_files.py), each run with onnxruntime.
ml_models = {}
ml_weights = {}
ml_class_names = []
ml_device = "cpu"
# ResNet-50 features of training photos, to notice a photo unlike all of them.
ml_reference = None
ml_runtime = "onnx"


def load_ml_model(folder: str = MODELS_DIR):
    global ml_models, ml_weights, ml_class_names, model_ready, ml_reference
    from PIL import Image

    model_ready = False
    ml_models.clear()
    ml_weights.clear()
    ml_class_names = []
    ml_reference = None
    try:
        models, class_names = load_models(folder)
        for model in models:
            probe = probabilities(model, Image.new("RGB", (224, 224)))
            if probe.shape != (len(class_names),) or not np.isfinite(probe).all():
                raise ValueError(f"{model.name} warm-up returned invalid predictions")
            ml_models[model.name] = model
            reported = model.reported.get("accuracy")
            print(f"   OK {model.name} loaded" + (f" (reported accuracy {reported:.2f}%)" if reported else ""))
        if not ml_models:
            print("WARNING: models.json lists no models.")
            return
        ml_class_names = class_names
        ml_reference = load_reference_bank(list(ml_models.values()), folder)
        if ml_reference is None:
            print("WARNING: No reference_bank.npz; photos unlike the training photos will not be flagged. "
                  "Run scripts/build_reference_bank.py.")
        ml_weights = {name: 1.0 / len(ml_models) for name in ml_models}
        model_ready = True
        print(f"\n   ML ENSEMBLE ready with {len(ml_models)} model(s), equal weights")
        print(f"   Classes: {ml_class_names}")
    except FileNotFoundError:
        print("WARNING: No model files found. Run scripts/convert_paper_models.py to write backend_ai/models/.")
    except ImportError:
        print("WARNING: onnxruntime is not installed. ML prediction endpoint will return an error.")
    except Exception as e:
        print(f"WARNING: Error loading ML models: {e}")


def predict_image(image_bytes: bytes) -> dict:
    from PIL import Image, ImageOps, UnidentifiedImageError

    if not model_ready or not ml_models:
        raise HTTPException(status_code=503, detail="No ML models loaded. Run scripts/convert_paper_models.py.")

    if not image_bytes:
        raise HTTPException(status_code=400, detail="Empty image file.")
    if len(image_bytes) > MAX_IMAGE_BYTES:
        raise HTTPException(status_code=413, detail="Image must be 10 MB or smaller.")
    try:
        with Image.open(io.BytesIO(image_bytes)) as source:
            if source.width * source.height > MAX_IMAGE_PIXELS or max(source.size) > 12000:
                raise HTTPException(status_code=413, detail="Image dimensions are too large.")
            if source.format not in ("JPEG", "PNG", "WEBP") or getattr(source, "is_animated", False):
                raise HTTPException(status_code=400, detail="Use a still JPEG, PNG or WebP image.")
            image = ImageOps.exif_transpose(source).convert("RGB")
    except HTTPException:
        raise
    except Image.DecompressionBombError:
        raise HTTPException(status_code=413, detail="Image dimensions are too large.")
    except (UnidentifiedImageError, OSError, ValueError):
        raise HTTPException(status_code=400, detail="The image could not be read.")

    weighted_probs     = None
    individual_results = {}

    # Each model sees the photo as in the paper's tests (model_files.py); the
    # result is their average. The old model's Black Scorch logit shift is
    # gone: it made up for that model's loss weights, not these.
    with inference_lock:
        for name, model in ml_models.items():
            probs = probabilities(model, image)
            if probs.shape != (len(ml_class_names),) or not np.isfinite(probs).all():
                raise HTTPException(status_code=503, detail="Model returned invalid predictions.")

            # Terminal diagnostic log
            raw_scores = {ml_class_names[i]: f"{round(float(probs[i])*100, 1)}%" for i in range(len(ml_class_names))}
            print(f"[Inference Diagnostic] {name}: {raw_scores}")

            weight  = ml_weights.get(name, 1.0 / len(ml_models))
            pred = int(np.argmax(probs))

            individual_results[name] = {
                "predictedClass": ml_class_names[pred],
                "confidence":     round(float(probs[pred]) * 100, 2),
            }

            if weighted_probs is None:
                weighted_probs = probs * weight
            else:
                weighted_probs = weighted_probs + probs * weight

        similarity = ml_reference.score(image) if ml_reference is not None else None

    weighted_probs = weighted_probs / weighted_probs.sum()

    predicted = int(np.argmax(weighted_probs))
    top_conf = round(float(weighted_probs[predicted]) * 100, 2)
    reliability = assess_reliability(similarity)

    differential = sorted(
        [{"name": c, "confidence": round(float(weighted_probs[i]) * 100, 2)}
         for i, c in enumerate(ml_class_names)],
        key=lambda x: x["confidence"],
        reverse=True,
    )
    # Rachis Blight is not predicted any more, but older apps need all five.
    differential += [{"name": c, "confidence": 0.0} for c in APP_CLASSES if c not in ml_class_names]

    return {
        "predictedClass":       ml_class_names[predicted],
        "confidence":           top_conf,
        "differential":         differential,
        "modelsUsed":           len(ml_models),
        "individualPredictions": individual_results,
        "reliability":          reliability,
    }


def assess_reliability(similarity) -> dict:
    """Whether the photo shows a palm leaf at all.

    The models always answer with one of their four classes, even for a
    keyboard. A photo far from every training photo (below the threshold that
    scripts/build_reference_bank.py stores) is "not_a_palm_leaf", and the app
    then shows "No palm leaf found" instead of a disease. The class and
    probabilities are still returned unchanged, for older apps.

    Models that chose different classes are not flagged: the owner removed
    that warning on 2026-12-03 (each model's answer is still returned in
    individualPredictions). There is no confidence cut-off either: on wide
    phone photos the models are often confidently wrong together, so one
    would not have helped (checked 2026-12-02)."""
    reason = None
    if similarity is not None and ml_reference is not None and similarity < ml_reference.threshold:
        reason = "not_a_palm_leaf"
    return {
        "reliable": reason is None,
        "reason": reason,
        "similarity": None if similarity is None else round(float(similarity), 3),
        "similarityThreshold": None if ml_reference is None else round(float(ml_reference.threshold), 3),
    }

import socket
import threading

def start_discovery_responder():
    def _listen():
        try:
            sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
            sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
            sock.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)
            sock.bind(("", 8888))
            print("[Discovery] UDP broadcast listener active on port 8888 (Auto-Connect enabled)")
            while True:
                data, addr = sock.recvfrom(1024)
                if b"PALMSENSE_DISCOVER" in data:
                    client_ip = addr[0]
                    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
                    try:
                        s.connect((client_ip, 8000))
                        local_ip = s.getsockname()[0]
                    except Exception:
                        local_ip = socket.gethostbyname(socket.gethostname())
                    finally:
                        s.close()
                    reply = f"PALMSENSE_SERVER:http://{local_ip}:8000/api/v1".encode("utf-8")
                    sock.sendto(reply, addr)
                    print(f"[Discovery] Auto-connected mobile client at {client_ip} -> {local_ip}:8000")
        except Exception as e:
            print(f"[Discovery] UDP listener note: {e}")

    t = threading.Thread(target=_listen, daemon=True)
    t.start()

def upgrade_stored_passwords() -> int:
    """Replace plain-text passwords saved before hashing with salted hashes.

    The original password is only needed once, to compute the hash, so every
    account keeps logging in with the same password. Returns how many changed.
    """
    upgraded = 0
    if use_mongo:
        for user in users_collection.find({}, {"password": 1}):
            stored = user.get("password")
            if isinstance(stored, str) and stored and not is_hashed(stored):
                users_collection.update_one({"_id": user["_id"]},
                                            {"$set": {"password": hash_password(stored)}})
                upgraded += 1
    else:
        for entry in persistent_users.values():
            stored = entry.get("password") if isinstance(entry, dict) else None
            if isinstance(stored, str) and stored and not is_hashed(stored):
                entry["password"] = hash_password(stored)
                upgraded += 1
        if upgraded:
            save_users_db(persistent_users)
    if upgraded:
        print(f"Upgraded {upgraded} stored password(s) from plain text to hashes.")
    return upgraded


@asynccontextmanager
async def lifespan(application: FastAPI):
    upgrade_stored_passwords()
    # The cloud host has no local network to announce the server on.
    if os.environ.get("PALMSENSE_DISCOVERY", "1") != "0":
        start_discovery_responder()
    if not model_ready:  # already loaded at import on the cloud host
        load_ml_model()
    yield

app = FastAPI(
    title="PalmSense REST API Engine",
    description="User Management (users_db) + AI Disease Predictions (scans_db) - SEPARATE databases",
    version="3.0.0",
    lifespan=lifespan,
)

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

class SignUpRequest(BaseModel):
    fullName: str
    email: EmailStr
    password: str
    farmName: str
    location: str
    farmBlocks: int = 1
    totalPalmCount: int = 0

class LoginRequest(BaseModel):
    email: EmailStr
    password: str

class ProfileUpdateRequest(BaseModel):
    email: EmailStr
    fullName: Optional[str] = None
    farmName: Optional[str] = None
    location: Optional[str] = None
    farmBlocks: Optional[int] = None
    totalPalmCount: Optional[int] = None

class DeleteAccountRequest(BaseModel):
    email: EmailStr

@app.get("/")
def health_check():
    if use_mongo:
        user_count = users_collection.count_documents({})
        scan_count = scans_collection.count_documents({})
    else:
        user_count = len(persistent_users)
        scan_count = len(persistent_scans)
    return {
        "service_id": SERVICE_ID,
        "api_version": API_VERSION,
        "model_ready": model_ready,
        "status": "online",
        "databases": {
            "users": "MongoDB 'users' collection" if use_mongo else "users_db.json",
            "scans": "MongoDB 'scans' collection" if use_mongo else "scans_db.json",
        },
        "total_registered_users": user_count,
        "total_scan_records": scan_count,
        "ml_models_loaded": list(ml_models.keys()),
        "ml_ensemble_mode": len(ml_models) > 1,
        "ml_classes": ml_class_names if ml_models else [],
        "service": "PalmSense REST API v3.0"
    }

@app.get("/health")
def model_health():
    from fastapi.responses import JSONResponse
    return JSONResponse(status_code=200 if model_ready else 503, content={
        "service": "PalmSense REST API v3.0",
        "service_id": SERVICE_ID,
        "api_version": API_VERSION,
        "model_ready": model_ready,
        "ml_models_loaded": list(ml_models),
        "photo_analysis": configuration_status(),
    })

# There is intentionally no endpoint that lists every account: it exposed all
# names, emails and farm details without signing in, and the app never used it.

# Sign-in sessions. Login and sign-up return a random token, and every account
# request must send it as "Authorization: Bearer <token>". Only a SHA-256 of
# each token is stored, so the sessions file cannot be used to sign in.

def _token_key(token: str) -> str:
    return sha256(token.encode("utf-8")).hexdigest()


def _session_expired(created_at, now) -> bool:
    try:
        return now - datetime.datetime.fromisoformat(created_at) > SESSION_LIFETIME
    except (TypeError, ValueError):
        return True


def issue_token(email: str) -> str:
    token = secrets.token_urlsafe(32)
    now = datetime.datetime.utcnow()
    record = {"email": email, "createdAt": now.isoformat()}
    if use_mongo:
        sessions_collection.delete_many({"createdAt": {"$lt": (now - SESSION_LIFETIME).isoformat()}})
        sessions_collection.insert_one({"_id": _token_key(token), **record})
    else:
        with sessions_lock:
            for key in [k for k, s in persistent_sessions.items()
                        if _session_expired(s.get("createdAt"), now)]:
                del persistent_sessions[key]
            persistent_sessions[_token_key(token)] = record
            save_sessions_db(persistent_sessions)
    return token


def _revoke_session(key: str):
    if use_mongo:
        sessions_collection.delete_one({"_id": key})
    else:
        with sessions_lock:
            if persistent_sessions.pop(key, None) is not None:
                save_sessions_db(persistent_sessions)


def revoke_account_sessions(email: str):
    if use_mongo:
        sessions_collection.delete_many({"email": email})
    else:
        with sessions_lock:
            keys = [k for k, s in persistent_sessions.items() if s.get("email") == email]
            for key in keys:
                del persistent_sessions[key]
            if keys:
                save_sessions_db(persistent_sessions)


def _account_exists(email: str) -> bool:
    if use_mongo:
        return users_collection.count_documents({"email": email}, limit=1) > 0
    return email in persistent_users


def _sign_in_again() -> HTTPException:
    return HTTPException(status_code=401, detail="Sign in again.",
                         headers={"WWW-Authenticate": "Bearer"})


def _bearer_token(authorization: Optional[str]) -> str:
    scheme, _, token = (authorization or "").partition(" ")
    if scheme.lower() != "bearer" or not token.strip():
        raise _sign_in_again()
    return token.strip()


def signed_in_account(authorization: Optional[str] = Header(None)) -> str:
    """The account whose sign-in token this request carries; HTTP 401 otherwise."""
    key = _token_key(_bearer_token(authorization))
    if use_mongo:
        session = sessions_collection.find_one({"_id": key})
    else:
        session = persistent_sessions.get(key)
    email = session.get("email") if isinstance(session, dict) else None
    if (not email or _session_expired(session.get("createdAt"), datetime.datetime.utcnow())
            or not _account_exists(email)):
        if session is not None:
            _revoke_session(key)
        raise _sign_in_again()
    return email


def _named_account(account: str, email) -> str:
    # The token decides the account. A request that also names an account,
    # as the app does, must name that same one.
    named = (email or "").strip().lower()
    if named and named != account:
        raise HTTPException(status_code=403, detail="This sign-in belongs to another account.")
    return account


# Failed sign-ins per email. After MAX_FAILED_LOGINS within LOGIN_LOCK_WINDOW
# that email's sign-ins are refused until the oldest failure ages out, so a
# password cannot be guessed quickly on a server open to the internet. The
# count lives in memory and restarts with the server.
MAX_FAILED_LOGINS = 5
LOGIN_LOCK_WINDOW = datetime.timedelta(minutes=15)
MAX_TRACKED_LOGIN_EMAILS = 10000
_failed_logins: dict = {}
_failed_logins_lock = threading.Lock()


def _login_wait_seconds(email: str, now: datetime.datetime) -> int:
    """Seconds until this email may try again; 0 when it may try now."""
    with _failed_logins_lock:
        recent = [moment for moment in _failed_logins.get(email, []) if now - moment < LOGIN_LOCK_WINDOW]
        if recent:
            _failed_logins[email] = recent
        else:
            _failed_logins.pop(email, None)
        if len(recent) < MAX_FAILED_LOGINS:
            return 0
        return int((recent[0] + LOGIN_LOCK_WINDOW - now).total_seconds()) + 1


def _remember_failed_login(email: str, now: datetime.datetime):
    with _failed_logins_lock:
        if len(_failed_logins) >= MAX_TRACKED_LOGIN_EMAILS:
            # Many emails at once: keep only failures that still count.
            for key in [k for k, moments in _failed_logins.items() if now - moments[-1] >= LOGIN_LOCK_WINDOW]:
                del _failed_logins[key]
        _failed_logins.setdefault(email, []).append(now)


def _forget_failed_logins(email: str):
    with _failed_logins_lock:
        _failed_logins.pop(email, None)


@app.post("/api/v1/auth/signup")
def signup(req: SignUpRequest):
    email = req.email.lower()

    if use_mongo:
        from pymongo.errors import DuplicateKeyError
        if users_collection.find_one({"email": email}):
            raise HTTPException(status_code=400, detail="Email is already registered.")
        user_doc = {
            "_id": str(uuid.uuid4()),
            "fullName": req.fullName,
            "email": email,
            "password": hash_password(req.password),
            "farmName": req.farmName,
            "location": req.location,
            "farmBlocks": req.farmBlocks,
            "totalPalmCount": req.totalPalmCount,
            "createdAt": datetime.datetime.utcnow().isoformat()
        }
        try:
            users_collection.insert_one(user_doc)
        except DuplicateKeyError:
            raise HTTPException(status_code=400, detail="Email is already registered.") from None
        user_doc.pop("password", None)
        user_doc["uid"] = user_doc["_id"]
        return {"status": "success", "user": user_doc, "token": issue_token(email)}
    else:
        if email in persistent_users:
            raise HTTPException(status_code=400, detail="Email is already registered.")
        user_doc = {
            "uid": str(uuid.uuid4()),
            "fullName": req.fullName,
            "email": email,
            "farmName": req.farmName,
            "location": req.location,
            "farmBlocks": req.farmBlocks,
            "totalPalmCount": req.totalPalmCount,
            "createdAt": datetime.datetime.utcnow().isoformat()
        }
        persistent_users[email] = {"password": hash_password(req.password), "doc": user_doc}
        save_users_db(persistent_users)
        return {"status": "success", "user": user_doc, "token": issue_token(email)}

@app.post("/api/v1/auth/login")
def login(req: LoginRequest):
    email = req.email.lower()
    now = datetime.datetime.utcnow()
    wait = _login_wait_seconds(email, now)
    if wait:
        minutes = (wait + 59) // 60
        raise HTTPException(status_code=429, headers={"Retry-After": str(wait)},
                            detail=f"Too many failed sign-ins. Try again in {minutes} minute{'s' if minutes > 1 else ''}.")

    if use_mongo:
        user = users_collection.find_one({"email": email})
        if not user or not verify_password(req.password, user.get("password")):
            _remember_failed_login(email, now)
            raise HTTPException(status_code=401, detail="Invalid email or password.")
        if needs_upgrade(user.get("password")):
            users_collection.update_one({"_id": user["_id"]},
                                        {"$set": {"password": hash_password(req.password)}})
        user.pop("password", None)
        user["uid"] = str(user["_id"])
        user.pop("_id", None)
        _forget_failed_logins(email)
        return {"status": "success", "user": user, "token": issue_token(email)}
    else:
        user_entry = persistent_users.get(email)
        if not user_entry or not verify_password(req.password, user_entry.get("password")):
            _remember_failed_login(email, now)
            raise HTTPException(status_code=401, detail="Invalid email or password.")
        # An old plain-text (or weaker) password is replaced on a correct login.
        if needs_upgrade(user_entry.get("password")):
            user_entry["password"] = hash_password(req.password)
            save_users_db(persistent_users)
        _forget_failed_logins(email)
        return {"status": "success", "user": user_entry["doc"], "token": issue_token(email)}

@app.post("/api/v1/auth/logout")
def logout(authorization: Optional[str] = Header(None)):
    # Ends only this device's session. Signing out twice is not an error.
    _revoke_session(_token_key(_bearer_token(authorization)))
    return {"status": "success"}

@app.put("/api/v1/users/profile")
def update_profile(req: ProfileUpdateRequest, account: str = Depends(signed_in_account)):
    email = _named_account(account, req.email)
    updates = {}
    if req.fullName is not None: updates["fullName"] = req.fullName
    if req.farmName is not None: updates["farmName"] = req.farmName
    if req.location is not None: updates["location"] = req.location
    if req.farmBlocks is not None: updates["farmBlocks"] = req.farmBlocks
    if req.totalPalmCount is not None: updates["totalPalmCount"] = req.totalPalmCount

    if use_mongo:
        result = users_collection.update_one({"email": email}, {"$set": updates})
        if result.matched_count == 0:
            raise HTTPException(status_code=404, detail="User not found.")
    else:
        if email in persistent_users:
            persistent_users[email]["doc"].update(updates)
            save_users_db(persistent_users)
        else:
            raise HTTPException(status_code=404, detail="User not found.")

    return {"status": "success", "message": "Profile updated successfully"}

@app.get("/api/v1/users/profile")
def get_profile(email: str = "", account: str = Depends(signed_in_account)):
    email = _named_account(account, email)
    if use_mongo:
        user = users_collection.find_one({"email": email})
        if not user:
            raise HTTPException(status_code=404, detail="User not found.")
        user.pop("password", None)
        user["uid"] = str(user["_id"])
        user.pop("_id", None)
        return {"status": "success", "user": user}
    else:
        user_entry = persistent_users.get(email)
        if not user_entry:
            raise HTTPException(status_code=404, detail="User not found.")
        return {"status": "success", "user": user_entry["doc"]}

@app.delete("/api/v1/users/account")
@app.post("/api/v1/users/delete")
def delete_account(req: DeleteAccountRequest, account: str = Depends(signed_in_account)):
    email = _named_account(account, req.email)

    if use_mongo:
        result = users_collection.delete_one({"email": email})
        if result.deleted_count == 0:
            raise HTTPException(status_code=404, detail="Account not found.")
        scans_collection.delete_many({"userEmail": email})
    else:
        if email in persistent_users:
            del persistent_users[email]
            save_users_db(persistent_users)
            old_len = len(persistent_scans)
            persistent_scans[:] = [s for s in persistent_scans if s.get("userEmail") != email]
            if len(persistent_scans) != old_len:
                save_scans_db(persistent_scans)
        else:
            raise HTTPException(status_code=404, detail="Account not found.")
    # Every device signed in to the deleted account is signed out.
    revoke_account_sessions(email)

    return {"status": "success", "message": f"Account {email} and all scan history permanently deleted."}

@app.post("/api/v1/predict")
async def predict_leaf(
    image: UploadFile = File(...),
    userEmail: str = Form(""),
    blockLabel: str = Form("Block A"),
    account: str = Depends(signed_in_account),
):
    owner = _named_account(account, userEmail)
    try:
        image_bytes = await image.read(MAX_IMAGE_BYTES + 1)
    finally:
        await image.close()
    if len(image_bytes) > MAX_IMAGE_BYTES:
        raise HTTPException(status_code=413, detail="Image must be 10 MB or smaller.")
    if len(image_bytes) == 0:
        raise HTTPException(status_code=400, detail="Empty image file.")

    result = await run_in_threadpool(predict_image, image_bytes)

    now = datetime.datetime.utcnow()
    scan_record = {
        "id": str(uuid.uuid4()),
        "userEmail": owner,
        "predictedClass": result["predictedClass"],
        "diseaseName": result["predictedClass"],
        "confidence": result["confidence"],
        "differential": result["differential"],
        "blockLabel": blockLabel,
        "dateLabel": now.strftime("%Y-%m-%d"),
        "timeLabel": now.strftime("%H:%M:%S"),
        "createdAt": now.isoformat(),
        "imageSha256": sha256(image_bytes).hexdigest(),
        # Each model's own answer, kept so the result screen can show them later too.
        "individualPredictions": result.get("individualPredictions") or {},
        # Whether the result can be trusted (assess_reliability), kept for History.
        "reliability": result.get("reliability"),
    }

    if use_mongo:
        scans_collection.insert_one(scan_record.copy())
    else:
        persistent_scans.append(scan_record)
        save_scans_db(persistent_scans)

    return {
        "status": "success",
        "prediction": result,
        "scan": scan_record,
    }

def _find_scan(scan_id: str):
    if use_mongo:
        return scans_collection.find_one({"id": scan_id}, {"_id": 0})
    return next((scan for scan in persistent_scans if scan.get("id") == scan_id), None)


def _scan_owner(scan) -> str:
    return (scan.get("userEmail") or "").strip().lower()


def _find_owned_scan(scan_id: str, owner: str):
    # Another account's scan, or an old row saved without an owner, is
    # reported exactly like a missing one.
    scan = _find_scan(scan_id)
    if scan is None or _scan_owner(scan) != owner:
        return None
    return scan


@app.post("/api/v1/scans/{scan_id}/photo-analysis")
async def explain_scan_photo(scan_id: str, image: UploadFile = File(...),
                             userEmail: str = Form(""),
                             account: str = Depends(signed_in_account)):
    # The explanation is a separate request so a slow provider cannot lose a
    # completed local prediction. Bind it to the exact originally scanned file.
    try:
        image_bytes = await image.read(MAX_IMAGE_BYTES + 1)
    finally:
        await image.close()
    owner = _named_account(account, userEmail)
    if not image_bytes:
        raise HTTPException(status_code=400, detail="Empty image file.")
    if len(image_bytes) > MAX_IMAGE_BYTES:
        raise HTTPException(status_code=413, detail="Image must be 10 MB or smaller.")
    scan = _find_owned_scan(scan_id, owner)
    if scan is None:
        raise HTTPException(status_code=404, detail="Scan not found.")
    if not scan.get("imageSha256"):
        return {"status": "success", "photoAnalysis": {
            "status": "unavailable", "reason": "legacy_scan"}}
    if scan["imageSha256"] != sha256(image_bytes).hexdigest():
        raise HTTPException(status_code=409, detail="The image does not match this scan.")
    existing = scan.get("photoAnalysis")
    if isinstance(existing, dict) and existing.get("status") == "ready":
        return {"status": "success", "photoAnalysis": existing}
    if scan_id in photo_analysis_in_progress:
        return {"status": "success", "photoAnalysis": {
            "status": "unavailable", "reason": "in_progress"}}

    photo_analysis_in_progress.add(scan_id)
    try:
        try:
            analysis = await analyze_photo(image_bytes)
        except Exception as exc:
            # Optional provider failure must not invalidate the saved prediction
            # or expose provider credentials / raw response bodies.
            logger.warning("Photo analysis failed: stage=endpoint error_type=%s", type(exc).__name__)
            analysis = {"status": "unavailable", "reason": "service_error"}
        # A scan may have been deleted while the remote service was running.
        current = _find_owned_scan(scan_id, owner)
        if current is None:
            raise HTTPException(status_code=404, detail="Scan not found.")
        if analysis.get("status") == "ready":
            if use_mongo:
                scans_collection.update_one({"id": scan_id}, {"$set": {"photoAnalysis": analysis}})
            else:
                current["photoAnalysis"] = analysis
                save_scans_db(persistent_scans)
        return {"status": "success", "photoAnalysis": analysis}
    finally:
        photo_analysis_in_progress.discard(scan_id)


_CLASSIFIER_LABELS = {
    "black scorch": "Black Scorch",
    "fusarium wilt": "Fusarium Wilt",
    "rachis blight": "Rachis Blight",
    "healthy sample": "Healthy",
    "healthy": "Healthy",
    "leaf spots": "Leaf Spots",
}


def _classifier_label(value) -> Optional[str]:
    if not isinstance(value, str):
        return None
    clean = re.sub(r"^\d+\.\s*", "", value).strip().lower()
    return _CLASSIFIER_LABELS.get(clean)


@app.post("/api/v1/scans/{scan_id}/prediction-check")
async def check_scan_prediction(scan_id: str, email: str = Body("", embed=True),
                                account: str = Depends(signed_in_account)):
    # Compares the saved photo description, written without the classifier's
    # label, with the typical signs of the predicted class. Text only: the
    # photo is not sent again, and a failure never changes the prediction.
    owner = _named_account(account, email)
    scan = _find_owned_scan(scan_id, owner)
    if scan is None:
        raise HTTPException(status_code=404, detail="Scan not found.")
    existing = scan.get("predictionCheck")
    if isinstance(existing, dict) and existing.get("status") == "ready":
        return {"status": "success", "predictionCheck": existing}
    analysis = scan.get("photoAnalysis")
    if not isinstance(analysis, dict) or analysis.get("status") != "ready":
        return {"status": "success", "predictionCheck": {
            "status": "unavailable", "reason": "analysis_not_ready"}}
    label = _classifier_label(scan.get("predictedClass"))
    if label is None:
        return {"status": "success", "predictionCheck": {
            "status": "unavailable", "reason": "unknown_prediction"}}
    busy_key = f"prediction-check:{scan_id}"
    if busy_key in photo_analysis_in_progress:
        return {"status": "success", "predictionCheck": {
            "status": "unavailable", "reason": "in_progress"}}

    photo_analysis_in_progress.add(busy_key)
    try:
        try:
            check = await check_prediction(analysis, label)
        except Exception as exc:
            logger.warning("Prediction check failed: stage=endpoint error_type=%s", type(exc).__name__)
            check = {"status": "unavailable", "reason": "service_error"}
        current = _find_owned_scan(scan_id, owner)
        if current is None:
            raise HTTPException(status_code=404, detail="Scan not found.")
        if check.get("status") == "ready":
            if use_mongo:
                scans_collection.update_one({"id": scan_id}, {"$set": {"predictionCheck": check}})
            else:
                current["predictionCheck"] = check
                save_scans_db(persistent_scans)
        return {"status": "success", "predictionCheck": check}
    finally:
        photo_analysis_in_progress.discard(busy_key)


@app.get("/api/v1/scans")
def get_scan_history(email: str = "", account: str = Depends(signed_in_account)):
    # Only the signed-in account's own scans. Older rows saved without an
    # owner stay in the database but are never shown to any account.
    scans = _scans_of(_named_account(account, email))
    return {"status": "success", "scans": scans, "total": len(scans)}


def _scans_of(owner: str) -> list:
    """The account's own scans, newest first, exactly as History lists them."""
    if use_mongo:
        scans = list(scans_collection.find({"userEmail": owner}).sort("createdAt", -1))
        for s in scans:
            s.pop("_id", None)
        return scans
    filtered = [s for s in persistent_scans if _scan_owner(s) == owner]
    filtered.sort(key=lambda x: x.get("createdAt", ""), reverse=True)
    return filtered

@app.delete("/api/v1/scans")
def clear_scan_history(email: str = Body("", embed=True),
                       account: str = Depends(signed_in_account)):
    owner = _named_account(account, email)
    if use_mongo:
        result = scans_collection.delete_many({"userEmail": owner})
        deleted = result.deleted_count
    else:
        old_len = len(persistent_scans)
        persistent_scans[:] = [
            s for s in persistent_scans if _scan_owner(s) != owner
        ]
        deleted = old_len - len(persistent_scans)
        if deleted:
            save_scans_db(persistent_scans)

    return {"status": "success", "deleted": deleted, "message": "Scan history cleared."}


@app.delete("/api/v1/scans/{scan_id}")
def delete_scan(scan_id: str, email: str = Body("", embed=True),
                account: str = Depends(signed_in_account)):
    # Only the scan's own account can delete it; any other scan id is
    # reported as not found and left untouched.
    owner = _named_account(account, email)
    if use_mongo:
        result = scans_collection.delete_one({"id": scan_id, "userEmail": owner})
        if result.deleted_count == 0:
            raise HTTPException(status_code=404, detail="Scan record not found.")
    else:
        old_len = len(persistent_scans)
        persistent_scans[:] = [
            s for s in persistent_scans
            if s.get("id") != scan_id or _scan_owner(s) != owner
        ]
        if len(persistent_scans) == old_len:
            raise HTTPException(status_code=404, detail="Scan record not found.")
        save_scans_db(persistent_scans)

    return {"status": "success", "message": "Scan record deleted."}


@app.post("/api/v1/assistant/chat")
async def assistant_chat(req: ChatRequest, account: str = Depends(signed_in_account)):
    # Signed-in accounts only, so the shared AI quota is not open to anyone on
    # the network. The app keeps the conversation; nothing is saved here.
    busy_key = f"assistant:{account}"
    if busy_key in photo_analysis_in_progress:
        return {"status": "success", "assistant": {
            "status": "unavailable", "reason": "in_progress"}}
    photo_analysis_in_progress.add(busy_key)
    try:
        try:
            # Only this account's own scans and farm size, and the weather the
            # app shows, so the assistant can answer "how many scans have I
            # done?" or "how humid is it?". The latest scan's AI texts come in
            # the app's language.
            if use_mongo:
                profile = users_collection.find_one({"email": account}, {"_id": 0, "password": 0})
            else:
                profile = (persistent_users.get(account) or {}).get("doc")
            farmer = farmer_summary(_scans_of(account), profile, req.utcOffsetMinutes,
                                    weather=req.weather, language=req.language)
            reply = await ask_assistant(req, farmer=farmer)
        except Exception as exc:
            import traceback
            traceback.print_exc()
            logger.warning("Assistant failed: stage=endpoint error_type=%s", type(exc).__name__)
            reply = {"status": "unavailable", "reason": "service_error"}
        return {"status": "success", "assistant": reply}
    finally:
        photo_analysis_in_progress.discard(busy_key)

COUNTRY_REGIONAL_COORDS = {
    "egypt": ("Egypt", 30.0444, 31.2357, "Egypt"),
    "saudi arabia": ("Saudi Arabia", 24.7136, 46.6753, "Saudi Arabia"),
    "united arab emirates": ("United Arab Emirates", 24.4539, 54.3773, "United Arab Emirates"),
    "iraq": ("Iraq", 33.3152, 44.3661, "Iraq"),
    "algeria": ("Algeria", 36.7538, 3.0588, "Algeria"),
    "oman": ("Oman", 23.5880, 58.3829, "Oman"),
    "morocco": ("Morocco", 34.0209, -6.8416, "Morocco"),
    "tunisia": ("Tunisia", 36.8065, 10.1815, "Tunisia"),
    "kuwait": ("Kuwait", 29.3759, 47.9774, "Kuwait"),
    "qatar": ("Qatar", 25.2854, 51.5310, "Qatar"),
    "bahrain": ("Bahrain", 26.2285, 50.5860, "Bahrain"),
    "jordan": ("Jordan", 31.9454, 35.9284, "Jordan"),
}

@app.get("/api/v1/weather")
def get_weather(location: str = "", lat: Optional[float] = None, lon: Optional[float] = None):
    import urllib.request, urllib.parse, json as _json

    if lat is not None or lon is not None:
        # The phone's own position: no place name is guessed or looked up.
        if lat is None or lon is None or not (-90 <= lat <= 90) or not (-180 <= lon <= 180):
            raise HTTPException(status_code=400, detail="Valid lat and lon are both required.")
        city_name, country = "", ""
    else:
        q = location.strip()
        if not q:
            raise HTTPException(status_code=400, detail="A location or lat/lon is required.")
        
        # When a whole country is selected (e.g. from the app's country list),
        # geocoding the country name returns the geometric center of the landmass
        # (e.g. Egypt -> deep in the Western Sahara desert at 27.0°N, 30.0°E),
        # which diverges significantly from inhabited and agricultural regions.
        # We map countries to their primary populated/agricultural centers.
        q_clean = q.lower().strip()
        matched_country = None
        for c_key, c_val in COUNTRY_REGIONAL_COORDS.items():
            if q_clean == c_key:
                matched_country = c_val
                break

        if matched_country is not None:
            city_name, lat, lon, country = matched_country
        else:
            try:
                if "," in q:
                    city_part, country_part = [p.strip() for p in q.split(",", 1)]
                    geo_url = f"https://geocoding-api.open-meteo.com/v1/search?name={urllib.parse.quote(city_part)}&count=10&language=en&format=json"
                    req = urllib.request.Request(geo_url, headers={"User-Agent": "PalmSense/3.0"})
                    with urllib.request.urlopen(req, timeout=6) as resp:
                        geo_data = _json.loads(resp.read().decode())
                    results = geo_data.get("results", [])
                    country_lower = country_part.lower()
                    matched = [
                        r for r in results
                        if country_lower in r.get("country", "").lower()
                        or r.get("country", "").lower() in country_lower
                    ]
                    if matched:
                        results = matched
                else:
                    geo_url = f"https://geocoding-api.open-meteo.com/v1/search?name={urllib.parse.quote(q)}&count=1&language=en&format=json"
                    req = urllib.request.Request(geo_url, headers={"User-Agent": "PalmSense/3.0"})
                    with urllib.request.urlopen(req, timeout=6) as resp:
                        geo_data = _json.loads(resp.read().decode())
                    results = geo_data.get("results", [])
            except Exception as e:
                raise HTTPException(status_code=502, detail=f"Location lookup failed: {e}")
            # A failed lookup is an error, never weather for a substitute place.
            if not results:
                raise HTTPException(status_code=404, detail="Location not found.")
            lat = results[0]["latitude"]
            lon = results[0]["longitude"]
            city_name = results[0].get("name", q)
            country = results[0].get("country", "")

    try:
        weather_url = (
            f"https://api.open-meteo.com/v1/forecast"
            f"?latitude={lat}&longitude={lon}"
            f"&current=temperature_2m,relative_humidity_2m,wind_speed_10m,weather_code"
            f"&wind_speed_unit=kmh&timezone=auto"
        )
        req = urllib.request.Request(weather_url, headers={"User-Agent": "PalmSense/3.0"})
        with urllib.request.urlopen(req, timeout=8) as resp:
            w = _json.loads(resp.read().decode())
        cur = w["current"]
        temp_c = float(cur["temperature_2m"])
        humidity = int(cur["relative_humidity_2m"])
        wind_kph = float(cur["wind_speed_10m"])
        wmo_code = int(cur.get("weather_code", 0))

        WMO_DESC = {
            0: "Clear sky", 1: "Mainly clear", 2: "Partly cloudy", 3: "Overcast",
            45: "Fog", 48: "Icy fog", 51: "Light drizzle", 53: "Moderate drizzle",
            55: "Dense drizzle", 61: "Slight rain", 63: "Moderate rain", 65: "Heavy rain",
            71: "Slight snow", 73: "Moderate snow", 75: "Heavy snow",
            80: "Slight showers", 81: "Moderate showers", 82: "Violent showers",
            95: "Thunderstorm", 99: "Thunderstorm with hail",
        }
        condition_text = WMO_DESC.get(wmo_code, "Partly Cloudy")

        if wmo_code == 0:
            icon = "//cdn.weatherapi.com/weather/64x64/day/113.png"
        elif wmo_code <= 3:
            icon = "//cdn.weatherapi.com/weather/64x64/day/116.png"
        elif wmo_code <= 48:
            icon = "//cdn.weatherapi.com/weather/64x64/day/143.png"
        elif wmo_code <= 67:
            icon = "//cdn.weatherapi.com/weather/64x64/day/296.png"
        elif wmo_code <= 77:
            icon = "//cdn.weatherapi.com/weather/64x64/day/326.png"
        elif wmo_code <= 82:
            icon = "//cdn.weatherapi.com/weather/64x64/day/308.png"
        else:
            icon = "//cdn.weatherapi.com/weather/64x64/day/389.png"

        if country and city_name.lower() != country.lower():
            full_city = f"{city_name}, {country}"
        else:
            full_city = city_name

        print(f"[Weather API] Location: {location!r} -> {full_city} ({lat}, {lon}) | Temp: {temp_c}°C, Humidity: {humidity}%, Wind: {wind_kph} km/h")

        return {
            "status": "success",
            "location": {"name": full_city, "lat": lat, "lon": lon},
            "current": {
                "temp_c": round(temp_c, 1),
                "humidity": humidity,
                "wind_kph": round(wind_kph, 1),
                "condition": {"text": condition_text, "icon": icon},
            }
        }
    except Exception as e:
        raise HTTPException(status_code=502, detail=f"Weather fetch failed: {e}")

# A serverless host (Vercel) may never run the lifespan startup above, so
# scripts/deploy_vercel.py sets this and the model loads with the module.
if os.environ.get("PALMSENSE_LOAD_MODEL_ON_IMPORT") == "1":
    load_ml_model()

if __name__ == "__main__":
    uvicorn.run("main:app", host="0.0.0.0", port=8000, reload=True)
