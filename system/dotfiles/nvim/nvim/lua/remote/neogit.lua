return {
	"NeogitOrg/neogit",
	cmd = { "Neogit", "NeogitCommit", "NeogitLogCurrent", "NeogitResetState" },
	dependencies = {
		"nvim-lua/plenary.nvim", -- required
		"sindrets/diffview.nvim", -- optional - Diff integration
		"ibhagwan/fzf-lua",
	},
	config = function()
		require("neogit").setup({
			mappings = {
				status = {
					["K"] = false,
				},
			},
		})
	end,
}
