local terminal = vim.api.nvim_create_augroup("terminal_settings", { clear = true })

vim.api.nvim_create_autocmd("TermOpen", {
	group = terminal,
	callback = function()
		vim.opt_local.number = false
		vim.opt_local.relativenumber = false
	end,
})

vim.api.nvim_create_autocmd({ "BufEnter", "BufWinEnter", "WinEnter" }, {
	group = terminal,
	pattern = "term://*",
	command = "startinsert",
})
