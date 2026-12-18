local want = vim.env.WANT_INTELLIJ == "1"

local got = {
    intellij = vim.fn.exists(":IntellijLspRestart") == 2,
    dap = vim.fn.exists(":DapContinue") == 2,
    jdtls = vim.g.jdtls_started == true,
}
local expected = { intellij = want, dap = want, jdtls = not want }

if not vim.deep_equal(got, expected) then
    io.stderr:write(vim.inspect({ got = got, expected = expected }), "\n")
    vim.cmd.cquit(1)
end
