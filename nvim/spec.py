"""O que o nvim/ sincroniza. A logica de copia fica em ../sync_core.py."""
from __future__ import annotations

import os
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))

import sync_core  # noqa: E402


def default_config_dir(env=None, os_name=None, home=None):
    """Mesma regra do stdpath('config') do Neovim."""
    env = os.environ if env is None else env
    os_name = os_name or sync_core.detect_os()
    home = home or Path.home()
    app = env.get("NVIM_APPNAME") or "nvim"
    if env.get("XDG_CONFIG_HOME"):
        return Path(env["XDG_CONFIG_HOME"]) / app
    if os_name == "windows":
        return Path(env.get("LOCALAPPDATA") or home / "AppData" / "Local") / app
    return home / ".config" / app


SPEC = sync_core.Spec(
    name="Neovim",
    main="init.lua",
    files=["init.lua", "lazy-lock.json"],
    dirs=["lua", "after", "ftplugin", "snippets"],
    local="local.lua",
    default_config_dir=default_config_dir,
)

TOOLS = [
    sync_core.Tool("git", ["git"], "o lazy.nvim nao consegue baixar plugins",
                   {"windows": "winget install Git.Git", "macos": "xcode-select --install",
                    "linux": "sudo apt install git"}),
    sync_core.Tool("ripgrep (rg)", ["rg"], "a busca de texto do Telescope (Ctrl+F, Ctrl+G) nao vai funcionar",
                   {"windows": "scoop install ripgrep", "macos": "brew install ripgrep",
                    "linux": "sudo apt install ripgrep"}),
    sync_core.Tool("node/npm", ["npm"], "o Mason nao instala os LSPs de html, css, ts, angular, emmet e pyright",
                   {"windows": "scoop install nodejs-lts", "macos": "brew install node",
                    "linux": "sudo apt install nodejs npm"}),
    sync_core.Tool("java", ["java"], "o LSP de Java (jdtls) nao sobe; ele pede Java 21+",
                   {"windows": "scoop bucket add java; scoop install temurin21-jdk",
                    "macos": "brew install openjdk@21", "linux": "sudo apt install openjdk-21-jdk"}),
    sync_core.Tool("compilador C", ["cc", "gcc", "clang", "cl", "zig"], "o Treesitter nao compila os parsers",
                   {"windows": "scoop install zig", "macos": "xcode-select --install",
                    "linux": "sudo apt install build-essential"}),
    # 0.26.1+, pelo gerenciador de pacotes e nao pelo npm (pede o nvim-treesitter). No Windows
    # tem que ser o .exe: o tree-sitter.cmd que o npm cria o Neovim nao consegue executar
    sync_core.Tool("tree-sitter CLI", ["tree-sitter"], "o Treesitter (branch main) nao instala parsers sem ela",
                   {"windows": "scoop install tree-sitter", "macos": "brew install tree-sitter-cli",
                    "linux": "cargo install --locked tree-sitter-cli"},
                   windows=["tree-sitter.exe"]),
]


def args(description):
    return sync_core.parser(SPEC, description, HERE)
