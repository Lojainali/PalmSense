r"""Signs this PC in to Hugging Face for scripts\deploy_huggingface.py.

Nothing is typed or pasted. The window watches the clipboard and signs in as
soon as a token is copied with the Copy button on the Hugging Face page; text
that was already on the clipboard when it opened is never used. The token is
never shown or printed, and it is cleared from the clipboard afterwards.
huggingface_hub saves it where later uploads find it. From the project folder:

    .\.venv-ai\Scripts\python.exe -B scripts\hf_login.py
"""
import getpass
import os
import re
import signal
import subprocess
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from scripts.check_cloud_database import clipboard_text  # noqa: E402

WATCH_MINUTES = 15
CHECK_EVERY_SECONDS = 2


def token_in(text: str) -> str:
    match = re.search(r"\bhf_[A-Za-z0-9]{20,}", text)
    return match.group(0) if match else ""


def token_problem(account: dict) -> str:
    # The upload needs Write; a fine-grained token is left to the upload.
    if ((account.get("auth") or {}).get("accessToken") or {}).get("role") == "read":
        return "This token can only read. Make one of the Write type."
    return ""


def copied_tokens():
    """Yields each token copied after the window opened."""
    seen = clipboard_text()
    while seen is None:  # the clipboard cannot be read here, so it is typed hidden
        token = token_in(getpass.getpass("Hugging Face token (hidden): "))
        if token:
            yield token
        else:
            print("That is not a Hugging Face token, which starts with hf_.")
    deadline = time.monotonic() + WATCH_MINUTES * 60
    while time.monotonic() < deadline:
        time.sleep(CHECK_EVERY_SECONDS)
        text = clipboard_text()
        if text is not None and text != seen:
            seen = text
            if token_in(text):
                yield token_in(text)


def clear_clipboard():
    if os.name == "nt":
        subprocess.run(["cmd", "/c", "echo off | clip"], check=False)


def main():
    from huggingface_hub import login, whoami

    # Ctrl+C would end the script; a token pasted after that went to a
    # PowerShell prompt, which printed it back in its error message.
    signal.signal(signal.SIGINT, signal.SIG_IGN)
    print("Click Copy next to the token on the Hugging Face page.\n"
          "This window signs in by itself. Do not paste the token anywhere.\n")
    for token in copied_tokens():
        try:
            account = whoami(token=token)
        except Exception as exc:
            print(f"Hugging Face did not accept the copied token ({type(exc).__name__}). "
                  "Check that this PC is online, then copy it again.")
            continue
        problem = token_problem(account)
        if problem:
            print(problem)
            continue
        login(token=token, add_to_git_credential=False, skip_if_logged_in=False)
        clear_clipboard()
        print(f"Signed in to Hugging Face as {account.get('name', '?')}. "
              "The token was cleared from the clipboard.")
        break
    else:
        print(f"No token was copied in {WATCH_MINUTES} minutes.")
    # Hidden, so a token pasted here by habit is not shown.
    getpass.getpass("Press Enter to close this window.")


if __name__ == "__main__":
    try:
        main()
    except Exception as exc:
        print(f"The sign-in stopped ({type(exc).__name__}).")
        getpass.getpass("Press Enter to close this window.")
