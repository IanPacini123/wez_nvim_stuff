-- Fila de notificacoes de pane, exibida na barra de status.
--
-- 1) Toast simples (mostrar): aparece por alguns segundos e some sozinho. Usado para erros.
-- 2) Fila de notificacoes de pane (enfileirar_pane): cada item aponta para um pane do
--    mux server e so sai da fila com dismiss (Alt+D) ou quando o pane e fechado.
--
-- Um programa no pane entra na fila emitindo a user var `pane_alerta` com o ID do pane
-- no servidor (variavel WEZTERM_PANE do shell), em base64:
--   PowerShell: $e=[char]27; $b=[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($env:WEZTERM_PANE)); Write-Host -NoNewline "$e]1337;SetUserVar=pane_alerta=$b$([char]7)"
--   sh/bash/zsh: printf '\033]1337;SetUserVar=pane_alerta=%s\007' "$(printf %s "$WEZTERM_PANE" | base64)"
--
-- Identidade: o ID do pane NO SERVIDOR. Ele nao muda quando a GUI reinicia, ao contrario
-- do ID local da GUI. O Lua da GUI so enxerga IDs locais, entao tudo que depende do
-- servidor passa por `wezterm cli`:
--   list                         -> existencia, workspace, tab e titulo do pane
--   activate-tab / activate-pane -> foco
-- A fila fica num arquivo JSON, entao tambem sobrevive a reinicio da GUI.
local wezterm = require 'wezterm'
local M = {}

local is_windows = wezterm.target_triple:find('windows') ~= nil
local arquivo = nil
local socket = nil
local TTL = 5 -- segundos entre consultas ao servidor (cada consulta bloqueia a GUI um instante)
local cache = { t = 0, mapa = nil }

local CORES = {
    info = { fundo = '#7aa2f7', texto = '#1a1b26' },
    ok   = { fundo = '#9ece6a', texto = '#1a1b26' },
    aviso = { fundo = '#e0af68', texto = '#1a1b26' },
    erro = { fundo = '#f7768e', texto = '#1a1b26' },
}

-- caminho: arquivo da fila. sock: socket do mux server (o mesmo do unix_domains).
-- O socket e passado EXPLICITO ao `wezterm cli` porque a GUI pode ter herdado
-- WEZTERM_UNIX_SOCKET de outro mux (ex.: aberta de dentro de um pane do mux principal).
function M.configurar(caminho, sock)
    arquivo = caminho
    socket = sock
    if socket and is_windows then socket = socket:gsub('/', '\\') end
end

local function chave(n)
    return tostring(math.floor(tonumber(n) or -1))
end

------------------------------------------------------------------ persistencia

