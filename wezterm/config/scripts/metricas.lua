-- CPU e RAM no rodape.
--
-- Quem mede e o coletor (wezterm/coletor no repo), instalado com `cargo install`. Ele grava
-- um JSON a cada 2 s; aqui so se le o arquivo. Se o arquivo ficou velho, o rodape inicia o
-- coletor, que garante instancia unica e encerra sozinho quando a GUI fecha.
local wezterm = require 'wezterm'
local M = {}

local VALIDADE = 10 -- segundos: leitura mais velha que isso nao aparece
local ESPERA = 10   -- segundos entre tentativas de iniciar o coletor

local CORES = { normal = '#7aa2f7', atencao = '#e0af68', critico = '#f7768e' }

local ext = wezterm.target_triple:find('windows') and '.exe' or ''
local binario = wezterm.home_dir .. '/.cargo/bin/wezterm-metricas' .. ext
-- Fica FORA da pasta da config: o WezTerm recarrega a config a cada arquivo criado ou
-- alterado nela. A pasta abaixo e a do socket do mux.
M.ARQUIVO = wezterm.home_dir .. '/.local/share/wezterm/metricas.json'
local ultima_tentativa = 0

local function nivel(porcento)
    if porcento >= 90 then return 'critico' end
    if porcento >= 80 then return 'atencao' end
    return 'normal'
end

local function gb(bytes)
    return (string.format('%.1f', bytes / (1024 * 1024 * 1024)):gsub('%.', ','))
end

-- Texto do arquivo + hora atual -> { cpu = {texto, nivel}, ram = {texto, nivel} },
-- ou nil se nao ha leitura valida e recente
function M.avaliar(texto, agora)
    if not texto or texto == '' then return nil end
    local ok, d = pcall(wezterm.json_parse, texto)
    if not ok or type(d) ~= 'table' then return nil end
    local cpu, usada = tonumber(d.cpu), tonumber(d.ram_usada)
    local total, em = tonumber(d.ram_total), tonumber(d.em)
    if not (cpu and usada and total and em) or total <= 0 then return nil end
    if agora - em > VALIDADE then return nil end
    return {
        cpu = { texto = string.format('CPU %.0f%%', cpu), nivel = nivel(cpu) },
        ram = { texto = 'RAM ' .. gb(usada) .. '/' .. gb(total) .. ' GB', nivel = nivel(usada * 100 / total) },
    }
end

local function ler()
    local fh = io.open(M.ARQUIVO, 'r')
    if not fh then return nil end
    local texto = fh:read('*a')
    fh:close()
    return texto
end

local function iniciar_coletor(agora)
    if agora - ultima_tentativa < ESPERA then return end
    ultima_tentativa = agora
    local fh = io.open(binario, 'rb')
    if not fh then return end -- coletor nao instalado: o rodape fica sem os numeros
    fh:close()
    wezterm.background_child_process { binario, M.ARQUIVO }
end

-- Trecho pronto para o rodape ('' quando nao ha leitura)
function M.formatar()
    local agora = os.time()
    local r = M.avaliar(ler(), agora)
    if not r then
        iniciar_coletor(agora)
        return ''
    end
    return wezterm.format({
        { Background = { Color = '#1a1b26' } },
        { Foreground = { Color = CORES[r.cpu.nivel] } },
        { Text = ' ' .. r.cpu.texto },
        { Foreground = { Color = CORES.normal } },
        { Text = ' |' },
        { Foreground = { Color = CORES[r.ram.nivel] } },
        { Text = ' ' .. r.ram.texto },
        { Foreground = { Color = CORES.normal } },
        { Text = ' |' },
    })
end

return M
