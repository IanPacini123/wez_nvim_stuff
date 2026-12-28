"""Regras compartilhadas entre export.py e apply.py. So biblioteca padrao (Python 3.8+)."""
from __future__ import annotations

import argparse
import difflib
import fnmatch
import os
import re
import socket
import sys
from pathlib import Path

# Na pasta de config do WezTerm, so isto sai do PC ou entra nele.
FILES = ["wezterm.lua"]
DIRS = ["assets", "scripts"]
# Config deste PC: no repo fica em hosts/<pc>/local.lua.
LOCAL = "local.lua"

SKIP_DIRS = {"__pycache__", ".git", "backups"}
SKIP_FILES = ["*.pyc", ".DS_Store", "Thumbs.db", "desktop.ini", ".env", ".env.*", "*.pem", "*.key"]

for stream in (sys.stdout, sys.stderr):
    if hasattr(stream, "reconfigure"):
        stream.reconfigure(errors="replace")


def detect_os():
    return {"win32": "windows", "darwin": "macos"}.get(sys.platform, "linux")


def host_name(raw):
    """Nome do PC como pasta: sem dominio, minusculo, so [a-z0-9_-]."""
    name = re.sub(r"[^a-z0-9_-]+", "-", raw.split(".")[0].strip().lower()).strip("-")
    if not name:
        sys.exit("Nome de PC invalido: %r. Use --host." % raw)
    return name


def default_config_dir():
    xdg = os.environ.get("XDG_CONFIG_HOME")
    return (Path(xdg) if xdg else Path.home() / ".config") / "wezterm"


def parser(description):
    p = argparse.ArgumentParser(description=description)
    p.add_argument("--config-dir", type=Path, default=default_config_dir(),
                   help="pasta da config do WezTerm neste PC (padrao: %(default)s)")
    p.add_argument("--repo", type=Path, default=Path(__file__).resolve().parent,
                   help="pasta wezterm/ deste repositorio (padrao: %(default)s)")
    p.add_argument("--host", default=socket.gethostname(),
                   help="nome deste PC, que vira a pasta hosts/<nome> (padrao: %(default)s)")
    p.add_argument("--yes", action="store_true", help="nao perguntar nada, confirmar tudo")
    p.add_argument("--dry-run", action="store_true", help="so mostrar o que seria feito")
    args = p.parse_args()
    args.host = host_name(args.host)
    args.config_dir = args.config_dir.expanduser().resolve()
    args.repo = args.repo.expanduser().resolve()
    return args


def _walk_dirs(root, tops):
    found = []
    for top in tops:
        for folder, subdirs, names in os.walk(root / top):
            subdirs[:] = sorted(d for d in subdirs if d not in SKIP_DIRS)
            for name in names:
                if not any(fnmatch.fnmatch(name, pattern) for pattern in SKIP_FILES):
                    found.append((Path(folder) / name).relative_to(root).as_posix())
    return found


def pc_files(config_dir):
    """Arquivos gerenciados na pasta do PC, como caminhos relativos com '/'."""
    found = [name for name in FILES + [LOCAL] if (config_dir / name).is_file()]
    return sorted(found + _walk_dirs(config_dir, DIRS))


def repo_path(repo, host, name):
    """Onde um arquivo do PC (caminho relativo) fica no repo."""
    if name == LOCAL:
        return repo / "hosts" / host / LOCAL
    return repo / "config" / name


def repo_files(repo, host):
    """Arquivos gerenciados no repo para este PC, como caminhos relativos do PC."""
    config = repo / "config"
    found = [name for name in FILES if (config / name).is_file()]
    found += _walk_dirs(config, DIRS)
    if repo_path(repo, host, LOCAL).is_file():
        found.append(LOCAL)
    return sorted(found)


def hosts(repo):
    folder = repo / "hosts"
    return sorted(p.name for p in folder.iterdir() if p.is_dir()) if folder.is_dir() else []


def normalize(data):
    """Texto sempre com LF; binario intacto."""
    return data if b"\0" in data else data.replace(b"\r\n", b"\n")


def is_binary(data):
    if b"\0" in data:
        return True
    try:
        data.decode("utf-8")
    except UnicodeDecodeError:
        return True
    return False


def show_diff(name, old, new):
    if is_binary(old) or is_binary(new):
        print("  (arquivo binario: %d -> %d bytes)" % (len(old), len(new)))
        return
    lines = difflib.unified_diff(
        old.decode("utf-8").splitlines(), new.decode("utf-8").splitlines(),
        "PC/" + name, "repo/" + name, lineterm="")
    print("\n".join(lines))


class Confirm:
    """Pergunta s/n/d/t/q. Sem resposta possivel (EOF), conta como q."""

    def __init__(self, yes):
        self.all = yes
        self.quit = False

    def __call__(self, question, diff=None):
        if self.all:
            return True
        while not self.quit:
            options = "[s]im [n]ao %s[t]odos [q]uit" % ("[d]iff " if diff else "")
            try:
                answer = input("%s %s: " % (question, options)).strip().lower()
            except EOFError:
                answer = "q"
                print()
            if answer == "s":
                return True
            if answer == "n":
                return False
            if answer == "d" and diff:
                diff()
            elif answer == "t":
                self.all = True
                return True
            elif answer == "q":
                self.quit = True
        return False
