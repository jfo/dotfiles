vim.o.clipboard = 'unnamed'
vim.o.cursorline = true
vim.o.expandtab = true
vim.o.foldlevelstart = 99
vim.o.foldmethod = 'indent'
vim.o.foldnestmax = 10
vim.o.ignorecase = true
vim.o.list = true
vim.o.listchars = 'tab:| ,trail:▫'
vim.o.number = true
vim.o.wrap = false
vim.o.wrapscan = false
vim.o.ruler = true
vim.o.scrolloff = 5
vim.o.shiftwidth = 2
vim.o.smartcase = true
vim.o.smartindent = true
vim.o.softtabstop = 2
vim.o.tabstop = 8
vim.o.wildmode = 'longest,list,full'
vim.o.synmaxcol = 240
vim.o.signcolumn = 'yes'
vim.o.mouse = 'a'
vim.o.termguicolors = true

vim.g.mapleader = '\\'

require("ghostty-navigator").setup()

-- do not jump to next match immediately
vim.keymap.set('n', '*', function()
  local word = vim.fn.expand('<cword>')
  vim.fn.setreg('/', '\\<' .. word .. '\\>')
  vim.opt.hlsearch = true
end, { silent = true })

-- LSP client/server setup
vim.lsp.config('zls', {})
vim.lsp.config('clangd', {})
vim.lsp.config('terraformls', {})

-- elp wants ERL_LIBS pointing at the project's built deps, which is per-project
-- and so cannot be a static cmd_env.
--
-- Note nvim calls a function `cmd` as cmd(dispatchers) -- there is NO config
-- argument (see self.rpc = config_cmd(dispatchers) in vim/lsp/client.lua), so
-- the root cannot be read there. Capture it in root_dir, which runs first, and
-- read it back through this upvalue. env is merged into the parent
-- environment, so PATH still resolves erl.
local elp_root
vim.lsp.config('elp', {
  root_dir = function(bufnr, on_dir)
    elp_root = vim.fs.root(bufnr, { 'rebar.config', 'erlang.mk', '.git' })
    on_dir(elp_root)
  end,
  cmd = function(dispatchers)
    local env
    if elp_root then
      env = { ERL_LIBS = vim.fs.joinpath(elp_root, '_build/default/lib') }
    end
    return vim.lsp.rpc.start({ 'elp', 'server' }, dispatchers, { env = env })
  end,
  settings = {
    elp = {
      diagnostics = {
        disabled = {
          "W0051"
        }
      }
    }
  }
})
vim.lsp.enable({ 'zls', 'clangd', 'terraformls', 'elp' })

vim.api.nvim_create_autocmd('BufWritePre', {
  pattern = '*.zig',
  callback = function(args)
    local client = vim.lsp.get_clients({ bufnr = args.buf, name = 'zls' })[1]
    if not client then return end
    local params = vim.lsp.util.make_range_params(0, client.offset_encoding)
    params.context = { only = { 'source.fixAll' }, diagnostics = {} }
    local res = client:request_sync('textDocument/codeAction', params, 1000, args.buf)
    for _, action in ipairs(res and res.result or {}) do
      if action.edit then vim.lsp.util.apply_workspace_edit(action.edit, client.offset_encoding) end
    end
  end,
})

-- Suppress elp LSP attach messages
local orig_echo = vim.api.nvim_echo
vim.api.nvim_echo = function(chunks, ...)
  if chunks and chunks[1] and type(chunks[1][1]) == "string" and chunks[1][1]:match("LSP%[") then
    return
  end
  orig_echo(chunks, ...)
end

-- Native TS compiler LSP (typescript@7, `tsc --lsp`). lspconfig's `tsgo`
-- config is deprecated in favor of `tsc`.
vim.lsp.config('tsc', {
  -- stock config roots at the nearest lockfile, but package-lock=false in
  -- ~/.npmrc means projects here have none; root at the project itself.
  root_dir = function(bufnr, on_dir)
    on_dir(vim.fs.root(bufnr, { 'tsconfig.json', 'jsconfig.json', 'package.json', '.git' }) or vim.fn.getcwd())
  end,
  -- overriding root_dir skips the stock binary detection, so redo it: prefer
  -- the project's tsc only if it's TS7 (no tsserver.js), else the global one.
  cmd = function(dispatchers, config)
    local cmd = 'tsc'
    local root = config.root_dir
    if root then
      local tsc = vim.fs.joinpath(root, 'node_modules/.bin/tsc')
      local is_ts7 = vim.uv.fs_stat(vim.fs.joinpath(root, 'node_modules/typescript/lib/tsserver.js')) == nil
      if is_ts7 and vim.fn.executable(tsc) == 1 then
        cmd = tsc
      end
    end
    return vim.lsp.rpc.start({ cmd, '--lsp', '--stdio' }, dispatchers)
  end,
})
vim.lsp.enable('tsc')

