-- Fzf-Lua
return {
	"ibhagwan/fzf-lua",
	cmd = { "FzfLua", "FT" },
	keys = {
		{ "<leader>i", desc = "Search project text" },
		{ "<leader>o", desc = "Find files" },
		{ "<leader>x", desc = "Find commands" },
		{ "<leader>s", desc = "Search current buffer lines" },
		{ "<c-x>h", desc = "Search help tags" },
		{ ",", desc = "Find buffers" },
		{ "<leader>r", desc = "Resume last picker" },
		{ "<Leader>m", "<cmd>FT<CR>", desc = "Choose buffer filetype" },
	},
	dependencies = { "nvim-tree/nvim-web-devicons" },
	init = function()
		vim.ui.select = function(...)
			require("fzf-lua").register_ui_select(nil, true)
			return vim.ui.select(...)
		end
		vim.api.nvim_create_autocmd("FileType", {
			group = vim.api.nvim_create_augroup("fzf_quickfix_mappings", { clear = true }),
			pattern = "qf",
			callback = function(args)
				vim.keymap.set("n", "f", function()
					local loclist = vim.fn.getwininfo(vim.api.nvim_get_current_win())[1].loclist == 1
					vim.cmd.wincmd("p")
					require("remote.fzf-lua.config").quickfix(loclist)
				end, { buffer = args.buf, desc = "Search this list in fzf-lua" })
			end,
		})
	end,
	config = function()
		require("remote.fzf-lua.config").setup()
	end,
}
