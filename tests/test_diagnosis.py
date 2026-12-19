import subprocess
import unittest
from unittest.mock import patch

import diagnosis


class DiagnosisTests(unittest.TestCase):
    @patch("diagnosis.subprocess.run")
    def test_prompt_echo_and_truncated_banner(self, run):
        for echo in ["hello\nAnswer:", "hello ... (truncated)"]:
            run.return_value = subprocess.CompletedProcess(
                [],
                0,
                stdout=f"available commands:\n> {echo}\nObserved CPU 45%.\n[ Prompt: 23 ]",
            )
            result = diagnosis.run_model(
                "llama-cli", "model.gguf", "why?", "secret name"
            )
            self.assertEqual(result, "Observed CPU 45%.")
            argv = run.call_args[0][0]
            self.assertIn("--offline", argv)
            self.assertNotIn("secret name", " ".join(argv))

    @patch("diagnosis.subprocess.run")
    def test_nonzero_model_exit(self, run):
        run.return_value = subprocess.CompletedProcess([], 1)
        with self.assertRaises(ValueError):
            diagnosis.run_model("llama-cli", "missing.gguf", "why?", "test")
