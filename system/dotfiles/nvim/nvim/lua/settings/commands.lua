vim.api.nvim_create_user_command("ThumbsDown", function()
	vim.api.nvim_put({ "👎 " }, "c", false, true)
end, { desc = "Insert a thumbs-down emoji" })

vim.api.nvim_create_user_command("ThumbsUp", function()
	vim.api.nvim_put({ "👍 " }, "c", false, true)
end, { desc = "Insert a thumbs-up emoji" })

vim.api.nvim_create_user_command("Ssh", function(opts)
	vim.cmd.read("scp://" .. opts.args .. "/")
end, { nargs = 1, desc = "Read scp://{host}/ into the buffer" })
