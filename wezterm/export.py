"""Copia a config do WezTerm deste PC para o repo: global em config/, local em hosts/<pc>/."""
from spec import SPEC, args, sync_core

if __name__ == "__main__":
    sync_core.run_export(SPEC, args(__doc__))
