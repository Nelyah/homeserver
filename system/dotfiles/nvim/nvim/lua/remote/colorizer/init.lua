-- Nvim colorizer - Colour highlighter
return {
	"catgoose/nvim-colorizer.lua",
	ft = require("remote.colorizer.config").filetypes,
	config = function()
		require("remote.colorizer.config").setup()
	end,
}
