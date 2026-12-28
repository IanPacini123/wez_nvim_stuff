-- =====================================================================
-- 1. BOOTSTRAP DO LAZY.NVIM (Baixa o gerenciador automaticamente)
-- =====================================================================
local lazypath = vim.fn.stdpath("data") .. "/lazy/lazy.nvim"
if not vim.loop.fs_stat(lazypath) then
  vim.fn.system({
    "git",
    "clone",
    "--filter=blob:none",
    "https://github.com/folke/lazy.nvim.git",
    "--branch=stable", -- Pega a última versão estável
    lazypath,
  })
end
vim.opt.rtp:prepend(lazypath)

-- =====================================================================
-- 2. LISTA DE PLUGINS
-- =====================================================================
require("lazy").setup({

  -- Neoscroll
  {
    "karb94/neoscroll.nvim",
    config = function()
      -- O 'require' só roda DEPOIS que o Lazy garantir que o plugin foi baixado
      require('neoscroll').setup({
        -- Configurações padrão do neoscroll
        mappings = {'<C-u>', '<C-d>', '<C-b>', '<C-f>', '<C-y>', '<C-e>', 'zt', 'zz', 'zb'},
        hide_cursor = true,          -- Esconde o cursor enquanto rola
        stop_eof = true,             -- Para de rolar no fim do arquivo
        respect_scrolloff = false,   -- Respeita a margem do cursor
        cursor_scrolls_alone = true, -- Cursor acompanha a tela
      })
    end
  },
  -- NvimTree
  {
      "nvim-tree/nvim-tree.lua",
      version = "*",
      dependencies = { "nvim-tree/nvim-web-devicons" },
      config = function()
          require("nvim-tree").setup {
              -- Atualiza a árvore sozinha, ignorando pastas temporárias e de build
              filesystem_watchers = {
                  enable = true,
                  ignore_dirs = (function()
                      local dirs = { "/node_modules", "/target", "/build" }
                      -- Pasta temporaria do sistema (TEMP no Windows, TMPDIR no macOS/Linux),
                      -- com barras normais porque as entradas sao regex do vim
                      local tmp = vim.env.TEMP or vim.env.TMPDIR
                      if tmp and tmp ~= "" then
                          table.insert(dirs, vim.fs.normalize(tmp))
                      end
                      return dirs
                  end)(),
              },
              -- Mostrar arquivos ocultos e ignorados pelo git por padrão
              filters = {
                  dotfiles = false,
                  git_ignored = false,
              },
          }
      end,
  },

    -- Buscador universal (Telescope)
  {
      'nvim-telescope/telescope.nvim',
      branch = 'master', -- Pegando a versão mais recente para ter compatibilidade com o Treesitter novo
      dependencies = { 'nvim-lua/plenary.nvim' }
  }, 
    -- LSP, Autocomplete e Mason
  { "williamboman/mason.nvim" },
  { "williamboman/mason-lspconfig.nvim" },
  { "neovim/nvim-lspconfig" },
  { "hrsh7th/nvim-cmp" },
  { "hrsh7th/cmp-nvim-lsp" },
  { "L3MON4D3/LuaSnip", -- Motor de snippets
    dependencies = { "rafamadriz/friendly-snippets" }, -- Biblioteca de snippets 
    config = function()
        require("luasnip.loaders.from_vscode").lazy_load()
    end
  },
  { "saadparwaiz1/cmp_luasnip" },

  -- Plugin para Peek Definition ( Jnaleas Flutuantes )
  {
      "rmagatti/goto-preview",
      config = function()
          require('goto-preview').setup {
              default_mappings = true,
              opacity = 15,
          }
      end
  },

-- Treesitter (branch main: o setup so aceita install_dir; instalacao e realce ficam aqui)
  {
      "nvim-treesitter/nvim-treesitter",
      branch = "main",
      lazy = false, -- o plugin nao suporta carregamento tardio
      build = ":TSUpdate",
      config = function()
          local linguagens = { "markdown", "markdown_inline", "html", "angular" }

          -- Instala os parsers que faltarem. Precisa da tree-sitter CLI e de um compilador C no PATH.
          -- No Windows tem que ser o .exe: o tree-sitter.cmd do npm o Neovim nao consegue executar
          local instalados = require("nvim-treesitter").get_installed()
          local faltando = vim.tbl_filter(function(l) return not vim.list_contains(instalados, l) end, linguagens)
          if #faltando > 0 then
              local cli = vim.fn.has("win32") == 1 and "tree-sitter.exe" or "tree-sitter"
              if vim.fn.executable(cli) == 1 then
                  require("nvim-treesitter").install(faltando)
              else
                  vim.notify("Treesitter sem parser para " .. table.concat(faltando, ", ")
                      .. ": instale a tree-sitter CLI (" .. cli .. " no PATH)", vim.log.levels.WARN)
              end
          end

          -- Liga o realce do Treesitter nos tipos de arquivo dessas linguagens
          -- (o plugin mapeia angular -> htmlangular)
          vim.api.nvim_create_autocmd("FileType", {
              callback = function(ev)
                  local lang = vim.treesitter.language.get_lang(ev.match)
                  if lang and vim.list_contains(linguagens, lang) then
                      pcall(vim.treesitter.start, ev.buf, lang) -- sem parser instalado, segue sem realce
                  end
              end,
          })
      end,
  },

  -- Visualizador gráfico de Markdown (Totalmente separado)
  {
      'MeanderingProgrammer/render-markdown.nvim',
      ft = { "markdown" }, -- Só roda quando abrir arquivo .md
      -- Removi a linha de 'dependencies' para ele não forçar o Treesitter a quebrar
      config = function()
          require('render-markdown').setup({
              enabled = false, 
          })
      end,
  },
})

