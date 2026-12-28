"""Copia a config do WezTerm deste PC para o repo: global em config/, local em hosts/<pc>/."""
from __future__ import annotations

import re
from pathlib import Path

import common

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


def cites_home(text):
    home = str(Path.home())
    return any(h in text for h in (home, home.replace("\\", "/"), home.replace("\\", "\\\\")))


def main():
    args = common.parser(__doc__)
    source = args.config_dir

    names = common.pc_files(source)
    if "wezterm.lua" not in names:
        raise SystemExit("Nada para exportar: %s nao existe. Confira --config-dir." % (source / "wezterm.lua"))

    contents, secrets = {}, []
    for name in names:
        data = common.normalize((source / name).read_bytes())
        if not common.is_binary(data):
            text = data.decode("utf-8")
            for pattern in SECRETS:
                match = pattern.search(text)
                if match:
                    secrets.append("%s:%d" % (name, text.count("\n", 0, match.start()) + 1))
                    break
            if name != common.LOCAL and cites_home(text):
                print("aviso: %s cita a pasta do usuario deste PC; isso e config local (va para local.lua)" % name)
        contents[common.repo_path(args.repo, args.host, name)] = (name, data)
    if secrets:
        raise SystemExit("Possivel segredo, nada foi gravado:\n  " + "\n  ".join(secrets))

    written = 0
    for path, (name, data) in contents.items():
        if path.is_file() and common.normalize(path.read_bytes()) == data:
            continue
        rel = path.relative_to(args.repo).as_posix()
        print("%s %s" % ("atualiza" if path.is_file() else "novo    ", rel))
        written += 1
        if not args.dry_run:
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(data)

    confirm = common.Confirm(args.yes)
    removed = 0
    for name in common.repo_files(args.repo, args.host):
        path = common.repo_path(args.repo, args.host, name)
        if path in contents:
            continue
        rel = path.relative_to(args.repo).as_posix()
        if args.dry_run:
            print("removeria %s" % rel)
        elif confirm("%s nao existe mais no PC. Remover %s do repo?" % (name, rel)):
            path.unlink()
            removed += 1
            stop = args.repo / ("hosts" if name == common.LOCAL else "config")
            for folder in path.parents:
                if folder == stop or any(folder.iterdir()):
                    break
                folder.rmdir()

    print("%d gravado(s), %d removido(s) para o PC '%s'%s. O git fica por sua conta: revise o diff antes do commit."
          % (written, removed, args.host, " (dry-run)" if args.dry_run else ""))


if __name__ == "__main__":
    main()
