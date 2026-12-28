import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))

import apply  # noqa: E402

GIF = b"GIF89a\x00\x01\x02\xff"


def write(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(data.encode("utf-8") if isinstance(data, str) else data)


def read(path):
    return path.read_bytes().decode("utf-8")


class Base(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.tmp = Path(tmp.name)
        self.home = self.tmp / "home"
        self.pc = self.home / ".config" / "wezterm"
        self.repo = self.tmp / "repo"
        self.pc.mkdir(parents=True)
        self.repo.mkdir()
        self.env = {k: v for k, v in os.environ.items() if k not in ("WEZTERM_CONFIG_FILE", "XDG_CONFIG_HOME")}
        self.env.update(HOME=str(self.home), USERPROFILE=str(self.home))

    def run_script(self, script, *args, stdin="", env=None):
        return subprocess.run(
            [sys.executable, str(ROOT / script), "--repo", str(self.repo), "--host", "pc-a", *map(str, args)],
            input=stdin.encode("utf-8"), stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
            env=env or self.env,
        )

    def export(self, *args, **kw):
        return self.run_script("export.py", "--config-dir", self.pc, *args, **kw)

    def apply(self, *args, **kw):
        return self.run_script("apply.py", "--config-dir", self.pc, *args, **kw)

    def ok(self, result):
        out = result.stdout.decode("utf-8", "replace").replace("\r\n", "\n")
        self.assertEqual(result.returncode, 0, out)
        return out


class Export(Base):
    def test_global_goes_to_config_and_local_to_host_folder(self):
        write(self.pc / "wezterm.lua", "return {}\r\n")
        write(self.pc / "local.lua", "return function(c) end\n")
        write(self.pc / "assets/bg.gif", GIF)
        write(self.pc / "scripts/rescue.ps1", "x\n")
        write(self.pc / "outro.lua", "nao vai\n")
        write(self.pc / "backups/apply-1/wezterm.lua", "velho\n")

        self.ok(self.export())

        self.assertEqual(read(self.repo / "config/wezterm.lua"), "return {}\n")
        self.assertEqual(read(self.repo / "hosts/pc-a/local.lua"), "return function(c) end\n")
        self.assertEqual((self.repo / "config/assets/bg.gif").read_bytes(), GIF)
        self.assertTrue((self.repo / "config/scripts/rescue.ps1").is_file())
        self.assertFalse((self.repo / "config/outro.lua").exists())
        self.assertFalse((self.repo / "config/backups").exists())
        self.assertFalse((self.repo / "config/local.lua").exists())

    def test_host_name_is_normalized(self):
        write(self.pc / "wezterm.lua", "x\n")
        write(self.pc / "local.lua", "y\n")
        self.ok(self.run_script("export.py", "--config-dir", self.pc, "--host", "Ians-MacBook.local"))
        self.assertTrue((self.repo / "hosts/ians-macbook/local.lua").is_file())

    def test_refuses_without_wezterm_lua(self):
        result = self.export()
        self.assertNotEqual(result.returncode, 0)
        self.assertFalse((self.repo / "config").exists())

    def test_secret_blocks_everything(self):
        write(self.pc / "wezterm.lua", "x\n")
        write(self.pc / "local.lua", "local token = 'ghp_" + "a" * 36 + "'\n")
        result = self.export()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("local.lua:1", result.stdout.decode())
        self.assertFalse((self.repo / "config/wezterm.lua").exists())

    def test_warns_when_global_cites_home(self):
        write(self.pc / "wezterm.lua", "local p = '%s/dev'\n" % self.home.as_posix())
        out = self.ok(self.export())
        self.assertIn("aviso: wezterm.lua cita a pasta do usuario", out)

    def test_removes_deleted_asset_only_after_confirming(self):
        write(self.pc / "wezterm.lua", "x\n")
        write(self.repo / "config/wezterm.lua", "x\n")
        write(self.repo / "config/assets/velho.jpg", GIF)
        write(self.repo / "hosts/pc-b/local.lua", "outro pc\n")

        out = self.ok(self.export("--dry-run"))
        self.assertIn("removeria config/assets/velho.jpg", out)
        self.assertTrue((self.repo / "config/assets/velho.jpg").exists())

        self.ok(self.export(stdin="n\n"))
        self.assertTrue((self.repo / "config/assets/velho.jpg").exists())

        self.ok(self.export(stdin="s\n"))
        self.assertFalse((self.repo / "config/assets").exists())
        self.assertTrue((self.repo / "hosts/pc-b/local.lua").exists())

    def test_dry_run_writes_nothing(self):
        write(self.pc / "wezterm.lua", "x\n")
        out = self.ok(self.export("--dry-run"))
        self.assertIn("novo     config/wezterm.lua", out)
        self.assertFalse((self.repo / "config").exists())


class Apply(Base):
    def setUp(self):
        super().setUp()
        write(self.repo / "config/wezterm.lua", "global\n")
        write(self.repo / "config/assets/bg.gif", GIF)
        write(self.repo / "hosts/pc-a/local.lua", "local a\n")
        write(self.repo / "hosts/pc-b/local.lua", "local b\n")

    def test_installs_global_assets_and_this_host_local(self):
        out = self.ok(self.apply())
        self.assertEqual(read(self.pc / "wezterm.lua"), "global\n")
        self.assertEqual(read(self.pc / "local.lua"), "local a\n")
        self.assertEqual((self.pc / "assets/bg.gif").read_bytes(), GIF)
        self.assertIn("3 novo(s)", out)
        self.assertNotIn("aviso: o WezTerm vai ler", out)

    def test_unknown_host_gets_only_global_and_lists_hosts(self):
        out = self.ok(self.run_script("apply.py", "--config-dir", self.pc, "--host", "novo-pc"))
        self.assertTrue((self.pc / "wezterm.lua").is_file())
        self.assertFalse((self.pc / "local.lua").exists())
        self.assertIn("sem hosts/novo-pc/local.lua", out)
        self.assertIn("pc-a, pc-b", out)

    def test_overwrite_asks_and_backs_up(self):
        write(self.pc / "wezterm.lua", "meu\n")
        write(self.pc / "local.lua", "local a\n")
        write(self.pc / "assets/bg.gif", GIF)

        self.ok(self.apply(stdin="n\n"))
        self.assertEqual(read(self.pc / "wezterm.lua"), "meu\n")

        out = self.ok(self.apply(stdin="s\n"))
        self.assertEqual(read(self.pc / "wezterm.lua"), "global\n")
        backups = list((self.pc / "backups").glob("apply-*/wezterm.lua"))
        self.assertEqual([read(b) for b in backups], ["meu\n"])
        self.assertIn("1 sobrescrito(s)", out)

    def test_identical_files_ignore_line_endings(self):
        write(self.pc / "wezterm.lua", "global\r\n")
        out = self.ok(self.apply(stdin=""))
        self.assertNotIn("Sobrescrever", out)

    def test_dry_run_writes_nothing(self):
        out = self.ok(self.apply("--dry-run"))
        self.assertIn("(dry-run)", out)
        self.assertEqual(list(self.pc.iterdir()), [])

    def test_keeps_files_only_on_pc(self):
        write(self.pc / "scripts/meu.sh", "x\n")
        out = self.ok(self.apply())
        self.assertIn("So existem neste PC (mantidos):\n  scripts/meu.sh", out)
        self.assertTrue((self.pc / "scripts/meu.sh").exists())

    def test_notes_old_home_file(self):
        write(self.home / ".wezterm.lua", "velho\n")
        out = self.ok(self.apply())
        self.assertIn("nao e mais lido pelo WezTerm", out)


class CheckLoaded(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name)
        self.ours = self.home / ".config/wezterm"
        write(self.ours / "wezterm.lua", "x")
        write(self.home / ".wezterm.lua", "velho")
        self.old = str(self.home / ".wezterm.lua")

    def notes(self, env, persistent=None):
        return "\n".join(apply.check_loaded(self.ours, "windows", self.home, env, persistent))

    def test_var_injected_by_running_wezterm_is_not_a_warning(self):
        out = self.notes({"WEZTERM_PANE": "4", "WEZTERM_CONFIG_FILE": self.old})
        self.assertNotIn("aviso", out)
        self.assertIn("o WezTerm aberto agora usa %s" % self.old, out)

    def test_persistent_var_pointing_elsewhere_warns(self):
        out = self.notes({"WEZTERM_PANE": "4", "WEZTERM_CONFIG_FILE": self.old}, persistent=self.old)
        self.assertIn("aviso: o WezTerm vai ler %s" % self.old, out)
        self.assertIn("SetEnvironmentVariable", out)

    def test_persistent_var_pointing_to_ours_is_fine(self):
        out = self.notes({}, persistent=str(self.ours / "wezterm.lua"))
        self.assertNotIn("aviso", out)

    def test_persistent_var_on_unix_outside_wezterm(self):
        env = {"WEZTERM_CONFIG_FILE": self.old}
        self.assertEqual(apply.persistent_config_file(env, "macos"), self.old)
        self.assertIsNone(apply.persistent_config_file(dict(env, WEZTERM_PANE="1"), "macos"))


class LoadedConfig(unittest.TestCase):
    def test_follows_wezterm_order(self):
        with tempfile.TemporaryDirectory() as tmp:
            home = Path(tmp)
            self.assertEqual(apply.loaded_config(home, {})[0], home / ".wezterm.lua")
            write(home / ".wezterm.lua", "x")
            write(home / ".config/wezterm/wezterm.lua", "x")
            self.assertEqual(apply.loaded_config(home, {})[0], home / ".config/wezterm/wezterm.lua")
            write(home / "xdg/wezterm/wezterm.lua", "x")
            self.assertEqual(apply.loaded_config(home, {"XDG_CONFIG_HOME": str(home / "xdg")})[0],
                             home / "xdg/wezterm/wezterm.lua")
            self.assertEqual(apply.loaded_config(home, {"WEZTERM_CONFIG_FILE": str(home / "a.lua"),
                                                        "XDG_CONFIG_HOME": str(home / "xdg")})[0],
                             home / "a.lua")


if __name__ == "__main__":
    unittest.main()
