import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))

import spec  # noqa: E402
import sync_core  # noqa: E402


def write(path, text):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(text.encode("utf-8"))


def read(path):
    return path.read_bytes().decode("utf-8")


class Base(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.tmp = Path(tmp.name)
        self.pc = self.tmp / "pc" / "nvim"
        self.repo = self.tmp / "repo"
        self.pc.mkdir(parents=True)
        self.repo.mkdir()

    def run_script(self, script, *args, stdin=""):
        return subprocess.run(
            [sys.executable, str(ROOT / script), "--repo", str(self.repo), "--host", "pc-a",
             "--config-dir", str(self.pc), *map(str, args)],
            input=stdin.encode("utf-8"), stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
        )

    def ok(self, result):
        out = result.stdout.decode("utf-8", "replace").replace("\r\n", "\n")
        self.assertEqual(result.returncode, 0, out)
        return out


class Export(Base):
    def test_takes_init_lock_lua_dir_and_local(self):
        write(self.pc / "init.lua", "require('x')\r\n")
        write(self.pc / "lazy-lock.json", "{}\n")
        write(self.pc / "lua/plugins/telescope.lua", "return {}\n")
        write(self.pc / "local.lua", "vim.opt.wrap = true\n")
        write(self.pc / "backups/apply-1/init.lua", "velho\n")
        write(self.pc / "outro.txt", "nao vai\n")

        self.ok(self.run_script("export.py"))

        self.assertEqual(read(self.repo / "config/init.lua"), "require('x')\n")
        self.assertTrue((self.repo / "config/lazy-lock.json").is_file())
        self.assertTrue((self.repo / "config/lua/plugins/telescope.lua").is_file())
        self.assertEqual(read(self.repo / "hosts/pc-a/local.lua"), "vim.opt.wrap = true\n")
        self.assertFalse((self.repo / "config/backups").exists())
        self.assertFalse((self.repo / "config/outro.txt").exists())

    def test_refuses_without_init_lua(self):
        write(self.pc / "lazy-lock.json", "{}\n")
        self.assertNotEqual(self.run_script("export.py").returncode, 0)


class Apply(Base):
    def setUp(self):
        super().setUp()
        write(self.repo / "config/init.lua", "global\n")
        write(self.repo / "config/lazy-lock.json", "{}\n")
        write(self.repo / "hosts/pc-a/local.lua", "local a\n")

    def test_installs_and_prints_restore_command(self):
        out = self.ok(self.run_script("apply.py"))
        self.assertEqual(read(self.pc / "init.lua"), "global\n")
        self.assertEqual(read(self.pc / "local.lua"), "local a\n")
        self.assertIn("3 novo(s)", out)
        self.assertIn('nvim --headless "+Lazy! restore" +qa', out)

    def test_dry_run_writes_nothing_and_skips_restore_hint(self):
        out = self.ok(self.run_script("apply.py", "--dry-run"))
        self.assertEqual(list(self.pc.iterdir()), [])
        self.assertNotIn("Lazy! restore", out)

    def test_lock_overwrite_asks(self):
        write(self.pc / "init.lua", "global\n")
        write(self.pc / "lazy-lock.json", '{"x": 1}\n')
        self.ok(self.run_script("apply.py", stdin="n\n"))
        self.assertEqual(read(self.pc / "lazy-lock.json"), '{"x": 1}\n')


class DefaultConfigDir(unittest.TestCase):
    home = Path("/h")

    def test_windows_uses_localappdata(self):
        self.assertEqual(spec.default_config_dir({"LOCALAPPDATA": "C:/L"}, "windows", self.home), Path("C:/L/nvim"))

    def test_unix_uses_dot_config(self):
        self.assertEqual(spec.default_config_dir({}, "macos", self.home), Path("/h/.config/nvim"))

    def test_xdg_wins_everywhere(self):
        env = {"XDG_CONFIG_HOME": "/x", "LOCALAPPDATA": "C:/L"}
        self.assertEqual(spec.default_config_dir(env, "windows", self.home), Path("/x/nvim"))

    def test_appname(self):
        self.assertEqual(spec.default_config_dir({"NVIM_APPNAME": "lab"}, "linux", self.home), Path("/h/.config/lab"))


class MissingTools(unittest.TestCase):
    def test_any_command_satisfies_and_hint_follows_os(self):
        tools = [t for t in spec.TOOLS if t.label in ("compilador C", "ripgrep (rg)")]
        notes = sync_core.missing_tools(tools, "macos", which=lambda c: c == "zig")
        self.assertEqual(len(notes), 1)
        self.assertIn("ripgrep", notes[0])
        self.assertIn("brew install ripgrep", notes[0])

    def test_windows_needs_real_exe_for_tree_sitter(self):
        # o npm deixa um tree-sitter.cmd, que o Neovim nao consegue executar
        tools = [t for t in spec.TOOLS if t.label == "tree-sitter CLI"]
        only_cmd = lambda c: c == "tree-sitter"  # noqa: E731
        self.assertEqual(sync_core.missing_tools(tools, "macos", which=only_cmd), [])
        notes = sync_core.missing_tools(tools, "windows", which=only_cmd)
        self.assertEqual(len(notes), 1)
        self.assertIn("scoop install tree-sitter", notes[0])


if __name__ == "__main__":
    unittest.main()
