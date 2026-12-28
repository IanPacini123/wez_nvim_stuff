# wez_nvim_stuff

Configs do WezTerm e do Neovim, versionadas para levar de um PC para outro (Windows, macOS e Linux).

| Pasta | O quê | Detalhes |
|---|---|---|
| `wezterm/` | config do WezTerm, wallpaper, gif e script de resgate | [wezterm/README.md](wezterm/README.md) |
| `nvim/` | config do Neovim e `lazy-lock.json` | [nvim/README.md](nvim/README.md) |
| `sync_core.py` | lógica de cópia usada pelos scripts das duas pastas | |

## Como funciona

Cada ferramenta tem a mesma estrutura:

    <ferramenta>/
      config/              global: igual em todo PC
      hosts/<pc>/local.lua só daquele PC
      apply.py             repo -> PC
      export.py            PC -> repo
      spec.py              o que sincroniza e o que conferir

O nome do PC vem do `hostname` (sem domínio, minúsculo) e pode ser trocado com `--host`.

## Resumo rápido

Precisa só de Python 3.8+ (`py` no Windows, `python3` no macOS/Linux).

Trazer do repo para o PC:

    git pull
    py wezterm/apply.py --dry-run && py wezterm/apply.py
    py nvim/apply.py --dry-run && py nvim/apply.py

Levar do PC para o repo:

    py wezterm/export.py
    py nvim/export.py
    git diff

O apply pergunta antes de sobrescrever e guarda backup. O export para se achar algo com cara de segredo. Nenhum dos dois faz commit.

## Testes

Cada pasta roda os seus:

    cd wezterm && py -m unittest discover -s tests
    cd nvim && py -m unittest discover -s tests