-- =====================================================================
-- 3. CONFIGURACOES PROPRIAS
-- =====================================================================
--
-- Configuração de Indentação (4 espaços)
vim.opt.tabstop = 4      -- Tamanho visual de um caractere TAB
vim.opt.softtabstop = 4  -- Quantidade de espaços inseridos ao apertar TAB
vim.opt.shiftwidth = 4   -- Tamanho da indentação automática (ex: recuo após abrir chaves)
vim.opt.expandtab = true -- Transforma o caractere TAB em espaços reais (altamente recomendado)
vim.opt.scrolloff = 8    -- Mantém 8 linhas de margem ao redor do cursor enquanto você se move

vim.opt.clipboard = "unnamedplus" -- Sincroniza o Neovim com o Ctrl+C / Ctrl+V do Windows

-- Mostra os números das linhas na margem esquerda
vim.opt.number = true
-- Mostra o número relativo da linha atual
vim.opt.relativenumber = true

-- Força o fundo do Neovim a ser transparente para mostrar o terminal
vim.api.nvim_set_hl(0, "Normal", { bg = "none" })
vim.api.nvim_set_hl(0, "NormalFloat", { bg = "none" })
vim.api.nvim_set_hl(0, "EndOfBuffer", { bg = "none" })

-- Garantir o uso do python e nao buscar do microsoft store
vim.g.loaded_perl_provider = 0
vim.g.loaded_ruby_provider = 0
vim.g.loaded_python3_provider = 0

-- =====================================================================
-- 4. MAPEAMENTOS DE TECLADO
-- =====================================================================

-- Atalhos do NvimTree
vim.keymap.set('n', '<C-n>', ':NvimTreeToggle<CR>', { desc = 'Abrir/Fechar árvore de arquivos (NvimTree)' })

-- Atalho dedicado: Ctrl + i (Focus na árvore)
vim.keymap.set('n', '<C-i>', ':NvimTreeFocus<CR>', { desc = 'Focar na árvore de arquivos' })

-- Atalhos do Telescope
local builtin = require('telescope.builtin')
vim.keymap.set('n', '<C-p>', builtin.find_files, { desc = 'Buscar arquivos pelo nome (Telescope)' })

-- CTRL + Backspace apaga a palavra anterior (no modo inserção)
vim.keymap.set('i', '<C-H>', '<C-W>', { noremap = true, desc = 'Apagar palavra anterior' })

-- Busca por texto em todos os arquivos (Live Grep)
vim.keymap.set('n', '<C-f>', builtin.live_grep, { desc = 'Buscar texto em todos os arquivos (Live Grep)' })

-- Busca pela palavra onde o cursor está posicionado
vim.keymap.set('n', '<C-g>', builtin.grep_string, { desc = 'Buscar palavra sob o cursor nos arquivos' })

-- Alternar visualizacao compilada de Markdown (Ctrl + m)
vim.keymap.set('n', '<C-m>', '<cmd>RenderMarkdown toggle<CR>', { desc = 'Alternar visualização gráfica de Markdown' })

-- =====================================================================
-- 5. CONFIGURACAO DE LSP E AUTOCOMPLETE
-- =====================================================================

local capabilities = require('cmp_nvim_lsp').default_capabilities()

require("mason").setup()

-- Usamos o 'handlers' do Mason para configurar os LSPs automaticamente.
-- Isso delega a chamada e evita muitos avisos de depreciação diretos.
require("mason-lspconfig").setup({
    ensure_installed = { 
        "jdtls", 
        "pyright", 
        "html", 
        "cssls", 
        "ts_ls", 
        "emmet_language_server",
        "angularls" 
    },
    handlers = {
        function(server_name)
            require('lspconfig')[server_name].setup({
                capabilities = capabilities
            })
        end,
    }
})

local cmp = require('cmp')
cmp.setup({
    snippet = { expand = function(args) require('luasnip').lsp_expand(args.body) end },
    window = {
        documentation = cmp.config.window.bordered({
            max_height = 40, -- altura máxima da janela de documentação (em linhas)
        }),
    },
    mapping = cmp.mapping.preset.insert({
        ['<C-Space>'] = cmp.mapping.complete(),
        ['<CR>'] = cmp.mapping.confirm({ select = true }),
        -- Rola a janela de documentação do autocomplete (só no modo inserção, com o menu aberto)
        ['<C-u>'] = cmp.mapping.scroll_docs(-4),
        ['<C-d>'] = cmp.mapping.scroll_docs(4),
    }),
    sources = { { name = 'nvim_lsp' }, { name = 'luasnip' } }
})

-- =====================================================================
-- 6. CONFIG LOCAL DESTE PC
-- =====================================================================
-- local.lua (opcional), na mesma pasta deste arquivo, roda por ultimo e pode
-- sobrescrever opcoes e atalhos. Plugins novos vao na lista do lazy, acima.
-- O repositorio guarda um por PC em hosts/<nome-do-pc>/local.lua.
local caminho_local = vim.fn.stdpath("config") .. "/local.lua"
if vim.uv.fs_stat(caminho_local) then
    dofile(caminho_local)
end
