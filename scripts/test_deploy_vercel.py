import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import MagicMock, patch

from scripts import deploy_vercel as deploy


class DeployVercelTests(unittest.TestCase):
    def test_the_upload_holds_only_what_the_function_runs(self):
        with tempfile.TemporaryDirectory() as folder:
            models = Path(folder) / "models"
            models.mkdir()
            (models / "models.json").write_text("{}", encoding="utf-8")
            (models / "vit_b16.int8.onnx").write_bytes(b"onnx")
            build = Path(folder) / "palmsense"
            (build / ".vercel").mkdir(parents=True)
            (build / ".vercel" / "project.json").write_text("{}", encoding="utf-8")
            (build / "old.txt").write_text("from an earlier run", encoding="utf-8")
            with patch.object(deploy, "MODELS", models):
                copied = deploy.build_folder(build)
            files = {str(path.relative_to(build)).replace("\\", "/") for path in build.rglob("*") if path.is_file()}
            requirements = (build / "requirements.txt").read_text(encoding="utf-8").split()
            config = json.loads((build / "vercel.json").read_text(encoding="utf-8"))
        self.assertEqual([name for name, _ in copied], ["models.json", "vit_b16.int8.onnx"])
        self.assertTrue({".vercel/project.json", "api/index.py", "requirements.txt", "vercel.json",
                         "backend_ai/models/models.json", "backend_ai/models/vit_b16.int8.onnx"}
                        | {f"backend_ai/{name}" for name in deploy.SERVER_FILES} <= files)
        self.assertNotIn("old.txt", files)
        for unwanted in [".pth", "_db.json", "tests/", ".runtime"]:
            self.assertFalse([name for name in files if unwanted in name], unwanted)
        self.assertFalse([line for line in requirements if line.startswith(("torch", "torchvision"))])
        self.assertTrue(any(line.startswith("onnxruntime==") for line in requirements))
        self.assertTrue(all("==" in line for line in requirements))
        # A rewrite to /api/index made the app see that path for every request.
        self.assertNotIn("rewrites", config)
        self.assertEqual(config["regions"], ["iad1"])

    def test_secrets_reach_vercel_only_through_standard_input(self):
        calls = []

        def run(command, **kwargs):
            calls.append((command, kwargs.get("input")))
            return MagicMock(returncode=0, stderr="",
                             stdout="Production: https://palmsense-abc123-team.vercel.app\n"
                                    "Aliased: https://palmsense.vercel.app\n")

        secrets = {"PALMSENSE_MONGO_URI": "mongodb+srv://user:secret-password@cluster0.example.mongodb.net/",
                   "PALMSENSE_GROQ_API_KEY": "gsk_secret_key"}
        with patch.object(deploy.subprocess, "run", side_effect=run), \
                patch.object(deploy, "secrets_from_files", return_value=secrets), \
                patch.object(deploy, "build_folder", return_value=[("vit_b16.int8.onnx", 87.7)]), \
                patch.object(deploy, "wait_until_ready", return_value={"ml_models_loaded": ["EfficientNet-B3"]}) as ready, \
                patch("builtins.print") as printed:
            deploy.main()
        ready.assert_called_once_with("https://palmsense.vercel.app")
        steps = [command[3:] for command, _ in calls]
        self.assertEqual([step[0] for step in steps[:2]] + [steps[-1][0]], ["whoami", "link", "deploy"])
        added = {step[2]: (step, value) for step, (_, value) in zip(steps, calls) if step[0] == "env"}
        self.assertEqual(set(added), set(secrets) | set(deploy.SETTINGS))
        self.assertEqual(added["PALMSENSE_MONGO_URI"][1], secrets["PALMSENSE_MONGO_URI"])
        self.assertIn("--sensitive", added["PALMSENSE_GROQ_API_KEY"][0])
        self.assertIn("--no-sensitive", added["PALMSENSE_LOAD_MODEL_ON_IMPORT"][0])
        shown = " ".join(" ".join(command) for command, _ in calls)
        shown += " ".join(str(call.args) for call in printed.call_args_list)
        for value in secrets.values():
            self.assertNotIn(value, shown)

    def test_models_too_big_for_vercel_are_not_uploaded(self):
        calls = []

        def run(command, **kwargs):
            calls.append(command[3])
            return MagicMock(returncode=0, stdout="", stderr="")

        with patch.object(deploy.subprocess, "run", side_effect=run), \
                patch.object(deploy, "secrets_from_files", return_value={}), \
                patch.object(deploy, "build_folder", return_value=[("resnet50_features.onnx", 94.0),
                                                                   ("vit_b16.int8.onnx", 87.7),
                                                                   ("svm.onnx", 12.9)]), \
                patch("builtins.print"), self.assertRaises(SystemExit) as stopped:
            deploy.main()
        self.assertIn("195 MB", stopped.exception.code)
        self.assertEqual(calls, ["whoami"])

    def test_a_failure_does_not_show_the_secret(self):
        def run(command, **kwargs):
            return MagicMock(returncode=1, stdout="", stderr=f"Error: could not save {kwargs['input']}")

        with patch.object(deploy.subprocess, "run", side_effect=run), self.assertRaises(SystemExit) as stopped:
            deploy.vercel(["env", "add", "PALMSENSE_GROQ_API_KEY"], value="gsk_secret_key")
        self.assertNotIn("gsk_secret_key", stopped.exception.code)
        self.assertIn("***", stopped.exception.code)

    def test_the_production_alias_is_chosen(self):
        output = ("Inspect: https://vercel.com/palmsense/palmsense/abc\n"
                  "Production: https://palmsense-abc123-palmsense.vercel.app\nAliased: https://palmsense.vercel.app\n")
        self.assertEqual(deploy.production_address(output), "https://palmsense.vercel.app")
        with self.assertRaises(SystemExit):
            deploy.production_address("no address here")


if __name__ == "__main__":
    unittest.main()
