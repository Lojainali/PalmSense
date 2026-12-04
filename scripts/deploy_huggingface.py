r"""Puts the PalmSense server on Hugging Face, or updates it.

The server code and the model go to a private model repository. The public
Space holds only a README and a Dockerfile that downloads them at the uploaded
revision, so uploading makes the Space build again with exactly this code.

Before the first run, sign this PC in with a Write token:

    .\.venv-ai\Scripts\python.exe -B scripts\hf_login.py

Then, from the project folder:

    .\.venv-ai\Scripts\python.exe -B scripts\deploy_huggingface.py

The first run, or a run with --settings, also sets the Space's settings,
which the server reads as environment variables. The secrets come from
.runtime (mongo-uri.txt and groq-api-key.txt), except HF_TOKEN: a Read token
that the owner copies on the Hugging Face tokens page while this script
watches the clipboard. No secret is printed.
"""
import argparse
import getpass
import importlib.metadata
import re
import signal
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from scripts import check_cloud_database, hf_login  # noqa: E402

TEMPLATE = ROOT / "deploy" / "huggingface" / "Dockerfile.template"
SPACE_README = ROOT / "deploy" / "huggingface" / "README.md"
RUNTIME = ROOT / ".runtime"
# Only what the server runs: no tests, notebook, keys or JSON databases.
SERVER_FILES = [
    "backend_ai/main.py", "backend_ai/photo_analysis.py", "backend_ai/assistant.py",
    "backend_ai/passwords.py", "backend_ai/model_files.py", "backend_ai/requirements.txt",
] + sorted(f"backend_ai/models/{path.name}" for path in (ROOT / "backend_ai" / "models").glob("*"))
# Set after the secrets, so its presence shows that the settings were finished.
SPACE_VARIABLES = {"PALMSENSE_PHOTO_AI_PROVIDER": "groq"}


def pinned_packages(requirements: Path) -> list[str]:
    """The server's requirements at the versions installed here, plus the
    download tool the Dockerfile uses."""
    names = []
    for line in requirements.read_text(encoding="utf-8").splitlines():
        match = re.match(r"([A-Za-z0-9_.-]+)(\[[^\]]*\])?", line.split("#", 1)[0].strip())
        if match:
            names.append((match.group(1), match.group(2) or ""))
    names.append(("huggingface_hub", ""))
    return [f"{name}{extras}=={importlib.metadata.version(name)}" for name, extras in names]


def render_dockerfile(code_repo: str, code_revision: str, packages: list[str]) -> str:
    text = TEMPLATE.read_text(encoding="utf-8")
    for key, value in {"code_repo": code_repo, "code_revision": code_revision,
                       "packages": " ".join(f'"{package}"' for package in packages)}.items():
        text = text.replace("{{" + key + "}}", value)
    if "{{" in text:
        raise ValueError("The Dockerfile template has a placeholder this script does not fill")
    return text


def space_host(space: str) -> str:
    # Hugging Face serves owner/name at owner-name.hf.space, lower case.
    return "https://" + re.sub(r"[^a-z0-9-]", "-", space.replace("/", "-").lower()) + ".hf.space"


def saved_secret(path: Path) -> str:
    """A secret saved under .runtime; empty when missing or malformed."""
    try:
        value = path.read_text(encoding="utf-8-sig").strip()
    except (OSError, UnicodeError):
        return ""
    return value if re.fullmatch(r"[\x21-\x7e]{1,2048}", value) else ""


def secrets_from_files() -> dict:
    mongo_uri = saved_secret(RUNTIME / "mongo-uri.txt")
    groq_key = saved_secret(RUNTIME / "groq-api-key.txt")
    problems = []
    if not mongo_uri or check_cloud_database.problem_with(mongo_uri):
        problems.append(r".runtime\mongo-uri.txt has no complete connection string")
    if not groq_key:
        problems.append(r".runtime\groq-api-key.txt has no key")
    if problems:
        raise SystemExit("; ".join(problems) + ".")
    return {"PALMSENSE_MONGO_URI": mongo_uri, "PALMSENSE_GROQ_API_KEY": groq_key}


