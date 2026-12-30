-- Roda dentro do WezTerm (nao ha Lua avulso): veja test_metricas.py.
-- Carrega scripts/metricas.lua, confere o resultado e grava 'ok' ou o erro em METRICAS_SAIDA.
local wezterm = require 'wezterm'

local function testar()
    package.path = os.getenv('METRICAS_SCRIPTS') .. '/?.lua;' .. package.path
    local metricas = require 'metricas'
    local GB = 1024 * 1024 * 1024

    -- O WezTerm recarrega a config a cada arquivo alterado na pasta dela
    local esperado = wezterm.home_dir .. '/.local/share/wezterm/metricas.json'
    assert(metricas.ARQUIVO == esperado, 'arquivo deve ficar fora da pasta da config')

    local function json(cpu, usada, em)
        return string.format('{"cpu":%s,"ram_usada":%d,"ram_total":%d,"em":%d}', cpu, usada * GB, 100 * GB, em)
    end

    local r = assert(metricas.avaliar(json('23.4', 50, 1000), 1001), 'leitura recente deve aparecer')
    assert(r.cpu.texto == 'CPU 23%', r.cpu.texto)
    assert(r.ram.texto == 'RAM 50,0/100,0 GB', r.ram.texto)
    assert(r.cpu.nivel == 'normal' and r.ram.nivel == 'normal', 'abaixo de 80% e normal')

    r = metricas.avaliar(json('80.0', 79, 1000), 1000)
    assert(r.cpu.nivel == 'atencao' and r.ram.nivel == 'normal', '80% ja e atencao')
    r = metricas.avaliar(json('89.0', 90, 1000), 1000)
    assert(r.cpu.nivel == 'atencao' and r.ram.nivel == 'critico', '90% ja e critico')

    assert(metricas.avaliar(json('1.0', 1, 1000), 1011) == nil, 'leitura velha nao aparece')
    assert(metricas.avaliar('', 1000) == nil, 'arquivo vazio')
    assert(metricas.avaliar('{"cpu":', 1000) == nil, 'arquivo pela metade')
    assert(metricas.avaliar('{}', 1000) == nil, 'campos ausentes')
    assert(metricas.avaliar(nil, 1000) == nil, 'sem arquivo')
end

local ok, erro = pcall(testar)
local saida = assert(io.open(os.getenv('METRICAS_SAIDA'), 'w'))
saida:write(ok and 'ok' or tostring(erro))
saida:close()

return {}
