"""Aplica no PC a config do WezTerm guardada no repo: config/ e hosts/<pc>/local.lua."""
from __future__ import annotations

import os
import shutil
import time
from pathlib import Path

import common

INSTALL_CHAFA = {"windows": "scoop install chafa", "macos": "brew install chafa", "linux": "sudo apt install chafa"}


def loaded_config(home, env):
    """Arquivo que o WezTerm carrega, na ordem dos docs (sem --config-file)."""
    if env.get("WEZTERM_CONFIG_FILE"):
        return Path(env["WEZTERM_CONFIG_FILE"]).expanduser(), "WEZTERM_CONFIG_FILE"
    candidates = []
    if env.get("XDG_CONFIG_HOME"):
        candidates.append((Path(env["XDG_CONFIG_HOME"]) / "wezterm" / "wezterm.lua", "XDG_CONFIG_HOME"))
    candidates.append((home / ".config" / "wezterm" / "wezterm.lua", None))
    for path, why in candidates:
        if path.is_file():
            return path, why
    return home / ".wezterm.lua", None


def same(a, b):
    return os.path.normcase(str(a.resolve())) == os.path.normcase(str(b.resolve()))


WINDOWS_ENV_KEYS = [
    ("HKEY_CURRENT_USER", "Environment"),
    ("HKEY_LOCAL_MACHINE", r"SYSTEM\CurrentControlSet\Control\Session Manager\Environment"),
]


def persistent_config_file(env, os_name):
    """WEZTERM_CONFIG_FILE que vale para um WezTerm aberto do zero.

    Os shells abertos pelo WezTerm recebem essa variavel dele, apontando para o arquivo
    que ele carregou; isso nao e config do usuario. No Windows a de verdade fica no
    registro. Nos demais, dentro do WezTerm nao da para distinguir, entao nao conta.
    """
    if os_name == "windows":
        import winreg
        for root, key in WINDOWS_ENV_KEYS:
            try:
                with winreg.OpenKey(getattr(winreg, root), key) as handle:
                    return os.path.expandvars(winreg.QueryValueEx(handle, "WEZTERM_CONFIG_FILE")[0])
            except OSError:
                continue
        return None
    if env.get("WEZTERM_PANE"):
        return None
    return env.get("WEZTERM_CONFIG_FILE") or None


def check_loaded(config_dir, os_name, home, env, persistent):
    """Avisos se o WezTerm nao vai ler a config que acabou de ser aplicada."""
    ours = config_dir / "wezterm.lua"
    real_env = {k: v for k, v in env.items() if k != "WEZTERM_CONFIG_FILE"}
    if persistent:
        real_env["WEZTERM_CONFIG_FILE"] = persistent
    loaded, why = loaded_config(home, real_env)
    notes = []
    running = env.get("WEZTERM_CONFIG_FILE") if env.get("WEZTERM_PANE") else None
    if running and same(loaded, ours) and not same(Path(running), ours):
        notes.append("info: o WezTerm aberto agora usa %s. Feche e abra a janela para ele ler a config nova\n"
                     "  (o mux continua rodando, abas e processos nao se perdem)." % running)
    if not same(loaded, ours):
        notes.append("aviso: o WezTerm vai ler %s, nao %s." % (loaded, ours))
        if why == "WEZTERM_CONFIG_FILE":
            if os_name == "windows":
                notes.append("  A variavel WEZTERM_CONFIG_FILE manda nisso. Para apagar (PowerShell), e reabrir o WezTerm:\n"
                             "    [Environment]::SetEnvironmentVariable('WEZTERM_CONFIG_FILE', $null, 'User')")
            else:
                notes.append("  A variavel WEZTERM_CONFIG_FILE manda nisso. Tire o export dela do seu ~/.zshrc ou ~/.bashrc.")
        else:
            notes.append("  Rode de novo com --config-dir apontando para a pasta de %s." % loaded)
    old = home / ".wezterm.lua"
    if old.is_file() and not same(old, ours) and not same(loaded, old):
        notes.append("info: %s nao e mais lido pelo WezTerm; pode apagar quando quiser." % old)
    return notes


def main():
    args = common.parser(__doc__)
    os_name = common.detect_os()
    target = args.config_dir

    names = common.repo_files(args.repo, args.host)
    if "wezterm.lua" not in names:
        raise SystemExit("Nada para aplicar em %s. Confira --repo." % (args.repo / "config"))
    if common.LOCAL not in names:
        known = common.hosts(args.repo)
        print("sem hosts/%s/local.lua no repo: segue so com a config global." % args.host)
        if known:
            print("  PCs no repo: %s. Use --host para escolher outro." % ", ".join(known))

    confirm = common.Confirm(args.yes)
    backup = target / "backups" / ("apply-" + time.strftime("%Y%m%d-%H%M%S"))
    counts = {"novo": 0, "sobrescrito": 0, "pulado": 0}

    for name in names:
        path = target / name
        data = common.normalize(common.repo_path(args.repo, args.host, name).read_bytes())
        current = path.read_bytes() if path.is_file() else None
        if current is not None and common.normalize(current) == data:
            continue
        if current is None:
            print("novo %s" % name)
            counts["novo"] += 1
        elif args.dry_run:
            print("sobrescreveria %s" % name)
            counts["sobrescrito"] += 1
        elif confirm("Sobrescrever %s?" % path,
                     lambda: common.show_diff(name, common.normalize(current), data)):
            saved = backup / name
            saved.parent.mkdir(parents=True, exist_ok=True)
            saved.write_bytes(current)
            counts["sobrescrito"] += 1
        else:
            counts["pulado"] += 1
            continue
        if not args.dry_run:
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(data)

    extras = sorted(set(common.pc_files(target)) - set(names))
    if extras:
        print("So existem neste PC (mantidos):\n  " + "\n  ".join(extras))
    print("%(novo)d novo(s), %(sobrescrito)d sobrescrito(s), %(pulado)d pulado(s)" % counts
          + (" (dry-run)" if args.dry_run else ""))
    if backup.exists():
        print("Backup do que foi sobrescrito: %s" % backup)

    for note in check_loaded(target, os_name, Path.home(), os.environ,
                             persistent_config_file(os.environ, os_name)):
        print(note)
    if not shutil.which("chafa"):
        print("aviso: chafa nao esta no PATH; o gif do modo arte (Ctrl+Shift+A, d) nao vai funcionar.\n"
              "  Instale com: %s" % INSTALL_CHAFA[os_name])


if __name__ == "__main__":
    main()