vim.diagnostic.config({
 virtual_text = { spacing = 1, prefix = ">", current_line = true },
 signs = true,
 underline = true,
 update_in_insert = false,
 severity_sort = true,
 float = {
   border = "rounded",
   source = "if_many",
   header = "",
   focusable = false,
   prefix = " ",
   scope = "cursor",
   max_width = 80,
   max_height = 12,
 },
})

vim.keymap.set("n", "gk", function()
  vim.diagnostic.open_float(nil, { focus = false, scope = "cursor" })
end, { desc = "Diagnostics float" })

-- most treesitter highlighting looks pretty bad compared to the native. It's
-- way more efficient, but the themes don't function as intended with whatever
-- TS is providing as tokens. Everybody misunderstands this! Maybe it will be
-- fixed, for now stay enabled in general for less used stuff and keep disabled
-- in special cases. Sticking with vim-polyglot for now unless I see startup
-- time degradation.
--
-- That said, should be possible to get rid of most of the ugly with
-- customizing things a bit... but that will take some focus and A/B against
-- the standard grammars in polyglot f.ex
-- https://github.com/nvim-treesitter/nvim-treesitter?tab=readme-ov-file#highlight
--
-- nvim-treesitter `main`: no setup/configs module; highlight and indent are
-- opted into per filetype, and parsers + queries must be installed with
-- :TSInstall <lang> (into stdpath('data')/site; needs the tree-sitter CLI).
-- typescript: the regex syntax misparses `export { x, type Y }` as a type
-- alias and breaks highlighting for the rest of the file.
vim.api.nvim_create_autocmd('FileType', {
  pattern = { 'typescript', 'typescriptreact' },
  callback = function()
    vim.treesitter.start()
    vim.bo.indentexpr = "v:lua.require'nvim-treesitter'.indentexpr()"
  end,
})

-- https://github.com/neovim/neovim/issues/23526#issuecomment-1539580310
-- much faster than the plugin, nasty as hell though
local ns = vim.api.nvim_create_namespace('CurlineDiag')
vim.opt.updatetime = 100
vim.api.nvim_create_autocmd('LspAttach',{
  callback = function(args)
    vim.api.nvim_create_autocmd('CursorHold', {
      buffer = args.buf,
      callback = function()
        pcall(vim.api.nvim_buf_clear_namespace,args.buf,ns, 0, -1)
        local hi = { 'Error', 'Warn','Info','Hint'}
        local curline = vim.api.nvim_win_get_cursor(0)[1]
        local diagnostics = vim.diagnostic.get(args.buf, {lnum =curline - 1})
        local virt_texts = { { (' '):rep(4) } }
        for _, diag in ipairs(diagnostics) do
          virt_texts[#virt_texts + 1] = {diag.message, 'Diagnostic'..hi[diag.severity]}
        end
        vim.api.nvim_buf_set_extmark(args.buf, ns, curline - 1, 0,{
          virt_text = virt_texts,
          hl_mode = 'combine'
        })
      end
    })
  end
})

vim.api.nvim_create_autocmd("LspAttach", {
  callback = function(args)
    local client = vim.lsp.get_client_by_id(args.data.client_id)
    client.server_capabilities.semanticTokensProvider = nil
  end,
});

-- :Prettier formats the whole buffer, keeping the view. On error the buffer is
-- left alone and prettier's message is shown. Prefers the project's prettier.
vim.api.nvim_create_user_command('Prettier', function()
  local buf = vim.api.nvim_get_current_buf()
  local root = vim.fs.root(buf, 'node_modules')
  local bin = root and vim.fs.joinpath(root, 'node_modules/.bin/prettier')
  local cmd = (bin and vim.fn.executable(bin) == 1) and bin or 'prettier'
  local input = table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), '\n') .. '\n'
  local res = vim.system({ cmd, '--stdin-filepath', vim.api.nvim_buf_get_name(buf) },
    { stdin = input, text = true }):wait()
  if res.code ~= 0 then
    vim.notify(res.stderr, vim.log.levels.ERROR)
    return
  end
  if res.stdout == input then return end
  local view = vim.fn.winsaveview()
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, vim.split(res.stdout, '\n', { trimempty = true }))
  vim.fn.winrestview(view)
end, {})

-- LSP keybindings
local mappings = {
  ['<c-]>'] = vim.lsp.buf.definition,
  ['K'] = vim.lsp.buf.hover,
  ['gD'] = vim.lsp.buf.implementation,
  -- ['<c-k>'] = vim.lsp.buf.signature_help,
  ['1gD'] = vim.lsp.buf.type_definition,
  ['gr'] = vim.lsp.buf.references,
  ['g0'] = vim.lsp.buf.document_symbol,
  ['gW'] = vim.lsp.buf.workspace_symbol,
  ['gd'] = vim.lsp.buf.declaration,
}

for key, action in pairs(mappings) do
  vim.keymap.set('n', key, action, { silent = true })
end