def read_token_from_clipboard(api, owner: str) -> str:
    """Waits for a Read token of the owner's account to be copied."""
    print("Make a token of the Read type named palmsense-space on https://huggingface.co/settings/tokens\n"
          "and click Copy. This window takes it by itself. Do not paste it anywhere.\n")
    for token in hf_login.copied_tokens():
        try:
            account = api.whoami(token=token)
        except Exception as exc:
            print(f"Hugging Face did not accept the copied token ({type(exc).__name__}). Copy it again.")
            continue
        role = ((account.get("auth") or {}).get("accessToken") or {}).get("role")
        if account.get("name") != owner:
            print(f"That token belongs to {account.get('name')}, not {owner}.")
        elif role != "read":
            print("That token is not of the Read type; the Space only needs to read.")
        else:
            hf_login.clear_clipboard()
            return token
    raise SystemExit("No Read token was copied in time. Run this again.")


def needs_settings(api, space: str) -> bool:
    if not api.repo_exists(space, repo_type="space"):
        return True
    return not set(SPACE_VARIABLES) <= set(api.get_space_variables(space))


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--space", default="palmsense", help="the Space's name under your account")
    parser.add_argument("--code-repo", default="palmsense-server",
                        help="the private repository's name under your account")
    parser.add_argument("--settings", action="store_true",
                        help="set the Space's secrets and variables again (the first run always does)")
    parser.add_argument("--pause", action="store_true", help="wait for Enter at the end, for a window of its own")
    args = parser.parse_args()

    from huggingface_hub import CommitOperationAdd, HfApi
    api = HfApi()
    try:
        owner = api.whoami()["name"]
    except Exception:
        raise SystemExit(r"Not signed in to Hugging Face. Run: .\.venv-ai\Scripts\python.exe -B scripts\hf_login.py") from None
    code_repo, space = f"{owner}/{args.code_repo}", f"{owner}/{args.space}"
    missing = [name for name in SERVER_FILES if not (ROOT / name).is_file()]
    if missing:
        raise SystemExit("Missing server files: " + ", ".join(missing))
    settings = {}
    if args.settings or needs_settings(api, space):
        settings = secrets_from_files()
        settings["HF_TOKEN"] = read_token_from_clipboard(api, owner)

    print("Uploading the server code and the model...")
    api.create_repo(code_repo, private=True, exist_ok=True)
    if not api.repo_info(code_repo).private:
        raise SystemExit(f"{code_repo} is public. Make it private on Hugging Face, then run this again.")
    api.create_commit(code_repo, commit_message="Update the PalmSense server", operations=[
        CommitOperationAdd(path_in_repo=name, path_or_fileobj=str(ROOT / name)) for name in SERVER_FILES])
    revision = api.repo_info(code_repo).sha

    api.create_repo(space, repo_type="space", space_sdk="docker", private=False, exist_ok=True)
    # Before the Dockerfile: uploading it starts the build, which needs HF_TOKEN.
    for key, value in settings.items():
        api.add_space_secret(space, key, value)
    if settings:
        for key, value in SPACE_VARIABLES.items():
            api.add_space_variable(space, key, value)
    dockerfile = render_dockerfile(code_repo, revision, pinned_packages(ROOT / "backend_ai" / "requirements.txt"))
    api.create_commit(space, repo_type="space", commit_message="Update the PalmSense server", operations=[
        CommitOperationAdd(path_in_repo="Dockerfile", path_or_fileobj=dockerfile.encode("utf-8")),
        CommitOperationAdd(path_in_repo="README.md", path_or_fileobj=str(SPACE_README))])

    print(f"Code:  https://huggingface.co/{code_repo} (private), revision {revision[:8]}")
    print(f"Space: https://huggingface.co/spaces/{space} (its Logs tab shows the build)")
    print(f"App address: {space_host(space)}/api/v1")
    print("The Space's secrets and variables were set." if settings
          else "The Space's secrets and variables were kept; --settings sets them again.")


if __name__ == "__main__":
    pause = "--pause" in sys.argv
    if pause:  # in a window of its own, Ctrl+C pressed to copy would close it
        signal.signal(signal.SIGINT, signal.SIG_IGN)
    result = 0
    try:
        main()
    except SystemExit as exc:
        result = exc.code
    except Exception as exc:
        result = f"The upload stopped ({type(exc).__name__}: {exc})"
    # Printed before the pause; Python would print it only after the window closes.
    if isinstance(result, str):
        print(result)
    if pause:
        # Hidden, so a token pasted here by habit is not shown.
        getpass.getpass("Press Enter to close this window.")
    raise SystemExit(0 if result in (None, 0) else 1)
