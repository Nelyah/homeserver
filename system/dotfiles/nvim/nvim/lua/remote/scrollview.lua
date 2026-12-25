-- Scrollview (scrollbar with diagnostic icons)
return {
	"dstein64/nvim-scrollview",
	event = "VeryLazy",
	dependencies = { "lewis6991/gitsigns.nvim" },
	config = function()
		require("scrollview").setup({
			excluded_filetypes = { "NvimTree" },
			byte_limit = require("core.large_file").max_bytes,
			line_limit = require("core.large_file").max_lines,
			current_only = true,
			base = "right",
			signs_scrollbar_overlap = "over",
			signs_on_startup = { "conflicts", "diagnostics", "search" },
			diagnostics_severities = { vim.diagnostic.severity.ERROR, vim.diagnostic.severity.WARN },
		})
		require("scrollview.contrib.gitsigns").setup({
			add_symbol = "▏",
			change_symbol = "▏",
			delete_symbol = "▁",
			add_highlight = "GitSignsAdd",
			change_highlight = "GitSignsChange",
			delete_highlight = "GitSignsDelete",
			add_priority = 35,
			change_priority = 35,
			delete_priority = 35,
		})
	end,
}
