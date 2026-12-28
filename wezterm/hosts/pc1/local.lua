-- Config local do PC pc1 (trabalho).
-- Carregado pelo wezterm.lua global; recebe a config ja montada.
local wezterm = require 'wezterm'

local dev = wezterm.home_dir .. '/dev'

wezterm.on('abrir-projeto-gips', function(window, pane)
    local pasta_raiz = dev .. '/gips'
    local pasta_front = dev .. '/gips/frontend'
    local pasta_infra = dev .. '/gips/infra/local-dev'

    local mux = wezterm.mux
    mux.rename_workspace(mux.get_active_workspace(), 'Projeto-GIPS')

    local aba_git = window:active_tab()
    local pane_git = window:active_pane()
    aba_git:set_title('GIPS - Git')
    pane_git:send_text('cd "' .. pasta_raiz .. '"\r\nClear-Host\r\n')

    local pane_front = pane_git:split {
        direction = 'Right',
        size = 0.5,
        cwd = pasta_front
    }
    -- Este comando tenta matar qualquer coisa na porta 4200 antes de rodar o start
    pane_front:send_text('Get-Process -Id (Get-NetTCPConnection -LocalPort 4200).OwningProcess -ErrorAction SilentlyContinue | Stop-Process -Force\r\n')
    pane_front:send_text('npm start\r\n')

    local pane_infra = pane_front:split {
        direction = 'Bottom',
        size = 0.5,
        cwd = pasta_infra
    }
    pane_infra:send_text('docker-compose up -d\r\n')

    aba_git:activate()
end)

wezterm.on('abrir-projeto-scraping-dts', function (window, pane)
    local pasta_raiz = dev .. '/python/SCRAPING_DATASUS'

    local mux = wezterm.mux
    mux.rename_workspace(mux.get_active_workspace(), 'Projeto-SCRAPING-DTS')

    local mux_window = window:mux_window()

    -- ================================================================

    local aba_scraping_dts = window:active_tab()
    local pane_top = window:active_pane()
    aba_scraping_dts:set_title('Scraping_DTS = Scrapers')

    pane_top:send_text('cd "' .. pasta_raiz .. '"\r\nClear-Host\r\n')
    pane_top:send_text('.venv/scripts/activate\r\n')

    local pane_bottom = pane_top:split {
        direction = 'Bottom',
        size = 0.5,
        cwd = pasta_raiz
    }
    pane_bottom:send_text('.venv/scripts/activate\r\n')


    -- ================================================================

    local aba_config, pane_config, _ = mux_window:spawn_tab {
        cwd = pasta_raiz
    }

    aba_config:set_title('Scraping_DTS - Config/Utils')

    local pane_utils = pane_config:split {
        direction = 'Bottom',
        size = 0.5,
        cwd = pasta_raiz
    }
    pane_utils:send_text('.venv/scripts/activate\r\n')

    -- ================================================================

    aba_scraping_dts:activate()
end)

return function(config)
    local projetos = config.key_tables.modo_projetos
    -- Se apertar 'g', emite o evento para abrir o projeto GIPS
    table.insert(projetos, { key = 'g', action = wezterm.action.EmitEvent 'abrir-projeto-gips' })
    -- Se apertar 'd', emite o evento para abrir o projeto Scraping_Datasus
    table.insert(projetos, { key = 'd', action = wezterm.action.EmitEvent 'abrir-projeto-scraping-dts' })
end
