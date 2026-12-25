-- Oil.nvim - Plugin able to edit a folder as a buffer (rename, new file, move, delete, ...)
return {
	"stevearc/oil.nvim",
	event = { "Syntax" },
	keys = {
		{ "-", "<cmd>Oil<cr>", desc = "Open parent directory in Oil" },
	},
	opts = {},
	-- Optional dependencies
	dependencies = { "nvim-tree/nvim-web-devicons" }, -- use if prefer nvim-web-devicons
}
