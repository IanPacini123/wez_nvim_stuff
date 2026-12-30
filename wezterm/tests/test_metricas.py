import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

TESTS = Path(__file__).resolve().parent
SCRIPTS = TESTS.parent / "config" / "scripts"


@unittest.skipUnless(shutil.which("wezterm"), "precisa do wezterm no PATH")
class Metricas(unittest.TestCase):
    def test_modulo_do_rodape(self):
        with tempfile.TemporaryDirectory() as tmp:
            saida = Path(tmp) / "resultado"
            env = dict(os.environ, METRICAS_SCRIPTS=SCRIPTS.as_posix(), METRICAS_SAIDA=str(saida))
            subprocess.run(
                ["wezterm", "--config-file", str(TESTS / "metricas_test.lua"), "show-keys"],
                env=env, capture_output=True, timeout=60,
            )
            self.assertEqual(saida.read_text(encoding="utf-8", errors="replace"), "ok")


if __name__ == "__main__":
    unittest.main()
