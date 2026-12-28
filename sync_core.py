"""Nucleo de sincronia PC <-> repo, usado por wezterm/ e nvim/. So biblioteca padrao (Python 3.8+).

Cada ferramenta descreve o que sincroniza num Spec e chama run_apply / run_export.
No repo: <ferramenta>/config/ (global) e <ferramenta>/hosts/<pc>/<local> (so daquele PC).
No PC: tudo na pasta de config da ferramenta, com o arquivo local na raiz dela.
"""
from __future__ import annotations

import argparse
import difflib
import fnmatch
import os
import re
import shutil
import socket
import sys
import time
from pathlib import Path
from typing import Callable, List, NamedTuple, Optional

SKIP_DIRS = {"__pycache__", ".git", "backups"}
SKIP_FILES = ["*.pyc", ".DS_Store", "Thumbs.db", "desktop.ini", ".env", ".env.*", "*.pem", "*.key"]

SECRETS = [re.compile(p) for p in (
    r"sk-ant-[A-Za-z0-9_-]{20,}",
    r"sk-(proj-)?[A-Za-z0-9]{32,}",
    r"gh[pousr]_[A-Za-z0-9]{30,}",
    r"github_pat_[A-Za-z0-9_]{30,}",
    r"glpat-[A-Za-z0-9_-]{18,}",
    r"AKIA[0-9A-Z]{16}",
    r"xox[abprs]-[A-Za-z0-9-]{10,}",
    r"-----BEGIN [A-Z ]*PRIVATE KEY-----",
    r"(?i)(password|passwd|senha|secret|token|api_?key)[\"']?\s*[:=]\s*[\"'][^\"'\s<>${}*]{12,}[\"']",
)]

for stream in (sys.stdout, sys.stderr):
    if hasattr(stream, "reconfigure"):
        stream.reconfigure(errors="replace")


class Spec(NamedTuple):
    """O que uma ferramenta sincroniza."""
    name: str                          # nome para mensagens ("WezTerm", "Neovim")
    main: str                          # arquivo sem o qual nao ha config (ex.: wezterm.lua)
    files: List[str]                   # arquivos soltos na raiz da pasta de config
    dirs: List[str]                    # pastas copiadas inteiras
    local: str                         # arquivo deste PC, na raiz da pasta de config
    default_config_dir: Callable[[], Path]


class Tool(NamedTuple):
    """Uma ferramenta externa que a config usa, com o comando de instalacao por sistema."""
    label: str
    commands: List[str]                # basta um deles estar no PATH
    why: str
    install: dict                      # {"windows": ..., "macos": ..., "linux": ...}
    windows: Optional[List[str]] = None  # no Windows, confere estes no lugar de commands


def detect_os():
    return {"win32": "windows", "darwin": "macos"}.get(sys.platform, "linux")


def host_name(raw):
    """Nome do PC como pasta: sem dominio, minusculo, so [a-z0-9_-]."""
    name = re.sub(r"[^a-z0-9_-]+", "-", raw.split(".")[0].strip().lower()).strip("-")
    if not name:
        sys.exit("Nome de PC invalido: %r. Use --host." % raw)
    return name


def parser(spec, description, repo):
    p = argparse.ArgumentParser(description=description)
    p.add_argument("--config-dir", type=Path, default=spec.default_config_dir(),
                   help="pasta da config do %s neste PC (padrao: %%(default)s)" % spec.name)
    p.add_argument("--repo", type=Path, default=repo,
                   help="pasta da ferramenta neste repositorio (padrao: %(default)s)")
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


def pc_files(spec, config_dir):
    """Arquivos gerenciados na pasta do PC, como caminhos relativos com '/'."""
    found = [name for name in spec.files + [spec.local] if (config_dir / name).is_file()]
    return sorted(found + _walk_dirs(config_dir, spec.dirs))


def repo_path(spec, repo, host, name):
    """Onde um arquivo do PC (caminho relativo) fica no repo."""
    if name == spec.local:
        return repo / "hosts" / host / spec.local
    return repo / "config" / name


def repo_files(spec, repo, host):
    """Arquivos gerenciados no repo para este PC, como caminhos relativos do PC."""
    config = repo / "config"
    found = [name for name in spec.files if (config / name).is_file()]
    found += _walk_dirs(config, spec.dirs)
    if repo_path(spec, repo, host, spec.local).is_file():
        found.append(spec.local)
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


def cites_home(text):
    home = str(Path.home())
    return any(h in text for h in (home, home.replace("\\", "/"), home.replace("\\", "\\\\")))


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


