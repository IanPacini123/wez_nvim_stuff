-- Configuracao global do WezTerm: vale em qualquer PC (Windows, Linux e macOS).
-- O que e de um PC so fica em local.lua, na mesma pasta (veja o fim do arquivo).
local wezterm = require 'wezterm'
local config = wezterm.config_builder()

local is_windows = wezterm.target_triple:find('windows') ~= nil

-- Socket do mux server (dominio 'main', no fim do arquivo). Explicito para que a fila de
-- notificacoes fale sempre com este mux, mesmo se a GUI herdou WEZTERM_UNIX_SOCKET de outro.
local mux_socket = wezterm.home_dir .. '/.local/share/wezterm/sock'

-- FILA DE NOTIFICACOES DE PANE (modulo em <pasta da config>/scripts/toast.lua)
-- A fila fica em <pasta da config>/toast-fila.json: e estado deste PC, nao vai para o repo.
package.path = wezterm.config_dir .. '/scripts/?.lua;' .. package.path
local toast = require 'toast'
toast.configurar(wezterm.config_dir .. '/toast-fila.json', mux_socket)

-- CPU E RAM NO RODAPE (modulo em <pasta da config>/scripts/metricas.lua)
local metricas = require 'metricas'

-- Arquivos que acompanham a config (imagens, gifs) ficam em <pasta da config>/assets
local function asset(nome)
    return wezterm.config_dir .. '/assets/' .. nome
end

local function existe(caminho)
    local f = io.open(caminho, 'r')
    if f then
        f:close()
        return true
    end
    return false
end

-- Shell padrao: PowerShell no Windows; nos demais, o shell de login do usuario
if is_windows then
    config.default_prog = { 'powershell.exe', '-NoLogo' }
end

-- Força o WezTerm a tentar salvar a sessão no disco ao fechar
config.webgpu_power_preference = "HighPerformance"
-- Isso faz o terminal perguntar antes de fechar se houver processos rodando
config.exit_behavior = "Hold"

-- Estética e Ricing (Minimalista)
config.color_scheme = 'Tokyo Night'
-- Cascadia Code vem com o Windows; onde nao houver, cai na JetBrains Mono que vem com o WezTerm
config.font = wezterm.font_with_fallback { 'Cascadia Code', 'JetBrains Mono' }
config.font_size = 10.0
config.window_decorations = 'INTEGRATED_BUTTONS | RESIZE'
config.use_fancy_tab_bar = false
config.hide_tab_bar_if_only_one_tab = false
config.tab_bar_at_bottom = true

-- No macOS os botoes nativos ficam sempre no topo da janela, longe da tab bar no rodape.
-- Botoes desenhados pelo WezTerm acompanham a tab bar, como no Windows.
if wezterm.target_triple:find('darwin') then
    config.integrated_title_button_style = 'Windows'
    config.integrated_title_button_alignment = 'Right'
end

local wallpaper = asset('even-in-arcadia-wallpaper.jpg')
if existe(wallpaper) then
    config.background = {
        {
            source = {
                File = wallpaper,
            },

            width = 'Cover',
            height = 'Cover',

            horizontal_align = 'Center',
            vertical_align = 'Middle',

            repeat_x = 'NoRepeat',
            repeat_y = 'NoRepeat',

            opacity = 1.0,

            hsb = {
                brightness = 0.05,
                hue = 1.0,
                saturation = 0.8,
            },
        },
    }
end

-- Detecta tab com layout corrompido: algum pane se estende alem do tamanho da tab
-- (bug do mux ao redimensionar, gera panes com centenas de colunas/linhas)
-- Tambem detecta a tab inteira maior que a janela (o tamanho da propria tab
-- tambem corrompe, e ai os panes "cabem" nela mas escapam da tela)
local function layout_corrompido(window, tab)
    local size = tab:get_size()

    local jan = window:get_dimensions()
    local pd = tab:active_pane():get_dimensions()
    if pd.cols > 0 and pd.viewport_rows > 0 then
        local cabem_cols = math.floor(jan.pixel_width / (pd.pixel_width / pd.cols))
        local cabem_rows = math.floor(jan.pixel_height / (pd.pixel_height / pd.viewport_rows))
        if size.cols > cabem_cols or size.rows > cabem_rows then
            return true
        end
    end

    for _, info in ipairs(tab:panes_with_info()) do
        if info.left + info.width > size.cols or info.top + info.height > size.rows then
            return true
        end
    end
    return false
end

