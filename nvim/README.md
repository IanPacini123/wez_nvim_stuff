# Config do Neovim

Config do Neovim versionada para funcionar em qualquer PC (Windows, macOS e Linux). Funciona igual à do WezTerm (`../wezterm/`): a parte comum fica em `config/`, o que é de um PC só fica em `hosts/<nome-do-pc>/`, e `apply.py` / `export.py` copiam os arquivos entre o repo e o PC.

## Sumário

- [Como está organizado](#como-está-organizado)
- [Primeira vez num PC](#primeira-vez-num-pc)
- [Dia a dia](#dia-a-dia)
- [Plugins e lazy-lock.json](#plugins-e-lazy-lockjson)
- [Config local de cada PC](#config-local-de-cada-pc)
- [Atalhos](#atalhos)
- [Scripts: argumentos e comportamento](#scripts-argumentos-e-comportamento)
- [Problemas comuns](#problemas-comuns)
- [Testes](#testes)

## Como está organizado

No repo:

    nvim/
      config/                    global: vai igual para todo PC
        init.lua                 config principal (plugins, opções, atalhos, LSP)
        lazy-lock.json           versão fixada de cada plugin
      hosts/
        <nome-do-pc>/local.lua   só daquele PC (opcional)
      apply.py                   repo -> PC
      export.py                  PC -> repo
      spec.py                    o que sincroniza e o que conferir (a cópia fica em ../sync_core.py)
      tests/

No PC, tudo fica na pasta de config do Neovim (a mesma de `:echo stdpath("config")`):

| Sistema | Pasta |
|---|---|
| Windows | `%LOCALAPPDATA%\nvim` (`~/AppData/Local/nvim`) |
| macOS / Linux | `~/.config/nvim` |
| Qualquer um, com `XDG_CONFIG_HOME` | `$XDG_CONFIG_HOME/nvim` |

Com `NVIM_APPNAME` definida, o nome dela substitui o `nvim` da pasta.

Também são sincronizadas, se existirem, as pastas `lua/`, `after/`, `ftplugin/` e `snippets/`. Hoje a config é só o `init.lua`, mas se um dia ela for dividida em módulos, as pastas já entram.

O que o Neovim gera (plugins baixados, LSPs do Mason, parsers, logs, shada, swap) fica em `stdpath("data")` (`nvim-data` no Windows) e não vai para o repo.

## Primeira vez num PC

Pré-requisitos:

- Neovim 0.10+ (testado no 0.12).
- Python 3.8+ para os scripts (`py` no Windows, `python3` no macOS/Linux).

O que a config usa (o apply avisa o que faltar e mostra como instalar):

| Ferramenta | Para quê | Windows | macOS | Linux |
|---|---|---|---|---|
| git | lazy.nvim baixar plugins | `winget install Git.Git` | `xcode-select --install` | `sudo apt install git` |
| ripgrep (`rg`) | busca de texto do Telescope | `scoop install ripgrep` | `brew install ripgrep` | `sudo apt install ripgrep` |
| node/npm | LSPs de html, css, ts, angular, emmet, pyright | `scoop install nodejs-lts` | `brew install node` | `sudo apt install nodejs npm` |
| Java 21+ | LSP de Java (jdtls) | `scoop install temurin21-jdk` (bucket `java`) | `brew install openjdk@21` | `sudo apt install openjdk-21-jdk` |
| compilador C | Treesitter compilar parsers | `scoop install zig` | `xcode-select --install` | `sudo apt install build-essential` |
| tree-sitter CLI 0.26.1+ | Treesitter (branch `main`) instalar parsers | `scoop install tree-sitter` | `brew install tree-sitter-cli` | `cargo install --locked tree-sitter-cli` |

Ícones (nvim-tree, devicons) precisam de Nerd Font no terminal. No WezTerm isso já vem embutido.

Passos:

1. Clone o repo e entre em `nvim/`.
2. Confira e aplique:

        py apply.py --dry-run
        py apply.py

3. Instale os plugins nas versões do lock:

        nvim --headless "+Lazy! restore" +qa

   Num PC sem plugin nenhum, o primeiro `nvim` também baixa tudo sozinho.
4. Abra o `nvim` e espere o Mason instalar os LSPs (`:Mason` mostra o progresso).

## Dia a dia

Mudou a config num PC e quer guardar no repo:

    py export.py --dry-run
    py export.py
    git diff                   # revise
    git commit ... && git push

Quer trazer para este PC o que mudou em outro:

    git pull
    py apply.py --dry-run
    py apply.py
    nvim --headless "+Lazy! restore" +qa     # se o lazy-lock.json mudou

Antes de sobrescrever um arquivo, o apply pergunta: `s` sim, `n` não, `d` diff, `t` todos, `q` sair. O que foi sobrescrito fica em `<pasta da config>/backups/apply-<data-hora>/`.

Se dois PCs mexeram na parte global, faça `git pull` e `apply.py` antes do `export.py`.

## Plugins e lazy-lock.json

O `lazy-lock.json` guarda o commit exato de cada plugin. Com ele versionado, todo PC roda as mesmas versões.

| Quero | Faço |
|---|---|
| atualizar plugins | `:Lazy update` num PC, testo, `py export.py` e commit do lock novo |
| ficar igual ao repo em outro PC | `py apply.py` e `nvim --headless "+Lazy! restore" +qa` |
| adicionar plugin | coloco na lista do `require("lazy").setup` no `init.lua`, abro o nvim (instala e atualiza o lock), `py export.py` |
| remover plugin | tiro da lista, `:Lazy clean`, `py export.py` |

## Config local de cada PC

O `init.lua` carrega por último o `local.lua` da mesma pasta, se ele existir. É um script Lua comum: pode mudar opções, atalhos, highlights e o que mais rodar depois do setup.

```lua
-- local.lua: só deste PC
vim.opt.wrap = true
vim.keymap.set('n', '<leader>w', ':w<CR>', { desc = 'Salvar' })
```

Limite: plugins novos não entram pelo `local.lua`, porque o lazy já rodou o setup antes dele. Plugin vai sempre na lista do `init.lua`.

Para criar a config local de um PC:

1. Crie o `local.lua` na pasta de config do Neovim nesse PC.
2. Rode `py export.py`. Ele grava em `hosts/<nome-do-pc>/local.lua`.
3. Commit e push.

Hoje nenhum PC precisa de `local.lua`. Os caminhos de pasta temporária que estavam fixos no nvim-tree agora vêm de `TEMP` (Windows) ou `TMPDIR` (macOS/Linux).

O export avisa se o `init.lua` citar a pasta do usuário. Quase sempre é algo que deveria estar no `local.lua` ou vir de uma variável.

## Atalhos

### Navegação e busca

| Modo | Atalho | Ação |
|---|---|---|
| normal | `Ctrl+N` | abre/fecha a árvore de arquivos (nvim-tree) |
| normal | `Ctrl+I` | foca a árvore de arquivos |
| normal | `Ctrl+P` | busca arquivo pelo nome (Telescope) |
| normal | `Ctrl+F` | busca texto em todos os arquivos (Telescope live grep) |
| normal | `Ctrl+G` | busca a palavra sob o cursor nos arquivos |
| normal | `Ctrl+M` | liga/desliga a visualização de Markdown |
| inserção | `Ctrl+Backspace` | apaga a palavra anterior |

### Rolagem suave (neoscroll)

`Ctrl+U`, `Ctrl+D`, `Ctrl+B`, `Ctrl+Y`, `Ctrl+E`, `zt`, `zz`, `zb`. O `Ctrl+F` do neoscroll é substituído pelo live grep.

### LSP: espiar definição (goto-preview)

Abre numa janela flutuante, sem sair do arquivo:

| Atalho | Mostra |
|---|---|
| `gpd` | definição |
| `gpt` | definição do tipo |
| `gpi` | implementação |
| `gpD` | declaração |
| `gpr` | referências |
| `gP` | fecha todas as janelas flutuantes |

### Autocomplete (nvim-cmp, no modo inserção)

| Atalho | Ação |
|---|---|
| `Ctrl+Space` | abre o menu de sugestões |
| `Enter` | aceita a sugestão |
| `Ctrl+U` / `Ctrl+D` | rola a documentação da sugestão |

### Atenção: Ctrl+M e Ctrl+I

No terminal, `Ctrl+M` envia o mesmo código que Enter, e `Ctrl+I` o mesmo que Tab. Por isso:

- o Enter no modo normal também liga/desliga a visualização de Markdown;
- o Tab no modo normal foca a árvore, e o `Ctrl+I` padrão do vim (avançar na jumplist) se perde.

Resolver exige trocar esses atalhos ou ligar o modo de teclado estendido no terminal. Fica para uma mudança à parte.

## Scripts: argumentos e comportamento

Os dois scripts aceitam:

| Argumento | Padrão | Para que serve |
|---|---|---|
| `--config-dir` | a pasta de config do Neovim (tabela acima) | onde fica a config no PC |
| `--host` | `hostname` sem domínio, em minúsculas | qual pasta de `hosts/` usar |
| `--repo` | a pasta do script | pasta `nvim/` do repo |
| `--dry-run` | desligado | só mostra o que faria |
| `--yes` | desligado | não pergunta, confirma tudo |

Sincroniza: `init.lua`, `lazy-lock.json`, `local.lua` e as pastas `lua/`, `after/`, `ftplugin/`, `snippets/` (lista em `spec.py`). Outros arquivos e `backups/` ficam de fora.

`apply.py`: cria o que falta, pergunta antes de sobrescrever (diferença só de CRLF/LF não conta), nunca apaga nada do PC, avisa sobre ferramentas faltando e mostra o comando do `Lazy! restore`.

`export.py`: grava texto com LF, para sem gravar nada se achar algo com cara de segredo, pergunta antes de remover do repo o que sumiu do PC e não mexe em `hosts/` de outros PCs. Não faz commit.

## Problemas comuns

**Treesitter não colore nada / `site/parser` vazia.** O nvim-treesitter na branch `main` precisa da tree-sitter CLI e de um compilador C. Com os dois no PATH, os parsers que faltam (markdown, markdown_inline, html, angular) são instalados sozinhos ao abrir o nvim. Enquanto faltar parser e a CLI não estiver no PATH, o nvim avisa ao abrir.

Não instale a CLI pelo npm: o próprio nvim-treesitter desaconselha. No Windows, o npm cria um `tree-sitter.cmd`, que o Neovim não consegue executar (a compilação falha com `ENOENT`). Use `scoop install tree-sitter`, que coloca o `.exe` no PATH.

Para adicionar uma linguagem, inclua o nome na lista `linguagens` do bloco do Treesitter no `init.lua`.

**`:Mason` mostra LSP com erro.** Quase sempre falta node/npm (LSPs web e pyright) ou Java 21+ (jdtls).

**Plugins em versões diferentes entre PCs.** Rode `nvim --headless "+Lazy! restore" +qa` depois do apply.

**Ícones quadrados na árvore.** O terminal não está com Nerd Font.

**Erro ao abrir depois de editar.** `:messages` mostra o erro. Os backups do apply ficam em `<pasta da config>/backups/`.

## Testes

    py -m unittest discover -s tests
