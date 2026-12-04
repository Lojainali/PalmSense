r"""Makes a clean copy of the project to send to a teammate.

It holds the files Git would keep under the project's .gitignore files, plus
.runtime/model-audit/2026-10-19 for the model evaluation tools. So it has no
keys or connection strings (.runtime), no real accounts or scans
(backend_ai/*_db.json), and no build outputs or environments. Every text
file is searched for key shapes and email addresses first; a match stops the
script and is named by file and line, never printed. From the project folder:

    .\.venv-ai\Scripts\python.exe -B scripts\make_share_zip.py
"""
import datetime
import hashlib
import re
import subprocess
import sys
import tempfile
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
EXTRA = [".runtime/model-audit/2026-10-19"]
MODELS = "backend_ai/models"
SECRET_SHAPES = {
    "a Groq key": r"gsk_[A-Za-z0-9]{20,}",
    "a Google key": r"AIza[0-9A-Za-z_\-]{30,}",
    "a Hugging Face token": r"\bhf_[A-Za-z0-9]{30,}",
    # Placeholders (<db_password>) and the tests' example hosts are not secrets.
    "a MongoDB password": r"mongodb(?:\+srv)?://[^\s:/@<>]+:[^\s@<>]+@(?![^/\s]*example)",
    "a private key": r"-----BEGIN [A-Z ]*PRIVATE KEY-----",
}
# Not the user:password@host inside a connection string, found above.
EMAIL = re.compile(r"(?<![\w.%+:/-])[A-Za-z0-9._%+-]+@([A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)*\.[A-Za-z]{2,})")
# The app's own placeholders (sign-in hints, the mock farmer) are nobody's.
PLACEHOLDER_EMAILS = {"farmer@gmail.com", "example@gmail.com", "user@gmail.com"}
# Reserved example domains, and image names such as Icon-App-20x20@2x.png.
NOT_A_MAILBOX = re.compile(r"(^|\.)example\.(com|org|net)$|\.(test|example|invalid|localhost)$"
                           r"|\.(png|jpe?g|gif|webp|svg)$", re.IGNORECASE)


def real_emails(line: str) -> bool:
    return any(match.group(0).lower() not in PLACEHOLDER_EMAILS and not NOT_A_MAILBOX.search(match.group(1))
               for match in EMAIL.finditer(line))


def kept_files(root: Path = ROOT) -> list[Path]:
    """The files Git would keep, read through a throwaway repository so the
    project itself stays untouched."""
    with tempfile.TemporaryDirectory() as git_dir:
        subprocess.run(["git", "init", "-q", git_dir], check=True)
        listed = subprocess.run(
            ["git", f"--git-dir={git_dir}/.git", f"--work-tree={root}", "ls-files", "--others",
             "--exclude-standard", "-z"], capture_output=True, check=True).stdout
    files = {root / name for name in listed.decode("utf-8").split("\0") if name}
    for extra in EXTRA:
        files |= {path for path in (root / extra).rglob("*") if path.is_file()}
    return sorted(files)


def secrets_in(text: str) -> list[tuple[int, str]]:
    """(line, what) for each secret shape found; the matched text is not returned."""
    found = []
    for number, line in enumerate(text.splitlines(), 1):
        found += [(number, what) for what, shape in SECRET_SHAPES.items() if re.search(shape, line)]
        if real_emails(line):
            found.append((number, "an email address"))
    return found


def main():
    files = kept_files()
    problems = []
    for path in files:
        try:
            text = path.read_text(encoding="utf-8")
        except (UnicodeDecodeError, OSError):
            continue  # images, the model and other binary files
        problems += [f"{path.relative_to(ROOT)}:{line}: {what}" for line, what in secrets_in(text)]
    if problems:
        raise SystemExit("Not written; check these lines first:\n" + "\n".join(problems))

    target = ROOT.parent / f"PalmSense-share-{datetime.date.today():%Y-%m-%d}.zip"
    with zipfile.ZipFile(target, "w", zipfile.ZIP_DEFLATED, compresslevel=6) as archive:
        for path in files:
            archive.write(path, "PalmSense/" + path.relative_to(ROOT).as_posix())
    models = sorted((ROOT / MODELS).iterdir())
    with zipfile.ZipFile(target) as archive:
        if archive.testzip() is not None:
            raise SystemExit(f"{target.name} failed its integrity test.")
        names = archive.namelist()
        for path in models:
            packed = archive.read(f"PalmSense/{MODELS}/{path.name}")
            if hashlib.sha256(packed).digest() != hashlib.sha256(path.read_bytes()).digest():
                raise SystemExit(f"{path.name} in the zip differs from backend_ai's.")
    print(f"{target} ({target.stat().st_size / 1e6:.1f} MB, {len(names)} files)")
    print(f"No keys, connection strings or email addresses found. The {len(models)} model files match.")


if __name__ == "__main__":
    sys.exit(main())
