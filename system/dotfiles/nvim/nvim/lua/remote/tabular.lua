return { -- Align text based on pattern
	"godlygeek/tabular",
	event = "VeryLazy",
	config = function()
		vim.keymap.set({ "n", "v" }, "<Leader>T=", "<cmd>Tabularize /=<CR>", { desc = "Align text on equals signs" })
	end,
}
