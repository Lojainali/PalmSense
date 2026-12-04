from pathlib import Path
import sys
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import MagicMock, patch

from pymongo.errors import OperationFailure

from scripts import check_cloud_database as database_check
from scripts import deploy_huggingface as deploy
from scripts import hf_login


class DeployHuggingFaceTests(unittest.TestCase):
    def test_only_the_files_the_server_runs_are_uploaded(self):
        for name in deploy.SERVER_FILES:
            self.assertTrue((deploy.ROOT / name).is_file(), name)
        for private in ["users_db.json", "scans_db.json", "sessions_db.json", "tests/", ".runtime", "models.ipynb"]:
            self.assertFalse([name for name in deploy.SERVER_FILES if private in name], private)

    def test_packages_are_pinned_to_the_installed_versions(self):
        with tempfile.TemporaryDirectory() as folder:
            requirements = Path(folder) / "requirements.txt"
            requirements.write_text("# a comment\nuvicorn[standard]>=0.22.0\nhttpx>=0.28.1,<1.0  # note\n\n",
                                    encoding="utf-8")
            packages = deploy.pinned_packages(requirements)
        self.assertEqual([package.split("==")[0] for package in packages],
                         ["uvicorn[standard]", "httpx", "huggingface_hub"])
        self.assertTrue(all(package.split("==")[1] for package in packages))

    def test_the_dockerfile_downloads_the_uploaded_revision(self):
        text = deploy.render_dockerfile("farmer/palmsense-server", "abc123", ['torch==2.14.1+cpu', 'fastapi==1.0'])
        self.assertIn("snapshot_download('farmer/palmsense-server', revision='abc123'", text)
        self.assertIn('"torch==2.14.1+cpu" "fastapi==1.0"', text)
        self.assertIn("--mount=type=secret,id=HF_TOKEN", text)
        self.assertIn('"--port", "7860"', text)
        self.assertNotIn("{{", text)
        # The real requirements file pins every package it names.
        packages = deploy.pinned_packages(deploy.ROOT / "backend_ai" / "requirements.txt")
        self.assertTrue(any(package.startswith("pymongo==") for package in packages))

    def test_the_space_secrets_come_from_the_runtime_files(self):
        uri = "mongodb+srv://farmer_db_user:s3cretPassw0rd16@cluster0.example.mongodb.net/"
        with tempfile.TemporaryDirectory() as folder, patch.object(deploy, "RUNTIME", Path(folder)):
            with self.assertRaises(SystemExit) as stopped:
                deploy.secrets_from_files()
            self.assertIn("mongo-uri.txt", stopped.exception.code)
            self.assertIn("groq-api-key.txt", stopped.exception.code)
            (Path(folder) / "mongo-uri.txt").write_text(uri + "\r\n", encoding="utf-8-sig")
            (Path(folder) / "groq-api-key.txt").write_text("gsk_fake_key\n", encoding="utf-8")
            self.assertEqual(deploy.secrets_from_files(),
                             {"PALMSENSE_MONGO_URI": uri, "PALMSENSE_GROQ_API_KEY": "gsk_fake_key"})
            (Path(folder) / "mongo-uri.txt").write_text(uri.replace("s3cretPassw0rd16", "<db_password>"),
                                                        encoding="utf-8")
            with self.assertRaises(SystemExit) as stopped:
                deploy.secrets_from_files()
            self.assertNotIn("farmer_db_user", stopped.exception.code)

    def test_the_space_gets_a_read_token_of_the_owner(self):
        old, write_token, stranger, read_token = ("hf_" + letter * 34 for letter in "owsr")
        accounts = {write_token: ("farmer", "write"), stranger: ("someone", "read"), read_token: ("farmer", "read")}
        api = MagicMock()
        api.whoami.side_effect = lambda token: {"name": accounts[token][0],
                                                "auth": {"accessToken": {"role": accounts[token][1]}}}
        with patch.object(hf_login, "clipboard_text", side_effect=[old, write_token, stranger, read_token]), \
                patch.object(hf_login, "clear_clipboard") as cleared, patch.object(hf_login.time, "sleep"), \
                patch("builtins.print") as printed:
            self.assertEqual(deploy.read_token_from_clipboard(api, "farmer"), read_token)
        cleared.assert_called_once_with()
        output = " ".join(str(call.args) for call in printed.call_args_list)
        self.assertIn("not of the Read type", output)
        self.assertIn("belongs to someone", output)
        for token in (write_token, stranger, read_token):
            self.assertNotIn(token, output)

    def run_main(self, api):
        api.whoami.return_value = {"name": "farmer"}
        api.repo_info.return_value = SimpleNamespace(private=True, sha="abc123def456")
        secrets = {"PALMSENSE_MONGO_URI": "mongo", "PALMSENSE_GROQ_API_KEY": "groq"}
        with patch("huggingface_hub.HfApi", return_value=api), \
                patch.object(deploy, "secrets_from_files", return_value=secrets), \
                patch.object(deploy, "read_token_from_clipboard", return_value="hf_read") as asked, \
                patch.object(deploy, "pinned_packages", return_value=["fastapi==1.0"]), \
                patch.object(sys, "argv", ["deploy_huggingface.py"]), patch("builtins.print"):
            deploy.main()
        return asked

    def test_the_first_upload_sets_the_settings_before_the_build(self):
        api = MagicMock()
        api.repo_exists.return_value = False
        asked = self.run_main(api)
        asked.assert_called_once_with(api, "farmer")
        self.assertEqual({call.args[1:] for call in api.add_space_secret.call_args_list},
                         {("PALMSENSE_MONGO_URI", "mongo"), ("PALMSENSE_GROQ_API_KEY", "groq"),
                          ("HF_TOKEN", "hf_read")})
        names = [name for name, _, _ in api.mock_calls]
        build = len(names) - 1 - names[::-1].index("create_commit")  # the Space's Dockerfile
        last_secret = len(names) - 1 - names[::-1].index("add_space_secret")
        self.assertLess(last_secret, names.index("add_space_variable"))
        self.assertLess(names.index("add_space_variable"), build)

    def test_a_later_upload_keeps_the_settings(self):
        api = MagicMock()
        api.repo_exists.return_value = True
        api.get_space_variables.return_value = {"PALMSENSE_PHOTO_AI_PROVIDER": object()}
        self.run_main(api).assert_not_called()
        api.add_space_secret.assert_not_called()
        self.assertEqual([name for name, _, _ in api.mock_calls].count("create_commit"), 2)
        # Unfinished settings are set again.
        api.get_space_variables.return_value = {}
        self.assertTrue(deploy.needs_settings(api, "farmer/palmsense"))

    def test_space_address(self):
        self.assertEqual(deploy.space_host("Mohamed_Ali/palmsense"), "https://mohamed-ali-palmsense.hf.space")

    def test_database_check_hints(self):
        self.assertIn("password", database_check.hint(
            "MongoDB is configured but could not be reached (OperationFailure)."))
        self.assertIn("0.0.0.0/0", database_check.hint(
            "MongoDB is configured but could not be reached (ServerSelectionTimeoutError)."))
        self.assertEqual(database_check.hint("something else"), "")

    def test_the_connection_string_is_found_in_what_was_copied(self):
        uri = "mongodb+srv://user:secret@cluster0.example.mongodb.net/?retryWrites=true&w=majority"
        for copied in [uri, f"  {uri}\r\n", f'uri = "{uri}"\nclient = MongoClient(uri)']:
            self.assertEqual(database_check.connection_string_in(copied), uri)
            self.assertEqual(database_check.problem_with(copied), "")
        self.assertIn("Nothing", database_check.problem_with(" \r\n"))
        problem = database_check.problem_with("secret")
        self.assertIn("not the connection string", problem)
        self.assertNotIn("secret", problem)
        self.assertIn("<db_password>", database_check.problem_with(uri.replace("secret", "<db_password>")))
        self.assertIn("<db_username>", database_check.problem_with(uri.replace("user", "<db_username>")))
        self.assertIn("word PASSWORD", database_check.problem_with(uri.replace("secret", "PASSWORD")))

    def test_a_refused_sign_in_names_the_user_but_not_the_password(self):
        uri = "mongodb+srv://farmer_db_user:s3cretPassw0rd16@cluster0.example.mongodb.net/"
        with patch("pymongo.MongoClient", side_effect=OperationFailure("bad auth")):
            problem = database_check.connection_problem(uri)
        self.assertIn("name or password is wrong", problem)
        self.assertIn("user name farmer_db_user and a password of 16 characters", problem)
        self.assertNotIn("s3cret", problem)

    def test_the_login_signs_in_with_a_newly_copied_write_token(self):
        old, read_token, write_token = ("hf_" + letter * 34 for letter in "orw")
        self.assertEqual(hf_login.token_in(f'  HF_TOKEN="{write_token}"\r\n'), write_token)
        roles = {read_token: "read", write_token: "write"}

        def account(token):
            return {"name": "farmer", "auth": {"accessToken": {"role": roles[token]}}}

        # Already on the clipboard, unchanged, not a token, read-only, then Write.
        clipboard = [old, old, "notes", read_token, write_token]
        with patch.object(hf_login, "clipboard_text", side_effect=clipboard), \
                patch.object(hf_login, "clear_clipboard") as cleared, \
                patch.object(hf_login.time, "sleep"), \
                patch.object(hf_login.signal, "signal"), \
                patch.object(hf_login.getpass, "getpass", return_value="") as closing, \
                patch("huggingface_hub.whoami", side_effect=account) as checked, \
                patch("huggingface_hub.login") as login, \
                patch("builtins.print") as printed:
            hf_login.main()
        self.assertEqual([call.kwargs["token"] for call in checked.call_args_list], [read_token, write_token])
        login.assert_called_once_with(token=write_token, add_to_git_credential=False, skip_if_logged_in=False)
        cleared.assert_called_once_with()
        closing.assert_called_once()
        output = " ".join(str(call.args) for call in printed.call_args_list)
        self.assertIn("Write type", output)
        self.assertIn("Signed in to Hugging Face as farmer.", output)
        self.assertNotIn(write_token, output)


if __name__ == "__main__":
    unittest.main()