-- Le o arquivo. Devolve { itens = {...}, cursor = n } (tabelas Lua comuns).
local function ler()
    local vazio = { itens = {}, cursor = 1 }
    if not arquivo then return vazio end
    local fh = io.open(arquivo, 'r')
    if not fh then return vazio end
    local txt = fh:read('*a')
    fh:close()
    if not txt or txt == '' then return vazio end
    local ok, dados = pcall(wezterm.json_parse, txt)
    if not ok or type(dados) ~= 'table' or type(dados.itens) ~= 'table' then
        return vazio
    end
    local itens = {}
    for i = 1, #dados.itens do
        local it = dados.itens[i]
        -- ignora itens do formato antigo (sem server_id)
        if it.server_id ~= nil then
            itens[#itens + 1] = { server_id = it.server_id, mensagem = it.mensagem, tipo = it.tipo }
        end
    end
    return { itens = itens, cursor = tonumber(dados.cursor) or 1 }
end

local function gravar(estado)
    if not arquivo then return end
    local n = #estado.itens
    estado.cursor = (n == 0) and 1 or math.max(1, math.min(estado.cursor, n))
    local fh = io.open(arquivo, 'w')
    if not fh then
        wezterm.log_error('toast: nao foi possivel gravar ' .. arquivo)
        return
    end
    fh:write(wezterm.json_encode(estado))
    fh:close()
end

local function atualizar_status(window)
    if window then window:set_right_status(M.formatar() or '') end
end

------------------------------------------------------------------ toast simples

function M.mostrar(window, texto, segundos, tipo)
    wezterm.GLOBAL.toast = {
        texto = texto,
        tipo = CORES[tipo] and tipo or 'info',
        ate = os.time() + (segundos or 3),
    }
    atualizar_status(window)
end

------------------------------------------------------------------ servidor (wezterm cli)

-- Roda varios `wezterm cli <args>` numa chamada so (um unico processo de shell),
-- apontando para o socket configurado: comandos = { {'list',...}, {'activate-pane',...} }.
-- Os comandos rodam em sequencia e a chamada para no primeiro que falhar.
-- Devolve (sucesso, stdout, stderr).
-- O shell existe so para passar WEZTERM_UNIX_SOCKET ao filho: run_child_process nao aceita env.
-- Os argumentos sao so IDs e flags fixas, entao nao precisam de escape.
local function cli_varios(comandos)
    local partes = {}
    for _, args in ipairs(comandos) do
        partes[#partes + 1] = 'wezterm cli ' .. table.concat(args, ' ')
    end
    local linha = table.concat(partes, ' && ')
    local cmd
    if is_windows then
        if socket then linha = 'set WEZTERM_UNIX_SOCKET=' .. socket .. '&& ' .. linha end
        cmd = { 'cmd.exe', '/c', linha }
    else
        -- NAO TESTADO no Linux/macOS
        if socket then linha = "export WEZTERM_UNIX_SOCKET='" .. socket .. "'; " .. linha end
        cmd = { 'sh', '-c', linha }
    end
    local ok, sucesso, stdout, stderr = pcall(wezterm.run_child_process, cmd)
    if not ok then return false, '', tostring(sucesso) end
    return sucesso, stdout or '', stderr or ''
end

local function cli(args)
    return cli_varios({ args })
end

-- Consulta o servidor: mapa[chave(pane_id)] = { workspace, tab_id, title, tab_title }.
-- Devolve nil se o servidor nao respondeu (nesse caso NADA e podado).
local function listar(forcar)
    if not forcar and cache.mapa and os.time() - cache.t < TTL then return cache.mapa end
    local ok, out = cli({ 'list', '--format', 'json' })
    if not ok then return nil end
    local okp, dados = pcall(wezterm.json_parse, out)
    if not okp or type(dados) ~= 'table' then return nil end
    local mapa = {}
    for i = 1, #dados do
        local d = dados[i]
        mapa[chave(d.pane_id)] = {
            workspace = d.workspace, tab_id = d.tab_id,
            title = d.title, tab_title = d.tab_title,
        }
    end
    cache = { t = os.time(), mapa = mapa }
    return mapa
end

-- Chamar a cada update-status. Com a fila vazia nao consulta o servidor.
-- Remove da fila os panes que o servidor nao lista mais (fechados de verdade).
function M.sincronizar()
    local estado = ler()
    if #estado.itens == 0 then return end
    local mapa = listar(false)
    if not mapa then return end
    local novos = {}
    for _, item in ipairs(estado.itens) do
        if mapa[chave(item.server_id)] then novos[#novos + 1] = item end
    end
    if #novos ~= #estado.itens then
        estado.itens = novos
        gravar(estado)
    end
end

------------------------------------------------------------------ fila de panes

-- valor: ID do pane no servidor, vindo da user var (o shell manda $env:WEZTERM_PANE).
-- Entra no fim da fila. O mesmo pane nao entra duas vezes.
function M.enfileirar_pane(window, pane, mensagem, tipo, valor)
    local sid = tonumber(valor)
    if not sid then
        M.mostrar(window, 'Notificacao ignorada: sem ID do pane no servidor', 4, 'erro')
        return
    end
    local estado = ler()
    for _, item in ipairs(estado.itens) do
        if chave(item.server_id) == chave(sid) then return end
    end
    table.insert(estado.itens, {
        server_id = sid,
        mensagem = mensagem,
        tipo = CORES[tipo] and tipo or 'aviso',
    })
    gravar(estado)
    cache.t = 0 -- forca consultar o servidor no proximo ciclo (para o rotulo)
    atualizar_status(window)
end

-- Alt+n: proxima da fila (circular)
function M.proxima(window)
    local estado = ler()
    if #estado.itens == 0 then return end
    estado.cursor = estado.cursor % #estado.itens + 1
    gravar(estado)
    atualizar_status(window)
end

-- Alt+b: anterior da fila (circular)
function M.anterior(window)
    local estado = ler()
    if #estado.itens == 0 then return end
    estado.cursor = (estado.cursor - 2) % #estado.itens + 1
    gravar(estado)
    atualizar_status(window)
end

-- Alt+d: remove a notificacao exibida. A proxima ocupa o lugar dela.
function M.dispensar(window)
    local estado = ler()
    if #estado.itens == 0 then return end
    table.remove(estado.itens, estado.cursor)
    gravar(estado)
    atualizar_status(window)
end

-- Alt+g: foca o pane da notificacao exibida. NAO remove da fila.
-- Caminho rapido: usa o cache do `list` (ja mantido pelo update-status) e foca com UM
-- processo so. Se o cache estiver velho (pane mudou de tab/workspace ou foi fechado),
-- o foco falha ou o pane some do cache; so entao consulta o servidor de novo e repete.
function M.ir_para_pane(window, pane_atual, refeito)
    local estado = ler()
    local item = estado.itens[estado.cursor]
    if not item then return end

    local mapa = listar(refeito == true)
    if not mapa then
        M.mostrar(window, 'Mux server inacessivel (wezterm cli falhou)', 4, 'erro')
        return
    end
    local info = mapa[chave(item.server_id)]
    if not info then
        if not refeito then return M.ir_para_pane(window, pane_atual, true) end
        M.dispensar(window)
        M.mostrar(window, 'O pane da notificacao foi fechado e saiu da fila', 4, 'aviso')
        return
    end

    local ok, _, err = cli_varios({
        { 'activate-tab', '--tab-id', chave(info.tab_id) },
        { 'activate-pane', '--pane-id', chave(item.server_id) },
    })
    if not ok then
        if not refeito then return M.ir_para_pane(window, pane_atual, true) end
        M.mostrar(window, 'Falha ao focar o pane: ' .. tostring(err):sub(1, 60), 4, 'erro')
        return
    end
    -- A troca de workspace e do Lua (o `cli` nao faz). Depois do foco no servidor.
    if info.workspace ~= window:active_workspace() then
        window:perform_action(wezterm.action.SwitchToWorkspace { name = info.workspace }, pane_atual)
    end
end

------------------------------------------------------------------ exibicao

local function chip(c, texto)
    return wezterm.format({
        { Background = { Color = c.fundo } },
        { Foreground = { Color = c.texto } },
        { Attribute = { Intensity = 'Bold' } },
        { Text = texto },
    })
end

-- Rotulo do pane a partir do ultimo resultado do servidor (nunca consulta: roda a cada tick)
local function rotulo(item)
    local info = cache.mapa and cache.mapa[chave(item.server_id)]
    if not info then return 'pane ' .. chave(item.server_id) end
    local nome = (info.tab_title and info.tab_title ~= '') and info.tab_title or (info.title or '')
    return string.format('%s / %s (pane %s)', tostring(info.workspace), nome, chave(item.server_id))
end

-- Devolve o texto formatado para a barra de status, ou nil se nao ha nada a mostrar.
-- Toast simples ativo tem prioridade; senao mostra o item atual da fila.
function M.formatar()
    local t = wezterm.GLOBAL.toast
    if t then
        if os.time() >= t.ate then
            wezterm.GLOBAL.toast = nil
        else
            return chip(CORES[t.tipo], '  ' .. t.texto .. '  ')
        end
    end

    local estado = ler()
    local item = estado.itens[estado.cursor]
    if not item then return nil end
    local texto = string.format(' 󰂚 %d/%d  %s em %s  [Alt+G ir · Alt+D dispensar] ',
        estado.cursor, #estado.itens, item.mensagem, rotulo(item))
    return chip(CORES[item.tipo], texto)
end

return M
