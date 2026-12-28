"""Aplica no PC a config do Neovim guardada no repo: config/ e hosts/<pc>/local.lua."""
from spec import SPEC, TOOLS, args, sync_core

RESTORE = 'nvim --headless "+Lazy! restore" +qa'


def main():
    a = args(__doc__)
    os_name = sync_core.detect_os()
    sync_core.run_apply(SPEC, a)
    for note in sync_core.missing_tools(TOOLS, os_name):
        print(note)
    if not a.dry_run:
        print("Para instalar os plugins nas versoes do lazy-lock.json:\n  %s" % RESTORE)


if __name__ == "__main__":
    main()
