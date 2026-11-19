-- ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
--  辅助函数：LSP 附加时绑定键位
-- ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
local function on_attach(_, bufnr)
  -- diff 窗口（Diffview 中间页面）不绑定 LSP 键位，避免与冲突解决快捷键冲突
  if vim.wo.diff then return end

  local map = function(mode, lhs, rhs, desc)
    vim.keymap.set(mode, lhs, rhs, { buffer = bufnr, desc = desc })
  end

  -- 跳转
  map("n", "gd",  vim.lsp.buf.definition,      "跳转到定义")
  map("n", "gD",  vim.lsp.buf.declaration,     "跳转到声明")
  map("n", "gi",  vim.lsp.buf.implementation,  "跳转到实现")
  map("n", "gt",  vim.lsp.buf.type_definition, "跳转到类型定义")
  -- gr 系列使用 nvim 0.11+ 内置映射：grr=引用 grn=重命名 gra=Code Action

  -- 文档（nvim 原生，0.10+ 自带圆角边框 + markdown 渲染）
  -- focusable = false：浮窗不可进入，焦点留在原窗口；继续移动光标或输入即自动关闭（见下方浮窗自动关闭）
  map("n", "K", function()
    vim.lsp.buf.hover({ focusable = false })
  end, "悬浮文档（含函数签名）")
  map("i", "<C-k>", function()
    vim.lsp.buf.signature_help({ focusable = false })
  end, "函数参数提示")

  -- 重构（nvim 原生）
  map("n", "<leader>rn", vim.lsp.buf.rename,      "重命名")
  map("n", "<leader>ca", vim.lsp.buf.code_action, "Code Action")
  map("v", "<leader>ca", vim.lsp.buf.code_action, "Code Action（选区）")

  -- 调用层级（nvim 原生）
  map("n", "<leader>ci", vim.lsp.buf.incoming_calls, "入调用树")
  map("n", "<leader>co", vim.lsp.buf.outgoing_calls, "出调用树")

  -- 诊断
  map("n", "[d",         vim.diagnostic.goto_prev,         "上一个诊断")
  map("n", "]d",         vim.diagnostic.goto_next,         "下一个诊断")
  map("n", "<leader>dl", "<cmd>Telescope diagnostics<cr>", "诊断列表")
  map("n", "<leader>df", vim.diagnostic.open_float,        "诊断详情")

  -- 符号搜索
  map("n", "<leader>fs", "<cmd>Telescope lsp_document_symbols<cr>",  "当前文件符号")
  map("n", "<leader>fS", "<cmd>Telescope lsp_dynamic_workspace_symbols<cr>", "工作区符号")

  -- 格式化键位从 LSP on_attach 移到了 conform.nvim 的 keys（全局生效，无需 LSP）
end

-- ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
--  诊断样式
-- ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
vim.diagnostic.config({
  virtual_text  = { prefix = "●", source = "if_many" },
  float         = { border = "rounded", source = "always" },
  signs         = true,
  underline     = true,
  update_in_insert = false,
  severity_sort = true,
})

-- hover / signature_help / 所有 LSP 浮窗统一加圆角边框
-- （取代 lspsaga；nvim 0.11+ 已弃用 vim.lsp.with，改用 monkey-patch open_floating_preview）
do
  local orig = vim.lsp.util.open_floating_preview
  vim.lsp.util.open_floating_preview = function(contents, syntax, opts, ...)
    opts = opts or {}
    opts.border = opts.border or "rounded"
    local buf, win = orig(contents, syntax, opts, ...)
    local origin = opts.signature_origin
    if origin and (vim.api.nvim_get_current_buf() ~= origin.buf
      or vim.api.nvim_get_current_win() ~= origin.win
      or vim.api.nvim_win_get_cursor(origin.win)[1] ~= origin.line
      or not vim.api.nvim_get_mode().mode:match("^i")) then
      vim.schedule(function()
        if vim.api.nvim_win_is_valid(win) then vim.api.nvim_win_close(win, true) end
      end)
    end
    return buf, win
  end
end

-- ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
--  LSP 浮窗（hover / 签名帮助）自动关闭
--  继续移动光标（n/i 模式）或输入字符即关闭，避免遮挡代码
-- ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
do
  local function close_lsp_float(args)
    local win = vim.b[args.buf].lsp_floating_preview
    if win and vim.api.nvim_win_is_valid(win) then
      vim.schedule(function()
        if vim.api.nvim_win_is_valid(win) then
          vim.api.nvim_win_close(win, true)
        end
      end)
    end
  end

  vim.api.nvim_create_autocmd({ "CursorMoved", "CursorMovedI", "InsertCharPre" }, {
    callback = close_lsp_float,
  })
