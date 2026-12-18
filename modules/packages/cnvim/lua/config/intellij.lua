local M = {}

M.enabled = false

function M.setup(opts)
    M.enabled = true

    vim.cmd("packadd! nvim-dap")
    vim.cmd("packadd! intellij-lsp.nvim")

    require("intellij-lsp").setup(vim.tbl_extend("force", {
        -- blink.cmp owns the completion menu.
        autotrigger = false,
        completeopt = false,
        enter_accepts_completion = false,
        -- vim-illuminate already asks the server for highlights.
        document_highlight = false,
        -- A buffer-local <leader>ts makes <leader>t wait for a second key.
        keymaps = { prefix = "<leader>j" },
        -- Short prompts stay in the snacks picker.
        single_key_select = false,
        colorscheme = false,
    }, opts or {}))
end

return M
