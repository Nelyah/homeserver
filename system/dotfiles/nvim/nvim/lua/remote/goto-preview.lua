-- Goto-preview, allow floating window preview of LSP things
return {
	"rmagatti/goto-preview",
	dependencies = {
		"rmagatti/logger.nvim" ,
	},
	keys = {
		{ "gs", function() require("goto-preview").goto_preview_declaration() end, desc = "Preview declaration" },
		{ "gS", function() require("goto-preview").goto_preview_definition() end, desc = "Preview definition" },
		{ "gx", function() require("goto-preview").close_all_win() end, desc = "Close all preview windows" },
	},
	opts = {
		height = 30,
	},
	config = true, -- necessary as per https://github.com/rmagatti/goto-preview/issues/88
}