end

-- ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
--  自动签名帮助：输入 ( 或 , 时弹出参数提示
-- ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
vim.api.nvim_create_autocmd("InsertCharPre", {
  callback = function()
    local char = vim.v.char

    -- 调用结束，收起浮窗（默认 close_events 被改写，不会自动关）
    if char == ")" then
      vim.schedule(function()
        local win = vim.b.lsp_floating_preview
        if win and vim.api.nvim_win_is_valid(win) then
          vim.api.nvim_win_close(win, true)
        end
      end)
      return
    end

    if char ~= "(" and char ~= "," then return end
    local origin = { buf = vim.api.nvim_get_current_buf(), win = vim.api.nvim_get_current_win(), line = vim.api.nvim_win_get_cursor(0)[1] }
    vim.schedule(function()
      if vim.api.nvim_get_current_buf() ~= origin.buf or vim.api.nvim_get_current_win() ~= origin.win
        or vim.api.nvim_win_get_cursor(origin.win)[1] ~= origin.line
        or not vim.api.nvim_get_mode().mode:match("^i") then return end
      -- 没有支持 signatureHelp 的 client 时直接跳过，避免每次输入都发无谓请求
      if vim.tbl_isempty(vim.lsp.get_clients({ bufnr = 0, method = "textDocument/signatureHelp" })) then
        return
      end
      vim.lsp.buf.signature_help({
        silent = true,
        signature_origin = origin,
        -- 浮窗已存在时，默认会"进入"该浮窗并 stopinsert（即按两次 K 进 hover 的行为）。
        -- 自动触发必须关掉，否则打逗号会被拽进浮窗。
        focusable = false,
        -- 默认还会在 CursorMovedI / InsertCharPre 时关闭；去掉这两个，
        -- 否则浮窗刚弹出就被下一个键入的字符关掉。改为离开 insert 或光标跳动时关闭。
        -- 光标移动/输入即关闭由上方 LSP 浮窗自动关闭负责；这里只保留离开 insert 时关闭
        close_events = { "InsertLeave" },
      })
    end)
  end,
})

local signs = { Error = " ", Warn = " ", Hint = "󰠠 ", Info = " " }
for type, icon in pairs(signs) do
  local hl = "DiagnosticSign" .. type
  vim.fn.sign_define(hl, { text = icon, texthl = hl, numhl = hl })
end

-- ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
--  插件声明
-- ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
return {
  -- ── Mason：LSP 安装管理器 ────────────────
  {
    "williamboman/mason.nvim",
    cmd = "Mason",
    config = function()
      require("mason").setup({
        ui = {
          border = "rounded",
          icons = {
            package_installed   = "✓",
            package_pending     = "➜",
            package_uninstalled = "✗",
          },
        },
      })
    end,
  },

  -- ── Mason-LSPconfig：自动安装 LSP ────────
  {
    "williamboman/mason-lspconfig.nvim",
    dependencies = { "williamboman/mason.nvim" },
    config = function()
      require("mason-lspconfig").setup({
        ensure_installed      = { "gopls", "lua_ls", "basedpyright", "ruff", "marksman" },
        automatic_installation = true,
      })
    end,
  },

  -- ── nvim-lspconfig：提供服务器默认配置 ───
  --    （nvim 0.11+ 使用 vim.lsp.config/enable，
  --     nvim-lspconfig 负责注册 cmd/filetypes/root_markers）
  {
    "neovim/nvim-lspconfig",
    event        = { "BufReadPre", "BufNewFile" },
    dependencies = {
      "williamboman/mason-lspconfig.nvim",
      "hrsh7th/cmp-nvim-lsp",
    },
    config = function()
      local capabilities = require("cmp_nvim_lsp").default_capabilities()
      -- 添加位置编码到 capabilities
      capabilities.offsetEncoding = { "utf-8" }

      -- ── 全局默认：所有 LSP 共享 ──────────
      vim.lsp.config("*", {
        capabilities = capabilities,
      })

      -- ── LspAttach：LSP 附加时绑定键位 ──────
      vim.api.nvim_create_autocmd("LspAttach", {
        callback = function(args)
          on_attach(nil, args.buf)
        end,
      })

      -- ── Go：gopls ────────────────────────
      vim.lsp.config("gopls", {
        cmd = { "gopls", "serve" },
        settings = {
          gopls = {
            gofumpt      = true,
            staticcheck  = true,
            analyses     = { unusedparams = true, shadow = true },
            hints        = {
              assignVariableTypes    = true,
              compositeLiteralFields = true,
              functionTypeParameters = true,
              parameterNames         = true,
              rangeVariableTypes     = true,
            },
          },
        },
      })

      -- ── Lua（编辑 Neovim 配置用）────────
      vim.lsp.config("lua_ls", {
        settings = {
          Lua = {
            runtime     = { version = "LuaJIT" },
            diagnostics = { globals = { "vim", "Snacks" } },
            workspace   = {
              library        = vim.api.nvim_get_runtime_file("", true),
              checkThirdParty = false,
            },
            telemetry = { enable = false },
          },
        },
      })

      -- ── Python：basedpyright ────────────────
      -- 自动检测项目 venv 路径，使跨 package 跳转生效
      local function get_python_path(workspace)
        -- 优先项目内 venv
        local venvs = { "venv", ".venv" }
        for _, name in ipairs(venvs) do
          local path = workspace .. "/" .. name .. "/bin/python"
          if vim.uv.fs_stat(path) then return path end
        end
        -- 其次 VIRTUAL_ENV 环境变量
        local venv = os.getenv("VIRTUAL_ENV")
        if venv then return venv .. "/bin/python" end
        -- 兜底系统 python
        return vim.fn.exepath("python3") or "python3"
      end

      vim.lsp.config("basedpyright", {
        root_markers = {
          "pyproject.toml",
          "setup.py",
          "setup.cfg",
          "requirements.txt",
          "pyrightconfig.json",
          ".git",
        },
        before_init = function(_, config)
          local python_path = get_python_path(config.root_dir or vim.fn.getcwd())
          config.settings = config.settings or {}
          config.settings.python = config.settings.python or {}
          config.settings.python.pythonPath = python_path
        end,
        settings = {
          basedpyright = {
            analysis = {
              typeCheckingMode = "off",  -- 可选：off / basic / standard / strict
              autoSearchPaths = true,
              useLibraryCodeForTypes = true,
              diagnosticMode = "openFilesOnly",
            },
          },
        },
      })

      -- ── Python：ruff（lint + 快速修复）──────
      -- ruff 0.4+ 自带 LSP（`ruff server`），不再需要已弃用的 ruff-lsp。
      -- 格式化交给 conform.nvim 的 ruff_format，这里只开诊断与 code action，
      -- 避免 LSP 与 conform 同时改文件。
      vim.lsp.config("ruff", {
        root_markers = {
          "pyproject.toml",
          "ruff.toml",
          ".ruff.toml",
          "setup.py",
          "setup.cfg",
          "requirements.txt",
          ".git",
        },
        init_options = {
          settings = {
            -- 关闭 LSP 自带的格式化，统一由 conform 处理
            organizeImports = false,
            fixAll = true,
            lint = {
              -- 修完就落地，等价于 ruff check --fix
              extendSelect = {},
            },
          },
        },
        on_attach = function(client)
          -- 显式禁用 LSP 格式化能力，防止 <leader>lf 的 lsp_fallback 走到 ruff server
          client.server_capabilities.documentFormattingProvider = false
          client.server_capabilities.documentRangeFormattingProvider = false
        end,
      })

      -- 启用所有已配置的服务器
      vim.lsp.enable({ "gopls", "lua_ls", "basedpyright", "ruff", "marksman" })
    end,
  },

  -- ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
  --  代码补全：nvim-cmp
  -- ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
  {
    "hrsh7th/nvim-cmp",
    event = "InsertEnter",
    dependencies = {
      "hrsh7th/cmp-nvim-lsp",
      "hrsh7th/cmp-buffer",
      "hrsh7th/cmp-path",
      "hrsh7th/cmp-cmdline",
      {
        "L3MON4D3/LuaSnip",
        build = "make install_jsregexp",
        dependencies = { "rafamadriz/friendly-snippets" },
      },
      "saadparwaiz1/cmp_luasnip",
      "onsails/lspkind.nvim",
    },
    config = function()
      local cmp     = require("cmp")
      local luasnip = require("luasnip")
      local lspkind = require("lspkind")

      require("luasnip.loaders.from_vscode").lazy_load()

      cmp.setup({
        -- 允许子串匹配（输入 2026 可匹配 vim-2026-04-22）
        matching = {
          disallow_fuzzy_matching        = false,
          disallow_fullfuzzy_matching    = false,
          disallow_partial_fuzzy_matching = false,
          disallow_partial_matching      = false,
          disallow_prefix_unmatching     = false,
        },
        snippet = {
          expand = function(args) luasnip.lsp_expand(args.body) end,
        },
        window = {
          completion    = cmp.config.window.bordered(),
          documentation = cmp.config.window.bordered(),
        },
        mapping = cmp.mapping.preset.insert({
          ["<C-n>"]     = cmp.mapping.select_next_item(),
          ["<C-p>"]     = cmp.mapping.select_prev_item(),
          ["<C-d>"]     = cmp.mapping.scroll_docs(4),
          ["<C-u>"]     = cmp.mapping.scroll_docs(-4),
          ["<C-Space>"] = cmp.mapping.complete(),
          ["<C-e>"]     = cmp.mapping.abort(),
          ["<CR>"]      = cmp.mapping.confirm({ select = false }),
          ["<Tab>"] = cmp.mapping(function(fallback)
            if cmp.visible() then
              cmp.select_next_item()
            elseif luasnip.expand_or_jumpable() then
              luasnip.expand_or_jump()
            else
              fallback()
            end
          end, { "i", "s" }),
          ["<S-Tab>"] = cmp.mapping(function(fallback)
            if cmp.visible() then
              cmp.select_prev_item()
            elseif luasnip.jumpable(-1) then
              luasnip.jump(-1)
            else
              fallback()
            end
          end, { "i", "s" }),
        }),
        sources = cmp.config.sources({
          { name = "nvim_lsp", priority = 1000 },
          { name = "luasnip",  priority = 750  },
          { name = "buffer",   priority = 500  },
          { name = "path",     priority = 250  },
        }),
        formatting = {
          format = lspkind.cmp_format({
            mode         = "symbol_text",
            maxwidth     = 50,
            ellipsis_char = "...",
          }),
        },
      })

      -- 命令行 "/" 搜索补全
      cmp.setup.cmdline("/", {
        mapping = cmp.mapping.preset.cmdline(),
        sources = { { name = "buffer" } },
      })
      -- 命令行 ":" 补全
      cmp.setup.cmdline(":", {
        mapping = cmp.mapping.preset.cmdline(),
        sources = cmp.config.sources(
          { { name = "path" } },
          { { name = "cmdline" } }
        ),
      })
    end,
  },

  -- ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
  --  （lspsaga 已移除：改用 nvim 原生 LSP UI + aerial 面包屑/outline）
  -- ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

  -- ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
  --  代码格式化：conform.nvim（仅手动触发）
  --  - <leader>lf  格式化当前文件
  --  - :ConformInfo 查看当前 buffer 的格式化器
  -- ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
  {
    "stevearc/conform.nvim",
    event = { "BufReadPre", "BufNewFile" },
    cmd   = "ConformInfo",
    keys = {
      {
        "<leader>lf",
        function()
          require("conform").format({ async = true, lsp_fallback = true })
        end,
        mode = { "n", "v" },
        desc = "格式化文件/选区",
      },
    },
    config = function()
      require("conform").setup({
        formatters_by_ft = {
          go         = { "goimports", "gofumpt" },
          lua        = { "stylua" },
          python     = { "ruff_fix", "ruff_format" },
          json       = { "prettier" },
          jsonc      = { "prettier" },
          yaml       = { "prettier" },
          markdown   = { "prettier" },
          javascript = { "prettier" },
          typescript = { "prettier" },
          javascriptreact = { "prettier" },
          typescriptreact = { "prettier" },
          html       = { "prettier" },
          css        = { "prettier" },
          scss       = { "prettier" },
        },
        -- 已关闭保存时自动格式化：通过 <leader>lf 手动触发
        -- format_on_save = { timeout_ms = 3000, lsp_fallback = true },
        -- ruff_fix：ruff check --fix 修复可自动修复的 lint（含 import 排序）
        -- ruff_format：ruff format，等价 black
        formatters = {
          prettier = {
            prepend_args = { "--print-width", "100" },
          },
          ruff_fix = {
            command = "ruff",
            args = {
              "check",
              "--fix",
              "--fix-only",
              "--stdin-filename", "$FILENAME",
              "-",
            },
            stdin = true,
          },
          ruff_format = {
            command = "ruff",
            args = { "format", "--stdin-filename", "$FILENAME", "-" },
            stdin = true,
          },
        },
      })
    end,
  },
}
