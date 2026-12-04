r"""Puts the PalmSense server on Vercel (the free Hobby plan), or updates it.

Hugging Face now charges for Docker Spaces, so the server runs as one Vercel
Python function. Vercel refuses a function over 225 MB, packages included, so
PyTorch does not fit: the function runs the paper's models as ONNX files with
onnxruntime. They are made and checked by scripts/convert_paper_models.py,
and copied as they are.
Vercel refuses request bodies over 4.5 MB, so the app shrinks photos first.

Before the first run, sign in to Vercel once, in a window of its own:

    npx --yes vercel@65.9.0 login

Then, from the project folder:

    .\.venv-ai\Scripts\python.exe -B scripts\deploy_vercel.py

The secrets come from .runtime (mongo-uri.txt and groq-api-key.txt) and reach
Vercel through standard input, never a command line or this script's output.
"""
import importlib.metadata
import json
import re
import shutil
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from backend_ai import model_files  # noqa: E402
from scripts.deploy_huggingface import secrets_from_files  # noqa: E402

VERCEL = "vercel@65.9.0"
# The folder's name becomes the Vercel project's name.
BUILD = ROOT / ".runtime" / "vercel" / "palmsense"
SERVER_FILES = ["main.py", "photo_analysis.py", "assistant.py", "passwords.py", "model_files.py"]
MODELS = Path(model_files.MODELS_DIR)
# The server's packages without PyTorch, at the versions tested here.
CLOUD_PACKAGES = ["fastapi", "pydantic[email]", "python-multipart", "pillow", "numpy", "onnxruntime",
                  "httpx", "pymongo", "uvicorn"]
# Vercel refuses a function over 225 MB. On 2026-11-02 it refused 229 MB, of
# which 201 MB were models, so the packages take about 28 MB.
MAX_MODELS_MB = 190
SETTINGS = {
    "PALMSENSE_PHOTO_AI_PROVIDER": "groq",
    "PALMSENSE_DISCOVERY": "0",
    "PALMSENSE_LOAD_MODEL_ON_IMPORT": "1",
}
ENTRY = '''# Written by scripts/deploy_vercel.py. Vercel sends every path to this app,
# which answers it as it does on the PC.
from backend_ai.main import app  # noqa: F401
'''
# Vercel finds the FastAPI app in api/index.py and hands it every path as
# asked. The first deployment also rewrote every path to /api/index, so the
# app saw only that path and answered 404 to everything.
VERCEL_CONFIG = {
    # Next to the MongoDB Atlas cluster in us-east-1.
    "regions": ["iad1"],
}


def pinned(names: list[str]) -> list[str]:
    return [f"{name}=={importlib.metadata.version(name.split('[')[0])}" for name in names]


def build_folder(folder: Path = BUILD) -> list[tuple[str, float]]:
    """Writes what Vercel uploads, keeping the project link (.vercel) of earlier
    runs, and returns each model file with its size in MB."""
    if not (MODELS / model_files.MANIFEST).is_file():
        raise SystemExit(r"backend_ai\models has no models.json; run scripts\convert_paper_models.py first.")
    if folder.exists():
        for item in folder.iterdir():
            if item.name != ".vercel":
                shutil.rmtree(item) if item.is_dir() else item.unlink()
    (folder / "backend_ai").mkdir(parents=True, exist_ok=True)
    (folder / "api").mkdir(exist_ok=True)
    for name in SERVER_FILES:
        shutil.copy2(ROOT / "backend_ai" / name, folder / "backend_ai" / name)
    shutil.copytree(MODELS, folder / "backend_ai" / "models")
    (folder / "api" / "index.py").write_text(ENTRY, encoding="utf-8")
    (folder / "vercel.json").write_text(json.dumps(VERCEL_CONFIG, indent=2) + "\n", encoding="utf-8")
    (folder / "requirements.txt").write_text("\n".join(pinned(CLOUD_PACKAGES)) + "\n", encoding="utf-8")
    return [(path.name, path.stat().st_size / 1e6) for path in sorted((folder / "backend_ai" / "models").iterdir())]


def vercel(args: list[str], value: str | None = None, folder: Path = BUILD) -> str:
    """Runs the Vercel CLI; a secret goes in through standard input and is masked in any output."""
    result = subprocess.run([shutil.which("npx") or "npx", "--yes", VERCEL, *args], cwd=folder, input=value,
                            capture_output=True, text=True, encoding="utf-8", errors="replace")
    output = result.stdout + result.stderr
    if value:
        output = output.replace(value, "***")
    if result.returncode != 0:
        raise SystemExit(f"vercel {args[0]} failed:\n" + "\n".join(output.strip().splitlines()[-15:]))
    return output


def production_address(output: str) -> str:
    # The shortest address is the production alias; the longer ones name one
    # deployment and are behind Vercel's sign-in.
    addresses = sorted(set(re.findall(r"https://[a-z0-9.-]+\.vercel\.app", output)), key=len)
    if not addresses:
        raise SystemExit("The deployment finished, but Vercel's output named no address.")
    return addresses[0]


def wait_until_ready(address: str, attempts: int = 6) -> dict:
    import httpx
    for _ in range(attempts):
        try:
            response = httpx.get(f"{address}/health", timeout=60)
            body = response.json()
            if response.status_code == 200 and body.get("model_ready"):
                return body
            print(f"Health: HTTP {response.status_code}, model_ready {body.get('model_ready')}")
        except Exception as exc:
            print(f"Health: no answer yet ({type(exc).__name__})")
        time.sleep(10)
    raise SystemExit("The server did not report ready. Its logs are on vercel.com, under the project's Logs tab.")


def main():
    try:
        vercel(["whoami"], folder=ROOT)
    except SystemExit:
        raise SystemExit(f"Not signed in to Vercel. In a window of its own, run: npx --yes {VERCEL} login") from None
    secrets = secrets_from_files()
    models = build_folder()
    print("Models: " + ", ".join(f"{name} ({size:.0f} MB)" for name, size in models))
    total = sum(size for _, size in models)
    if total > MAX_MODELS_MB:
        raise SystemExit(f"The models take {total:.0f} MB; with the packages that is over Vercel's 225 MB, "
                         f"so they were not uploaded. Keep them under {MAX_MODELS_MB} MB.")
    vercel(["link", "--yes"])
    # Before the deployment, which reads them when it starts.
    for name, value in {**SETTINGS, **secrets}.items():
        vercel(["env", "add", name, "--environment", "production", "--force", "--yes",
                "--sensitive" if name in secrets else "--no-sensitive"], value=value)
    print("Uploading; Vercel then installs the packages, which takes a few minutes...")
    address = production_address(vercel(["deploy", "--prod", "--yes"]))
    health = wait_until_ready(address)
    print(f"Ready: {address} (models: {', '.join(health.get('ml_models_loaded', []))})")
    print(f"App address: {address}/api/v1")


if __name__ == "__main__":
    main()
