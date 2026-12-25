return { -- Sane binding to navigate between vim and tmux
	"christoomey/vim-tmux-navigator",
	keys = {
		{ "<m-h>", mode = { "n", "t" }, desc = "Focus left Vim or tmux pane" },
		{ "<m-j>", mode = { "n", "t" }, desc = "Focus lower Vim or tmux pane" },
		{ "<m-k>", mode = { "n", "t" }, desc = "Focus upper Vim or tmux pane" },
		{ "<m-l>", mode = { "n", "t" }, desc = "Focus right Vim or tmux pane" },
		{ "<m-\\>", mode = { "n", "t" }, desc = "Focus previous Vim or tmux pane" },
	},
	init = function()
		vim.g.tmux_navigator_no_mappings = 1
	end,
	config = function()
		require("remote.tmux-navigator.config").setup()
	end,
}
