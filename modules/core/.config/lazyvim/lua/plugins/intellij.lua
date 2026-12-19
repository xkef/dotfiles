-- Test drive of JetBrains' intellij-lsp.nvim, pre-alpha, which serves Java
-- and Kotlin from one licensed intellij-server. INTELLIJ_LSP=1 swaps it in
-- for jdtls and kotlin-lsp, which would attach to the same buffers.
-- cond, unlike enabled, keeps every plugin installed and in lazy-lock.json,
-- so switching doesn't churn the lockfile.
local on = vim.env.INTELLIJ_LSP == "1"

return {
  {
    "JetBrains/intellij-lsp.nvim",
    cond = on,
    dependencies = { "mfussenegger/nvim-dap" },
    opts = {
      -- blink.cmp owns completion, so the plugin's built-in menu and its
      -- <CR> and 'completeopt' changes stay off.
      autotrigger = false,
      completeopt = false,
      enter_accepts_completion = false,
      -- Its <leader>b, <leader>d*, and <leader>t* maps clash with LazyVim's
      -- buffer, debug, and test groups.
      keymaps = { prefix = "<localleader>" },
      colorscheme = false,
    },
  },
  { "mfussenegger/nvim-jdtls", cond = not on },
  {
    "neovim/nvim-lspconfig",
    opts = { servers = { kotlin_lsp = { enabled = not on } } },
  },
}