-- Resgata a tab atual: mantem o 1o pane e move os demais para tabs proprias,
-- descartando a arvore de splits corrompida sem matar nenhum processo
local function resgatar_panes(window, pane)
    local infos = window:active_tab():panes_with_info()
    if #infos < 2 then
        window:toast_notification('WezTerm', 'Só há um pane nesta tab, nada a resgatar.', nil, 3000)
        return
    end
    for i = 2, #infos do
        infos[i].pane:move_to_new_tab()
    end
    window:toast_notification('WezTerm', (#infos - 1) .. ' pane(s) movido(s) para tabs próprias.', nil, 3000)
end

-- Texto "pane LxA / tab LxA" do pane ativo, para o footer do modo_extender
local function tamanhos_pane_tab(tab)
    local size = tab:get_size()
    for _, info in ipairs(tab:panes_with_info()) do
        if info.is_active then
            return string.format('pane %dx%d / tab %dx%d', info.width, info.height, size.cols, size.rows)
        end
    end
    return string.format('tab %dx%d', size.cols, size.rows)
end

-- Registra posicao e tamanho de cada pane no debug overlay e abre o overlay,
-- para ver qual split esta com tamanho errado quando o layout quebra
local function registrar_layout(window, pane)
    local tab = window:active_tab()
    local size = tab:get_size()
    wezterm.log_info(string.format('=== Layout da tab: %dx%d ===', size.cols, size.rows))

    -- Quantas celulas cabem de fato na janela (aprox.: inclui tab bar e padding),
    -- para comparar com o tamanho que a tab acha que tem
    local ok_dim, err = pcall(function()
        local jan = window:get_dimensions()
        local pd = pane:get_dimensions()
        local cel_w = pd.pixel_width / pd.cols
        local cel_h = pd.pixel_height / pd.viewport_rows
        wezterm.log_info(string.format(
            'janela: %dx%d px, celula ~%.1fx%.1f px, cabem ~%dx%d celulas',
            jan.pixel_width, jan.pixel_height, cel_w, cel_h,
            math.floor(jan.pixel_width / cel_w), math.floor(jan.pixel_height / cel_h)
        ))
    end)
    if not ok_dim then
        wezterm.log_info('janela: nao foi possivel medir (' .. tostring(err) .. ')')
    end
    for _, info in ipairs(tab:panes_with_info()) do
        local estoura = info.left + info.width > size.cols or info.top + info.height > size.rows
        wezterm.log_info(string.format(
            'pane #%d (id %d)%s: left=%d top=%d width=%d height=%d (fim x=%d y=%d)%s',
            info.index, info.pane:pane_id(), info.is_active and ' [ativo]' or '',
            info.left, info.top, info.width, info.height,
            info.left + info.width, info.top + info.height,
            estoura and ' <-- ESTOURA A TAB' or ''
        ))
    end
    -- Sai do modo_extender antes, senao as setas do modo capturam a digitacao no overlay
    window:perform_action(wezterm.action.PopKeyTable, pane)
    window:perform_action(wezterm.action.ShowDebugOverlay, pane)
end

-- bottom para o Ctrl+Alt+M. No macOS e no Linux o WezTerm nao herda o PATH do shell
-- (no macOS fica so /usr/bin:/bin...), entao o btm do Homebrew nao seria achado.
-- O shell de login carrega o PATH completo.
local cmd_btm = { 'btm', '--basic' }
if not is_windows then
    cmd_btm = { os.getenv('SHELL') or '/bin/sh', '-lc', 'exec btm --basic' }
end

-- Atalhos de Teclado (Keybindings)
config.keys = {
    -- Fila de notificacoes de pane
    { key = 'n', mods = 'ALT', action = wezterm.action_callback(function(w) toast.proxima(w) end) },
    { key = 'b', mods = 'ALT', action = wezterm.action_callback(function(w) toast.anterior(w) end) },
    { key = 'd', mods = 'ALT', action = wezterm.action_callback(function(w) toast.dispensar(w) end) },
    { key = 'g', mods = 'ALT', action = wezterm.action_callback(function(w, p) toast.ir_para_pane(w, p) end) },

    -- Splits e panes
    -- Cima / Baixo
    { key = 'UpArrow', mods = 'CTRL|SHIFT', action = wezterm.action.SplitPane { direction = 'Up' } },
    { key = 'DownArrow', mods = 'CTRL|SHIFT', action = wezterm.action.SplitPane { direction = 'Down' } },

    -- Esquerda / Direta
    { key = 'LeftArrow', mods = 'CTRL|SHIFT', action = wezterm.action.SplitPane { direction = 'Left' } },
    { key = 'RightArrow', mods = 'CTRL|SHIFT', action = wezterm.action.SplitPane { direction = 'Right' } },

    -- Fechar pane
    { key = 'q', mods = 'CTRL|SHIFT', action = wezterm.action.CloseCurrentPane { confirm = true } },

    -- Navegação entre os painéis (Alt + Setas)
    { key = 'LeftArrow',  mods = 'ALT', action = wezterm.action.ActivatePaneDirection 'Left' },
    { key = 'RightArrow', mods = 'ALT', action = wezterm.action.ActivatePaneDirection 'Right' },
    { key = 'UpArrow',    mods = 'ALT', action = wezterm.action.ActivatePaneDirection 'Up' },
    { key = 'DownArrow',  mods = 'ALT', action = wezterm.action.ActivatePaneDirection 'Down' },

    -- Tabs
    { key = 't', mods = 'CTRL|SHIFT', action = wezterm.action.SpawnTab 'CurrentPaneDomain' },

    -- Fechar tab
    { key = 'q', mods = 'ALT', action = wezterm.action.CloseCurrentTab { confirm = true } },

    -- Navegação entre tabs
    { key = ']', mods = 'ALT', action = wezterm.action.ActivateTabRelative(1) },
    { key = '[', mods = 'ALT', action = wezterm.action.ActivateTabRelative(-1) },

    -- Workspaces
    { key = 's', mods = 'CTRL|SHIFT', action = wezterm.action.ShowLauncherArgs { flags = 'FUZZY|WORKSPACES' } },

    -- Resgatar layout corrompido da tab atual (Ctrl + Alt + R)
    { key = 'r', mods = 'CTRL|ALT', action = wezterm.action_callback(resgatar_panes) },

    -- Processos, disco e rede numa aba (precisa do bottom no PATH)
    { key = 'm', mods = 'CTRL|ALT', action = wezterm.action.SpawnCommandInNewTab { args = cmd_btm } },

    -- Desativar o fechamento brusco do WezTerm
    { key = 'w', mods = 'CTRL|SHIFT', action = wezterm.action.Nop },

    -- Renomear Workspace atual (Ctrl + Shift + N)
    {
        key = 'n',
        mods = 'CTRL|SHIFT',
        action = wezterm.action.PromptInputLine {
            description = 'Digite o novo nome para o Workspace:',
            action = wezterm.action_callback(function(window, pane, line)
                if line then
                    wezterm.mux.rename_workspace(wezterm.mux.get_active_workspace(), line)
                end
            end),
        }
    },

    -- Aperte Ctrl+Shift+P para entrar no modo Projetos
    {
        key = 'p',
        mods = 'CTRL|SHIFT',
        action = wezterm.action.ActivateKeyTable {
            name = 'modo_projetos',
            one_shot = true,
        },
    },

    -- Atalho para entrar no modo de extensao (Ctrl + Shift + E)
    {
        key = 'e',
        mods = 'CTRL|SHIFT',
        action = wezterm.action.ActivateKeyTable {
            name = 'modo_extender',
            one_shot = false, -- Aceita varios comandos, só finaliza ao apertar esc
        },
    },

    -- Atalho para entrar no modo de arte (Ctrl + Shift + A)
    {
        key = 'a',
        mods = 'CTRL|SHIFT',
        action = wezterm.action.ActivateKeyTable {
            name = 'modo_arte',
            one_shot = true,
        },
    },
}

-- Um programa no pane pede atencao emitindo a user var pane_alerta com o ID do pane
-- no servidor (WEZTERM_PANE). Comandos prontos no topo de scripts/toast.lua.
wezterm.on('user-var-changed', function(window, pane, name, value)
    if name == 'pane_alerta' then
        toast.enfileirar_pane(window, pane, 'Aguardando resposta', 'aviso', value)
    end
end)

-- Rodape atualiza a cada 250 ms (padrao 1 s), para a fila aparecer sem atraso
config.status_update_interval = 250

-- Icones do footer (Nerd Font, ja embutida no WezTerm). Ficam como escapes \u{...}
-- para nenhum editor ou ferramenta trocar o glifo por espaco sem ninguem ver.
local ICONE = {
    workspace  = '\u{F489}',  -- terminal
    relogio    = '\u{F0150}', -- relogio
    calendario = '\u{F073}',  -- calendario
    aviso      = '\u{26A0}',  -- triangulo de aviso
    projetos   = '\u{F06A9}', -- robo
    extender   = '\u{F0A68}', -- setas de redimensionar
    arte       = '\u{F03EB}', -- lapis
    teclado    = '\u{F030C}', -- teclado
}

-- CRIACAO DE UM FOOTER COM RELOGIO E INDICADOR DE MODO
wezterm.on('update-status', function(window, pane)
    toast.sincronizar()
    local workspace = window:active_workspace()
    local date = wezterm.strftime('%d/%m')
    local time = wezterm.strftime('%H:%M')

    -- Avisa se a tab ativa tem layout corrompido (pcall: nunca quebra o footer)
    local aviso = ''
    local ok, corrompido = pcall(layout_corrompido, window, window:active_tab())
    if ok and corrompido then
        aviso = ' ' .. ICONE.aviso .. ' LAYOUT (Ctrl+Alt+R) |'
    end

    local uso = metricas.formatar()

    -- Captura a Key Table (Modo) ativa no momento
    local modo_ativo = window:active_key_table()
    local texto_modo = ''

    -- Se houver um modo ativo, definimos o texto e mudamos a cor do footer
    if modo_ativo then
        -- Traduz o nome técnico para um texto amigável
        if modo_ativo == 'modo_projetos' then
            texto_modo = ' ' .. ICONE.projetos .. ' MODO PROJETOS |'
        elseif modo_ativo == 'modo_extender' then
            texto_modo = ' ' .. ICONE.extender .. ' MODO EXTENDER |'
            local ok_tam, tamanhos = pcall(tamanhos_pane_tab, window:active_tab())
            if ok_tam then
                texto_modo = texto_modo .. ' ' .. tamanhos .. ' |'
            end
        elseif modo_ativo == 'modo_arte' then
            texto_modo = ' ' .. ICONE.arte .. ' MODO ARTE |'
        else
            texto_modo = ' ' .. ICONE.teclado .. '  MODO ' .. string.upper(modo_ativo) .. ' |'
        end

        -- Renderiza com o Modo Ativo em destaque (Amarelo Tokyo Night)
        window:set_right_status((toast.formatar() or '') .. wezterm.format({
            { Background = { Color = '#1a1b26' } },
            { Foreground = { Color = '#f7768e' } },
            { Text = aviso },
            { Foreground = { Color = '#e0af68' } }, -- Amarelo para chamar atenção
            { Text = texto_modo },
        }) .. uso .. wezterm.format({
            { Background = { Color = '#1a1b26' } },
            { Foreground = { Color = '#7aa2f7' } }, -- Volta para o Azul normal
            { Text = ' ' .. ICONE.workspace .. ' ' .. workspace .. ' | ' .. ICONE.relogio .. ' ' .. time .. ' | ' .. ICONE.calendario .. ' ' .. date .. ' |' },
        }))
    else
        -- Renderiza o padrão - workspace - relogio
        window:set_right_status((toast.formatar() or '') .. wezterm.format({
            { Background = { Color = '#1a1b26' } },
            { Foreground = { Color = '#f7768e' } },
            { Text = aviso },
        }) .. uso .. wezterm.format({
            { Background = { Color = '#1a1b26' } },
            { Foreground = { Color = '#7aa2f7' } },
            { Text = ' ' .. ICONE.workspace .. ' ' .. workspace .. ' | ' .. ICONE.relogio .. ' ' .. time .. ' | ' .. ICONE.calendario .. ' ' .. date .. ' |' },
        }))
    end

end)

-- FEEDBACK VISUAL AO RECARREGAR TERMINAL
wezterm.on('window-config-reloaded', function(window, pane)
  window:toast_notification('WezTerm', 'Configuração recarregada com sucesso!', nil, 3000)
end)

-- Monta o comando que limpa a tela, esconde o cursor, roda `corpo`,
-- espera uma tecla e restaura a tela. PowerShell no Windows; sh/bash/zsh nos demais.
local function comando_tela_cheia(corpo)
    if is_windows then
        return '[Console]::CursorVisible = $false; Clear-Host; ' .. corpo .. '; [void]$Host.UI.RawUI.ReadKey("NoEcho,IncludeKeyDown"); Clear-Host; [Console]::CursorVisible = $true\r'
    end
    -- `read -k1` e do zsh; se falhar (bash), cai no `read -n1`
    return 'tput civis; clear; ' .. corpo .. '; read -rs -k1 2>/dev/null || read -rsn1; clear; tput cnorm\r'
end

local CORES_ANSI = { Black = 30, Red = 31, Green = 32, Yellow = 33, Blue = 34, Magenta = 35, Cyan = 36, White = 37 }

-- Função para encapsular as artes ASCII com os comandos do shell
-- `linhas` e uma lista de strings, uma por linha da arte
local function criar_placeholder_arte(linhas, cor)
    -- Se nenhuma cor for passada, usa Cyan como padrão
    cor = cor or "Cyan"

    local partes = {}
    for _, linha in ipairs(linhas) do
        if is_windows then
            table.insert(partes, "'" .. linha:gsub("'", "''") .. "'")
        else
            table.insert(partes, "'" .. linha:gsub("'", "'\\''") .. "'")
        end
    end

    local corpo
    if is_windows then
        corpo = 'Write-Host (' .. table.concat(partes, ', ') .. ' -join "`n") -ForegroundColor ' .. cor
    else
        corpo = string.format("printf '\\033[%dm'; printf '%%s\\n' %s; printf '\\033[0m'",
            CORES_ANSI[cor] or 36, table.concat(partes, ' '))
    end

    return wezterm.action.SendString(comando_tela_cheia(corpo))
end

-- Função para rodar GIFs via CHAFA (precisa do chafa no PATH)
local function criar_placeholder_chafa(caminho_arquivo)
    return wezterm.action_callback(function(window, pane)

        -- Captura o tamanho do painel em "letras" (colunas e linhas)
        local dimensoes = pane:get_dimensions()
        local colunas = dimensoes.cols
        local linhas = dimensoes.viewport_rows - 2

        local cmd_chafa = 'chafa -f symbols -s ' .. colunas .. 'x' .. linhas .. ' "' .. caminho_arquivo .. '"'

        pane:send_text(comando_tela_cheia(cmd_chafa))

    end)
end

-- DEFINIÇÃO DO MODOS
config.key_tables = {
    modo_projetos = {
        -- Os atalhos de projeto de cada PC sao adicionados pelo local.lua

        -- Se apertar 'Esc', cancela o modo projetos e não faz nada
        { key = 'Escape', action = 'PopKeyTable' },
    },
    modo_extender = {
        -- Setas para redimensionar em incrementos de 2-3 colunas/linhas, par e impar para combinacoes diferentes
        { key = 'LeftArrow', action = wezterm.action.AdjustPaneSize { 'Left', 2 } },
        { key = 'RightArrow', action = wezterm.action.AdjustPaneSize { 'Right', 3 } },
        { key = 'UpArrow', action = wezterm.action.AdjustPaneSize { 'Up', 2 } },
        { key = 'DownArrow', action = wezterm.action.AdjustPaneSize { 'Down', 3 } },

        -- i: registra posicao/tamanho de todos os panes e abre o debug overlay
        { key = 'i', action = wezterm.action_callback(registrar_layout) },

        -- Esc para sair
        { key = 'Escape', action = 'PopKeyTable' },
    },
    modo_arte = {
        -- Cada letra se refere a uma ascii art
        -- Gatinho (c)
        {
            key = 'c',
            action = criar_placeholder_arte({ ' /\\_/\\', '( o.o )', ' > ^ <', '/|   |\\ ' })
        },

        {
            key = 'd',
            action = criar_placeholder_chafa(asset('Puppy-Spinning-Hat-GIF.gif'))
        },

        -- Esc para sair do modo de arte sem desenhar nada
        { key = 'Escape', action = 'PopKeyTable' },
    },
}

-- MUX CONFIGS:
-- Shells vivem num mux server; a GUI e so um cliente. Se a GUI travar,
-- mate e abra de novo: abas, panes, workspaces e processos sobrevivem.
-- socket_path explicito (mux_socket, no topo): no Windows e o caminho padrao de sempre.
config.unix_domains = { { name = 'main', socket_path = mux_socket } }
config.default_gui_startup_args = { 'connect', 'main' }

-- CONFIG LOCAL DESTE PC
-- local.lua (opcional) fica na mesma pasta e retorna function(config): recebe a
-- config ja montada e acrescenta o que e so deste PC (projetos, caminhos, etc.).
-- O repositorio guarda um por PC em hosts/<nome-do-pc>/local.lua.
local caminho_local = wezterm.config_dir .. '/local.lua'
if existe(caminho_local) then
    wezterm.add_to_config_reload_watch_list(caminho_local)
    local aplicar_local = dofile(caminho_local)
    if type(aplicar_local) == 'function' then
        aplicar_local(config)
    else
        wezterm.log_error('local.lua deve retornar uma funcao (recebe config), ignorado')
    end
end

return config
