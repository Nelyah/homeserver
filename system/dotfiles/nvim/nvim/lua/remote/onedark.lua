-- Onedark - Colour scheme with support for treesitter syntax
return {
	"navarasu/onedark.nvim",
	priority = 1000,
	config = function()
		require("onedark").setup({
			style = "warmer",
			colors = {
				bg0 = "#222222",
			},
			lualine = {
				transparent = true, -- lualine center bar transparency
			},
			diagnostics = {
				darker = true, -- darker colors for diagnostic
				undercurl = false, -- use undercurl instead of underline for diagnostics
				background = true, -- use background color for virtual text
			},
			highlights = {
				["@nospell"] = { fg = "none" },
				["@spell"] = { fg = "none" },
				DiffAdd = { bg = "#1e2820" },
				DiffDelete = { bg = "#422928" },
				DiffChange = { bg = "#1e2820" },
				DiffText = { bg = "#2a3e30" },
				DiffviewDiffAdd = { bg = "#1e2820" },
				DiffviewDiffAddAsDelete = { bg = "#422928" },
				DiffviewDiffDelete = { bg = "#422928" },
				DiffviewDiffAddWord = { bg = "#2a3e30" },
				DiffviewDiffDeleteWord = { bg = "#783532" },
			},
		})
		vim.cmd.colorscheme("onedark")
		vim.api.nvim_set_hl(0, "GitSignsDeleteVirtLn", { link = "DiffviewDiffDelete" })
		vim.api.nvim_set_hl(0, "GitSignsDeleteVirtLnInLine", { link = "DiffviewDiffDeleteWord" })
		vim.api.nvim_set_hl(0, "GitSignsDeleteInline", { link = "DiffviewDiffDeleteWord" })
		vim.api.nvim_set_hl(0, "IncSearch", { bg = "#135564", fg = "white", update = true })
		vim.api.nvim_set_hl(0, "Search", { bg = "#135564", fg = "white", update = true })
		vim.api.nvim_set_hl(0, "Folded", { bg = "NONE", fg = "grey", update = true })
		vim.api.nvim_set_hl(0, "DiagnosticVirtualTextError", { bg = "#2C2525", fg = "#9e4747", update = true })
		vim.api.nvim_set_hl(0, "DiagnosticVirtualTextWarn", { bg = "#2b2822", fg = "#a2782a", update = true })
	end,
}
