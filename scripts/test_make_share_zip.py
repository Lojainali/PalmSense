import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from scripts import make_share_zip as share


class MakeShareZipTests(unittest.TestCase):
    def test_secret_shapes_are_found_but_not_repeated(self):
        lines = [
            "groq = 'gsk_" + "a1B2" * 8 + "'",
            "google = 'AIza" + "x" * 35 + "'",
            "token = 'hf_" + "Q" * 34 + "'",
            "uri = 'mongodb+srv://farmer:" + "s3cret" + "@cluster0.ab12cd.mongodb.net/'",
            "-----BEGIN RSA " + "PRIVATE KEY-----",
            "contact: " + "someone" + "@gmail.com",
        ]
        found = share.secrets_in("\n".join(lines))
        self.assertEqual([line for line, _ in found], [1, 2, 3, 4, 5, 6])
        self.assertNotIn("s3cret", " ".join(what for _, what in found))

    def test_examples_and_placeholders_pass(self):
        text = "\n".join([
            "farmer@example.com, Farmer@Example.COM, check@example.test and a@b.test",
            "hint: 'example@gmail.com', mock 'Farmer@gmail.com'",
            '"filename" : "Icon-App-20x20@2x.png"',
            "mongodb+srv://<db_username>:<db_password>@cluster0.qsl4d1u.mongodb.net/",
            "mongodb+srv://user:secret@cluster0.example.mongodb.net/",
            "'gsk_fake_key' and 'hf_' + 'w' * 34",
        ])
        self.assertEqual(share.secrets_in(text), [])

    def test_ignored_files_and_keys_stay_out(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            (root / ".gitignore").write_text(".runtime/\nbackend_ai/users_db.json\n/build/\n", encoding="utf-8")
            for name in ["lib/main.dart", "backend_ai/main.py", "backend_ai/users_db.json", ".runtime/groq-api-key.txt",
                         "build/app.apk", ".runtime/model-audit/2026-10-19/report.json"]:
                (root / name).parent.mkdir(parents=True, exist_ok=True)
                (root / name).write_text("x", encoding="utf-8")
            with patch.object(share, "EXTRA", [".runtime/model-audit/2026-10-19"]):
                kept = {path.relative_to(root).as_posix() for path in share.kept_files(root)}
        self.assertEqual(kept, {".gitignore", "lib/main.dart", "backend_ai/main.py",
                                ".runtime/model-audit/2026-10-19/report.json"})


if __name__ == "__main__":
    unittest.main()
