# Config do WezTerm

Config do WezTerm versionada para funcionar em qualquer PC (Windows, macOS e Linux). A parte comum fica em `config/`. O que é de um PC só fica em `hosts/<nome-do-pc>/`. Dois scripts em Python levam os arquivos do repo para o PC e de volta.

## Sumário

- [Como está organizado](#como-está-organizado)
- [Primeira vez num PC](#primeira-vez-num-pc)
- [Dia a dia](#dia-a-dia)
- [Config local de cada PC](#config-local-de-cada-pc)
- [Atalhos](#atalhos)
- [Scripts: argumentos e comportamento](#scripts-argumentos-e-comportamento)
- [Problemas comuns](#problemas-comuns)
- [Testes](#testes)

## Como está organizado

No repo:

    wezterm/
      config/                     global: vai igual para todo PC
        wezterm.lua               config principal
        assets/                   wallpaper e gif do modo arte
        scripts/
          wezterm-rescue.ps1      resgata layout quebrado pelo CLI (Windows)
          toast.lua               fila de notificações de pane no rodapé
          metricas.lua            CPU e RAM no rodapé
      coletor/                    programa em Rust que mede CPU e RAM
      hosts/
        <nome-do-pc>/local.lua    só daquele PC: projetos, caminhos, atalhos próprios
      apply.py                    repo -> PC
      export.py                   PC -> repo
      spec.py                     o que sincroniza e o que conferir (a cópia fica em ../sync_core.py)
      tests/

No PC, tudo fica numa pasta só (padrão `~/.config/wezterm/`):

    ~/.config/wezterm/
      wezterm.lua      (de config/)
      local.lua        (de hosts/<este-pc>/)
      assets/
      scripts/
      backups/         criado pelo apply quando sobrescreve algo; não vai para o repo
      toast-fila.json  fila de notificações deste PC; não vai para o repo

O `wezterm.lua` lê imagens e gifs de `<pasta da config>/assets` e, no fim, carrega o `local.lua` da mesma pasta se ele existir. Por isso nenhum caminho deste repo nem de usuário aparece no arquivo global.

## Primeira vez num PC

Pré-requisitos:

- WezTerm instalado.
- Python 3.8+ (`py` no Windows, `python3` no macOS/Linux). Os scripts usam só a biblioteca padrão.
- Opcional: Rust (`cargo`), para CPU e RAM no rodapé (veja [CPU e RAM](#cpu-e-ram)):
  - macOS: `brew install rustup` e depois `rustup default stable`. O Homebrew não põe o `rustup` no PATH. Adicione ao `~/.zshenv`:

        export PATH="/opt/homebrew/opt/rustup/bin:$HOME/.cargo/bin:$PATH"
- Opcional: [`bottom`](https://github.com/ClementTsang/bottom), para o `Ctrl+Alt+M`. No Windows: `scoop install bottom`. No macOS: `brew install bottom`.
- Opcional: `chafa`, para o gif do modo arte:
  - Windows: `scoop install chafa`
  - macOS: `brew install chafa`
  - Linux: `sudo apt install chafa`

Passos:

1. Clone o repo e entre em `wezterm/`.
2. Veja o que vai acontecer (não grava nada):

        py apply.py --dry-run          # Windows
        python3 apply.py --dry-run     # macOS / Linux

3. Aplique:

        py apply.py

4. Leia os avisos do fim da saída (veja [Problemas comuns](#problemas-comuns)).
5. Feche e abra a janela do WezTerm. O mux continua rodando, então abas e processos não se perdem. Se só mudou um arquivo, `Ctrl+Shift+R` recarrega a config.

O nome do PC sai do `hostname`, sem domínio e em minúsculas: `pc1` vira `pc1`, `Meu-MacBook.local` vira `meu-macbook`. Se ainda não existe pasta em `hosts/` para ele, o apply instala só a parte global e lista os PCs que já existem. Para criar a config local do PC novo, veja [Config local de cada PC](#config-local-de-cada-pc).

## Dia a dia

Mudou a config num PC e quer guardar no repo:

    py export.py --dry-run     # confere o que muda
    py export.py
    git diff                   # revise
    git commit ... && git push

Quer trazer para este PC o que mudou em outro:

    git pull
    py apply.py --dry-run
    py apply.py

Antes de sobrescrever um arquivo, o apply pergunta:

| Tecla | Faz |
|---|---|
| `s` | sobrescreve este |
| `n` | pula este |
| `d` | mostra o diff (PC -> repo) e pergunta de novo |
| `t` | sobrescreve este e todos os próximos |
| `q` | para de perguntar e pula o resto |

O que foi sobrescrito fica em `~/.config/wezterm/backups/apply-<data-hora>/`.

Se dois PCs mexeram na parte global, faça `git pull` e `apply.py` antes do `export.py`. Senão o export do segundo PC desfaz a mudança do primeiro.

Pode editar direto o `config/wezterm.lua` do repo e depois rodar o apply, ou editar em `~/.config/wezterm/` e rodar o export. Os dois caminhos funcionam; só não misture os dois sem sincronizar.

## Config local de cada PC

O `local.lua` precisa retornar uma função. Ela recebe a `config` já montada pelo `wezterm.lua` e acrescenta o que for do PC. Os eventos (`wezterm.on`) podem ser registrados no corpo do arquivo.

Modelo mínimo:

```lua
local wezterm = require 'wezterm'

wezterm.on('abrir-meu-projeto', function(window, pane)
    local pasta = wezterm.home_dir .. '/dev/meu-projeto'
    window:active_tab():set_title('Meu projeto')
    pane:send_text('cd "' .. pasta .. '"\r')
end)

return function(config)
    -- atalho no modo projetos (Ctrl+Shift+P, depois a tecla)
    table.insert(config.key_tables.modo_projetos,
        { key = 'm', action = wezterm.action.EmitEvent 'abrir-meu-projeto' })

    -- qualquer outra coisa só deste PC, por exemplo:
    -- config.font_size = 12.0
end
```

Para criar a config local de um PC novo:

1. Crie `~/.config/wezterm/local.lua` nesse PC (pode partir do modelo acima ou de outra pasta em `hosts/`).
2. Rode `py export.py`. Ele grava em `hosts/<nome-do-pc>/local.lua`.
3. Commit e push.

Dicas:

- Use `wezterm.home_dir` em vez de escrever `C:/Users/...` ou `/Users/...`.
- O export avisa se o `wezterm.lua` global citar a pasta do usuário. Isso quase sempre é config local que foi parar no lugar errado.
- Se o `local.lua` não retornar uma função, ele é ignorado e o erro vai para o log (`Ctrl+Shift+L` abre o debug overlay).
- Mudanças no `local.lua` recarregam a config sozinhas, como no `wezterm.lua`.
- Para usar a config local de outro PC: `py apply.py --host outro-pc`.

## Atalhos

No macOS, `Ctrl` é o Control (não o Command) e `Alt` é o Option.

### Panes e tabs

| Atalho | Ação |
|---|---|
| `Ctrl+Shift+↑ ↓ ← →` | divide o pane na direção da seta |
| `Alt+↑ ↓ ← →` | vai para o pane na direção da seta |
| `Ctrl+Shift+Q` | fecha o pane (pede confirmação) |
| `Ctrl+Shift+T` | nova tab |
| `Alt+]` / `Alt+[` | próxima / tab anterior |
| `Alt+Q` | fecha a tab (pede confirmação) |
| `Ctrl+Shift+W` | desativado, para não fechar sem querer |
| `Ctrl+Alt+R` | resgata tab com layout quebrado: move os panes extras para tabs próprias |
| `Ctrl+Alt+M` | abre o `bottom` (processos, disco e rede) numa aba nova; `q` encerra e `Alt+Q` fecha a aba |

### Workspaces

| Atalho | Ação |
|---|---|
| `Ctrl+Shift+S` | lista os workspaces (busca fuzzy) |
| `Ctrl+Shift+N` | renomeia o workspace atual |

### Modos

O modo ativo aparece em amarelo no rodapé.

| Entra com | Modo | Teclas dentro do modo |
|---|---|---|
| `Ctrl+Shift+P` | projetos (uma tecla e sai) | as do `local.lua` do PC; `Esc` sai |
| `Ctrl+Shift+E` | extender (fica até `Esc`) | setas redimensionam o pane; `i` registra o layout no debug overlay; o rodapé mostra o tamanho do pane e da tab |
| `Ctrl+Shift+A` | arte (uma tecla e sai) | `c` gato em ASCII; `d` gif via chafa; qualquer tecla limpa a tela |

Atalhos de projeto no PC `pc1`: `g` abre o GIPS e `d` abre o SCRAPING_DATASUS.

### Rodapé

Mostra o modo ativo, CPU, RAM, o workspace, a hora e a data. Se a tab estiver com layout quebrado, mostra `⚠ LAYOUT (Ctrl+Alt+R)` em vermelho.

### CPU e RAM

    CPU 23% | RAM 13,0/15,7 GB

O número fica amarelo a partir de 80% e vermelho a partir de 90%. Instale o coletor uma vez por PC, na pasta `wezterm/`:

    cargo install --path coletor

O rodapé inicia o coletor, que grava uma leitura a cada 2 s e encerra quando a GUI do WezTerm fecha. A leitura fica em `~/.local/share/wezterm/metricas.json`, fora da pasta da config, porque o WezTerm recarrega a config a cada arquivo alterado nela. Sem o coletor, o rodapé não mostra CPU nem RAM.

Para atualizar o coletor, feche o WezTerm ou encerre o processo `wezterm-metricas` antes do `cargo install`.

### Notificações de pane

Um programa num pane pode pedir atenção. O pedido entra numa fila, e o rodapé mostra um item por vez, começando pelo mais antigo:

    󰂚 1/3  Aguardando resposta em <workspace> / <título> (pane 4)

| Atalho | Ação |
|---|---|
| `Alt+G` | vai para o pane da notificação exibida, mesmo em outra tab ou workspace |
| `Alt+N` / `Alt+B` | próxima / notificação anterior |
| `Alt+D` | dispensa a notificação exibida |

- Ir até o pane não tira a notificação da fila. Só o `Alt+D` tira.
- Fechar o pane tira as notificações dele da fila.
- A fila fica em `~/.config/wezterm/toast-fila.json`. Ela continua lá depois de fechar e abrir a GUI. O arquivo é deste PC: o apply e o export não mexem nele.

Para pedir atenção, o programa emite a user var `pane_alerta` com o valor de `WEZTERM_PANE` em base64:

    # PowerShell
    $e=[char]27; $b=[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($env:WEZTERM_PANE)); Write-Host -NoNewline "$e]1337;SetUserVar=pane_alerta=$b$([char]7)"

    # sh / bash / zsh
    printf '\033]1337;SetUserVar=pane_alerta=%s\007' "$(printf %s "$WEZTERM_PANE" | base64)"

A fila consulta o mux pelo `wezterm cli`. No Windows isso foi testado. No macOS e no Linux, ainda não.

### Mux

A GUI conecta num mux server local (`unix_domains`, domínio `main`, socket em `~/.local/share/wezterm/sock`). Se a janela travar, feche e abra de novo: abas, panes, workspaces e processos continuam lá.

Se nem a GUI abre, use o resgate pelo CLI (Windows, PowerShell):

    ~/.config/wezterm/scripts/wezterm-rescue.ps1          # só lista o que faria
    ~/.config/wezterm/scripts/wezterm-rescue.ps1 -Apply   # move os panes extras para tabs próprias

## Scripts: argumentos e comportamento

Os dois scripts aceitam os mesmos argumentos:

| Argumento | Padrão | Para que serve |
|---|---|---|
| `--config-dir` | `$XDG_CONFIG_HOME/wezterm` ou `~/.config/wezterm` | pasta da config no PC |
| `--host` | `hostname` normalizado | qual pasta de `hosts/` usar |
| `--repo` | a pasta do script | pasta `wezterm/` do repo |
| `--dry-run` | desligado | só mostra o que faria |
| `--yes` | desligado | não pergunta, confirma tudo |

O que é sincronizado: `wezterm.lua`, `local.lua`, `assets/` e `scripts/` (a lista está em `spec.py`). Outros arquivos da pasta do PC, `backups/` e lixo como `Thumbs.db` ficam de fora.

`apply.py`:

- Cria o que falta e pergunta antes de sobrescrever (diferença só de CRLF/LF não conta).
- Nunca apaga nada do PC. Arquivos que só existem no PC são listados como "mantidos".
- No fim, avisa se o WezTerm vai ler outro arquivo, se sobrou um `~/.wezterm.lua` antigo e se o `chafa` não está no PATH.

`export.py`:

- Grava texto sempre com LF; binários vão intactos.
- Se achar algo com cara de segredo (tokens, chaves, `senha = "..."`), para sem gravar nada e mostra arquivo e linha.
- Se um asset sumiu do PC, pergunta antes de remover do repo. Não mexe nas pastas de outros PCs em `hosts/`.
- Não faz commit: o git fica com você.

## Problemas comuns

**O apply avisa "o WezTerm vai ler X, não Y".** O WezTerm procura a config nesta ordem e usa a primeira que achar:

1. `--config-file` na linha de comando
2. variável `WEZTERM_CONFIG_FILE`
3. `$XDG_CONFIG_HOME/wezterm/wezterm.lua`
4. `~/.config/wezterm/wezterm.lua`
5. `~/.wezterm.lua`

Os shells abertos pelo WezTerm sempre têm `WEZTERM_CONFIG_FILE` apontando para o arquivo que ele carregou. Essa o apply ignora: só mostra um `info` dizendo para reabrir a janela. O aviso só aparece se a variável estiver configurada de verdade (no Windows, no registro do usuário ou do sistema; nos demais, exportada fora do WezTerm). Nesse caso, apague a variável e reabra o WezTerm:

- Windows (PowerShell): `[Environment]::SetEnvironmentVariable('WEZTERM_CONFIG_FILE', $null, 'User')`
- macOS/Linux: tire o `export WEZTERM_CONFIG_FILE=...` do `~/.zshrc` ou `~/.bashrc`.

**O gif do modo arte não aparece.** Falta o `chafa` no PATH; veja os pré-requisitos.

**Sem wallpaper.** O arquivo não está em `~/.config/wezterm/assets/`. Rode o apply de novo.

**Fonte diferente no macOS ou Linux.** A Cascadia Code vem com o Windows; nos outros sistemas o WezTerm usa a JetBrains Mono que já vem com ele. Os ícones do rodapé vêm da Nerd Font embutida no WezTerm, então aparecem com qualquer fonte.

**Erro de config depois de editar.** O WezTerm mostra o erro numa janela e usa a config padrão. `Ctrl+Shift+L` abre o debug overlay com o log. Os backups do apply ficam em `~/.config/wezterm/backups/`.

## Testes

    py -m unittest discover -s tests
    cargo test --manifest-path coletor/Cargo.toml
