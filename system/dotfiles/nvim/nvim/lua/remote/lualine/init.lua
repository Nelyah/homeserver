-- LuaLine - Status line and buffer line
return {
	"nvim-lualine/lualine.nvim",
	event = "VeryLazy",
	config = function()
		require("remote.lualine.config").setup()
	end,
	dependencies = { "nvim-tree/nvim-web-devicons" },
}