def missing_tools(tools, os_name, which=shutil.which):
    """Avisos para cada ferramenta externa que nao esta no PATH."""
    notes = []
    for tool in tools:
        commands = tool.windows if os_name == "windows" and tool.windows else tool.commands
        if not any(which(c) for c in commands):
            notes.append("aviso: %s nao esta no PATH; %s.\n  Instale com: %s"
                         % (tool.label, tool.why, tool.install[os_name]))
    return notes


def run_apply(spec, args):
    """Copia repo -> PC. Pergunta antes de sobrescrever, guarda backup, nunca apaga do PC."""
    target = args.config_dir
    names = repo_files(spec, args.repo, args.host)
    if spec.main not in names:
        raise SystemExit("Nada para aplicar em %s. Confira --repo." % (args.repo / "config"))
    if spec.local not in names:
        known = hosts(args.repo)
        print("sem hosts/%s/%s no repo: segue so com a config global." % (args.host, spec.local))
        if known:
            print("  PCs no repo: %s. Use --host para escolher outro." % ", ".join(known))

    confirm = Confirm(args.yes)
    backup = target / "backups" / ("apply-" + time.strftime("%Y%m%d-%H%M%S"))
    counts = {"novo": 0, "sobrescrito": 0, "pulado": 0}

    for name in names:
        path = target / name
        data = normalize(repo_path(spec, args.repo, args.host, name).read_bytes())
        current = path.read_bytes() if path.is_file() else None
        if current is not None and normalize(current) == data:
            continue
        if current is None:
            print("novo %s" % name)
            counts["novo"] += 1
        elif args.dry_run:
            print("sobrescreveria %s" % name)
            counts["sobrescrito"] += 1
        elif confirm("Sobrescrever %s?" % path,
                     lambda: show_diff(name, normalize(current), data)):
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

    extras = sorted(set(pc_files(spec, target)) - set(names))
    if extras:
        print("So existem neste PC (mantidos):\n  " + "\n  ".join(extras))
    print("%(novo)d novo(s), %(sobrescrito)d sobrescrito(s), %(pulado)d pulado(s)" % counts
          + (" (dry-run)" if args.dry_run else ""))
    if backup.exists():
        print("Backup do que foi sobrescrito: %s" % backup)


def run_export(spec, args):
    """Copia PC -> repo. Para se achar segredo; pergunta antes de remover do repo."""
    source = args.config_dir
    names = pc_files(spec, source)
    if spec.main not in names:
        raise SystemExit("Nada para exportar: %s nao existe. Confira --config-dir." % (source / spec.main))

    contents, secrets = {}, []
    for name in names:
        data = normalize((source / name).read_bytes())
        if not is_binary(data):
            text = data.decode("utf-8")
            for pattern in SECRETS:
                match = pattern.search(text)
                if match:
                    secrets.append("%s:%d" % (name, text.count("\n", 0, match.start()) + 1))
                    break
            if name != spec.local and cites_home(text):
                print("aviso: %s cita a pasta do usuario deste PC; isso e config local (va para %s)"
                      % (name, spec.local))
        contents[repo_path(spec, args.repo, args.host, name)] = (name, data)
    if secrets:
        raise SystemExit("Possivel segredo, nada foi gravado:\n  " + "\n  ".join(secrets))

    written = 0
    for path, (name, data) in contents.items():
        if path.is_file() and normalize(path.read_bytes()) == data:
            continue
        rel = path.relative_to(args.repo).as_posix()
        print("%s %s" % ("atualiza" if path.is_file() else "novo    ", rel))
        written += 1
        if not args.dry_run:
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(data)

    confirm = Confirm(args.yes)
    removed = 0
    for name in repo_files(spec, args.repo, args.host):
        path = repo_path(spec, args.repo, args.host, name)
        if path in contents:
            continue
        rel = path.relative_to(args.repo).as_posix()
        if args.dry_run:
            print("removeria %s" % rel)
        elif confirm("%s nao existe mais no PC. Remover %s do repo?" % (name, rel)):
            path.unlink()
            removed += 1
            stop = args.repo / ("hosts" if name == spec.local else "config")
            for folder in path.parents:
                if folder == stop or any(folder.iterdir()):
                    break
                folder.rmdir()

    print("%d gravado(s), %d removido(s) para o PC '%s'%s. O git fica por sua conta: revise o diff antes do commit."
          % (written, removed, args.host, " (dry-run)" if args.dry_run else ""))
