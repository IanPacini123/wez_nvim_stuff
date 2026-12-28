"""O que o wezterm/ sincroniza. A logica de copia fica em ../sync_core.py."""
from __future__ import annotations

import os
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))

import sync_core  # noqa: E402


def default_config_dir():
    xdg = os.environ.get("XDG_CONFIG_HOME")
    return (Path(xdg) if xdg else Path.home() / ".config") / "wezterm"


SPEC = sync_core.Spec(
    name="WezTerm",
    main="wezterm.lua",
    files=["wezterm.lua"],
    dirs=["assets", "scripts"],
    local="local.lua",
    default_config_dir=default_config_dir,
)

TOOLS = [
    sync_core.Tool("chafa", ["chafa"], "o gif do modo arte (Ctrl+Shift+A, d) nao vai funcionar",
                   {"windows": "scoop install chafa", "macos": "brew install chafa",
                    "linux": "sudo apt install chafa"}),
]


def args(description):
    return sync_core.parser(SPEC, description, HERE)
